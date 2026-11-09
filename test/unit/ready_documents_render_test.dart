// Every revision-3 design (sales return, purchase invoice, purchase return,
// customer/supplier statement) through the real pipeline: sample content,
// golden fingerprint, 1/5/40/120 long rows and 999,999.999 amounts.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../../tool/ready_templates/generate.dart';
import '../helpers/arabic_pdf_text.dart';
import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';
import '../helpers/ready_document_harness.dart';

const _bigPrice = 999999.999;

String _textOf(PdfProbe probe) =>
    probe.allTexts.map((t) => deshapeArabic(t.text)).join(' ');

void _expectWords(String text, String phrase) {
  for (final word in deshapeArabic(phrase).split(' ')) {
    expect(text, contains(word), reason: 'missing «$word» of «$phrase»');
  }
}

/// What the sample of each document type must show on paper.
void _expectSampleContent(String documentType, String id, String text) {
  expect(text, isNot(contains('{')), reason: 'unresolved token on paper');
  switch (documentType) {
    case 'sales_return':
      for (final value in [
        'SRET-2026-0007',
        'INV-2026-001',
        '100.00',
        '60.00',
        '40.00',
      ]) {
        expect(text, contains(value));
      }
      _expectWords(text, kSampleReason);
    case 'purchase_invoice':
      for (final value in ['PUR-2026-0042', '310987654', '100.00']) {
        expect(text, contains(value));
      }
      for (final value in ['60.00', '40.00']) {
        expect(text, contains(value), reason: 'paid / remaining');
      }
    case 'purchase_return':
      for (final value in ['PRET-PUR-2026-0042', '310987654', '100.00']) {
        expect(text, contains(value));
      }
      _expectWords(text, 'توقيع المورد');
    default:
      final supplier = id.contains('statement_supplier');
      for (final value in [
        supplier ? 'S-0007' : 'C-0042',
        '1/10/2026',
        '31/10/2026',
        '250.00',
        '367.5',
        '240.0',
        '377.5',
        'DOC-1000',
        'DOC-1005',
      ]) {
        expect(text, contains(value));
      }
      _expectWords(text, supplier ? 'مورد' : 'عميل');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  final paths = generatedNewTemplates().keys.toList();
  test('all 22 revision-3 designs are covered', () {
    expect(paths, hasLength(22));
  });

  for (final path in paths) {
    final id = path.split('/').last.replaceFirst('.json', '');
    final design = jsonDecode(File(path).readAsStringSync()) as Map;
    final documentType = documentTypeOf(design.cast<String, dynamic>());

    test('$id: sample content, fingerprint and preview', () async {
      final bytes = await renderDocument(db, path);
      final probe = probePdf(bytes);
      expect(probe.pageCount, 1);
      _expectSampleContent(documentType, id, _textOf(probe));
      final fingerprint = probe.fingerprint(header: id);
      final golden = File('test/goldens/printing/$id.txt');
      if (autoUpdateGoldenFiles) await golden.writeAsString(fingerprint);
      expect(
        golden.existsSync(),
        isTrue,
        reason: 'Create new goldens with --update-goldens',
      );
      expect(fingerprint, golden.readAsStringSync().replaceAll('\r\n', '\n'));
      if (Platform.environment['INVOICE_READY_PREVIEWS'] == '1') {
        final directory = Directory(r'D:\qa\template-previews')
          ..createSync(recursive: true);
        await File('${directory.path}/$id.pdf').writeAsBytes(bytes);
        await File('${directory.path}/$id.txt').writeAsString(_textOf(probe));
      }
    });

    for (final count in [1, 5, 40, 120]) {
      test(
        '$id: $count long Arabic rows survive once',
        () async {
          final items = stressItems(count);
          final bytes = await renderDocument(db, path, items: items);
          final probe = probePdf(bytes);
          if (Platform.environment['INVOICE_READY_PREVIEWS'] == '1' &&
              count == 40) {
            final directory = Directory(r'D:\qa\template-previews\stress')
              ..createSync(recursive: true);
            await File('${directory.path}/$id.pdf').writeAsBytes(bytes);
          }
          final ledger = documentType == 'party_statement';
          _expectRowsSurvive(
            probe,
            items,
            ledger: ledger,
            expectedTotal: ledger
                ? sampleStatement(
                    supplier: id.contains('supplier'),
                    rows: [
                      for (final item in items)
                        {'name': item['name'], 'price': item['price']},
                    ],
                  ).closingBalance
                : itemsSubtotal(items),
          );
          if (id.contains('_a4_') && count >= 40) {
            expect(probe.pageCount, greaterThan(1));
          }
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );
    }

    test('$id: 999,999.999 amounts print whole inside the paper', () async {
      final items = [
        {
          'name': '${rowMarker(0)} $kArabic90 ${rowEndMarker(0)}',
          'code': 'C0',
          'quantity': 1.0,
          'price': _bigPrice,
          'discount': 0.0,
          'tax': 0.0,
          'total': _bigPrice,
        },
      ];
      final bytes = await renderDocument(
        db,
        path,
        items: items,
        customer: '$kLongCustomer CUSTEND',
      );
      final probe = probePdf(bytes);
      final runs = probe.allTexts;
      final wanted = documentType == 'party_statement'
          ? ['999999.999', '1000249.999']
          : ['999999.999'];
      for (final amount in wanted) {
        expect(
          runs.where((run) => run.text.trim() == amount),
          isNotEmpty,
          reason: '$amount wrapped or missing',
        );
      }
      expect(markerCounts(probe), {rowMarker(0): 1, rowEndMarker(0): 1});
      final margins = jsonDecode(design['margins'] as String) as Map;
      final marginPts = (margins['left'] as num) * 72 / 25.4;
      final page = probe.pages.first;
      for (final run in runs) {
        expect(
          run.x,
          greaterThanOrEqualTo(marginPts - 1),
          reason: 'clipped at the paper edge: ${run.text}',
        );
        expect(run.x, lessThanOrEqualTo(page.widthPts), reason: run.text);
      }
      if (id.contains('_58mm_')) {
        expect(runs.where((run) => run.size < 8), isEmpty);
      }
    });
  }
}

/// Every row once, whole, in order, without overlap; the document total after
/// the last row; nothing outside the page.
void _expectRowsSurvive(
  PdfProbe probe,
  List<Map<String, dynamic>> items, {
  required bool ledger,
  required double expectedTotal,
}) {
  final count = items.length;
  final markers = markerCounts(probe);
  for (var i = 0; i < count; i++) {
    expect(markers[rowMarker(i)], 1, reason: 'missing/duplicated head $i');
    expect(markers[rowEndMarker(i)], 1, reason: 'clipped/duplicated tail $i');
  }
  final heads = [
    for (var i = 0; i < count; i++)
      probe.allTexts.singleWhere((run) => run.text.contains(rowMarker(i))),
  ];
  final tails = [
    for (var i = 0; i < count; i++)
      probe.allTexts.singleWhere((run) => run.text.contains(rowEndMarker(i))),
  ];
  for (var i = 0; i < count; i++) {
    expect(heads[i].page, tails[i].page, reason: 'item split across pages');
    if (i + 1 < count && tails[i].page == heads[i + 1].page) {
      expect(
        math.min(heads[i].y, tails[i].y) -
            math.max(heads[i + 1].y, tails[i + 1].y),
        greaterThanOrEqualTo(8),
        reason: 'wrapped name overlaps the next item',
      );
    }
  }
  final sorted = priceRuns(probe, count)
    ..sort((a, b) {
      final page = a.page.compareTo(b.page);
      return page != 0 ? page : b.y.compareTo(a.y);
    });
  // A one-row statement shows its debit again in the totals cell: the ledger
  // row is the first occurrence on the page.
  final seen = <int>{};
  final prices = [
    for (final price in sorted)
      if (!ledger || seen.add(price.index)) price,
  ];
  expect(prices.map((p) => p.index), List.generate(count, (i) => i));
  for (final price in prices) {
    final exact = rowPrice(price.index).toStringAsFixed(3);
    expect(
      probe.allTexts.where((run) => run.text.trim() == exact),
      hasLength(ledger && count == 1 ? 2 : 1),
      reason: 'price split across lines',
    );
    if (!ledger) {
      final total = (rowPrice(price.index) * kRowQuantity).toStringAsFixed(3);
      expect(
        probe.allTexts.any(
          (t) =>
              t.text.trim() == total &&
              t.page == price.page &&
              (t.y - price.y).abs() < 1,
        ),
        isTrue,
        reason: 'row total split or misaligned: $price',
      );
    }
  }
  for (var i = 1; i < prices.length; i++) {
    if (prices[i - 1].page == prices[i].page) {
      expect(prices[i - 1].y - prices[i].y, greaterThan(8));
    }
  }
  final totals = numberRuns(probe, expectedTotal);
  expect(totals, isNotEmpty, reason: 'document total missing');
  expect(
    totals.any(
      (t) =>
          t.page > prices.last.page ||
          (t.page == prices.last.page && t.y < prices.last.y - 8),
    ),
    isTrue,
    reason: 'total not after the last row',
  );
  for (final page in probe.pages) {
    for (final run in page.texts) {
      expect(run.x, inInclusiveRange(-1, page.widthPts + 1), reason: run.text);
      expect(run.y, inInclusiveRange(0, page.heightPts), reason: run.text);
    }
  }
}
