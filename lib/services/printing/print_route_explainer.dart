/// «اختبار الحسم»: أيُّ قالبٍ **سيُطبع** لمستندٍ وطابعةٍ، ولماذا — بلا طباعة.
///
/// ── لا منطقَ موازياً ──────────────────────────────────────────────────────
/// يستعمل الدوالَّ نفسَها التي يمشيها مسارُ الطباعة: [TemplateResolver.resolve]
/// (السلسلةُ السباعيّة)، و[classifyPrintTarget] (لفّةٌ أم ورقة)، وقاعدةَ
/// `preferSheetTemplate` (رابطةٌ صريحةٌ ⇒ تُبقى وتُقسَّم، وافتراضيّةٌ ⇒ تُبدَّل
/// بنسخة A4). وتلك الأخيرةُ خاصّةٌ داخل `templated_invoice_service`، فنسختُها
/// هنا يقيسها `print_route_explainer_test.dart` على `debugPreferSheetTemplate`
/// نفسِها: افتراقُهما يُحمّر الاختبار.
///
/// نقيّ: لا قاعدةَ بيانات ولا واجهة — المدخلاتُ قيمٌ جاهزة.
library;

import '../../core/i18n/tr.dart';
import 'layout_engine.dart' show narrowPaperMm;
import 'print_target.dart';
import 'template_resolver.dart';

/// فئاتُ المستندات التي لها «نسخةُ ورقةٍ مقطوعة» — مرآةُ
/// `_kSheetAlternativeCategories` في `template_output_route.dart`.
const Set<String> kSheetAlternativeCategories = {
  'invoice',
  'purchase',
  'sales_return',
  'purchase_return',
  'party_statement',
};

/// ما يلزم من القالب للحسم — قيمةٌ مستقلّةٌ عن صفِّ القاعدة.
class RouteTemplate {
  const RouteTemplate({
    required this.id,
    required this.name,
    required this.type,
    required this.category,
    required this.paperWidth,
    this.paperHeight,
    this.isDefault = false,
    this.isActive = true,
  });

  final int id;
  final String name;
  final String type;
  final String category;
  final double paperWidth;
  final double? paperHeight;
  final bool isDefault;
  final bool isActive;
}

/// قرارُ المسار.
enum RouteVerdict {
  /// لا قالبَ يطابق — يُرسم التصميمُ المدمجُ في الكود.
  builtIn,

  /// يُطبع القالبُ كما هو (لفّةٌ على لفّة، أو A4 على ورقة، أو وجهةٌ غيرُ مؤكَّدة).
  asIs,

  /// رابطةٌ صريحةٌ على ورقةٍ مقطوعةٍ: يبقى القالبُ ويُقسَّم على ورقات.
  paginatedBound,

  /// قالبٌ افتراضيٌّ ضيّقٌ على ورقةٍ مقطوعةٍ: يُبدَّل بنسخة A4.
  swappedForSheet,

  /// افتراضيٌّ ضيّقٌ على ورقةٍ ولا نسخةَ A4: يبقى ويُقسَّم.
  paginatedFallback,
}

/// نتيجةُ الاختبار.
class PrintRouteExplanation {
  const PrintRouteExplanation({
    required this.documentType,
    required this.level,
    required this.explicit,
    required this.resolved,
    required this.used,
    required this.target,
    required this.verdict,
    required this.wired,
    required this.lines,
  });

  final String documentType;

  /// مستوى السلسلة الفائز (١..٧).
  final int level;

  /// رابطةٌ صريحةٌ (١..٤) لا افتراضيّ.
  final bool explicit;

  /// القالبُ الذي حسمته السلسلة — `null` للمدمج.
  final RouteTemplate? resolved;

  /// القالبُ الذي سيُطبع فعلاً (بعد التبديل إن وقع).
  final RouteTemplate? used;

  final PrintTarget target;
  final RouteVerdict verdict;
  final bool wired;

  /// أسطرٌ عربيّةٌ جاهزةٌ للعرض: المستوى · الوجهة · القرار.
  final List<String> lines;
}

/// البديلُ A4 لقالبِ لفّةٍ افتراضيّ — نفسُ ترتيب الاختيار في الطباعة:
/// اسمُ «العائلة» (`80mm`/`58mm` ← `A4`)، فالافتراضيُّ، فأصغرُ معرِّف.
RouteTemplate? pickSheetAlternative(
  RouteTemplate t,
  Iterable<RouteTemplate> all,
) {
  final candidates = [
    for (final c in all)
      if (c.isActive &&
          c.id != t.id &&
          c.category == t.category &&
          c.paperWidth >= 190 &&
          c.paperWidth <= 230 &&
          (c.paperHeight == null || c.paperHeight! >= 250))
        c,
  ]..sort((a, b) => a.id.compareTo(b.id));
  final family = t.name.replaceAll(RegExp(r'(80|58)\s?mm'), 'A4');
  return candidates.where((c) => c.name == family).firstOrNull ??
      candidates.where((c) => c.isDefault).firstOrNull ??
      candidates.firstOrNull;
}

/// يحسم ما سيُطبع لـ[documentType] على طابعةٍ اسمُها [printerName] وعرضُها
/// [printerWidthMm] (`null` ⇒ حوارُ الطباعة، الطابعةُ غيرُ معروفة).
PrintRouteExplanation explainPrintRoute({
  required String documentType,
  required List<RouteTemplate> templates,
  required List<BindingRule> bindings,
  String? printerName,
  double? printerWidthMm,
  int? printerId,
  int? branchId,
  String locale = 'ar',
  int? quickSaleTemplateId,
}) {
  final ctx =
      TemplateResolver.documentContexts[documentType] ??
      (type: 'a4', category: documentType);
  int? categoryDefault;
  for (final t in templates) {
    if (t.type == ctx.type && t.category == ctx.category && t.isDefault) {
      categoryDefault = t.id;
      break;
    }
  }
  final resolution = TemplateResolver.resolve(
    documentType: documentType,
    category: ctx.category,
    bindings: bindings,
    branchId: branchId,
    printerId: printerId,
    locale: locale,
    quickSaleTemplateId: quickSaleTemplateId,
    categoryDefaultTemplateId: categoryDefault,
  );
  final explicit = resolution.level <= 4;
  final wired = TemplateResolver.wiredDocumentTypes.contains(documentType);
  final resolved = resolution.templateId == null
      ? null
      : templates.where((t) => t.id == resolution.templateId).firstOrNull;

  final target = classifyPrintTarget(
    systemName: printerName,
    profileName: printerName,
    profileWidthMm: printerWidthMm,
    templateWidthMm: resolved?.paperWidth,
    viaDialog: printerName == null,
  );

  final lines = <String>[];
  RouteTemplate? used = resolved;
  RouteVerdict verdict;

  if (resolved == null) {
    verdict = RouteVerdict.builtIn;
    lines.add(
      tr('لا قالب يطابق هذا المستند — يُستعمل التصميم المدمج في الكود'),
    );
  } else {
    lines.add(
      explicit
          ? tr('رابطة صريحة (المستوى {level}) ← «{name}»', {
              'level': resolution.level,
              'name': resolved.name,
            })
          : tr('قالب افتراضي (المستوى {level}) ← «{name}» — لا رابطة صريحة', {
              'level': resolution.level,
              'name': resolved.name,
            }),
    );
    lines.add(_targetLine(target, printerName));

    final narrowSheet =
        target.isSheet && target.known && resolved.paperWidth <= narrowPaperMm;
    if (!narrowSheet) {
      verdict = RouteVerdict.asIs;
      lines.add(tr('يُطبع القالب كما هو'));
    } else if (explicit) {
      verdict = RouteVerdict.paginatedBound;
      lines.add(
        tr(
          'يُطبع القالب المربوط كما ربطتَه ويُقسَّم على عدة ورقات إن طال — الرابطة الصريحة تغلب',
        ),
      );
    } else if (!kSheetAlternativeCategories.contains(resolved.category)) {
      verdict = RouteVerdict.asIs;
      lines.add(tr('يُطبع القالب كما هو'));
    } else {
      final pick = pickSheetAlternative(resolved, templates);
      if (pick == null) {
        verdict = RouteVerdict.paginatedFallback;
        lines.add(tr('لا بديل A4 في المكتبة — يُقسَّم القالب على عدة ورقات'));
      } else {
        verdict = RouteVerdict.swappedForSheet;
        used = pick;
        lines.add(
          tr(
            'يُستبدل بقالب A4 «{used}» لأن القالب ضيّق والطابعة ورقها A4 ولا رابطة صريحة',
            {'used': pick.name},
          ),
        );
      }
    }
  }
  if (!wired) {
    lines.add(tr('تنبيه: مسار طباعة هذا المستند لا يمرّ على القوالب بعد'));
  }

  return PrintRouteExplanation(
    documentType: documentType,
    level: resolution.level,
    explicit: explicit,
    resolved: resolved,
    used: used,
    target: target,
    verdict: verdict,
    wired: wired,
    lines: lines,
  );
}

String _targetLine(PrintTarget target, String? printerName) {
  if (!target.isSheet) return tr('وجهة الطباعة: لفّة حرارية متّصلة');
  if (!target.known) {
    return tr('وجهة الطباعة: غير مؤكَّدة — تُحدَّد من نافذة الطباعة');
  }
  return tr('وجهة الطباعة: ورقة A4 مقطوعة ({p0})', {
    'p0': printerName ?? tr('طابعة غير معروفة'),
  });
}
