// الإجراءات السريعة للرئيسية: ثمانيةُ مفاتيح ثابتة (قرار المالك Q8) **مرشَّحةٌ
// بشاشات المستخدم المسموحة** — فلا يُرسَم مفتاحٌ لشاشةٍ لا يفتحها (كان زرّاً
// ميتاً يبتلعه التنقّل بصمت). أثناء تحميل القائمة (أو فشلها) لا يُرسَم شيء:
// الفشلُ يُقفِل. أزرارٌ مسطّحة في بطاقةٍ واحدة (B)، بعنوانها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/business_profile_provider.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/readable_colors.dart';
import '../../../data/providers/auth_providers.dart'
    show userAllowedScreensProvider;
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';

class _Action {
  final String key;
  final int screen;
  final String title;
  final IconData icon;
  const _Action(this.key, this.screen, this.title, this.icon);
}

class HomeQuickActions extends ConsumerWidget {
  const HomeQuickActions({super.key, this.onNavigate});

  final void Function(int)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoiceMode = ref.watch(featureFlagsProvider).invoiceModeEnabled;
    final allowed =
        ref.watch(userAllowedScreensProvider).asData?.value ?? const <int>[];
    final actions = <_Action>[
      _Action(
          'sales',
          invoiceMode ? 17 : 1,
          invoiceMode ? tr('فاتورة مبيعات') : tr('نقطة بيع'),
          invoiceMode ? PhosphorIconsBold.fileText : PhosphorIconsBold.shoppingCart),
      _Action('add_product', 4, tr('إضافة صنف'), PhosphorIconsBold.plusCircle),
      _Action('purchases', 9, tr('فاتورة مشتريات'),
          PhosphorIconsBold.shoppingBag),
      _Action('reports', 11, tr('التقارير'), PhosphorIconsBold.chartBar),
      _Action('sales_returns', 44, tr('مرتجع مبيعات'),
          PhosphorIconsBold.arrowUDownLeft),
      _Action('purchase_returns', 45, tr('مرتجع مشتريات'),
          PhosphorIconsBold.arrowUDownRight),
      _Action('inventory', 8, tr('المخزون'), PhosphorIconsBold.warehouse),
      _Action('manufacturing', 25, tr('التصنيع'), PhosphorIconsBold.factory),
    ].where((a) => allowed.contains(a.screen)).toList();
    if (actions.isEmpty) return const SizedBox.shrink();

    return PicPosBox(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('إجراءات سريعة'),
              style: TextStyle(
                  fontSize: FontScale.bodyLarge,
                  fontWeight: FontWeight.w700,
                  color: context.picposText)),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, c) {
            const gap = 6.0;
            final cols = c.maxWidth >= 720 ? 8 : (c.maxWidth >= 360 ? 4 : 2);
            final w =
                ((c.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final a in actions)
                  SizedBox(
                    width: w,
                    height: 68,
                    child: _QuickActionButton(
                      key: Key('home_action_${a.key}'),
                      title: a.title,
                      icon: a.icon,
                      onTap: () => onNavigate?.call(a.screen),
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = context.picposField;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: IconScale.medium,
                  color: readableOn(context, context.picposBrandInk, on: bg)),
              const SizedBox(height: 2),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.caption,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: context.picposText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
