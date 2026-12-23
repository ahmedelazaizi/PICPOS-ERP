// «سند قبض من عميل» فوق منطقة السلة في البيع السريع (`pos_customer_receipt`).
// يفتح حوار سند القبض PicPos القائم مقيَّداً بدرج وردية الكاشير؛ لا يمسّ السلة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../services/pos_customer_receipt_rules.dart';
import '../../pos/providers/cart_controller.dart';
import '../../treasury_picpos/widgets/receipt_dialog_pos_mode.dart';
import '../../treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
import '../../widgets/permission_guard.dart';
import 'picpos_pos_text.dart';

/// يفتح حوار القبض للكاشير الحالي. العميل المسجَّل المختار في السلة يُسبق
/// اختياره؛ العميل النقدي لا يُختار أبداً.
Future<void> openPicPosCustomerReceipt(
    BuildContext context, WidgetRef ref) async {
  if (!await ensurePermission(
    ref,
    context,
    PermissionCodes.posCustomerReceipt,
    actionName: tr('سند قبض من البيع السريع'),
  )) {
    return;
  }
  final db = ref.read(databaseProvider);
  final userId = ref.read(authProvider).user?.id;
  if (userId == null) return;
  final open = await PosCustomerReceiptRules.openDrawer(db, userId);
  if (!context.mounted) return;
  if (open == null) {
    AppToast.show(context, tr('افتح وردية قبل تسجيل سند القبض'),
        type: ToastType.error);
    return;
  }
  final mode = ReceiptPosMode(
    userId: userId,
    drawer: _safeData(open.drawer),
    branchId: open.branchId,
    cashCustomerId: await db.systemPartyId(kSystemRoleCashCustomer),
  );
  final selected = ref.read(cartControllerProvider).selectedCustomerId;
  var party = selected == null ? null : await db.getPartyById(selected);
  if (party != null && !mode.acceptsParty(party)) party = null;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) =>
        ReceiptVoucherDialogPicpos(initialParty: party, pos: mode),
  );
}

SafeData _safeData(Safe s) => SafeData(
      id: s.id,
      name: s.name,
      safeType: s.safeType,
      balance: s.balance,
      isDefault: s.isDefault,
      isActive: s.isActive,
      bankName: s.bankName,
      accountNumber: s.accountNumber,
      costCenterId: s.costCenterId,
      branchId: s.branchId,
      linkedAccountId: s.linkedAccountId,
    );

/// يملأ المساحة المتبقية من شريط أدوات السلة؛ أيقونة فقط حين تضيق.
class PicPosCustomerReceiptButton extends ConsumerWidget {
  const PicPosCustomerReceiptButton({super.key, this.onClosed});

  /// بعد إغلاق الحوار (لإعادة التركيز على قارئ الباركود).
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms =
        ref.watch(currentUserPermissionsProvider).value ?? const <String>[];
    if (!hasPermissionWithAdminBypass(
        perms, PermissionCodes.posCustomerReceipt)) {
      return const SizedBox.shrink();
    }
    final label = tr('سند قبض عميل');
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 26) return const SizedBox.shrink();
        final wide = box.maxWidth >= 110;
        return Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Tooltip(
            message: label,
            child: InkWell(
              key: const Key('picpos_customer_receipt_button'),
              borderRadius: BorderRadius.circular(6),
              onTap: () async {
                await openPicPosCustomerReceipt(context, ref);
                onClosed?.call();
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.success),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(PhosphorIconsBold.handCoins,
                        size: IconScale.micro, color: AppColors.success),
                    if (wide) ...[
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PicPosText.v(context, FontScale.micro),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
