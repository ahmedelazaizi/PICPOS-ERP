// The templated print path must hand the REAL page size to the Windows driver.
//
// Field report (.agents/invoice-designer/receipt_truncation.md): the 80 mm
// receipt stopped after ~15 items. `_pushToPrinter` called
// `directPrintBytes`/`layoutBytes` without `format`, so `printing` asked the
// driver for A4 (297 mm) and drew the ~550 mm page 1:1 on it → clipped.
//
// Drives the real `printWithTemplate` through the print overrides and reads
// `PdfComputeHelper.lastRequestedFormat` (set before the override fires).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'package:picpos_erp/services/printing/pdf_media_box.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';
import '../scenarios/scenario_world.dart';

const _rollSeed = 'ready/80mm/ready_80mm_sales_modern.json';
const _a4Seed = 'ready/a4/ready_a4_sales_classic.json';
const _mm = PdfPageFormat.mm;
const _mmToPt = 72 / 25.4;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ScenarioWorld w;
  late AppDatabase db;
  late int rollId;
  late int printerId;
  final captured = <Uint8List>[];

  Future<int> import(String seed) async => db.importTemplateFromJson(
    await File('$kSeedDir/$seed').readAsString(),
  );

  setUp(() async {
    captured.clear();
    PdfComputeHelper.lastRequestedFormat = null;
    PdfComputeHelper.nativeLayoutOverride = (bytes, _) async {
      captured.add(bytes);
      return true;
    };
    PdfComputeHelper.directPrintOverride = (_, bytes) async {
      captured.add(bytes);
      return true;
    };
    w = await ScenarioWorld.create();
    db = w.db;
    rollId = await import(_rollSeed);
    await db.activateBinding(
      documentType: 'sales_receipt',
      templateId: rollId,
      locale: 'ar',
    );
    printerId = await db.insertPrinter(name: 'POS-80', paperWidthMm: 80);
  });
  tearDown(() async {
    PdfComputeHelper.nativeLayoutOverride = null;
    PdfComputeHelper.directPrintOverride = null;
    PdfComputeHelper.lastRequestedFormat = null;
    await w.dispose();
  });

  Future<void> printReceipt(int n, {bool direct = true}) async {
    final items = stressItems(n, longNames: false);
    final subtotal = itemsSubtotal(items);
    final total = subtotal - 5 + 20;
    final r = await TemplatedInvoiceService.printWithTemplate(
      db: db,
      documentType: 'sales_receipt',
      type: 'thermal',
      category: 'receipt',
      printerId: direct ? printerId : null,
      directPrint: direct,
      invoiceNumber: 'FMT-1',
      date: DateTime(2026, 11, 8),
      customerName: 'عميل',
      customerPhone: null,
      customerAddress: null,
      items: items,
      subtotal: subtotal,
      discount: 5,
      tax: 0,
      deliveryFee: 20,
      total: total,
      paid: total,
      companyName: 'شركة',
      companyAddress: '',
      companyPhone: '',
      companyTaxId: null,
    );
    expect(r.printed, isTrue);
  }

  /// Width ≈ roll width, height ≥ tallest page and within the driver cap.
  void expectRequestMatches(PdfProbe probe) {
    final f = PdfComputeHelper.lastRequestedFormat;
    expect(f, isNotNull, reason: 'driver would fall back to A4 (297 mm)');
    final tallest = probe.pages.map((p) => p.heightPts).reduce(
      (a, b) => a > b ? a : b,
    );
    expect(f!.width, closeTo(probe.pages.first.widthPts, 0.5));
    expect(f.height, greaterThanOrEqualTo(tallest - 0.5));
    expect(f.height / _mm, lessThanOrEqualTo(kMaxDriverPaperMm + 0.001));
  }

  for (final n in const [40, 120]) {
    test('80mm receipt, $n rows, direct: one page, driver gets the full '
        'roll length (not A4)', () async {
      await printReceipt(n);
      final probe = probePdf(captured.single);
      expect(probe.pageCount, 1);
      expect(
        probe.pages.single.heightPts / _mmToPt,
        greaterThan(297),
        reason: 'precondition: the page is taller than an A4 sheet',
      );
      expectRequestMatches(probe);
      // the old default (A4) would be 297 mm
      expect(
        PdfComputeHelper.lastRequestedFormat!.height / _mm,
        greaterThan(297),
      );
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('print dialog path (no printer) also passes the format', () async {
    await printReceipt(40, direct: false);
    final probe = probePdf(captured.single);
    expect(probe.pageCount, 1);
    expectRequestMatches(probe);
    expect(PdfComputeHelper.lastRequestedFormat!.height / _mm, greaterThan(297));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('600 rows: continues on a 2nd+ page, each page ≤ 3200 mm, the driver '
      'gets the tallest page', () async {
    await printReceipt(600);
    final probe = probePdf(captured.single);
    expect(probe.pageCount, greaterThan(1));
    for (final p in probe.pages) {
      expect(p.heightPts / _mmToPt, lessThanOrEqualTo(kMaxContinuousPageMm + 0.5));
    }
    expectRequestMatches(probe);
    // no row lost / duplicated across the page break
    final byRow = <int, int>{};
    for (final r in priceRuns(probe, 600)) {
      byRow[r.index] = (byRow[r.index] ?? 0) + 1;
    }
    expect(byRow.keys.toSet(), {for (var i = 0; i < 600; i++) i});
    expect(byRow.values.every((c) => c == 1), isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('600 rows: the table header is repeated on every page', () async {
    final data = (await db.getTemplateWithData(rollId))!;
    final document = TemplateRenderPipeline.buildDocument(
      template: data.template,
      orderedElements: data.elements,
      tableSettings: data.tableSettings,
    );
    final cols = document.table!.visibleColumns.length;
    final rows = [
      for (var i = 0; i < 600; i++)
        ['${i + 1}', rowMarker(i), '2', '1.00', '2.00'].take(cols).toList(),
    ];
    final pages = LayoutEngine.paginate(document: document, rows: rows);
    expect(pages.length, greaterThan(1));
    for (final p in pages) {
      expect(p.heightMm, lessThanOrEqualTo(kMaxContinuousPageMm + 0.001));
      if (p.tables.isEmpty) continue; // trailer-only last page
      expect(p.tables.single.headerCells, isNotEmpty,
          reason: 'header missing on page ${p.pageNumber}');
    }
    expect(pages.first.tables, isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('A4 sheet output requests A4', () async {
    final a4 = await import(_a4Seed);
    await db.activateBinding(
      documentType: 'sales_invoice',
      templateId: a4,
      locale: 'ar',
    );
    final pdfPrinter = await db.insertPrinter(
      name: 'Microsoft Print to PDF',
      paperWidthMm: 210,
    );
    final items = stressItems(3, longNames: false);
    final subtotal = itemsSubtotal(items);
    final r = await TemplatedInvoiceService.printWithTemplate(
      db: db,
      documentType: 'sales_invoice',
      type: 'a4',
      category: 'invoice',
      printerId: pdfPrinter,
      directPrint: true,
      invoiceNumber: 'FMT-A4',
      date: DateTime(2026, 11, 8),
      customerName: 'عميل',
      customerPhone: null,
      customerAddress: null,
      items: items,
      subtotal: subtotal,
      discount: 0,
      tax: 0,
      deliveryFee: 0,
      total: subtotal,
      paid: subtotal,
      companyName: 'شركة',
      companyAddress: '',
      companyPhone: '',
      companyTaxId: null,
    );
    expect(r.printed, isTrue);
    final f = PdfComputeHelper.lastRequestedFormat;
    expect(f, isNotNull);
    expect(f!.width / _mm, closeTo(210, 0.5));
    expect(f.height / _mm, closeTo(297, 0.5));
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('PdfComputeHelper safety net', () {
    test('clampDriverFormat caps a 5000 mm request at 3200 mm', () {
      final c = clampDriverFormat(PdfPageFormat(72 * _mm, 5000 * _mm));
      expect(c.height / _mm, closeTo(kMaxDriverPaperMm, 0.001));
      expect(c.width / _mm, closeTo(72, 0.001));
      final ok = PdfPageFormat(72 * _mm, 500 * _mm);
      expect(clampDriverFormat(ok).height, ok.height);
    });

    test('layoutBytes records the clamped format', () async {
      await PdfComputeHelper.layoutBytes(
        Uint8List(0),
        format: PdfPageFormat(72 * _mm, 4000 * _mm),
      );
      expect(
        PdfComputeHelper.lastRequestedFormat!.height / _mm,
        closeTo(kMaxDriverPaperMm, 0.001),
      );
    });

    test('kMaxContinuousPageMm fits DEVMODE short (0.1 mm)', () {
      expect(kMaxContinuousPageMm, 3200);
      expect(kMaxContinuousPageMm * 10, lessThan(32767));
    });
  });
}
