// Output-target classification and the roll→sheet template preference:
//  * which printers are fixed sheets (PDF/virtual, A4-class profile, unknown)
//    and which are rolls (known thermal profile / receipt-printer names);
//  * a thermal template resolved for a CONFIRMED fixed sheet is replaced by the
//    A4 template of the same document type when the library has one, else it is
//    kept (and paginated); matched cases are never touched.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/print_target.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';

const _rollSeed = 'ready/80mm/ready_80mm_sales_classic.json';
const _a4Seed = 'ready/a4/ready_a4_sales_classic.json';
const _receiptSeed = 'thermal_classic.json';

const _confirmedSheet = PrintTarget.sheet(297, 'test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('classifyPrintTarget', () {
    test('print dialog: A4 sheet, not confirmed', () {
      final t = classifyPrintTarget(viaDialog: true);
      expect(t.isSheet, isTrue);
      expect(t.known, isFalse);
      expect(t.sheetHeightMm, 297);
    });

    test('Microsoft Print To PDF is a sheet even when registered as 80mm', () {
      final t = classifyPrintTarget(
        systemName: 'Microsoft Print To PDF',
        systemUrl: 'PORTPROMPT:',
        profileName: 'Microsoft PDF 80mm',
        profileWidthMm: 80,
      );
      expect(t.isSheet, isTrue);
      expect(t.known, isTrue);
      expect(t.maxPageMm, 297 - kSheetUnprintableMm);
    });

    test('profile widths decide when the name is neutral', () {
      expect(
        classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 80,
        ).isSheet,
        isFalse,
      );
      expect(
        classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 58,
        ).isSheet,
        isFalse,
      );
      expect(
        classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 210,
        ).sheetHeightMm,
        297,
      );
      expect(
        classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 148,
        ).sheetHeightMm,
        210,
      );
    });

    test(
      'unknown width: receipt-looking name is a roll, anything else a sheet',
      () {
        expect(
          classifyPrintTarget(systemName: 'EPSON TM-T20II').isSheet,
          isFalse,
        );
        expect(classifyPrintTarget(systemName: 'XP-80C').isSheet, isFalse);
        final other = classifyPrintTarget(systemName: 'HP LaserJet 1020');
        expect(other.isSheet, isTrue);
        expect(
          other.known,
          isFalse,
          reason: 'unconfirmed: never swaps templates',
        );
      },
    );

    test('a roll target keeps the continuous safety length', () {
      final roll = classifyPrintTarget(
        systemName: 'Printer A',
        profileWidthMm: 80,
      );
      expect(roll.sheetHeightMm, isNull);
      expect(roll.maxPageMm, greaterThan(1000));
    });
  });

  group('preferSheetTemplate', () {
    late AppDatabase db;
    late InvoiceTemplateWithData roll;
    late InvoiceTemplateWithData a4;
    late InvoiceTemplateWithData receipt;

    Future<InvoiceTemplateWithData> importSeed(String file) async {
      final id = await db.importTemplateFromJson(
        await File('$kSeedDir/$file').readAsString(),
      );
      return (await db.getTemplateWithData(id))!;
    }

    setUp(() async {
      db = AppDatabase.forTesting();
      roll = await importSeed(_rollSeed);
      a4 = await importSeed(_a4Seed);
      receipt = await importSeed(_receiptSeed);
    });
    tearDown(() => db.close());

    test(
      '80mm invoice on a confirmed sheet → the A4 design of the same family',
      () async {
        final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
          db,
          roll,
          _confirmedSheet,
        );
        expect(out.template.id, isNot(roll.template.id));
        expect(out.template.paperWidth, 210);
        expect(out.template.templateCategory, 'invoice');
        expect(out.template.name, roll.template.name.replaceAll('80mm', 'A4'));
      },
    );

    test('roll printer: the thermal template is kept', () async {
      final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
        db,
        roll,
        const PrintTarget.roll('test'),
      );
      expect(out.template.id, roll.template.id);
    });

    test(
      'unconfirmed sheet (dialog): kept, the roll is paginated instead',
      () async {
        final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
          db,
          roll,
          classifyPrintTarget(viaDialog: true),
        );
        expect(out.template.id, roll.template.id);
      },
    );

    test('A4 template on a sheet: untouched', () async {
      final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
        db,
        a4,
        _confirmedSheet,
      );
      expect(out.template.id, a4.template.id);
    });

    test('POS receipt is never swapped for an unrelated A4 document', () async {
      final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
        db,
        receipt,
        _confirmedSheet,
      );
      expect(out.template.id, receipt.template.id);
    });

    test('no A4 design in the library: the thermal template is kept', () async {
      for (final t in await db.getAllTemplates()) {
        if (t.templateCategory == 'invoice' && t.paperWidth >= 190) {
          await db.deleteTemplate(t.id);
        }
      }
      final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
        db,
        roll,
        _confirmedSheet,
      );
      expect(out.template.id, roll.template.id);
    });

    test(
      'through printWithTemplate: the sheet gets the A4 page and every row',
      () async {
        const n = 40;
        final probe = probePdf(
          await renderSeedInvoice(
            db,
            _rollSeed,
            stressItems(n, longNames: false),
            printTarget: _confirmedSheet,
          ),
        );
        // A4 design: 210 mm wide pages (the 80mm roll is ~72 mm printable)
        expect(probe.pages.first.widthPts, closeTo(210 * 72 / 25.4, 1));
        final rows = {for (final r in priceRuns(probe, n)) r.index};
        expect(rows, {for (var i = 0; i < n; i++) i});
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });
}
