// رابطُ «عرض المرتجعات» من شاشة/حوار فاتورة البيع: يعرض المرتجعاتِ المرتبطةَ
// بتلك الفاتورة (مرحَّلةً وملغاةً ومسوّدات) ويفتح تفاصيلَ أيٍّ منها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../data/providers/sales_return_details_providers.dart';
import '../picpos_shell/picpos_dialog.dart';
import 'return_draft_support.dart';
import 'return_records_view.dart';
import 'sales_return_details_dialog.dart';

/// زرٌّ «عرض المرتجعات (n)» للفاتورة [invoiceId].
class SalesInvoiceReturnsLink extends ConsumerWidget {
  const SalesInvoiceReturnsLink({super.key, required this.invoiceId});

  final int invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref
        .watch(salesReturnsForInvoiceProvider(invoiceId))
        .asData
        ?.value
        .length;
    return TextButton.icon(
      key: const Key('invoice_view_returns'),
      onPressed: () => showInvoiceReturnsDialog(context, invoiceId),
      icon: const Icon(PhosphorIconsBold.arrowUUpLeft, size: IconScale.small),
      label: Text(
        count == null
            ? tr('عرض المرتجعات')
            : tr('عرض المرتجعات ({p0})', {'p0': count}),
      ),
    );
  }
}

Future<void> showInvoiceReturnsDialog(BuildContext context, int invoiceId) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => PicPosDialog(
        title: tr('مرتجعات الفاتورة'),
        icon: PhosphorIconsBold.arrowUUpLeft,
        width: 620,
        cancelLabel: tr('إغلاق'),
        body: [_InvoiceReturnsList(invoiceId: invoiceId)],
      ),
    );

class _InvoiceReturnsList extends ConsumerWidget {
  const _InvoiceReturnsList({required this.invoiceId});

  final int invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(salesReturnsForInvoiceProvider(invoiceId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Text('$e'),
      data: (entries) => entries.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr('لا مرتجعات مرتبطة بهذه الفاتورة'),
                key: const Key('invoice_returns_empty'),
              ),
            )
          : Column(
              key: const Key('invoice_returns_list'),
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final e in entries)
                  ListTile(
                    key: Key('invoice_return_${e.row.key}'),
                    dense: true,
                    title: Text(e.row.number),
                    subtitle: Text(
                      '${returnRecordDate(e.row.date)} · '
                      '${returnStatusLabel(e.row.status)} · '
                      '${returnSettlementLabel(e.row.settlement)}',
                    ),
                    trailing: Text(returnRecordMoney(e.row.total)),
                    onTap: () => showSalesReturnDetailsDialog(context, e.row),
                  ),
              ],
            ),
    );
  }
}
