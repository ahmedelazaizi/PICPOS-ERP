import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/loyalty_providers.dart';
import '../../../data/providers/providers.dart';
import '../../pos/providers/cart_controller.dart';
import '../providers/picpos_last_invoice_provider.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'picpos_loyalty_redeem_dialog.dart';
import 'picpos_pos_text.dart';

/// بطاقةُ نقاط الولاء للعميل المختار — من البرنامج النشط: «متاح» و«معلّق»
/// منفصلان وتحذيرٌ بما ينتهي خلال 30 يوماً. تُخفى كلّياً (لا تشغل مكاناً) حين
/// لا عميل أو لا برنامج نشط أو لا نقاط، فلا يتغيّر شكل الترويسة لمن لا يستعمل
/// الولاء. يُعاد حسابها بعد كلّ فاتورةٍ جديدة.
final _posLoyaltyCardProvider =
    FutureProvider.autoDispose.family<LoyaltyCardInfo?, int>((ref, customerId) async {
  ref.watch(picposLastInvoiceProvider);
  final info = await ref.watch(databaseProvider).loyaltyCardInfo(customerId);
  if (info == null || (info.available <= 0 && info.pending <= 0)) return null;
  return info;
});

class PicPosPointsSegment extends ConsumerWidget {
  const PicPosPointsSegment({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(cartControllerProvider).selectedCustomerId;
    if (id == null) return const SizedBox.shrink();
    final info = ref.watch(_posLoyaltyCardProvider(id)).value;
    if (info == null) return const SizedBox.shrink();
    final pts = info.available;
    final redeemed = ref.watch(cartControllerProvider).loyaltyRedeemValue;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 1,
          height: 34,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          color: context.picposHairline,
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(PhosphorIconsBold.star,
                    size: IconScale.micro, color: PicPosText.labelOf(context)),
                const SizedBox(width: 4),
                Text(tr('نقاط الولاء'), style: PicPosText.l(context, 10)),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr('متاح: {p0}', {'p0': pts}),
                    key: const Key('pos_loyalty_available'),
                    style: PicPosText.v(context, 13, color: AppColors.primary)),
                if (info.pending > 0) ...[
                  const SizedBox(width: 8),
                  Text(tr('معلّق: {p0}', {'p0': info.pending}),
                      key: const Key('pos_loyalty_pending'),
                      style: PicPosText.l(context, 11)),
                ],
              ],
            ),
            if (info.expiringSoon > 0)
              Text(
                tr('{p0} نقطة تنتهي خلال {p1} يوماً', {
                  'p0': info.expiringSoon,
                  'p1': kLoyaltyExpiryWarnDays,
                }),
                key: const Key('pos_loyalty_expiring'),
                style: PicPosText.l(context, 10, color: AppColors.warning),
              ),
          ],
        ),
        const SizedBox(width: 6),
        // «استخدام النقاط»: خصمٌ قبل الضريبة (قيمة/نسبة/نقاط) بمعاينة وأخطاء.
        Tooltip(
          message: redeemed > 0
              ? tr('خصم النقاط المطبَّق: {p0}', {'p0': redeemed.toStringAsFixed(AppConstants.decimalPlaces)})
              : tr('استخدام النقاط كخصم قبل الضريبة'),
          child: TextButton(
            key: const Key('pos_loyalty_redeem_button'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => showPicPosLoyaltyRedeemDialog(context, ref, id),
            child: Text(
              redeemed > 0
                  ? tr('نقاط: -{p0}', {'p0': redeemed.toStringAsFixed(AppConstants.decimalPlaces)})
                  : tr('استخدام النقاط'),
              style: PicPosText.l(context, 11),
            ),
          ),
        ),
      ],
    );
  }
}


