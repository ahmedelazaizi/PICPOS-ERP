// الوجبةُ على الورق (التصميم 4-ج): سطرٌ بسعر باقتها ومكوّناتُها تحته بلا أسعار،
// على الإيصال وA4 وجدولِ القوالب. ملفّاتُ PDF للمراجعة: `COMBO_SHOTS=<مجلّد>`.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/printed_meals.dart';
import 'package:picpos_erp/services/generators/base_generator.dart' as g;
import 'package:picpos_erp/services/printing/printing_models.dart';
import 'package:picpos_erp/services/printing/report_pdf_generator.dart';
import 'package:picpos_erp/services/printing/template_item_map.dart';
import 'package:picpos_erp/services/printing/thermal_receipt_generator.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

SavedInvoiceLine _line(String name, double price, double total,
        {String? gid,
        String? parent,
        double quantity = 2,
        double inBase = 1,
        double tax = 0,
        double discount = 0,
        String? note}) =>
    (
      globalId: gid,
      parentGlobalId: parent,
      name: name,
      quantity: quantity,
      quantityInBase: inBase,
      unitPrice: price,
      total: total,
      discount: discount,
      tax: tax,
      note: note,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // وجبتان بـ3.500 وضريبة 16%، ثم صنفٌ منفرد.
  final saved = [
    _line('وجبة شاورما', 0, 0,
        gid: 'm', note: '- شاورما | - بطاطا | - مشروب | +جبنة 0.000 JOD | 📝 بلا بصل'),
    _line('شاورما دجاج', 2.188, 5.076, parent: 'm', tax: 0.700),
    _line('بطاطا', 0.875, 2.030, parent: 'm', tax: 0.280),
    _line('مشروب غازي', 0.437, 1.014, parent: 'm', tax: 0.140, inBase: 2),
    _line('ماء', 0.35, 0.35, quantity: 1),
  ];

  test('الأبُ بمجموع أبنائه، والمكوّناتُ في ملاحظته قبل الإضافات', () {
    final shown = invoiceLinesShown(saved);
    expect([for (final l in shown) (l.index, l.unitPrice, l.total, l.tax)],
        [(0, 3.5, 8.12, 1.12), (4, 0.35, 0.35, 0.0)]);
    expect(shown.first.parts, ['شاورما دجاج', 'بطاطا', '2 × مشروب غازي']);
    expect(
        shown.first.note,
        '- شاورما دجاج | - بطاطا | - 2 × مشروب غازي | +جبنة 0.000 JOD | '
        '📝 بلا بصل');
    expect(shown.last.note, isNull);
  });

  test('مكوّنٌ رُدّ وحدَه (أبوه في فاتورةٍ أخرى) سطرٌ بسعره', () {
    final shown = invoiceLinesShown([_line('مشروب', 0.437, 0.507, parent: 'x')]);
    expect((shown.single.unitPrice, shown.single.total), (0.437, 0.507));
    expect(shown.single.parts, isEmpty);
  });

  test('خصمُ الوجبة المبلغُ المجموعُ من مكوّناتها', () {
    final shown = invoiceLinesShown([
      _line('وجبة', 0, 0, gid: 'm'),
      _line('شاورما', 2, 3.6, parent: 'm', discount: 0.4),
      _line('بطاطا', 1, 1.8, parent: 'm', discount: 0.2),
    ]);
    expect(shown.single.discount, 0.6);
  });

  test('الإيصال وA4 وجدولُ القالب تُبنى بها', () async {
    final items = [
      for (final l in invoiceLinesShown(saved))
        g.InvoiceItem(
          name: saved[l.index].name,
          quantity: saved[l.index].quantity,
          price: l.unitPrice,
          total: l.total,
          note: l.note,
          tax: l.tax,
          parts: l.parts,
        ),
    ];
    List<InvoiceItem> print(String Function(g.InvoiceItem) name) => [
          for (final i in items)
            InvoiceItem(
                name: name(i),
                quantity: i.quantity,
                price: i.price,
                total: i.total,
                note: i.note),
        ];
    final a4 = await ReportPdfGenerator.buildSalesInvoiceDocument(
      invoiceNumber: 'S-1',
      date: DateTime(2026, 12, 29),
      customerName: 'عميل نقدي',
      items: print((i) => i.nameWithParts),
      subtotal: 7.35,
      discount: 0,
      tax: 1.12,
      total: 8.47,
      paid: 8.47,
      companyName: 'مطعم الأمل',
    );
    final receipt = await ThermalReceiptGenerator.printThermalReceipt(
      invoiceNumber: 'S-1',
      date: DateTime(2026, 12, 29),
      items: print((i) => i.name),
      total: 8.47,
      paid: 10,
      change: 1.53,
      companyName: 'مطعم الأمل',
      debugBuildOnly: true,
    );
    final table = await TemplatedInvoiceService.debugRenderItemsTable(
        items: [for (final i in items) generatorTemplateItemMap(i)]);
    final files = <String, Uint8List>{
      'a4': await a4.save(),
      'receipt': receipt.bytes,
      'template': table,
    };
    final shots = Platform.environment['COMBO_SHOTS'];
    for (final e in files.entries) {
      expect(e.value, isNotEmpty, reason: e.key);
      if (shots == null) continue;
      File('$shots/print_${e.key}.pdf')
        ..createSync(recursive: true)
        ..writeAsBytesSync(e.value);
    }
  });
}
