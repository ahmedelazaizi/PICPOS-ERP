// «صرف مستحقات المرتجعات» — الدفعة 4 (قرار المحاسب، البند 8). يعرض المستحقَّ
// غيرَ المصروف لكل سند مرتجع للعميل، ويؤكّد «صرف X من صندوق الدرج؟» ثم
// ينفّذ عبر `ReturnRefundPayoutService`، ويعرض رفضَها بنصٍّ عربيّ.
import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/utils/app_error_handler.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';

import '../../../core/constants/app_constants.dart';
import '../../../services/returns/return_refund_payout_service.dart';

/// نصُّ تأكيدِ الصرف — واحدٌ للحوار والاختبار.
String returnPayoutConfirmText(double amount) => tr(
      'صرف {p0} من صندوق الدرج؟',
      {'p0': amount.toStringAsFixed(AppConstants.decimalPlaces)},
    );

class ReturnPayoutDialog extends StatefulWidget {
  const ReturnPayoutDialog({
    super.key,
    required this.service,
    required this.customerId,
    required this.customerName,
    required this.payerUserId,
    this.onPaid,
  });

  final ReturnRefundPayoutService service;
  final int customerId;
  final String customerName;
  final int payerUserId;

  /// يُستدعى بعد كل صرفٍ ناجح (لتحديث السجلات).
  final VoidCallback? onPaid;

  static Future<void> show(
    BuildContext context, {
    required ReturnRefundPayoutService service,
    required int customerId,
    required String customerName,
    required int payerUserId,
    VoidCallback? onPaid,
  }) =>
      showDialog<void>(
        context: context,
        builder: (_) => ReturnPayoutDialog(
          service: service,
          customerId: customerId,
          customerName: customerName,
          payerUserId: payerUserId,
          onPaid: onPaid,
        ),
      );

  @override
  State<ReturnPayoutDialog> createState() => _ReturnPayoutDialogState();
}

class _ReturnPayoutDialogState extends State<ReturnPayoutDialog> {
  late Future<List<ReturnPayable>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = widget.service.payablesForCustomer(widget.customerId);
  }

  void _reload() => setState(() {
        _future = widget.service.payablesForCustomer(widget.customerId);
      });

  Future<void> _pay(ReturnPayable p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('تأكيد صرف مستحق المرتجع')),
          content: Text(returnPayoutConfirmText(p.payable)),
          actions: [
            TextButton(
              key: const Key('returnPayoutCancel'),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('إلغاء')),
            ),
            ElevatedButton(
              key: const Key('returnPayoutConfirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('تأكيد الصرف')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.pay(
        originalInvoiceId: p.originalInvoiceId,
        returnVoucher: p.returnVoucher,
        amount: p.payable,
        payerUserId: widget.payerUserId,
      );
      widget.onPaid?.call();
      if (mounted) {
        AppToast.show(
          context,
          tr('تم صرف {p0} للعميل', {
            'p0': p.payable.toStringAsFixed(AppConstants.decimalPlaces),
          }),
          type: ToastType.success,
        );
      }
    } catch (e, stack) {
      if (mounted) AppErrorHandler.handle(context, e, stack);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('صرف مستحقات المرتجعات — {p0}',
            {'p0': widget.customerName})),
        content: SizedBox(
          width: 460,
          child: FutureBuilder<List<ReturnPayable>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return Text(tr('تعذّر تحميل المستحقات'));
              }
              if (!snap.hasData) {
                return const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final items = snap.data!;
              if (items.isEmpty) {
                return Text(tr('لا مستحقات مرتجعات غير مصروفة لهذا العميل'));
              }
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final p in items)
                    ListTile(
                      key: Key('returnPayable_${p.returnVoucher}'),
                      title: Text(p.returnVoucher),
                      subtitle: Text(tr('المستحق: {p0}', {
                        'p0': p.payable
                            .toStringAsFixed(AppConstants.decimalPlaces),
                      })),
                      trailing: ElevatedButton(
                        key: Key('returnPayoutPay_${p.returnVoucher}'),
                        onPressed:
                            _busy || p.payable <= 0 ? null : () => _pay(p),
                        child: Text(tr('صرف')),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(tr('إغلاق')),
          ),
        ],
      ),
    );
  }
}
