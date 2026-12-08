import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

GoldenQuestion _g(String expect, {String id = 'q'}) => GoldenQuestion(
      id: id,
      question: 'سؤال',
      dialect: 'fusha',
      role: 'none',
      screen: null,
      expect: expect.split('|'),
      missing: null,
      tags: const [],
      known: null,
    );

GoldenResult _r(
  GoldenQuestion g,
  GoldenOutcome actual, {
  bool wrongCard = false,
  bool suggestHit = false,
  double? margin,
}) =>
    GoldenResult(
      question: g,
      expected: g.isNegative ? GoldenOutcome.unknown : GoldenOutcome.answer,
      actual: actual,
      topId: 'x',
      top1: false,
      top3: false,
      confidence: 0.6,
      correct: false,
      wrongHigh: false,
      leak: false,
      wrongCard: wrongCard,
      suggestHit: suggestHit,
      marginConfidence: margin,
    );

List<String> _v(List<GoldenResult> rs) => GoldenReport(rs, const []).violations();

void main() {
  group('the new trust thresholds', () {
    test('a negative answered in any form is a violation', () {
      final neg = _g('unknown');
      for (final o in [
        GoldenOutcome.answer,
        GoldenOutcome.needsPermission,
        GoldenOutcome.suggest,
      ]) {
        expect(_v([_r(neg, o)]).any((s) => s.contains('negatives answered')),
            isTrue,
            reason: o.name);
      }
      for (final o in [GoldenOutcome.unknown, GoldenOutcome.outOfScope]) {
        expect(_v([_r(neg, o)]).any((s) => s.contains('negatives answered')),
            isFalse,
            reason: o.name);
      }
    });

    test('a wrong card on a positive is a violation; a suggestion is not', () {
      final pos = _g('proc.a');
      expect(
          _v([_r(pos, GoldenOutcome.answer, wrongCard: true)])
              .any((s) => s.contains('wrong-card')),
          isTrue);
      expect(
          _v([_r(pos, GoldenOutcome.suggest, suggestHit: true)])
              .any((s) => s.contains('wrong-card')),
          isFalse);
    });

    test('a negative too close to the margin floor is a violation', () {
      final neg = _g('unknown');
      bool gap(double m) => _v([_r(neg, GoldenOutcome.unknown, margin: m)])
          .any((s) => s.contains('margin safety gap'));
      expect(gap(kMarginFloor - 0.005), isTrue);
      expect(gap(kMarginFloor), isTrue);
      expect(gap(kMarginFloor - kGoldenThresholds.minMarginGap - 0.001),
          isFalse);
      expect(_v([_r(neg, GoldenOutcome.unknown)])
          .any((s) => s.contains('margin safety gap')), isFalse);
    });

    test('the new thresholds are tight by default', () {
      expect(kGoldenThresholds.maxNegativeAnswered, 0);
      expect(kGoldenThresholds.maxPositiveWrong, 0);
      expect(kGoldenThresholds.minMarginGap, greaterThanOrEqualTo(0.014));
    });

    test('a suggestion counts in neither correct answers nor false unknown',
        () {
      final s = GoldenStats('t')
        ..add(_r(_g('proc.a'), GoldenOutcome.suggest, suggestHit: true));
      expect(s.correct, 0);
      expect(s.falseUnknown, 0);
      expect(s.suggested, 1);
      expect(s.suggestHit, 1);
    });
  });
}
