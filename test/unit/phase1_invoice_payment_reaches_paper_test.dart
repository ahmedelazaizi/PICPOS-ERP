import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  setUp(() async {
    AppConstants.setCurrency('JOD');
    db = AppDatabase.forTesting();
    await db.seedDefaultTemplates();
  });
  tearDown(() => db.close());

  Future<String> render(String asset, String type) async {
    final id = await db.importTemplateFromJson(
      await File('assets/invoice_templates/$asset').readAsString(),
    );
    await db.setDefaultTemplate(id);
    final result = await TemplatedInvoiceService.printWithTemplate(
      db: db,
      debugBuildOnly: true,
      type: type,
      category: type == 'a4' ? 'invoice' : 'receipt',
      invoiceNumber: 'INV-PHASE1',
      date: DateTime(2026, 11, 8),
      customerName: 'Customer',
      customerPhone: null,
      customerAddress: null,
      items: const [
        {'name': 'Item', 'quantity': 1.0, 'price': 20.0, 'total': 20.0},
      ],
      subtotal: 20,
      discount: 0,
      tax: 0,
      deliveryFee: 0,
      total: 20,
      paid: 20,
      companyName: 'Shop',
      companyAddress: '',
      companyPhone: '',
      companyTaxId: null,
      cashierName: 'Cashier Hani',
      cashAmount: 5,
      bankAmount: 15,
      clickAmount: 0,
      salesType: 'credit',
    );
    return deshapeArabic(
      probePdf(result.bytes).allTexts.map((t) => t.text).join(' '),
    );
  }

  for (final target in [
    ('a4_commercial.json', 'a4'),
    ('thermal80_quick_sale.json', 'thermal'),
  ]) {
    test('${target.$1}: cashier and 20/15-bank payment reach paper', () async {
      final text = await render(target.$1, target.$2);
      expect(text, contains(deshapeArabic('Hani')));
      expect(text, contains('20.000'));
      expect(text, contains('5.000'));
      expect(text, contains('15.000'));
      expect(text, contains(deshapeArabic('المتبقي')));
      expect(text, contains(deshapeArabic('نقدي: 5.000 | بنك: 15.000')));
    });
  }
}
