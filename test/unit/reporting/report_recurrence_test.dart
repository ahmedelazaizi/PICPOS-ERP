// «ت11» — مواعيد الجدولة بساعة الحائط.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

void main() {
  const eight = 8 * 60;

  test('يومي: اليوم إن لم يفت وقته، وإلا غداً', () {
    const r = ReportRecurrence(
        frequency: ReportFrequency.daily, minuteOfDay: eight);
    expect(r.after(DateTime(2026, 12, 27, 7, 59, 59)),
        DateTime(2026, 12, 27, 8));
    // الموعد نفسه ليس بعد نفسه، وإلا تكرر بلا نهاية.
    expect(r.after(DateTime(2026, 12, 27, 8)), DateTime(2026, 12, 28, 8));
    expect(r.after(DateTime(2026, 12, 31, 9)), DateTime(2027, 1, 1, 8));
  });

  test('أسبوعي: أقرب يوم مختار', () {
    const r = ReportRecurrence(
      frequency: ReportFrequency.weekly,
      minuteOfDay: eight,
      weekdays: {DateTime.saturday, DateTime.wednesday},
    );
    // 27-12-2026 أحد.
    expect(r.after(DateTime(2026, 12, 27, 9)), DateTime(2026, 12, 30, 8));
    expect(r.after(DateTime(2026, 12, 30, 9)), DateTime(2027, 1, 2, 8));
  });

  test('شهري: يوم 31 في شهر أقصر = آخره، ولا يُتخطى الشهر', () {
    const r = ReportRecurrence(
        frequency: ReportFrequency.monthly, minuteOfDay: eight, monthDay: 31);
    expect(r.after(DateTime(2027, 1, 31, 9)), DateTime(2027, 2, 28, 8));
    expect(r.after(DateTime(2027, 2, 28, 9)), DateTime(2027, 3, 31, 8));
    expect(r.after(DateTime(2028, 2, 1)), DateTime(2028, 2, 29, 8));
  });

  test('قيم لا موعد لها غير صالحة', () {
    bool valid(ReportFrequency f, {int minute = 0, Set<int> days = const {}, int day = 1}) =>
        ReportRecurrence(
                frequency: f, minuteOfDay: minute, weekdays: days, monthDay: day)
            .isValid;
    expect(valid(ReportFrequency.daily, minute: 1439), isTrue);
    expect(valid(ReportFrequency.daily, minute: 1440), isFalse);
    expect(valid(ReportFrequency.daily, minute: -1), isFalse);
    expect(valid(ReportFrequency.weekly), isFalse);
    expect(valid(ReportFrequency.weekly, days: {8}), isFalse);
    expect(valid(ReportFrequency.monthly, day: 32), isFalse);
    expect(valid(ReportFrequency.monthly, day: 0), isFalse);
  });
}
