// «ت0» — فتراتُ أداء الفروع: الأسبوعُ من السبت، والمخصّصةُ تشمل يومها الأخير.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/screens/branch_performance_period.dart';

void main() {
  test('أسبوع الأربعاء 30-12-2026 يبدأ السبت 26-12', () {
    final range = branchPeriodRange('week', DateTime(2026, 12, 30, 15));

    expect(range.from, DateTime(2026, 12, 26));
    expect(range.to, DateTime(2026, 12, 30, 23, 59, 59));
  });

  test('السبتُ يبدأ أسبوعه، والجمعةُ تختم الأسبوع السابق', () {
    expect(branchPeriodRange('week', DateTime(2026, 12, 26)).from,
        DateTime(2026, 12, 26));
    expect(branchPeriodRange('week', DateTime(2026, 12, 25)).from,
        DateTime(2026, 12, 19));
  });

  test('الفترة المخصّصة تشمل يومها الأخير كاملاً', () {
    final range =
        branchCustomRange(DateTime(2026, 12, 1), DateTime(2026, 12, 27));

    expect(range.from, DateTime(2026, 12, 1));
    expect(range.to, DateTime(2026, 12, 27, 23, 59, 59));
  });
}
