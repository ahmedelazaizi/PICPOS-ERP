// الإجراءات السريعة للرئيسية: ثمانيةُ مفاتيح ثابتة (قرار المالك Q8) **مرشَّحةٌ
// بشاشات المستخدم المسموحة** — فلا يُرسَم مفتاحٌ لشاشةٍ لا يفتحها (كان زرّاً
// ميتاً يبتلعه التنقّل بصمت). أثناء تحميل القائمة (أو فشلها) لا يُرسَم شيء:
// الفشلُ يُقفِل. شكلُ البطاقة منقولٌ من `_QuickActionCard` القديمة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/business_profile_provider.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/readable_colors.dart';
import '../../../data/providers/auth_providers.dart'
    show userAllowedScreensProvider;
import '../../picpos_shell/picpos_surface.dart';

class _Action {
  final String key;
  final int screen;
  final String title;
  final IconData icon;
  final Color color;
  const _Action(this.key, this.screen, this.title, this.icon, this.color);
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
          invoiceMode ? PhosphorIconsBold.fileText : PhosphorIconsBold.shoppingCart,
          const Color(0xFF10B981)),
      _Action('add_product', 4, tr('إضافة صنف'), PhosphorIconsBold.plusCircle,
          const Color(0xFF6366F1)),
      _Action('purchases', 9, tr('فاتورة مشتريات'),
          PhosphorIconsBold.shoppingBag, const Color(0xFFF59E0B)),
      _Action('reports', 11, tr('التقارير'), PhosphorIconsBold.chartBar,
          const Color(0xFF3B82F6)),
      _Action('sales_returns', 44, tr('مرتجع مبيعات'),
          PhosphorIconsBold.arrowUDownLeft, const Color(0xFFEF4444)),
      _Action('purchase_returns', 45, tr('مرتجع مشتريات'),
          PhosphorIconsBold.arrowUDownRight, const Color(0xFFEC4899)),
      _Action('inventory', 8, tr('المخزون'), PhosphorIconsBold.warehouse,
          const Color(0xFF8B5CF6)),
      _Action('manufacturing', 25, tr('التصنيع'), PhosphorIconsBold.factory,
          const Color(0xFF14B8A6)),
    ].where((a) => allowed.contains(a.screen)).toList();
    if (actions.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(builder: (context, c) {
      const gap = 10.0;
      final cols = c.maxWidth >= 520 ? 4 : 2;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final a in actions)
            SizedBox(
              width: w,
              height: 80,
              child: _QuickActionCard(
                key: Key('home_action_${a.key}'),
                title: a.title,
                icon: a.icon,
                color: a.color,
                onTap: () => onNavigate?.call(a.screen),
              ),
            ),
        ],
      );
    });
  }
}

class _QuickActionCard extends StatefulWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  State<_QuickActionCard> createState() => _QuickActionCardState();
}

class _QuickActionCardState extends State<_QuickActionCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final cardBg = Color.alphaBlend(
        widget.color.withValues(alpha: _hover ? 0.06 : 0), context.picposCard);
    final ink = readableOn(context, widget.color,
        on: Color.alphaBlend(
            widget.color.withValues(alpha: _hover ? 0.15 : 0.08), cardBg));
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: _hover
                ? widget.color.withValues(alpha: 0.06)
                : context.picposCard,
            border: Border.all(
              color: _hover
                  ? widget.color.withValues(alpha: 0.35)
                  : Colors.grey.withValues(alpha: 0.12),
              width: _hover ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: _hover
                    ? widget.color.withValues(alpha: 0.15)
                    : Colors.black.withValues(alpha: 0.03),
                blurRadius: _hover ? 12 : 4,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: widget.color
                        .withValues(alpha: _hover ? 0.15 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(widget.icon,
                      color: ink, size: _hover ? 22 : 20),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: _hover ? FontWeight.w700 : FontWeight.w600,
                    color: _hover ? ink : context.picposText,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
