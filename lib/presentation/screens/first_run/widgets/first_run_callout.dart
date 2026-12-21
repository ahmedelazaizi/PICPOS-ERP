// تنبيهٌ ملوَّنٌ داخل جسم الخطوة (callout) + شارةُ حالة (status pill α 0.12).
// أربعُ نغمات (معلومة/تنبيه/نجاح/خطأ) بخلفيّةٍ خفيفةٍ وحدٍّ رفيعٍ بلون النغمة
// **بلا شريطٍ جانبيٍّ**، وأيقونةٌ افتراضيّةٌ لكلّ نغمة. اللونُ دلاليٌّ
// (AppColors.error/warning/success/primary) بشفافيّة، والنصُّ من tokens الثيم
// فيُقرأ في الوضعين.
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';

enum FirstRunTone { info, warning, danger, success }

Color firstRunToneColor(FirstRunTone tone) => switch (tone) {
      FirstRunTone.info => AppColors.primary,
      FirstRunTone.warning => AppColors.warning,
      FirstRunTone.danger => AppColors.error,
      FirstRunTone.success => AppColors.success,
    };

/// الأيقونةُ الافتراضيّةُ للنغمة حين لا تُمرَّر `icon`.
IconData firstRunToneIcon(FirstRunTone tone) => switch (tone) {
      FirstRunTone.info => Icons.info_outline,
      FirstRunTone.warning => Icons.warning_amber_rounded,
      FirstRunTone.danger => Icons.error_outline,
      FirstRunTone.success => Icons.check_circle_outline,
    };

/// (خلفيّة، حدّ) بالشفافيّة — من نموذج «إعداد البدء».
(double, double) _toneAlphas(FirstRunTone tone) => switch (tone) {
      FirstRunTone.info => (0.06, 0.22),
      FirstRunTone.warning => (0.10, 0.40),
      FirstRunTone.danger => (0.08, 0.35),
      FirstRunTone.success => (0.09, 0.35),
    };

/// لونُ الأيقونة: الأغمقُ في الفاتح لتُقرأ على الخلفيّة الخفيفة.
Color _toneIconColor(BuildContext context, FirstRunTone tone) {
  if (tone == FirstRunTone.info) return context.picposBrandInk;
  if (context.picposIsDark) return firstRunToneColor(tone);
  return switch (tone) {
    FirstRunTone.warning => AppColors.warningDark,
    FirstRunTone.danger => AppColors.errorDark,
    _ => AppColors.successDark,
  };
}

class FirstRunCallout extends StatelessWidget {
  const FirstRunCallout({
    super.key,
    required this.title,
    this.body,
    this.tone = FirstRunTone.info,
    this.icon,
  });

  final String title;
  final String? body;
  final FirstRunTone tone;

  /// `null` ⇒ أيقونةُ النغمة الافتراضيّة ([firstRunToneIcon]).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = firstRunToneColor(tone);
    final (fill, line) = _toneAlphas(tone);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: fill),
        border: Border.all(color: color.withValues(alpha: line)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ?? firstRunToneIcon(tone),
            size: 18,
            color: _toneIconColor(context, tone),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
                if (body != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    body!,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: context.picposSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// شارةُ حالة (جاهز / غير جاهز).
class FirstRunStatusBadge extends StatelessWidget {
  const FirstRunStatusBadge({
    super.key,
    required this.label,
    this.tone = FirstRunTone.success,
  });

  final String label;
  final FirstRunTone tone;

  @override
  Widget build(BuildContext context) {
    final color = firstRunToneColor(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: tone == FirstRunTone.info ? context.picposBrandInk : context.picposText,
        ),
      ),
    );
  }
}
