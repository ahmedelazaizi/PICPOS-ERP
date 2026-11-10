/// طباعةُ إيصالِ مرتجعٍ له رابطةٌ صريحة بـ`sales_return`.
///
/// مفصولةٌ عن `printing_service.dart` عمداً: حارسُ `receipt_qr_wiring_guard`
/// يعدّ نداءَ قالبِ إيصال البيع (`documentType: 'sales_receipt'`) فيه بالضبط
/// واحداً، فهذا نداءٌ بنوعِ مستندٍ مختلف يعيش في ملفّه.
library;

import '../../data/database/database_barrel.dart';
import '../../domain/models/receipt_qr_decision.dart';
import '../../domain/repositories/sales_repository.dart';
import '../templated_invoice_service.dart';
import 'template_item_map.dart';

/// يطبع المرتجعَ بقالب رابطتِه `sales_return` (نوعُه وفئتُه وطابعتُه من الرابطة).
Future<({Object? bytes, bool printed})> printBoundSalesReturn({
  required AppDatabase db,
  required SalesPrintData printData,
  required String locale,
  required String type,
  required String category,
  required int? printerId,
  required ReceiptQr receiptQr,
}) async {
  final s = printData.receiptSettings;
  final r = await TemplatedInvoiceService.printWithTemplate(
    db: db,
    invoiceNumber: printData.invoiceNumber,
    date: printData.date,
    customerName: printData.customerName,
    customerPhone: printData.customerPhone,
    customerAddress: printData.customerAddress,
    items: printData.items.map(generatorTemplateItemMapWithBarcode).toList(),
    subtotal: printData.subtotal,
    discount: printData.discount,
    tax: printData.tax,
    deliveryFee: printData.deliveryFee,
    total: printData.total,
    paid: printData.paid,
    companyName: s.companyName,
    companyAddress: s.companyAddress ?? '',
    companyPhone: s.companyPhone ?? '',
    companyTaxId: s.taxNumber,
    logoBytes: s.logoImage,
    paymentMethod: printData.paymentMethod,
    cashAmount: printData.cashPaid,
    bankAmount: printData.bankPaid,
    clickAmount: printData.clickPaid,
    directPrint: true,
    type: type,
    category: category,
    documentType: 'sales_return',
    printerId: printerId,
    cashierName: printData.cashierName,
    notes: printData.notes,
    adhocCustomerName: printData.adhocCustomerName,
    adhocCustomerPhone: printData.adhocCustomerPhone,
    salesType: printData.saleType ?? printData.salesTypeText,
    orderNumber:
        printData.platformOrderNumber ?? printData.orderNumber?.toString(),
    locale: locale,
    receiptQr: receiptQr,
    customerTaxNumber: printData.customerTaxNumber,
    originalInvoiceNumber: printData.originalInvoiceNumber,
    taxBreakdown: printData.taxBreakdown,
    branchName: printData.branchName,
  );
  return (bytes: r.bytes, printed: r.printed);
}
