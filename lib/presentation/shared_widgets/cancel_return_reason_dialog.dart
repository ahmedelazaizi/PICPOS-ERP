// حوارُ تأكيد «إلغاء المرتجع» بسببٍ إلزاميّ — يُسجَّل في سجلّ النشاط.
//
// نفسُ الحوار الذي في شاشة PicPos (مفتاحا `cancel_return_reason` و
// `cancel_return_confirm`) لتستعمله الشاشةُ القديمةُ بلا نسخةٍ ثانية.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';

/// يرجع السببَ (غيرَ فارغ) عند التأكيد، و`null` عند التراجع.
Future<String?> askCancelReturnReason(
  BuildContext context, {
  required String originalInvoiceNumber,
  required double returnAmount,
}) async {
  final reason = TextEditingController();
  final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Row(
              children: [
                const Icon(PhosphorIconsBold.warning, color: AppColors.error),
                const SizedBox(width: 8),
                Text(tr('تأكيد إلغاء المرتجع')),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('cancel_return_reason'),
                  controller: reason,
                  onChanged: (_) => setLocal(() {}),
                  decoration: InputDecoration(
                    labelText: tr('سبب الإلغاء (إلزامي)'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(tr('فاتورة: {p0}', {'p0': originalInvoiceNumber})),
                const SizedBox(height: 8),
                Text(
                  tr('المبلغ: {p0} {p1}', {
                    'p0': returnAmount.toStringAsFixed(
                      AppConstants.decimalPlaces,
                    ),
                    'p1': AppConstants.currencySymbolAr,
                  }),
                ),
                const SizedBox(height: 12),
                Text(
                  tr('سيتم إرجاع المبلغ للكاش وخصم الأصناف مرة أخرى من المخزون'),
                  style: const TextStyle(fontSize: 12, color: Colors.orange),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('تراجع')),
              ),
              ElevatedButton(
                key: const Key('cancel_return_confirm'),
                onPressed: reason.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                ),
                child: Text(
                  tr('إلغاء المرتجع'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final text = reason.text.trim();
    return ok == true && text.isNotEmpty ? text : null;
}
