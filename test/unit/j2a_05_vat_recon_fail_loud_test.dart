// ج2-05 / م-ح-55 (أ): تسوية ضريبة المبيعات لا تتخطى مكوّناً فاشلاً بصمت.
// فشل استعلام مرتجعات المشتريات أو قراءة الأستاذ يرفع
// [VatReconciliationException] (تعرضها الشاشة برسالة) بدل رقم ناقص.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/vat_reconciliation_error.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
  });
  tearDown(() => db.close());

  test('بلا فشل: التسوية تعمل كالمعتاد (مرجع المقارنة)', () async {
    final r = await db.getVatReconciliationData(year: 2026, month: 5);
    expect(r.inputVatReturns, 0);
    expect(r.invoiceOutputVat, 0);
  });

  test('فشل استعلام مرتجعات المشتريات يرفع خطأً صريحاً لا رقماً ناقصاً', () async {
    await db.customStatement('DROP TABLE purchase_returns');
    await expectLater(
      db.getVatReconciliationData(year: 2026, month: 5),
      throwsA(predicate((e) =>
          e is VatReconciliationException &&
          e.toString().contains('ضريبة مرتجعات المشتريات') &&
          e.toString().contains('لا تُعرض أرقام ناقصة'))),
    );
  });

  test('فشل قراءة أرصدة الأستاذ يرفع خطأً صريحاً أيضاً', () async {
    await db.customStatement('ALTER TABLE journal_entry_lines RENAME TO jel_gone');
    await expectLater(
      db.getVatReconciliationData(year: 2026, month: 5),
      throwsA(isA<VatReconciliationException>()),
    );
  });
}