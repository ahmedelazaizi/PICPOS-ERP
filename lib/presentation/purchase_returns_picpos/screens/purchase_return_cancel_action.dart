// فعلُ «إلغاء المرتجع» في سجلّ مردودات المشتريات — بلاغ المختبِر «لا يمكن حذفه».
// الاستدعاءُ من صفٍّ معتمَد؛ الحارسُ `purchases_return_delete` عند الزرّ.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../services/purchase_return_cancel_service.dart';

/// يسأل عن السبب ثمّ يلغي صافيَ مرتجعات الفاتورة. يعيد true عند النجاح.
Future<bool> confirmAndCancelPurchaseReturn({
  required BuildContext context,
  required WidgetRef ref,
  required int invoiceId,
  required String invoiceLabel,
}) async {
  final reason = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('إلغاء المرتجع')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'يُعاد المخزون إلى الوضع السابق ويُعكس قيد المرتجع ورصيد المورّد '
                'وحركة الخزنة للفاتورة {p0}. لا يمكن التراجع.',
                {'p0': invoiceLabel},
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('purchase_return_cancel_reason'),
              controller: reason,
              decoration: InputDecoration(labelText: tr('سبب الإلغاء (مطلوب)')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('تراجع')),
        ),
        FilledButton(
          key: const Key('purchase_return_cancel_confirm'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('إلغاء المرتجع')),
        ),
      ],
    ),
  );
  final why = reason.text;
  reason.dispose();
  if (ok != true || !context.mounted) return false;
  try {
    final user = ref.read(authProvider).user;
    await PurchaseReturnCancelService(
      ref.read(databaseProvider),
      ref.read(purchasesRepositoryProvider),
    ).cancel(
      invoiceId: invoiceId,
      reason: why,
      userId: user?.id,
      userName: user?.username ?? '',
    );
    if (context.mounted) {
      AppToast.show(context, tr('أُلغي المرتجع'), type: ToastType.success);
    }
    return true;
  } on PurchaseReturnCancelException catch (e) {
    if (context.mounted) {
      AppToast.show(context, e.message, type: ToastType.error);
    }
    return false;
  } catch (e, stack) {
    if (context.mounted) AppErrorHandler.handle(context, e, stack);
    return false;
  }
}
