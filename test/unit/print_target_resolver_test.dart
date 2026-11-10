// Output-target classification and the roll→sheet template preference:
//  * which printers are fixed sheets (PDF/virtual, A4-class profile, unknown)
//    and which are rolls (known thermal profile / receipt-printer names);
//  * a thermal template resolved for a CONFIRMED fixed sheet is replaced by the
//    A4 template of the same document type when the library has one, else it is
//    kept (and paginated); matched cases are never touched.
//
// Deliberate scope change (binding-wins fix): the swap tests below call
// `debugPreferSheetTemplate` WITHOUT a chain level — i.e. a template that came
// from the generic default chain, the only case the swap still applies to.
// A template from an EXPLICIT binding (levels 1..4) is never swapped; that is
// pinned in `binding_wins_over_sheet_swap_test.dart`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart'
    show kMaxContinuousPageMm;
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

    test('unknown width, no template: receipt names roll, else a sheet', () {
      for (final n in ['EPSON TM-T20II', 'XP-80C', 'POS-80', 'Star TSP100']) {
        expect(classifyPrintTarget(systemName: n).isSheet, isFalse, reason: n);
      }
      final other = classifyPrintTarget(systemName: 'Printer A');
      expect(other.isSheet, isTrue);
      expect(
        other.known,
        isFalse,
        reason: 'unconfirmed: never swaps templates',
      );
    });

    group('unknown printer + narrow (<=100mm) template → roll', () {
      for (final name in [
        null,
        'Generic / Text Only',
        'Printer A',
        'POS-80',
        'XP-80C',
        'EPSON TM-T20',
        'Rongta RP326',
      ]) {
        test('${name ?? 'print dialog'} · 80mm template', () {
          final t = classifyPrintTarget(
            systemName: name,
            viaDialog: name == null,
            templateWidthMm: 80,
          );
          expect(t.isSheet, isFalse);
          expect(t.maxPageMm, kMaxContinuousPageMm);
        });
      }

      test('58mm and exactly 100mm templates are narrow', () {
        for (final w in [58.0, 100.0]) {
          expect(
            classifyPrintTarget(
              systemName: 'Printer A',
              templateWidthMm: w,
            ).isSheet,
            isFalse,
            reason: '$w',
          );
        }
      });

      test(
        'an A4 template on an unknown printer stays an unconfirmed sheet',
        () {
          final t = classifyPrintTarget(
            systemName: 'Printer A',
            templateWidthMm: 210,
          );
          expect(t.isSheet, isTrue);
          expect(t.known, isFalse);
          final d = classifyPrintTarget(viaDialog: true, templateWidthMm: 210);
          expect(d.isSheet, isTrue);
          expect(d.known, isFalse);
        },
      );
    });

    group('sheet-class names paginate even for a narrow template', () {
      for (final name in [
        'Microsoft Print To PDF',
        'Microsoft XPS Document Writer',
        'OneNote for Windows 10',
        'Fax',
        'HP LaserJet Pro M404',
        'HP DeskJet 2700',
        'HP OfficeJet Pro 9010',
        'Canon PIXMA G3411',
        'Canon LBP6030',
        'Epson EcoTank L3150',
        'Epson WorkForce WF-2830',
        'HP ENVY 6000',
        'Brother HL-L2350DW',
        'Brother DCP-T420W',
        'Samsung Xpress M2020',
        'Samsung ML-2165',
        'Ricoh MFP M 320',
        'Generic A4 printer',
        'طابعة ليزر المكتب',
      ]) {
        test(name, () {
          final t = classifyPrintTarget(systemName: name, templateWidthMm: 80);
          expect(t.isSheet, isTrue);
          expect(t.known, isTrue, reason: 'confirmed by name');
          expect(t.sheetHeightMm, kA4HeightMm);
        });
      }

      test('the registered profile name counts too', () {
        final t = classifyPrintTarget(
          systemName: 'Printer A',
          profileName: 'Office LaserJet',
          templateWidthMm: 80,
        );
        expect(t.isSheet, isTrue);
      });
    });

    test('profile 80mm + PDF name: the name wins (sheet)', () {
      final t = classifyPrintTarget(
        systemName: 'Microsoft Print To PDF',
        profileWidthMm: 80,
        templateWidthMm: 80,
      );
      expect(t.isSheet, isTrue);
      expect(t.known, isTrue);
    });

    test('profile width 210 is a confirmed A4 sheet, 148 an A5 sheet', () {
      final a4 = classifyPrintTarget(
        systemName: 'Printer A',
        profileWidthMm: 210,
        templateWidthMm: 80,
      );
      expect(a4.sheetHeightMm, 297);
      expect(a4.known, isTrue);
      expect(
        classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 148,
          templateWidthMm: 80,
        ).sheetHeightMm,
        210,
      );
    });

    test('profile 80mm with an unknown name is a roll', () {
      expect(
        classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 80,
          templateWidthMm: 210,
        ).isSheet,
        isFalse,
      );
    });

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

    test('unknown printer + 80mm template: roll, template kept', () async {
      final target = classifyPrintTarget(
        systemName: 'Generic / Text Only',
        templateWidthMm: roll.template.paperWidth,
      );
      expect(target.isSheet, isFalse);
      final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
        db,
        roll,
        target,
      );
      expect(out.template.id, roll.template.id);
    });

    test(
      'sheet-class name + 80mm template: swapped for the A4 design',
      () async {
        final target = classifyPrintTarget(
          systemName: 'HP LaserJet Pro',
          templateWidthMm: roll.template.paperWidth,
        );
        final out = await TemplatedInvoiceService.debugPreferSheetTemplate(
          db,
          roll,
          target,
        );
        expect(out.template.paperWidth, 210);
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
