// An EXPLICIT template binding always wins over the roll→A4-sheet swap.
//
// Field report (.agents/invoice-designer/binding_not_applied.md): the owner
// bound an 80mm design to `sales_invoice` and printed on "Microsoft Print to
// PDF" (registered 80mm). The printer NAME classifies it as a confirmed A4
// sheet and `preferSheetTemplate` silently replaced the bound design by the
// A4 default. Now:
//  * binding (chain levels 1..4)  → printed as bound, paginated across sheets;
//  * default chain (levels 5..7)  → the swap still applies (700mm roll on A4);
//  * every decision is exposed through `PrintDecisions` and logged;
//  * A4-typed paths (save&print, statement, report, quotation) render a
//    thermal-bound template with its own type instead of throwing;
//  * a return honours the `sales_return` binding.

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show salesRepositoryProvider;
import 'package:picpos_erp/services/invoice_generator.dart';
import 'package:picpos_erp/services/printing/explicit_bound_kind.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'package:picpos_erp/services/printing/print_decision.dart';
import 'package:picpos_erp/services/printing/print_target.dart';
import 'package:picpos_erp/services/printing_service.dart';
import 'package:picpos_erp/services/printing/printing_models.dart' as pm;
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';
import '../scenarios/scenario_world.dart';

const _rollSeed = 'ready/80mm/ready_80mm_sales_modern.json';
const _a4Seed = 'ready/a4/ready_a4_sales_classic.json';
const _roll58Seed = 'ready/58mm/ready_58mm_sales_classic.json';
const _pdfName = 'Microsoft Print to PDF';
const _mmToPt = 72 / 25.4;
const _sheet = PrintTarget.sheet(297, 'test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ScenarioWorld w;
  late AppDatabase db;
  late int boundRollId;
  late int a4DefaultId;
  late int pdfPrinter;
  final captured = <Uint8List>[];

  Future<int> import(String seed) async => db.importTemplateFromJson(
    await File('$kSeedDir/$seed').readAsString(),
  );

  setUp(() async {
    captured.clear();
    PrintDecisions.clear();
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
    boundRollId = await import(_rollSeed);
    a4DefaultId = await import(_a4Seed);
    await db.setDefaultTemplate(a4DefaultId);
    // registered at 80mm — the NAME makes it a confirmed A4 sheet
    pdfPrinter = await db.insertPrinter(name: _pdfName, paperWidthMm: 80);
  });
  tearDown(() async {
    PdfComputeHelper.nativeLayoutOverride = null;
    PdfComputeHelper.directPrintOverride = null;
    await w.dispose();
  });

  Future<Uint8List> printInvoice(int n, {String documentType = 'sales_invoice'}) async {
    final items = stressItems(n, longNames: false);
    final subtotal = itemsSubtotal(items);
    final total = subtotal - 5 + 20;
    final r = await TemplatedInvoiceService.printWithTemplate(
      db: db,
      documentType: documentType,
      type: 'thermal',
      category: 'invoice',
      printerId: pdfPrinter,
      directPrint: true,
      invoiceNumber: 'BIND-1',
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
    return r.bytes;
  }

  test('explicit binding on a PDF printer: the BOUND 80mm design prints, '
      'paginated, every row once, totals on the last sheet', () async {
    await db.activateBinding(
      documentType: 'sales_invoice',
      templateId: boundRollId,
      locale: 'ar',
    );
    const n = 45;
    final probe = probePdf(await printInvoice(n));

    // bound design (≈72mm printable), not the 210mm A4 default
    expect(probe.pages.first.widthPts, lessThan(90 * _mmToPt));
    expect(probe.pageCount, greaterThan(1), reason: 'paginated across sheets');
    for (final p in probe.pages) {
      expect(p.heightPts, lessThanOrEqualTo((297 - kSheetUnprintableMm) * _mmToPt + 1));
    }
    final runs = priceRuns(probe, n);
    expect([for (final r in runs) r.index]..sort(), List.generate(n, (i) => i));
    final items = stressItems(n, longNames: false);
    final grand = itemsSubtotal(items) - 5 + 20;
    final at = numberRuns(probe, grand);
    expect(at, isNotEmpty);
    expect(at.every((t) => t.page == probe.pages.last.index), isTrue);

    final note = PrintDecisions.last;
    expect(note, isNotNull);
    expect(note!.kind, PrintDecisionKind.paginatedBound);
    expect(note.explicitBinding, isTrue);
    expect(note.boundTemplateName, (await db.getTemplateById(boundRollId))!.name);
    expect(note.usedTemplateName, note.boundTemplateName);
    expect(note.message, contains(note.boundTemplateName));
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('generic default (NO binding) on the same printer is still swapped to '
      'A4, and says so', () async {
    await db.setDefaultTemplate(boundRollId); // thermal/invoice default
    final probe = probePdf(await printInvoice(3));
    expect(probe.pages.first.widthPts, closeTo(210 * _mmToPt, 1));

    final note = PrintDecisions.last;
    expect(note, isNotNull);
    expect(note!.kind, PrintDecisionKind.swappedForSheet);
    expect(note.explicitBinding, isFalse);
    expect(note.usedTemplateName, (await db.getTemplateById(a4DefaultId))!.name);
    expect(note.message, contains(note.usedTemplateName));
  });

  test('decision note is also delivered on the stream', () async {
    await db.activateBinding(
      documentType: 'sales_invoice',
      templateId: boundRollId,
      locale: 'ar',
    );
    final next = PrintDecisions.stream.first;
    await printInvoice(2);
    expect((await next).kind, PrintDecisionKind.paginatedBound);
    expect(PrintDecisions.lastPrintDecision.value, isNotNull);
  });

  test('a print with no sheet decision clears the previous note', () async {
    await db.activateBinding(
      documentType: 'sales_invoice',
      templateId: boundRollId,
      locale: 'ar',
    );
    await printInvoice(2);
    expect(PrintDecisions.last, isNotNull);
    final roll = await db.getTemplateWithData(boundRollId);
    await TemplatedInvoiceService.debugPreferSheetTemplate(
      db,
      roll!,
      const PrintTarget.roll('test'),
      3,
    );
    expect(PrintDecisions.last, isNull);
  });

  group('preferSheetTemplate by chain level', () {
    for (final level in [1, 2, 3, 4]) {
      test('level $level (explicit binding): kept', () async {
        final roll = (await db.getTemplateWithData(boundRollId))!;
        final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
          db,
          roll,
          _sheet,
          level,
        );
        expect(out.template.id, boundRollId);
        expect(PrintDecisions.last!.kind, PrintDecisionKind.paginatedBound);
      });
    }
    for (final level in <int?>[null, 5, 6, 7]) {
      test('level $level (default chain): swapped for the A4 design', () async {
        final roll = (await db.getTemplateWithData(boundRollId))!;
        final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
          db,
          roll,
          _sheet,
          level,
        );
        expect(out.template.id, a4DefaultId);
        expect(PrintDecisions.last!.kind, PrintDecisionKind.swappedForSheet);
      });
    }
  });

  group('A4-typed paths with a thermal binding', () {
    test('explicitBoundKind: the binding type wins, else the request', () async {
      final asked = await explicitBoundKind(
        db,
        documentType: 'sales_invoice',
        type: 'a4',
        category: 'invoice',
        printerId: pdfPrinter,
      );
      expect(asked, (type: 'a4', category: 'invoice'), reason: 'no binding');
      await db.activateBinding(
        documentType: 'sales_invoice',
        templateId: boundRollId,
        locale: 'ar',
      );
      final bound = await explicitBoundKind(
        db,
        documentType: 'sales_invoice',
        type: 'a4',
        category: 'invoice',
        printerId: pdfPrinter,
      );
      final t = (await db.getTemplateById(boundRollId))!;
      expect(bound, (type: t.type, category: t.templateCategory));
      expect(t.type, 'thermal');
    });

    test('InvoiceGenerator.printSalesInvoice (save&print / statement / report '
        '/ quotation) prints the bound thermal template, no type error', () async {
      await db.activateBinding(
        documentType: 'sales_invoice',
        templateId: boundRollId,
        locale: 'ar',
      );
      final printed = await InvoiceGenerator.printSalesInvoice(
        invoiceNumber: 'A4-PATH-1',
        date: DateTime(2026, 11, 8),
        customerName: 'عميل',
        items: [
          pm.InvoiceItem(name: 'صنف', quantity: 2, price: 10, total: 20),
        ],
        subtotal: 20,
        discount: 0,
        tax: 0,
        total: 20,
        paid: 20,
        companyName: 'شركة',
        db: db,
        printerId: pdfPrinter,
      );
      expect(printed, isTrue);
      final p = probePdf(captured.single);
      expect(p.pages.first.widthPts, lessThan(90 * _mmToPt));
      // dialog print (directPrint=false): the printer is unknown, so a narrow
      // template declares a roll — no sheet decision, the bound design is kept.
      expect(PrintDecisions.last, isNull);
    });

    test('the same path without a binding keeps the A4 default', () async {
      final printed = await InvoiceGenerator.printSalesInvoice(
        invoiceNumber: 'A4-PATH-2',
        date: DateTime(2026, 11, 8),
        customerName: 'عميل',
        items: [
          pm.InvoiceItem(name: 'صنف', quantity: 1, price: 10, total: 10),
        ],
        subtotal: 10,
        discount: 0,
        tax: 0,
        total: 10,
        paid: 10,
        companyName: 'شركة',
        db: db,
        printerId: pdfPrinter,
      );
      expect(printed, isTrue);
      expect(
        probePdf(captured.single).pages.first.widthPts,
        closeTo(210 * _mmToPt, 1),
      );
      expect(PrintDecisions.last, isNull);
    });
  });

  group('returns honour the sales_return binding', () {
    late int saleId;
    PrintingServiceImpl printing() =>
        PrintingServiceImpl(db, w.container.read(salesRepositoryProvider));

    setUp(() async {
      await db.seedDefaultTemplates();
      final p = await w.addProduct('R1', price: 25, stock: 10);
      final sale = await w.sell([w.line(p, 1, 25)]);
      saleId = sale.invoiceId!;
      // the sale row is a return invoice (as the POS "return" flow stores it)
      // P-1/7: `updateSaleType` صار يرفض الفاتورة الصادرة، فتُهيَّأ الحالةُ
      // مباشرةً في القاعدة (محاكاةٌ لصفّ مرتجع بأسلوب نقطة البيع).
      await (db.update(db.salesInvoices)..where((i) => i.id.equals(saleId)))
          .write(const SalesInvoicesCompanion(saleType: Value('return')));
    });

    test('no sales_return binding: legacy receipt (≈72mm) — unchanged', () async {
      expect(await printing().printReceipt(saleId), isTrue);
      expect(
        probePdf(captured.single).pages.first.widthPts,
        closeTo(72 * _mmToPt, 1),
      );
    });

    test('explicit sales_return binding: that template prints for the return '
        '(receipt path AND the invoice-details button)', () async {
      final narrow = await import(_roll58Seed);
      final narrowWidth =
          (await db.getTemplateById(narrow))!.paperWidth; // 58
      final p80 = await db.insertPrinter(name: 'QA 80', paperWidthMm: 80);
      await db.activateBinding(
        documentType: 'sales_return',
        templateId: narrow,
        printerId: p80,
        locale: 'ar',
      );
      expect(narrowWidth, 58);

      expect(await printing().printReceipt(saleId), isTrue);
      final viaReceipt = probePdf(captured.removeLast());
      expect(viaReceipt.pages.first.widthPts, lessThan(60 * _mmToPt));

      expect(await printing().printSalesInvoiceDocument(saleId), isTrue);
      final viaDetails = probePdf(captured.removeLast());
      expect(viaDetails.pages.first.widthPts, lessThan(60 * _mmToPt));
    });

    test('a sales_invoice binding never leaks into the POS receipt (no fallback)', () async {
      await db.activateBinding(
        documentType: 'sales_invoice',
        templateId: boundRollId,
        locale: 'ar',
      );
      // POS receipt button (sales_receipt) must ignore the sales_invoice binding
      expect(await printing().printReceipt(saleId), isTrue);
      expect(
        probePdf(captured.single).pages.first.widthPts,
        closeTo(72 * _mmToPt, 1),
      );
    });
  });
}
