import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../pos/providers/cart_controller.dart';
import '../providers/picpos_last_invoice_provider.dart';
import '../../picpos_shell/picpos_surface.dart';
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
      ],
    );
  }
}


