import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../providers/pos_return_entry_provider.dart';
import '../providers/pos_return_mode_provider.dart';
import 'picpos_offers_dialog.dart';
import 'picpos_pos_text.dart';

/// زرُّ «العروض» أعلى لوحة الأصناف: يفتح حوارَ اختيار العرض.
///
/// يظهر بإعداد «زر العروض» (`show_offers_button_pos`)، ويختفي في وضعَي المرتجع
/// كما يُحجب باركود العرض فيهما.
class PicPosOffersButton extends ConsumerWidget {
  const PicPosOffersButton({super.key, this.onClosed});

  /// بعد إغلاق الحوار (لإعادة التركيز على قارئ الباركود).
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(showOffersButtonProvider).value ?? true;
    final returning = ref.watch(posReturnModeProvider) != null ||
        ref.watch(posReturnEntryModeProvider);
    if (!shown || returning) return const SizedBox.shrink();
    final color = PicPosText.readableOn(context, AppColors.warning);
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Tooltip(
        message: tr('إضافة عرض إلى السلة'),
        child: InkWell(
          key: const Key('picpos_offers_button'),
          borderRadius: BorderRadius.circular(6),
          onTap: () async {
            await PicPosOffersDialog.show(context);
            onClosed?.call();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PhosphorIconsBold.tag,
                    size: IconScale.compact, color: color),
                const SizedBox(width: 4),
                Text(tr('العروض'),
                    style:
                        PicPosText.l(context, FontScale.micro, color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
