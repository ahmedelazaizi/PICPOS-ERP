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

/// طابعاتٌ ورقُها مقطوع (A4/ليزر/نفث/افتراضيّة) — تُحجز لها ورقةٌ مهما صرّح
/// ملفُّها. الاسمُ **يغلب** العرضَ المسجَّل: «Microsoft PDF 80mm» ورقُها A4.
final RegExp _sheetPrinter = RegExp(
  r'pdf|xps|onenote|fax|document writer|print to file|image writer|'
  r'cutepdf|primopdf|dopdf|bullzip|snagit|send to|'
  r'laserjet|deskjet|officejet|inkjet|pixma|ecotank|workforce|envy|\bmfp\b|'
  r'hp\s+laser|brother\s+(hl|dcp|mfc)|\b(hl|dcp|mfc)-?\d|canon\s+(lbp|mf)|'
  r'\b(lbp|mf)-?\d|samsung\s+(ml|xpress)|xpress|\bml-?\d{3,}|'
  r'imagerunner|kyocera|ecosys|\blaser|\bcopier|'
  r'(?<![a-z0-9])a4(?![0-9])|ليزر|نفث|حبر|بي\s?دي\s?اف',
  caseSensitive: false,
);

/// أسماءٌ تدلّ على طابعة إيصالاتٍ حراريّة — تُستعمل **حين لا يُعلَن العرض**.
final RegExp _rollPrinter = RegExp(
  r'thermal|receipt|pos[- _]?\d|\bpos\b|tm-?[tumhl]?\d|xp-?\d|rp-?\d|gp-?\d|'
  r'rongta|bixolon|citizen|zjiang|gprinter|sewoo|sam4s|hoin|\bmht|\btsc\b|'
  r'\bstar\b|epson\s+tm|\b(58|80)\s?mm|حراري|إيصال|ايصال|كاشير',
  caseSensitive: false,
);

/// يحسم الوجهةَ من وصف الطابعة.
///
/// ## السياسة (بالترتيب، أوّلُ تطابقٍ يحسم)
///
/// 1. اسمُ الطابعة/الملفّ/الطابور من الورق المقطوع (pdf, xps, onenote, fax,
///    print to file, laserjet, deskjet, officejet, inkjet, pixma, ecotank,
///    workforce, envy, mfp, hp laser, brother hl/dcp/mfc, canon lbp/mf,
///    samsung ml/xpress, a4, ليزر…) ⇒ ورقةٌ **مؤكَّدة**. الاسمُ يغلب العرض.
/// 2. عرضُ الملفّ ≥ 140مم ⇒ ورقةٌ مؤكَّدة (A4 إن ≥ 200 وإلّا A5).
/// 3. عرضُ الملفّ ≤ 100مم ⇒ لفّة.
/// 4. اسمٌ حراريّ (80mm, 58mm, thermal, receipt, pos, tm-t, xp-, rp-, gp-,
///    star, bixolon, zjiang, tsc, citizen, epson tm, sam4s, sewoo, mht, hoin,
///    rongta, حراري…) ⇒ لفّة.
/// 5. **طابعةٌ مجهولة** (حوارُ طباعة، أو اسمٌ لا يدلّ على شيء) و[templateWidthMm]
///    ≤ 100مم ⇒ **لفّة**: عرضُ القالب الضيّق يصرّح بالنيّة.
/// 6. طابعةٌ مجهولة وقالبٌ عريضٌ أو غير معلوم ⇒ ورقة A4 **غير مؤكَّدة**
///    (لا يُبدَّل بها قالب، وتُقسَّم اللفّةُ إن وُجدت).
///
/// ⚠️ لماذا (5)؟ كان المجهولُ يُحسم ورقةً A4 فتخرج فاتورةُ >١٧ بنداً على طابعةٍ
/// حراريّةٍ حقيقيّةٍ **قطعتين**. الآن يغلب تصريحُ القالب الضيّق؛ ويبقى القصُّ
/// على «Microsoft Print To PDF» محميّاً بالاسم (1) متى عُرف. حوارُ الطباعة لا
/// يكشف اسمَ ما سيختاره المستخدم فيُعامَل كمجهولٍ ⇒ لفّةٌ لقالبٍ ضيّق؛ ومن
/// يختار PDF من الحوار يسجّلها طابعةً باسمها أو يختار قالب A4.
///
/// [systemName]/[systemUrl] اسمُ طابور Windows وعنوانُه — وهما **الحَكَم** في
/// الافتراضيّات: طابعةٌ مسجَّلةٌ في التطبيق «Microsoft PDF 80mm» عرضُها ٨٠ على
/// الورق، وسائقُها PDF بورقةِ A4.
/// [profileName]/[profileWidthMm] ما سجّله المستخدمُ في شاشة الطابعات.
/// [templateWidthMm] عرضُ ورق القالب المطلوب طباعتُه (إن عُرف).
/// [viaDialog] لا طابعةَ محسومةً: ستُفتح نافذةُ النظام.
PrintTarget classifyPrintTarget({
  String? systemName,
  String? systemUrl,
  String? profileName,
  double? profileWidthMm,
  double? templateWidthMm,
  bool viaDialog = false,
}) {
  final names = [systemName, systemUrl, profileName].whereType<String>();
  if (names.any(_sheetPrinter.hasMatch)) {
    return const PrintTarget.sheet(
      kA4HeightMm,
      'sheet-class printer name (PDF/virtual/laser/inkjet): fixed sheet',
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

  final t = templateWidthMm;
  if (t != null && t > 0 && t <= kRollPrinterMaxWidthMm) {
    final source = viaDialog ? 'print dialog' : 'printer';
    return PrintTarget.roll(
      '$source unknown: narrow ${t.toStringAsFixed(0)}mm template '
      'declares a roll',
    );
  }
  return PrintTarget.sheet(
    kA4HeightMm,
    viaDialog
        ? 'print dialog: printer chosen by the user, A4 requested'
        : 'printer paper unknown: assume a fixed A4 sheet (never clip)',
    known: false,
  );
}
