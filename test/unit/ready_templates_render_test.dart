import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/receipt_qr_decision.dart';

import '../../tool/ready_templates/generate.dart';
import '../helpers/arabic_pdf_text.dart';
import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';
import '../helpers/ready_invoice_sample.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  for (final path in generatedTemplates().keys) {
    final id = path.split('/').last.replaceFirst('.json', '');
    test('$id: sample PDF fingerprint and owner preview', () async {
      final bytes = await renderReadySample(db, path);
      final probe = probePdf(bytes);
      expect(probe.pageCount, 1);
      final text = probe.allTexts.map((t) => deshapeArabic(t.text)).join(' ');
      expect(text, contains('INV-2026-001'));
      expect(text, contains('110.20'));
      expect(text, isNot(contains('{sales_invoice_footer_note}')));
      for (final word in deshapeArabic(kNonFiscalQrDisclaimer).split(' ')) {
        expect(
          text,
          contains(word),
          reason: 'non-fiscal QR disclaimer missing',
        );
      }
      if (id == 'ready_80mm_sales_tax') {
        expect(
          probe.allTexts.any(
            (run) =>
                run.size == 8.5 && deshapeArabic(run.text).trim() == 'ضريبة',
          ),
          isTrue,
          reason: 'thermal tax header wraps or clips',
        );
      }
      if (id.endsWith('_sales_tax')) {
        final rate = probe.allTexts.singleWhere(
          (run) => run.text.contains('16%'),
        );
        final taxable = probe.allTexts.firstWhere(
          (run) => run.text.contains('95.000') && run.y < rate.y,
        );
        final tax = probe.allTexts.firstWhere(
          (run) => run.text.contains('15.200') && run.y < taxable.y,
        );
        expect(rate.y - taxable.y, inInclusiveRange(8, 18));
        expect(
          taxable.y - tax.y,
          inInclusiveRange(8, 18),
          reason:
              'tax-summary values must occupy distinct, consistently spaced lines',
        );
      }
      final fingerprint = probe.fingerprint(header: id);
      final golden = File('test/goldens/printing/$id.txt');
      if (autoUpdateGoldenFiles) {
        await golden.writeAsString(fingerprint);
      }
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
        await File('${directory.path}/$id.txt').writeAsString(text);
      }
    });

    for (final count in [1, 5, 40, 120]) {
      test(
        '$id: $count long Arabic rows survive once without collisions',
        () async {
          final items = stressItems(count);
          final bytes = await renderSeedInvoice(
            db,
            path.substring('$kSeedDir/'.length),
            items,
          );
          final probe = probePdf(bytes);
          if (Platform.environment['INVOICE_READY_PREVIEWS'] == '1' &&
              count == 1) {
            final directory = Directory(r'D:\qa\template-previews\stress')
              ..createSync(recursive: true);
            await File('${directory.path}/$id.pdf').writeAsBytes(bytes);
          }
          final markers = markerCounts(probe);
          for (var i = 0; i < count; i++) {
            expect(
              markers[rowMarker(i)],
              1,
              reason: 'missing/duplicated row head $i',
            );
            expect(
              markers[rowEndMarker(i)],
              1,
              reason: 'clipped/duplicated row tail $i',
            );
          }
          final rowHeads = [
            for (var i = 0; i < count; i++)
              probe.allTexts.singleWhere(
                (run) => run.text.contains(rowMarker(i)),
              ),
          ];
          final rowTails = [
            for (var i = 0; i < count; i++)
              probe.allTexts.singleWhere(
                (run) => run.text.contains(rowEndMarker(i)),
              ),
          ];
          for (var i = 0; i < count; i++) {
            expect(
              rowHeads[i].page,
              rowTails[i].page,
              reason: 'item split across pages',
            );
            if (i + 1 < count && rowTails[i].page == rowHeads[i + 1].page) {
              expect(
                math.min(rowHeads[i].y, rowTails[i].y) -
                    math.max(rowHeads[i + 1].y, rowTails[i + 1].y),
                greaterThanOrEqualTo(8),
                reason: 'wrapped name overlaps the next item',
              );
            }
          }
          final prices = priceRuns(probe, count)
            ..sort((a, b) {
              final page = a.page.compareTo(b.page);
              return page != 0 ? page : b.y.compareTo(a.y);
            });
          expect(prices.map((p) => p.index), List.generate(count, (i) => i));
          for (final price in prices) {
            final exactPrice = rowPrice(price.index).toStringAsFixed(3);
            expect(
              probe.allTexts.where((run) => run.text.trim() == exactPrice),
              hasLength(1),
              reason: 'price split across lines',
            );
            final exactTotal = (rowPrice(price.index) * kRowQuantity)
                .toStringAsFixed(3);
            final rowTotals = probe.allTexts.where(
              (run) => run.text.trim() == exactTotal,
            );
            expect(
              rowTotals.any(
                (t) => t.page == price.page && (t.y - price.y).abs() < 1,
              ),
              isTrue,
              reason:
                  'row total split or misaligned: price=$price totals=$rowTotals',
            );
          }
          for (var i = 1; i < prices.length; i++) {
            if (prices[i - 1].page == prices[i].page) {
              expect(
                prices[i - 1].y - prices[i].y,
                greaterThan(8),
                reason: 'overlapping item baselines',
              );
            }
          }
          final total = itemsSubtotal(items) - 5 + 20;
          final totals = numberRuns(probe, total);
          expect(totals, isNotEmpty);
          expect(
            totals.every(
              (t) =>
                  t.page > prices.last.page ||
                  (t.page == prices.last.page && t.y < prices.last.y - 8),
            ),
            isTrue,
          );
          for (final page in probe.pages) {
            for (final run in page.texts) {
              expect(
                run.x,
                inInclusiveRange(-1, page.widthPts + 1),
                reason: run.text,
              );
              expect(
                run.y,
                inInclusiveRange(0, page.heightPts),
                reason: run.text,
              );
            }
          }
          if (id.contains('_a4_') && count >= 40) {
            expect(probe.pageCount, greaterThan(1));
          }
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );
    }
  }
}
