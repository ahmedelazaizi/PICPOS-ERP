// «لايت»: لا يُحجب البيعُ بغياب سنةٍ ماليةٍ — تُنشأ تلقائياً — والقيدُ
// التلقائيُّ يبقى متوازناً. «الكاملة»: السلوكُ القائم (رفضٌ).
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int productId;
  final nextJan1 = DateTime(DateTime.now().year + 1, 1, 1, 9);

  setUp(() async {
    EffectiveEdition.debugOverride = null;
    db = AppDatabase.forTesting();
    await db.setSetting('invoice_edit_policy', 'open');
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'LITE-FY-1',
      name: 'صنف',
      salePrice: const Value(100.0),
      trackInventory: const Value(false),
    ));
  });
  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await db.close();
  });

  Future<int> sell(DateTime date, String no) => db.createSalesInvoice(
        invoiceNumber: no,
        warehouseId: 1,
        userId: 1,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        paid: 100,
        paymentMethod: 'نقدي',
        invoiceDate: date,
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitPrice: 100,
            total: 100,
          ),
        ],
      );

  test('lite: بيع 1 يناير بلا سنة جديدة ينجح وتُنشأ السنةُ وفتراتُها', () async {
    EffectiveEdition.debugOverride = 'lite';
    expect(await db.getFiscalYearByDate(nextJan1), isNull);
    final id = await sell(nextJan1, 'LITE-J1-1');
    expect(id, greaterThan(0));
    final fy = await db.getFiscalYearByDate(nextJan1);
    expect(fy, isNotNull);
    expect(fy!.startDate.year, nextJan1.year);
    final periods = await (db.select(db.accountingPeriods)
          ..where((p) => p.year.equals(nextJan1.year)))
        .get();
    expect(periods, isNotEmpty);
  });

  test('lite: القيدُ التلقائيُّ للبيع يُنشأ ومتوازن', () async {
    EffectiveEdition.debugOverride = 'lite';
    final id = await sell(nextJan1, 'LITE-J1-2');
    final entries = await (db.select(db.journalEntries)
          ..where((j) => j.referenceId.equals(id)))
        .get();
    expect(entries, isNotEmpty);
    for (final e in entries) {
      final lines = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(e.id)))
          .get();
      final d = lines.fold<double>(0, (a, l) => a + l.debit);
      final c = lines.fold<double>(0, (a, l) => a + l.credit);
      expect(d, greaterThan(0));
      expect((d - c).abs(), lessThan(0.005));
    }
  });

  test('lite: تاريخٌ بعيدٌ عن اليوم لا يُنشئ سنةً، والرسالةُ بلا إحالةٍ لشاشة',
      () async {
    EffectiveEdition.debugOverride = 'lite';
    await expectLater(
      sell(DateTime(2001, 1, 1), 'LITE-OLD'),
      throwsA(predicate((e) =>
          e.toString().contains('الدعم') &&
          !e.toString().contains('السنوات المالية'))),
    );
    expect(await db.getFiscalYearByDate(DateTime(2001, 1, 1)), isNull);
  });

  test('full: السلوكُ القائم — رفضٌ بالرسالة القديمة ولا إنشاء', () async {
    EffectiveEdition.debugOverride = 'full';
    await expectLater(
      sell(nextJan1, 'FULL-J1'),
      throwsA(predicate((e) => e.toString().contains('السنوات المالية'))),
    );
    expect(await db.getFiscalYearByDate(nextJan1), isNull);
  });
}