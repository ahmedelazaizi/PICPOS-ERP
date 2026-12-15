// م-ح-48 / ج2-03 — فحص تداخل السنة المالية الجديدة يشمل السنوات المقفلة.
//
// كان الفحص يضيف `isClosed = false` فتُقبل سنة جديدة تتقاطع مع سنة مقفلة
// (فترات شهرية ثانية لتواريخ داخل سنة مقفلة). الآن أي سنة غير محذوفة تُحتسب،
// والسنة التالية المتصلة (تبدأ بعد نهاية القائمة) لا تتقاطع فتبقى مقبولة.
import 'package:drift/drift.dart';

import 'database.dart';
// FYA-D / d7: visible to the DAO part files through this already-reached library.
export 'fiscal_year_pending.dart';

/// رفض إنشاء سنة مالية تتداخل مع سنة قائمة (مفتوحة أو مقفلة).
class FiscalYearOverlapException implements Exception {
  const FiscalYearOverlapException(this.message);
  final String message;

  @override
  String toString() => 'Exception: $message';
}

extension FiscalYearOverlap on AppDatabase {
  /// أي سنة غير محذوفة تتقاطع مع [startDate]..[endDate]، مفتوحةً أو مقفلة؛
  /// المفتوحة أولاً ثم الحالية كي تبقى نتيجة الحالات القديمة كما هي.
  Future<FiscalYearData?> findFiscalYearOverlap(
    DateTime startDate,
    DateTime endDate,
  ) {
    final startDay = DateTime(startDate.year, startDate.month, startDate.day);
    final endDay = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999);
    return (select(fiscalYears)
          ..where((f) =>
              f.deletedAt.isNull() &
              f.startDate.isSmallerOrEqual(Variable(endDay)) &
              f.endDate.isBiggerOrEqual(Variable(startDay)))
          ..orderBy([
            (f) => OrderingTerm.asc(f.isClosed),
            (f) => OrderingTerm.desc(f.isCurrent),
          ])
          ..limit(1))
        .getSingleOrNull();
  }

  /// مسار `ensureFiscalYear` (يعيد المعرّف): تتداخل مع مفتوحة ⇒ تُعاد (سلوك
  /// قديم). مع **مقفلة** ⇒ تُعاد فقط إن كانت المدة نفسها، وإلا يُرفض.
  bool fiscalOverlapBlocksReuse(
    FiscalYearData overlap,
    DateTime startDate,
    DateTime endDate,
  ) {
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    final same = day(overlap.startDate) == day(startDate) &&
        day(overlap.endDate) == day(endDate);
    return overlap.isClosed && !same;
  }
}