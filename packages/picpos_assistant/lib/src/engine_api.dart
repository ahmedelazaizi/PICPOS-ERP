/// عقد محرك المساعد (المرحلة 1: إرشاد فقط) بين النواة (د-3) والواجهة (د-4).
///
/// قواعد ملزمة (من وثيقة التصميم §4):
/// * المحرك لا يقرأ أي بيانات شركة ولا ينفّذ شيئاً.
/// * لا اختلاق: ما لا تدعمه بطاقة بمرساة يُجاب عنه بـ[AssistantAnswer.unknown].
/// * كل جواب يحمل استشهاداً بالبطاقات التي بُني منها.
/// * الجواب المحلي بالفصحى؛ اللهجة تُنتَج عند الاتصال فقط (د-6).
library;

import 'kb_card.dart';

/// وضع التشغيل.
enum AssistantMode {
  /// استرجاع وعرض بالفصحى من البطاقات بلا نموذج توليد (يعمل دون إنترنت).
  localOnly,

  /// صياغة سحابية باللهجة فوق الاسترجاع المحلي (د-6؛ بموافقة الشركة).
  cloudAssisted,
}

/// اللهجة المطلوبة للرد (تؤثر في الصياغة السحابية، وفي المعجم المحلي للفهم).
enum AssistantDialect { fusha, egyptian, jordanian, iraqi }

/// سياق السؤال: ما يُسمح للمحرك أن يعرفه (لا بيانات شركة ولا أرقام).
class AssistantContext {
  const AssistantContext({
    this.currentScreenId,
    this.userPermissions = const <String>{},
    this.dialect = AssistantDialect.fusha,
    this.mode = AssistantMode.localOnly,
    this.pinnedCardId,
  });

  /// معرّف الشاشة النشطة في كتالوج الشاشات (يرجّح بطاقاتها).
  final String? currentScreenId;

  /// رموز صلاحيات المستخدم الحالي (من السجل المركزي). المحرك لا يُظهر
  /// خطوات تتطلب صلاحية لا يملكها إلا بصيغة «تحتاج صلاحية كذا ومن يمنحها».
  final Set<String> userPermissions;

  final AssistantDialect dialect;
  final AssistantMode mode;

  /// بطاقة اختارها المستخدم من بدائل «ربما تقصد» لهذا السؤال نفسه (اختياري).
  /// يقدّمها المحرك إن كانت مُرسّاة وضمن أول ثلاث بطاقات، ويجيب عنها مباشرة
  /// بسياسة الصلاحية نفسها؛ معرّف خارج الترتيب يُتجاهل.
  final String? pinnedCardId;
}

/// استشهاد بمصدر الجواب.
class AssistantCitation {
  const AssistantCitation({
    required this.cardId,
    required this.title,
    this.screenRef,
  });

  final String cardId;
  final String title;

  /// الشاشة التي تفتحها البطاقة (لزر «افتح الشاشة»).
  final String? screenRef;
}

/// جواب المحرك.
class AssistantAnswer {
  const AssistantAnswer({
    required this.text,
    this.steps = const <String>[],
    this.citations = const <AssistantCitation>[],
    this.confidence = 0,
    this.isUnknown = false,
    this.suggestedScreenRef,
    this.missingPermission,
    this.fromCloud = false,
    this.riskLevel = KbRisk.low,
    this.outOfScope = false,
    this.tentative = false,
    this.alternatives = const <AssistantCitation>[],
  });

  /// جواب «لا أعرف» الصريح (لا اختلاق): يُحيل إلى الشاشة/الدعم.
  const AssistantAnswer.unknown({String? hint})
      : text = hint ??
            'لا أملك في قاعدة معرفتي ما يجيب عن هذا السؤال. جرّب صياغة '
                'أخرى أو راجع الشاشة المعنية أو الدعم.',
        steps = const <String>[],
        citations = const <AssistantCitation>[],
        confidence = 0,
        isUnknown = true,
        suggestedScreenRef = null,
        missingPermission = null,
        fromCloud = false,
        riskLevel = KbRisk.low,
        outOfScope = false,
        tentative = false,
        alternatives = const <AssistantCitation>[];

  final String text;
  final List<String> steps;
  final List<AssistantCitation> citations;

  /// 0..1؛ تحت العتبة يتحوّل الجواب إلى unknown.
  final double confidence;
  final bool isUnknown;

  /// شاشة يمكن فتحها من الجواب (د-5).
  final String? suggestedScreenRef;

  /// صلاحية ناقصة يحتاجها المستخدم لتنفيذ الخطوات (للشرح لا للتنفيذ).
  final String? missingPermission;

  final bool fromCloud;

  /// أعلى مخاطرة بين البطاقات المستعملة (للعرض بتنبيه «راجع المحاسب»).
  final KbRisk riskLevel;

  /// إضافة د-3 (اختيارية، الافتراضي false فلا تتأثر الواجهة ولا
  /// `FakeAssistantEngine`): السؤال يطلب **بيانات** شركة أو **تنفيذاً**، وهما
  /// خارج المرحلة 1؛ الجواب نص ثابت مهذّب بلا استشهاد وبثقة منخفضة، و
  /// [isUnknown] يبقى false (فهو ليس «لا أعرف» بل «لاحقاً»).
  final bool outOfScope;

  /// «ربما تقصد» (اختياري، الافتراضي false): المحرك غير متأكد؛ [text] مقدمة
  /// ثابتة، ولا خطوات ولا تنقل ولا إجراء، و[alternatives] بطاقة أو اثنتان
  /// يملك المستخدم صلاحيتهما يختار منهما. [isUnknown] يبقى false.
  final bool tentative;

  /// البدائل المعروضة في «ربما تقصد» بالترتيب (الأولى = [citations].first).
  final List<AssistantCitation> alternatives;
}

/// المحرك.
abstract class AssistantEngine {
  Future<AssistantAnswer> ask(String question, AssistantContext context);
}
