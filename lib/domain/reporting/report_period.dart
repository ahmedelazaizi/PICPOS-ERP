import 'report_rejection.dart';

/// فترة تقرير بالأيام المحلية، ويومها الأخير داخل فيها كاملاً.
///
/// الفترة المقلوبة لا تُبنى أصلاً: المُنشئ يرفضها بـ[ReportRejected]. والقراءة
/// من القاعدة نصف مفتوحة دائماً: `>= start` و`< endExclusive`.
class ReportPeriod {
  ReportPeriod(DateTime from, DateTime to)
      : from = DateTime(from.year, from.month, from.day),
        to = DateTime(to.year, to.month, to.day) {
    if (this.from.isAfter(this.to)) {
      throw ReportRejected(
          const [ReportIssue(ReportIssueCode.invertedPeriod, 'period')]);
    }
  }

  /// أول يوم وآخر يوم، كلاهما بلا وقت.
  final DateTime from;
  final DateTime to;

  DateTime get start => from;
  DateTime get endExclusive => DateTime(to.year, to.month, to.day + 1);

  /// بالتوقيت العالمي كي لا يُنقص التوقيت الصيفي يوماً.
  int get days =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays +
      1;

  bool contains(DateTime moment) =>
      !moment.isBefore(start) && moment.isBefore(endExclusive);

  /// الفترة الملاصقة قبلها بعدد الأيام نفسه.
  ReportPeriod get previous => ReportPeriod(
        DateTime(from.year, from.month, from.day - days),
        DateTime(from.year, from.month, from.day - 1),
      );

  /// التواريخ نفسها من العام السابق؛ و29 فبراير يصير 28.
  ReportPeriod get sameLastYear =>
      ReportPeriod(_yearBefore(from), _yearBefore(to));

  static DateTime _yearBefore(DateTime d) {
    final lastDay = DateTime(d.year - 1, d.month + 1, 0).day;
    return DateTime(d.year - 1, d.month, d.day > lastDay ? lastDay : d.day);
  }

  @override
  bool operator ==(Object other) =>
      other is ReportPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'ReportPeriod($from – $to)';
}

/// الفترات النسبية للقيمة الافتراضية وللجدولة. [code] هو المخزَّن في
/// `report_schedules.relative_period`، فلا يُغيَّر.
///
/// الفترة الجارية تنتهي اليوم لا آخر الأسبوع أو الشهر، كي تُقارَن بأيام مثلها.
enum ReportRelativePeriod {
  today('today'),
  yesterday('yesterday'),
  thisWeek('this_week'),
  lastWeek('last_week'),
  thisMonth('this_month'),
  lastMonth('last_month'),
  thisYear('this_year');

  const ReportRelativePeriod(this.code);

  final String code;

  ReportPeriod resolve(DateTime now) {
    final y = now.year, m = now.month, d = now.day;
    // الأسبوع يبدأ السبت: السبت 0، الأحد 1، … الجمعة 6.
    final intoWeek = (now.weekday + 1) % 7;
    return switch (this) {
      today => ReportPeriod(now, now),
      yesterday => ReportPeriod(DateTime(y, m, d - 1), DateTime(y, m, d - 1)),
      thisWeek => ReportPeriod(DateTime(y, m, d - intoWeek), now),
      lastWeek => ReportPeriod(
          DateTime(y, m, d - intoWeek - 7), DateTime(y, m, d - intoWeek - 1)),
      thisMonth => ReportPeriod(DateTime(y, m), now),
      lastMonth => ReportPeriod(DateTime(y, m - 1), DateTime(y, m, 0)),
      thisYear => ReportPeriod(DateTime(y), now),
    };
  }
}

/// الفترة المرجعية للمقارنة.
enum ReportComparison {
  previousPeriod,
  sameLastYear;

  ReportPeriod referenceFor(ReportPeriod period) => switch (this) {
        previousPeriod => period.previous,
        sameLastYear => period.sameLastYear,
      };
}
