import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_device/picpos_device.dart'
    show Receipt, ReceiptDivider, ReceiptFeed, ReceiptItem, ReceiptRow, ReceiptText, ReceiptTextSize;
import 'package:picpos_ui/picpos_ui.dart';
import 'package:printing/printing.dart';

import '../l10n/printing_strings.dart';
import '../l10n/strings.dart';
import '../printing/pos_printing.dart';
import 'invoice_number_text.dart';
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
    this.tendered,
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

  /// Received cash, taken from the server receipt (null when none was entered,
  /// and for sales still queued on the phone). [change] is the server's too.
  final String? tendered;

  /// Queued on the phone: device number is allocated; server acknowledgement is pending.
  final bool pendingOnPhone;
}

class SaleReceiptPage extends StatelessWidget {
  const SaleReceiptPage({super.key, required this.data, this.printing});
  final ReceiptViewData data;

  /// Where the print button sends the receipt (desktop printer / Bluetooth);
  /// null or PDF = the phone's print / share sheet.
  final PosPrinting? printing;

  /// Thermal layout for a Bluetooth printer.
  Receipt _thermal(BuildContext context) {
    final t = S.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Receipt(
      kind: 'sales_receipt',
      number: data.invoiceNumber,
      locale: ar ? 'ar' : 'en',
      blocks: [
        ReceiptText(t('receiptTitle', {'number': data.invoiceNumber}), size: ReceiptTextSize.large, bold: true),
        if (data.branch != null) ReceiptText(data.branch!),
        const ReceiptDivider(),
        if (data.date != null) ReceiptRow(t('receiptDate'), data.date!),
        if (data.cashier != null) ReceiptRow(t('receiptCashier'), data.cashier!),
        const ReceiptDivider(),
        for (final line in data.lines) ReceiptItem(line.name, '${line.quantity} × ${line.unitPrice}', line.total),
        const ReceiptDivider(),
        ReceiptRow(t('subtotal'), data.subtotal),
        ReceiptRow(t('discount'), data.discount),
        ReceiptRow(t('tax'), data.tax),
        ReceiptRow(t('total'), data.total, bold: true, large: true),
        const ReceiptDivider(thick: true),
        ReceiptRow(t('receiptPaymentMethod'), data.paymentMethod),
        ReceiptRow(t('receiptPaid'), data.paid),
        if (data.tendered != null) ReceiptRow(t('receiptTendered'), data.tendered!),
        ReceiptRow(t('receiptChange'), data.change),
        const ReceiptFeed(2),
      ],
    );
  }

  /// Prints on the chosen destination; PDF (or no choice) opens the sheet.
  Future<void> _print(BuildContext context) async {
    final printing = this.printing;
    if (printing == null) return _printOrShare(context);
    final result = await printing.printReceipt(
      invoiceNumber: data.invoiceNumber,
      bluetoothReceipt: () => _thermal(context),
    );
    if (!context.mounted) return;
    if (result.status == PosPrintStatus.useSheet) return _printOrShare(context);
    final t = PrintStrings.of(context);
    final message = switch (result.status) {
      PosPrintStatus.printed => t(result.duplicate ? 'printAlready' : 'printSent', {'name': result.printerName}),
      _ => PrintStrings.errorText(context, result.code ?? 'unknown'),
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: Key(result.status == PosPrintStatus.printed ? 'receipt.printOk' : 'receipt.printError'),
      content: Text(message),
    ));
  }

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
        if (data.tendered != null) (t('receiptTendered'), data.tendered!),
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

  Widget _row(BuildContext context, String label, String value,
      {bool bold = false, Key? key, bool invoiceNumber = false}) {
    final style = bold
        ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
        : null;
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Expanded(
            flex: 2,
            child: invoiceNumber
                ? Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: InvoiceNumberText(value, key: const Key('receipt.number'), style: style),
                  )
                : Text(value, style: style, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(t('receiptTitle', {'number': isolateInvoiceNumber(data.invoiceNumber)})),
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
              onPressed: () => _print(context),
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
                  _row(context, t('receiptInvoice'), data.invoiceNumber, invoiceNumber: true),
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
                  if (data.tendered != null)
                    _row(context, t('receiptTendered'), data.tendered!, key: const Key('receipt.tendered')),
                  _row(context, t('receiptChange'), data.change, bold: data.tendered != null,
                      key: const Key('receipt.change')),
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
