/// محرّكُ التخطيط — **مصدرُ الحقيقة الوحيدُ للمواضع**.
///
/// ── لماذا واحدٌ لا اثنان ───────────────────────────────────────────────────
/// كان في المشروع ثلاثةُ رُسّامٍ لكلٍّ منها حسابُ تخطيطٍ خاصّ: راسمُ الـPDF،
/// ونافذةُ المعاينة، ومعاينةُ محرّر الأقسام. ووجودُ `debugRenderItemsTable`
/// كمِقبضِ اختبارٍ دليلٌ مكتوبٌ على أنّهم اكتووا من «المعاينة ≠ الورق».
///
/// هذا المحرّكُ يُنتج [PositionedPage] — عناصرَ بمواضعَ **نهائيّةٍ مطلقةٍ على
/// الصفحة**. الراسمان يأخذانها كما هي ولا يحسبان شيئاً. فيستحيل أن تختلف
/// المعاينةُ عن الورق، لأنّ التخطيطَ حُسب مرّةً واحدة.
///
/// ── محورُ السينات ─────────────────────────────────────────────────────────
/// [PositionedElement.xMm] و[PositionedCell.xMm] تُقاس من **حافّة البداية**
/// (اليسارُ في LTR واليمينُ في RTL). المحرّكُ لا يعرف اتّجاهَ النصّ عمداً —
/// الراسمُ يعرفه، والقاعدةُ واحدةٌ للراسمَين فلا تفترقُ المعاينةُ عن الورق.
///
/// ── ولا يعرف pdf ولا Flutter ──────────────────────────────────────────────
/// مثلَ [TemplateDocument] تماماً — وهذا ما يجعله قابلاً للاختبار بلا واجهة.
library;

import '../../domain/printing/condition_evaluator.dart';
import '../../domain/printing/inline_print_tokens.dart';
import '../../domain/printing/template_document.dart';

/// خليّةٌ واحدةٌ في صفِّ جدولٍ — بموضعها النهائيِّ وعرضها.
class PositionedCell {
  final String columnKey;
  final double xMm;
  final double wMm;
  final ColumnAlign align;
  final String text;

  /// السطرُ الثاني في رأسٍ ثنائيِّ اللغة — فارغٌ في خلايا البيانات وفي
  /// الرؤوس أحاديّةِ اللغة.
  final String subText;

  /// إزاحةٌ عموديّةٌ داخل الصفّ للجدول الحراريّ ذي السطرين.
  final double topOffsetMm;
  final double? cellHeightMm;

  const PositionedCell({
    required this.columnKey,
    required this.xMm,
    required this.wMm,
    required this.align,
    required this.text,
    this.subText = '',
    this.topOffsetMm = 0,
    this.cellHeightMm,
  });
}

/// صفٌّ واحدٌ من الجدول بموضعه النهائيِّ على الصفحة.
class PositionedRow {
  /// فهرسُ الصفِّ في البيانات الأصليّة — يبقى ثابتاً عبر الصفحات، فترقيمُ
  /// «م» لا يعيد البدءَ من واحدٍ في الصفحة الثانية.
  final int sourceIndex;

  final double yMm;
  final double heightMm;
  final List<PositionedCell> cells;

  const PositionedRow({
    required this.sourceIndex,
    required this.yMm,
    required this.heightMm,
    required this.cells,
  });
}

/// شريحةُ جدولٍ على صفحةٍ واحدة.
class PositionedTable {
  final double xMm;
  final double yMm;
  final double wMm;

  /// خلايا رأس الجدول — فارغةٌ حين لا يُعاد الرأسُ على هذه الصفحة.
  final List<PositionedCell> headerCells;

  /// ارتفاعُ الرأس — صفرٌ حين لا رأسَ على هذه الصفحة.
  final double headerHeightMm;

  /// الثنائيّةُ **النافذة** لا المطلوبة — تُطفأ على الورق الضيّق مهما طلب
  /// القالب. الراسمُ يقرأ هذه لا [TableSpec.bilingualHeaders].
  final bool bilingualHeaders;

  /// حجمُ خطِّ الرأس وخطِّ الخليّة — بالنقاط.
  ///
  /// ⚠️ **ولولاهما لا يصل مقاسُ خطِّ الجدول الورقةَ إطلاقاً**: `paint_plan`
  /// كانت لا تمرّر `fontSize` لعمليّات الرأس والخلايا، فتأخذ افتراضَ
  /// `PaintOp` وهو **١٠** — أيّاً كان المخزَّنُ في `invoice_table_settings`.
  /// مقيسٌ على البصمة الذهبيّة: القالبُ يخزّن ١٢ والورقةُ تطبع ١٠.
  final double headerFontSize;
  final double cellFontSize;
  final bool outerBorder;
  final bool horizontalLines;
  final bool verticalLines;
  final double lineWidth;
  final String? lineColorHex;
  final String? headerBackgroundHex;
  final String? headerTextHex;
  final String? alternateRowHex;
  final bool headerBottomRule;
  final String lineDash;
  final double cellPaddingMm;

  final List<PositionedRow> rows;

  const PositionedTable({
    required this.xMm,
    required this.yMm,
    required this.wMm,
    required this.headerCells,
    required this.headerHeightMm,
    required this.bilingualHeaders,
    required this.headerFontSize,
    required this.cellFontSize,
    required this.rows,
    this.outerBorder = false,
    this.horizontalLines = false,
    this.verticalLines = false,
    this.lineWidth = 0.5,
    this.lineColorHex,
    this.headerBackgroundHex,
    this.headerTextHex,
    this.alternateRowHex,
    this.headerBottomRule = false,
    this.lineDash = 'solid',
    this.cellPaddingMm = 0,
  });

  /// الارتفاعُ الكلّيُّ الذي تشغله الشريحة.
  double get totalHeightMm =>
      headerHeightMm + rows.fold<double>(0, (s, r) => s + r.heightMm);
}

/// عنصرٌ بموضعٍ نهائيٍّ مطلقٍ على الصفحة.
class PositionedElement {
  final String id;
  final String contentKey;
  final BandId band;

  final double xMm;
  final double yMm;
  final double wMm;
  final double hMm;

  final String text;
  final String? labelAr;
  final String? labelEn;
  final double fontSize;
  final bool bold;
  final TextAlignSpec align;
  final String? colorHex;
  final ElementBoxStyle boxStyle;

  /// ما يُرسم: نصٌّ أم صورةٌ أم خطٌّ… — يحتاجه الراسمُ ليختار.
  final ElementKind kind;

  const PositionedElement({
    required this.id,
    required this.contentKey,
    required this.band,
    required this.xMm,
    required this.yMm,
    required this.wMm,
    required this.hMm,
    this.text = '',
    this.labelAr,
    this.labelEn,
    this.fontSize = 10,
    this.bold = false,
    this.align = TextAlignSpec.start,
    this.colorHex,
    this.boxStyle = const ElementBoxStyle(),
    this.kind = ElementKind.text,
  });
}

/// صفحةٌ واحدةٌ جاهزةٌ للرسم — لا حسابَ بعدها.
class PositionedPage {
  final int pageNumber;
  final int pageCount;
  final double widthMm;
  final double heightMm;
  final List<PositionedElement> elements;
  final List<PositionedTable> tables;

  const PositionedPage({
    required this.pageNumber,
    required this.pageCount,
    required this.widthMm,
    required this.heightMm,
    required this.elements,
    required this.tables,
  });
}

/// صفحةٌ قيدَ البناء — تُختم في [LayoutEngine.paginate].
class _PageDraft {
  final elements = <PositionedElement>[];
  final tables = <PositionedTable>[];
  double contentBottomMm = 0;
}

/// عتبةُ «الورق الضيّق» بالمليمتر — تحتها تُطفأ العناوينُ الثنائيّة.
///
/// تفصل الحراريَّ (٥٨مم ⇒ ٥٢ متاحة · ٨٠مم ⇒ ٧٤) عن A5 (١٤٨مم ⇒ ١٣٨).
const double narrowPaperMm = 100;
// Preserve enough width for either numeric field at the conservative 7pt check.
const double _compactQuantityPriceFraction = .64;
const double _compactFitGlyphWidthEm = .65;
const double _compactFitSafetyMm = .5;
const double _narrowNameGlyphWidthEm = .7;
// The 9mm name box supports two lines; leave room for an explicit ellipsis.
const int _narrowNameLineCount = 2;

typedef _NarrowCellGeometry = ({
  double startX,
  double contentWidth,
  double lineHeightMm,
  double nameHeightMm,
  int nameRuneLimit,
  bool compact,
});
typedef _NarrowCellContent = (String, String, ColumnAlign);
typedef _NarrowCellPlacement = ({
  double xMm,
  double widthMm,
  ColumnAlign align,
  double topOffsetMm,
  double heightMm,
});

/// ارتفاعُ رأسٍ ثنائيِّ اللغة — **مشتقٌّ من الخطّ لا من ارتفاع الصفّ**.
///
/// ── العطبُ الذي يمنعه ────────────────────────────────────────────────────
/// كان `rowHeightMm * 1.6` — أي ٩٫٦مم عند الافتراض ٦. وذلك أقصرُ من سطرين،
/// فحزمةُ `pdf` **تُسقط الطفلَ الفائض بلا رسالةٍ ولا استثناء**: الرأسُ يُرسم
/// عربيّاً وحدَه والإنجليزيُّ يختفي. ولذلك لم تحمل **أيُّ** بصمةٍ ذهبيّةٍ من
/// السبعٍ وعشرين عنواناً إنجليزيّاً قطُّ — الميزةُ لم تصل الورقةَ يوماً.
///
/// ── والمعاملُ مقيسٌ لا مقدَّر ─────────────────────────────────────────────
/// بمعايرةٍ على الراسم نفسِه (‏خطُّ ١٠ + سطرٌ ثانٍ بـ٠٫٨ منه): ١٠٫٥مم تُسقط
/// السطرَ و١١٫٠مم تُظهره. فالحاجةُ ‏١٨ نقطةً من الحرف تشغل ٣١٫٢ نقطةً من
/// الصندوق — نسبةُ ١٫٧٥ تشمل ارتفاعَ السطر وفسحةَ التوسيط.
///
/// و`rowHeightMm` يبقى حدّاً أدنى: قالبٌ بصفٍّ عريضٍ وخطٍّ صغيرٍ لا يضيق رأسُه.
double bilingualHeaderHeightMm(double headerFontSize, double rowHeightMm) {
  const ptToMm = 0.3528;
  const boxFactor = 1.75;
  final needed = (headerFontSize + headerFontSize * 0.8) * ptToMm * boxFactor;
  return needed > rowHeightMm ? needed : rowHeightMm;
}

/// يحوّل [TemplateDocument] + بيانات ⇒ صفحاتٍ بمواضعَ نهائيّة.
class LayoutEngine {
  const LayoutEngine._();

  /// [rows] صفوفُ الجدول منسَّقةً نصّاً — طولُ كلِّ صفٍّ يطابق
  /// [TableSpec.visibleColumns] بالترتيب. و[values] قيمُ العناصر بمفتاح
  /// [TemplateElement.contentKey].
  static List<PositionedPage> paginate({
    required TemplateDocument document,
    required List<List<String>> rows,
    Map<String, String> values = const {},
  }) {
    final paper = document.paper;
    final bands = document.orderedVisibleBands;

    // ── النطاقاتُ المثبَّتةُ على الصفحة ───────────────────────────────────
    // الرأسُ يعلو كلَّ صفحةٍ والتذييلُ يقعّرها. وهذا ما يجعل «رقمَ الصفحة»
    // ذا معنى. والورقُ المتّصلُ (الحراريّ) لا قاعَ له فتذييلُه يتدفّق.
    TemplateBand? pinnedHeader;
    TemplateBand? pinnedFooter;
    for (final b in bands) {
      if (!b.repeatEachPage) continue;
      if (b.id == BandId.header) pinnedHeader = b;
      if (b.id == BandId.footer && !paper.isContinuous) pinnedFooter = b;
    }

    final flowBands = bands
        .where((b) => b != pinnedHeader && b != pinnedFooter)
        .toList(growable: false);

    final flowTop = paper.margins.top + (pinnedHeader?.heightMm ?? 0);
    // الورقُ المتّصلُ بلا قاع — نستعمل حدّاً عالياً جدّاً فلا ينكسر أبداً.
    final flowBottom = paper.isContinuous
        ? double.infinity
        : paper.heightMm! -
              paper.margins.bottom -
              (pinnedFooter?.heightMm ?? 0);

    final startX = paper.margins.left;
    final contentWidth = paper.contentWidthMm;

    final drafts = <_PageDraft>[_PageDraft()];
    var cursorY = flowTop;

    void breakPage() {
      drafts.add(_PageDraft());
      cursorY = flowTop;
    }

    for (final band in flowBands) {
      if (band.growsWithData && document.table != null) {
        cursorY = _layoutDetails(
          band: band,
          table: document.table!,
          rows: rows,
          drafts: drafts,
          startX: startX,
          contentWidth: contentWidth,
          flowTop: flowTop,
          flowBottom: flowBottom,
          cursorY: cursorY,
          onBreak: breakPage,
        );
        continue;
      }

      // نطاقٌ عاديّ — لا يُقطع في منتصفه. لا يسع الصفحةَ ⇒ صفحةٌ جديدة.
      if (cursorY + band.heightMm > flowBottom &&
          drafts.last.contentBottomMm > flowTop) {
        breakPage();
      }
      drafts.last.elements.addAll(_placeBand(band, cursorY, startX, values));
      cursorY += band.heightMm;
      drafts.last.contentBottomMm = cursorY;
    }

    // ── الختم ─────────────────────────────────────────────────────────────
    final pageCount = drafts.length;
    final pages = <PositionedPage>[];

    for (var i = 0; i < pageCount; i++) {
      final draft = drafts[i];
      final elements = <PositionedElement>[];

      if (pinnedHeader != null) {
        elements.addAll(
          _placeBand(pinnedHeader, paper.margins.top, startX, values),
        );
      }
      elements.addAll(draft.elements);
      if (pinnedFooter != null) {
        final footerTop =
            paper.heightMm! - paper.margins.bottom - pinnedFooter.heightMm;
        elements.addAll(_placeBand(pinnedFooter, footerTop, startX, values));
      }

      pages.add(
        PositionedPage(
          pageNumber: i + 1,
          pageCount: pageCount,
          widthMm: paper.widthMm,
          heightMm:
              paper.heightMm ?? draft.contentBottomMm + paper.margins.bottom,
          elements: List.unmodifiable(
            elements.map(
              (el) => _resolvePageElement(el, {
                ...values,
                'page_number': '${i + 1}',
                'page_count': '$pageCount',
              }),
            ),
          ),
          tables: List.unmodifiable(draft.tables),
        ),
      );
    }

    return List.unmodifiable(pages);
  }

  static PositionedElement _resolvePageElement(
    PositionedElement el,
    Map<String, String> values,
  ) => PositionedElement(
    id: el.id,
    contentKey: el.contentKey,
    band: el.band,
    xMm: el.xMm,
    yMm: el.yMm,
    wMm: el.wMm,
    hMm: el.hMm,
    text: substitutePrintTokens(el.text, values),
    labelAr: el.labelAr == null
        ? null
        : substitutePrintTokens(el.labelAr!, values),
    labelEn: el.labelEn == null
        ? null
        : substitutePrintTokens(el.labelEn!, values),
    fontSize: el.fontSize,
    bold: el.bold,
    align: el.align,
    colorHex: el.colorHex,
    boxStyle: el.boxStyle,
    kind: el.kind,
  );

  /// **مسارُ الانبعاث الوحيد.** كلُّ عنصرٍ يخرج من هنا — فقاعدةُ الإظهار
  /// تُطبَّق مرّةً واحدةً ولا يوجد مسارٌ ثانٍ ينساها.
  static List<PositionedElement> _placeBand(
    TemplateBand band,
    double bandTop,
    double startX,
    Map<String, String> values,
  ) => [
    for (final el in band.elements)
      if (_shows(el, values))
        PositionedElement(
          id: el.id,
          contentKey: el.contentKey,
          band: band.id,
          xMm: startX + el.xMm,
          yMm: bandTop + el.yMm,
          wMm: el.wMm,
          hMm: el.hMm,
          text: {'page_number', 'page_count'}.contains(el.contentKey)
              ? '{${el.contentKey}}'
              : values[el.contentKey] ?? '',
          labelAr: el.labelAr,
          labelEn: el.labelEn,
          fontSize: el.fontSize,
          bold: el.bold,
          align: el.align,
          colorHex: el.colorHex,
          boxStyle: el.boxStyle,
          kind: el.kind,
        ),
  ];

  /// هل يُطبع هذا العنصر؟ ثلاثةُ حواجزَ بالترتيب.
  static bool _shows(TemplateElement el, Map<String, String> values) {
    // ١ · أطفأه المستخدمُ في المحرّر.
    if (!el.visible) return false;

    // ٢ · شرطُ الإظهار. والغموضُ يُظهِر — انظر `condition_evaluator`.
    if (!evaluateCondition(el.condition, values)) return false;

    // ٣ · التسميةُ المعلَّقة: حقلٌ بقيمةٍ فارغةٍ لا يُطبع ولو كانت له تسمية.
    //     «الكاشير:» بلا اسمٍ يجعل القارئَ يظنّ البيانَ ناقصاً لا الحقلَ
    //     غيرَ مفعَّل — وهو عطبٌ مرصودٌ على ورقٍ حقيقيّ (2026-08-11).
    //
    //     والنصُّ الثابتُ (`contentKey` فارغ) يُستثنى: هو نفسُه القيمة،
    //     وخلطُه بالحقلِ الفارغ يمحو تذييلَ كلِّ إيصال.
    //
    //     والعنصرُ **البنيويُّ** يُستثنى كذلك: فاصلٌ أو شعارٌ أو مربّعُ QR
    //     لا قيمةَ له أصلاً، فالقاعدةُ تُسقطه وهي تحرس شيئاً آخر. مقيسٌ:
    //     ١٤ عنصراً من ٣٠ تصل الورقةَ بدونه.
    if (el.structural) return true;
    if (el.contentKey.isEmpty ||
        {'page_number', 'page_count'}.contains(el.contentKey))
      return true;
    return (values[el.contentKey] ?? '').isNotEmpty;
  }

  /// يوزّع صفوفَ الجدول على الصفحات ويُرجع موضعَ المؤشِّر بعدَ آخر صفّ.
  ///
  /// ارتفاعُ النطاق المعلَنُ يعمل **حدّاً أدنى** لا مقاساً ثابتاً: جدولٌ
  /// أقصرُ منه لا يُصعِّد ما بعده فوقَ حدود التصميم، وأطولُ منه يدفعه.
  static double _layoutDetails({
    required TemplateBand band,
    required TableSpec table,
    required List<List<String>> rows,
    required List<_PageDraft> drafts,
    required double startX,
    required double contentWidth,
    required double flowTop,
    required double flowBottom,
    required double cursorY,
    required void Function() onBreak,
  }) {
    final columns = table.visibleColumns;
    final narrowItemRows =
        contentWidth <= 52 &&
        table.kind == TableKind.items &&
        columns.map((c) => c.key).toSet().difference(const {
          'name',
          'product',
          'quantity',
          'price',
          'total',
        }).isEmpty &&
        columns.any((c) => c.key == 'name' || c.key == 'product') &&
        columns.any((c) => c.key == 'quantity') &&
        columns.any((c) => c.key == 'price') &&
        columns.any((c) => c.key == 'total');
    final compactNarrowItems =
        narrowItemRows &&
        _fitsCompactNarrowRows(
          columns,
          rows,
          (contentWidth - table.cellPaddingMm * 4).clamp(1, contentWidth),
        );
    final widths = _columnWidths(columns, contentWidth);
    final paddedRowHeight = table.cellPaddingMm > 0
        ? (table.fontSize * 0.3528 * 1.6 + table.cellPaddingMm * 2).clamp(
            table.rowHeightMm,
            double.infinity,
          )
        : table.rowHeightMm;
    final narrowNameHeightMm = 9.0 + table.cellPaddingMm * 2;
    final narrowCellGeometry = (
      startX: startX,
      contentWidth: contentWidth,
      lineHeightMm: paddedRowHeight,
      nameHeightMm: narrowNameHeightMm,
      nameRuneLimit: _narrowNameRuneLimit(
        (contentWidth - table.cellPaddingMm * 2).clamp(1, contentWidth),
        table.fontSize,
      ),
      compact: compactNarrowItems,
    );
    final rowHeight = narrowItemRows
        ? narrowNameHeightMm + paddedRowHeight * (compactNarrowItems ? 1 : 2)
        : paddedRowHeight;
    final bilingual = table.bilingualHeaders && contentWidth >= narrowPaperMm;
    final baseHeaderHeight = bilingual
        ? bilingualHeaderHeightMm(table.headerFontSize, table.rowHeightMm)
        : table.rowHeightMm;
    final paddedHeaderHeight = table.cellPaddingMm > 0
        ? (baseHeaderHeight + table.cellPaddingMm * 2).clamp(
            table.headerRowHeightMm ?? 0.0,
            double.infinity,
          )
        : table.headerRowHeightMm ?? baseHeaderHeight;
    final headerHeight = narrowItemRows
        ? paddedRowHeight * (compactNarrowItems ? 2 : 3)
        : paddedHeaderHeight;

    final detailsTop = cursorY;
    var y = cursorY;
    var index = 0;
    var isFirstSlice = true;

    while (index < rows.length || isFirstSlice) {
      // رأسُ الجدول: على الشريحة الأولى دائماً، وعلى ما بعدها بـrepeatHeader.
      final wantsHeader = isFirstSlice || table.repeatHeader;
      final headerOnThisSlice = wantsHeader ? headerHeight : 0.0;

      // لا يسع الرأسَ وصفّاً واحداً على الأقلّ ⇒ صفحةٌ جديدة.
      final needed = headerOnThisSlice + rowHeight;
      if (index < rows.length && y + needed > flowBottom && y > flowTop) {
        onBreak();
        y = flowTop;
        continue;
      }

      final sliceTop = y;
      final headerCells = wantsHeader
          ? narrowItemRows
                ? _narrowItemCells(
                    columns,
                    [for (final c in columns) c.labelAr],
                    (
                      startX: narrowCellGeometry.startX,
                      contentWidth: narrowCellGeometry.contentWidth,
                      lineHeightMm: narrowCellGeometry.lineHeightMm,
                      nameHeightMm: paddedRowHeight,
                      nameRuneLimit: narrowCellGeometry.nameRuneLimit,
                      compact: compactNarrowItems,
                    ),
                  )
                : _cells(
                    columns,
                    widths,
                    startX,
                    [for (final c in columns) c.labelAr],
                    subTexts: bilingual
                        ? [for (final c in columns) c.labelEn]
                        : null,
                  )
          : const <PositionedCell>[];
      y += headerOnThisSlice;

      final sliceRows = <PositionedRow>[];
      while (index < rows.length) {
        if (y + rowHeight > flowBottom) break;
        sliceRows.add(
          PositionedRow(
            sourceIndex: index,
            yMm: y,
            heightMm: rowHeight,
            cells: narrowItemRows
                ? _narrowItemCells(columns, rows[index], narrowCellGeometry)
                : _cells(columns, widths, startX, rows[index]),
          ),
        );
        y += rowHeight;
        index++;
      }

      drafts.last.tables.add(
        PositionedTable(
          xMm: startX,
          yMm: sliceTop,
          wMm: contentWidth,
          headerCells: headerCells,
          headerHeightMm: headerOnThisSlice,
          bilingualHeaders: bilingual,
          headerFontSize: table.headerFontSize,
          cellFontSize: table.fontSize,
          rows: List.unmodifiable(sliceRows),
          outerBorder: table.outerBorder,
          horizontalLines: table.horizontalLines,
          verticalLines: table.verticalLines,
          lineWidth: table.lineWidth,
          lineColorHex: table.lineColorHex,
          headerBackgroundHex: table.headerBackgroundHex,
          cellPaddingMm: table.cellPaddingMm,
          headerTextHex: table.headerTextHex,
          alternateRowHex: table.alternateRowHex,
          headerBottomRule: table.headerBottomRule,
          lineDash: table.lineDash,
        ),
      );
      drafts.last.contentBottomMm = y;

      isFirstSlice = false;
      if (index >= rows.length) break;

      // لم يُستهلك صفٌّ واحدٌ في هذه الجولة ⇒ الصفحةُ ضيّقةٌ عن الصفّ أصلاً.
      // نكسر لتفادي دورةٍ لا تنتهي.
      if (sliceRows.isEmpty) {
        onBreak();
        y = flowTop;
      }
    }

    // الحدُّ الأدنى المعلَن — يُطبَّق على الشريحة الأخيرة وحدَها.
    final minBottom = detailsTop + band.heightMm;
    final bottom = drafts.length == 1 && y < minBottom ? minBottom : y;
    // Do not add per-receipt padding here: narrow rows already include their
    // name and numeric lines, so the following totals band starts after them.
    drafts.last.contentBottomMm = bottom;
    return bottom;
  }

  /// أنصبةُ الأعمدة من العرض المتاح — نسبيّةٌ بـ`flex` لا مليمترات، فالجدولُ
  /// يعيد توزيعَ نفسه حين يتغيّر عرضُ الورق.
  static List<double> _columnWidths(
    List<TableColumn> columns,
    double contentWidth,
  ) {
    final totalFlex = columns.fold<double>(0, (s, c) => s + c.flex);
    if (totalFlex <= 0) {
      final even = columns.isEmpty ? 0.0 : contentWidth / columns.length;
      return List.filled(columns.length, even);
    }
    return [for (final c in columns) contentWidth * (c.flex / totalFlex)];
  }

  /// Use the shorter row form only when each value fits at the 7pt floor.
  static bool _fitsCompactNarrowRows(
    List<TableColumn> columns,
    List<List<String>> rows,
    double contentWidth,
  ) {
    final indexByKey = {
      for (var i = 0; i < columns.length; i++) columns[i].key: i,
    };
    return rows.every(
      (row) => _fitsCompactNarrowRow(row, indexByKey, contentWidth),
    );
  }

  static bool _fitsCompactNarrowRow(
    List<String> row,
    Map<String, int> indexByKey,
    double contentWidth,
  ) {
    final quantity = row[indexByKey['quantity']!];
    final price = row[indexByKey['price']!];
    final total = row[indexByKey['total']!];
    final priceWidth = contentWidth * _compactQuantityPriceFraction;
    final totalWidth = contentWidth - priceWidth;
    return _integerDigitCount(price) <= 7 &&
        _integerDigitCount(total) <= 7 &&
        _fitsAtMinimumFont('$quantity × $price', priceWidth) &&
        _fitsAtMinimumFont(total, totalWidth);
  }

  static int _integerDigitCount(String value) {
    final integerPart = value.split(RegExp(r'[.٫]')).first;
    return integerPart.runes.where(_isDigit).length;
  }

  static bool _isDigit(int rune) =>
      (rune >= 48 && rune <= 57) ||
      (rune >= 0x0660 && rune <= 0x0669) ||
      (rune >= 0x06f0 && rune <= 0x06f9);

  static bool _fitsAtMinimumFont(String text, double widthMm) =>
      text.runes.length * _compactFitGlyphWidthEm * 7 / 2.8346 +
          _compactFitSafetyMm <=
      widthMm;

  static int _narrowNameRuneLimit(double widthMm, double fontSize) =>
      (widthMm *
              2.8346 /
              (fontSize * _narrowNameGlyphWidthEm) *
              _narrowNameLineCount)
          .floor();

  static String _truncateNarrowName(String text, int runeLimit) {
    final codePoints = text.runes.toList();
    if (codePoints.length <= runeLimit) return text;
    final visibleCount = (runeLimit - 3).clamp(0, codePoints.length).toInt();
    return '${String.fromCharCodes(codePoints.take(visibleCount))}...';
  }

  /// Narrow rows put each numeric expression on their selected full-width or
  /// split line form.
  static List<PositionedCell> _narrowItemCells(
    List<TableColumn> columns,
    List<String> texts,
    _NarrowCellGeometry geometry,
  ) {
    final contents = _narrowCellContents(
      columns,
      texts,
      geometry.nameRuneLimit,
    );
    return List.unmodifiable([
      for (final entry in contents.indexed)
        _positionedNarrowCell(entry.$2, geometry, entry.$1),
    ]);
  }

  static List<_NarrowCellContent> _narrowCellContents(
    List<TableColumn> columns,
    List<String> texts,
    int nameRuneLimit,
  ) {
    final columnsByKey = {for (final column in columns) column.key: column};
    final valuesByKey = {
      for (var i = 0; i < columns.length; i++)
        columns[i].key: i < texts.length ? texts[i] : '',
    };
    return _narrowCellContentsByKey(columnsByKey, valuesByKey, nameRuneLimit);
  }

  static List<_NarrowCellContent> _narrowCellContentsByKey(
    Map<String, TableColumn> columns,
    Map<String, String> values,
    int nameRuneLimit,
  ) {
    final name = columns['name'] ?? columns['product']!;
    final quantity = columns['quantity']!;
    final price = columns['price']!;
    final total = columns['total']!;
    final nameText = values[name.key] ?? name.labelAr;
    return [
      (name.key, _truncateNarrowName(nameText, nameRuneLimit), name.align),
      (
        'quantity_price',
        '${values[quantity.key]} × ${values[price.key]}',
        ColumnAlign.center,
      ),
      // In RTL, end alignment places the numeric total on the left edge.
      ('total', values['total'] ?? total.labelAr, ColumnAlign.end),
    ];
  }

  static PositionedCell _positionedNarrowCell(
    _NarrowCellContent content,
    _NarrowCellGeometry geometry,
    int line,
  ) {
    final placement = _narrowCellPlacement(geometry, line, content.$3);
    return PositionedCell(
      columnKey: content.$1,
      xMm: placement.xMm,
      wMm: placement.widthMm,
      align: placement.align,
      text: content.$2,
      topOffsetMm: placement.topOffsetMm,
      cellHeightMm: placement.heightMm,
    );
  }

  static _NarrowCellPlacement _narrowCellPlacement(
    _NarrowCellGeometry geometry,
    int line,
    ColumnAlign align,
  ) {
    final isName = line == 0;
    final compactPrice = geometry.compact && line == 1;
    final compactTotal = geometry.compact && line == 2;
    return (
      xMm:
          geometry.startX +
          (compactTotal
              ? geometry.contentWidth * _compactQuantityPriceFraction
              : 0),
      widthMm:
          geometry.contentWidth *
          (compactPrice
              ? _compactQuantityPriceFraction
              : compactTotal
              ? 1 - _compactQuantityPriceFraction
              : 1),
      align: compactPrice
          ? ColumnAlign.start
          : compactTotal
          ? ColumnAlign.end
          : align,
      topOffsetMm: isName
          ? 0
          : geometry.nameHeightMm +
                (line == 2 && !geometry.compact ? geometry.lineHeightMm : 0),
      heightMm: isName ? geometry.nameHeightMm : geometry.lineHeightMm,
    );
  }

  static List<PositionedCell> _cells(
    List<TableColumn> columns,
    List<double> widths,
    double startX,
    List<String> texts, {
    List<String>? subTexts,
  }) {
    final cells = <PositionedCell>[];
    var x = startX;
    for (var i = 0; i < columns.length; i++) {
      cells.add(
        PositionedCell(
          columnKey: columns[i].key,
          xMm: x,
          wMm: widths[i],
          align: columns[i].align,
          text: i < texts.length ? texts[i] : '',
          subText: (subTexts != null && i < subTexts.length) ? subTexts[i] : '',
        ),
      );
      x += widths[i];
    }
    return List.unmodifiable(cells);
  }
}
