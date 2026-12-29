import '../../../core/i18n/tr.dart';
import '../../../core/utils/time_display.dart';
import '../../../domain/reporting/reporting.dart';
import '../filters/report_filter_bar.dart';

/// أيام الأسبوع بأرقام `DateTime.weekday`، والسبت أولاً.
const List<int> kReportWeekdays = [6, 7, 1, 2, 3, 4, 5];

String reportWeekdayLabel(int weekday) => switch (weekday) {
      DateTime.monday => tr('الاثنين'),
      DateTime.tuesday => tr('الثلاثاء'),
      DateTime.wednesday => tr('الأربعاء'),
      DateTime.thursday => tr('الخميس'),
      DateTime.friday => tr('الجمعة'),
      DateTime.saturday => tr('السبت'),
      _ => tr('الأحد'),
    };

String reportFrequencyLabel(ReportFrequency frequency) => switch (frequency) {
      ReportFrequency.daily => tr('يومي'),
      ReportFrequency.weekly => tr('أسبوعي'),
      ReportFrequency.monthly => tr('شهري'),
    };

String reportClockLabel(int minuteOfDay) =>
    formatClock(DateTime(2000, 1, 1, 0, minuteOfDay));

/// «أسبوعي: السبت، الأربعاء — 08:00».
String reportRecurrenceLabel(ReportRecurrence r) {
  final days = switch (r.frequency) {
    ReportFrequency.daily => '',
    ReportFrequency.weekly => ': ${[
        for (final d in kReportWeekdays)
          if (r.weekdays.contains(d)) reportWeekdayLabel(d),
      ].join('، ')}',
    ReportFrequency.monthly => ': ${reportMonthDayLabel(r.monthDay)}',
  };
  return '${reportFrequencyLabel(r.frequency)}$days — '
      '${reportClockLabel(r.minuteOfDay)}';
}

String reportMonthDayLabel(int day) =>
    day == 31 ? tr('آخر يوم في الشهر') : tr('يوم {day}', {'day': '$day'});

/// الفترات التي تصح لتقرير زمنه [timing]. تقرير الأرصدة يحتاج يوماً واحداً،
/// وتقرير الوضع الحالي لا فترة له.
List<ReportRelativePeriod> reportSchedulePeriods(ReportTiming timing) =>
    switch (timing) {
      ReportTiming.period => ReportRelativePeriod.values,
      ReportTiming.asOf => const [
          ReportRelativePeriod.today,
          ReportRelativePeriod.yesterday,
          ReportRelativePeriod.lastMonth,
        ],
      ReportTiming.current => const [ReportRelativePeriod.today],
    };

String reportSchedulePeriodLabel(
  ReportRelativePeriod period,
  ReportTiming timing,
) =>
    timing == ReportTiming.asOf && period == ReportRelativePeriod.lastMonth
        ? tr('آخر يوم من الشهر الماضي')
        : reportPeriodLabel(period);
