/// خطّةُ الرسم — **آخرُ حسابٍ قبل القماش**.
///
/// ── لماذا طبقةٌ ثالثة ────────────────────────────────────────────────────
/// [PositionedPage] يعطي مواضعَ من **حافّة البداية** (اليمينُ في RTL). وقلبُ
/// ذلك إلى إحداثيٍّ من اليسار عمليّةٌ صغيرةٌ — ولو تُركت لكلِّ راسمٍ لقلبها
/// أحدُهما ونسيها الآخر، وهو بالضبط شكلُ العطب الذي بُني هذا كلُّه لمنعه:
/// «المعاينة ≠ الورق».
///
/// فتُقلب هنا مرّةً واحدة، ويأخذ الراسمان [PaintOp] بإحداثيّاتٍ نهائيّةٍ من
/// اليسار ولا يحسبان شيئاً.
///
/// نقيّ: لا `package:pdf` ولا `package:flutter`.
library;

import '../../domain/printing/template_document.dart';
import 'layout_engine.dart';

/// اتّجاهُ النصّ — يقرّر أيَّ حافّةٍ هي «البداية».
enum PaintDirection { rtl, ltr }

/// نوعُ العمليّة — يقرّر الأسلوبَ لا الموضع.
enum PaintKind {
  /// نصُّ عنصرٍ عاديّ.
  text,

  /// خليّةُ رأسِ جدول — تُرسم بأسلوبٍ مختلف (عريضٌ وخلفيّة).
  tableHeader,

  /// خليّةُ بياناتٍ في الجدول.
  tableCell,

  /// صورةٌ — الشعارُ اليوم. بايتاتُها لا تمرّ بالخطّة: الخطّةُ **حسابٌ
  /// خالصٌ** لا يلمس ملفّاً، فتقول «صورةٌ هنا» ويأتي الراسمُ بالبكسل.
  image,

  /// مربّعُ QR — حمولتُه في [PaintOp.text].
  qrCode,

  /// شفرةٌ خطّيّة — حمولتُها في [PaintOp.text].
  barcode,

  /// خطٌّ فاصلٌ أفقيّ.
  line,

  /// مستطيلٌ محدَّد.
  rect,

  /// خطّ شبكةٍ للجدول.
  tableRule,
}

/// عمليّةُ رسمٍ واحدة — بإحداثيٍّ **نهائيٍّ من حافّة اليسار** بالمليمتر.
class PaintOp {
  final String id;
  final PaintKind kind;

  final double leftMm;
  final double topMm;
  final double widthMm;
  final double heightMm;

  final String text;

  /// السطرُ الثاني في رأسٍ ثنائيِّ اللغة — فارغٌ فيما عداه.
  final String subText;

  final double fontSize;
  final bool bold;
  final TextAlignSpec align;
  final String? colorHex;
  final String? backgroundHex;
  final ElementBoxStyle boxStyle;
  final double paddingMm;
  final double strokeWidth;
  final String lineDash;

  /// النطاقُ الذي جاء منه — يستعمله المحرّرُ للتحديد، ويتجاهله الورق.
  final BandId? band;

  /// The box holds a single line but the text may be wider than the box: the
  /// painter scales it down to fit instead of letting the `pdf` package drop
  /// the wrapped tail (a 5-digit grand total used to vanish on 80 mm paper).
  final bool fitSingleLine;

  const PaintOp({
    required this.id,
    required this.kind,
    required this.leftMm,
    required this.topMm,
    required this.widthMm,
    required this.heightMm,
    required this.text,
    this.subText = '',
    this.fontSize = 10,
    this.bold = false,
    this.align = TextAlignSpec.start,
    this.colorHex,
    this.backgroundHex,
    this.boxStyle = const ElementBoxStyle(),
    this.paddingMm = 0,
    this.strokeWidth = 0.5,
    this.lineDash = 'solid',
    this.band,
    this.fitSingleLine = false,
  });
}

/// Invoice amounts: a lost digit on paper is a financial defect, so these are
/// shrunk to fit. (Other single-line labels keep the historic clip: shrinking
/// them would change every stored golden print.)
const _amountKeys = {
  'subtotal', 'discount', 'tax', 'tax_amount', 'delivery_fee', //
  'total', 'total_amount', 'paid', 'paid_total', 'remaining', 'change',
  'cash_paid', 'bank_paid', 'click_paid',
};

/// An amount element whose box fits one line only: if its text turns out
/// wider than the box (measured by the painter) it must shrink to the box
/// rather than lose the wrapped second line.
bool _needsSingleLineFit(PositionedElement el, String text) {
  if (el.kind != ElementKind.text || text.isEmpty) return false;
  if (!_amountKeys.contains(el.contentKey)) return false;
  const lineFactor = 1.4;
  final boxPt = el.hMm * 2.8346;
  return boxPt < el.fontSize * lineFactor * 2;
}

/// نوعُ العنصر ⇒ نوعُ عمليّة الرسم.
PaintKind _kindOf(ElementKind k) {
  switch (k) {
    case ElementKind.image:
      return PaintKind.image;
    case ElementKind.qrCode:
      return PaintKind.qrCode;
    case ElementKind.barcode:
      return PaintKind.barcode;
    case ElementKind.line:
      return PaintKind.line;
    case ElementKind.rect:
      return PaintKind.rect;
    case ElementKind.text:
    case ElementKind.spacer:
      return PaintKind.text;
  }
}

/// يحوّل صفحةً مخطَّطةً إلى عمليّاتِ رسمٍ بإحداثيّاتٍ من اليسار.
///
/// هذه الدالّةُ **هي** العقدُ بين المعاينة والورق. أيُّ راسمٍ يحسب موضعاً
/// بنفسه خارجَها يكسر الضمانَ ويعيد عطبَ «المعاينة ≠ الورق».
/// نصُّ العنصر كما يصل الورقةَ — تسميةً وقيمةً معاً.
///
/// ── لماذا تُركَّب هنا ────────────────────────────────────────────────────
/// عقدُ المحرّر يقول: «حقلُ التسمية عربي — يُكتب مباشرةً **ويظهر على
/// الورقة**». وكان هذا الموضعُ يأخذ القيمةَ ويُهمل التسميةَ إلّا حين تكون
/// القيمةُ فارغة، فيخرج «0100 123 4567» بلا «هاتف:» و«310-…» بلا «السجل
/// الضريبي:».
///
/// ومقيسٌ أثرُه: هجرةُ القوالب التسعةَ عشرَ كانت تُسقط اثنين وثلاثين مقطعاً
/// من ورقة الفاتورة الضريبيّة وحدَها، جُلُّها تسمياتٌ — أي أن القاعدةَ
/// الحاكمةَ للهجرة («يطبع بعدها نفسَ ما كان يطبعه») كانت مكسورةً بهذا
/// السطر.
///
/// والنصُّ الثابتُ يبقى كما هو: قيمتُه فارغةٌ فتُطبع تسميتُه وحدَها، وهي
/// نفسُه.
String elementText(String value, String? label) {
  final l = label?.trim() ?? '';
  if (value.isEmpty) return l;
  if (l.isEmpty) return value;
  final plainLabel = l.replaceAll('\u200e', '').replaceAll('\u200f', '');
  if (RegExp(r'\d+(?:\.\d+)?%').hasMatch(plainLabel)) {
    return '$l $value';
  }
  return '$l: $value';
}

List<PaintOp> planPage(
  PositionedPage page, {
  PaintDirection direction = PaintDirection.rtl,
  String? qrDisclaimer,
}) {
  final ops = <PaintOp>[];

  /// في RTL تُقاس السيناتُ من اليمين، فالإحداثيُّ من اليسار هو ما تبقّى.
  double left(double startMm, double widthMm) => direction == PaintDirection.rtl
      ? page.widthMm - startMm - widthMm
      : startMm;

  for (final el in page.elements) {
    // الفراغُ لا يُرسم ولا يُنشئ عمليّة — يحجز مكانَه في التخطيط وكفى.
    if (el.kind == ElementKind.spacer) continue;
    final text = el.kind == ElementKind.qrCode || el.kind == ElementKind.barcode
        ? el.text
        : elementText(el.text, el.labelAr);
    ops.add(
      PaintOp(
        id: el.id,
        kind: _kindOf(el.kind),
        leftMm: left(el.xMm, el.wMm),
        topMm: el.yMm,
        widthMm: el.wMm,
        heightMm: el.hMm,
        text: text,
        fitSingleLine: _needsSingleLineFit(el, text),
        subText: el.kind == ElementKind.qrCode ? qrDisclaimer ?? '' : '',
        fontSize: el.fontSize,
        bold: el.bold,
        align: el.align,
        colorHex: el.colorHex,
        boxStyle: el.boxStyle,
        strokeWidth: el.boxStyle.strokePt,
        lineDash: el.boxStyle.dash,
        band: el.band,
      ),
    );
  }

  for (var t = 0; t < page.tables.length; t++) {
    final table = page.tables[t];

    for (var i = 0; i < table.headerCells.length; i++) {
      final c = table.headerCells[i];
      ops.add(
        PaintOp(
          id: 'table${t}_h$i',
          kind: PaintKind.tableHeader,
          leftMm: left(c.xMm, c.wMm),
          topMm: table.yMm + c.topOffsetMm,
          widthMm: c.wMm,
          heightMm: c.cellHeightMm ?? table.headerHeightMm,
          text: c.text,
          subText: table.bilingualHeaders ? c.subText : '',
          // ⚠️ ولولاه أخذت العمليّةُ افتراضَ `PaintOp` (‏١٠) فلا يصل مقاسُ
          //    خطِّ الجدول المخزَّنُ الورقةَ أبداً — مقيسٌ: القالبُ يخزّن ١٢
          //    والبصمةُ الذهبيّةُ تقرأ ١٠.
          fontSize: table.headerFontSize,
          bold: true,
          align: _align(c.align),
          backgroundHex: table.headerBackgroundHex,
          colorHex: table.headerTextHex,
          paddingMm: table.cellPaddingMm,
          band: BandId.details,
        ),
      );
    }

    for (var r = 0; r < table.rows.length; r++) {
      final row = table.rows[r];
      for (var i = 0; i < row.cells.length; i++) {
        final c = row.cells[i];
        final numericLayout = _narrowNumericCellLayout(
          pageWidthMm: page.widthMm,
          cellWidthMm: (c.wMm - table.cellPaddingMm * 2).clamp(0.1, c.wMm),
          text: c.text,
          baseFontSize: table.cellFontSize,
        );
        ops.add(
          PaintOp(
            id: 'table${t}_r${row.sourceIndex}_c$i',
            kind: PaintKind.tableCell,
            leftMm: left(c.xMm, c.wMm),
            topMm: row.yMm + c.topOffsetMm,
            widthMm: c.wMm,
            heightMm: c.cellHeightMm ?? row.heightMm,
            text: numericLayout.$1,
            // نظيرُ الرأس: خطُّ الخليّة المخزَّنُ لم يكن يصل الورقةَ كذلك.
            fontSize: numericLayout.$2,
            align: _align(c.align),
            backgroundHex: row.sourceIndex.isOdd ? table.alternateRowHex : null,
            paddingMm: table.cellPaddingMm,
            band: BandId.details,
          ),
        );
      }
    }

    final tableLeft = left(table.xMm, table.wMm);
    final lineMm = (table.lineWidth / 72 * 25.4).clamp(0.05, 2.0);
    final bottom = table.yMm + table.totalHeightMm;
    final horizontalYs = <double>{};
    if (table.outerBorder) {
      horizontalYs.add(table.yMm);
      horizontalYs.add(bottom);
    }
    if (table.headerBottomRule && table.headerHeightMm > 0) {
      horizontalYs.add(table.yMm + table.headerHeightMm);
    }
    if (table.horizontalLines) {
      if (table.headerHeightMm > 0) {
        horizontalYs.add(table.yMm + table.headerHeightMm);
      }
      for (final row in table.rows) {
        horizontalYs.add(row.yMm + row.heightMm);
      }
    }
    for (final y in horizontalYs) {
      ops.add(
        PaintOp(
          id: 'table${t}_rule_h${horizontalYs.length}_${ops.length}',
          kind: PaintKind.tableRule,
          leftMm: tableLeft,
          topMm: y,
          widthMm: table.wMm,
          heightMm: lineMm,
          text: '',
          colorHex: table.lineColorHex,
          lineDash: table.lineDash,
        ),
      );
    }
    if (table.verticalLines || table.outerBorder) {
      final cells = table.headerCells.isNotEmpty
          ? table.headerCells
          : table.rows.isNotEmpty
          ? table.rows.first.cells
          : const <PositionedCell>[];
      final boundaries = <double>{};
      if (table.outerBorder) {
        boundaries.add(tableLeft);
        boundaries.add(tableLeft + table.wMm - lineMm);
      }
      if (table.verticalLines) {
        for (final cell in cells) {
          final x = left(cell.xMm, cell.wMm);
          boundaries.add(x);
          boundaries.add(x + cell.wMm - lineMm);
        }
      }
      for (final x in boundaries) {
        ops.add(
          PaintOp(
            id: 'table${t}_rule_v${ops.length}',
            kind: PaintKind.tableRule,
            leftMm: x,
            topMm: table.yMm,
            widthMm: lineMm,
            heightMm: table.totalHeightMm,
            text: '',
            colorHex: table.lineColorHex,
            lineDash: table.lineDash,
          ),
        );
      }
    }
  }

  return List.unmodifiable(ops);
}

/// Long narrow values are reduced, never below 7pt; only values that still
/// overflow at that floor receive a visible `...` truncation. Compact rows are
/// selected by a separate conservative 7pt fit check; larger amounts stack.
final _numericCellText = RegExp(r'^[0-9٠-٩۰-۹.,٬٫+\- ×]+$');
const _narrowPageWidthThresholdMm = 52.0;
const _numericGlyphWidthEm = 0.575;
const _minimumNumericFontSize = 7.0;

(String, double) _narrowNumericCellLayout({
  required double pageWidthMm,
  required double cellWidthMm,
  required String text,
  required double baseFontSize,
}) {
  final digitCount = text.runes
      .where(
        (r) =>
            (r >= 48 && r <= 57) ||
            (r >= 0x0660 && r <= 0x0669) ||
            (r >= 0x06f0 && r <= 0x06f9),
      )
      .length;
  if (pageWidthMm > _narrowPageWidthThresholdMm ||
      digitCount < 8 ||
      !_numericCellText.hasMatch(text)) {
    return (text, baseFontSize);
  }

  final fitSize =
      cellWidthMm * 2.8346 / (text.runes.length * _numericGlyphWidthEm);
  final fontSize = fitSize < baseFontSize
      ? fitSize.clamp(_minimumNumericFontSize, baseFontSize).toDouble()
      : baseFontSize;
  final capacity = (cellWidthMm * 2.8346 / (fontSize * _numericGlyphWidthEm))
      .floor();
  if (text.runes.length <= capacity) return (text, fontSize);

  // At the hard limit, preserving an unfit numeral would recreate overlap;
  // this explicit marker makes the exceptional truncation visible to operators.
  final chars = text.runes.map(String.fromCharCode).toList();
  final keep = (capacity - 3).clamp(0, chars.length).toInt();
  return ('${chars.take(keep).join()}...', fontSize);
}

TextAlignSpec _align(ColumnAlign a) {
  switch (a) {
    case ColumnAlign.start:
      return TextAlignSpec.start;
    case ColumnAlign.center:
      return TextAlignSpec.center;
    case ColumnAlign.end:
      return TextAlignSpec.end;
  }
}
