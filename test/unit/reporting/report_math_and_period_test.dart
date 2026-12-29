// ت1: معدّلُ التغير، والمتوسط، والفترة ومقارنتُها.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

void main() {
  group('معدّل التغير', () {
    test('8,000 ← 8,665 = 8.31%', () {
      const change = ReportChange(reference: 8000000, current: 8665000);
      expect(change.difference, 665000);
      expect(change.basisPoints, 831);
      expect(change.text, '8.31%');
    });

    test('المرجعيُّ صفر ← «غير قابلة للاحتساب» لا صفرٌ ولا لانهاية', () {
      const change = ReportChange(reference: 0, current: 8665000);
      expect(change.basisPoints, isNull);
      expect(change.text, 'غير قابلة للاحتساب');
      expect(const ReportChange(reference: 0, current: 0).text,
          'غير قابلة للاحتساب');
    });

    test('الانخفاضُ سالب، والتقريبُ إلى الأبعد عن الصفر', () {
      expect(const ReportChange(reference: 8665000, current: 8000000).text,
          '-7.67%');
      expect(const ReportChange(reference: 100000, current: 0).text, '-100.00%');
      expect(const ReportChange(reference: 100000, current: 100000).text,
          '0.00%');
      expect(const ReportChange(reference: 20000, current: 20001).text, '0.01%');
      expect(const ReportChange(reference: 20000, current: 19999).text,
          '-0.01%');
    });

    test('مرجعي سالب: الإشارة لاتجاه التحسن لا لناتج القسمة', () {
      // خسارة 100 صارت 50 تحسن، وصارت 150 تراجع، وصارت ربحاً 50 تحسن.
      expect(const ReportChange(reference: -100000, current: -50000).text,
          '50.00%');
      expect(const ReportChange(reference: -100000, current: -150000).text,
          '-50.00%');
      expect(const ReportChange(reference: -100000, current: 50000).text,
          '150.00%');
    });
  });

  group('أرقام المرجع بالوحدات الصغرى', () {
    test('متوسط الفاتورة 9,271.550 ÷ 8 = 1,158.944', () {
      expect(divideMinor(9271550, 8), 1158944);
      expect(divideMinor(9271550, 0), isNull);
    });

    test('الهامش 3,412 ÷ 8,530 = 40.00%', () {
      expect(shareBasisPoints(3412000, 8530000), 4000);
      expect(formatBasisPoints(4000), '40.00%');
      expect(shareBasisPoints(1, 0), isNull);
    });
  });

  group('الفترة', () {
    test('من > إلى ← مرفوض', () {
      expect(
          () => ReportPeriod(DateTime(2026, 12, 27), DateTime(2026, 12, 1)),
          throwsA(isA<ReportRejected>().having((e) => e.issues.single.code,
              'code', ReportIssueCode.invertedPeriod)));
    });

    test('اليومُ الواحد مقبول ولو كانت ساعةُ البداية بعد ساعة النهاية', () {
      final p = ReportPeriod(
          DateTime(2026, 12, 27, 18), DateTime(2026, 12, 27, 9));
      expect(p.days, 1);
      expect(p.start, DateTime(2026, 12, 27));
      expect(p.endExclusive, DateTime(2026, 12, 28));
    });

    test('الفترةُ تضمّ يومها الأخير كاملاً', () {
      final p = ReportPeriod(DateTime(2026, 12, 1), DateTime(2026, 12, 27));
      expect(p.days, 27);
      expect(p.contains(DateTime(2026, 12, 27, 23, 59, 59)), isTrue);
      expect(p.contains(DateTime(2026, 12, 28)), isFalse);
      expect(p.contains(DateTime(2026, 12, 1)), isTrue);
      expect(p.contains(DateTime(2026, 11, 30, 23, 59, 59)), isFalse);
    });

    test('الفترة السابقة بالطول نفسه وملاصقة، والمماثلة من العام السابق', () {
      final p = ReportPeriod(DateTime(2026, 12, 1), DateTime(2026, 12, 27));
      expect(p.previous,
          ReportPeriod(DateTime(2026, 11, 4), DateTime(2026, 11, 30)));
      expect(p.sameLastYear,
          ReportPeriod(DateTime(2025, 12, 1), DateTime(2025, 12, 27)));
      // 29 فبراير لا يوجد في العام السابق: آخرُ الشهر لا أولُ مارس.
      expect(
          ReportPeriod(DateTime(2028, 2, 1), DateTime(2028, 2, 29))
              .sameLastYear,
          ReportPeriod(DateTime(2027, 2, 1), DateTime(2027, 2, 28)));
    });

    test('الأسبوع يبدأ السبت: الأربعاء 30-12-2026 ← السبت 26-12', () {
      final now = DateTime(2026, 12, 30, 15, 40);
      expect(ReportRelativePeriod.thisWeek.resolve(now),
          ReportPeriod(DateTime(2026, 12, 26), DateTime(2026, 12, 30)));
      expect(ReportRelativePeriod.lastWeek.resolve(now),
          ReportPeriod(DateTime(2026, 12, 19), DateTime(2026, 12, 25)));
      for (var d = 26; d <= 31; d++) {
        expect(
            ReportRelativePeriod.thisWeek.resolve(DateTime(2026, 12, d)).start,
            DateTime(2026, 12, 26),
            reason: 'يوم $d');
      }
      expect(
          ReportRelativePeriod.thisWeek.resolve(DateTime(2026, 12, 25)).start,
          DateTime(2026, 12, 19));
    });

    test('بقيةُ الفترات النسبية، ورموزُها كما في جدول الجدولة', () {
      final now = DateTime(2026, 1, 5, 1, 30);
      ReportPeriod p(ReportRelativePeriod r) => r.resolve(now);
      expect(p(ReportRelativePeriod.today),
          ReportPeriod(DateTime(2026, 1, 5), DateTime(2026, 1, 5)));
      expect(p(ReportRelativePeriod.yesterday),
          ReportPeriod(DateTime(2026, 1, 4), DateTime(2026, 1, 4)));
      expect(p(ReportRelativePeriod.thisMonth),
          ReportPeriod(DateTime(2026, 1, 1), DateTime(2026, 1, 5)));
      expect(p(ReportRelativePeriod.lastMonth),
          ReportPeriod(DateTime(2025, 12, 1), DateTime(2025, 12, 31)));
      expect(p(ReportRelativePeriod.thisYear),
          ReportPeriod(DateTime(2026, 1, 1), DateTime(2026, 1, 5)));
      expect([for (final r in ReportRelativePeriod.values) r.code], [
        'today', 'yesterday', 'this_week', 'last_week', //
        'this_month', 'last_month', 'this_year',
      ]);
    });
  });
}
