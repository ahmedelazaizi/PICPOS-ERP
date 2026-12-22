import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../../core/constants/payment_methods.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../pos/providers/pos_controller.dart';
import '../../pos/providers/pos_notification_provider.dart';
import '../../pos/widgets/pos_invoice_items_view.dart';
import '../../widgets/permission_guard.dart';
import '../../widgets/print_decision_toast.dart';
import '../providers/picpos_last_invoice_provider.dart';
import '../../widgets/invoice_ref_text.dart';
import 'picpos_pos_text.dart';

/// «الفاتورة السابقة» — آخر فاتورة للكاشير الحالي، بأصنافها وكمياتها
/// ومجموعها، مع إعادة الطباعة (طلب ٩).
///
/// أخد خانة زر «طباعة F3» القديم في صف الأزرار: الطباعة انتقلت جوه `دفع`
/// (طلب ١) فالخانة اتفرّغت، والحاجة اللي الكاشير بيطلبها فعلاً في المكان ده هي
/// «العميل رجع، وريني آخر فاتورة واطبعها تاني».
///
/// بيقرأ من [picposLastInvoiceProvider] — **نفس** مصدر رقم الفاتورة في
/// الترويسة، فمستحيل الاتنين يعرضوا فاتورتين مختلفتين.
class PicPosLastInvoiceDialog extends ConsumerWidget {
  const PicPosLastInvoiceDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: Directionality.of(ctx),
        child: const PicPosLastInvoiceDialog(),
      ),
    );
  }

  // كانت هنا خريطةٌ محلّية من سبعِ خرائطَ لا تتفق — وكانت **بلا `bank`**،
  // فالفاتورةُ المدفوعةُ بنكياً تظهر بالمفتاح الإنجليزيّ الخام.
  // [PaymentMethods.label] تعطي نفسَ التسميات وتضيف الناقص.

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(picposLastInvoiceProvider);

    return async.when(
      loading: () => const AlertDialog(
        content: SizedBox(
          height: 90,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (e, _) => AlertDialog(
        title: Text(tr('الفاتورة السابقة'), style: PicPosText.v(context, 16)),
        content: Text(
          tr('تعذّر التحميل: {e}', {'e': e}),
          style: PicPosText.v(context, 13),
        ),
        actions: [_closeButton(context)],
      ),
      data: (invoice) {
        if (invoice == null) return _empty(context);

        final t = invoice.createdAt;
        final time =
            '${t.hour.toString().padLeft(2, '0')}:'
            '${t.minute.toString().padLeft(2, '0')}';

        return AlertDialog(
          title: Row(
            children: [
              const Icon(PhosphorIconsBold.receipt, color: AppColors.info),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('فاتورة {p0}', {'p0': invoiceRefLtr(invoice.invoiceNumber)}),
                  style: PicPosText.v(context, 16),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: context.picposField,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.picposHairline),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        PhosphorIconsBold.clock,
                        size: IconScale.compact,
                        color: context.picposMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(time, style: PicPosText.v(context, 12)),
                      const SizedBox(width: 12),
                      Icon(
                        PhosphorIconsBold.wallet,
                        size: IconScale.compact,
                        color: context.picposMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        PaymentMethods.label(invoice.paymentMethod),
                        style: PicPosText.v(context, 12),
                      ),
                      if (invoice.orderNumber != null) ...[
                        const SizedBox(width: 12),
                        Icon(
                          PhosphorIconsBold.hash,
                          size: IconScale.compact,
                          color: context.picposMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          tr('طلب {p0}', {'p0': invoice.orderNumber}),
                          style: PicPosText.v(context, 12),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                PosInvoiceItemsView(
                  invoiceId: invoice.id,
                  invoiceTotal: invoice.total,
                  maxHeight: 320,
                ),
              ],
            ),
          ),
          actions: [
            _closeButton(context),
            PermissionGuard(
              permission: PermissionCodes.posPrint,
              child: ElevatedButton.icon(
                onPressed: () => _reprint(context, ref, invoice.id),
                icon: const Icon(PhosphorIconsBold.printer, size: IconScale.action),
                label: Text(tr('إعادة الطباعة')),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _empty(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        Icon(PhosphorIconsBold.receiptX, color: context.picposMuted),
        const SizedBox(width: 8),
        Text(tr('الفاتورة السابقة'), style: PicPosText.v(context, 16)),
      ],
    ),
    content: Text(
      tr('لا توجد فاتورة سابقة في هذه الوردية'),
      style: PicPosText.l(context, 14),
    ),
    actions: [_closeButton(context)],
  );

  Widget _closeButton(BuildContext context) => TextButton(
    onPressed: () => Navigator.pop(context),
    child: Text(tr('إغلاق'), style: PicPosText.l(context, 14)),
  );

  Future<void> _reprint(
    BuildContext context,
    WidgetRef ref,
    int invoiceId,
  ) async {
    try {
      // الإخفاقُ التشغيليّ يرجع قيمةً، بينما خطأُ القالب يُعرض من الاستثناء.
      final printed = await ref
          .read(posControllerProvider.notifier)
          .printInvoice(invoiceId);
      if (context.mounted) {
        showPrintDecisionIfAny(context);
        showPosToast(
          context,
          ref,
          printed
              ? tr('تمت إعادة الطباعة')
              : tr('تعذّرت الطباعة — تأكد من الطابعة'),
          type: printed
              ? PosNotificationType.success
              : PosNotificationType.warning,
        );
      }
    } catch (e) {
      if (context.mounted) {
        showPosToast(
          context,
          ref,
          tr('تعذّرت الطباعة: {e}', {'e': e}),
          type: PosNotificationType.error,
        );
      }
    }
  }
}
