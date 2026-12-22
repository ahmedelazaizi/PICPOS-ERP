// مؤشّر «قيد الطريق» بجانب خليّة الرصيد في أرصدة المخزون: الكميةُ التي خرجت
// من المستودع المحدَّد ولم تدخل الوجهةَ بعد. يختفي حين لا شيءَ قيدَ الطريق.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/in_transit_providers.dart';
import '../../screens/inventory/inventory_notifier.dart';

/// خليّةُ الرصيد + مؤشّرُ «قيد الطريق» (إن وُجد) — صفٌّ واحد بلا ارتفاعٍ زائد.
class StockCellWithInTransit extends ConsumerWidget {
  const StockCellWithInTransit({
    super.key,
    required this.productId,
    required this.child,
  });

  final int productId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final warehouseId = ref.watch(
      inventoryNotifierProvider.select((s) => s.selectedWarehouseId),
    );
    final qty = ref
        .watch(inTransitByProductProvider(warehouseId))
        .asData
        ?.value[productId];
    if (qty == null || qty <= 0) return child;
    return Row(
      children: [
        Expanded(child: child),
        InTransitChip(quantity: qty),
      ],
    );
  }
}

class InTransitChip extends StatelessWidget {
  const InTransitChip({super.key, required this.quantity});

  final double quantity;

  @override
  Widget build(BuildContext context) {
    final text = quantity == quantity.roundToDouble()
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(2);
    return Tooltip(
      message: tr(
        'قيد الطريق: {p0} — خرجت من هذا المستودع ولم تُستلَم في الوجهة بعد',
        {'p0': text},
      ),
      child: Container(
        key: const Key('in_transit_chip'),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              PhosphorIconsBold.truck,
              size: 11,
              color: AppColors.warning,
            ),
            const SizedBox(width: 2),
            Text(
              text,
              style: const TextStyle(
                fontSize: FontScale.micro,
                fontWeight: FontWeight.w800,
                color: AppColors.warning,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
