// ج2-03 / م-ح-48: فحص تداخل السنة المالية يشمل السنوات المقفلة.
//
// قبل الإصلاح كان `_findEnabledOverlap` يضيف `isClosed = false` فتُقبل سنة
// جديدة تتقاطع مع سنة مقفلة (وفترات شهرية ثانية لتواريخ داخل سنة مقفلة).
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/fiscal_year_overlap.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    EffectiveEdition.debugOverride = null;
    db = AppDatabase.forTesting();
    // سنوات اختبارية بعيدة عن سنة الإعداد الافتراضية.
    await db.customStatement('DELETE FROM accounting_periods');
    await db.customStatement('UPDATE fiscal_years SET deleted_at = ?',
        [DateTime(2001).millisecondsSinceEpoch ~/ 1000]);
  });
  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await db.close();
  });

  Future<int> closedYear(DateTime s, DateTime e, String name) async {
    final id = await db.createFiscalYear(name: name, startDate: s, endDate: e);
    await (db.update(db.fiscalYears)..where((f) => f.id.equals(id)))
        .write(const FiscalYearsCompanion(
            isClosed: Value(true), isCurrent: Value(false)));
    return id;
  }

  test('سنة جديدة تتقاطع مع سنة مقفلة تُرفض برسالة المقفلة ولا تُنشأ', () async {
    await closedYear(DateTime(2040), DateTime(2040, 12, 31), 'مقفلة 2040');
    final before = (await db.getFiscalYears()).length;
    await expectLater(
      db.createFiscalYear(
          name: 'متداخلة',
          startDate: DateTime(2040, 7, 1),
          endDate: DateTime(2041, 6, 30)),
      throwsA(predicate((e) =>
          e.toString().contains('تتداخل') && e.toString().contains('المقفلة'))),
    );
    expect((await db.getFiscalYears()).length, before);
  });

  test('سنة تالية متصلة غير متداخلة بعد مقفلة تُقبل', () async {
    await closedYear(DateTime(2042), DateTime(2042, 12, 31), 'مقفلة 2042');
    final id = await db.createFiscalYear(
        name: 'التالية', startDate: DateTime(2043), endDate: DateTime(2043, 12, 31));
    expect(id, greaterThan(0));
  });

  test('المسار الذي يعيد المعرّف: يرفض التداخل مع مقفلة، ويعيد المقفلة عند تطابق المدة فقط',
      () async {
    final closedId =
        await closedYear(DateTime(2044), DateTime(2044, 12, 31), 'مقفلة 2044');
    await expectLater(
      db.ensureFiscalYear(
          name: 'جزئية',
          startDate: DateTime(2044, 6, 1),
          endDate: DateTime(2045, 5, 31)),
      throwsA(isA<FiscalYearOverlapException>()),
    );
    final same = await db.ensureFiscalYear(
        name: 'نفسها', startDate: DateTime(2044), endDate: DateTime(2044, 12, 31));
    expect(same, closedId);
  });

  test('سنة مفتوحة متداخلة: ensure يعيد معرّفها كما كان (لا تغيير)', () async {
    final id = await db.createFiscalYear(
        name: 'مفتوحة 2046',
        startDate: DateTime(2046),
        endDate: DateTime(2046, 12, 31));
    final again = await db.ensureFiscalYear(
        name: 'x', startDate: DateTime(2046, 3, 1), endDate: DateTime(2047, 2, 28));
    expect(again, id);
  });

  test('لايت: الإنشاء التلقائي لا يُنشئ سنة متداخلة مع مقفلة ويرفض بـ«الدعم»',
      () async {
    EffectiveEdition.debugOverride = 'lite';
    final y = DateTime.now().year + 1;
    await closedYear(DateTime(y, 3, 1), DateTime(y, 6, 30), 'مقفلة جزئية');
    final before = (await db.getFiscalYears()).length;
    await expectLater(
      db.validateFinancialPeriod(DateTime(y, 1, 15), operation: 'بيع'),
      throwsA(predicate((e) => e.toString().contains('الدعم'))),
    );
    expect((await db.getFiscalYears()).length, before,
        reason: 'لا سنة جديدة فوق المقفلة');
  });
}