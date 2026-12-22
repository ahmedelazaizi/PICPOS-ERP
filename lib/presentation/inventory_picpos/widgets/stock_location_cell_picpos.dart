import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../providers/product_location_labels_provider.dart';
import 'assign_location_dialog_picpos.dart';

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// نصُّ التلميح: سطرٌ لكلّ موقعٍ «الكود · الاسم — الكمية».
String locationTooltip(LocationLabel label) => label.entries
    .map(
      (e) =>
          '${e.code}${e.name == null || e.name!.isEmpty ? '' : ' · ${e.name}'}'
          ' — ${_qty(e.quantity)}',
    )
    .join('\n');

/// عمودُ «الموقع»: الموقعُ الرئيسيّ ثم «+N» عند تعدّد المواقع (مع تلميحٍ بالتفصيل
/// والكمية لكلّ موقع)، و«بدون موقع» حين لا موقعَ أو الموقعُ افتراضيّ.
/// يقرأ المزوّدَ مرّةً لكلّ المستودع (لا استعلامَ لكلّ صنف).
class StockLocationCellPicpos extends ConsumerWidget {
  const StockLocationCellPicpos({super.key, required this.productId});

  final int productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final warehouseId = ref.watch(locationColumnWarehouseIdProvider);
    final label = warehouseId == null
        ? null
        : ref.watch(
            productLocationLabelsProvider(
              warehouseId,
            ).select((a) => a.value?[productId]),
          );
    return StockLocationLabelView(label: label ?? LocationLabel.none);
  }
}

/// عرضٌ خالصٌ للتسمية (قابلٌ للاختبار بلا مزوّدات).
class StockLocationLabelView extends StatelessWidget {
  const StockLocationLabelView({super.key, required this.label});

  final LocationLabel label;

  @override
  Widget build(BuildContext context) {
    final primary = label.primary;
    if (primary == null) {
      return Text(
        tr('بدون موقع'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted),
      );
    }
    final child = Row(
      children: [
        Flexible(
          child: Text(
            primary.code,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: FontScale.bodySmall, fontWeight: FontWeight.w600),
          ),
        ),
        if (label.extraCount > 0) ...[
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '+${label.extraCount}',
              style: const TextStyle(fontSize: FontScale.micro, color: AppColors.info),
            ),
          ),
        ],
      ],
    );
    return Tooltip(message: locationTooltip(label), child: child);
  }
}

/// إجراءُ الصفّ «تحديد الموقع» (يفتح نافذةَ التخصيص).
class StockLocationActionPicpos extends ConsumerWidget {
  const StockLocationActionPicpos({
    super.key,
    required this.productId,
    required this.productName,
  });

  final int productId;
  final String productName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(PhosphorIconsRegular.mapPin, size: IconScale.action),
      tooltip: tr('تحديد الموقع'),
      color: AppColors.success,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      onPressed: () {
        final warehouseId = ref.read(locationColumnWarehouseIdProvider);
        if (warehouseId == null) return;
        AssignLocationDialogPicpos.show(
          context,
          productId: productId,
          productName: productName,
          warehouseId: warehouseId,
        );
      },
    );
  }
}
