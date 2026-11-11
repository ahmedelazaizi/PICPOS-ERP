import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:printing/printing.dart';

import '../l10n/strings.dart';
import 'shift_report_page.dart' show buildLinesPdf;

/// One sold line of the receipt. The server receipt carries product ids only;
/// the sale page resolves [name] from the catalog.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.total,
  });
  final String name;
  final String quantity;
  final String unitPrice;
  final String total;
}

/// Everything the receipt screen prints, already formatted.
class ReceiptViewData {
  const ReceiptViewData({
    required this.invoiceNumber,
    required this.lines,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.total,
    required this.paid,
    required this.change,
    required this.paymentMethod,
    this.date,
    this.cashier,
    this.branch,
    this.pendingOnPhone = false,
  });

  final String invoiceNumber;
  final String? date;
  final String? cashier;
  final String? branch;
  final List<ReceiptLine> lines;
  final String subtotal, discount, tax, total, paid, change;
  final String paymentMethod;

  /// Queued on the phone (offline): the desktop has not issued a number yet.
  final bool pendingOnPhone;
}

class SaleReceiptPage extends StatelessWidget {
  const SaleReceiptPage({super.key, required this.data});
  final ReceiptViewData data;

  Future<void> _printOrShare(BuildContext context) async {
    final t = S.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bytes = await buildLinesPdf(
      [
        (t('receiptInvoice'), data.invoiceNumber),
        if (data.date != null) (t('receiptDate'), data.date!),
        if (data.cashier != null) (t('receiptCashier'), data.cashier!),
        if (data.branch != null) (t('receiptBranch'), data.branch!),
        for (final line in data.lines)
          (line.name, '${line.quantity} × ${line.unitPrice} = ${line.total}'),
        (t('subtotal'), data.subtotal),
        (t('discount'), data.discount),
        (t('tax'), data.tax),
        (t('total'), data.total),
        (t('receiptPaymentMethod'), data.paymentMethod),
        (t('receiptPaid'), data.paid),
        (t('receiptChange'), data.change),
      ],
      title: t('receiptTitle', {'number': data.invoiceNumber}),
      isArabic: isArabic,
    );
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  Future<void> _copy(BuildContext context) async {
    final t = S.of(context);
    await Clipboard.setData(ClipboardData(text: data.invoiceNumber));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('receiptCopied'))));
    }
  }

  Widget _row(BuildContext context, String label, String value, {bool bold = false}) {
    final style = bold
        ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(t('receiptTitle', {'number': data.invoiceNumber})),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            key: const Key('receipt.copy'),
            tooltip: t('receiptCopyNumber'),
            onPressed: () => _copy(context),
            icon: const Icon(Icons.copy),
          ),
          if (!data.pendingOnPhone)
            IconButton(
              key: const Key('receipt.print'),
              tooltip: t('receiptPrintShare'),
              onPressed: () => _printOrShare(context),
              icon: const Icon(Icons.print),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(PicPosSpacing.lg),
                children: [
                  if (data.pendingOnPhone)
                    Padding(
                      padding: const EdgeInsets.only(bottom: PicPosSpacing.md),
                      child: Row(
                        key: const Key('receipt.pending'),
                        children: [
                          const Icon(Icons.phone_android),
                          const SizedBox(width: PicPosSpacing.sm),
                          Expanded(child: Text(t('receiptSavedOnPhone'))),
                        ],
                      ),
                    ),
                  _row(context, t('receiptInvoice'), data.invoiceNumber),
                  if (data.date != null) _row(context, t('receiptDate'), data.date!),
                  if (data.cashier != null) _row(context, t('receiptCashier'), data.cashier!),
                  if (data.branch != null) _row(context, t('receiptBranch'), data.branch!),
                  const Divider(),
                  Text(t('receiptItems'), style: Theme.of(context).textTheme.titleSmall),
                  for (final line in data.lines)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(line.name),
                      subtitle: Text('${t('receiptQty')} ${line.quantity} × ${line.unitPrice}'),
                      trailing: Text(line.total),
                    ),
                  const Divider(),
                  _row(context, t('subtotal'), data.subtotal),
                  _row(context, t('discount'), data.discount),
                  _row(context, t('tax'), data.tax),
                  _row(context, t('total'), data.total, bold: true),
                  const Divider(),
                  _row(context, t('receiptPaymentMethod'), data.paymentMethod),
                  _row(context, t('receiptPaid'), data.paid),
                  _row(context, t('receiptChange'), data.change),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(PicPosSpacing.md),
              child: FilledButton(
                key: const Key('receipt.newSale'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(t('receiptNewSale')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
