// Simulated PRINT VALIDATION ROUND (2026-11-12) — no physical printer.
//
// Drives the REAL print entry (`TemplatedInvoiceService.printWithTemplate`)
// with the print overrides installed, captures the bytes handed to the driver
// and `PdfComputeHelper.lastRequestedFormat`, saves every PDF to
// D:\qa\print-validation\pdf\ and a manifest of expectations next to it, then
// runs tool/print_round/audit_pdfs.py (PyMuPDF): PNG at 110 dpi to
// D:\qa\print-validation\png\, page count / page size / requested format /
// text extraction / no text outside the page box / totals on the last page /
// QR / overlapping words. The last test fails if the Python audit has any FAIL.
//
// Run: flutter test test/print_audit/print_round_test.dart
// Env: PRINT_ROUND_OUT (default D:\qa\print-validation), PYMUPDF_PATH
// (default D:\qa\pymupdf), PRINT_ROUND_SKIP_PY=1 skips the Python step.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/receipt_qr_decision.dart';
import 'package:picpos_erp/domain/printing/invoice_footer_setting.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/presentation/print_test_picpos/widgets/long_print_ruler.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'package:picpos_erp/services/printing/pdf_media_box.dart';
import 'package:picpos_erp/services/printing/print_decision.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../../tool/ready_templates/generate.dart';
import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';
import '../helpers/ready_document_harness.dart';
import '../helpers/ready_invoice_sample.dart';

const _out = String.fromEnvironment('PRINT_ROUND_OUT');
final _root = Platform.environment['PRINT_ROUND_OUT'] ??
    (_out.isEmpty ? r'D:\qa\print-validation' : _out);
const _mm = PdfPageFormat.mm;
const _rollSeed = 'ready/80mm/ready_80mm_sales_modern.json';
const _roll58Seed = 'ready/58mm/ready_58mm_sales_classic.json';
const _a4TaxSeed = 'ready/a4/ready_a4_sales_tax.json';
const _pdfPrinterName = 'Microsoft Print to PDF';

/// Realistic Arabic item names (cycled) with a unique Latin marker per row.
const _names = [
  'قهوة عربية محمصة فاخرة',
  'تمر فاخر معبأ بعناية',
  'شاي أخضر طبيعي',
  'علبة هدية بتغليف مميز',
  'بسكويت بالزبدة',
];
String _name(int i) => '${rowMarker(i)} ${_names[i % _names.length]}';

List<Map<String, dynamic>> _items(int n, {bool long = false}) => [
  for (var i = 0; i < n; i++)
    {
      'name': long ? '${rowMarker(i)} $kArabic90 ${rowEndMarker(i)}' : _name(i),
      'code': 'C$i',
      'unit': 'علبة',
      'quantity': kRowQuantity,
      'price': rowPrice(i),
      'discount': 0.0,
      'tax': 0.0,
      'total': kRowQuantity * rowPrice(i),
    },
];

final _manifest = <Map<String, dynamic>>[];

void _record(
  String id,
  Uint8List bytes, {
  required String group,
  String? title,
  Map<String, dynamic> expect = const {},
}) {
  final dir = Directory('$_root\\pdf')..createSync(recursive: true);
  File('${dir.path}\\$id.pdf').writeAsBytesSync(bytes);
  final f = PdfComputeHelper.lastRequestedFormat;
  _manifest.add({
    'id': id,
    'group': group,
    'title': title ?? id,
    'file': '${dir.path}\\$id.pdf',
    'requestedMm': f == null ? null : [f.width / _mm, f.height / _mm],
    ...expect,
  });
  PdfComputeHelper.lastRequestedFormat = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  final captured = <Uint8List>[];

  Future<int> import(String seed) async => db.importTemplateFromJson(
    await File('$kSeedDir/$seed').readAsString(),
  );

  setUp(() async {
    captured.clear();
    PrintDecisions.clear();
    PdfComputeHelper.lastRequestedFormat = null;
    PdfComputeHelper.nativeLayoutOverride = (bytes, _) async {
      captured.add(bytes);
      return true;
    };
    PdfComputeHelper.directPrintOverride = (_, bytes) async {
      captured.add(bytes);
      return true;
    };
    db = AppDatabase.forTesting();
    await db.saveSettings({
      'company_name_en': 'AL AMAL TRADING',
      'company_cr_number': '123456',
      kSalesInvoiceFooterNoteSetting: 'شكراً لزيارتكم. للاستفسار يرجى التواصل معنا.',
    });
  });
  tearDown(() async {
    PdfComputeHelper.nativeLayoutOverride = null;
    PdfComputeHelper.directPrintOverride = null;
    PdfComputeHelper.lastRequestedFormat = null;
    await db.close();
  });

  /// Real entry: printWithTemplate on a registered printer / dialog path.
  Future<Uint8List> print_({
    required List<Map<String, dynamic>> items,
    required String documentType,
    required String type,
    required String category,
    int? printerId,
    bool direct = true,
    double discount = 5,
    double delivery = 20,
    double tax = 0,
    double? cash,
    double? bank,
    double? click,
    double? paidOverride,
    String customer = 'شركة النور للتجارة',
    List<TaxBreakdownLine> breakdown = const [],
  }) async {
    final subtotal = itemsSubtotal(items);
    final total = subtotal - discount + delivery + tax;
    final r = await TemplatedInvoiceService.printWithTemplate(
      db: db,
      documentType: documentType,
      type: type,
      category: category,
      printerId: printerId,
      directPrint: direct,
      invoiceNumber: 'INV-2026-001',
      date: DateTime(2026, 11, 8, 14, 30),
      customerName: customer,
      customerPhone: '0791234567',
      customerAddress: 'عمّان — شارع المدينة',
      customerTaxNumber: '310123456',
      items: items,
      subtotal: subtotal,
      discount: discount,
      tax: tax,
      deliveryFee: delivery,
      total: total,
      paid: paidOverride ?? total,
      companyName: 'متجر الأمل للتجارة',
      companyAddress: 'عمّان — شارع الجامعة',
      companyPhone: '065123456',
      companyTaxId: '987654321',
      cashierName: 'أحمد',
      paymentMethod: 'mixed',
      cashAmount: cash,
      bankAmount: bank,
      clickAmount: click,
      taxBreakdown: breakdown,
      receiptQr: ReceiptQr(
        kind: ReceiptQrKind.nonFiscal,
        payload: jsonEncode({'invoice': 'INV-2026-001', 'total': '$total'}),
        disclaimer: kNonFiscalQrDisclaimer,
      ),
    );
    expect(r.printed, isTrue);
    expect(captured, isNotEmpty);
    return captured.last;
  }

  Map<String, dynamic> expectFor(
    List<Map<String, dynamic>> items, {
    double discount = 5,
    double delivery = 20,
    double tax = 0,
    bool longNames = false,
    Map<String, dynamic> more = const {},
  }) {
    final subtotal = itemsSubtotal(items);
    return {
      'rowMarkers': [for (var i = 0; i < items.length; i++) rowMarker(i)],
      if (longNames)
        'rowEndMarkers': [for (var i = 0; i < items.length; i++) rowEndMarker(i)],
      'textTokens': ['INV-2026-001'],
      'total': subtotal - discount + delivery + tax,
      'totalsOnLastPageOnly': true,
      ...more,
    };
  }

  // ───────────────────────── (a) thermal continuous ─────────────────────────
  Future<int> bindReceipt(String seed, {int width = 80}) async {
    final id = await import(seed);
    await db.activateBinding(
      documentType: 'sales_receipt',
      templateId: id,
      locale: 'ar',
    );
    return db.insertPrinter(name: 'POS-$width', paperWidthMm: width.toDouble());
  }

  for (final n in const [40, 120]) {
    test('A$n: 80mm receipt $n rows → ONE continuous page, format = page',
        () async {
      final pid = await bindReceipt(_rollSeed);
      final items = _items(n);
      final bytes = await print_(
        items: items,
        documentType: 'sales_receipt',
        type: 'thermal',
        category: 'receipt',
        printerId: pid,
      );
      final probe = probePdf(bytes);
      expect(probe.pageCount, 1);
      final f = PdfComputeHelper.lastRequestedFormat!;
      expect(f.width, closeTo(probe.pages.single.widthPts, 0.5));
      expect(f.height, closeTo(probe.pages.single.heightPts, 0.5),
          reason: 'requested format must equal the page, not A4');
      expect(f.height / _mm, greaterThan(n == 40 ? 150 : 297));
      _record('A_thermal80_${n}rows', bytes,
          group: 'thermal',
          title: '80mm receipt, $n rows, direct to POS-80',
          expect: {
            ...expectFor(items, more: {
              'pages': [1, 1],
              'requestedEqualsPage': true,
              'qr': true,
              'maxBottomGapMm': 45,
              'textTokens': ['INV-2026-001'],
              'arabicTokens': ['قهوة', 'تمر', 'أحمد'],
            }),
          });
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  test('A600: 80mm receipt 600 rows → 2+ pages, header repeated, '
      'totals only on the last', () async {
    final pid = await bindReceipt(_rollSeed);
    final items = _items(600);
    final bytes = await print_(
      items: items,
      documentType: 'sales_receipt',
      type: 'thermal',
      category: 'receipt',
      printerId: pid,
    );
    final probe = probePdf(bytes);
    expect(probe.pageCount, greaterThan(1));
    for (final p in probe.pages) {
      expect(p.heightPts / _mm, lessThanOrEqualTo(kMaxContinuousPageMm + 0.5));
    }
    final f = PdfComputeHelper.lastRequestedFormat!;
    final tallest = probe.pages
        .map((p) => p.heightPts)
        .reduce((a, b) => a > b ? a : b);
    expect(f.height, greaterThanOrEqualTo(tallest - 0.5));
    expect(f.height / _mm, lessThanOrEqualTo(kMaxDriverPaperMm + 0.001));
    _record('A_thermal80_600rows', bytes,
        group: 'thermal',
        title: '80mm receipt, 600 rows (page break)',
        expect: expectFor(items, more: {
          'pages': [2, 6],
          'requestedCoversTallestPage': true,
          'qr': true,
          'repeatedHeaderOnEveryPage': true,
          'maxPageMm': kMaxContinuousPageMm,
        }));
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('A58: 58mm receipt 40 rows → one continuous page', () async {
    final pid = await bindReceipt(_roll58Seed, width: 58);
    final items = _items(40);
    final bytes = await print_(
      items: items,
      documentType: 'sales_receipt',
      type: 'thermal',
      category: 'receipt',
      printerId: pid,
    );
    final probe = probePdf(bytes);
    expect(probe.pageCount, 1);
    final f = PdfComputeHelper.lastRequestedFormat!;
    expect(f.height, closeTo(probe.pages.single.heightPts, 0.5));
    _record('A_thermal58_40rows', bytes,
        group: 'thermal',
        title: '58mm receipt, 40 rows, direct to POS-58',
        expect: expectFor(items, more: {
          'pages': [1, 1],
          'requestedEqualsPage': true,
          'qr': true,
          'maxBottomGapMm': 45,
        }));
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('A-dialog: 80mm receipt 40 rows via print dialog path (no printer)',
      () async {
    await bindReceipt(_rollSeed);
    final items = _items(40);
    final bytes = await print_(
      items: items,
      documentType: 'sales_receipt',
      type: 'thermal',
      category: 'receipt',
      direct: false,
    );
    final probe = probePdf(bytes);
    expect(probe.pageCount, 1);
    final f = PdfComputeHelper.lastRequestedFormat!;
    expect(f.height, closeTo(probe.pages.single.heightPts, 0.5));
    _record('A_thermal80_dialog_40rows', bytes,
        group: 'thermal',
        title: '80mm receipt, 40 rows, print-dialog path',
        expect: expectFor(items, more: {
          'pages': [1, 1],
          'requestedEqualsPage': true,
          'qr': true,
        }));
  }, timeout: const Timeout(Duration(minutes: 4)));

  // ───────────────────────── (b) binding wins on PDF printer ────────────────
  test('B: bound 80mm template on «Microsoft Print to PDF», 45 rows → '
      'paginated across A4 sheets', () async {
    final rollId = await import(_rollSeed);
    final a4Id = await import('ready/a4/ready_a4_sales_classic.json');
    await db.setDefaultTemplate(a4Id);
    await db.activateBinding(
      documentType: 'sales_invoice',
      templateId: rollId,
      locale: 'ar',
    );
    final pdfPrinter =
        await db.insertPrinter(name: _pdfPrinterName, paperWidthMm: 80);
    final items = _items(45);
    final bytes = await print_(
      items: items,
      documentType: 'sales_invoice',
      type: 'thermal',
      category: 'invoice',
      printerId: pdfPrinter,
    );
    final probe = probePdf(bytes);
    expect(probe.pageCount, greaterThan(1));
    expect(probe.pages.first.widthPts, lessThan(90 * 72 / 25.4),
        reason: 'the BOUND 80mm design, not the A4 default');
    final note = PrintDecisions.last!;
    expect(note.kind, PrintDecisionKind.paginatedBound);
    expect(note.explicitBinding, isTrue);
    _record('B_bound80_on_pdf_printer_45rows', bytes,
        group: 'binding',
        title: 'Bound 80mm design on a PDF printer, 45 rows, paginated',
        expect: expectFor(items, more: {
          'pages': [2, 5],
          'maxPageMm': 297,
          'qr': true,
          'decision': '${note.kind}',
        }));
  }, timeout: const Timeout(Duration(minutes: 4)));

  // ───────────────────────── (c) long-print ruler ───────────────────────────
  test('C: long-print ruler 72x600mm', () async {
    final bytes = await buildLongPrintRulerPdf();
    final f = PdfComputeHelper.pageFormatOfPdf(bytes)!;
    PdfComputeHelper.lastRequestedFormat = f;
    expect(f.width / _mm, closeTo(72, 0.1));
    expect(f.height / _mm, closeTo(600, 0.1));
    _record('C_long_print_ruler', bytes,
        group: 'ruler',
        title: 'Long-print ruler 72x600mm',
        expect: {
          'pages': [1, 1],
          'requestedEqualsPage': true,
          'rulerMarksCm': [for (var cm = 5; cm <= 55; cm += 5) cm],
          'arabicTokens': ['نهاية', 'الاختبار', 'طولها'],
          'textTokens': ['60'],
        });
  });

  // ───────────────────────── (d) 42 ready designs ───────────────────────────
  final designs = generatedAllTemplates().keys.toList()..sort();
  test('D0: 42 ready designs exist', () => expect(designs.length, 42));

  for (final path in designs) {
    final id = path.split('/').last.replaceFirst('.json', '');
    final paper = path.contains('/a4/')
        ? 'a4'
        : path.contains('/a5/')
        ? 'a5'
        : path.contains('/80mm/')
        ? '80mm'
        : '58mm';
    test('D: $id', () async {
      final design = jsonDecode(await File(path).readAsString()) as Map;
      final cat = design['templateCategory'];
      final isSales = !{
        'sales_return',
        'purchase',
        'purchase_return',
        'party_statement',
      }.contains(cat);
      final Uint8List bytes;
      final Map<String, dynamic> more = {
        'pages': [1, 1],
        'paper': paper,
      };
      if (isSales) {
        bytes = await renderReadySample(db, path);
        more.addAll({
          'textTokens': ['INV-2026-001'],
          'total': 110.2,
          'arabicTokens': ['قهوة', 'تمر', 'شاي', 'بسكويت'],
          'softArabicTokens': ['النور', 'أحمد', 'لزيارتكم'],
          'qr': id.endsWith('_sales_tax') ? true : null,
          'softNumbers': [100.0, 95.0, 15.2],
        });
      } else {
        bytes = await renderDocument(db, path);
        final tok = switch (cat) {
          'sales_return' => 'SRET-2026-0007',
          'purchase' => 'PUR-2026-0042',
          'purchase_return' => 'PRET-PUR-2026-0042',
          _ => 'DOC-1000',
        };
        more.addAll({
          'textTokens': [tok],
          if (cat != 'party_statement') 'arabicTokens': ['قهوة', 'تمر'],
          if (cat != 'party_statement') 'total': 100.0,
          if (cat == 'party_statement') 'arabicTokens': ['فاتورة', 'دفعة'],
        });
      }
      final probe = probePdf(bytes);
      expect(probe.pageCount, 1);
      _record('D_$id', bytes, group: 'ready', title: id, expect: more);
    });
  }

  // cash-customer variants: no empty customer card
  for (final d in const [
    'a4/ready_a4_sales_modern',
    'a4/ready_a4_sales_classic',
    'a5/ready_a5_sales_tax',
    '80mm/ready_80mm_sales_classic',
    '58mm/ready_58mm_sales_compact',
  ]) {
    final id = d.split('/').last;
    test('D-cash: $id has no customer card', () async {
      final bytes = await renderReadySample(
        db,
        'assets/invoice_templates/ready/$d.json',
        cashCustomer: true,
      );
      _record('D_cash_$id', bytes, group: 'cash', title: '$id cash customer',
          expect: {
            'pages': [1, 1],
            'textTokens': ['INV-2026-001'],
            'total': 110.2,
            'absentArabic': ['النور', '0791234567', '310123456'],
            'arabicTokens': ['قهوة'],
          });
    });
  }

  const _rates = [16.0, 4.0, 8.0, 1.0];

  // ───────────────── (e) long names, 3 payments, discount, tax ──────────────
  Future<void> heavy(String id, String seed, String title,
      {required String type,
      required int n,
      required int pages,
      int rates = 2}) async {
    final tid = await import(seed);
    await db.setDefaultTemplate(tid);
    final t = (await db.getTemplateById(tid))!;
    final items = _items(n, long: true);
    // tax lines on every row so the summary has rows to show
    final subtotal = itemsSubtotal(items);
    final taxable = subtotal - 25;
    const shareTable = {
      1: [1.0],
      2: [.8, .2],
      4: [.4, .3, .2, .1],
    };
    final shares = shareTable[rates]!;
    final bytes = await print_(
      items: items,
      documentType: 'sales_invoice',
      type: t.type,
      category: t.templateCategory,
      direct: false,
      discount: 25,
      delivery: 15,
      tax: taxable * 0.16,
      cash: 100,
      bank: 50,
      click: 25,
      paidOverride: 175,
      customer: kLongCustomer,
      breakdown: [
        for (var i = 0; i < rates; i++)
          TaxBreakdownLine(
            ratePercent: _rates[i],
            taxable: taxable * shares[i],
            tax: taxable * shares[i] * _rates[i] / 100,
          ),
      ],
    );
    final probe = probePdf(bytes);
    _record(id, bytes,
        group: 'heavy',
        title: title,
        expect: expectFor(items,
            discount: 25,
            delivery: 15,
            tax: taxable * 0.16,
            longNames: true,
            more: {
              'pages': pages == 1 ? [1, 3] : [2, 20],
              // D1 fixed: every rate row (taxable + tax) must be on the paper.
              'numbers': [
                if (seed.contains('_tax'))
                  for (var i = 0; i < rates; i++) ...[
                    taxable * shares[i],
                    taxable * shares[i] * _rates[i] / 100,
                  ],
                175.0,
              ],
              'observedPages': probe.pageCount,
              'arabicTokens': ['جبنة', 'رومي', 'الفاخرة', 'الأمل', 'للتجارة'],
              'softNumbers': [175.0, 100.0, 50.0, 25.0],
            }));
  }

  test('E1: A4 tax design, 8 long-name rows, 3 payments, discount, 2 tax lines',
      () => heavy('E_a4_tax_long_8rows', _a4TaxSeed,
          'A4 tax invoice, long names, 3 payments', type: 'a4', n: 8, pages: 1),
      timeout: const Timeout(Duration(minutes: 3)));
  test('E2: A4 tax design, 70 long-name rows → paginated, totals last',
      () => heavy('E_a4_tax_long_70rows', _a4TaxSeed,
          'A4 tax invoice, 70 long-name rows', type: 'a4', n: 70, pages: 2),
      timeout: const Timeout(Duration(minutes: 4)));
  test('E3: 80mm tax design, 12 long-name rows, 3 payments',
      () => heavy('E_80_tax_long_12rows', 'ready/80mm/ready_80mm_sales_tax.json',
          '80mm tax receipt, long names, 3 payments',
          type: 'thermal', n: 12, pages: 1),
      timeout: const Timeout(Duration(minutes: 3)));
  test('E4: 58mm tax design, 12 long-name rows, 3 payments',
      () => heavy('E_58_tax_long_12rows', 'ready/58mm/ready_58mm_sales_tax.json',
          '58mm tax receipt, long names, 3 payments',
          type: 'thermal', n: 12, pages: 1),
      timeout: const Timeout(Duration(minutes: 3)));
  for (final rates in [1, 4]) {
    test('E6/$rates: A4 tax design, $rates tax rate(s)',
        () => heavy('E_a4_tax_${rates}rates', _a4TaxSeed,
            'A4 tax invoice, $rates rate(s)',
            type: 'a4', n: 8, pages: 1, rates: rates),
        timeout: const Timeout(Duration(minutes: 3)));
    test('E7/$rates: 80mm tax design, $rates tax rate(s)',
        () => heavy('E_80_tax_${rates}rates',
            'ready/80mm/ready_80mm_sales_tax.json',
            '80mm tax receipt, $rates rate(s)',
            type: 'thermal', n: 12, pages: 1, rates: rates),
        timeout: const Timeout(Duration(minutes: 3)));
    test('E8/$rates: 58mm tax design, $rates tax rate(s)',
        () => heavy('E_58_tax_${rates}rates',
            'ready/58mm/ready_58mm_sales_tax.json',
            '58mm tax receipt, $rates rate(s)',
            type: 'thermal', n: 12, pages: 1, rates: rates),
        timeout: const Timeout(Duration(minutes: 3)));
  }
  test('E5: A5 design, 20 long-name rows → paginated',
      () => heavy('E_a5_classic_long_20rows',
          'ready/a5/ready_a5_sales_classic.json', 'A5 classic, long names',
          type: 'a5', n: 20, pages: 2),
      timeout: const Timeout(Duration(minutes: 3)));

  // ───────────────────────── python audit ───────────────────────────────────
  test('ZZ: PyMuPDF audit (PNG @110dpi, page/format/text/box/totals/QR)',
      () async {
    File('$_root\\manifest.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(_manifest),
    );
    expect(_manifest.length, greaterThan(50));
    if (Platform.environment['PRINT_ROUND_SKIP_PY'] == '1') return;
    final res = await Process.run(
      'python',
      ['tool\\print_round\\audit_pdfs.py', '$_root\\manifest.json', _root],
      environment: {
        'PYTHONPATH': Platform.environment['PYMUPDF_PATH'] ?? r'D:\qa\pymupdf',
        'PYTHONIOENCODING': 'utf-8',
        'PYTHONWARNINGS': 'ignore',
      },
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    File('$_root\\logs\\audit_stdout.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('${res.stdout}\n${res.stderr}');
    // ignore: avoid_print
    print(res.stdout);
    expect(res.exitCode, 0, reason: '${res.stdout}\n${res.stderr}');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
