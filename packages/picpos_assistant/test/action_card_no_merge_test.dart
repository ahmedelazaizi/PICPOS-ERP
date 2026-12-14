// DEFECT-310: جواب بطاقة تحمل `action` هو الإجراء بخطواته، فلا تُدمج معه بطاقة
// ثانية («انظر أيضاً») ولا يُدرج عنوانها كخطوة فاصلة بين خطواته.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

void main() {
  late KbIndex index;
  late LocalRetrievalEngine engine;
  setUpAll(() {
    index =
        KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(index);
  });

  AssistantContext admin() => AssistantContext(
        userPermissions: goldenPermissions('admin', index),
        now: DateTime(2026, 3, 18),
      );

  void expectSingleCard(String q, String cardId) {
    final a = engine.answer(q, admin());
    expect(a.citations.map((c) => c.cardId), [cardId], reason: q);
    expect(a.text.contains('انظر أيضاً'), isFalse, reason: q);
    final own = index.byId(cardId)!.steps;
    expect(a.steps, own, reason: q);
    expect(a.steps.where((s) => s.startsWith('— ')), isEmpty, reason: q);
  }

  group('بطاقة بإجراء ⇒ بطاقة واحدة بخطواتها وحدها', () {
    for (final q in [
      'كشف حساب عميل نقدي من 1/10/2026 الى 9/12/2026',
      'كشف حساب عميل نقدي من بداية 1/10/2026 الى 9/12/2026',
      'كشف حساب عميل نقدي من 2026-10-01 الى 2026-12-09',
      'افتح كشف حساب العميل',
    ]) {
      test(q, () => expectSingleCard(q, 'report.customer_statement'));
    }
    test('المورد',
        () => expectSingleCard('كشف حساب المورد شركة النور لشهر مارس',
            'report.supplier_statement'));
  });

  test('بطاقة بلا إجراء تبقى تدمج «انظر أيضاً» كما كانت', () {
    // (م-ح-46) كان المثال بطاقة التفعيل الإلكتروني وهي الآن محجوبة؛ مثال بديل
    // من بطاقتين غير محجوبتين بلا إجراء.
    final a = engine.answer('كيف أضيف فرعاً جديداً؟', admin());
    expect(a.citations.map((c) => c.cardId),
        ['proc.add_branch_warehouse', 'proc.link_branch_pc']);
    expect(a.text.contains('انظر أيضاً'), isTrue);
  });

  group('(ب) خطوات مكررة ⇒ لا دمج ولا عنوان بطاقة كخطوة', () {
    Map<String, Object?> card(String id, String kind, String title,
            List<String> steps) =>
        {
          'id': id,
          'kind': kind,
          'title': title,
          'body': 'قفل الشهر المحاسبي من السنوات المالية.',
          'steps': steps,
          'keywords': ['إقفال الشهر المحاسبي', 'قفل الشهر'],
          'requiresPermission': null,
          'screenRef': null,
          'anchors': [
            {'file': 'lib/x.dart', 'symbol': 'x'},
          ],
          'risk': 'low',
          'phase': 1,
          'source': 'manual',
          'scenarios': <String>[],
        };

    LocalRetrievalEngine mini(List<String> second) =>
        LocalRetrievalEngine(KbIndex.parse(encodeKb([
          KbCard.fromJson(card('proc.close_a', 'procedure',
              'كيف أقفل الشهر المحاسبي؟', ['افتح السنوات المالية.', 'اضغط إقفال.'])),
          KbCard.fromJson(
              card('proc.close_b', 'procedure', 'أين أقفل الشهر؟', second)),
        ])));

    AssistantAnswer ask(LocalRetrievalEngine e) => e.answer(
        'كيف أقفل الشهر المحاسبي؟', AssistantContext(now: DateTime(2026, 3, 18)));

    test('أكثر من نصف خطوات الثانية مكرر ⇒ بطاقة واحدة', () {
      final a = ask(mini(['افتح السنوات المالية.', 'اضغط إقفال.', 'خطوة جديدة.']));
      expect(a.citations.map((c) => c.cardId), ['proc.close_a']);
      expect(a.steps.where((s) => s.startsWith('— ')), isEmpty);
      expect(a.text.contains('انظر أيضاً'), isFalse);
    });

    test('خطوات الثانية جديدة ⇒ تُدمج كما كانت', () {
      final a = ask(mini(['خطوة أولى جديدة.', 'خطوة ثانية جديدة.']));
      expect(a.citations.map((c) => c.cardId), ['proc.close_a', 'proc.close_b']);
      expect(a.steps, contains('— أين أقفل الشهر؟:'));
    });
  });

  test('بطاقة «أين أجد» تبقى جوابها الأصلي بلا تغيير', () {
    final a = engine.answer('أين أجد كشف حساب العميل؟', admin());
    expect(a.citations.first.cardId, 'screen.party_statement');
  });
}
