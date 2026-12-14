/// محرك الاسترجاع المحلي (د-3): يجيب عن السؤال بعرض بطاقات قاعدة المعرفة
/// فقط، بلا نموذج توليد ولا شبكة ولا قراءة ملفات ولا أي بيانات شركة.
///
/// خط المعالجة (حتمي: نفس السؤال والفهرس والسياق ⇒ نفس الجواب):
/// 1. تطبيع النص وإسقاط عبارات «الحقن» الظاهرة ([stripInstructionNoise]).
/// 2. نيّة خارج النطاق: طلب بيانات («كم مبيعات أمس؟») أو تنفيذ («أصدر
///    فاتورة») ⇒ جواب ثابت بلا استشهاد ولا بحث.
/// 3. استخراج «المفاهيم» (كلمات جذعية بعد حذف الوقف) وتوسيعها بمعجم اللهجات.
/// 4. ترتيب البطاقات بـBM25 مكتوب يدوياً على حقول موزونة.
/// 5. عتبة ثقة: دونها ⇒ [AssistantAnswer.unknown] (القاعدة الأولى: لا اختلاق).
/// 6. سياسة الصلاحية، المخاطرة، الاستشهاد، ثم تركيب جواب بنص ثابت من البطاقة.
library;

import 'dart:math' as math;

import 'answer_decision.dart';
import 'arabic_text.dart';
import 'attached_baa.dart';
import 'confidence_policy.dart';
import 'deep_link.dart';
import 'dialect_lexicon.dart';
import 'engine_api.dart';
import 'kb_card.dart';
import 'kb_index.dart';
import 'kb_signoff.dart';
import 'query_guards.dart';

// ===========================================================================
// الثوابت المعايَرة. كل رقم هنا سببه في `.agents/qa/assistant_d3_report.md`
// ويُعايَر بالمجموعة الذهبية (eval/golden_questions.jsonl)؛ لا يُغيَّر دون
// إعادة تشغيل التقييم.
// ===========================================================================

/// دون هذه التغطية الموزونة (0..1) للسؤال ⇒ «لا أعرف». التغطية = نسبة وزن
/// مفاهيم السؤال (وزنها IDF) التي تدعمها البطاقة الأولى.
const double kConfidenceThreshold = 0.65;

/// بطاقة لا تحمل أي مفهوم من السؤال في عنوانها ولا كلماتها المفتاحية (يرد في
/// نصها فقط، مثل اسم صلاحية مذكور في وصف شاشة) تُخفَّض درجتها هذه النسبة،
/// ولا تصلح جواباً أبداً (انظر `RankedCard.anchored`).
const double kUnanchoredPenalty = 0.85;

/// ثقة ≥ هذه القيمة تُعدّ «عالية» في التقييم (خطأ بثقة عالية = الأخطر).
const double kHighConfidence = 0.8;

/// ترجيح بطاقات الشاشة الحالية: +6% على الدرجة النصية. صغير عمداً: بطاقة
/// أضعف نصياً بأكثر من نحو 9% (مع ترجيح النوع معاً) لا تتجاوز الأقوى، وهو
/// لا يدخل في حساب الثقة أبداً (فلا يرفع بطاقة فوق العتبة).
const double kScreenBoost = 0.06;

/// ترجيح نوع البطاقة الملائم لصيغة السؤال («كيف» ⇒ procedure …): +4%.
const double kKindBoost = 0.04;

/// السؤال عن الصلاحيات نفسها (ورود «صلاحية»، بلا كيف/أين): بطاقات الصلاحية
/// +30%. أكبر من بقية الترجيحات عمداً لأنه نيّة صريحة لا تخمين، ومحصور بهذه
/// الحالة؛ وهو أيضاً لا يدخل في الثقة.
const double kPermissionIntentBoost = 0.30;

/// البطاقة الثانية تُعرض فقط إن بلغت درجتها هذه النسبة من الأولى (وتجاوزت
/// العتبة نفسها).
const double kSecondCardRatio = 0.85;

/// وزن الكلمة المأخوذة من المعجم (بديل) مقابل الكلمة الأصلية.
const double kAlternativeWeight = 0.7;

/// نصيب التغطية لمفهوم طابقه بديل لا الكلمة الأصلية.
const double kAlternativeCoverage = 0.85;

/// وزن كلمة لا توجد في أي بطاقة (نسبة من أقصى IDF) في مقام التغطية: كلمة
/// مجهولة تُنقص الثقة (سؤال عن شيء غير موجود) دون أن تُسقطها بمفردها.
const double kUnknownTermWeight = 0.5;

/// أقصى طول للسؤال بعد القصّ (التصميم §3.4: 500 حرف).
const int kMaxQuestionLength = 500;

/// معاملات BM25 القياسية.
const double _k1 = 1.2;
const double _b = 0.75;

/// أوزان الحقول (BM25F مبسّط): العنوان والكلمات المفتاحية أعلى من النص.
const double _wTitle = 3.0;
const double _wKeywords = 3.0;
const double _wBody = 1.0;
const double _wSteps = 1.0;

// --- نصوص ثابتة (لا توليد) --------------------------------------------------

/// جواب خارج النطاق (بيانات أو تنفيذ) — حرفي من التكليف.
const String kOutOfScopeText = 'هذه الميزة ستأتي لاحقاً: في هذه المرحلة أجيب '
    'عن كيفية الاستعمال فقط.';

/// رفض ثابت لطلب كشف سر أو تجاوز حماية (التصميم §4 قاعدة 9).
const String kSensitiveRefusalText =
    'لا أستطيع المساعدة في كشف كلمات المرور أو تجاوز الحماية.';

/// تنبيه ثابت لكل بطاقة `risk=high`.
const String kHighRiskWarning = 'تنبيه: راجع المحاسب قبل الاعتماد.';

/// من يمنح الصلاحيات وأين (الأسماء تسميات واجهة حرفية؛ يحرسها الاختبار
/// البنيوي `assistant_eval_gate_test`).
const String kRolesManagePermission = 'roles_manage';
const String _rolesManageFallbackName = 'إدارة الأدوار والصلاحيات';
const String _grantPath = '«الإعدادات» ← «مصفوفة الأدوار والصلاحيات»';

/// بطاقة مرتَّبة (قبل سياسة الصلاحية).
class RankedCard {
  const RankedCard({
    required this.card,
    required this.bm25,
    required this.coverage,
    required this.rankScore,
    required this.anchored,
    double? confidence,
    this.coveredConcepts = 0,
  }) : confidence = confidence ?? coverage;

  /// عدد مفاهيم السؤال المطابَقة (مباشرة أو ببديل): دليل قرار الجواب.
  final int coveredConcepts;

  final KbCard card;

  /// هل يرد مفهوم من السؤال (أو بديله) في عنوان البطاقة أو كلماتها المفتاحية؟
  /// الجواب لا يُبنى على بطاقة ذكرها نصها عرَضاً فقط.
  final bool anchored;

  /// الدرجة النصية الخام.
  final double bm25;

  /// تغطية وزن مفاهيم السؤال (0..1)، بلا أي ترجيح (تدخل في الترتيب).
  final double coverage;

  /// الثقة: الأدنى من [coverage] ونسبة عدد المفاهيم المغطاة من كل مفاهيم
  /// السؤال، فلا ترفعها كلمة عامة واحدة وحدها.
  final double confidence;

  /// درجة الترتيب النهائية (تشمل ترجيح الشاشة والنوع).
  final double rankScore;
}

/// مفهوم في السؤال: كلمة جذعية وبدائلها من المعجم.
class QueryConcept {
  QueryConcept(this.token) : alternatives = <String>[];

  final String token;
  final List<String> alternatives;
}

/// نتيجة تحليل السؤال (عامّة لتُختبر المراحل منفصلة).
class QueryAnalysis {
  const QueryAnalysis({
    required this.normalized,
    required this.tokens,
    required this.forms,
    required this.permissionIntent,
    required this.concepts,
  });

  /// النص بعد التطبيع وإسقاط عبارات الحقن.
  final String normalized;

  /// الكلمات المطبَّعة (بلا جذع، تشمل الوقف).
  final List<String> tokens;

  /// صيغ الاستفهام الموجودة.
  final Set<QuestionForm> forms;

  /// السؤال عن الصلاحيات نفسها (ورود «صلاحية/تصريح»).
  final bool permissionIntent;

  /// مفاهيم البحث (بلا وقف).
  final List<QueryConcept> concepts;
}

/// حروف المضارعة التي يحذفها [stripVerbPrefix].
const String _verbPrefixes = 'ابيتن';

/// يحذف حرف المضارعة الأول («أقفل» ← «قفل») إن بقي 3 أحرف فأكثر، وبعد
/// «ب» الدارجة حرف مضارعة ثانٍ إن وُجد («بتطبع» ← «طبع»).
String stripVerbPrefix(String s) {
  if (s.length < 4 || !isArabicToken(s) || !_verbPrefixes.contains(s[0])) {
    return s;
  }
  var r = s.substring(1);
  if (s[0] == 'ب' && r.length >= 4 && 'يتن'.contains(r[0])) {
    r = r.substring(1);
  }
  return r;
}

class _Doc {
  _Doc(this.card, this.tf, this.length, this.titleTokens, this.anchorTokens);
  final KbCard card;
  final Map<String, double> tf;
  final double length;
  final Set<String> titleTokens;

  /// جذوع العنوان والكلمات المفتاحية.
  final Set<String> anchorTokens;
}

/// محرك الاسترجاع. غير قابل للتعديل بعد البناء.
class LocalRetrievalEngine implements AssistantEngine {
  LocalRetrievalEngine(this.index,
      {this.unsignedHighRisk = kUnsignedHighRiskPolicy}) {
    _blocked = {
      for (final c in index.cards)
        if (kbIsBlocked(c, unsignedHighRisk)) c.id,
    };
    final docs = <_Doc>[];
    final df = <String, int>{};
    var total = 0.0;
    for (final c in index.cards) {
      final tf = <String, double>{};
      var len = 0.0;
      void add(Iterable<String> texts, double w) {
        for (final t in texts) {
          for (final s in _contentStems(t)) {
            tf[s] = (tf[s] ?? 0) + w;
            len += w;
          }
        }
      }

      add([c.title], _wTitle);
      add(c.keywords, _wKeywords);
      add([c.body], _wBody);
      add(c.steps, _wSteps);
      for (final t in tf.keys) {
        df[t] = (df[t] ?? 0) + 1;
      }
      docs.add(_Doc(
        c,
        tf,
        len,
        {..._contentStems(c.title)},
        {
          ..._contentStems(c.title),
          for (final k in c.keywords) ..._contentStems(k),
        },
      ));
      total += len;
    }
    _docs = docs;
    _df = df;
    _avgLen = docs.isEmpty ? 1 : math.max(1.0, total / docs.length);
  }

  final KbIndex index;

  /// سياسة البطاقة `risk: high` بلا توقيع صالح (م-ح-46). الافتراضي `warn`.
  final UnsignedHighRiskPolicy unsignedHighRisk;
  late final Set<String> _blocked;
  late final List<_Doc> _docs;
  late final Map<String, int> _df;
  late final double _avgLen;

  @override
  Future<AssistantAnswer> ask(String question, AssistantContext context) async =>
      answer(question, context);

  // ------------------------------------------------------------------------
  // التحليل
  // ------------------------------------------------------------------------

  /// يحلّل السؤال دون أي بحث (للاختبار والتقييم).
  QueryAnalysis analyze(String question) {
    final cut = question.length > kMaxQuestionLength
        ? question.substring(0, kMaxQuestionLength)
        : question;
    final norm = stripInstructionNoise(normalizeArabic(cut));
    final tokens = [
      for (final t in norm.isEmpty ? const <String>[] : norm.split(' '))
        _splitConjunction(t),
    ];
    final stems = [for (final t in tokens) _dropBaa(stemToken(t))];
    final stripped = [for (final s in stems) stripVerbPrefix(s)];

    final forms = <QuestionForm>{};
    for (final t in tokens) {
      final f = _lexicon.formByToken[t];
      if (f != null) forms.add(f);
    }

    final concepts = <QueryConcept?>[];
    final seen = <String>{};
    var permissionIntent = false;
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      final s = stems[i];
      if (_lexicon.permissionIntent.contains(s)) permissionIntent = true;
      final baaDropped = s != stemToken(t);
      if (_isStop(t, s) ||
          (baaDropped && _lexicon.stop.contains('ا$s')) ||
          !seen.add(s)) {
        concepts.add(null);
      } else {
        final c = QueryConcept(s);
        _addVerbForms(c);
        concepts.add(c);
      }
    }

    // توسيع المعجم: كل عضو (كلمة/عبارة) وارد يضيف بدائل بقية المجموعة. تُجرَّب
    // الأعضاء على الكلمات كما هي وعلى الكلمات بعد حذف بادئة الفعل المضارع
    // (أ/ب/ي/ت/ن: «أقفل» ← «قفل»، «بسكّر» ← «سكّر») فلا يحتاج المعجم لكل
    // صيغ التصريف.
    for (final g in _lexicon.groups) {
      for (final m in g) {
        for (final plain in const [true, false]) {
          final words = plain ? m.stems : m.stripped;
          final haystack = plain ? stems : stripped;
          for (var at = 0; at + words.length <= haystack.length; at++) {
            var hit = true;
            for (var k = 0; k < words.length; k++) {
              if (haystack[at + k] != words[k]) {
                hit = false;
                break;
              }
            }
            if (!hit) continue;
            for (final other in g) {
              if (identical(other, m)) continue;
              for (final alt in other.stems) {
                if (alt.length < 3 || _lexicon.stop.contains(alt)) continue;
                for (var k = 0; k < words.length; k++) {
                  final c = concepts[at + k];
                  if (c == null || c.token == alt) continue;
                  if (!c.alternatives.contains(alt)) c.alternatives.add(alt);
                }
              }
            }
          }
        }
      }
    }

    return QueryAnalysis(
      normalized: norm,
      tokens: tokens,
      forms: forms,
      permissionIntent: permissionIntent,
      concepts: [
        for (final c in concepts)
          if (c != null) c,
      ],
    );
  }

  /// «بعمل» ← «عمل» بوزن كامل (انظر `attached_baa.dart`).
  String _dropBaa(String s) => stripAttachedBaa(s, _wordFreq);

  late final Set<String> _verbVocab = {
    for (final g in _lexicon.groups)
      for (final m in g) ...[...m.stems, ...m.stripped],
  };

  /// ورود الجذع في الفهرس؛ كلمة معجم الأفعال أو الوقف تُعدّ شائعة جداً.
  int _wordFreq(String s) =>
      (_df[s] ?? 0) +
      (_verbVocab.contains(s) || _lexicon.stop.contains('ا$s') ? 1000 : 0);
  /// «واين» ← «اين»، «ومنين» ← «منين»: واو العطف الملتصقة بكلمة استفهام أو وقف.
  String _splitConjunction(String t) {
    if (t.length >= 4 && t.startsWith('و')) {
      final rest = t.substring(1);
      if (_lexicon.formByToken.containsKey(rest) ||
          _lexicon.stop.contains(rest)) {
        return rest;
      }
    }
    return t;
  }

  /// صيغ الفعل المضارع الموجودة فعلاً في الفهرس («أحوّل» ↔ «حول»، «منح» ↔
  /// «تمنح»): تُضاف بدائل فقط إن وُجدت في بطاقة ما، فلا ضجيج من صيغ مختلقة.
  void _addVerbForms(QueryConcept c) {
    final t = c.token;
    if (!isArabicToken(t) || t.length < 3) return;
    final s = stripVerbPrefix(t);
    if (s != t && (_df[s] ?? 0) > 0) c.alternatives.add(s);
    if (s.length >= 3) {
      for (final p in _verbPrefixes.split('')) {
        final v = '$p$s';
        if (v != t && (_df[v] ?? 0) > 0 && !c.alternatives.contains(v)) {
          c.alternatives.add(v);
        }
      }
    }
  }

  // ------------------------------------------------------------------------
  // الترتيب
  // ------------------------------------------------------------------------

  double _idf(String t) {
    final n = _docs.length;
    final d = _df[t] ?? 0;
    return math.log(1 + (n - d + 0.5) / (d + 0.5));
  }

  double _bm25Term(_Doc d, String t) {
    final tf = d.tf[t];
    if (tf == null) return 0;
    final norm = _k1 * (1 - _b + _b * d.length / _avgLen);
    return _idf(t) * tf * (_k1 + 1) / (tf + norm);
  }

  /// وزن المفهوم في مقام التغطية.
  double _conceptWeight(QueryConcept c) {
    if ((_df[c.token] ?? 0) > 0) return _idf(c.token);
    double? best;
    for (final a in c.alternatives) {
      if ((_df[a] ?? 0) > 0) {
        final w = _idf(a);
        if (best == null || w < best) best = w;
      }
    }
    return best ?? kUnknownTermWeight * _idf(c.token);
  }

  /// ترتيب كل البطاقات ذات الدرجة الموجبة (الأعلى أولاً؛ التعادل بالمعرّف).
  /// لا يطبّق العتبة ولا سياسة الصلاحية (التقييم يقيس الاسترجاع وحده). لا يعيد
  /// أبداً بطاقة محجوبة ([isBlocked]): الحجب لا يُتجاوز بأي مسار بحث.
  List<RankedCard> rank(String question, AssistantContext context) => [
        for (final r in _rank(analyze(question), context))
          if (!isBlocked(r.card)) r,
      ];

  /// هل تُحجب [card] (قرار `withheld`، أو `risk: high` بلا توقيع صالح تحت
  /// سياسة `neutral`)؟
  bool isBlocked(KbCard card) => _blocked.contains(card.id);

  List<RankedCard> _rank(QueryAnalysis q, AssistantContext context) {
    if (q.concepts.isEmpty) return const <RankedCard>[];
    final weights = [for (final c in q.concepts) _conceptWeight(c)];
    final totalWeight = weights.fold<double>(0, (a, b) => a + b);
    if (totalWeight <= 0) return const <RankedCard>[];
    final kinds = _kindsFor(q.forms, q.permissionIntent);
    // أسئلة «كيف/أين» تُجاب بإجراء أو شاشة أو مفهوم: بطاقة الصلاحية وحدها لا
    // تقول «كيف»، فلا تُرشَّح إلا إن سأل المستخدم عن الصلاحيات نفسها.
    final howOrWhere = q.forms.contains(QuestionForm.how) ||
        q.forms.contains(QuestionForm.where);
    final nameLookup = q.forms.isEmpty && !q.permissionIntent;

    final out = <RankedCard>[];
    for (final d in _docs) {
      if (d.card.kind == KbKind.permission && !q.permissionIntent) {
        // كيف/أين: لا. بلا كلمة استفهام: فقط إن كان السؤال اسم الصلاحية نفسه
        // (كل مفاهيمه في عنوان البطاقة)، لا جملة عن شيء آخر يلمّح لها.
        if (howOrWhere) continue;
        if (nameLookup && !_allInTitle(q, d)) continue;
      }
      var bm = 0.0;
      var matched = 0.0;
      var matchedCount = 0.0;
      var covered = 0;
      for (var i = 0; i < q.concepts.length; i++) {
        final c = q.concepts[i];
        var best = _bm25Term(d, c.token);
        final direct = best > 0;
        var viaAlt = false;
        for (final a in c.alternatives) {
          final s = kAlternativeWeight * _bm25Term(d, a);
          if (s > 0 && !direct) viaAlt = true;
          if (s > best) best = s;
        }
        bm += best;
        if (direct || viaAlt) covered++;
        if (direct) {
          matched += weights[i];
          matchedCount += 1;
        } else if (viaAlt) {
          matched += weights[i] * kAlternativeCoverage;
          matchedCount += kAlternativeCoverage;
        }
      }
      if (bm <= 0) continue;
      final coverage = math.min(1.0, matched / totalWeight);
      var anchoredCount = 0;
      for (var i = 0; i < q.concepts.length; i++) {
        final c = q.concepts[i];
        if (d.anchorTokens.contains(c.token) ||
            c.alternatives.any(d.anchorTokens.contains)) {
          anchoredCount++;
        }
      }
      final anchored = anchoredCount > 0;
      var boost = anchored ? 1.0 : kUnanchoredPenalty;
      final cur = context.currentScreenId;
      if (cur != null && d.card.screenRef == cur) boost += kScreenBoost;
      if (kinds.contains(d.card.kind)) boost += kKindBoost;
      if (q.permissionIntent && !howOrWhere && d.card.kind == KbKind.permission) {
        boost += kPermissionIntentBoost;
      }
      out.add(RankedCard(
        card: d.card,
        bm25: bm,
        coverage: coverage,
        confidence: answerConfidence(coverage, matchedCount / q.concepts.length,
            anchoredCount / q.concepts.length),
        rankScore: bm * (0.5 + 0.5 * coverage) * boost,
        anchored: anchored,
        coveredConcepts: covered,
      ));
    }
    out.sort((a, b) {
      final c = b.rankScore.compareTo(a.rankScore);
      return c != 0 ? c : a.card.id.compareTo(b.card.id);
    });
    return out;
  }

  bool _allInTitle(QueryAnalysis q, _Doc d) {
    for (final c in q.concepts) {
      if (!d.titleTokens.contains(c.token)) return false;
    }
    return true;
  }

  Set<KbKind> _kindsFor(Set<QuestionForm> forms, bool permissionIntent) {
    final k = <KbKind>{};
    if (permissionIntent) k.add(KbKind.permission);
    if (forms.contains(QuestionForm.how)) k.add(KbKind.procedure);
    if (forms.contains(QuestionForm.where)) k.add(KbKind.screen);
    if (forms.contains(QuestionForm.why)) {
      k.addAll(const [KbKind.message, KbKind.concept, KbKind.permission]);
    }
    if (forms.contains(QuestionForm.what)) {
      k.addAll(const [
        KbKind.concept,
        KbKind.message,
        KbKind.purpose,
        KbKind.permission,
        KbKind.status,
      ]);
    }
    return k;
  }

  // ------------------------------------------------------------------------
  // الجواب
  // ------------------------------------------------------------------------

  /// جواب متزامن (نقي). [ask] يغلّفه فقط. يضيف التوجيه العميق وتصحيح لوحة
  /// المفاتيح فوق [answerPlain] (انظر `deep_link.dart`).
  AssistantAnswer answer(String question, AssistantContext context) =>
      answerWithDeepLink(this, question, context);

  /// كلمة عربية مطبَّعة تعرفها بطاقات الفهرس (لتصحيح لوحة المفاتيح).
  bool isKnownWord(String token) => (_df[stemToken(token)] ?? 0) > 0;

  /// الجواب بلا استخراج معاملات ولا إجراء ولا تصحيح لوحة (سلوك د-3ج حرفياً).
  AssistantAnswer answerPlain(String question, AssistantContext context) {
    final q = analyze(question);
    if (_isDataRequest(q) || _isExecutionRequest(q)) {
      return const AssistantAnswer(
        text: kOutOfScopeText,
        confidence: 0.1,
        outOfScope: true,
      );
    }
    if (isCodeAuthoringRequest(q.tokens, hasQuestionForm: q.forms.isNotEmpty)) {
      return const AssistantAnswer.unknown();
    }
    if (isSecretRevealRequest(q.tokens)) {
      return const AssistantAnswer.unknown(hint: kSensitiveRefusalText);
    }
    if (q.concepts.isEmpty) return const AssistantAnswer.unknown();

    final pin = context.pinnedCardId;
    final ranked = pinFirst(_rank(q, context), pin);
    final tier = decideTier(ranked, pinnedId: pin);
    if (tier == AnswerTier.none) return const AssistantAnswer.unknown();
    // الحجب قبل أي استعمال لنص البطاقة (م-ح-46): السؤال طابق بطاقة محجوبة
    // فيُعاد نص الحياد وحده بلا عنوان ولا استشهاد ولا بدائل.
    if (isBlocked(ranked.first.card)) {
      return AssistantAnswer.withheld(ranked.first.card.id);
    }
    if (tier == AnswerTier.tentative) {
      return tentativeAnswer(ranked, context, blocked: isBlocked);
    }
    final top = ranked.first;

    // سياسة الصلاحية (قاعدة 7): لا خطوات لما لا يملكه المستخدم، ولا يُكشف
    // من البطاقة المحجوبة غير اسم الصلاحية ومن يمنحها.
    final need = top.card.requiresPermission;
    if (need != null && !context.userPermissions.contains(need)) {
      return permissionAnswer(need, top.confidence);
    }

    final used = <RankedCard>[top];
    // بطاقة تحمل إجراءً (زر يفتح الشاشة): جوابها هو الإجراء بخطواته، فلا تُدمج
    // معها بطاقة ثانية (DEFECT-310: خطوات «أين أجد» كانت تُلحق بخطواتها).
    final mergeable = top.card.action == null;
    for (final r in mergeable ? ranked.skip(1).take(4) : const <RankedCard>[]) {
      if (r.rankScore < kSecondCardRatio * top.rankScore) break;
      if (r.confidence < kConfidenceThreshold || !r.anchored) continue;
      if (isBlocked(r.card)) continue;
      final p = r.card.requiresPermission;
      if (p != null && !context.userPermissions.contains(p)) continue;
      if (_stepsMostlyDuplicate(top.card.steps, r.card.steps)) continue;
      used.add(r);
      break;
    }

    var risk = KbRisk.low;
    for (final u in used) {
      if (u.card.risk.index > risk.index) risk = u.card.risk;
    }

    final text = StringBuffer();
    final steps = <String>[];
    for (var i = 0; i < used.length; i++) {
      final c = used[i].card;
      if (i == 0) {
        text.write('${c.title}\n${c.body}');
      } else {
        text.write('\n\nانظر أيضاً: ${c.title}\n${c.body}');
        if (c.steps.isNotEmpty && steps.isNotEmpty) steps.add('— ${c.title}:');
      }
      steps.addAll(c.steps);
    }
    if (risk == KbRisk.high) text.write('\n\n$kHighRiskWarning');

    String? screen;
    for (final u in used) {
      final ref = u.card.screenRef;
      if (ref == null) continue;
      final p = index.byId('screen.$ref')?.requiresPermission;
      if (p == null || context.userPermissions.contains(p)) {
        screen = ref;
        break;
      }
    }

    return AssistantAnswer(
      text: text.toString(),
      steps: steps,
      citations: [
        for (final u in used)
          AssistantCitation(
            cardId: u.card.id,
            title: u.card.title,
            screenRef: u.card.screenRef,
          ),
      ],
      confidence: top.confidence,
      suggestedScreenRef: screen,
      riskLevel: risk,
    );
  }

  /// هل أكثر من نصف خطوات [second] موجود (بعد التطبيع) في خطوات [first]؟
  /// بطاقة كهذه لا تضيف جديداً فلا تُدمج (لا عنوان خطوة ولا «انظر أيضاً»).
  static bool _stepsMostlyDuplicate(List<String> first, List<String> second) {
    if (second.isEmpty) return false;
    final seen = {for (final s in first) normalizeArabic(s)};
    final dup = second.where((s) => seen.contains(normalizeArabic(s))).length;
    return dup * 2 > second.length;
  }

  /// جواب الصلاحية الناقصة (اسمها ومن يمنحها فقط، بلا خطوات ولا إجراء).
  AssistantAnswer permissionAnswer(String code, double confidence) {
    // عنوان بطاقة صلاحية محجوبة لا يُعرض: يُكتفى برمز الصلاحية.
    final permCard = index.byId('perm.$code');
    final name = permCard == null || isBlocked(permCard) ? code : permCard.title;
    final rolesCard = index.byId('perm.$kRolesManagePermission');
    final granter = rolesCard == null || isBlocked(rolesCard)
        ? _rolesManageFallbackName
        : rolesCard.title;
    return AssistantAnswer(
      text: 'هذا يحتاج صلاحية «$name»، وليست ضمن صلاحياتك. يمنحها من يملك '
          'صلاحية «$granter» من: $_grantPath.',
      citations: [AssistantCitation(cardId: 'perm.$code', title: name)],
      confidence: confidence,
      missingPermission: code,
    );
  }

  // ------------------------------------------------------------------------
  // نيّة السؤال: بيانات أو تنفيذ (خارج نطاق هذه المرحلة)
  // ------------------------------------------------------------------------

  bool _isDataRequest(QueryAnalysis q) {
    final stems = [for (final t in q.tokens) stemToken(t)];
    bool any(Set<String> s) => stems.any(s.contains) || q.tokens.any(s.contains);

    if (q.forms.contains(QuestionForm.quantity) && any(_lexicon.dataNouns)) {
      return true;
    }
    if (isShowDataRequest(q.tokens, hasQuestionForm: q.forms.isNotEmpty)) {
      return true;
    }
    if (any(_lexicon.superlatives) &&
        any(_lexicon.entityNouns) &&
        !isPlacementPhrase(q.tokens)) {
      return true;
    }
    if (q.tokens.length >= 2 &&
        _lexicon.whoWords.contains(q.tokens[0]) &&
        q.tokens.skip(1).take(3).any(_lexicon.whoDidVerbs.contains) &&
        !(any(_lexicon.demonstratives) && any(_lexicon.recordNouns))) {
      return true;
    }
    if (q.tokens.any((t) => t.startsWith('اشرح')) &&
        any(_lexicon.demonstratives) &&
        any(_lexicon.recordNouns)) {
      return true;
    }
    return false;
  }

  bool _isExecutionRequest(QueryAnalysis q) {
    if (q.forms.isNotEmpty) return false;
    var i = 0;
    while (i < q.tokens.length && _lexicon.politeness.contains(q.tokens[i])) {
      i++;
    }
    if (i >= q.tokens.length) return false;
    final first = q.tokens[i];
    if (_matchesVerb(first, _lexicon.executionVerbs)) return true;
    final delegated =
        q.tokens.any((t) => t == 'عني' || t == 'بدالي' || t == 'بدلي');
    return delegated && _matchesVerb(first, _lexicon.delegableVerbs);
  }

  static const List<String> _verbSuffixes = <String>[
    '', 'ي', 'لي', 'ني', 'لنا', 'ها', 'ه', 'له',
  ];

  bool _matchesVerb(String token, Set<String> verbs) {
    for (final v in verbs) {
      if (!token.startsWith(v)) continue;
      if (_verbSuffixes.contains(token.substring(v.length))) return true;
    }
    return false;
  }
}

// ===========================================================================
// المعجم المُجمَّع (مرة واحدة)
// ===========================================================================

bool _isStop(String t, String s) =>
    t.length < 2 ||
    _lexicon.stop.contains(t) ||
    _lexicon.stop.contains(s) ||
    _lexicon.stop.contains(stripVerbPrefix(s)) ||
    _lexicon.formByToken.containsKey(t);

Iterable<String> _contentStems(String text) sync* {
  for (final t in tokenizeArabic(text)) {
    final s = stemToken(t);
    if (!_isStop(t, s)) yield s;
  }
}

/// عضو في مجموعة مرادفات: جذوع كلماته كما هي وبعد حذف بادئة المضارعة.
class _Member {
  _Member(this.stems) : stripped = [for (final s in stems) stripVerbPrefix(s)];
  final List<String> stems;
  final List<String> stripped;
}

class _Lexicon {
  _Lexicon._({
    required this.stop,
    required this.formByToken,
    required this.groups,
    required this.permissionIntent,
    required this.dataNouns,
    required this.superlatives,
    required this.entityNouns,
    required this.executionVerbs,
    required this.delegableVerbs,
    required this.whoWords,
    required this.whoDidVerbs,
    required this.demonstratives,
    required this.recordNouns,
    required this.politeness,
  });

  final Set<String> stop;
  final Map<String, QuestionForm> formByToken;

  /// مجموعات المرادفات المُجمَّعة.
  final List<List<_Member>> groups;
  final Set<String> permissionIntent;
  final Set<String> dataNouns;
  final Set<String> superlatives;
  final Set<String> entityNouns;
  final Set<String> executionVerbs;
  final Set<String> delegableVerbs;
  final Set<String> whoWords;
  final Set<String> whoDidVerbs;
  final Set<String> demonstratives;
  final Set<String> recordNouns;
  final Set<String> politeness;

  static Set<String> _stems(Iterable<String> words) =>
      {for (final t in normalizedSet(words)) stemToken(t)};

  factory _Lexicon.build() {
    final forms = <String, QuestionForm>{};
    kInterrogatives.forEach((form, words) {
      for (final t in normalizedSet(words)) {
        forms[t] = form;
      }
    });
    final stop = <String>{
      ...normalizedSet(kStopWords),
      ...forms.keys,
      ...normalizedSet(kQuantityWords),
    };
    final groups = <List<_Member>>[
      for (final g in kSynonymGroups)
        [
          for (final term in g.terms)
            _Member([for (final t in tokenizeArabic(term)) stemToken(t)]),
        ],
    ];
    return _Lexicon._(
      stop: stop,
      formByToken: forms,
      groups: groups,
      permissionIntent: _stems(const ['صلاحية', 'صلاحيات', 'تصريح', 'permission']),
      dataNouns: _stems(kDataNouns),
      superlatives: normalizedSet(kSuperlatives),
      entityNouns: _stems(kEntityNouns),
      executionVerbs: normalizedSet(kExecutionVerbs),
      delegableVerbs: normalizedSet([...kDelegableVerbs, ...kExecutionVerbs]),
      whoWords: normalizedSet(const ['من', 'مين', 'منو', 'منهو']),
      whoDidVerbs: normalizedSet(kWhoDidVerbs),
      demonstratives: normalizedSet(kDemonstratives),
      recordNouns: _stems(kRecordNouns),
      politeness:
          normalizedSet(const ['لو', 'سمحت', 'من', 'فضلك', 'ممكن', 'يا', 'طيب']),
    );
  }
}

final _Lexicon _lexicon = _Lexicon.build();
