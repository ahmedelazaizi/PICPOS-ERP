part of 'invoice_generator.dart';

// Helpers of [InvoiceGenerator] split out of invoice_generator.dart
// (file-size ratchet). Bodies moved verbatim.

/// Template route of [InvoiceGenerator.printThermalReceipt]; returns the
/// template's `printed` result, or `null` when no template applies / it failed
/// and the caller must use the hardcoded generator.
Future<bool?> _printThermalReceiptViaTemplate({
  required AppDatabase db,
  required CompanyIdentityValues identity,
  required String invoiceNumber,
  required DateTime date,
  required List<InvoiceItem> items,
  required double total,
  required double paid,
  String? customerName,
  String? customerPhone,
  String? customerAddress,
  String? employeeName,
  String? companyName,
  String? companyPhone,
  String? companyAddress,
  String? taxId,
  String? salesType,
  String? receiptCodeType,
  String? footerText,
  String? courierName,
  String? courierPhone,
  required bool isDelivery,
  double? discount,
  double? tax,
  double? deliveryFee,
  required bool directPrint,
  int? orderNumber,
  IPrintersRepository? printersRepo,
  String? notes,
  required String locale,
  Uint8List? logoBytes,
  ReceiptQr? receiptQr,
}) async {
  try {
    final templateData = await db.getDefaultTemplateWithDataByCategory(
      'thermal',
      'receipt',
    );
    if (templateData != null && templateData.elements.isNotEmpty) {
      final subtotal = total + (discount ?? 0) - (tax ?? 0);
      final grandTotal = total + (deliveryFee ?? 0);
      final remaining = grandTotal - paid;

      final printed = await TemplatePdfRenderer.printFromTemplate(
        templateData: templateData,
        invoiceData: TemplateInvoiceData(
          invoiceNumber: invoiceNumber,
          date: date,
          items: items,
          subtotal: subtotal,
          discount: discount ?? 0,
          tax: tax ?? 0,
          total: grandTotal,
          paid: paid,
          remaining: remaining > 0 ? remaining : 0,
          deliveryFee: deliveryFee ?? 0,
          companyName: companyName,
          companyNameEn: identity.nameEn,
          companyCrNumber: identity.crNumber,
          companyPhone: companyPhone,
          companyAddress: companyAddress,
          taxId: taxId,
          customerName: customerName,
          customerPhone: customerPhone,
          customerAddress: customerAddress,
          employeeName: employeeName,
          salesType: salesType,
          paymentMethod: salesType,
          footerText: footerText,
          receiptCodeType: receiptCodeType,
          notes: notes,
          courierName: courierName,
          courierPhone: courierPhone,
          isDelivery: isDelivery,
          orderNumber: orderNumber,
          locale: locale,
          logoBytes: logoBytes,
          receiptQr: receiptQr,
        ),
        directPrint: directPrint,
        printersRepo: printersRepo,
      );
      return printed; // Done — template used successfully
    }
  } on TemplatePrintException {
    rethrow;
  } catch (e) {
    debugPrint(
      '[InvoiceGenerator] Template rendering failed, falling back: $e',
    );
  }
  return null;
}

/// Snapshot of a party statement for the template route of
/// [InvoiceGenerator.printPartyStatement].
PartyStatementSnapshot _partyStatementSnapshot({
  required String partyName,
  required String? partyCode,
  required bool isSupplier,
  required DateTime? fromDate,
  required DateTime? toDate,
  required double openingBalance,
  required double currentBalance,
  required List<StatementItem> transactions,
}) {
  final from =
      fromDate ??
      (transactions.isEmpty ? DateTime.now() : transactions.first.date);
  final to =
      toDate ??
      (transactions.isEmpty ? DateTime.now() : transactions.last.date);

  final snapshot = PartyStatementSnapshot(
    partyName: partyName,
    partyCode: partyCode ?? '',
    isSupplier: isSupplier,
    periodFrom: from,
    periodTo: to,
    openingBalance: openingBalance,
    closingBalance: currentBalance,
    totalDebit: transactions.fold(0.0, (a, t) => a + t.debit),
    totalCredit: transactions.fold(0.0, (a, t) => a + t.credit),
    lines: [
      for (final t in transactions)
        PartyStatementLine(
          date: t.date,
          documentNumber: t.documentNumber ?? '',
          description: t.description,
          debit: t.debit,
          credit: t.credit,
          runningBalance: t.balance,
        ),
    ],
  );
  return snapshot;
}
