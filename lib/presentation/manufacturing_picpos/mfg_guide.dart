import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/theme/app_colors.dart';

/// خطوات «دليل التشغيل» الخمس: وصفة ← أمر إنتاج ← صرف الخامات ← تسجيل الناتج
/// ← إغلاق/تكلفة. مربوطة بحالات الأمر الحالية في قاعدة البيانات بلا حالات جديدة.
enum MfgGuideStep { recipe, order, issue, output, close }

/// تبويبات شاشة التصنيع (لروابط «الخطوة التالية»).
class MfgTab {
  static const boms = 0;
  static const orders = 1;
  static const costs = 3;
  static const reports = 4;
}

/// الخطوة **الحالية** (التي ينبغي تنفيذها الآن). `null` = أمر ملغى (لا خطوة).
///
/// - لا وصفة ← الوصفة.
/// - وصفة بلا أمر ← أمر الإنتاج.
/// - مسودة ← صرف الخامات (زر «بدء»).
/// - قيد التنفيذ ← تسجيل الناتج (زر «إكمال»).
/// - مكتمل ← الإغلاق/التكلفة (خطوة أخيرة منجزة؛ مراجعة التكلفة).
MfgGuideStep? mfgGuideStepFor({required bool hasBom, String? orderStatus}) {
  if (!hasBom) return MfgGuideStep.recipe;
  switch (orderStatus) {
    case null:
      return MfgGuideStep.order;
    case 'draft':
      return MfgGuideStep.issue;
    case 'in_progress':
      return MfgGuideStep.output;
    case 'completed':
      return MfgGuideStep.close;
    default:
      return null; // cancelled / reversed
  }
}

String mfgGuideStepLabel(MfgGuideStep step) => switch (step) {
      MfgGuideStep.recipe => tr('وصفة'),
      MfgGuideStep.order => tr('أمر إنتاج'),
      MfgGuideStep.issue => tr('صرف الخامات'),
      MfgGuideStep.output => tr('تسجيل الناتج'),
      MfgGuideStep.close => tr('إغلاق/تكلفة'),
    };

String mfgGuideHint(MfgGuideStep step) => switch (step) {
      MfgGuideStep.recipe => tr('ابدأ بإنشاء قائمة مكوّنات: المنتج التام وخاماته (يمكن إضافة عدة مكوّنات).'),
      MfgGuideStep.order => tr('أنشئ أمر إنتاج: اختر القائمة والكمية والمخزن. يبقى مسودة حتى تبدأه.'),
      MfgGuideStep.issue => tr('اضغط «بدء» لصرف الخامات من المخزن (يُرفض عند نقص الرصيد). يمكنك «إلغاء» المسودة.'),
      MfgGuideStep.output => tr('أضف التكاليف الإضافية إن وُجدت، ثم «إكمال» وسجّل الكمية الفعلية. «إلغاء» يُرجع الخامات.'),
      MfgGuideStep.close => tr('اكتمل الأمر: دخل المنتج التام المخزن وحُسبت التكلفة. راجع التكلفة في التقارير.'),
    };

String mfgGuideNextAction(MfgGuideStep step) => switch (step) {
      MfgGuideStep.recipe => tr('إنشاء قائمة مكوّنات'),
      MfgGuideStep.order => tr('الذهاب إلى أوامر الإنتاج'),
      MfgGuideStep.issue => tr('الذهاب إلى أوامر الإنتاج'),
      MfgGuideStep.output => tr('الذهاب إلى أوامر الإنتاج'),
      MfgGuideStep.close => tr('عرض التقارير'),
    };

int mfgGuideTargetTab(MfgGuideStep step) => switch (step) {
      MfgGuideStep.recipe => MfgTab.boms,
      MfgGuideStep.order || MfgGuideStep.issue || MfgGuideStep.output => MfgTab.orders,
      MfgGuideStep.close => MfgTab.reports,
    };

/// شريط «دليل التشغيل» أعلى شاشة التصنيع.
class ManufacturingGuideBar extends StatelessWidget {
  const ManufacturingGuideBar({
    super.key,
    required this.step,
    required this.orderNumber,
    required this.onGoToTab,
    this.cancelled = false,
  });

  final MfgGuideStep? step;

  /// رقم الأمر الذي يصفه الشريط (`null` = لا أمر مختار).
  final String? orderNumber;
  final bool cancelled;
  final ValueChanged<int> onGoToTab;

  @override
  Widget build(BuildContext context) {
    final current = step;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('mfg-guide-bar'),
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 10),
      color: scheme.surfaceContainerLow,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(PhosphorIconsBold.signpost, size: IconScale.action, color: scheme.primary),
          const SizedBox(width: 6),
          Text(tr('دليل التشغيل'), style: const TextStyle(fontWeight: FontWeight.w800)),
          if (orderNumber != null) ...[
            const SizedBox(width: 8),
            Text(tr('الأمر: {p0}', {'p0': orderNumber}), style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final s in MfgGuideStep.values) ...[
            _StepChip(
              index: s.index + 1,
              label: mfgGuideStepLabel(s),
              state: current == null
                  ? _StepState.pending
                  : s.index < current.index
                      ? _StepState.done
                      : s == current
                          ? (current == MfgGuideStep.close ? _StepState.done : _StepState.current)
                          : _StepState.pending,
            ),
            if (s != MfgGuideStep.close) Icon(PhosphorIconsBold.caretLeft, size: IconScale.compact, color: scheme.onSurfaceVariant),
          ],
        ]),
        const SizedBox(height: 6),
        if (cancelled || current == null)
          Text(tr('هذا الأمر ملغى ولا خطوات متبقية. أنشئ أمراً جديداً عند الحاجة.'), key: const ValueKey('mfg-guide-hint'))
        else
          Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(mfgGuideHint(current), key: const ValueKey('mfg-guide-hint')),
            TextButton(
              key: const ValueKey('mfg-guide-next'),
              onPressed: () => onGoToTab(mfgGuideTargetTab(current)),
              child: Text(mfgGuideNextAction(current)),
            ),
          ]),
      ]),
    );
  }
}

enum _StepState { done, current, pending }

class _StepChip extends StatelessWidget {
  const _StepChip({required this.index, required this.label, required this.state});
  final int index;
  final String label;
  final _StepState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (state) {
      _StepState.done => AppColors.success,
      _StepState.current => scheme.primary,
      _StepState.pending => scheme.onSurfaceVariant,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: state == _StepState.current ? color.withValues(alpha: 0.14) : null,
        border: Border.all(color: color.withValues(alpha: state == _StepState.pending ? 0.35 : 0.9)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(state == _StepState.done ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.circle, size: IconScale.compact, color: color),
        const SizedBox(width: 4),
        Text('$index. $label', style: TextStyle(color: color, fontWeight: state == _StepState.current ? FontWeight.w800 : FontWeight.w500)),
      ]),
    );
  }
}
