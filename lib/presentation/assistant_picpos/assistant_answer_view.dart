// عرضُ جوابٍ واحدٍ من المساعد: النصُّ، الخطواتُ مرقَّمة، شاراتُ «المصدر»،
// تنبيهُ المخاطرة، تنبيهُ الصلاحية، حالةُ «لا أعرف»، وزرُّ «افتح الشاشة».
//
// ⚠️ **نصٌّ عاديّ لا غير** (ق-11): لا روابطَ تُفسَّر ولا HTML ولا Markdown.
// والتسمياتُ الواردةُ من المحرّك تُعرَض كما هي بلا ترجمة أو تعديل.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_assistant/picpos_assistant.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import 'assistant_action_support.dart';

/// أدنى مساحةِ لمسٍ للأزرار (≥ 48).
const double kAssistantMinTarget = 48;

class AssistantAnswerView extends StatelessWidget {
  const AssistantAnswerView({
    super.key,
    required this.answer,
    this.onOpenScreen,
    this.canOpenScreen,
    this.onPickAlternative,
    this.onOpenAction,
    this.actionBlockMessage,
  });

  /// يُحقَن من الهيكل: فتحُ [AssistantAnswer.action] بمرشّحاته. `null` ⇒ المسارُ
  /// القديمُ كما كان (زرُّ «افتح الشاشة» لـ`suggestedScreenRef`).
  final void Function(AssistantAction action)? onOpenAction;

  /// سببُ منعِ الإجراء (صلاحيةُ المدخل بلا موافقة)، أو `null` إن جاز. `null`
  /// كاملةً ⇒ لا فحصَ.
  final String? Function(AssistantAction action)? actionBlockMessage;

  final AssistantAnswer answer;

  /// يُحقَن من اللوحة: اختيار بديل في «ربما تقصد» (معرّف البطاقة). `null` ⇒
  /// الأزرار معطَّلة (لا سؤالَ أصليَّ تُعاد صياغته).
  final void Function(String cardId)? onPickAlternative;

  /// يُحقَن من الهيكل. `null` ⇒ لا يُعرَض زرُّ «افتح الشاشة».
  final void Function(String screenRef)? onOpenScreen;

  /// `null` ⇒ يُعرَض الزرُّ. شاشةٌ خارجَ الباقة ⇒ `false` فلا زرَّ يؤدّي إلى رفض.
  final bool Function(String screenRef)? canOpenScreen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final screenRef = answer.suggestedScreenRef;
    final missing = answer.missingPermission;

    // «ربما تقصد»: مقدّمةٌ ثابتة وأزرارُ العناوين فقط؛ لا خطوات ولا مصدر ولا
    // تنقّل قبل أن يختار المستخدم (يُعاد السؤال مع تثبيت البطاقة المختارة).
    if (answer.tentative) {
      return Column(
        key: const Key('assistant_tentative'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('لست متأكداً مما تقصد. ربما تقصد:'),
              style: text.bodyMedium?.copyWith(height: 1.5)),
          for (final alt in answer.alternatives.take(2))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                key: Key('assistant_alt_${alt.cardId}'),
                style: OutlinedButton.styleFrom(
                  minimumSize:
                      const Size(kAssistantMinTarget, kAssistantMinTarget),
                  alignment: AlignmentDirectional.centerStart,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                onPressed: onPickAlternative == null
                    ? null
                    : () => onPickAlternative!(alt.cardId),
                child: Text(alt.title,
                    textAlign: TextAlign.start,
                    style: text.bodyMedium?.copyWith(height: 1.4)),
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (answer.isUnknown)
          Row(
            key: const Key('assistant_unknown'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(PhosphorIconsBold.question, size: IconScale.medium, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('لا أعرف جواباً موثوقاً'),
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        if (answer.isUnknown) const SizedBox(height: 6),
        // «ستأتي لاحقاً» ليست خطأً ولا «لا أعرف»: لافتةٌ هادئةٌ والنصُّ من المحرّك
        // كما هو (الواجهةُ لا تغيّر `isUnknown`/`outOfScope`).
        if (answer.outOfScope)
          Container(
            key: const Key('assistant_out_of_scope'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(PhosphorIconsBold.clockCountdown,
                    size: IconScale.medium, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(answer.text,
                      style: text.bodyMedium?.copyWith(height: 1.5)),
                ),
              ],
            ),
          )
        else
          Text(answer.text, style: text.bodyMedium?.copyWith(height: 1.5)),
        if (answer.isUnknown) ...[
          const SizedBox(height: 8),
          Text(
            tr('راجع الشاشة المعنية أو تواصل مع الدعم.'),
            key: const Key('assistant_unknown_referral'),
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (answer.steps.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (var i = 0; i < answer.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                key: Key('assistant_step_${i + 1}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Text('${i + 1}',
                        style: text.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(answer.steps[i],
                        style: text.bodyMedium?.copyWith(height: 1.5)),
                  ),
                ],
              ),
            ),
        ],
        if (answer.riskLevel == KbRisk.high) ...[
          const SizedBox(height: 6),
          _Notice(
            key: const Key('assistant_risk_warning'),
            icon: PhosphorIconsBold.warning,
            color: AppColors.warning,
            message: tr('راجع المحاسب قبل الاعتماد'),
          ),
        ],
        if (missing != null && missing.isNotEmpty) ...[
          const SizedBox(height: 6),
          _Notice(
            key: const Key('assistant_missing_permission'),
            icon: PhosphorIconsBold.lockKey,
            color: AppColors.error,
            message: tr('تحتاج صلاحية {p0} — اطلبها من مدير النظام.',
                {'p0': missing}),
          ),
        ],
        if (answer.citations.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in answer.citations)
                Container(
                  key: Key('assistant_citation_${c.cardId}'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tr('المصدر: {p0}', {'p0': c.title}),
                    style: text.labelSmall,
                  ),
                ),
            ],
          ),
        ],
        if (answer.action != null &&
            (onOpenAction != null || onOpenScreen != null))
          ..._actionSection(context, answer.action!)
        else if (screenRef != null &&
            onOpenScreen != null &&
            (canOpenScreen?.call(screenRef) ?? true)) ...[
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              key: const Key('assistant_open_screen_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
                minimumSize: const Size(kAssistantMinTarget, kAssistantMinTarget),
              ),
              onPressed: () => onOpenScreen!(screenRef),
              icon: const Icon(PhosphorIconsBold.arrowSquareOut, size: IconScale.action),
              label: Text(tr('افتح الشاشة')),
            ),
          ),
        ],
      ],
    );
  }

  /// الإجراء (توجيهٌ عميق): رقائقُ المرشّحات التي ستُطبَّق، ثمّ زرٌّ بنصّ
  /// `action.label`. وجهةٌ خارجَ الباقة ⇒ لا شيء (كالمسار القائم)؛ وصلاحيةُ
  /// المدخل غيرُ مشروطةٍ ناقصةٌ ⇒ لا زرَّ ويظهر سببُه.
  List<Widget> _actionSection(BuildContext context, AssistantAction action) {
    if (!(canOpenScreen?.call(action.screenRef) ?? true)) return const [];
    final blocked = actionBlockMessage?.call(action);
    if (blocked != null) {
      return [
        const SizedBox(height: 10),
        _Notice(
          key: const Key('assistant_action_blocked'),
          icon: PhosphorIconsBold.lockKey,
          color: AppColors.error,
          message: blocked,
        ),
      ];
    }
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final chips = assistantActionChips(action);
    final note = assistantIgnoredNote(action);
    return [
      if (chips.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          key: const Key('assistant_action_chips'),
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in chips)
              Container(
                key: Key('assistant_action_chip_${c.id}'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(c.text, style: text.labelSmall),
              ),
          ],
        ),
      ],
      if (note != null) ...[
        const SizedBox(height: 6),
        Text(
          note,
          key: const Key('assistant_action_ignored'),
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
      const SizedBox(height: 10),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.tonalIcon(
          key: const Key('assistant_open_screen_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
            foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
            minimumSize: const Size(kAssistantMinTarget, kAssistantMinTarget),
          ),
          onPressed: () => onOpenAction != null
              ? onOpenAction!(action)
              : onOpenScreen!(action.screenRef),
          icon: const Icon(PhosphorIconsBold.arrowSquareOut, size: IconScale.action),
          label: Text(action.label),
        ),
      ),
    ];
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: IconScale.action, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w700, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
