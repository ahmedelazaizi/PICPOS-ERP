import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';

/// ذيلُ نافذةِ تكوينِ الصنف: الملاحظة، الكمية، الإجمالي الحيّ، والأزرار.
class ConfiguratorFooter extends StatelessWidget {
  const ConfiguratorFooter({
    super.key,
    required this.totalExtra,
    required this.onCancel,
    required this.onConfirm,
    this.onSkip,
    this.unitPrice,
    this.quantity = 1,
    this.onQuantity,
    this.noteField,
  });

  final double totalExtra;

  /// سعرُ السطر قبل الإضافات؛ `null` = غيرُ معروف فلا يُعرض إجمالي.
  final double? unitPrice;
  final double quantity;

  /// `null` = الكميةُ لا تُعدَّل من هنا (سطرٌ قائمٌ أو صنفٌ موزون).
  final ValueChanged<double>? onQuantity;

  /// `null` = توجد مجموعةٌ إلزاميّة فلا زرَّ «بدون إضافات».
  final VoidCallback? onSkip;
  final VoidCallback onCancel;
  final VoidCallback? onConfirm;
  final Widget? noteField;

  String _money(double value) =>
      '${value.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}';

  String get _quantityText => quantity == quantity.roundToDouble()
      ? quantity.toStringAsFixed(0)
      : quantity.toStringAsFixed(3);

  Widget _stepper(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('configurator-minus'),
            onPressed:
                quantity > 1 ? () => onQuantity!(quantity - 1) : null,
            icon: const Icon(PhosphorIconsBold.minus, size: IconScale.action),
          ),
          Text(
            _quantityText,
            style: const TextStyle(
                fontSize: FontScale.title, fontWeight: FontWeight.w900),
          ),
          IconButton(
            key: const ValueKey('configurator-plus'),
            onPressed: () => onQuantity!(quantity + 1),
            icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final price = unitPrice;
    final summary = [
      if (totalExtra > 0)
        tr('إضافات: +{p0} {p1}', {
          'p0': totalExtra.toStringAsFixed(AppConstants.decimalPlaces),
          'p1': AppConstants.currencySymbolEn,
        }),
      if (price != null && onQuantity == null && quantity != 1)
        '$_quantityText × ${_money(price + totalExtra)}',
    ].join('  ·  ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(top: BorderSide(color: context.picposHairline)),
        borderRadius:
            const BorderRadius.vertical(bottom: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (noteField != null) ...[
            noteField!,
            const SizedBox(height: 12),
          ],
          if (price != null || summary.isNotEmpty) ...[
            Row(
              children: [
                if (onQuantity != null) _stepper(context),
                Expanded(
                  child: Text(
                    summary,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w900,
                      fontSize: FontScale.body,
                    ),
                  ),
                ),
                if (price != null)
                  Text(
                    tr('الإجمالي: {p0}',
                        {'p0': _money((price + totalExtra) * quantity)}),
                    key: const ValueKey('configurator-total'),
                    style: const TextStyle(
                        fontSize: FontScale.title,
                        fontWeight: FontWeight.w900),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(onPressed: onCancel, child: Text(tr('إلغاء'))),
              if (onSkip != null)
                OutlinedButton.icon(
                  onPressed: onSkip,
                  icon: const Icon(PhosphorIconsBold.minus,
                      size: IconScale.small),
                  label: Text(tr('بدون إضافات')),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                  ),
                ),
              FilledButton.icon(
                onPressed: onConfirm,
                icon: const Icon(PhosphorIconsBold.check,
                    size: IconScale.small),
                label: Text(tr('تأكيد الاختيارات')),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 12),
                  backgroundColor: AppColors.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
