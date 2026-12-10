// ملف golden_g.jsonl (دفعة ج4): تقرير الضريبة وأعمار الذمم وسجل العمليات وتقريرا
// عارض التقرير (سلوك العملاء، نشاط المستخدمين) بالأربع لهجات، وفترة كل منها.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

const _c4Cards = <String>{
  'report.tax_period',
  'report.ar_aging',
  'report.activity_log_period',
  'report.customer_behavior_period',
  'report.user_activity_period',
};

void main() {
  late KbIndex index;
  late LocalRetrievalEngine engine;
  late List<GoldenQuestion> qs;
  setUpAll(() {
    index =
        KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(index);
    qs = parseGolden(File('eval/golden_g.jsonl').readAsStringSync());
  });

  test('نحو 30 سؤالاً بالأربع لهجات وفيها سالبٌ وحجبٌ وإجراءات', () {
    expect(qs.length, greaterThanOrEqualTo(25));
    for (final d in kGoldenDialects) {
      expect(qs.where((q) => q.dialect == d).length, greaterThanOrEqualTo(5),
          reason: d);
    }
    expect(qs.where((q) => q.isNegative), isNotEmpty);
    expect(qs.where((q) => q.missing != null).length, greaterThanOrEqualTo(3));
    expect(qs.where((q) => q.action != null).length, greaterThanOrEqualTo(18));
    expect(qs.where((q) => q.action?['kind'] == 'asOf'), isNotEmpty);
  });

  test('كلها صحيحة 100% بما فيها معاملات الإجراء', () {
    final report = runGolden(engine, qs);
    expect(report.failures, isEmpty, reason: report.format());
    expect(report.overall.outcomeRate, 1.0);
  });

  test('البطاقات الخمس: medium، بمراسٍ، وإجراؤها كما تصفه الشاشة', () {
    for (final id in _c4Cards) {
      final c = index.byId(id)!;
      expect(c.risk, KbRisk.medium, reason: id);
      expect(c.anchors, isNotEmpty, reason: id);
      expect(c.action, isNotNull, reason: id);
      expect(c.keywords.length, greaterThanOrEqualTo(10), reason: id);
    }
    expect(index.byId('report.ar_aging')!.action!.accepts, ['asOf']);
    expect(index.byId('report.tax_period')!.action!.reportId, 'tx_main');
    expect(index.byId('report.tax_period')!.requiresPermission, 'reports_taxes');
    expect(index.byId('report.activity_log_period')!.action!.reportId, isNull);
    expect(index.byId('report.activity_log_period')!.requiresPermission,
        'audit_view');
  });

  test('نهايةُ الفترة في المستقبل لا تُقصّ (س3)', () {
    final ctx = AssistantContext(
      currentScreenId: null,
      userPermissions: goldenPermissions('admin', index),
      now: kGoldenNow,
    );
    final tax = engine.answer('تقرير الضريبة لشهر مارس', ctx).action!;
    expect(tax.period!.to, DateTime(2026, 3, 31, 23, 59, 59));
    final aging = engine.answer('أعمار الذمم حتى نهاية الشهر', ctx).action!;
    expect(aging.period!.kind, AssistantPeriodKind.asOf);
    expect(aging.period!.to.day, 31);
  });

  test('بلا فترة في السؤال ⇒ إجراءٌ بلا فترة (الشاشةُ على افتراضها)', () {
    final ctx = AssistantContext(
      currentScreenId: null,
      userPermissions: goldenPermissions('admin', index),
      now: kGoldenNow,
    );
    final a = engine.answer('أعمار الذمم', ctx).action!;
    expect(a.reportId, 'cust_aging');
    expect(a.period, isNull);
  });
}
