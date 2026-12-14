/// قرار الجواب (بعد الترتيب، ولا يغيّره): جواب مباشر، أو «ربما تقصد» ببطاقتين،
/// أو «لا أعرف». سبب كل رقم ومنحنى معايرته في
/// `.agents/qa/assistant_confidence_design.md` §2؛ تُعاد معايرتها بالتقييم.
library;

import 'engine_api.dart';
import 'kb_card.dart';
import 'local_retrieval_engine.dart' show RankedCard, kConfidenceThreshold;

/// أدنى ثقة لجواب مباشر دون العتبة بشرط الهامش والدليل. فوق أعلى سلبي ذهبي
/// يحقق الشرطين الآخرين (0.54): هامش الأمان 0.02 فقط، تحرسه بوابة التقييم
/// (`kMarginSafetyGap` في اختبار البوابة).
const double kMarginFloor = 0.56;

/// أقصى نسبة درجة الثانية إلى الأولى: الأولى متقدمة بهامش واضح.
const double kRunnerUpRatio = 0.75;

/// أدنى عدد مفاهيم من السؤال تطابقها الأولى (مباشرة أو ببديل): دليل مستقل.
/// لم يغطِّ أي سؤال سلبي مقيس أكثر من 3.
const int kMinCoveredConcepts = 3;

/// أدنى ثقة لـ«ربما تقصد» (ويُشترط مفهوم مغطى إضافي فوق [kMinCoveredConcepts]).
const double kTentativeFloor = 0.41;

/// مقدمة ثابتة لجواب «ربما تقصد».
const String kTentativeText = 'لست متأكداً مما تقصد. ربما تقصد:';

/// أبعد ترتيب يُقبل منه تثبيت بطاقة (البدائل تُختار من الثلاث الأوائل).
const int _kPinWindow = 3;

enum AnswerTier { direct, tentative, none }

/// الأولى متقدمة بهامش ([kRunnerUpRatio]) ومدعومة بدليل مستقل
/// ([kMinCoveredConcepts]): شرطا جواب الهامش غير الثقة (وتقيس البوابة الذهبية
/// أقرب سلبي يحققهما). [ranked] غير فارغ.
bool hasMarginEvidence(List<RankedCard> ranked) {
  final top = ranked.first;
  final ratio = ranked.length > 1 ? ranked[1].rankScore / top.rankScore : 0.0;
  return ratio <= kRunnerUpRatio && top.coveredConcepts >= kMinCoveredConcepts;
}

/// القرار من الترتيب. الإرساء شرط لكل جواب. [pinnedId]: بطاقة اختارها
/// المستخدم من «ربما تقصد» وقدّمها [pinFirst] ⇒ جواب مباشر.
AnswerTier decideTier(List<RankedCard> ranked, {String? pinnedId}) {
  if (ranked.isEmpty || !ranked.first.anchored) return AnswerTier.none;
  final top = ranked.first;
  if (pinnedId != null && top.card.id == pinnedId) return AnswerTier.direct;
  if (top.confidence >= kConfidenceThreshold) return AnswerTier.direct;
  if (top.confidence >= kMarginFloor && hasMarginEvidence(ranked)) {
    return AnswerTier.direct;
  }
  if (ranked.length > 1 &&
      top.confidence >= kTentativeFloor &&
      top.coveredConcepts >= kMinCoveredConcepts + 1) {
    return AnswerTier.tentative;
  }
  return AnswerTier.none;
}

/// يقدّم البطاقة المثبّتة [pinnedId] إلى أول الترتيب إن كانت مُرسّاة وضمن
/// الثلاث الأوائل (أي من بدائل «ربما تقصد» لهذا السؤال نفسه)، وإلا يعيد
/// [ranked] كما هو (معرّف غريب يُتجاهل).
List<RankedCard> pinFirst(List<RankedCard> ranked, String? pinnedId) {
  if (pinnedId == null) return ranked;
  final at = ranked.take(_kPinWindow).toList().indexWhere(
        (r) => r.card.id == pinnedId && r.anchored,
      );
  if (at <= 0) return ranked;
  return [ranked[at], ...ranked.sublist(0, at), ...ranked.sublist(at + 1)];
}

/// «ربما تقصد»: عناوين بطاقات **يملك المستخدم صلاحيتها فقط** (الأولى ثم أول
/// مُرسّاة مسموحة من الثانية/الثالثة)، بلا نص بطاقة ولا خطوات ولا تنقل ولا
/// `action`. أولى محجوبة ⇒ «لا أعرف» (لا يُكشف عنوان بطاقة محجوبة أبداً).
AssistantAnswer tentativeAnswer(List<RankedCard> ranked, AssistantContext ctx,
    {bool Function(KbCard)? blocked}) {
  bool held(KbCard c) =>
      !(blocked?.call(c) ?? false) &&
      (c.requiresPermission == null ||
          ctx.userPermissions.contains(c.requiresPermission));
  if (!held(ranked.first.card)) return const AssistantAnswer.unknown();
  final picks = <RankedCard>[ranked.first];
  for (final r in ranked.skip(1).take(2)) {
    if (r.anchored && held(r.card)) {
      picks.add(r);
      break;
    }
  }
  final alts = [
    for (final r in picks)
      AssistantCitation(
          cardId: r.card.id, title: r.card.title, screenRef: r.card.screenRef),
  ];
  return AssistantAnswer(
    text: kTentativeText,
    citations: [alts.first],
    alternatives: alts,
    confidence: ranked.first.confidence,
    tentative: true,
  );
}
