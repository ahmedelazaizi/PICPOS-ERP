// م-ح-49 / ج2-06 + ج2-07 — فحوص الجرد على المخزن المختار، مشتركة بين SQLite
// وPostgreSQL. كل فحص يبذر عالمه بنفسه: مخزنان بأرصدة مختلفة لصنف واحد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/stock_audit_warehouse.dart';
import 'package:picpos_erp/data/repositories/inventory_repository_impl.dart';

class _World {
  _World(this.db, this.w1, this.w2, this.product, this.userId);
  final AppDatabase db;
  final int w1, w2, product, userId;

  Future<double> bal(int wid, [int? pid]) async =>
      (await (db.select(db.inventoryBalances)
                ..where((b) => b.productId.equals(pid ?? product) & b.warehouseId.equals(wid))
                ..limit(1))
              .getSingleOrNull())
          ?.quantity ??
      0;

  Future<int> moves(int wid) async => ((await db
              .customSelect(
                  "SELECT COUNT(*) AS c FROM stock_movements WHERE warehouse_id = $wid AND reference_type = 'inventory_audit'")
              .getSingle())
          .data['c'] as num)
      .toInt();

  Future<int> audits() async =>
      ((await db.customSelect('SELECT COUNT(*) AS c FROM stock_audits').getSingle())
              .data['c'] as num)
          .toInt();

  Future<void> count(int auditId, double actual, {int? pid}) => db.saveAuditItem(
        auditId: auditId,
        productId: pid ?? product,
        // لقطة العدّ العامة (مجموع المخزنين) كما تفعل الشاشة — يجب ألا تؤثر.
        expectedQuantity: 17,
        actualQuantity: actual,
      );
}

/// مخزنان: الافتراضي W1 (10) وW2 (7) لصنف تكلفته 50.
Future<_World> _seed(AppDatabase db) async {
  await db.syncDefaultAccounts();
  final w1 = (await db.getDefaultWarehouse())!.id;
  final w2 = await db
      .into(db.warehouses)
      .insert(WarehousesCompanion.insert(name: 'مخزن ثانٍ', isActive: const Value(true)));
  final p = await db.into(db.products).insert(ProductsCompanion.insert(
      code: 'AUD-1',
      name: 'صنف الجرد',
      costPrice: const Value(50),
      trackInventory: const Value(true)));
  await db.adjustStock(
      productId: p, warehouseId: w1, quantity: 10, type: 'opening_stock', unitCost: 50);
  await db.adjustStock(
      productId: p, warehouseId: w2, quantity: 7, type: 'opening_stock', unitCost: 50);
  final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'جرد QA'));
  final u = await db.createUser(
      username: 'audit_qa', password: 'qa-only-password', displayName: 'QA', roleId: role);
  return _World(db, w1, w2, p, u);
}

Future<double> _auditJournalDebit(AppDatabase db, int auditId) async =>
    ((await db
                .customSelect(
                    "SELECT COALESCE(SUM(l.debit),0) AS d FROM journal_entry_lines l "
                    "JOIN journal_entries e ON e.id = l.entry_id "
                    "WHERE e.reference_type = 'inventory_audit' AND e.reference_id = $auditId")
                .getSingle())
            .data['d'] as num)
        .toDouble();

final Map<String, Future<void> Function(AppDatabase)> kStockAuditChecks = {
  'جرد المخزن الثاني يسوّي الثاني وحده ولا يمسّ الأول (نقص)': (db) async {
    final w = await _seed(db);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w2, userId: w.userId);
    expect((await (db.select(db.stockAudits)..where((x) => x.id.equals(a))).getSingle()).warehouseId, w.w2);
    await w.count(a, 5);
    await db.finalizeAudit(a);
    expect(await w.bal(w.w2), 5, reason: 'المخزن المجرود سُوّي إلى الكمية المعدودة');
    expect(await w.bal(w.w1), 10, reason: 'المخزن الافتراضي لم يُمسّ');
    expect((await db.getProductById(w.product))!.currentStock, 15);
    expect(await w.moves(w.w1), 0, reason: 'لا حركة جرد على الافتراضي');
    expect(await w.moves(w.w2), 1);
    expect(await _auditJournalDebit(db, a), closeTo(100, 0.001),
        reason: 'قيد التسوية = 2 × 50 للمخزن المجرود');
  },
  'فائض في المخزن الثاني': (db) async {
    final w = await _seed(db);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w2, userId: w.userId);
    await w.count(a, 9);
    await db.finalizeAudit(a, surplusUnitCosts: {w.product: 50});
    expect(await w.bal(w.w2), 9);
    expect(await w.bal(w.w1), 10);
    expect(await w.moves(w.w1), 0);
  },
  'مخزن صريح بلا صفّ رصيد ⇒ رصيده صفر (لا لقطة عامة)': (db) async {
    final w = await _seed(db);
    final w3 = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'مخزن ثالث', isActive: const Value(true)));
    final a = await db.createStockAuditForWarehouse(warehouseId: w3, userId: w.userId);
    await w.count(a, 4); // expected المحفوظ = 17 ⇒ لقطة الفرق −13 لا يجوز تطبيقها
    await db.finalizeAudit(a, surplusUnitCosts: {w.product: 50});
    expect(await w.bal(w3), 4);
    expect(await w.bal(w.w1), 10);
    expect(await w.bal(w.w2), 7);
  },
  'مخزن خارج نطاق المستخدم يُرفض ولا تُنشأ جلسة': (db) async {
    final w = await _seed(db);
    await db.into(db.userWarehouseAccess).insert(
        UserWarehouseAccessCompanion.insert(userId: w.userId, warehouseId: w.w1));
    final before = await w.audits();
    await expectLater(
      db.createStockAuditForWarehouse(warehouseId: w.w2, userId: w.userId),
      throwsA(isA<StockAuditWarehouseOutOfScope>()),
    );
    expect(await w.audits(), before);
    // داخل النطاق يمرّ.
    final ok = await db.createStockAuditForWarehouse(warehouseId: w.w1, userId: w.userId);
    expect(ok, greaterThan(0));
  },
  'اعتماد جلسة مخزنها خارج النطاق يُرفض ولا يُسوّى شيء': (db) async {
    final w = await _seed(db);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w2, userId: w.userId);
    await w.count(a, 1);
    await db.into(db.userWarehouseAccess).insert(
        UserWarehouseAccessCompanion.insert(userId: w.userId, warehouseId: w.w1));
    await expectLater(
      db.finalizeStockAuditForUser(a, userId: w.userId),
      throwsA(isA<StockAuditWarehouseOutOfScope>()),
    );
    expect(await w.bal(w.w2), 7);
    expect((await (db.select(db.stockAudits)..where((x) => x.id.equals(a))).getSingle()).status, 'open');
  },
  'جلسة قديمة بلا مخزن تسوّي الافتراضي كما كانت': (db) async {
    final w = await _seed(db);
    final a = await db.createStockAudit(userId: w.userId);
    expect((await (db.select(db.stockAudits)..where((x) => x.id.equals(a))).getSingle()).warehouseId,
        isNull);
    await w.count(a, 6);
    await db.finalizeAudit(a);
    expect(await w.bal(w.w1), 6);
    expect(await w.bal(w.w2), 7);
  },
  'مستودع الواجهة (المستودع) يحمل المخزن الافتراضي في الجلسة الجديدة': (db) async {
    final w = await _seed(db);
    final a = await InventoryRepositoryImpl(db).createStockAudit(userId: w.userId);
    expect((await (db.select(db.stockAudits)..where((x) => x.id.equals(a))).getSingle()).warehouseId,
        w.w1,
        reason: 'لا جلسة جديدة بلا مخزن');
  },
  'معاينة الفروق: القيمة = الكمية × التكلفة وتطابق قيد الاعتماد': (db) async {
    final w = await _seed(db);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w2, userId: w.userId);
    await w.count(a, 4); // عجز 3 × 50 = 150
    final pv = await db.previewStockAudit(a);
    expect(pv.warehouseId, w.w2);
    expect(pv.lines.single.systemQuantity, 7);
    expect(pv.lines.single.difference, -3);
    expect(pv.lines.single.unitCost, 50);
    expect(pv.lines.single.value, closeTo(-150, 0.001));
    expect(pv.shrinkageValue, closeTo(150, 0.001));
    expect(pv.netValue, closeTo(-150, 0.001));
    // المعاينة لا تكتب شيئاً.
    expect(await w.bal(w.w2), 7);
    expect(await w.moves(w.w2), 0);
    await db.finalizeAudit(a);
    expect(await _auditJournalDebit(db, a), closeTo(pv.shrinkageValue, 0.001),
        reason: 'قيمة المعاينة = قيد التسوية');
  },
  'معاينة تعكس حركة بين العدّ والمعاينة (الفرق لحظة الاعتماد)': (db) async {
    final w = await _seed(db);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w2, userId: w.userId);
    await w.count(a, 5);
    await db.adjustStock(
        productId: w.product, warehouseId: w.w2, quantity: -2, type: 'out');
    final pv = await db.previewStockAudit(a);
    expect(pv.lines.single.systemQuantity, 5);
    expect(pv.lines.single.difference, 0);
    expect(pv.netValue, 0);
  },
};
