import '../../core/design_system/type_scale.dart';
import '../../core/theme/picpos_metrics.dart';
import 'picpos_surface.dart';
import 'package:flutter/material.dart';

import '../../core/design_system/spacing.dart';

/// حالة «مفيش بيانات» موحّدة.
///
/// الفرق اللي بيهم بيتلغبط المستخدم — «مفيش نتايج للفلتر ده» غير «مفيش بيانات
/// في النظام أصلاً» — فالنص المساعد ([hint]) مش زينة: هو اللي بيقول للمستخدم
/// يوسّع المدى ولا يسجّل أول حركة.
class PicPosEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? hint;

  /// إجراء مقترح — «امسح الفلاتر» أو «أضف أول صنف».
  final Widget? action;

  const PicPosEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    // ألوانٌ تتبع الوضع: `textSecondary`/`textMuted` الثابتان رماديّان داكنان
    // يختفيان على بطاقة الوضع الداكن.
    final muted = context.picposMuted;
    final secondary = context.picposSecondary;
    final classic = PicPosMetrics.of(context).isClassic;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: classic ? Spacing.xxl : Spacing.lg,
          horizontal: Spacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: classic ? null : 56,
              height: classic ? null : 56,
              padding: classic ? const EdgeInsets.all(Spacing.lg) : null,
              decoration: BoxDecoration(
                color: context.picposField,
                shape: BoxShape.circle,
                border: classic
                    ? Border.all(color: context.picposHairline)
                    : null,
              ),
              child: Icon(
                icon,
                size: classic ? 30 : IconScale.large,
                color: classic ? muted : context.picposBrandInk,
              ),
            ),
            SizedBox(height: classic ? Spacing.lg : Spacing.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: classic ? FontScale.body : FontScale.bodyLarge,
                fontWeight: classic ? FontWeight.w600 : FontWeight.w700,
                color: classic ? secondary : context.picposText,
              ),
            ),
            if (hint != null) ...[
              const SizedBox(height: Spacing.xs),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: FontScale.caption, color: muted),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: Spacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
