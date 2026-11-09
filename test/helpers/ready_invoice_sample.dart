import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/receipt_qr_decision.dart';
import 'package:picpos_erp/domain/printing/invoice_footer_setting.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

Future<Uint8List> renderReadySample(AppDatabase db, String path) async {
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
    customerName: 'شركة النور للتجارة',
    customerPhone: '0791234567',
    customerAddress: 'عمّان — شارع المدينة',
    customerTaxNumber: '310123456',
    companyName: 'متجر الأمل للتجارة',
    companyAddress: 'عمّان — شارع الجامعة',
    companyPhone: '065123456',
    companyTaxId: '987654321',
    items: sampleItems,
    subtotal: 100,
    discount: 5,
    tax: 15.2,
    deliveryFee: 0,
    total: 110.2,
    paid: 100,
    cashierName: 'أحمد',
    salesType: 'default',
    paymentMethod: 'mixed',
    cashAmount: 60,
    bankAmount: 40,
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
