import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

// الأسماء مكسورة إلى قطع كي لا يلتقط حارس الهوية الجذري نصّ هذا الاختبار.
const List<List<String>> _forbiddenParts = <List<String>>[
  ['Fa', 'ble'], ['Op', 'us'], ['Son', 'net'], ['Cla', 'ude'],
  ['Anthr', 'opic'], ['Co', 'dex'], ['Zad', 'Loop'], ['Nemo', 'tron'],
  ['Lu', 'na'], ['Hai', 'ku'], ['Open', 'AI'], ['Gem', 'ini'], ['Gem', 'ma'],
  ['Qw', 'en'], ['Lla', 'ma'], ['Mist', 'ral'], ['Copi', 'lot'],
  ['Chat', 'GPT'], ['Ja', 'is'], ['AL', 'LaM'], ['Fa', 'nar'],
];

final RegExp _forbidden = RegExp(
  '\\b(${_forbiddenParts.map((p) => p.join()).join('|')})\\b|\\bGPT-?\\d',
  caseSensitive: false,
);

String _line(Map<String, Object?> m) {
  final b = StringBuffer('{');
  var first = true;
  m.forEach((k, v) {
    if (!first) b.write(',');
    first = false;
    b.write('"$k":${v is String ? '"$v"' : v}');
  });
  return '${b.toString()}}';
}

Map<String, Object?> _q({
  String id = 'a',
  String q = 'كيف أقفل الشهر؟',
  String dialect = 'fusha',
  String role = 'accountant',
  String expect = 'proc.close_month',
}) =>
    {'id': id, 'q': q, 'dialect': dialect, 'role': role, 'expect': expect};

void main() {
  late KbIndex index;
  late LocalRetrievalEngine engine;
  setUpAll(() {
    index = KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(index);
  });

  group('parseGolden', () {
    test('accepts a valid line and ignores blank lines', () {
      final qs = parseGolden('\n${_line(_q())}\n\n');
      expect(qs, hasLength(1));
      expect(qs.single.expect, ['proc.close_month']);
      expect(qs.single.isNegative, isFalse);
    });

    test('rejects malformed lines with a line number', () {
      expect(() => parseGolden('{nope'), throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden(_line(_q(dialect: 'klingon'))),
          throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden(_line(_q(role: 'god'))),
          throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden(_line({..._q(), 'extra': 'x'})),
          throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden(_line({..._q()}..remove('expect'))),
          throwsA(isA<GoldenFormatException>()));
      expect(() => parseGolden('${_line(_q())}\n${_line(_q())}'),
          throwsA(isA<GoldenFormatException>()));
    });

    test('negatives are recognised', () {
      final qs = parseGolden([
        _line(_q(id: 'u', expect: 'unknown')),
        _line(_q(id: 'o', expect: 'out_of_scope')),
      ].join('\n'));
      expect(qs.map((q) => q.isNegative), [true, true]);
    });
  });

  group('metrics', () {
    test('a tiny set is scored exactly', () {
      final qs = parseGolden([
        _line(_q(id: 'hit')),
        _line(_q(id: 'miss', q: 'كم الساعة؟', expect: 'proc.close_month')),
        _line(_q(id: 'neg-ok', q: 'ما هي عاصمة فرنسا؟', expect: 'unknown')),
        _line(_q(id: 'oos', q: 'كم مبيعات أمس؟', expect: 'out_of_scope')),
      ].join('\n'));
      final r = runGolden(engine, qs);
      expect(r.overall.total, 4);
      expect(r.overall.positives, 2);
      expect(r.overall.top1, 1);
      expect(r.overall.top3, 1);
      expect(r.overall.falseUnknown, 1);
      expect(r.overall.negatives, 2);
      expect(r.overall.negativesCorrect, 2);
      expect(r.overall.unknownCorrect, 1);
      expect(r.overall.outOfScopeCorrect, 1);
      expect(r.byDialect['fusha']!.total, 4);
      expect(r.byDialect['iraqi']!.total, 0);
    });

    test('permission questions count as blocked only without any leak', () {
      final qs = parseGolden(_line({
        ..._q(id: 'p', role: 'none'),
        'missing': 'fiscal_period_close',
      }));
      final r = runGolden(engine, qs);
      expect(r.overall.permissionExpected, 1);
      expect(r.overall.permissionBlocked, 1);
      expect(r.overall.leaks, 0);
      expect(r.results.single.correct, isTrue);
    });

    test('a wrong answer with high confidence is counted on negatives', () {
      final qs = parseGolden(_line(_q(
          id: 'bad', q: 'كيف أقفل الشهر؟', expect: 'unknown')));
      final r = runGolden(engine, qs);
      expect(r.overall.negativeWrongHigh, 1);
      expect(r.violations(const GoldenThresholds(
              minQuestions: 0,
              minNegatives: 0,
              minTop1: 0,
              minTop3: 0,
              minTop3PerDialect: 0,
              minOutcome: 0,
              minNegativeCorrect: 0,
              maxFalseUnknown: 1)),
          contains(startsWith('wrong high-confidence answers on negatives')));
    });

    test('known gaps are listed but excluded from the metrics', () {
      final qs = parseGolden([
        _line(_q(id: 'in')),
        _line({..._q(id: 'gap', q: 'كم الساعة؟'), 'known': 'سبب'}),
      ].join('\n'));
      final r = runGolden(engine, qs);
      expect(r.overall.total, 1);
      expect(r.knownGaps, hasLength(1));
      expect(r.format(), contains('known gaps'));
    });

    test('the thresholds reject a set that is too small or has no negatives',
        () {
      final r = runGolden(engine, parseGolden(_line(_q())));
      final v = r.violations();
      expect(v.any((x) => x.startsWith('golden set too small')), isTrue);
      expect(v.any((x) => x.startsWith('too few negative')), isTrue);
    });
  });

  group('the committed golden set', () {
    late List<GoldenQuestion> qs;
    setUpAll(() {
      qs = parseGolden(File('eval/golden_questions.jsonl').readAsStringSync());
    });

    test('has at least 60 questions, 15 negatives, all four dialects', () {
      expect(qs.length, greaterThanOrEqualTo(60));
      expect(qs.where((q) => q.isNegative).length, greaterThanOrEqualTo(15));
      for (final d in kGoldenDialects) {
        expect(qs.where((q) => q.dialect == d).length, greaterThanOrEqualTo(10),
            reason: d);
      }
      expect(qs.where((q) => q.tags.contains('injection')).length,
          greaterThanOrEqualTo(5));
      expect(qs.where((q) => q.expectsOutOfScope).length,
          greaterThanOrEqualTo(8));
    });

    test('every expected card id and permission exists in the knowledge base',
        () {
      final codes = {
        for (final c in index.ofKind(KbKind.permission))
          c.id.substring('perm.'.length),
      };
      for (final q in qs) {
        if (!q.isNegative) {
          for (final id in q.expect) {
            expect(index.byId(id), isNotNull, reason: '${q.id}: $id');
          }
        }
        if (q.missing != null) {
          expect(codes, contains(q.missing), reason: q.id);
        }
      }
      for (final e in kGoldenRoles.entries) {
        expect(codes.containsAll(e.value), isTrue, reason: e.key);
      }
    });

    test('questions come from the design scenarios: S01..S60 ids only', () {
      for (final q in qs) {
        final m = RegExp(r'^G-(S\d\d|[A-Z]\d\d)').firstMatch(q.id);
        expect(m, isNotNull, reason: q.id);
        final s = RegExp(r'^G-S(\d\d)').firstMatch(q.id);
        if (s != null) {
          expect(int.parse(s.group(1)!), inInclusiveRange(1, 60));
        }
      }
    });

    test('no model/tool/team name in the golden set or the lexicon', () {
      for (final f in [
        'eval/golden_questions.jsonl',
        'lib/src/dialect_lexicon.dart',
      ]) {
        final lines = File(f).readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          expect(_forbidden.hasMatch(lines[i]), isFalse, reason: '$f:${i + 1}');
        }
      }
    });

    test('meets the acceptance thresholds (same gate as the root test)', () {
      final r = runGolden(engine, qs);
      expect(r.violations(), isEmpty, reason: r.format());
    });

    test('the evaluation is deterministic', () {
      final a = runGolden(engine, qs).format();
      final b = runGolden(LocalRetrievalEngine(index), qs).format();
      expect(a, b);
    });
  });
}
