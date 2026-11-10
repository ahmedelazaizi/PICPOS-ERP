// جزءٌ من layout_engine.dart — نماذجُ المخرَج: خليّةٌ · صفٌّ · جدولٌ · عنصرٌ · صفحة (نقلٌ حرفيّ).
part of 'layout_engine.dart';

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
