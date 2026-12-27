// ملخّصُ الطلب وأفعالُه الثابتة أسفلَ السلّة: المجموعُ والمدفوعُ والمتبقي،
// والإرسالُ للمطبخ، والتحصيل، والحفظُ والطباعة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/design_system/type_scale.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../domain/models/order_cart_rows.dart';
import '../../../../domain/models/table_order_totals.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../tables_picpos/widgets/restaurant_frame.dart'
    show assistantGapOf;
import '../../../tables_picpos/widgets/restaurant_style.dart';
import '../../../tables_picpos/widgets/table_session_panel.dart' show DueBox;
import '../../../widgets/permission_guard.dart';
import '../../providers/cart_controller.dart';

/// «إفراغ الطاولة»: يحذف الطلبَ كلَّه ويعيدها متاحة — الفعلُ القائم بصلاحيّته.
Widget buildClearTableButton({
  required bool enabled,
  required VoidCallback onPressed,
}) =>
    PermissionGuard(
      permission: PermissionCodes.tablesCancel,
      allowManagerOverride: true,
      actionName: tr('إفراغ / إلغاء طلب الطاولة'),
      onGranted: enabled ? onPressed : null,
      child: Builder(
        builder: (context) => IconButton(
          key: const Key('table_clear_all'),
          tooltip: tr('إفراغ الطاولة'),
          color: context.restaurantRedInk,
          icon: const Icon(PhosphorIconsBold.trash, size: IconScale.action),
          onPressed: enabled ? onPressed : null,
        ),
      ),
    );

class TablePosSummary extends ConsumerWidget {
  const TablePosSummary({
    super.key,
    required this.rows,
    required this.stateKnown,
    required this.totals,
    required this.paid,
    required this.onSendToKitchen,
    required this.onCheckout,
    required this.onSaveAndBack,
    required this.onPrintBill,
    required this.onAccountSettings,
    this.compact = false,
  });

  final List<OrderCartRow> rows;
  final bool stateKnown;

  /// إجماليُّ ما على الشاشة بخصم الطلب وضريبته، من محرّك الفاتورة نفسِه.
  final TableOrderTotals totals;
  final double paid;

  final VoidCallback onSendToKitchen;
  final VoidCallback onCheckout;
  final VoidCallback onSaveAndBack;
  final VoidCallback onPrintBill;
  final VoidCallback onAccountSettings;

  /// نافذةٌ قصيرة: الإرسالُ والتحصيلُ في صفٍّ واحد.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fresh = rows.where((r) => r.kind == OrderRowKind.fresh).length;
    final fixes = rows.where((r) => r.kind == OrderRowKind.cancelled).length;
    final lines = rows.length - fixes;
    final due = totals.total > paid ? totals.total - paid : 0.0;
    final height = compact ? 38.0 : 42.0;

    final send = PermissionGuard(
      permission: PermissionCodes.tablesAddItems,
      allowManagerOverride: true,
      actionName: tr('إرسال للمطبخ'),
      onGranted: onSendToKitchen,
      child: FilledButton(
        key: const Key('table_send_kitchen'),
        onPressed: (stateKnown ? fresh + fixes > 0 : lines > 0)
            ? onSendToKitchen
            : null,
        style: RestaurantButtons.filled(context, RestaurantColors.blue,
            height: height),
        child: FitLabel(switch ((stateKnown, fresh, fixes)) {
          (true, > 0, _) =>
            tr('إرسال الجديد للمطبخ · {p0}', {'p0': fresh}),
          (true, 0, > 0) =>
            tr('إرسال التصحيح للمطبخ · {p0}', {'p0': fixes}),
          _ => tr('إرسال الجديد للمطبخ'),
        }),
      ),
    );
    final collect = PermissionGuard(
      permission: PermissionCodes.tablesCheckout,
      allowManagerOverride: true,
      actionName: tr('تحصيل الحساب'),
      onGranted: onCheckout,
      child: FilledButton(
        key: const Key('table_checkout'),
        onPressed: onCheckout,
        style: RestaurantButtons.filled(context, RestaurantColors.green,
            height: height),
        child: FitLabel(tr('تحصيل الحساب')),
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.picposHairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, tr('المجموع قبل الإضافات'), MoneyText(totals.subtotal)),
          _row(
            context,
            _extras(),
            SizedBox(
              height: 26,
              child: OutlinedButton(
                key: const Key('table_account_settings'),
                onPressed: onAccountSettings,
                style: RestaurantButtons.outlined(context, height: 26),
                child: Text(tr('إعدادات الحساب'),
                    style: const TextStyle(fontSize: FontScale.caption)),
              ),
            ),
          ),
          _row(context, tr('المدفوع سابقاً'), MoneyText(paid)),
          const SizedBox(height: 4),
          DueBox(due: due, caption: tr('{p0} سطور', {'p0': lines})),
          const SizedBox(height: 6),
          if (compact)
            Row(children: [
              Expanded(child: send),
              const SizedBox(width: 6),
              Expanded(child: collect),
            ])
          else ...[
            send,
            const SizedBox(height: 6),
            collect,
          ],
          const SizedBox(height: 6),
          Padding(
            padding: EdgeInsetsDirectional.only(end: assistantGapOf(ref)),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('table_save_back'),
                    onPressed: onSaveAndBack,
                    style: RestaurantButtons.outlined(context, height: 34),
                    child: FitLabel(tr('حفظ ورجوع')),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton(
                    key: const Key('table_print_bill'),
                    onPressed: onPrintBill,
                    style: RestaurantButtons.outlined(context, height: 34),
                    child: FitLabel(tr('طباعة الحساب')),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _extras() {
    final parts = [
      if (totals.discount > 0)
        tr('خصم {p0}', {'p0': money(totals.discount)}),
      if (totals.taxAmount > 0)
        tr('ضريبة {p0}', {'p0': money(totals.taxAmount)}),
    ];
    return parts.isEmpty ? tr('الخصم / الضريبة') : parts.join(' · ');
  }

  Widget _row(BuildContext context, String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: FontScale.caption, color: context.picposText),
              ),
            ),
            value,
          ],
        ),
      );
}

/// إعداداتُ حساب الطلب: خصمُه وضريبتُه. التبديلُ يمرّ بـ[onToggleTax] الذي
/// يكتبها على الطلب، فالمعروضُ والمسجَّلُ واحد.
class TableAccountSettingsDialog extends ConsumerWidget {
  const TableAccountSettingsDialog({
    super.key,
    required this.discountType,
    required this.discountValue,
    required this.onToggleTax,
  });

  final String? discountType;
  final double discountValue;
  final ValueChanged<bool> onToggleTax;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartControllerProvider);
    final percent = (cart.taxRate * 100).toStringAsFixed(0);
    final discount = discountValue <= 0
        ? tr('لا خصم على الطلب')
        : discountType == 'percent'
            ? '${quantityText(discountValue)}%'
            : money(discountValue);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('إعدادات الحساب')),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('خصم الطلب')),
                trailing: Text(discount,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              SwitchListTile(
                key: const Key('table_tax_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(tr('ضريبة المبيعات')),
                subtitle: Text(cart.taxEnabled
                    ? tr('مفعلة ({taxRatePercent}%)',
                        {'taxRatePercent': percent})
                    : tr('معطلة')),
                value: cart.taxEnabled,
                onChanged: onToggleTax,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إغلاق')),
          ),
        ],
      ),
    );
  }
}
