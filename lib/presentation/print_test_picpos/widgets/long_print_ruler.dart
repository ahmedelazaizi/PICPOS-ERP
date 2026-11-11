// «اختبار طباعة طويل» — مسطرةٌ بعرض الإيصال وطولِ ٦٠ سم.
//
// تُطبع بالمسار نفسِه الذي تُطبع به الفواتير (مقاسُ الورقة يُقرأ من MediaBox
// ويُمرَّر للسائق)، فيرى المالكُ بعينه عند أيِّ رقمٍ يقصّ سائقُه الورقة:
// آخرُ رقمٍ ظهر = أطولُ ورقةٍ يقبلها ذلك السائق.

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/i18n/tr.dart';
import '../../../services/generators/base_generator.dart';

/// طولُ الورقة (مم) وعرضُها وفاصلُ العلامات.
const double kLongRulerHeightMm = 600;
const double kLongRulerWidthMm = 72;
const double kLongRulerStepMm = 50;

/// PDF صفحةٍ واحدةٍ `72 × 600` مم: خطٌّ مرقَّمٌ كلَّ ٥ سم وسطرٌ أخيرٌ
/// «نهاية الاختبار — طولها 60 سم».
Future<Uint8List> buildLongPrintRulerPdf() async {
  const mm = PdfPageFormat.mm;
  final pdf = await BaseGenerator.newDocument();
  const format = PdfPageFormat(
    kLongRulerWidthMm * mm,
    kLongRulerHeightMm * mm,
    marginAll: 0,
  );

  pw.Widget label(String text, double topMm, {double size = 9}) =>
      pw.Positioned(
        top: topMm * mm,
        left: 2 * mm,
        right: 2 * mm,
        child: pw.Text(
          text,
          textDirection: pw.TextDirection.rtl,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: size, fontWeight: pw.FontWeight.bold),
        ),
      );

  pw.Widget hLine(double topMm, double fromMm, double toMm, double width) =>
      pw.Positioned(
        top: topMm * mm,
        left: fromMm * mm,
        child: pw.Container(
          width: (toMm - fromMm) * mm,
          height: width,
          color: PdfColors.black,
        ),
      );

  final children = <pw.Widget>[
    label(tr('اختبار طباعة طويل'), 1, size: 10),
    // علامةٌ قصيرةٌ كلَّ سنتيمتر على الحافّة.
    for (var y = 10.0; y < kLongRulerHeightMm - 20; y += 10)
      hLine(y, 0, 4, 0.5),
    // علامةٌ كاملةٌ مرقَّمةٌ كلَّ ٥ سم.
    for (
      var y = kLongRulerStepMm;
      y < kLongRulerHeightMm - 20;
      y += kLongRulerStepMm
    ) ...[
      hLine(y, 0, kLongRulerWidthMm, 1.2),
      label(
        tr('{cm} سم', {'cm': (y / 10).round().toString()}),
        y + 1,
        size: 11,
      ),
    ],
    hLine(kLongRulerHeightMm - 20, 0, kLongRulerWidthMm, 2),
    label(tr('نهاية الاختبار — طولها 60 سم'), kLongRulerHeightMm - 17),
  ];

  pdf.addPage(
    pw.Page(
      pageFormat: format,
      textDirection: pw.TextDirection.rtl,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.SizedBox(
        width: format.width,
        height: format.height,
        child: pw.Stack(children: children),
      ),
    ),
  );
  return pdf.save();
}
