// التقييم الذهبي للتوجيه العميق: توقّع `action`، ونتيجة outOfScopeWithAction،
// وملف golden_d.jsonl.
import 'dart:convert';
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

String _line(Map<String, Object?> m) => jsonEncode(m);

Map<String, Object?> _q({
  String id = 'a',
  String q = 'كشف حساب عميل نقدي من 1/10/2026 الى 9/12/2026',
  String expect = 'report.customer_statement',
  Map<String, Object?>? action,
}) =>
    {
      'id': id,
      'q': q,
      'dialect': 'fusha',
      'role': 'admin',
      'expect': expect,
      'action': ?action,
    };

void main() {
  late KbIndex index;
  late LocalRetrievalEngine engine;
  setUpAll(() {
    index = KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(index);
  });

  GoldenResult run(Map<String, Object?> m) =>
      runGoldenQuestion(engine, parseGolden(_line(m)).single);

  group('توقّع action', () {
    test('يُحلَّل ويُرفض أي مفتاح غريب أو قيمة غير نصية', () {
      final ok = parseGolden(_line(_q(action: {'report': 'cust_statement'})));
      expect(ok.single.action, {'report': 'cust_statement'});
      expect(() => parseGolden(_line(_q(action: {'colour': 'red'}))),
          throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden(_line(_q(action: {'party': 5}))),
          throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden(_line({..._q(), 'action': 'x'})),
          throwsA(isA<GoldenFormatException>()));
    });

    test('إجراء مطابق ⇒ صحيح', () {
      final r = run(_q(action: {
        'screen': 'reports',
        'report': 'cust_statement',
        'kind': 'custom',
        'from': '2026-10-01',
        'to': '2026-12-09',
        'party': 'عميل نقدي',
        'partyKind': 'customer',
      }));
      expect(r.correct, isTrue);
      expect(r.actual, GoldenOutcome.answer);
    });

    for (final wrong in [
      {'from': '2026-10-02'},
      {'to': '2026-12-10'},
      {'party': 'أحمد'},
      {'report': 'sup_statement'},
      {'kind': 'month'},
      {'partyKind': 'supplier'},
    ]) {
      test('إجراء مخالف $wrong ⇒ خطأ', () {
        expect(run(_q(action: wrong)).correct, isFalse);
      });
    }

    test('توقّع إجراء على جواب بلا إجراء ⇒ خطأ', () {
      final r = run(_q(
          q: 'كيف أقفل الشهر؟',
          expect: 'proc.close_month',
          action: {'report': 'cust_statement'}));
      expect(r.correct, isFalse);
    });
  });

  group('outOfScopeWithAction', () {
    test('التصنيف يميّز خارج النطاق بزر ودونه', () {
      expect(
          outcomeOf(const AssistantAnswer(
              text: 'x',
              outOfScope: true,
              action: AssistantAction(screenRef: 'reports', label: 'l'))),
          GoldenOutcome.outOfScopeWithAction);
      expect(outcomeOf(const AssistantAnswer(text: 'x', outOfScope: true)),
          GoldenOutcome.outOfScope);
    });

    test('«out_of_scope» يقبل الصورتين و«out_of_scope_action» يشترط الزر', () {
      final plain = parseGolden(_line(_q(expect: 'out_of_scope'))).single;
      expect(plain.isNegative, isTrue);
      expect(plain.expectsOutOfScope, isTrue);
      expect(plain.expectsOutOfScopeAction, isFalse);
      final withBtn =
          parseGolden(_line(_q(expect: 'out_of_scope_action'))).single;
      expect(withBtn.expectsOutOfScope, isTrue);
      expect(withBtn.expectsOutOfScopeAction, isTrue);
    });

    test('سؤال أرقام بلا بطاقة بإجراء ⇒ out_of_scope صحيح و«الزر» غير متوقَّع', () {
      final r = run(_q(q: 'كم رصيد العميل أحمد السيد؟', expect: 'out_of_scope'));
      expect(r.actual, GoldenOutcome.outOfScope);
      expect(r.correct, isTrue);
      expect(
          run(_q(q: 'كم رصيد العميل أحمد السيد؟', expect: 'out_of_scope_action'))
              .correct,
          isFalse);
    });
  });

  group('golden_d.jsonl', () {
    late List<GoldenQuestion> qs;
    setUpAll(() {
      qs = parseGolden(File('eval/golden_d.jsonl').readAsStringSync());
    });

    test('نحو 25 سؤالاً للكشف بالأربع لهجات وفيه سالب وحجب', () {
      expect(qs.length, greaterThanOrEqualTo(25));
      for (final d in kGoldenDialects) {
        expect(qs.where((q) => q.dialect == d), isNotEmpty, reason: d);
      }
      expect(qs.where((q) => q.isNegative), isNotEmpty);
      expect(qs.where((q) => q.missing != null), isNotEmpty);
      expect(qs.where((q) => q.action != null).length, greaterThanOrEqualTo(20));
    });

    test('كلها صحيحة: البطاقة المناسبة ومعاملات الإجراء', () {
      final report = runGolden(engine, qs);
      expect(report.failures, isEmpty, reason: report.format());
      expect(report.overall.outcomeRate, 1.0);
    });

    test('الأمثلة الثلاثة للمالك موجودة حرفياً', () {
      final texts = qs.map((q) => q.question).toSet();
      expect(texts, containsAll([
        'كشف حساب عميل نقدي من بداية 1/10/2026 الى 9/12/2026',
        'كشف حساب عميل نقدي من 01/10/2026 الى 09/12/2026',
        'كشف حساب عميل نقدي من 2026-10-01 الى 2026-12-09',
        'at pshf uldg kr]d;',
      ]));
    });
  });

  test('ساعة التقييم ثابتة', () {
    expect(kGoldenNow, DateTime(2026, 3, 18));
  });
}
