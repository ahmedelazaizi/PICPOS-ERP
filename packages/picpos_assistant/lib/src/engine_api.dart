/// عقد محرك المساعد (المرحلة 1: إرشاد فقط) بين النواة (د-3) والواجهة (د-4).
///
/// قواعد ملزمة (من وثيقة التصميم §4):
/// * المحرك لا يقرأ أي بيانات شركة ولا ينفّذ شيئاً.
/// * لا اختلاق: ما لا تدعمه بطاقة بمرساة يُجاب عنه بـ[AssistantAnswer.unknown].
/// * كل جواب يحمل استشهاداً بالبطاقات التي بُني منها.
/// * الجواب المحلي بالفصحى؛ اللهجة تُنتَج عند الاتصال فقط (د-6).
library;

import 'kb_card.dart';
import 'kb_signoff.dart' show kWithheldNeutralText;

/// وضع التشغيل.
enum AssistantMode {
  /// استرجاع وعرض بالفصحى من البطاقات بلا نموذج توليد (يعمل دون إنترنت).
  localOnly,

  /// صياغة سحابية باللهجة فوق الاسترجاع المحلي (د-6؛ بموافقة الشركة).
  cloudAssisted,
}

/// اللهجة المطلوبة للرد (تؤثر في الصياغة السحابية، وفي المعجم المحلي للفهم).
enum AssistantDialect { fusha, egyptian, jordanian, iraqi }

/// نوع الفترة المستخرجة من نص السؤال (التوجيه العميق، دراسة §3.2).
enum AssistantPeriodKind {
  today,
  yesterday,
  thisWeek,
  lastWeek,
  thisMonth,
  lastMonth,
  monthToDate,
  month,
  quarter,
  thisYear,
  lastYear,
  year,
  custom,
  asOf,
}

/// فترة مستخرجة من نص السؤال (تواريخ محلولة بساعة السياق).
class AssistantPeriod {
  const AssistantPeriod({
    required this.kind,
    required this.from,
    required this.to,
    required this.label,
    this.sourceText,
  });

  final AssistantPeriodKind kind;

  /// 00:00:00 من يوم البداية.
  final DateTime from;

  /// 23:59:59 من يوم النهاية.
  final DateTime to;

  /// عرض للمستخدم: «اليوم»، «مارس 2026»، «1/3/2026 — 15/3/2026».
  final String label;

  /// النص الخام الذي استُخرجت منه (للعرض والسجل).
  final String? sourceText;

  AssistantPeriod copyWith({AssistantPeriodKind? kind}) => AssistantPeriod(
        kind: kind ?? this.kind,
        from: from,
        to: to,
        label: label,
        sourceText: sourceText,
      );
}

/// معامل نصّي خام كما كتبه المستخدم: الشاشة تبحث به لا المحرك.
class AssistantTextParam {
  const AssistantTextParam({required this.raw, required this.normalized});

  /// «أحمد السيّد» كما كُتب.
  final String raw;

  /// للاختبارات فقط؛ لا يُرسل للشاشة بدلاً عن [raw].
  final String normalized;
}

/// وصف توجيه عميق: وجهة + معاملات. المحرك يصفه فقط، والمضيف يقرر الظهور
/// والشاشة تبحث وتعرض بصلاحيات المستخدم.
class AssistantAction {
  const AssistantAction({
    required this.screenRef,
    required this.label,
    this.reportCategoryId,
    this.reportId,
    this.tab,
    this.requiresPermission,
    this.period,
    this.party,
    this.partyKind,
    this.account,
    this.product,
    this.warehouse,
    this.ignored = const <String>[],
  });

  /// اسم `ScreenId` للحراسة (reports / generalLedger / customers…).
  final String screenRef;

  /// «افتح كشف حساب العميل — الفترة».
  final String label;

  /// للنوع (ب): معرّف فئة التقارير (`customers`).
  final String? reportCategoryId;

  /// للنوع (ب): معرّف مدخل التقرير (`cust_statement`).
  final String? reportId;
  final String? tab;

  /// صلاحية المدخل/الشاشة الهدف (الرمز القديم).
  final String? requiresPermission;
  final AssistantPeriod? period;
  final AssistantTextParam? party;

  /// `customer` أو `supplier`.
  final String? partyKind;
  final AssistantTextParam? account;
  final AssistantTextParam? product;
  final AssistantTextParam? warehouse;

  /// معاملات فُهمت ولا يدعمها الهدف (`period`, `party`, `account`, `product`).
  final List<String> ignored;
}

/// سياق السؤال: ما يُسمح للمحرك أن يعرفه (لا بيانات شركة ولا أرقام).
class AssistantContext {
  const AssistantContext({
    this.currentScreenId,
    this.userPermissions = const <String>{},
    this.dialect = AssistantDialect.fusha,
    this.mode = AssistantMode.localOnly,
    this.pinnedCardId,
    this.now,
    this.availableScreenRefs,
  });

  /// ساعة قابلة للحقن (اختبارات حتمية)؛ الافتراضي ساعة الجهاز.
  final DateTime? now;

  /// أسماء `ScreenId` التي تُفتح فعلاً للمستخدم (نطاق الباقة + الصلاحية) من
  /// المضيف. null = لا قيد؛ وجهة خارجها ⇒ لا `action`.
  final Set<String>? availableScreenRefs;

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
    this.action,
    this.interpretedAs,
    this.withheldCardId,
  });

  /// جواب البطاقة المحجوبة (م-ح-46): نص الحياد الثابت بلا استشهاد ولا خطوات ولا
  /// إجراء ولا عنوان، و[withheldCardId] للسجل فقط (لا يُعرض). [isUnknown] false.
  const AssistantAnswer.withheld(String cardId)
      : text = kWithheldNeutralText,
        steps = const <String>[],
        citations = const <AssistantCitation>[],
        confidence = 0,
        isUnknown = false,
        suggestedScreenRef = null,
        missingPermission = null,
        fromCloud = false,
        riskLevel = KbRisk.low,
        outOfScope = false,
        tentative = false,
        alternatives = const <AssistantCitation>[],
        action = null,
        interpretedAs = null,
        withheldCardId = cardId;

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
        alternatives = const <AssistantCitation>[],
        action = null,
        interpretedAs = null,
        withheldCardId = null;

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

  /// توجيه عميق (اختياري، الافتراضي null): وجهة ومعاملات مستخرجة من السؤال.
  /// لا يحمله جواب «ربما تقصد» ولا «لا أعرف» ولا حجب الصلاحية أبداً.
  final AssistantAction? action;

  /// النص الذي فُسّر به السؤال حين اختلف عمّا كُتب (كتابة عربية بلوحة
  /// مفاتيح إنجليزية)؛ null في كل جواب عادي.
  final String? interpretedAs;

  /// معرّف البطاقة المحجوبة التي طابقها السؤال (جواب الحياد فقط)، وإلا null.
  final String? withheldCardId;

  /// نسخة بحقلين مبدّلين فقط (للمحرك).
  AssistantAnswer copyWith({
    String? text,
    AssistantAction? action,
    String? interpretedAs,
  }) =>
      AssistantAnswer(
        text: text ?? this.text,
        steps: steps,
        citations: citations,
        confidence: confidence,
        isUnknown: isUnknown,
        suggestedScreenRef: suggestedScreenRef,
        missingPermission: missingPermission,
        fromCloud: fromCloud,
        riskLevel: riskLevel,
        outOfScope: outOfScope,
        tentative: tentative,
        alternatives: alternatives,
        action: action ?? this.action,
        interpretedAs: interpretedAs ?? this.interpretedAs,
        withheldCardId: withheldCardId,
      );
}

/// المحرك.
abstract class AssistantEngine {
  Future<AssistantAnswer> ask(String question, AssistantContext context);
}
