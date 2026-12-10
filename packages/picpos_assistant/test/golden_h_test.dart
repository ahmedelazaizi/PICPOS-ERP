// ملف golden_h.jsonl: تعارض بطاقتَي التقرير الجديدتين (نشاط المستخدمين، سجل
// العمليات) مع بطاقة الشاشة القائمة `screen.activity_log`. سؤال «أين» يذهب
// إلى الشاشة، وسؤال الفترة يذهب إلى بطاقة التقرير بإجرائها؛ ولا يهبط جوابٌ
// صحيح إلى «لا أعرف» بسبب تقارب البطاقتين في الكلمات المفتاحية.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

void main() {
  late KbIndex index;
  late LocalRetrievalEngine engine;
  late List<GoldenQuestion> qs;
  late AssistantContext ctx;
  setUpAll(() {
    index =
        KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(index);
    qs = parseGolden(File('eval/golden_h.jsonl').readAsStringSync());
    ctx = AssistantContext(
      currentScreenId: null,
      userPermissions: goldenPermissions('admin', index),
      now: kGoldenNow,
    );
  });

  test('أربع عشرة سؤالاً بالأربع لهجات: أسئلة «أين» وأسئلة فترة', () {
    expect(qs.length, greaterThanOrEqualTo(14));
    for (final d in kGoldenDialects) {
      expect(qs.where((q) => q.dialect == d).length, greaterThanOrEqualTo(2),
          reason: d);
    }
    expect(qs.where((q) => q.expect.contains('screen.activity_log')).length,
        greaterThanOrEqualTo(8));
    expect(qs.where((q) => q.action != null).length, greaterThanOrEqualTo(5));
  });

  test('كلها صحيحة 100% بما فيها معاملات الإجراء', () {
    final report = runGolden(engine, qs);
    expect(report.failures, isEmpty, reason: report.format());
    expect(report.overall.outcomeRate, 1.0);
  });

  test('«أين أطّلع على سجل نشاط المستخدمين؟» جوابٌ بشاشة السجل لا «لا أعرف»', () {
    final a = engine.answer('أين أطّلع على سجل نشاط المستخدمين؟', ctx);
    expect(a.isUnknown, isFalse);
    expect(a.confidence, greaterThan(0));
    expect(a.citations.first.cardId, 'screen.activity_log');
  });

  test('هامش الجواب المباشر: الشاشة تتقدم على بطاقة التقرير بنسبة الهامش', () {
    final ranked =
        engine.rank('أين أطّلع على سجل نشاط المستخدمين؟', ctx);
    expect(ranked.first.card.id, 'screen.activity_log');
    expect(ranked[1].card.id, 'report.user_activity_period');
    expect(ranked[1].rankScore / ranked.first.rankScore,
        lessThanOrEqualTo(kRunnerUpRatio));
    expect(decideTier(ranked), AnswerTier.direct);
  });

  test('اسم التقرير وحده (بلا «سجل» ولا فترة) يبقى لبطاقة التقرير', () {
    final ranked = engine.rank('نشاط المستخدمين', ctx);
    expect(ranked.first.card.id, 'report.user_activity_period');
  });

  test('سؤال الفترة يعطي زراً بالتقرير الصحيح وفترته', () {
    final ua = engine.answer('نشاط المستخدمين لشهر مارس', ctx);
    expect(ua.citations.first.cardId, 'report.user_activity_period');
    expect(ua.action!.reportId, 'u_activity');
    final log = engine.answer('سجل العمليات من 1/3/2026 إلى 10/3/2026', ctx);
    expect(log.citations.first.cardId, 'report.activity_log_period');
    expect(log.action!.screenRef, 'activityLog');
  });
}
