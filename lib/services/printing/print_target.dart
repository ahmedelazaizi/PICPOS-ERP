/// وجهةُ الطباعة: لفّةٌ متّصلة أم ورقةٌ ثابتة؟
///
/// ── العطبُ الذي يسدّه (فاتورة SINV-5، ٣٥ بنداً على «Microsoft Print To PDF») ──
/// قالبٌ حراريٌّ ٨٠مم يُرسم **صفحةً واحدةً طويلةً** (لفّة). ومسارُ `printing`
/// على Windows يرسم كلَّ صفحةِ PDF بمقاسها 1:1 في ركن الورقة بلا تصغير، فعلى
/// طابعةٍ ورقُها A4 ثابتٌ يُقصّ كلُّ ما يتجاوز الورقةَ الأولى: لا مجاميعَ ولا
/// دفعاتٍ ولا تذييلَ ولا بقيّةَ البنود، **بلا رسالةٍ**.
///
/// والمحرّكُ يعرف أن يقسّم اللفّةَ على حدود الصفوف ([LayoutEngine.paginate]
/// بـ`maxContinuousPageMm`)؛ وهذا الملفُّ يقرّر **متى** وبأيّ ارتفاع.
///
/// ⚠️ **القاعدةُ: اللفّةُ لا تُختار إلّا باليقين.** الخطأُ نحو «ورقة» يعطي
/// ورقاتٍ كاملةً على لفّة (قبحٌ)، والخطأُ نحو «لفّة» يقصّ المطبوعَ (فقدُ بيان).
///
/// نقيّ: لا `package:pdf` ولا `package:flutter` ولا قاعدة.
library;

import 'layout_engine.dart' show kMaxContinuousPageMm;

/// ما لا يُطبع من حافّة الورقة السفلى (مم) — هامشٌ عتاديٌّ تقريبيّ.
const double kSheetUnprintableMm = 8;

/// ارتفاعُ A4 / A5 بالمليمتر.
const double kA4HeightMm = 297;
const double kA5HeightMm = 210;

/// عرضُ الطابعة المعلَن فما فوقه ⇒ ورقةٌ مقطوعة لا لفّة.
const double kSheetPrinterMinWidthMm = 140;

/// عرضُ الطابعة فما دونه ⇒ لفّةٌ حراريّة (حين يُعلَن العرض).
const double kRollPrinterMaxWidthMm = 100;

class PrintTarget {
  const PrintTarget._(this.sheetHeightMm, this.reason, this.known);

  /// لفّةٌ متّصلة — يستمرّ سلوكُ اليوم (صفحةٌ واحدة حتى [kMaxContinuousPageMm]).
  const PrintTarget.roll(String reason) : this._(null, reason, true);

  /// ورقةٌ ثابتةٌ ارتفاعُها [heightMm]. [known] = تأكّدنا من الطابعة (لا مجرّدُ
  /// حوارِ طباعةٍ يختار منه المستخدمُ طابعتَه).
  const PrintTarget.sheet(double heightMm, String reason, {bool known = true})
    : this._(heightMm, reason, known);

  /// `null` = لفّة.
  final double? sheetHeightMm;

  /// سببُ القرار — يُكتب في السجلّ.
  final String reason;

  /// هل الوجهةُ معروفةٌ بيقين (طابعةٌ محسومة) أم افتراضُ حوارٍ؟
  final bool known;

  bool get isSheet => sheetHeightMm != null;

  /// أطولُ صفحةٍ تُنتجها الطباعةُ للقالب المتّصل.
  double get maxPageMm =>
      isSheet ? sheetHeightMm! - kSheetUnprintableMm : kMaxContinuousPageMm;

  @override
  String toString() => isSheet
      ? 'sheet(${sheetHeightMm!.toStringAsFixed(0)}mm known=$known: $reason)'
      : 'roll($reason)';
}

/// طوابعُ افتراضيّةٌ ورقُها مقطوع — تُحجز لها ورقةٌ مهما صرّح ملفُّها.
final RegExp _virtualPrinter = RegExp(
  r'pdf|xps|onenote|fax|document writer|print to file|image writer|'
  r'cutepdf|primopdf|dopdf|bullzip|snagit|send to',
  caseSensitive: false,
);

/// أسماءٌ تدلّ على طابعة إيصالاتٍ حراريّة — تُستعمل **حين لا يُعلَن العرض**.
final RegExp _rollPrinter = RegExp(
  r'thermal|receipt|pos[- _]?\d|\bpos\b|tm-?[tu]?\d|xp-?\d|rongta|bixolon|'
  r'citizen|zjiang|gprinter|sewoo|\b(58|80)\s?mm',
  caseSensitive: false,
);

/// يحسم الوجهةَ من وصف الطابعة.
///
/// [systemName]/[systemUrl] اسمُ طابور Windows وعنوانُه — وهما **الحَكَم** في
/// الافتراضيّات: طابعةٌ مسجَّلةٌ في التطبيق «Microsoft PDF 80mm» عرضُها ٨٠ على
/// الورق، وسائقُها PDF بورقةِ A4.
/// [profileName]/[profileWidthMm] ما سجّله المستخدمُ في شاشة الطابعات.
/// [viaDialog] لا طابعةَ محسومةً: ستُفتح نافذةُ النظام، وتُطلَب ورقةُ A4.
PrintTarget classifyPrintTarget({
  String? systemName,
  String? systemUrl,
  String? profileName,
  double? profileWidthMm,
  bool viaDialog = false,
}) {
  if (viaDialog) {
    return const PrintTarget.sheet(
      kA4HeightMm,
      'print dialog: printer chosen by the user, A4 requested',
      known: false,
    );
  }

  final names = [systemName, systemUrl, profileName].whereType<String>();
  if (names.any(_virtualPrinter.hasMatch)) {
    return const PrintTarget.sheet(
      kA4HeightMm,
      'virtual/PDF printer: fixed sheet regardless of declared width',
    );
  }

  final w = profileWidthMm;
  if (w != null && w > 0) {
    if (w >= kSheetPrinterMinWidthMm) {
      return PrintTarget.sheet(
        w >= 200 ? kA4HeightMm : kA5HeightMm,
        'printer profile ${w.toStringAsFixed(0)}mm is a cut-sheet width',
      );
    }
    if (w <= kRollPrinterMaxWidthMm) {
      return PrintTarget.roll(
        'printer profile ${w.toStringAsFixed(0)}mm is a roll width',
      );
    }
  }

  if (names.any(_rollPrinter.hasMatch)) {
    return const PrintTarget.roll('printer name looks like a receipt roll');
  }
  return const PrintTarget.sheet(
    kA4HeightMm,
    'printer paper unknown: assume a fixed A4 sheet (never clip)',
    known: false,
  );
}
