// A real PDF of a cash-customer sales invoice for the four sizes the owner
// checks (A4 modern, 80 mm classic, 58 mm compact, A5 tax): the customer card
// is not on the paper and the rest of the invoice is still there.
//
// `INVOICE_READY_PREVIEWS=1` (tool/ready_templates/preview.dart) also writes
// the PDFs to D:\qa\template-previews\empty-blocks\ for rasterising.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';
import '../helpers/ready_invoice_sample.dart';

const _designs = [
  'a4/ready_a4_sales_modern',
  '80mm/ready_80mm_sales_classic',
  '58mm/ready_58mm_sales_compact',
  'a5/ready_a5_sales_tax',
];

String _text(PdfProbe probe) =>
    probe.allTexts.map((t) => deshapeArabic(t.text)).join(' ');

/// Distance (pt) from the page top to the first item row.
double _firstRowFromTop(PdfProbe probe) {
  final row = probe.allTexts.firstWhere(
    (t) => deshapeArabic(t.text).contains(deshapeArabic('قهوة')),
  );
  return probe.pages.first.heightPts - row.y;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  for (final design in _designs) {
    final id = design.split('/').last;
    final path = 'assets/invoice_templates/ready/$design.json';

    test('$id: cash customer prints no customer card', () async {
      final full = probePdf(await renderReadySample(db, path));
      final cashBytes = await renderReadySample(db, path, cashCustomer: true);
      final cash = probePdf(cashBytes);
      final bareBytes = await renderReadySample(
        db,
        path,
        cashCustomer: true,
        bareCompany: true,
        unpaid: true,
      );
      final bare = probePdf(bareBytes);

      final fullText = _text(full);
      for (final probe in [cash, bare]) {
        final text = _text(probe);
        // The compact 58 mm card drops the tax number line by design.
        expect(fullText, contains(deshapeArabic('النور')));
        for (final value in ['النور', '0791234567', '310123456']) {
          if (!fullText.contains(deshapeArabic(value))) continue;
          expect(text, isNot(contains(deshapeArabic(value))), reason: value);
        }
        // The rows and the grand total are still on the paper.
        for (final row in ['قهوة', 'تمر', 'شاي']) {
          expect(text, contains(deshapeArabic(row)), reason: row);
        }
        expect(text, contains('110.20'));
        expect(probe.pageCount, 1);
        expect(
          _firstRowFromTop(full) - _firstRowFromTop(probe),
          greaterThan(35),
          reason: 'the items start right under the meta block (pt)',
        );
      }
      // Phone, address and tax number of the shop are gone from the bare one.
      expect(_text(bare), isNot(contains('065123456')));
      expect(_text(bare), isNot(contains('987654321')));
      expect(fullText, contains('065123456'));
      if (id.contains('80mm') || id.contains('58mm')) {
        // A roll shrinks with what it no longer prints.
        expect(
          cash.pages.first.heightPts,
          lessThan(full.pages.first.heightPts - 40),
        );
        expect(
          bare.pages.first.heightPts,
          lessThan(cash.pages.first.heightPts),
        );
      }

      if (Platform.environment['INVOICE_READY_PREVIEWS'] == '1') {
        final out = Directory(r'D:\qa\template-previews\empty-blocks')
          ..createSync(recursive: true);
        await File(
          '${out.path}/${id}__full.pdf',
        ).writeAsBytes(await renderReadySample(db, path));
        await File('${out.path}/${id}__cash.pdf').writeAsBytes(cashBytes);
        await File('${out.path}/${id}__bare.pdf').writeAsBytes(bareBytes);
      }
    });
  }
}
