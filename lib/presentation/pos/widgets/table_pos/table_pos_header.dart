// 08 — رأسُ الطلب: الطاولةُ والمنطقةُ والضيوفُ والعميلُ والمرجع، والرجوعُ إلى
// الطاولات مع الاحتفاظ بالطلب.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/design_system/spacing.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos_picpos/widgets/picpos_one_time_customer.dart';
import '../../../tables_picpos/widgets/restaurant_style.dart';
import '../../../widgets/permission_guard.dart';
import '../../providers/cart_controller.dart';
import '../pos_customer_selection_dialog.dart';

class TablePosHeader extends ConsumerWidget {
  const TablePosHeader({
    super.key,
    required this.tableName,
    required this.onBack,
    required this.arranging,
    required this.onToggleArrange,
    this.sectionName,
    this.guestCount,
    this.capacity,
    this.sessionNo,
    this.reference,
    this.onGuests,
    this.onCustomerChanged,
  });

  final String tableName;
  final VoidCallback onBack;
  final String? sectionName;
  final int? guestCount;
  final int? capacity;

  /// رقمُ الجلسة؛ وجلسةٌ من إصدارٍ أقدم تعرض [reference].
  final String? sessionNo;

  /// `T<طاولة>-<طلب>`: الرقمُ المطبوعُ على حساب الضيف.
  final String? reference;

  /// تعديلُ عدد الضيوف؛ `null` يخفي الزرّ (رئيسيٌّ لا يعرف الأمر).
  final VoidCallback? onGuests;

  /// بعد اختيار عميلٍ من القائمة: يُحفظ على الطلب.
  final Future<void> Function()? onCustomerChanged;

  /// شبكةُ الأصناف القديمة معروضةٌ لترتيبها.
  final bool arranging;
  final VoidCallback onToggleArrange;

  static String customerLabel(CartState cart) =>
      cart.selectedCustomerName ??
      (cart.adhocCustomerName?.trim().isNotEmpty ?? false
          ? cart.adhocCustomerName!.trim()
          : tr('عميل نقدي'));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(cartControllerProvider.select(customerLabel));
    final guests = guestCount;
    final overCapacity =
        guests != null && capacity != null && guests > capacity!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('طلب {p0}', {'p0': tableName}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.title,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                    height: 1.3,
                  ),
                ),
                Text.rich(
                  TextSpan(children: [
                    if (sectionName?.isNotEmpty ?? false)
                      TextSpan(text: '$sectionName · '),
                    if (guests != null)
                      TextSpan(
                        text: overCapacity
                            ? tr('{p0} ضيوف (السعة {p1}) · ',
                                {'p0': guests, 'p1': capacity})
                            : tr('{p0} ضيوف · ', {'p0': guests}),
                        style: overCapacity
                            ? TextStyle(
                                color: context.restaurantAmberInk,
                                fontWeight: FontWeight.w700)
                            : null,
                      ),
                    TextSpan(text: customer),
                    if (sessionNo != null)
                      TextSpan(text: tr(' · جلسة {p0}', {'p0': sessionNo}))
                    else if (reference != null)
                      TextSpan(
                          text: tr(' · مرجع {p0}', {'p0': reference})),
                  ]),
                  key: const Key('table_order_subtitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: FontScale.caption, color: context.picposMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: Spacing.sm),
          _customerMenu(context, ref),
          const SizedBox(width: Spacing.sm),
          if (onGuests != null) ...[
            OutlinedButton(
              key: const Key('table_order_guests'),
              onPressed: onGuests,
              style: RestaurantButtons.outlined(context, height: 34),
              child: Text(tr('عدد الضيوف')),
            ),
            const SizedBox(width: Spacing.sm),
          ],
          OutlinedButton(
            key: const Key('table_order_back'),
            onPressed: onBack,
            style: RestaurantButtons.outlined(context, height: 34),
            child: Text(tr('رجوع للطاولات')),
          ),
          IconButton(
            key: const Key('table_order_arrange'),
            tooltip: arranging
                ? tr('العودة إلى المجموعات')
                : tr('ترتيب الأصناف'),
            color: arranging ? context.restaurantBlueInk : context.picposText,
            icon: Icon(
              arranging
                  ? PhosphorIconsBold.squaresFour
                  : PhosphorIconsBold.arrowsOutCardinal,
              size: IconScale.action,
            ),
            onPressed: onToggleArrange,
          ),
        ],
      ),
    );
  }

  /// العميلُ على السلّة، فتحمله الفاتورة؛ و[onCustomerChanged] يحفظه على الطلب.
  Widget _customerMenu(BuildContext context, WidgetRef ref) {
    Future<bool> allowed() => ensurePermission(
        ref, context, PermissionCodes.posCustomerSelect,
        actionName: tr('اختيار عميل للفاتورة'));
    final cart = ref.read(cartControllerProvider.notifier);
    return PopupMenuButton<Future<void> Function()>(
      key: const Key('table_order_customer'),
      tooltip: tr('العميل'),
      onSelected: (run) async {
        await run();
        await onCustomerChanged?.call();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () async {
            cart
              ..setCustomer(null, null)
              ..setAdhocCustomer();
          },
          child: Text(tr('عميل نقدي')),
        ),
        PopupMenuItem(
          value: () async {
            if (await allowed() && context.mounted) {
              await PosCustomerSelectionDialog.show(context);
            }
          },
          child: Text(tr('عميل مسجّل أو جديد')),
        ),
        PopupMenuItem(
          value: () async {
            if (!await allowed() || !context.mounted) return;
            // الاسمُ النصيُّ لعميلٍ نقديّ: يُطبع ولا ذمةَ له.
            cart.setCustomer(null, null);
            await editPicPosOneTimeCustomer(context, ref);
          },
          child: Text(tr('اسم نصي يُطبع على الفاتورة فقط')),
        ),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.picposHairline),
        ),
        child: Text(
          tr('العميل'),
          style: TextStyle(
            fontSize: FontScale.bodySmall,
            fontWeight: FontWeight.w700,
            color: context.picposText,
          ),
        ),
      ),
    );
  }
}
