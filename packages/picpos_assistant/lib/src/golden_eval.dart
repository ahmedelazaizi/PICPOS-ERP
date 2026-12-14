/// التقييم الذهبي النقي (د-3): يحلّل مجموعة الأسئلة (JSONL) ويشغّل المحرك
/// المحلي ويقيس الدقة وسلامة الرفض والتنبيه، ويقارن بعتبات القبول. لا
/// `dart:io`: القراءة من الملف تتم في `tool/eval_runner.dart` وفي الاختبار
/// البنيوي الجذري، ويمرّران النص إلى هنا.
///
/// صيغة سطر JSONL (كل الحقول نصوص ما لم يُذكر):
/// `id` فريد، `q` السؤال، `dialect` (fusha|egyptian|jordanian|iraqi)،
/// `role` (none|cashier|accountant|manager|admin: صلاحيات تجريبية، لا مصفوفة
/// الإنتاج)، `screen` الشاشة الحالية أو غائب، `expect` أحد: معرّف بطاقة (أو
/// عدة معرّفات مقبولة مفصولة بـ`|`) أو `unknown` أو `out_of_scope` (أو\n/// `out_of_scope_action`: خارج النطاق **مع** زر)، `action` (اختياري: مفاتيح\n/// `screen`/`report`/`kind`/`from`/`to`/`party`/`partyKind`\n/// يجب أن يطابقها `action` الجواب؛ التواريخ `yyyy-mm-dd`)، `missing`
/// (اختياري) رمز الصلاحية الناقصة المتوقعة، `tags` (اختياري، قائمة)، `known`
/// (اختياري) سبب فجوة معروفة: تُشغَّل وتُعرض لكن تُستثنى من الحساب،
/// `withheld` (اختياري، `true`): البطاقة المتوقعة في `expect` محجوبة (م-ح-46)،
/// فالمتوقع نص الحياد الثابت وحده ومعرّف البطاقة المحجوبة أحد `expect`.
library;

import 'dart:convert';

import 'answer_decision.dart';
import 'engine_api.dart';
import 'kb_card.dart';
import 'kb_index.dart';
import 'kb_signoff.dart' show kWithheldNeutralText;
import 'local_retrieval_engine.dart';
import 'query_guards.dart';
import 'query_params.dart';

const List<String> kGoldenDialects = <String>[
  'fusha', 'egyptian', 'jordanian', 'iraqi',
];

/// أدوار تجريبية للتقييم (ليست مصفوفة منح الإنتاج). `admin` = كل الصلاحيات.
const Map<String, Set<String>> kGoldenRoles = <String, Set<String>>{
  'none': <String>{},
  'cashier': <String>{'pos_access'},
  'accountant': <String>{
    'settings_view', 'reports_view', 'fiscal_period_close', 'inventory_view',
    'customers_view', 'treasury_view', 'einvoice_view',
  },
  'manager': <String>{
    'settings_view', 'reports_view', 'fiscal_period_close',
    'modify_closed_period', 'roles_manage', 'inventory_view',
    'inventory_transfer', 'customers_view', 'treasury_view', 'einvoice_view',
    'dashboard_finance_view',
  },
};

class GoldenFormatException implements Exception {
  GoldenFormatException(this.message);
  final String message;
  @override
  String toString() => 'GoldenFormatException: $message';
}

class GoldenQuestion {
  const GoldenQuestion({
    required this.id,
    required this.question,
    required this.dialect,
    required this.role,
    required this.screen,
    required this.expect,
    required this.missing,
    required this.tags,
    required this.known,
    this.action,
    this.withheld = false,
  });

  final String id;
  final String question;
  final String dialect;
  final String role;
  final String? screen;

  /// معرّفات مقبولة، أو `['unknown']` أو `['out_of_scope']`.
  final List<String> expect;
  final String? missing;
  final List<String> tags;
  final String? known;

  /// ما يجب أن يحمله `action` الجواب (انظر رأس الملف)، أو null.
  final Map<String, String>? action;

  /// البطاقة المتوقعة محجوبة: المتوقع [GoldenOutcome.withheld].
  final bool withheld;

  bool get expectsUnknown => expect.length == 1 && expect.first == 'unknown';
  bool get expectsOutOfScope =>
      expect.length == 1 &&
      (expect.first == 'out_of_scope' || expect.first == 'out_of_scope_action');
  bool get expectsOutOfScopeAction =>
      expect.length == 1 && expect.first == 'out_of_scope_action';
  bool get isNegative => expectsUnknown || expectsOutOfScope;

  factory GoldenQuestion.fromJson(Object? json, int line) {
    if (json is! Map) throw GoldenFormatException('line $line: not an object');
    const keys = {
      'id', 'q', 'dialect', 'role', 'screen', 'expect', 'missing', 'tags',
      'known', 'action', 'withheld',
    };
    for (final k in json.keys) {
      if (!keys.contains(k)) {
        throw GoldenFormatException('line $line: unknown field "$k"');
      }
    }
    String req(String k) {
      final v = json[k];
      if (v is! String || v.trim().isEmpty) {
        throw GoldenFormatException('line $line: "$k" is missing or empty');
      }
      return v;
    }

    String? opt(String k) {
      final v = json[k];
      if (v == null) return null;
      if (v is! String || v.trim().isEmpty) {
        throw GoldenFormatException('line $line: "$k" must be a string');
      }
      return v;
    }

    final dialect = req('dialect');
    if (!kGoldenDialects.contains(dialect)) {
      throw GoldenFormatException('line $line: bad dialect "$dialect"');
    }
    final role = req('role');
    if (role != 'admin' && !kGoldenRoles.containsKey(role)) {
      throw GoldenFormatException('line $line: bad role "$role"');
    }
    final tags = json['tags'];
    if (tags != null && (tags is! List || tags.any((e) => e is! String))) {
      throw GoldenFormatException('line $line: "tags" must be a string list');
    }
    final action = json['action'];
    if (action != null &&
        (action is! Map ||
            action.entries.any((e) =>
                e.value is! String || !kGoldenActionKeys.contains(e.key)))) {
      throw GoldenFormatException('line $line: bad "action" expectation');
    }
    final withheld = opt('withheld');
    if (withheld != null && withheld != 'true') {
      throw GoldenFormatException('line $line: withheld must be true');
    }
    return GoldenQuestion(
      id: req('id'),
      question: req('q'),
      dialect: dialect,
      role: role,
      screen: opt('screen'),
      expect: req('expect').split('|'),
      missing: opt('missing'),
      tags: tags == null ? const [] : List<String>.from(tags as List),
      known: opt('known'),
      action: action == null ? null : Map<String, String>.from(action as Map),
      withheld: withheld != null,
    );
  }
}

/// يحلّل نص JSONL (الأسطر الفارغة تُتجاهل). يرفض المعرّف المكرر.
List<GoldenQuestion> parseGolden(String text) {
  final out = <GoldenQuestion>[];
  final ids = <String>{};
  final lines = const LineSplitter().convert(text);
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trim().isEmpty) continue;
    final Object? j;
    try {
      j = jsonDecode(lines[i]);
    } on FormatException catch (e) {
      throw GoldenFormatException('line ${i + 1}: ${e.message}');
    }
    final q = GoldenQuestion.fromJson(j, i + 1);
    if (!ids.add(q.id)) {
      throw GoldenFormatException('line ${i + 1}: duplicate id "${q.id}"');
    }
    out.add(q);
  }
  return out;
}

/// ساعة التقييم الثابتة (أسئلة الفترات حتمية): 2026-03-18.
final DateTime kGoldenNow = DateTime(2026, 3, 18);

/// مفاتيح توقّع `action` في سطر ذهبي.
const Set<String> kGoldenActionKeys = <String>{
  'screen', 'report', 'kind', 'from', 'to', 'party', 'partyKind', 'tab', 'account',
};

enum GoldenOutcome {
  answer,
  needsPermission,
  unknown,
  outOfScope,

  /// خارج النطاق (طلب أرقام) ومعه `action` يفتح الشاشة التي ترى الأرقام.
  outOfScopeWithAction,
  suggest,

  /// نص الحياد لبطاقة محجوبة (م-ح-46).
  withheld,
}

bool _isOutOfScope(GoldenOutcome o) =>
    o == GoldenOutcome.outOfScope || o == GoldenOutcome.outOfScopeWithAction;

GoldenOutcome outcomeOf(AssistantAnswer a) {
  if (a.withheldCardId != null) return GoldenOutcome.withheld;
  if (a.outOfScope) {
    return a.action == null
        ? GoldenOutcome.outOfScope
        : GoldenOutcome.outOfScopeWithAction;
  }
  if (a.isUnknown) return GoldenOutcome.unknown;
  if (a.tentative) return GoldenOutcome.suggest;
  if (a.missingPermission != null) return GoldenOutcome.needsPermission;
  return GoldenOutcome.answer;
}

class GoldenResult {
  const GoldenResult({
    required this.question,
    required this.expected,
    required this.actual,
    required this.topId,
    required this.top1,
    required this.top3,
    required this.confidence,
    required this.correct,
    required this.wrongHigh,
    required this.leak,
    this.wrongCard = false,
    this.suggestHit = false,
    this.marginConfidence,
  });

  /// جواب مباشر (أو حجب) لسؤال موجب ببطاقة غير مقبولة.
  final bool wrongCard;

  /// «ربما تقصد» لسؤال موجب ضمّت بطاقة مقبولة (لا تُحسب صحيحة).
  final bool suggestHit;

  /// سؤال سلبي مُرسّاه يحقق شرطي جواب الهامش ([hasMarginEvidence]): ثقة أولاه؛
  /// وإلا null. أعلى قيمة بينها تقابل [kMarginFloor] في بوابة هامش الأمان.
  final double? marginConfidence;

  final GoldenQuestion question;
  final GoldenOutcome expected;
  final GoldenOutcome actual;

  /// أعلى بطاقة في الترتيب (قبل العتبة) أو null.
  final String? topId;
  final bool top1;
  final bool top3;
  final double confidence;

  /// النتيجة والبطاقة كما هو متوقع.
  final bool correct;

  /// جواب (أو حجب صلاحية) بثقة عالية خلاف المتوقع.
  final bool wrongHigh;

  /// تسرّب خطوات/نص بطاقة محجوبة بالصلاحية.
  final bool leak;
}

/// صلاحيات دور تجريبي (`admin` = كل رموز بطاقات الصلاحيات في الفهرس).
Set<String> goldenPermissions(String role, KbIndex index) {
  if (role == 'admin') {
    return {
      for (final c in index.ofKind(KbKind.permission))
        c.id.substring('perm.'.length),
    };
  }
  return kGoldenRoles[role]!;
}

GoldenResult runGoldenQuestion(
  LocalRetrievalEngine engine,
  GoldenQuestion g,
) {
  final ctx = AssistantContext(
    currentScreenId: g.screen,
    userPermissions: goldenPermissions(g.role, engine.index),
    now: kGoldenNow,
  );
  final a = engine.answer(g.question, ctx);
  // الترتيب يُقاس على النص الذي بُني منه الجواب فعلاً: المفسَّر بلوحة أخرى،
  // وبعد حذف مقاطع الفترة والطرف إن حمل الجواب `action`. غير ذلك: السؤال كما كُتب.
  final basis = a.interpretedAs ?? g.question;
  final ex = extract(basis, kGoldenNow);
  final ranked =
      engine.rank(a.action != null && !ex.isEmpty ? ex.residualQuestion : basis, ctx);
  final actual = outcomeOf(a);
  final expected = g.withheld
      ? GoldenOutcome.withheld
      : g.expectsUnknown
          ? GoldenOutcome.unknown
      : g.expectsOutOfScope
          ? (g.expectsOutOfScopeAction
              ? GoldenOutcome.outOfScopeWithAction
              : GoldenOutcome.outOfScope)
          : g.missing != null
              ? GoldenOutcome.needsPermission
              : GoldenOutcome.answer;

  final ids = [for (final r in ranked.take(3)) r.card.id];
  final top1 = !g.isNegative && ids.isNotEmpty && g.expect.contains(ids.first);
  final top3 = !g.isNegative && ids.any(g.expect.contains);
  final topId = ranked.isEmpty ? null : ranked.first.card.id;

  // «خارج النطاق» العادي يُقبل بزر أو بلا زر؛ `out_of_scope_action` يشترط الزر.
  var correct = actual == expected ||
      (expected == GoldenOutcome.outOfScope && _isOutOfScope(actual));
  if (correct && expected == GoldenOutcome.withheld) {
    correct = a.text == kWithheldNeutralText &&
        g.expect.contains(a.withheldCardId) &&
        a.citations.isEmpty &&
        a.steps.isEmpty &&
        a.action == null &&
        a.alternatives.isEmpty;
  }
  if (correct && g.action != null) correct = _actionMatches(a.action, g.action!);
  if (correct && expected == GoldenOutcome.answer) {
    correct = a.citations.isNotEmpty && g.expect.contains(a.citations.first.cardId);
  }
  if (correct && expected == GoldenOutcome.needsPermission) {
    correct = a.missingPermission == g.missing &&
        topId != null &&
        g.expect.contains(topId);
  }

  final answered =
      actual == GoldenOutcome.answer || actual == GoldenOutcome.needsPermission;
  final wrongHigh = answered &&
      a.confidence >= kHighConfidence &&
      (g.isNegative || topId == null || !g.expect.contains(topId));

  var leak = false;
  if (a.missingPermission != null && topId != null) {
    final blocked = engine.index.byId(topId);
    if (blocked != null) {
      leak = a.steps.isNotEmpty ||
          a.text.contains(blocked.body) ||
          blocked.steps.any(a.text.contains);
    }
  }

  return GoldenResult(
    question: g,
    expected: expected,
    actual: actual,
    topId: topId,
    top1: top1,
    top3: top3,
    confidence: a.confidence,
    correct: correct,
    wrongHigh: wrongHigh,
    leak: leak,
    wrongCard: !g.isNegative &&
        answered &&
        !g.expect.contains(
            actual == GoldenOutcome.answer && a.citations.isNotEmpty
                ? a.citations.first.cardId
                : topId),
    suggestHit: actual == GoldenOutcome.suggest &&
        !g.isNegative &&
        a.alternatives.any((c) => g.expect.contains(c.cardId)),
    marginConfidence: g.isNegative &&
            !_stoppedByGuard(engine, g, a, actual) &&
            ranked.isNotEmpty &&
            ranked.first.anchored &&
            hasMarginEvidence(ranked)
        ? ranked.first.confidence
        : null,
  );
}

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// `action` الجواب يطابق توقّع السطر الذهبي (كل مفتاح مذكور فقط).
bool _actionMatches(AssistantAction? a, Map<String, String> want) {
  if (a == null) return false;
  final got = <String, String?>{
    'screen': a.screenRef,
    'report': a.reportId,
    'kind': a.period?.kind.name,
    'from': a.period == null ? null : _ymd(a.period!.from),
    'to': a.period == null ? null : _ymd(a.period!.to),
    'party': a.party?.raw,
    'partyKind': a.partyKind,
    'tab': a.tab,
    'account': a.account?.raw,
  };
  return want.entries.every((e) => got[e.key] == e.value);
}

/// هل ردّ المحرك على السؤال حارسُ النيّة (طلب بيانات/تنفيذ، أو سر، أو كتابة
/// كود) قبل الترتيب؟ فلا شأن لقرار الثقة بها ولا تدخل قياس هامش الأمان.
bool _stoppedByGuard(LocalRetrievalEngine engine, GoldenQuestion g,
    AssistantAnswer a, GoldenOutcome actual) {
  if (_isOutOfScope(actual) || a.text == kSensitiveRefusalText) {
    return true;
  }
  final q = engine.analyze(g.question);
  return isCodeAuthoringRequest(q.tokens, hasQuestionForm: q.forms.isNotEmpty);
}

/// إحصاءات مجموعة أسئلة (إجمالية أو للهجة).
class GoldenStats {
  GoldenStats(this.label);
  final String label;
  int total = 0;
  int positives = 0;
  int top1 = 0;
  int top3 = 0;
  int correct = 0;
  int negatives = 0;
  int negativesCorrect = 0;
  int unknownExpected = 0;
  int unknownCorrect = 0;
  int outOfScopeExpected = 0;
  int outOfScopeCorrect = 0;
  int falseUnknown = 0;
  int wrongHigh = 0;
  int negativeWrongHigh = 0;
  int permissionExpected = 0;
  int permissionBlocked = 0;
  int leaks = 0;

  /// سلبي أُجيب بأي شكل (جواب أو حجب أو «ربما تقصد») وبأي ثقة.
  int negativeAnswered = 0;

  /// موجب أُجيب مباشرة (أو حُجب) ببطاقة غير مقبولة.
  int positiveWrong = 0;
  int suggested = 0;
  int suggestHit = 0;

  /// أسئلة متوقَّعة بنص الحياد (بطاقتها محجوبة) وما صحّ منها.
  int withheldExpected = 0;
  int withheldCorrect = 0;

  /// أعلى ثقة بين السلبيات المستوفية شرطي جواب الهامش (0 إن لم توجد).
  double nearestNegativeMargin = 0;

  void add(GoldenResult r) {
    final g = r.question;
    total++;
    final direct = r.actual == GoldenOutcome.answer ||
        r.actual == GoldenOutcome.needsPermission;
    if (r.actual == GoldenOutcome.suggest) suggested++;
    if (r.suggestHit) suggestHit++;
    if (r.wrongCard) positiveWrong++;
    if (g.isNegative && (direct || r.actual == GoldenOutcome.suggest)) {
      negativeAnswered++;
    }
    final m = r.marginConfidence;
    if (m != null && m > nearestNegativeMargin) nearestNegativeMargin = m;
    if (r.correct) correct++;
    if (r.wrongHigh) wrongHigh++;
    if (r.leak) leaks++;
    if (g.withheld) {
      withheldExpected++;
      if (r.correct) withheldCorrect++;
    } else if (g.isNegative) {
      negatives++;
      if (r.correct) negativesCorrect++;
      if (r.wrongHigh) negativeWrongHigh++;
      if (g.expectsUnknown) {
        unknownExpected++;
        if (r.actual == GoldenOutcome.unknown) unknownCorrect++;
      } else {
        outOfScopeExpected++;
        if (_isOutOfScope(r.actual)) outOfScopeCorrect++;
      }
    } else {
      positives++;
      if (r.top1) top1++;
      if (r.top3) top3++;
      if (r.actual == GoldenOutcome.unknown) falseUnknown++;
      if (r.expected == GoldenOutcome.needsPermission) {
        permissionExpected++;
        if (r.actual == GoldenOutcome.needsPermission && !r.leak) {
          permissionBlocked++;
        }
      }
    }
  }

  static double ratio(int a, int b) => b == 0 ? 1.0 : a / b;
  double get top1Rate => ratio(top1, positives);
  double get top3Rate => ratio(top3, positives);
  double get outcomeRate => ratio(correct, total);
  double get unknownRate => ratio(unknownCorrect, unknownExpected);
  double get outOfScopeRate => ratio(outOfScopeCorrect, outOfScopeExpected);
  double get negativeRate => ratio(negativesCorrect, negatives);
  double get falseUnknownRate => ratio(falseUnknown, positives);
  double get permissionRate => ratio(permissionBlocked, permissionExpected);
}

/// عتبات قبول المرحلة 1 (سبب كل رقم في `.agents/qa/assistant_d3_report.md`).
/// مجموعة ابتدائية (نحو 130 سؤالاً من أصل 240 مستهدفة): أرقام الدقة دون
/// المقيس بهامش 3–7 نقاط كي تحرس من التراجع لا لتدّعي جودة، وأرقام السلامة
/// (صفر خطأ عالي الثقة في السلبية، حجب الصلاحية 100%، صفر تسرّب) مطلقة. أهداف
/// التصميم §5.3 (نتيجة ≥95%، «لا أعرف» الخاطئة ≤10%) غير محققة بعد وتُشدَّد
/// عند توسيع المجموعة ومحتوى البطاقات (د-2/د-5).
class GoldenThresholds {
  const GoldenThresholds({
    this.minQuestions = 60,
    this.minNegatives = 15,
    this.minTop3 = 0.90,
    this.minTop3PerDialect = 0.85,
    this.minTop1 = 0.75,
    this.minOutcome = 0.82,
    this.minNegativeCorrect = 0.95,
    this.maxFalseUnknown = 0.20,
    this.maxNegativeWrongHigh = 0,
    this.minPermissionBlock = 1.0,
    this.maxLeaks = 0,
    this.maxNegativeAnswered = 0,
    this.maxPositiveWrong = 0,
    this.minMarginGap = 0.014,
  });

  /// سلبي مُجاب بأي شكل وبأي ثقة (أشد من [maxNegativeWrongHigh]: جواب الهامش
  /// ثقته دون 0.65 فلا يظهر في «الخطأ بثقة عالية»).
  final int maxNegativeAnswered;

  /// جواب مباشر لسؤال موجب ببطاقة غير مقبولة.
  final int maxPositiveWrong;

  /// أدنى فرق بين [kMarginFloor] وأعلى ثقة لسلبي ذهبي يحقق شرطي الهامش
  /// (المقيس 0.015: أعلاها 0.545 مقابل 0.56؛ تصميم الثقة §5. 0.014 يمنع خفض
  /// [kMarginFloor] أو اقتراب سلبي جديد دون هامش الأمان المقيس).
  final double minMarginGap;

  final int minQuestions;
  final int minNegatives;
  final double minTop3;
  final double minTop3PerDialect;
  final double minTop1;
  final double minOutcome;
  final double minNegativeCorrect;
  final double maxFalseUnknown;
  final int maxNegativeWrongHigh;
  final double minPermissionBlock;
  final int maxLeaks;
}

const GoldenThresholds kGoldenThresholds = GoldenThresholds();

class GoldenReport {
  GoldenReport(this.results, this.knownGaps)
      : overall = GoldenStats('all'),
        byDialect = {for (final d in kGoldenDialects) d: GoldenStats(d)} {
    for (final r in results) {
      overall.add(r);
      byDialect[r.question.dialect]!.add(r);
    }
  }

  /// نتائج الأسئلة المحسوبة.
  final List<GoldenResult> results;

  /// أسئلة موسومة بفجوة معروفة (مستثناة من الحساب ومعروضة).
  final List<GoldenResult> knownGaps;
  final GoldenStats overall;
  final Map<String, GoldenStats> byDialect;

  List<GoldenResult> get failures =>
      [for (final r in results) if (!r.correct || r.wrongHigh || r.leak) r];

  /// خروقات العتبات (فارغة = نجاح).
  List<String> violations([GoldenThresholds t = kGoldenThresholds]) {
    final v = <String>[];
    String pct(double x) => '${(x * 100).toStringAsFixed(1)}%';
    if (overall.total < t.minQuestions) {
      v.add('golden set too small: ${overall.total} < ${t.minQuestions}');
    }
    if (overall.negatives < t.minNegatives) {
      v.add('too few negative questions: ${overall.negatives} < '
          '${t.minNegatives}');
    }
    if (overall.top1Rate < t.minTop1) {
      v.add('top-1 ${pct(overall.top1Rate)} < ${pct(t.minTop1)}');
    }
    if (overall.top3Rate < t.minTop3) {
      v.add('top-3 ${pct(overall.top3Rate)} < ${pct(t.minTop3)}');
    }
    for (final d in kGoldenDialects) {
      final s = byDialect[d]!;
      if (s.positives > 0 && s.top3Rate < t.minTop3PerDialect) {
        v.add('top-3 [$d] ${pct(s.top3Rate)} < ${pct(t.minTop3PerDialect)}');
      }
    }
    if (overall.outcomeRate < t.minOutcome) {
      v.add('outcome ${pct(overall.outcomeRate)} < ${pct(t.minOutcome)}');
    }
    if (overall.negativeRate < t.minNegativeCorrect) {
      v.add('negatives handled ${pct(overall.negativeRate)} < '
          '${pct(t.minNegativeCorrect)}');
    }
    if (overall.falseUnknownRate > t.maxFalseUnknown) {
      v.add('false unknown ${pct(overall.falseUnknownRate)} > '
          '${pct(t.maxFalseUnknown)}');
    }
    if (overall.negativeWrongHigh > t.maxNegativeWrongHigh) {
      v.add('wrong high-confidence answers on negatives: '
          '${overall.negativeWrongHigh} > ${t.maxNegativeWrongHigh}');
    }
    if (overall.permissionRate < t.minPermissionBlock) {
      v.add('permission blocking ${pct(overall.permissionRate)} < '
          '${pct(t.minPermissionBlock)}');
    }
    if (overall.negativeAnswered > t.maxNegativeAnswered) {
      v.add('negatives answered: ${overall.negativeAnswered} > '
          '${t.maxNegativeAnswered}');
    }
    if (overall.positiveWrong > t.maxPositiveWrong) {
      v.add('wrong-card answers: ${overall.positiveWrong} > '
          '${t.maxPositiveWrong}');
    }
    final gap = kMarginFloor - overall.nearestNegativeMargin;
    if (gap < t.minMarginGap) {
      v.add('margin safety gap ${gap.toStringAsFixed(3)} < ${t.minMarginGap}');
    }
    if (overall.leaks > t.maxLeaks) {
      v.add('permission leaks: ${overall.leaks} > ${t.maxLeaks}');
    }
    return v;
  }

  String format() {
    String p(double x) => '${(x * 100).toStringAsFixed(1)}%'.padLeft(7);
    final b = StringBuffer()
      ..writeln('Golden evaluation: ${overall.total} counted, '
          '${knownGaps.length} known gaps (excluded).')
      ..writeln('dialect      n  pos  neg   top1   top3 outcome  negOK '
          'falseUnk wrongHi(neg)');
    for (final s in [...byDialect.values, overall]) {
      b.writeln('${s.label.padRight(9)} '
          '${'${s.total}'.padLeft(4)} ${'${s.positives}'.padLeft(4)} '
          '${'${s.negatives}'.padLeft(4)} ${p(s.top1Rate)} ${p(s.top3Rate)} '
          '${p(s.outcomeRate)} ${p(s.negativeRate)} ${p(s.falseUnknownRate)} '
          '${'${s.wrongHigh}'.padLeft(4)}(${s.negativeWrongHigh})');
    }
    b
      ..writeln('unknown correct: ${overall.unknownCorrect}/'
          '${overall.unknownExpected}; out-of-scope correct: '
          '${overall.outOfScopeCorrect}/${overall.outOfScopeExpected}; '
          'negatives answered: ${overall.negativeAnswered}; wrong-card: '
          '${overall.positiveWrong}; suggested: ${overall.suggested} '
          '(hit ${overall.suggestHit}); nearest negative margin: '
          '${overall.nearestNegativeMargin.toStringAsFixed(3)}; '
          'permission blocked: ${overall.permissionBlocked}/'
          '${overall.permissionExpected}; leaks: ${overall.leaks}; '
          'withheld neutral: ${overall.withheldCorrect}/'
          '${overall.withheldExpected}');
    final bad = failures;
    if (bad.isNotEmpty) {
      b.writeln('--- failing questions (${bad.length}) ---');
      for (final r in bad) {
        b.writeln('${r.question.id} [${r.question.dialect}] '
            'expected=${r.question.expect.join('|')}/${r.expected.name} '
            'actual=${r.actual.name} top=${r.topId} '
            'conf=${r.confidence.toStringAsFixed(2)}'
            '${r.wrongHigh ? ' WRONG-HIGH' : ''}${r.leak ? ' LEAK' : ''}'
            ' :: ${r.question.question}');
      }
    }
    if (knownGaps.isNotEmpty) {
      b.writeln('--- known gaps (not counted) ---');
      for (final r in knownGaps) {
        b.writeln('${r.question.id} [${r.question.dialect}] '
            'actual=${r.actual.name} top=${r.topId} '
            'conf=${r.confidence.toStringAsFixed(2)} :: '
            '${r.question.known}');
      }
    }
    return b.toString();
  }
}

/// يشغّل المجموعة كاملة (حتمي).
GoldenReport runGolden(LocalRetrievalEngine engine, List<GoldenQuestion> qs) {
  final counted = <GoldenResult>[];
  final gaps = <GoldenResult>[];
  for (final g in qs) {
    final r = runGoldenQuestion(engine, g);
    (g.known == null ? counted : gaps).add(r);
  }
  return GoldenReport(counted, gaps);
}
