// «اختبار طباعة طويل»: one 72 × 600 mm page, a numbered mark every 5 cm and
// the closing line; and its PDF hands the driver the same 600 mm length.

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:picpos_erp/presentation/print_test_picpos/widgets/long_print_ruler.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';

import '../helpers/pdf_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ruler is one receipt-wide page 600 mm tall with the closing line',
      () async {
    final bytes = await buildLongPrintRulerPdf();
    final probe = probePdf(bytes);
    expect(probe.pageCount, 1);
    expect(probe.pages.single.widthPts / PdfPageFormat.mm, closeTo(72, 0.1));
    expect(probe.pages.single.heightPts / PdfPageFormat.mm, closeTo(600, 0.1));

    // a mark every 5 cm: 5, 10 … 55 (11 numbered lines)
    final texts = probe.allTexts.map((t) => t.text).toList();
    final joined = texts.join(' ');
    for (var cm = 5; cm <= 55; cm += 5) {
      expect(joined, contains('$cm'), reason: 'mark $cm cm missing');
    }
    expect(probe.allTexts.length, greaterThanOrEqualTo(12));

    // the same length reaches the driver (MediaBox → format)
    final f = PdfComputeHelper.pageFormatOfPdf(bytes)!;
    expect(f.height / PdfPageFormat.mm, closeTo(600, 0.1));
    expect(f.width / PdfPageFormat.mm, closeTo(72, 0.1));
  });
}
