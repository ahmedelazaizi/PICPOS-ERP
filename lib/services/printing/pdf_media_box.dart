import 'dart:convert' show latin1;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart' show PdfPageFormat;

/// أطولُ ورقةٍ يُطلبها التطبيقُ من السائق (مم).
///
/// ⚠️ `printing` على Windows تكتب طولَ الورقة في `DEVMODE.dmPaperLength` وهو
/// `short` بوحدة ١٠/١ مم — سقفُه ٣٢٧٦٫٧ مم، وما فوقه يلتفّ إلى قيمةٍ سالبة.
/// ٣٢٠٠ يترك هامشاً. ويطابق `kMaxContinuousPageMm` في محرّك التخطيط.
const double kMaxDriverPaperMm = 3200;

final RegExp _mediaBox = RegExp(
  r'/MediaBox\s*\[\s*(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s*\]',
);

/// يقرأ مقاسَ الورقة الحقيقيَّ من صفحات الـPDF المولَّد: العرضُ الأكبرُ
/// والارتفاعُ **الأطولُ** بين الصفحات (مهمّةٌ واحدةٌ = ورقةٌ واحدةٌ للسائق).
/// `null` إن لم تُوجد صفحة.
PdfPageFormat? pageFormatFromPdfBytes(Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  double w = 0, h = 0;
  for (final m in _mediaBox.allMatches(text)) {
    final x0 = double.tryParse(m.group(1)!);
    final y0 = double.tryParse(m.group(2)!);
    final x1 = double.tryParse(m.group(3)!);
    final y1 = double.tryParse(m.group(4)!);
    if (x0 == null || y0 == null || x1 == null || y1 == null) continue;
    w = math.max(w, x1 - x0);
    h = math.max(h, y1 - y0);
  }
  if (w <= 0 || h <= 0) return null;
  return PdfPageFormat(w, h);
}

/// يقصّ ارتفاعَ [format] إلى [kMaxDriverPaperMm] — شبكةُ أمانٍ أخيرة.
PdfPageFormat clampDriverFormat(PdfPageFormat format) {
  const maxPt = kMaxDriverPaperMm * PdfPageFormat.mm;
  if (format.height.isFinite && format.height <= maxPt) return format;
  return format.copyWith(height: maxPt);
}
