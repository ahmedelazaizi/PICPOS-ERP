import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/print_target.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import 'pdf_probe.dart';
import 'printing_characterization_fixture.dart';

const kSeedDir = 'assets/invoice_templates';

/// ~90 Arabic characters of realistic item-name text.
const kArabic90 =
    'جبنة رومي صبري قديمة درجة أولى معبأة بالفراغ من مزارع الدلتا الشمالية الأصلية الفاخرة جدا';

const kLongCustomer =
    'شركة الأمل للتجارة والتوزيع والاستيراد والتصدير المحدودة ذات المسؤولية';

/// Latin marker per row (`R0007`) and an end marker (`E0007`): a name whose tail
/// was clipped loses the end marker.
String rowMarker(int i) => 'R${(i + 1).toString().padLeft(4, '0')}';
String rowEndMarker(int i) => 'E${(i + 1).toString().padLeft(4, '0')}';

/// Row price: unique per row, so a row is findable even when its name is clipped.
double rowPrice(int i) => 1000.37 + i;
const double kRowQuantity = 2;

List<Map<String, dynamic>> stressItems(int n, {bool longNames = true}) => [
  for (var i = 0; i < n; i++)
    {
      'name': longNames
          ? '${rowMarker(i)} $kArabic90 ${rowEndMarker(i)}'
          : rowMarker(i),
      'code': 'C$i',
      'quantity': kRowQuantity,
      'price': rowPrice(i),
      'discount': 0.0,
      'tax': 0.0,
      'total': kRowQuantity * rowPrice(i),
    },
];

double itemsSubtotal(List<Map<String, dynamic>> items) =>
    items.fold(0.0, (s, m) => s + (m['total'] as num).toDouble());

/// Renders [file] with the real service (pipeline → layout → paint plan → pdf).
///
/// [tableStyle] is merged into the seed's `tableSettings.style` before import.
Future<Uint8List> renderSeedInvoice(
  AppDatabase db,
  String file,
  List<Map<String, dynamic>> items, {
  double discount = 5.0,
  double deliveryFee = 20.0,
  String customer = kLongCustomer,
  Map<String, dynamic> tableStyle = const {},
  PrintTarget? printTarget,
}) async {
  final seed =
      jsonDecode(await File('$kSeedDir/$file').readAsString())
          as Map<String, dynamic>;
  final settings = seed['tableSettings'];
  if (tableStyle.isNotEmpty && settings is Map<String, dynamic>) {
    settings['style'] = {
      ...(settings['style'] as Map<String, dynamic>? ?? const {}),
      ...tableStyle,
    };
  }
  final id = await db.importTemplateFromJson(jsonEncode(seed));
  final t = (await db.getTemplateById(id))!;
  await db.setDefaultTemplate(id);
  final subtotal = itemsSubtotal(items);
  final total = subtotal - discount + deliveryFee;
  return (await TemplatedInvoiceService.printWithTemplate(
    db: db,
    debugBuildOnly: true,
    printTarget: printTarget,
    type: t.type,
    category: t.templateCategory,
    invoiceNumber: 'STRESS-1',
    date: kFixtureDate,
    customerName: customer,
    customerPhone: kFixtureCustomerPhone,
    customerAddress: kFixtureCustomerAddress,
    items: items,
    subtotal: subtotal,
    discount: discount,
    tax: 0,
    deliveryFee: deliveryFee,
    total: total,
    paid: total / 2,
    companyName: kFixtureCompanyName,
    companyAddress: kFixtureCompanyAddress,
    companyPhone: kFixtureCompanyPhone,
    companyTaxId: kFixtureCompanyTaxId,
    cashierName: kFixtureCashier,
    notes: kFixtureNotes,
    orderNumber: '17',
    salesType: 'delivery',
    cashAmount: total / 2,
    bankAmount: 0,
  )).bytes;
}

/// Numeric value of a run such as `1,234.50`, or null.
double? runNumber(PdfTextRun t) =>
    double.tryParse(t.text.replaceAll(',', '').trim());

/// `(page, y)` of every run holding the numeric [value].
List<({int page, double y})> numberRuns(PdfProbe probe, double value) => [
  for (final t in probe.allTexts)
    if (runNumber(t) != null && (runNumber(t)! - value).abs() < 0.0006)
      (page: t.page, y: t.y),
];

/// Row indexes (by unique price) in drawing order, one entry per occurrence.
List<({int page, double y, int index})> priceRuns(PdfProbe probe, int n) {
  final out = <({int page, double y, int index})>[];
  for (final t in probe.allTexts) {
    final v = runNumber(t);
    if (v == null) continue;
    final i = (v - 1000.37).round();
    if (i >= 0 && i < n && (v - rowPrice(i)).abs() < 0.0006) {
      out.add((page: t.page, y: t.y, index: i));
    }
  }
  return out;
}

/// Latin marker runs (`R0007` / `E0007`) found in [probe].
Map<String, int> markerCounts(PdfProbe probe) {
  final re = RegExp(r'\b[RE]\d{4}\b');
  final counts = <String, int>{};
  for (final t in probe.allTexts) {
    for (final m in re.allMatches(t.text)) {
      counts[m.group(0)!] = (counts[m.group(0)!] ?? 0) + 1;
    }
  }
  return counts;
}
