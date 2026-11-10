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

import 'dart:math' as math;

import '../../domain/printing/condition_evaluator.dart';
import '../../domain/printing/inline_print_tokens.dart';
import '../../domain/printing/template_document.dart';
import '../../domain/printing/template_theme_resolver.dart';
import 'layout_collapse.dart';
import 'layout_narrow_rows.dart';
import 'layout_row_metrics.dart';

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

/// A thermal roll grows with its content — there is NO row cap. This is only
/// the safety length of one PDF page: PDF viewers and print drivers reject
/// pages beyond 14400 pt (5080 mm), so a roll longer than this continues on
/// the next page (table header repeated, rows never dropped). A typical
/// receipt is a few hundred mm; 5000 mm holds ~800 plain 80 mm rows.
const double kMaxContinuousPageMm = 5000;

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

    /// أطولُ صفحةٍ يُسمح للفّةٍ متّصلةٍ بها. الافتراضُ [kMaxContinuousPageMm]؛
    /// وحين تكون الوجهةُ ورقةً ثابتةً (A4/A5/PDF) يمرّر المنادي ارتفاعَ الورقة
    /// المطبوعةَ فتنكسر اللفّةُ على حدود الصفوف إلى ورقاتٍ كاملة بدل أن
    /// تُقصّ عند حافّة الورقة الأولى. لا أثرَ له على الورق المقسَّم أصلاً.
    double maxContinuousPageMm = kMaxContinuousPageMm,
  }) {
    // أدوارُ الثيم تُحلّ هنا مرّةً — كلُّ مساراتِ الرسم والمعاينة تمرّ بهذا.
    document = document.resolveTheme();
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

    final flowTop =
        paper.margins.top +
        (pinnedHeader == null
            ? 0
            : _flowHeightMm(pinnedHeader, values, paper.isContinuous));
    // الورقُ المتّصلُ بلا قاع — نستعمل حدّاً عالياً جدّاً فلا ينكسر أبداً.
    final flowBottom = paper.isContinuous
        ? maxContinuousPageMm - paper.margins.bottom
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

    // ── ذيلُ المستند على ورقةٍ مقطوعة ─────────────────────────────────────
    // لفّةٌ تُقسَّم بارتفاع ورقة: المجاميعُ والدفعُ والتذييلُ **تبقى معاً على
    // آخر ورقة**، فلا تنتهي المجاميعُ على ورقةٍ ويقع التذييلُ وحدَه على التالية.
    // ولا يسري على اللفّة العاديّة (لا قاعَ فلا ورقةَ ثانية).
    final keepTrailerTogether =
        paper.isContinuous && maxContinuousPageMm < kMaxContinuousPageMm;
    var trailerChecked = false;
    final detailsAt = flowBands.indexWhere(
      (b) => b.growsWithData && document.table != null,
    );

    for (var bandIndex = 0; bandIndex < flowBands.length; bandIndex++) {
      final band = flowBands[bandIndex];
      if (keepTrailerTogether &&
          !trailerChecked &&
          detailsAt >= 0 &&
          bandIndex > detailsAt) {
        trailerChecked = true;
        final trailer = flowBands
            .skip(bandIndex)
            .fold<double>(
              0,
              (s, b) => s + _flowHeightMm(b, values, paper.isContinuous),
            );
        if (cursorY + trailer > flowBottom &&
            trailer <= flowBottom - flowTop &&
            drafts.last.contentBottomMm > flowTop) {
          breakPage();
        }
      }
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
      final bandHeight = _flowHeightMm(band, values, paper.isContinuous);
      if (cursorY + bandHeight > flowBottom &&
          drafts.last.contentBottomMm > flowTop) {
        breakPage();
      }
      drafts.last.elements.addAll(_placeBand(band, cursorY, startX, values));
      cursorY += bandHeight;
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
  ) {
    final collapse = planBandCollapse(band, (el) => _shows(el, values));
    return [
      for (final el in band.elements)
        if (_shows(el, values) && !collapse.hides(el.id))
          _positioned(el, band, bandTop, startX, values, collapse),
    ];
  }

  /// Height a flow band takes. Hidden rows of a collapsible stack shrink it on
  /// continuous (thermal) paper; paged paper keeps the designed height as a
  /// minimum so the layout of A4/A5 stays stable — except for the stacks that
  /// declared hideWhenEmpty (an empty customer card gives its space back).
  static double _flowHeightMm(
    TemplateBand band,
    Map<String, String> values,
    bool continuous,
  ) {
    final plan = planBandCollapse(band, (el) => _shows(el, values));
    final shrink = continuous ? plan.shrinkMm : plan.pagedShrinkMm;
    if (shrink <= 0) return band.heightMm;
    return shrink >= band.heightMm ? 0 : band.heightMm - shrink;
  }

  static PositionedElement _positioned(
    TemplateElement el,
    TemplateBand band,
    double bandTop,
    double startX,
    Map<String, String> values,
    BandCollapse collapse,
  ) => PositionedElement(
    id: el.id,
    contentKey: el.contentKey,
    band: band.id,
    xMm: startX + el.xMm,
    yMm: bandTop + el.yMm - collapse.shiftOf(el.id),
    wMm: el.wMm,
    hMm: el.hMm - collapse.frameShrinkOf(el.id),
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
  );

  /// هل يُطبع هذا العنصر؟ ثلاثةُ حواجزَ بالترتيب.
  static bool _shows(TemplateElement el, Map<String, String> values) {
    // ١ · أطفأه المستخدمُ في المحرّر.
    if (!el.visible) return false;

    // ٢ · شرطُ الإظهار. والغموضُ يُظهِر — انظر `condition_evaluator`.
    if (!evaluateCondition(el.condition, values)) return false;

    // ٢ مكرّر · `hideWhenZero` (اختياريّ): قيمةٌ فارغةٌ أو صفرٌ لا تُطبع.
    if (el.boxStyle.hideWhenZero &&
        !el.structural &&
        el.contentKey.isNotEmpty &&
        isEmptyOrZeroValue(values[el.contentKey])) {
      return false;
    }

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
        (contentWidth <= 52 || table.itemLayout == kItemLayoutStacked) &&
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
        fitsCompactNarrowRows(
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
      nameRuneLimit: narrowNameRuneLimit(
        (contentWidth - table.cellPaddingMm * 2).clamp(1, contentWidth),
        table.fontSize,
      ),
      compact: compactNarrowItems,
    );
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

    // Per-row geometry/height. Without `autoRowHeight` every row is the same
    // fixed height (identical to the former single `rowHeight`).
    final narrowGeometries = narrowItemRows
        ? [
            for (final row in rows)
              _rowNarrowGeometry(
                narrowCellGeometry,
                table,
                row,
                columns,
                narrowNameHeightMm,
              ),
          ]
        : const <NarrowCellGeometry>[];
    final maxRowHeight = flowBottom.isFinite
        ? flowBottom - flowTop - headerHeight
        : double.infinity;
    final rowHeights = [
      for (var i = 0; i < rows.length; i++)
        math.min(
          narrowItemRows
              ? narrowGeometries[i].nameHeightMm +
                    paddedRowHeight * (compactNarrowItems ? 1 : 2)
              : table.autoRowHeight
              ? autoRowHeightMm(
                  texts: rows[i],
                  widthsMm: widths,
                  fontSizePt: table.fontSize,
                  paddingMm: table.cellPaddingMm,
                  minHeightMm: paddedRowHeight,
                )
              : paddedRowHeight,
          // A row taller than a whole page would never fit: cap it so paging
          // always makes progress and no row is lost.
          maxRowHeight,
        ),
    ];

    final detailsTop = cursorY;
    var y = cursorY;
    var index = 0;
    var isFirstSlice = true;

    while (index < rows.length || isFirstSlice) {
      // رأسُ الجدول: على الشريحة الأولى دائماً، وعلى ما بعدها بـrepeatHeader.
      final wantsHeader = isFirstSlice || table.repeatHeader;
      final headerOnThisSlice = wantsHeader ? headerHeight : 0.0;

      // لا يسع الرأسَ وصفّاً واحداً على الأقلّ ⇒ صفحةٌ جديدة.
      final needed =
          headerOnThisSlice + (index < rows.length ? rowHeights[index] : 0);
      if (index < rows.length && y + needed > flowBottom && y > flowTop) {
        onBreak();
        y = flowTop;
        continue;
      }

      final sliceTop = y;
      final headerCells = wantsHeader
          ? narrowItemRows
                ? narrowItemCells(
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
                    alignment: table.centerHeaders ? ColumnAlign.center : null,
                  )
          : const <PositionedCell>[];
      y += headerOnThisSlice;

      final sliceRows = <PositionedRow>[];
      while (index < rows.length) {
        if (y + rowHeights[index] > flowBottom) break;
        sliceRows.add(
          PositionedRow(
            sourceIndex: index,
            yMm: y,
            heightMm: rowHeights[index],
            cells: narrowItemRows
                ? narrowItemCells(columns, rows[index], narrowGeometries[index])
                : _cells(columns, widths, startX, rows[index]),
          ),
        );
        y += rowHeights[index];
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
    final bottom = !band.autoHeight && drafts.length == 1 && y < minBottom
        ? minBottom
        : y;
    // Do not add per-receipt padding here: narrow rows already include their
    // name and numeric lines, so the following totals band starts after them.
    drafts.last.contentBottomMm = bottom;
    return bottom;
  }

  /// Stacked/narrow rows: with `autoRowHeight` the name box grows to hold the
  /// whole (wrapped) name and nothing is truncated; otherwise the shared
  /// geometry (fixed 2-line box, `...` after the rune limit) is used as before.
  static NarrowCellGeometry _rowNarrowGeometry(
    NarrowCellGeometry base,
    TableSpec table,
    List<String> row,
    List<TableColumn> columns,
    double baseNameHeightMm,
  ) {
    if (!table.autoRowHeight) return base;
    final nameAt = columns.indexWhere(
      (c) => c.key == 'name' || c.key == 'product',
    );
    return (
      startX: base.startX,
      contentWidth: base.contentWidth,
      lineHeightMm: base.lineHeightMm,
      nameHeightMm: wrappedTextHeightMm(
        text: nameAt >= 0 && nameAt < row.length ? row[nameAt] : '',
        widthMm: base.contentWidth,
        fontSizePt: table.fontSize,
        paddingMm: table.cellPaddingMm,
        minHeightMm: baseNameHeightMm,
      ),
      nameRuneLimit: kNoRuneLimit,
      compact: base.compact,
    );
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

  static List<PositionedCell> _cells(
    List<TableColumn> columns,
    List<double> widths,
    double startX,
    List<String> texts, {
    List<String>? subTexts,
    ColumnAlign? alignment,
  }) {
    final cells = <PositionedCell>[];
    var x = startX;
    for (var i = 0; i < columns.length; i++) {
      cells.add(
        PositionedCell(
          columnKey: columns[i].key,
          xMm: x,
          wMm: widths[i],
          align: alignment ?? columns[i].align,
          text: i < texts.length ? texts[i] : '',
          subText: (subTexts != null && i < subTexts.length) ? subTexts[i] : '',
        ),
      );
      x += widths[i];
    }
    return List.unmodifiable(cells);
  }
}
