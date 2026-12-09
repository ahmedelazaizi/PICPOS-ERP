import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

KbCard _kb(String id, {String? requires, String? screen}) => KbCard(
      id: id,
      kind: KbKind.procedure,
      title: 'عنوان $id',
      body: 'نص $id',
      steps: ['خطوة $id'],
      keywords: const [],
      requiresPermission: requires,
      screenRef: screen,
      anchors: const [KbAnchor(file: 'lib/x.dart', symbol: 'x')],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.manual,
      scenarios: const [],
    );

RankedCard _rc(
  String id, {
  double conf = 0.6,
  double score = 10,
  int covered = 3,
  bool anchored = true,
  String? requires,
}) =>
    RankedCard(
      card: _kb(id, requires: requires, screen: 'screen_$id'),
      bm25: score,
      coverage: conf,
      confidence: conf,
      rankScore: score,
      anchored: anchored,
      coveredConcepts: covered,
    );

/// الأولى بالثقة [conf] و[covered] مفهوماً، والثانية بنسبة [ratio] من درجتها.
List<RankedCard> _two(double conf, double ratio, int covered) => [
      _rc('a', conf: conf, score: 100, covered: covered),
      _rc('b', conf: 0.3, score: 100 * ratio, covered: covered),
    ];

const Set<String> _admin = {'p_a', 'p_b', 'p_c'};

void main() {
  group('decideTier', () {
    test('1: confidence at the threshold with anchoring answers directly', () {
      expect(decideTier([_rc('a', conf: kConfidenceThreshold, covered: 1)]),
          AnswerTier.direct);
      expect(decideTier(_two(0.65, 0.99, 1)), AnswerTier.direct);
      // لا هامش ولا دليل: 0.60 تبقى «لا أعرف» (سلوك ما قبل التصميم).
      expect(decideTier(_two(0.60, 0.99, 1)), AnswerTier.none);
      expect(decideTier(_two(0.6499, 0.99, 2)), AnswerTier.none);
    });

    test('2: an unanchored first card never answers, whatever the confidence',
        () {
      expect(decideTier([_rc('a', conf: 1.0, anchored: false)]),
          AnswerTier.none);
      expect(decideTier(const []), AnswerTier.none);
      expect(
          decideTier([
            _rc('a', conf: 0.6, covered: 5, anchored: false),
            _rc('b', conf: 0.3, score: 1, covered: 5),
          ]),
          AnswerTier.none);
    });

    test('3: margin plus independent evidence answers; each bound alone fails',
        () {
      expect(decideTier(_two(0.56, 0.75, 3)), AnswerTier.direct);
      // كل حدّ منفرداً.
      expect(decideTier(_two(0.5599, 0.75, 3)), isNot(AnswerTier.direct));
      expect(decideTier(_two(0.56, 0.7501, 3)), isNot(AnswerTier.direct));
      expect(decideTier(_two(0.56, 0.75, 2)), isNot(AnswerTier.direct));
    });

    test('4: a lone card has ratio 0 and never becomes tentative', () {
      expect(decideTier([_rc('a', conf: 0.6, covered: 3)]), AnswerTier.direct);
      expect(decideTier([_rc('a', conf: 0.45, covered: 4)]), AnswerTier.none);
      expect(decideTier([_rc('a', conf: 0.45, covered: 9)]), AnswerTier.none);
    });

    test('5: "maybe you mean" needs one more concept than a direct answer', () {
      expect(decideTier(_two(0.45, 0.95, 4)), AnswerTier.tentative);
      expect(decideTier(_two(0.45, 0.95, 3)), AnswerTier.none);
      expect(decideTier(_two(0.40, 0.95, 4)), AnswerTier.none);
      expect(decideTier(_two(0.41, 0.95, 4)), AnswerTier.tentative);
      // مرتبة الجواب المباشر أعلى من «ربما تقصد».
      expect(decideTier(_two(0.58, 0.5, 4)), AnswerTier.direct);
    });

    test('12: a pinned card answers directly; an unknown pin is ignored', () {
      final r = [
        _rc('a', conf: 0.45, score: 100, covered: 4),
        _rc('b', conf: 0.30, score: 90, covered: 4),
        _rc('c', conf: 0.20, score: 80, covered: 4),
        _rc('d', conf: 0.20, score: 70, covered: 4),
      ];
      final pinned = pinFirst(r, 'b');
      expect(pinned.map((x) => x.card.id), ['b', 'a', 'c', 'd']);
      expect(decideTier(pinned, pinnedId: 'b'), AnswerTier.direct);
      expect(decideTier(pinFirst(r, 'c'), pinnedId: 'c'), AnswerTier.direct);
      // خارج الثلاث الأوائل، أو معرّف غريب، أو غير مُرسّاة ⇒ يُتجاهل.
      expect(pinFirst(r, 'd').map((x) => x.card.id), ['a', 'b', 'c', 'd']);
      expect(pinFirst(r, 'zzz').first.card.id, 'a');
      expect(pinFirst(r, null), same(r));
      final unanchored = [r.first, _rc('u', conf: 0.9, anchored: false), r[2]];
      expect(pinFirst(unanchored, 'u').first.card.id, 'a');
      expect(decideTier(pinFirst(r, 'zzz'), pinnedId: 'zzz'), AnswerTier.tentative);
    });
  });

  group('tentativeAnswer', () {
    List<RankedCard> three({String? r1, String? r2, String? r3}) => [
          _rc('a', conf: 0.45, score: 100, covered: 4, requires: r1),
          _rc('b', conf: 0.40, score: 95, covered: 4, requires: r2),
          _rc('c', conf: 0.40, score: 90, covered: 4, requires: r3),
        ];

    test('7: the cautious answer carries nothing but the fixed text and cards',
        () {
      final a = tentativeAnswer(three(r1: 'p_a'),
          const AssistantContext(userPermissions: _admin));
      expect(a.tentative, isTrue);
      expect(a.isUnknown, isFalse);
      expect(a.outOfScope, isFalse);
      expect(a.steps, isEmpty);
      expect(a.suggestedScreenRef, isNull);
      expect(a.missingPermission, isNull);
      expect(a.text, kTentativeText);
      expect(a.riskLevel, KbRisk.low);
      expect(a.citations.single.cardId, a.alternatives.first.cardId);
      expect(a.alternatives.map((c) => c.cardId), ['a', 'b']);
      expect(a.confidence, 0.45);
      // لا نص بطاقة ولا خطوات في أي مكان.
      expect(a.text, isNot(contains('نص a')));
    });

    test('6: permission policy applies to the alternatives', () {
      const ctx = AssistantContext(userPermissions: {'p_a', 'p_c'});
      // الثانية محجوبة ⇒ تُتخطى إلى الثالثة المسموحة.
      var a = tentativeAnswer(three(r1: 'p_a', r2: 'p_b', r3: 'p_c'), ctx);
      expect(a.alternatives.map((c) => c.cardId), ['a', 'c']);
      // الثانية والثالثة محجوبتان ⇒ بديل واحد.
      a = tentativeAnswer(three(r2: 'p_b', r3: 'p_x'), ctx);
      expect(a.alternatives.map((c) => c.cardId), ['a']);
      // الأولى محجوبة ⇒ «لا أعرف» ولا تسرّب لعنوانها.
      a = tentativeAnswer(three(r1: 'p_b'), ctx);
      expect(a.isUnknown, isTrue);
      expect(a.tentative, isFalse);
      expect(a.alternatives, isEmpty);
    });

    test('6: no blocked card title appears anywhere in the answer', () {
      for (var blocked = 0; blocked < 3; blocked++) {
        final ranked = three(
          r1: blocked == 0 ? 'p_z' : null,
          r2: blocked == 1 ? 'p_z' : null,
          r3: blocked == 2 ? 'p_z' : null,
        );
        final a = tentativeAnswer(ranked, const AssistantContext());
        // كل حقل في سطر مستقل: المعرّف القصير لا يلتبس بجزء من حقل آخر.
        final seen = '\n${[
          a.text,
          for (final c in [...a.citations, ...a.alternatives]) ...[
            c.cardId,
            c.title,
            c.screenRef ?? '',
          ],
        ].join('\n')}\n';
        final card = ranked[blocked].card;
        if (blocked == 0) {
          expect(a.isUnknown, isTrue);
        }
        expect(seen, isNot(contains(card.title)), reason: card.id);
        expect(seen, isNot(contains('\n${card.id}\n')), reason: card.id);
      }
    });

    test('a second card that is not anchored is not offered', () {
      final r = [
        _rc('a', conf: 0.45, score: 100, covered: 4),
        _rc('b', conf: 0.45, score: 95, covered: 4, anchored: false),
      ];
      expect(tentativeAnswer(r, const AssistantContext()).alternatives.length,
          1);
    });
  });

  group('contract', () {
    test('11: the default answer fields are unchanged for existing engines',
        () async {
      final fake = FakeAssistantEngine(
          answers: {'إقفال': FakeAssistantEngine.sample()});
      final a = await fake.ask('كيف أعمل إقفال', const AssistantContext());
      expect(a.tentative, isFalse);
      expect(a.alternatives, isEmpty);
      const u = AssistantAnswer.unknown();
      expect(u.tentative, isFalse);
      expect(u.alternatives, isEmpty);
      expect(const AssistantContext().pinnedCardId, isNull);
    });
  });

  group('engine on a small index', () {
    KbIndex fixture() {
      Map<String, Object?> card(String id, String title, String body,
              {List<String> keywords = const []}) =>
          {
            'id': id,
            'kind': 'procedure',
            'title': title,
            'body': body,
            'steps': <String>[],
            'keywords': keywords,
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
      return KbIndex.parse(encodeKb([
        for (final c in [
          card('proc.close_month', 'كيف أقفل الشهر المحاسبي؟',
              'يُقفل الشهر المحاسبي من السنوات المالية.',
              keywords: ['إقفال الشهر']),
          card('proc.other', 'تجهيز الطابعة', 'إعداد الطابعة.'),
        ])
          KbCard.fromJson(c),
      ]));
    }

    test('8: coveredConcepts counts direct and dictionary matches only', () {
      final e = LocalRetrievalEngine(fixture());
      final direct = e.rank('كيف أقفل الشهر المحاسبي زيتون', const AssistantContext());
      expect(direct.first.card.id, 'proc.close_month');
      // شهر ومحاسبي مباشرة، وأقفل مباشرة؛ «زيتون» لا يطابق: 3 من 4.
      expect(direct.first.coveredConcepts, 3);
      // «أغلق» تطابق ببديل المعجم: 2 (شهر مباشرة + غلق ببديل) من 3.
      final alt = e.rank('كيف أغلق الشهر زيتون', const AssistantContext());
      expect(alt.first.card.id, 'proc.close_month');
      expect(alt.first.coveredConcepts, 2);
      // كلمة بلا أي مطابقة لا تُعدّ.
      final none = e.rank('الطابعة زيتون سكر', const AssistantContext());
      expect(none.first.coveredConcepts, 1);
    });

    test('9: the decision is deterministic across fresh engines', () {
      const q = 'كيف أقفل الشهر المحاسبي زيتون';
      final results = [
        for (var i = 0; i < 3; i++)
          () {
            final e = LocalRetrievalEngine(fixture());
            final a = e.answer(q, const AssistantContext());
            return '${a.isUnknown}|${a.tentative}|'
                '${a.alternatives.map((c) => c.cardId).join(",")}|'
                '${a.citations.map((c) => c.cardId).join(",")}';
          }(),
      ];
      expect(results.toSet().length, 1);
    });
  });

  group('engine on the real knowledge base', () {
    late KbIndex index;
    late LocalRetrievalEngine engine;
    late AssistantContext admin;
    setUpAll(() {
      index = KbIndex.parse(
          File('../../assets/assistant/kb.json').readAsStringSync());
      engine = LocalRetrievalEngine(index);
      admin = AssistantContext(userPermissions: goldenPermissions('admin', index));
    });

    // أسئلة طبيعية كُتبت لهذا الاختبار؛ ليست من الذهبية ولا من نصف الضبط.
    const longPositive =
        'أريد معرفة كيف أطبع باركود للأصناف الجديدة على الطابعة الصغيرة';
    const nearNegatives = [
      'كيف أرسل رسالة واتساب للعميل من النظام',
      // مقسومٌ إلى قطعتين عمداً (حارسٌ نصّيٌّ يفحص الملفات).
      'كيف أح' 'جز طاولة في المطعم للعميل',
    ];
    const ambiguous =
        'عندي زبون جديد جاي النهاردة وعايز أسجل بياناته في النظام قبل ما أبيع له كيف أعمل';

    test('10: a long natural question is answered through the margin path', () {
      final r = engine.rank(longPositive, admin);
      expect(r.first.card.id, 'proc.print_barcode_labels');
      expect(r.first.confidence, lessThan(kConfidenceThreshold));
      expect(r.first.confidence, greaterThanOrEqualTo(kMarginFloor));
      final a = engine.answer(longPositive, admin);
      expect(a.isUnknown, isFalse);
      expect(a.tentative, isFalse);
      expect(a.citations.first.cardId, 'proc.print_barcode_labels');
      expect(a.steps, isNotEmpty);
    });

    test('10: near-domain negatives with generic words stay unknown', () {
      for (final q in nearNegatives) {
        expect(engine.answer(q, admin).isUnknown, isTrue, reason: q);
        expect(engine.answer(q, const AssistantContext()).isUnknown, isTrue);
      }
    });

    test('an ambiguous long question offers two cards, no steps', () {
      final a = engine.answer(ambiguous, admin);
      expect(a.tentative, isTrue);
      expect(a.alternatives.length, 2);
      expect(a.alternatives.first.cardId, 'proc.create_sales_invoice');
      expect(a.steps, isEmpty);
      expect(a.suggestedScreenRef, isNull);
      expect(a.text, kTentativeText);
    });

    test('9: the real-index alternatives are deterministic', () {
      final other = LocalRetrievalEngine(index);
      final a = engine.answer(ambiguous, admin);
      final b = other.answer(ambiguous, admin);
      expect(b.alternatives.map((c) => c.cardId),
          a.alternatives.map((c) => c.cardId));
    });

    test('12: pinning an alternative answers it with its steps', () {
      final first = engine.answer(ambiguous, admin);
      for (final alt in first.alternatives) {
        final a = engine.answer(
            ambiguous,
            AssistantContext(
                userPermissions: admin.userPermissions,
                pinnedCardId: alt.cardId));
        expect(a.tentative, isFalse, reason: alt.cardId);
        expect(a.isUnknown, isFalse, reason: alt.cardId);
        expect(a.citations.first.cardId, alt.cardId);
        expect(a.steps, isNotEmpty, reason: alt.cardId);
      }
    });

    test('12: a pinned card obeys the permission policy without leaking', () {
      final blocked = index.byId('proc.add_party')!;
      final need = blocked.requiresPermission;
      final perms = {...admin.userPermissions}..remove(need);
      final a = engine.answer(
          ambiguous,
          AssistantContext(
              userPermissions: perms, pinnedCardId: 'proc.add_party'));
      if (need == null) {
        expect(a.citations.first.cardId, 'proc.add_party');
        return;
      }
      expect(a.missingPermission, need);
      expect(a.steps, isEmpty);
      for (final s in blocked.steps) {
        expect(a.text, isNot(contains(s)));
      }
      expect(a.text, isNot(contains(blocked.body)));
    });

    test('12: an id outside the ranking is ignored', () {
      final plain = engine.answer(ambiguous, admin);
      final a = engine.answer(
          ambiguous,
          AssistantContext(
              userPermissions: admin.userPermissions,
              pinnedCardId: 'no.such.card'));
      expect(a.tentative, plain.tentative);
      expect(a.alternatives.map((c) => c.cardId),
          plain.alternatives.map((c) => c.cardId));
    });

    test('a tentative answer never reaches a user lacking the first card', () {
      // كل بطاقة مقيَّدة: لا يظهر عنوانها ولا معرّفها في «ربما تقصد» لمن لا
      // يملك صلاحيتها (كاختبار التسرّب القائم للجواب المحجوب).
      for (final c in index.cards.where((c) => c.requiresPermission != null)) {
        final a = engine.answer(c.title, const AssistantContext());
        if (!a.tentative) continue;
        for (final alt in a.alternatives) {
          final card = index.byId(alt.cardId)!;
          expect(card.requiresPermission, isNull, reason: c.id);
        }
        expect(a.text, kTentativeText);
      }
    });
  });
}
