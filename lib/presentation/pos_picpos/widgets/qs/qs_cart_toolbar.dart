// شريطُ «سلة المبيعات»: العنوانُ وعددُ السطور، ثم إجراءاتُ السلّة. يصغّر
// الإجراءاتِ بدل أن يفيض حين يضيق العمود.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../data/providers/providers.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos/providers/cart_controller.dart';
import '../picpos_customer_receipt_button.dart';
import '../picpos_display_settings.dart';
import '../picpos_offers_button.dart';
import '../picpos_pos_text.dart';

class QsCartToolbar extends ConsumerWidget {
  const QsCartToolbar({
    super.key,
    required this.sizeRatio,
    required this.onSizeRatio,
    required this.onRefocusScanner,
    required this.oversellBadge,
    required this.returnEntryToggle,
    required this.clearCartButton,
  });

  /// نسبةُ العرض المختارة.
  final double sizeRatio;
  final ValueChanged<double> onSizeRatio;
  final VoidCallback onRefocusScanner;

  final Widget oversellBadge;
  final Widget returnEntryToggle;
  final Widget clearCartButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines =
        ref.watch(cartControllerProvider.select((s) => s.items.length));
    // خارج `LayoutBuilder` عمداً: `watch` داخله يقع خارج `build`.
    final locked = ref.watch(posCartRatioLockedProvider).value ?? false;
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            if (box.maxWidth >= 600) ...[
              Text(tr('سلة المبيعات'), style: PicPosText.v(context, 13)),
              const SizedBox(width: 6),
              Text(tr('{p0} سطور', {'p0': lines}),
                  style: PicPosText.l(context, 11)),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ratioMenu(context, locked),
                      PicPosCustomerReceiptButton(onClosed: onRefocusScanner),
                      const SizedBox(width: 5),
                      // تظهر فقط لما السماحُ بالسالب مفتوحٌ لهذه الفاتورة.
                      oversellBadge,
                      // مرتجعٌ بلا فاتورة: المسحُ يصير سطرَ مرتجع.
                      returnEntryToggle,
                      PicPosOffersButton(onClosed: onRefocusScanner),
                      // «إعداد العرض».
                      const PicPosDisplaySettingsButton(),
                      const SizedBox(width: 5),
                      clearCartButton,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// نسبُ عرض السلّة الجاهزة؛ تختفي حين يقفل المديرُ العرض.
  Widget _ratioMenu(BuildContext context, bool locked) {
    final icon = Icon(PhosphorIconsBold.arrowsHorizontal,
        size: IconScale.compact, color: context.picposMuted);
    if (locked) {
      return Tooltip(
        message: tr('عرض المنطقة مقفول من الإعدادات'),
        child: Padding(padding: const EdgeInsets.all(5), child: icon),
      );
    }
    return PopupMenuButton<double>(
      key: const Key('qs_ratio_menu'),
      tooltip: tr('عرض منطقة السلة'),
      padding: EdgeInsets.zero,
      onSelected: onSizeRatio,
      itemBuilder: (_) => [
        // مدى نصيب الوسط 40–60% (`QsColumns`): نسبةُ 30٪ كانت تُقصّ إلى 40٪.
        for (final r in const [0.40, 0.50, 0.60])
          CheckedPopupMenuItem(
            value: r,
            checked: (sizeRatio - r).abs() < 0.02,
            child: Text(tr('{p0}٪', {'p0': (r * 100).round()})),
          ),
      ],
      child: Padding(padding: const EdgeInsets.all(5), child: icon),
    );
  }
}
