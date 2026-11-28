// قرار المحاسب 2026-11-28 م5: «بعد الإقفال الشهري أو السنوي يُمنع إضافة أو تعديل
// أو حذف أي حركة مالية أو مخزنية في الفترة المقفلة، حتى للمدير». كان
// `adjustStock` يفحص الشهر المقفل في accounting_periods وحده ولا يفحص السنة
// المالية المقفلة (fiscal_years.is_closed)، فتمرّ حركة المخزون في سنة مقفلة إن لم
// يُقفل الشهر نفسه. قرار: فحص السنة المقفلة فقط (isClosed) **دون اشتراط وجود سنة
// مالية** — فلا تنكسر قواعد اختبار/تثبيتات بلا سنة تغطي التاريخ.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int product;
  late int warehouse;

  setUp(() async {
    db = AppDatabase.forTesting();
    warehouse = (await db.getDefaultWarehouse())!.id;
    product = await db.insertProduct(ProductsCompanion.insert(
      code: 'INV-GATE',
      name: 'صنف بوابة المخزون',
      salePrice: const Value(100),
      costPrice: const Value(60),
      trackInventory: const Value(true),
    ));
  });
  tearDown(() => db.close());

  Future<void> receive(double q, {DateTime? at}) => db.adjustStock(
      productId: product,
      warehouseId: warehouse,
      quantity: q,
      type: 'in',
      unitCost: 60,
      notes: 'بوابة',
      movementDate: at);

  Future<int> movements() async => ((await db
              .customSelect('select count(*) c from stock_movements')
              .getSingle())
          .data['c'] as num)
      .toInt();

  Future<double> stock() async => (await db.getProductById(product))!.currentStock;

  Matcher closedMsg() => throwsA(predicate((e) =>
      e.toString().contains('لا يمكن تعديل المخزون في فترة محاسبية مغلقة')));

  test('001 فترة مفتوحة ⇒ تمرّ', () async {
    await receive(5);
    expect(await stock(), 5);
    expect(await movements(), 1);
  });

  test('002 شهر مقفل ⇒ مرفوض كما كان بلا أثر', () async {
    final now = DateTime.now();
    await (db.update(db.accountingPeriods)
          ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    await expectLater(receive(5), closedMsg());
    expect(await stock(), 0);
    expect(await movements(), 0);
  });

  test('003 سنة مالية مقفلة والشهر غير مقفل في accounting_periods ⇒ مرفوض (كانت تمرّ)', () async {
    final now = DateTime.now();
    final fy = (await db.getFiscalYearByDate(now))!;
    await (db.update(db.fiscalYears)..where((f) => f.id.equals(fy.id)))
        .write(const FiscalYearsCompanion(isClosed: Value(true)));
    final month = await (db.select(db.accountingPeriods)
          ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
        .get();
    expect(month.every((p) => !p.isClosed), isTrue, reason: 'الشهر غير مقفل');

    await expectLater(receive(5), closedMsg());
    await expectLater(receive(5, at: DateTime(now.year, 1, 15)), closedMsg());
    expect(await stock(), 0);
    expect(await movements(), 0);
  });

  test('004 تاريخ حركة بلا سنة مالية تغطيه ⇒ يمرّ (قرار: لا اشتراط وجود سنة)', () async {
    expect(await db.getFiscalYearByDate(DateTime(2001, 5, 5)), isNull);
    await receive(3, at: DateTime(2001, 5, 5));
    expect(await stock(), 3);
  });
}
