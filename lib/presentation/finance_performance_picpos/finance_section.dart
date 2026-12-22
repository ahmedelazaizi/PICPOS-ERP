// لبناتٌ مشتركةٌ لأقسام «الأداء المالي»: بطاقةُ قسم + معالجُ الحالات الخمس
// (تحميلٌ · خطأٌ بإعادة محاولة · مقفل · فارغ · بيانات) كي لا يتفرّد كلُّ قسمٍ
// بنسخته. كلُّ قسمٍ مستقلٌّ: فشلُ استعلامٍ لا يُفرغ الشاشةَ كلَّها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/readable_colors.dart';
import '../../domain/models/finance_dashboard_models.dart';
import '../picpos_shell/picpos_content_card.dart';
import '../picpos_shell/picpos_surface.dart';

/// لونُ [tint] **مقروءاً** فوق بطاقةِ الوضع الحاليّ، أو فوق خلفيّةٍ مصبوغةٍ منه
/// (حبّة) حين [chip]. ألوانُ الحالة الصافية (أخضر/أحمر/كهرمان) لا تبلغ تباينَ
/// النصّ على الأبيض، وحبرُ العلامة لا يبلغه على الغامق.
Color finReadable(BuildContext context, Color tint, {bool chip = false}) =>
    readableOn(
      context,
      tint,
      on: chip
          ? Color.alphaBlend(tint.withValues(alpha: 0.09), context.picposCard)
          : context.picposCard,
    );

/// بطاقةُ قسمٍ بعنوانٍ وأيقونة.
class FinanceCard extends StatelessWidget {
  const FinanceCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PicPosContentCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: context.picposBrandInk),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: FontScale.bodyLarge,
                        fontWeight: FontWeight.bold,
                        color: context.picposText,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                            fontSize: FontScale.micro, color: context.picposMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Divider(height: 22, color: context.picposHairline),
          child,
        ],
      ),
    );
  }
}

/// حالةُ «غير متاح»: قفلٌ ونصّ. لا رقمَ ولا «••••» يوحي بوجود قيمة.
class FinanceLockedTile extends StatelessWidget {
  const FinanceLockedTile({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('لا تملك صلاحية عرض هذه القيمة'),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 2 : 24),
        child: Row(
          mainAxisAlignment:
              compact ? MainAxisAlignment.start : MainAxisAlignment.center,
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Icon(Icons.lock_outline,
                size: compact ? 16 : 22, color: context.picposMuted),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                tr('غير متاح'),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 13 : 14,
                  fontWeight: FontWeight.w700,
                  color: context.picposMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// هيكلُ تحميلٍ ساكن (بلا حركةٍ كي لا يعطّل `pumpAndSettle` ولا يُتعِب العين).
class FinanceSkeleton extends StatelessWidget {
  const FinanceSkeleton({super.key, this.height = 120, this.lines = 3});

  final double height;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final fill = context.picposHairline.withValues(alpha: 0.55);
    return Semantics(
      label: tr('جارٍ التحميل'),
      child: SizedBox(
        height: height,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < lines; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: i.isEven ? 1 : 0.7,
                  child: Container(
                    height: 12,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// خطأٌ مدمَج بزرّ إعادة المحاولة.
class FinanceErrorTile extends StatelessWidget {
  const FinanceErrorTile({super.key, required this.onRetry, this.height = 96});

  final VoidCallback onRetry;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            Icon(Icons.error_outline,
                size: IconScale.action, color: Theme.of(context).colorScheme.error),
            Text(
              tr('تعذّر تحميل المؤشرات المالية'),
              style: TextStyle(fontSize: FontScale.compat125, color: context.picposSecondary),
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: IconScale.small),
              label: Text(tr('إعادة المحاولة')),
            ),
          ],
        ),
      ),
    );
  }
}

/// نصُّ حالةٍ فارغةٍ مدمَج.
class FinanceEmptyTile extends StatelessWidget {
  const FinanceEmptyTile({super.key, required this.label, this.height = 96});

  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Center(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: FontScale.compat125, color: context.picposMuted),
        ),
      ),
    );
  }
}

/// يعالج `AsyncValue<FinanceResult<T>>`: تحميلٌ ← هيكل · خطأٌ ← إعادة محاولة ·
/// `FinanceLocked` ← «غير متاح» · فارغٌ ← [emptyLabel] · وإلا [builder].
class FinanceAsync<T> extends StatelessWidget {
  const FinanceAsync({
    super.key,
    required this.value,
    required this.onRetry,
    required this.builder,
    this.isEmpty,
    this.emptyLabel = '',
    this.height = 120,
    this.frame,
  });

  final AsyncValue<FinanceResult<T>> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;
  final bool Function(T data)? isEmpty;
  final String emptyLabel;
  final double height;

  /// يلفّ حالاتِ التحميل/الخطأ/القفل/الفراغ فقط (لا [builder]) — لأقسامٍ
  /// يرسم [builder] بطاقتَها بنفسه (الجداول) فتبقى ببطاقةٍ وعنوانٍ في كلّ حالة.
  final Widget Function(Widget state)? frame;

  @override
  Widget build(BuildContext context) {
    Widget f(Widget w) => frame?.call(w) ?? w;
    return value.when(
      loading: () => f(FinanceSkeleton(height: height)),
      error: (_, _) => f(FinanceErrorTile(onRetry: onRetry, height: height)),
      data: (r) => switch (r) {
        FinanceLocked<T>() => f(const FinanceLockedTile()),
        FinanceData<T>(:final value) => (isEmpty?.call(value) ?? false)
            ? f(FinanceEmptyTile(label: emptyLabel, height: height))
            : builder(value),
      },
    );
  }
}
