import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../pos/providers/cart_controller.dart';
import '../providers/picpos_last_invoice_provider.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'picpos_loyalty_redeem_dialog.dart';
import 'picpos_pos_text.dart';

/// رصيدُ نقاط الولاء للعميل المختار — من البرنامج النشط. يُخفى كلّياً (لا
/// يشغل مكاناً) حين لا عميل أو لا برنامج نشط أو لا رصيد، فلا يتغيّر شكل
/// الترويسة لمن لا يستعمل الولاء. يُعاد حسابه بعد كلّ فاتورةٍ جديدة.
final _posLoyaltyBalanceProvider =
    FutureProvider.autoDispose.family<int?, int>((ref, customerId) async {
  ref.watch(picposLastInvoiceProvider);
  final db = ref.watch(databaseProvider);
  final program = await db.activeLoyaltyProgramOrdered();
  if (program == null) return null;
  final balance = await db.loyaltyBalanceForCustomer(customerId);
  return balance > 0 ? balance : null;
});

class PicPosPointsSegment extends ConsumerWidget {
  const PicPosPointsSegment({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(cartControllerProvider).selectedCustomerId;
    if (id == null) return const SizedBox.shrink();
    final pts = ref.watch(_posLoyaltyBalanceProvider(id)).value;
    if (pts == null) return const SizedBox.shrink();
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
                    size: 12, color: PicPosText.labelOf(context)),
                const SizedBox(width: 4),
                Text(tr('نقاط الولاء'), style: PicPosText.l(context, 10)),
              ],
            ),
            const SizedBox(height: 2),
            Text('$pts',
                style: PicPosText.v(context, 13, color: AppColors.primary)),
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


