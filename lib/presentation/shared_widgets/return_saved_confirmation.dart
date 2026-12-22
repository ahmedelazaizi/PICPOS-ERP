// تأكيدُ حفظ مرتجع المبيعات: رقمُ المرتجع + زرُّ «عرض المرتجع».
//
// يُستعمل بعد الحفظ في استمارة السجلّ والشاشة القديمة، ويُستدعى من نقطة البيع
// بعد المرتجع السريع (`showReturnSavedConfirmation`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/sales_return_details_providers.dart';
import '../../domain/models/return_draft.dart';
import 'sales_return_details_dialog.dart';

/// رقمُ (سند) أحدثِ مرتجعٍ مرحَّلٍ للفاتورة، أو `null` إن لم يوجد/تعذّرت القراءة.
Future<String?> latestSalesReturnNumber(WidgetRef ref, int invoiceId) async {
  try {
    final entries = await ref.read(
      salesReturnsForInvoiceProvider(invoiceId).future,
    );
    final posted = [
      for (final e in entries)
        if (e.row.status == ReturnRecordStatus.posted && e.row.number != '—')
          e.row,
    ]..sort((a, b) => b.date.compareTo(a.date));
    return posted.isEmpty ? null : posted.first.number;
  } catch (_) {
    return null;
  }
}

/// كتلةُ «رقم المرتجع + عرض المرتجع» تُضمَّن في حوارٍ قائم.
class ReturnSavedNumberBlock extends StatelessWidget {
  const ReturnSavedNumberBlock({
    super.key,
    required this.returnNumber,
    required this.onView,
  });

  final String returnNumber;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        tr('رقم المرتجع: {p0}', {'p0': returnNumber}),
        key: const Key('return_saved_number'),
        style: const TextStyle(fontSize: FontScale.title, fontWeight: FontWeight.w800),
      ),
      TextButton.icon(
        key: const Key('return_saved_view'),
        onPressed: onView,
        icon: const Icon(PhosphorIconsBold.eye, size: IconScale.small),
        label: Text(tr('عرض المرتجع')),
      ),
    ],
  );
}

/// حوارُ تأكيدٍ مستقلٌّ (لنقطة البيع): «تم حفظ المرتجع رقم X» و«عرض المرتجع».
Future<void> showReturnSavedConfirmation(
  BuildContext context,
  WidgetRef ref, {
  required int originalInvoiceId,
}) async {
  final number = await latestSalesReturnNumber(ref, originalInvoiceId);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(PhosphorIconsBold.checkCircle, color: AppColors.success),
          const SizedBox(width: 8),
          Text(tr('تم حفظ المرتجع')),
        ],
      ),
      content: number == null
          ? Text(tr('تم حفظ المرتجع'))
          : ReturnSavedNumberBlock(
              returnNumber: number,
              onView: () {
                Navigator.pop(ctx);
                showLatestSalesReturnForInvoice(context, ref, originalInvoiceId);
              },
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('إغلاق')),
        ),
      ],
    ),
  );
}
