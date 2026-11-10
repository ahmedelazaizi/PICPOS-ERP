import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/receipt_qr_decision.dart';
import 'package:picpos_erp/domain/printing/invoice_footer_setting.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

/// [cashCustomer] drops every customer field, [bareCompany] the company
/// address / phone / tax number, [unpaid] the cash and bank payments,
/// [cashOnly] the bank payment (all 100 paid in cash).
Future<Uint8List> renderReadySample(
  AppDatabase db,
  String path, {
  bool cashCustomer = false,
  bool bareCompany = false,
  bool unpaid = false,
  bool cashOnly = false,
}) async {
  await db.saveSettings({
    'company_name_en': 'AL AMAL TRADING',
    'company_cr_number': '123456',
    kSalesInvoiceFooterNoteSetting:
        'شكراً لزيارتكم. للاستفسار يرجى التواصل معنا.',
  });
  final id = await db.importTemplateFromJson(await File(path).readAsString());
  await db.setDefaultTemplate(id);
  final template = (await db.getTemplateById(id))!;
  final sampleItems = [
    for (final name in [
      'قهوة عربية محمصة فاخرة',
      'تمر فاخر معبأ بعناية',
      'شاي أخضر طبيعي',
      'علبة هدية بتغليف مميز',
      'بسكويت بالزبدة',
    ])
      {
        'name': name,
        'code': 'P-001',
        'unit': 'علبة',
        'quantity': 2.0,
        'price': 10.0,
        'discount': 0.0,
        'tax': 3.2,
        'total': 23.2,
      },
  ];
  final printed = await TemplatedInvoiceService.printWithTemplate(
    db: db,
    debugBuildOnly: true,
    type: template.type,
    category: template.templateCategory,
    invoiceNumber: 'INV-2026-001',
    date: DateTime(2026, 11, 8, 14, 30),
    customerName: cashCustomer ? null : 'شركة النور للتجارة',
    customerPhone: cashCustomer ? null : '0791234567',
    customerAddress: cashCustomer ? null : 'عمّان — شارع المدينة',
    customerTaxNumber: cashCustomer ? null : '310123456',
    companyName: 'متجر الأمل للتجارة',
    companyAddress: bareCompany ? '' : 'عمّان — شارع الجامعة',
    companyPhone: bareCompany ? '' : '065123456',
    companyTaxId: bareCompany ? null : '987654321',
    items: sampleItems,
    subtotal: 100,
    discount: 5,
    tax: 15.2,
    deliveryFee: 0,
    total: 110.2,
    paid: unpaid ? 0 : 100,
    cashierName: 'أحمد',
    salesType: 'default',
    paymentMethod: 'mixed',
    cashAmount: unpaid ? null : (cashOnly ? 100 : 60),
    bankAmount: unpaid || cashOnly ? null : 40,
    taxBreakdown: const [
      TaxBreakdownLine(ratePercent: 16, taxable: 95, tax: 15.2),
    ],
    receiptQr: ReceiptQr(
      kind: ReceiptQrKind.nonFiscal,
      payload: jsonEncode({'invoice': 'INV-2026-001', 'total': '110.20'}),
      disclaimer: kNonFiscalQrDisclaimer,
    ),
  );
  return printed.bytes;
}
