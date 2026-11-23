// DEFECT-106 — applyStockAdjustment (تسوية جرد بكميات فعلية):
//   (1) قيد العجز/الفائض يُقيَّد على حساب مخزون نوع الصنف (خام 1131، تام 1134، عام 1136) لا كله على 1136 (الثابت R11).
//   (2) تسويتان على المستودع نفسه تُنتجان قيدَين: كان المفتاح (inventory_audit، warehouseId) فيبتلع حارس التكرار
//       في createJournalEntry كل تسوية بعد الأولى (المخزون يتغيّر بلا قيد في الأستاذ).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int warehouseId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    warehouseId = (await db.getDefaultWarehouse())!.id;
  });

  tearDown(() => db.close());

  Future<int> seed(String code, String type, {double cost = 2.0, double qty = 100}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: 'صنف $code',
      salePrice: const Value(10),
      costPrice: Value(cost),
      productType: Value(type),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(productId: id, warehouseId: warehouseId, quantity: qty, type: 'in', unitCost: cost, notes: 'seed');
    return id;
  }

  /// صافي (مدين − دائن) لحساب بالرمز من قيود inventory_audit.
  Future<double> auditNet(String code) async {
    final r = await db.customSelect(
      'SELECT COALESCE(SUM(l.debit - l.credit),0) AS n FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
      "WHERE e.reference_type = 'inventory_audit' AND a.code = ?",
      variables: [Variable<String>(code)],
    ).getSingle();
    return (r.data['n'] as num).toDouble();
  }

  Future<int> auditEntryCount() async {
    final r = await db.customSelect("SELECT COUNT(*) AS c FROM journal_entries WHERE reference_type = 'inventory_audit'").getSingle();
    return r.data['c'] as int;
  }

  test('عجز وفائض خام/تام/عام: كلٌّ على حساب نوعه (1131 / 1134 / 1136) بأرقام ثلاث خانات', () async {
    final raw = await seed('R-1', 'raw_material', cost: 2.5);
    final fin = await seed('F-1', 'finished_goods', cost: 4.0);
    final gen = await seed('G-1', 'general', cost: 1.5);
    final rawBook = (await db.getProductById(raw))!.currentStock;
    final finBook = (await db.getProductById(fin))!.currentStock;
    final genBook = (await db.getProductById(gen))!.currentStock;

    // خام: عجز 4 × 2.5 = 10.000 ، تام: فائض 3 × 4.0 = 12.000 ، عام: عجز 2 × 1.5 = 3.000
    await db.applyStockAdjustment(warehouseId, {raw: rawBook - 4, fin: finBook + 3, gen: genBook - 2});

    expect(await auditNet('1131'), closeTo(-10.000, 0.0005), reason: 'عجز الخام يُخفّض 1131');
    expect(await auditNet('1134'), closeTo(12.000, 0.0005), reason: 'فائض التام يرفع 1134');
    expect(await auditNet('1136'), closeTo(-3.000, 0.0005), reason: 'العام وحده على 1136');
  });

  test('تسويتان على المستودع نفسه: قيدان وكلتاهما في الأستاذ (لا ابتلاع بحارس التكرار)', () async {
    final raw = await seed('R-2', 'raw_material', cost: 2.0);
    var book = (await db.getProductById(raw))!.currentStock;

    await db.applyStockAdjustment(warehouseId, {raw: book - 3}); // عجز 3 × 2 = 6.000
    book = (await db.getProductById(raw))!.currentStock;
    await db.applyStockAdjustment(warehouseId, {raw: book - 5}); // عجز 5 × 2 = 10.000

    expect(await auditEntryCount(), 2, reason: 'كل تسوية بقيدها');
    expect(await auditNet('1131'), closeTo(-16.000, 0.0005), reason: 'مجموع التسويتين 6 + 10');
  });
}
