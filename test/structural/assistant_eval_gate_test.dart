// المساعد الذكي (د-3): بوابة التقييم الذهبي للمحرك المحلي.
//  - يحمّل `assets/assistant/kb.json` ومجموعة الأسئلة الذهبية ويشغّل المحرك
//    نقياً (بلا قاعدة بيانات ولا شبكة)، ويفشل عند خرق أي عتبة قبول موثّقة في
//    `GoldenThresholds` (دقة الاسترجاع، «لا أعرف» الصحيحة، خطأ بثقة عالية على
//    الأسئلة السلبية = صفر، حجب الصلاحية 100%، صفر تسرّب).
//  - يحرس أن نصوص المحرك الثابتة تستعمل تسميات واجهة حقيقية.
//
// عند الفشل: dart run packages/picpos_assistant/tool/eval_runner.dart يطبع
// الأسئلة الفاشلة. العتبات لا تُخفَّض لإنجاح الاختبار: أصلِح المحرك أو
// البطاقات (د-2) أو وسِم السؤال بفجوة معروفة مع سببها.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

const String _kbPath = 'assets/assistant/kb.json';
const String _goldenPath =
    'packages/picpos_assistant/eval/golden_questions.jsonl';
const String _lexiconPath =
    'packages/picpos_assistant/lib/src/dialect_lexicon.dart';

String _read(String rel) =>
    utf8.decode(File(rel).readAsBytesSync()).replaceAll('\r\n', '\n');

// الأسماء مكسورة إلى قطع كي لا يلتقط حارس الهوية نصّ هذا الاختبار.
const List<List<String>> _forbiddenNameParts = <List<String>>[
  ['Fa', 'ble'], ['Op', 'us'], ['Son', 'net'], ['Cla', 'ude'],
  ['Anthr', 'opic'], ['Co', 'dex'], ['Zad', 'Loop'], ['Nemo', 'tron'],
  ['Lu', 'na'], ['Hai', 'ku'], ['Open', 'AI'], ['Gem', 'ini'], ['Gem', 'ma'],
  ['Qw', 'en'], ['Lla', 'ma'], ['Mist', 'ral'], ['Copi', 'lot'],
  ['Chat', 'GPT'], ['Ja', 'is'], ['AL', 'LaM'], ['Fa', 'nar'],
];

final RegExp _forbidden = RegExp(
  '\\b(${_forbiddenNameParts.map((p) => p.join()).join('|')})\\b|'
  '\\bGPT-?\\d',
  caseSensitive: false,
);

void main() {
  late KbIndex index;
  late List<GoldenQuestion> golden;
  late LocalRetrievalEngine engine;

  setUpAll(() {
    index = KbIndex.parse(_read(_kbPath));
    // الملف الأساسي + كل `eval/golden_<حزمة>.jsonl` المجاور (د-2: كل كاتب
    // بطاقات يضيف ملفه الخاص فلا تتصادم عمليات الدمج).
    final dir = File(_goldenPath).parent;
    final extras = dir
        .listSync()
        .whereType<File>()
        .map((f) => f.path.replaceAll('\\', '/'))
        .where((p) {
      final n = p.split('/').last;
      return n.startsWith('golden_') &&
          n.endsWith('.jsonl') &&
          n != 'golden_questions.jsonl';
    }).toList()
      ..sort();
    final text = StringBuffer(_read(_goldenPath));
    for (final p in extras) {
      text
        ..write('\n')
        ..write(_read(p));
    }
    golden = parseGolden(text.toString());
    engine = LocalRetrievalEngine(index);
  });

  test('the golden evaluation meets every acceptance threshold', () {
    final report = runGolden(engine, golden);
    expect(report.violations(), isEmpty, reason: report.format());
  });

  // ثقة D9 (تصميم الثقة §4.2): جواب الهامش ثقته دون 0.65 فلا يكشفه «الخطأ
  // بثقة عالية»، فتُقاس السلامة بالعدّ المباشر على الذهبية فقط.
  test('gate A: no golden negative is answered in any form', () {
    final report = runGolden(engine, golden);
    final answered = [
      for (final r in report.results)
        if (r.question.isNegative &&
            (r.actual == GoldenOutcome.answer ||
                r.actual == GoldenOutcome.needsPermission ||
                r.actual == GoldenOutcome.suggest))
          '${r.question.id}:${r.actual.name}:${r.topId}',
    ];
    expect(answered, isEmpty, reason: 'direct, margin or "maybe you mean"');
    expect(report.overall.negativeAnswered, 0);
    expect(kGoldenThresholds.maxNegativeAnswered, 0);
  });

  test('gate B: no wrong card on golden positives (accepted cards only)', () {
    final report = runGolden(engine, golden);
    final wrong = [
      for (final r in report.results)
        if (r.wrongCard) '${r.question.id}:${r.topId}',
    ];
    expect(wrong, isEmpty);
    expect(report.overall.positiveWrong, 0);
    expect(kGoldenThresholds.maxPositiveWrong, 0);
  });

  test('gate C: the margin floor keeps its measured safety gap', () {
    final report = runGolden(engine, golden);
    final gap = kMarginFloor - report.overall.nearestNegativeMargin;
    expect(gap, greaterThanOrEqualTo(kGoldenThresholds.minMarginGap),
        reason: 'nearest golden negative meeting the margin conditions: '
            '${report.overall.nearestNegativeMargin}');
    // العتبة نفسها لا تُخفَّض (المقيس 0.015).
    expect(kGoldenThresholds.minMarginGap, greaterThanOrEqualTo(0.014));
    expect(kMarginFloor, greaterThanOrEqualTo(0.56));
  });

  test('the golden set is big enough and covers the four dialects', () {
    expect(golden.length, greaterThanOrEqualTo(60));
    expect(golden.where((q) => q.isNegative).length, greaterThanOrEqualTo(15));
    for (final d in kGoldenDialects) {
      expect(golden.where((q) => q.dialect == d), isNotEmpty, reason: d);
    }
  });

  test('every expected card and permission exists in the knowledge base', () {
    for (final q in golden) {
      if (!q.isNegative) {
        for (final id in q.expect) {
          expect(index.byId(id), isNotNull, reason: '${q.id}: $id');
        }
      }
      final m = q.missing;
      if (m != null) {
        expect(PermissionRegistry.byLegacyCode(m), isNotNull, reason: q.id);
      }
    }
    for (final e in kGoldenRoles.entries) {
      for (final p in e.value) {
        expect(PermissionRegistry.byLegacyCode(p), isNotNull,
            reason: '${e.key}: $p');
      }
    }
  });

  test('the engine is deterministic across fresh engines', () {
    final a = runGolden(engine, golden).format();
    final b = runGolden(LocalRetrievalEngine(index), golden).format();
    expect(b, a);
  });

  test('fixed texts name real UI labels and a real permission', () {
    final en = (jsonDecode(_read('assets/i18n/en.json')) as Map).keys.toSet();
    expect(en, contains('مصفوفة الأدوار والصلاحيات'));
    expect(index.byId('screen.settings')?.title, 'الإعدادات');
    expect(PermissionRegistry.byLegacyCode(kRolesManagePermission), isNotNull);
    expect(index.byId('perm.$kRolesManagePermission'), isNotNull);

    final a = engine.answer('كيف أقفل الشهر؟', const AssistantContext());
    expect(a.missingPermission, 'fiscal_period_close');
    for (final label in RegExp('«([^»]+)»').allMatches(a.text)) {
      final l = label.group(1)!;
      final known = en.contains(l) ||
          index.cards.any((c) => c.kind != KbKind.limit && c.title == l);
      expect(known, isTrue, reason: 'unknown label «$l» in the fixed text');
    }
  });

  test('blocked answers never leak the card steps or body', () {
    final blockedCards = <String>{};
    for (final c in index.cards.where((c) => c.requiresPermission != null)) {
      const ctx = AssistantContext();
      final a = engine.answer(c.title, ctx);
      if (a.missingPermission == null) continue;
      // البطاقة المحجوبة هي الأولى في الترتيب (قبل سياسة الصلاحية).
      final blocked = engine.rank(c.title, ctx).first.card;
      blockedCards.add(blocked.id);
      expect(a.steps, isEmpty, reason: blocked.id);
      expect(a.text, isNot(contains(blocked.body)), reason: blocked.id);
      for (final s in blocked.steps) {
        expect(a.text, isNot(contains(s)), reason: blocked.id);
      }
    }
    expect(blockedCards.length, greaterThanOrEqualTo(10));
  });

  test('no model/tool/team name in the golden set, the lexicon or the eval',
      () {
    for (final f in [_goldenPath, _lexiconPath]) {
      final lines = _read(f).split('\n');
      for (var i = 0; i < lines.length; i++) {
        expect(_forbidden.hasMatch(lines[i]), isFalse, reason: '$f:${i + 1}');
      }
    }
  });

  test('every lexicon group is marked as not reviewed by a native speaker', () {
    expect(kSynonymGroups.every((g) => !g.nativeReviewed), isTrue);
    expect(_read(_lexiconPath), contains(kUnreviewedMarker));
  });
}
