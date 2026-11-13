import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/daos/manufacturing_allocation.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/manufacturing_permission_gate.dart';

/// QA #10 — دورة التصنيع من البداية إلى النهاية على قاعدة بيانات حقيقية:
/// وصفة بمكوّنين ← أمر ← بدء (فحص مخزون المخزن) ← إكمال (مخزون/قيد/تكلفة) ←
/// إلغاء مسودة ← تكلفة على أمر مغلق ← توزيع شهري مرتين ← صلاحيات.
void main() {
  late AppDatabase db;
  late int wh;
  late int r1;
  late int r2;
  late int fin;

  Future<int> product(String code, {double cost = 0, double sale = 0}) =>
      db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: code,
        costPrice: Value(cost),
        salePrice: Value(sale),
        trackInventory: const Value(true),
      ));

  Future<double> whQty(int productId, int warehouseId) async {
    final r = await db.customSelect(
      'SELECT quantity FROM inventory_balances WHERE product_id = ? AND warehouse_id = ?',
      variables: [Variable(productId), Variable(warehouseId)],
    ).getSingleOrNull();
    return (r?.data['quantity'] as num?)?.toDouble() ?? 0;
  }

  Future<String> status(int orderId) async => (await (db.select(db.manufacturingOrders)
            ..where((o) => o.id.equals(orderId)))
          .getSingle())
      .status;

  Future<int> bom2() => db.createBOM(
        finishedProductId: fin,
        bomCode: 'P-BOM',
        expectedQuantity: 1,
        overheadPercent: 10,
        profitPercent: 20,
        components: [
          {'rawMaterialId': r1, 'quantity': 2.0, 'quantityInBase': 1.0, 'wastagePercent': 5.0, 'unit': 'قطعة'},
          {'rawMaterialId': r2, 'quantity': 1.0, 'quantityInBase': 1.0, 'unit': 'قطعة'},
        ],
      );

  Future<int> order(int bomId, {double qty = 10, int? warehouse}) => db.createManufacturingOrder(
        bomId: bomId,
        orderedQty: qty,
        warehouseId: warehouse ?? wh,
        startDate: DateTime.now(),
      );

  setUp(() async {
    db = AppDatabase.forTesting();
    wh = (await db.getDefaultWarehouse())!.id;
    r1 = await product('R1', cost: 10);
    r2 = await product('R2', cost: 4);
    fin = await product('P', sale: 100);
    await db.adjustStock(productId: r1, warehouseId: wh, quantity: 100, type: 'opening', unitCost: 10);
    await db.adjustStock(productId: r2, warehouseId: wh, quantity: 100, type: 'opening', unitCost: 4);
  });
  tearDown(() => db.close());

  test('وصفة بمكوّنين: الحفظ والتحرير يحفظان المكوّنين والتحميل والربح والهالك', () async {
    final id = await bom2();
    expect((await db.getBOMComponents(id)), hasLength(2));
    // تحرير كما يفعل المحرر: يمرّر كل المكوّنات والنسب
    await db.updateBOM(
      bomId: id,
      finishedProductId: fin,
      bomCode: 'P-BOM',
      expectedQuantity: 1,
      overheadPercent: 10,
      profitPercent: 20,
      components: [
        {'rawMaterialId': r1, 'quantity': 3.0, 'quantityInBase': 1.0, 'wastagePercent': 5.0, 'unit': 'قطعة'},
        {'rawMaterialId': r2, 'quantity': 1.0, 'quantityInBase': 1.0, 'wastagePercent': 0.0, 'unit': 'قطعة'},
      ],
    );
    final comps = await db.getBOMComponents(id);
    expect(comps, hasLength(2));
    expect(comps.firstWhere((c) => c.rawMaterialId == r1).quantity, 3.0);
    expect(comps.firstWhere((c) => c.rawMaterialId == r1).wastagePercent, 5.0);
    final h = await db.customSelect('SELECT overhead_percent, profit_percent FROM bill_of_materials WHERE id = ?', variables: [Variable(id)]).getSingle();
    expect((h.data['overhead_percent'] as num).toDouble(), 10);
    expect((h.data['profit_percent'] as num).toDouble(), 20);
  });

  test('أمر ← بدء ← إكمال: مخزون وقيد وتكلفة', () async {
    final o = await order(await bom2());
    expect(await status(o), 'draft');
    await db.startProduction(o);
    // r1: 2 × 10 × 1.05 = 21 ؛ r2: 1 × 10 = 10
    expect(await whQty(r1, wh), closeTo(79, 1e-9));
    expect(await whQty(r2, wh), closeTo(90, 1e-9));
    expect(await status(o), 'in_progress');
    await db.completeProduction(o, actualProducedQty: 10);
    expect(await status(o), 'completed');
    expect(await whQty(fin, wh), 10);
    // خامات: 21×10 + 10×4 = 250 + تحميل 10% من القائمة (25) = 275 ← 27.5/وحدة
    final p = await db.getProductById(fin);
    expect(p!.costPrice, closeTo(27.5, 1e-6));
    final wip = await db.customSelect(
      '''SELECT COALESCE(SUM(l.debit),0)-COALESCE(SUM(l.credit),0) AS n FROM journal_entry_lines l
         JOIN journal_entries e ON e.id = l.entry_id
         JOIN accounts a ON a.id = l.account_id
         WHERE e.reference_id = ? AND a.code = '1133' ''',
      variables: [Variable(o)],
    ).getSingle();
    expect((wip.data['n'] as num).toDouble(), closeTo(0, 1e-6));
  });

  test('فحص المخزون بحسب مخزن الأمر لا المجموع الكلي', () async {
    final other = await db.insertWarehouse(WarehousesCompanion.insert(name: 'مخزن ثانٍ'));
    final bomId = await bom2();
    final o = await order(bomId, warehouse: other); // المخزن الثاني بلا رصيد
    await expectLater(db.startProduction(o), throwsA(isA<Exception>()));
    expect(await status(o), 'draft');
    expect(await whQty(r1, wh), 100); // لم يُصرف شيء
  });

  test('غياب حساب الصرف يوقف البدء صراحةً بلا صرف مخزون', () async {
    final o = await order(await bom2());
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await (db.delete(db.accounts)..where((a) => a.code.equals('1133'))).go();
    await db.customStatement('PRAGMA foreign_keys = ON');
    await expectLater(db.startProduction(o), throwsA(predicate((e) => e.toString().contains('غير موجودة'))));
    expect(await status(o), 'draft');
    expect(await whQty(r1, wh), 100);
  });

  test('إلغاء مسودة بلا أثر؛ إلغاء قيد التنفيذ يُرجع الخامات', () async {
    final bomId = await bom2();
    final draft = await order(bomId);
    await db.reverseManufacturingOrder(draft);
    expect(await status(draft), 'cancelled');
    expect(await whQty(r1, wh), 100);

    final o = await order(bomId);
    await db.startProduction(o);
    expect(await whQty(r1, wh), lessThan(100));
    await db.reverseManufacturingOrder(o);
    expect(await status(o), 'cancelled');
    expect(await whQty(r1, wh), closeTo(100, 1e-9));
    expect(await whQty(r2, wh), closeTo(100, 1e-9));
  });

  test('المكتمل لا يُعكس (قرار طبقة البيانات)', () async {
    final o = await order(await bom2());
    await db.startProduction(o);
    await db.completeProduction(o, actualProducedQty: 10);
    await expectLater(db.reverseManufacturingOrder(o), throwsA(isA<Exception>()));
    expect(await status(o), 'completed');
  });

  test('التكلفة الإضافية مرفوضة على أمر مكتمل/ملغى ومقبولة على المسودة', () async {
    final bomId = await bom2();
    final o = await order(bomId);
    await db.addMfgOrderCost(orderId: o, costType: 'labor', description: 'عمالة', amount: 5);
    await db.startProduction(o);
    await db.completeProduction(o, actualProducedQty: 10);
    await expectLater(
      db.addMfgOrderCost(orderId: o, costType: 'labor', description: 'متأخرة', amount: 5),
      throwsA(predicate((e) => e.toString().contains('مكتمل'))),
    );
    final c = await order(bomId);
    await db.reverseManufacturingOrder(c);
    await expectLater(
      db.addMfgOrderCost(orderId: c, costType: 'labor', description: 'x', amount: 1),
      throwsA(isA<Exception>()),
    );
    // الإكمال أضاف سطر التحميل الآلي فقط؛ لا سطر «متأخرة»\n    expect((await db.getMfgOrderCosts(o)).where((c) => c.description == 'متأخرة'), isEmpty);
  });

  test('التوزيع الشهري مرتين = مرة واحدة', () async {
    final o = await order(await bom2());
    final cat = await db.createExpenseCategory(name: 'إيجار مصنع', allocationMethod: 'fixed_monthly', isProductionRelated: true);
    await db.recordExpense(categoryId: cat, amount: 300, expenseDate: DateTime.now(), userId: 1);
    final first = await db.allocateMonthlyExpenses(month: DateTime.now());
    expect(first, 1);
    final again = await db.allocateMonthlyExpenses(month: DateTime.now());
    expect(again, 0);
    final costs = await db.getMfgOrderCosts(o);
    expect(costs, hasLength(1));
    expect(costs.single.amount, 300);
  });

  group('الصلاحيات — manufacturing_manage قبل أي أثر', () {
    PermissionGatedManufacturingRepository repo(Set<String> granted) =>
        PermissionGatedManufacturingRepository(db, (code) async => granted.contains(code));

    test('manufacturing_view وحدها لا تغيّر شيئاً', () async {
      final bomId = await bom2();
      final viewOnly = repo({PermissionCodes.manufacturingView});
      Matcher denied() => throwsA(isA<PermissionDeniedException>());
      await expectLater(viewOnly.createManufacturingOrder(bomId: bomId, orderedQty: 1, warehouseId: wh, startDate: DateTime.now()), denied());
      final o = await order(bomId);
      await expectLater(viewOnly.startProduction(o), denied());
      await expectLater(viewOnly.completeProduction(o, actualProducedQty: 1), denied());
      await expectLater(viewOnly.cancelManufacturingOrder(o), denied());
      await expectLater(viewOnly.reverseManufacturingOrder(o), denied());
      await expectLater(viewOnly.addMfgOrderCost(orderId: o, costType: 'labor', description: 'x', amount: 1), denied());
      await expectLater(viewOnly.allocateMonthlyExpenses(month: DateTime.now()), denied());
      await expectLater(viewOnly.updateBOM(bomId: bomId, finishedProductId: fin, bomCode: 'X', components: const []), denied());
      expect(await status(o), 'draft');
      expect(await whQty(r1, wh), 100);
      expect(await db.getBOMComponents(bomId), hasLength(2));
    });

    test('manufacturing_manage يسمح بالدورة كاملة', () async {
      final manage = repo({PermissionCodes.manufacturingManage});
      final bomId = await bom2();
      final o = await manage.createManufacturingOrder(bomId: bomId, orderedQty: 2, warehouseId: wh, startDate: DateTime.now());
      await manage.startProduction(o);
      await manage.completeProduction(o, actualProducedQty: 2);
      expect(await status(o), 'completed');
    });

    test('بلا أي صلاحية (جلسة غير موقّعة) يُرفض', () async {
      final none = repo({});
      await expectLater(
        none.createManufacturingOrder(bomId: await bom2(), orderedQty: 1, warehouseId: wh, startDate: DateTime.now()),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });
}
