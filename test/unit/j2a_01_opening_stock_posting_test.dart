// ج2-01 / م-ح-47 (أ): قيد رصيد الصنف الافتتاحي لا يُتخطّى بصمت.
//
// قبل الإصلاح كان القيد داخل `runNonFatal` ويُتخطّى إن غاب حساب المخزون أو
// «الأرصدة الافتتاحية» أو كانت التكلفة صفراً، فيُحفظ رصيد مخزني بلا قيد.
// الآن (المسار المحلي): غياب أي حساب يرفض الحركة كلها برسالة عربية ويتراجع
// كل شيء؛ والتكلفة الصفرية تمرّ بـ`zero_cost_policy`؛ والمسار الوارد من
// الأجهزة العميلة (`strictOpeningPosting: false`) يبقى كما كان (لا نكسر المزامنة).
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/opening_stock_posting.dart';

void main() {
  late AppDatabase db;
  late int warehouseId;
  var seq = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    warehouseId = await db.into(db.warehouses).insert(
        WarehousesCompanion.insert(name: 'مخزن ج2-01', isActive: const Value(true)));
  });

  tearDown(() => db.close());

  Future<int> newProduct({double cost = 50}) =>
      db.into(db.products).insert(ProductsCompanion.insert(
            code: 'J201-${++seq}',
            name: 'صنف ج2-01 $seq',
            salePrice: const Value(100.0),
            costPrice: Value(cost),
            trackInventory: const Value(true),
          ));

  Future<void> dropAccountByPurpose(String purpose, String code) async {
    await db.customStatement(
        'DELETE FROM account_mappings WHERE purpose = ?', [purpose]);
    await db.customStatement('DELETE FROM accounts WHERE code = ?', [code]);
  }

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle())
          .read<int>('c');

  Future<void> expectNothingPersisted(int productId) async {
    expect(await count('stock_movements'), 0, reason: 'لا حركة مخزون');
    expect(await count('inventory_balances'), 0, reason: 'لا رصيد مخزن');
    expect(await count('journal_entries'), 0, reason: 'لا قيد');
    final p = await db.getProductById(productId);
    expect(p!.currentStock, 0, reason: 'رصيد الصنف العام لم يتحرك');
  }

  Future<void> opening(int productId, {bool strict = true, double? cost}) =>
      db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 10,
        type: 'opening_stock',
        unitCost: cost,
        strictOpeningPosting: strict,
      );

  test('ربط كامل: قيد افتتاحي متوازن مدين المخزون / دائن الأرصدة الافتتاحية',
      () async {
    final id = await newProduct(cost: 50);
    await opening(id);
    final entries = await db.select(db.journalEntries).get();
    expect(entries, hasLength(1));
    expect(entries.single.referenceType, 'opening_balance');
    final lines = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(entries.single.id)))
        .get();
    expect(lines, hasLength(2));
    final inv = (await db.getAccountByPurpose('inventory'))!;
    final eq = (await db.getAccountByPurpose('opening_equity'))!;
    final dr = lines.singleWhere((l) => l.accountId == inv.id);
    final cr = lines.singleWhere((l) => l.accountId == eq.id);
    expect(dr.debit, closeTo(500, 0.001));
    expect(cr.credit, closeTo(500, 0.001));
    expect(lines.fold<double>(0, (a, l) => a + l.debit),
        closeTo(lines.fold<double>(0, (a, l) => a + l.credit), 0.001));
    expect((await db.getProductById(id))!.currentStock, 10);
    expect(await count('stock_movements'), 1);
  });

  test('غياب «الأرصدة الافتتاحية» يرفض الحركة كلها برسالة عربية ويتراجع كل أثر',
      () async {
    final id = await newProduct(cost: 50);
    await dropAccountByPurpose('opening_equity', '318');
    await expectLater(
      opening(id),
      throwsA(predicate((e) =>
          e.toString().contains('الأرصدة الافتتاحية') &&
          e.toString().contains('غير مربوط'))),
    );
    await expectNothingPersisted(id);
  });

  test('غياب حساب المخزون يرفض الحركة كلها ويتراجع كل أثر', () async {
    final id = await newProduct(cost: 50);
    await dropAccountByPurpose('inventory', '1136');
    await expectLater(
      opening(id),
      throwsA(predicate((e) => e.toString().contains('حساب المخزون غير مربوط'))),
    );
    await expectNothingPersisted(id);
  });

  test('تكلفة صفرية + سياسة المنع (الافتراضية) ترفض الحركة', () async {
    final id = await newProduct(cost: 0);
    await expectLater(
      opening(id),
      throwsA(isA<OpeningStockCostRequiredException>()),
    );
    await expectNothingPersisted(id);
  });

  test('تكلفة صفرية + allow/warn: يُحفظ الرصيد بلا قيد (قيمته صفر)', () async {
    for (final policy in ['allow', 'warn']) {
      await db.setSetting('zero_cost_policy', policy);
      final id = await newProduct(cost: 0);
      await opening(id);
      expect((await db.getProductById(id))!.currentStock, 10, reason: policy);
    }
    expect(await count('journal_entries'), 0);
  });

  test('المسار الوارد (strictOpeningPosting:false) لا يُكسر: حساب غائب ⇒ رصيد بلا قيد كالسابق',
      () async {
    final id = await newProduct(cost: 50);
    await dropAccountByPurpose('opening_equity', '318');
    await opening(id, strict: false);
    expect((await db.getProductById(id))!.currentStock, 10);
    expect(await count('stock_movements'), 1);
    expect(await count('journal_entries'), 0);
  });

  test('المسار الوارد مع التكلفة الصفرية تحت المنع لا يرفض', () async {
    final id = await newProduct(cost: 0);
    await opening(id, strict: false);
    expect((await db.getProductById(id))!.currentStock, 10);
  });
}
