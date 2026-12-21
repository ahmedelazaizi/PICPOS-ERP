// الشريطُ الجانبيّ للمعالج (عرض 288): الخطواتُ بصفحاتها الفرعيّة، وفي أسفله
// بطاقةُ «قراراتك حتى الآن» (قراءةٌ فقط من المسودّة) وسطرُ الحفظ التلقائيّ.
// يُخفى الذيلُ حين لا يتّسع الارتفاعُ (شاشاتٌ بمقياسٍ كبير) ويبقى الشريطُ.
import 'package:flutter/material.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/first_run/first_run_draft.dart';
import '../../../../domain/models/first_run/first_run_packs.dart';
import '../../../../domain/models/first_run/first_run_steps.dart';
import '../../../../domain/models/first_run/first_run_validation.dart'
    show kFirstRunAdminUsername;
import '../../../picpos_shell/picpos_surface.dart';
import '../first_run_texts.dart';
import 'first_run_stepper.dart';

/// عرضُ الشريط الجانبيّ.
const double kFirstRunRailWidth = 288;

class FirstRunRail extends StatelessWidget {
  const FirstRunRail({
    super.key,
    required this.stepper,
    required this.draft,
  });

  final FirstRunStepper stepper;
  final FirstRunDraft draft;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: kFirstRunRailWidth,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: BorderDirectional(
          end: BorderSide(color: context.picposHairline),
        ),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final showFooter = c.maxHeight >= 520;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: SingleChildScrollView(child: stepper)),
            if (showFooter) ...[
              const SizedBox(height: 12),
              FirstRunDecisionsCard(draft: draft),
              const SizedBox(height: 10),
              const _AutosaveLine(),
            ],
          ],
        );
      }),
    );
  }
}

String _packTitle(FirstRunPack p) => switch (p) {
      FirstRunPack.pos => tr('نقطة بيع فقط'),
      FirstRunPack.restaurant => tr('مطاعم فقط'),
      FirstRunPack.business => tr('نقطة بيع + محاسبة + مستودعات'),
      FirstRunPack.full => tr('النظام الكامل'),
    };

/// بطاقةُ «قراراتك حتى الآن»: الطريقة والباقة والعملة والمسؤول — قراءةٌ فقط.
/// الباقةُ والعملةُ تظهران حيث تُحدَّدان (خطوةُ الشركة)، والمسؤولُ حيث يُنشأ.
class FirstRunDecisionsCard extends StatelessWidget {
  const FirstRunDecisionsCard({super.key, required this.draft});

  final FirstRunDraft draft;

  @override
  Widget build(BuildContext context) {
    final steps = stepsFor(draft.path);
    final rows = <(String, String, bool)>[
      (tr('الطريقة'), firstRunPathTitle(draft.path), false),
      if (steps.contains(FirstRunStep.company)) ...[
        (tr('الباقة'), _packTitle(draft.pack), false),
        draft.currency.isEmpty
            ? (tr('العملة'), tr('لم تختر بعد'), true)
            : (tr('العملة'), draft.currency, false),
      ],
      if (steps.contains(FirstRunStep.users))
        (tr('المسؤول'), kFirstRunAdminUsername, false),
    ];
    return Container(
      key: const Key('first_run_decisions'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.picposIsDark
            ? AppColors.primary.withValues(alpha: 0.10)
            : AppColors.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.picposHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('قراراتك حتى الآن'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
          const SizedBox(height: 8),
          for (final (label, value, pending) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 58,
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 12, color: context.picposMuted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: pending
                            ? (context.picposIsDark
                                ? AppColors.warning
                                : AppColors.warningDark)
                            : context.picposText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _AutosaveLine extends StatelessWidget {
  const _AutosaveLine();

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const Key('first_run_autosave_note'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.check, size: 14, color: AppColors.success),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            tr('يُحفظ تقدّمك تلقائيًا (بدون كلمات المرور)'),
            style: TextStyle(fontSize: 11.5, color: context.picposMuted),
          ),
        ),
      ],
    );
  }
}
