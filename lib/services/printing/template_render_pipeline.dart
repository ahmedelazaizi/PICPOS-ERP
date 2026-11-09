// وصلُ الراسم بالمحرّك — صفُّ القالب في القاعدة ⇐ بايتاتُ الـPDF.
//
// ── الحلقةُ التي كانت مفقودة ─────────────────────────────────────────────
// المحرّكُ كاملٌ ومشحونٌ منذ تسعةِ كوميتات: `TemplateMapper` و`LayoutEngine`
// و`planPage` و`PdfPainter`، ومعها الأعمدةُ في المخطَّط (`layout_version` ·
// `band_id` · `x_mm`…`h_mm` · `table_kind` · `columns_json`). لكنّ **لا سطرَ
// في `lib/` كان يقرأ أيّاً من هذه الأعمدة** — مقيسٌ بالبحث: مطابقاتُها كلُّها
// في تعريف الجداول وملفّ الهجرة وحدَهما.
//
// فالمحرّكُ كان جزيرةً: مُختبَراً بثمانيةِ اختباراتِ منعِ انتكاسٍ، ولا يصل
// ورقةً واحدة. وهذا الملفُّ هو الجسر.
//
// ── والبوّابةُ تحفظ القديم ────────────────────────────────────────────────
// `layout_version == 1` ⇒ المسارُ التدفّقيُّ القديم كما هو بحرفه. و`== 2` ⇒
// هذا. وكلُّ قالبٍ في المستودع اليومَ عند ١، فالملفّاتُ الذهبيّةُ السبعةُ
// والعشرون هي البرهانُ على أنّ شيئاً لم يتحرّك.
//
// ── ولماذا مساران داخلَ v2 ──────────────────────────────────────────────
// القالبُ المهاجَرُ يحمل `band_id` وإحداثيّاتٍ بالمليمتر، فيُبنى منها مباشرةً
// — وهذا وحدَه ما يجعل سحبَ عنصرٍ في المصمّم يصل الورقةَ. والقالبُ المرقَّى
// إلى ٢ قبل أن يكتب المحرّرُ إحداثيّاته يُشتقّ بالمُخطِّط من التدفّق، فلا
// يخرج فارغاً. والهجرةُ كسولةٌ عند أوّل فتحٍ في المحرّر — لا دفعةً واحدةً على
// ورقِ عميل.

import 'dart:convert';

import '../../domain/printing/inline_print_tokens.dart';
import 'dart:typed_data';

import '../../data/database/database.dart';
import '../../domain/entities/shift_closing_snapshot.dart';
import '../../domain/printing/party_statement_snapshot.dart';
import '../../domain/models/receipt_qr_decision.dart';
import '../../domain/printing/print_values.dart';
import '../../domain/printing/template_document.dart';
import '../../domain/printing/template_mapper.dart';
import 'layout_engine.dart';
import 'paint_plan.dart';
import 'pdf_painter.dart';

/// نسخةُ التخطيط التي يخدمها هذا المسار.
const int kBandLayoutVersion = 2;

class TemplateRenderPipeline {
  const TemplateRenderPipeline._();

  /// يرسم المستندَ بالمحرّك الجديد ويُرجع البايتات.
  ///
  /// [orderedElements] مرتَّبةٌ ومنقّاةٌ سلفاً بنفس ما يفعله المسارُ القديم
  /// (`orderElementsForPrint`) — كي لا يفترق الترتيبُ بين النسختين لسببٍ لا
  /// علاقةَ له بالتخطيط.
  static Future<Uint8List> render({
    required InvoiceTemplate template,
    required List<InvoiceTemplateElement> orderedElements,
    required InvoiceTableSetting? tableSettings,
    required PrintPayload payload,
    required List<Map<String, dynamic>> items,
    PaintDirection direction = PaintDirection.rtl,
    Uint8List? logoBytes,
    ReceiptQr? receiptQr,

    /// لقطةُ كشف الحساب حين يكون المطبوعُ كشفاً — تُسأل قبل مُحلِّل الفاتورة.
    PartyStatementSnapshot? statement,

    /// لقطةُ إغلاق الوردية — تُسأل قبل مُحلِّل الفاتورة مثل مسار v1.
    ShiftClosingSnapshot? shift,
  }) async {
    final document = buildDocument(
      template: template,
      orderedElements: orderedElements,
      tableSettings: tableSettings,
    );

    final pages = LayoutEngine.paginate(
      document: document,
      rows: buildRows(items, document.table, payload.decimals),
      values: buildValues(
        document,
        payload,
        statement: statement,
        shift: shift,
        receiptQr: receiptQr,
      ),
    );

    return PdfPainter.paint(
      pages: pages,
      direction: direction,
      logoBytes: logoBytes,
      qrDisclaimer: receiptQr?.kind == ReceiptQrKind.nonFiscal
          ? receiptQr?.disclaimer
          : null,
    );
  }

  // ═════════════════════════════════════════════════════════════════════════
  // المستند
  // ═════════════════════════════════════════════════════════════════════════

  static TemplateDocument buildDocument({
    required InvoiceTemplate template,
    required List<InvoiceTemplateElement> orderedElements,
    required InvoiceTableSetting? tableSettings,
  }) {
    final paper = buildPaper(template);
    final table = buildTable(tableSettings, paper);
    final visible = orderedElements.where((e) => e.isVisible).toList();

    if (visible.isNotEmpty && visible.every(_isPositioned)) {
      return _fromBands(
        paper,
        visible,
        table,
        parseBandHeights(template.bandHeights),
      );
    }

    // لا إحداثيّاتٍ بعد ⇒ يُشتقّ من التدفّق. مستندٌ مشتقٌّ خيرٌ من ورقةٍ
    // فارغة، والمحرّرُ يكتب الإحداثيّاتِ عند أوّل فتح.
    return TemplateMapper.fromLegacy(
      paper: paper,
      elements: [for (final e in visible) _legacyOf(e)],
      table: table,
    );
  }

  static bool _isPositioned(InvoiceTemplateElement e) =>
      e.bandId != null &&
      e.xMm != null &&
      e.yMm != null &&
      e.wMm != null &&
      e.hMm != null;

  /// ارتفاعاتُ النطاقات المخزَّنةُ — `{"header":34,…}` بالمليمتر.
  ///
  /// خريطةٌ فارغةٌ تعني «اشتقّ»، وهو حالُ كلِّ قالبٍ سابقٍ للنسخة ١٧٠.
  /// و**لا ترمي على JSON تالف**: قالبٌ بعمودٍ مشوّهٍ يجب أن يُرسم مشتقّاً
  /// لا أن يُسقط الشاشةَ ومعها عملُ المستخدم.
  static Map<BandId, double> parseBandHeights(String? json) {
    if (json == null || json.trim().isEmpty) return const {};
    try {
      final raw = jsonDecode(json);
      if (raw is! Map) return const {};
      final out = <BandId, double>{};
      for (final id in BandId.values) {
        final v = raw[id.name];
        if (v is num && v > 0) out[id] = v.toDouble();
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  static TemplateDocument _fromBands(
    PaperSpec paper,
    List<InvoiceTemplateElement> elements,
    TableSpec? table,
    Map<BandId, double> storedHeights,
  ) {
    final buckets = <BandId, List<InvoiceTemplateElement>>{
      for (final id in BandId.values) id: <InvoiceTemplateElement>[],
    };
    for (final e in elements) {
      buckets[_bandOf(e.bandId!)]!.add(e);
    }

    final bands = <TemplateBand>[];
    for (final id in BandId.values) {
      final own = buckets[id]!;
      // ارتفاعُ النطاق = أبعدُ قاعِ عنصرٍ فيه. صفرٌ لنطاقٍ فارغ — يبقى
      // موجوداً كي يجد المحرّرُ مكانَ الإفلات.
      // الارتفاعُ المخزَّنُ يسبق — وهو ما يجعل زرَّي `+`/`−` في لوحة
      // «ارتفاع النطاق» يستقرّان. وغيابُه يعني «اشتقّ»: أبعدُ قاعِ عنصرٍ فيه،
      // وصفرٌ لنطاقٍ فارغ — يبقى موجوداً كي يجد المحرّرُ مكانَ الإفلات.
      var height = storedHeights[id];
      if (height == null) {
        height = 0.0;
        for (final e in own) {
          final bottom = e.yMm! + e.hMm!;
          if (bottom > height!) height = bottom;
        }
      }
      // ⚠️ و`details` يحجز كتلةَ جدوله **حتى لو صُغِّر يدويّاً**: الجدولُ ليس
      //    عنصراً، فبلا هذا الحدِّ يبقى النطاقُ صفراً ويُرسم الجدولُ خارجَ
      //    الورقة كلِّها. والحدُّ بعد المخزَّن لا قبلَه — وإلّا استطاع المستخدمُ
      //    أن يحفظ ارتفاعاً يدهس جدولَه.
      if (id.isDetails && table != null && table.designHeightMm > height!) {
        height = table.designHeightMm;
      }
      bands.add(
        TemplateBand(
          id: id,
          heightMm: height!,
          repeatEachPage: id.repeatsByDefault,
          growsWithData: id.isDetails,
          elements: [
            for (final e in own)
              TemplateElement(
                id: 'el_${e.id}',
                contentKey: contentKeyOf(e),
                xMm: e.xMm!,
                yMm: e.yMm!,
                wMm: e.wMm!,
                hMm: e.hMm!,
                labelAr: _labelOf(e),
                labelEn: e.labelEn,
                fontSize: e.fontSize,
                bold: e.isBold,
                visible: e.isVisible,
                align: _alignOf(e.textAlign),
                colorHex: e.fontColor,
                boxStyle: ElementBoxStyle.fromStorage(
                  extraStyles: e.extraStyles,
                  fillHex: e.backgroundColor,
                  borderHex: e.borderColor,
                  borderWidth: e.borderWidth,
                ),
                condition: e.condition,
                kind: elementKindFor(e.elementType, contentKeyOf(e)),
              ),
          ],
        ),
      );
    }

    return TemplateDocument(paper: paper, bands: bands, table: table);
  }

  static BandId _bandOf(String raw) {
    for (final id in BandId.values) {
      if (id.name == raw) return id;
    }
    // قيمةٌ لا يعرفها البناءُ الحاليّ — تُوضع في البدن لا تُرمى.
    return BandId.info;
  }

  static TextAlignSpec _alignOf(String v) {
    switch (v) {
      // Legacy left/right mean logical start/end, including RTL templates.
      case 'left':
      case 'start':
        return TextAlignSpec.start;
      case 'right':
      case 'end':
        return TextAlignSpec.end;
      default:
        return TextAlignSpec.center;
    }
  }

  /// نفسُ اشتقاقِ المفتاح الذي يستعمله المُخطِّط — كي يتطابق المساران.
  static String contentKeyOf(InvoiceTemplateElement e) =>
      TemplateMapper.contentKeyFor(_legacyOf(e));

  static String? _labelOf(InvoiceTemplateElement e) {
    const freeText = {'text', 'footer', 'note', 'label'};
    if (freeText.contains(e.elementType)) {
      final c = e.content?.trim() ?? '';
      if (c.isNotEmpty && c != e.elementType && c != 'footer_text') return c;
    }
    return e.labelAr;
  }

  static LegacyElement _legacyOf(InvoiceTemplateElement e) => LegacyElement(
    elementType: e.elementType,
    content: e.content,
    section: e.section,
    sortOrder: e.sortOrder,
    flexWidth: e.flexWidth,
    fontSize: e.fontSize,
    isBold: e.isBold,
    isVisible: e.isVisible,
    labelAr: e.labelAr,
    labelEn: e.labelEn,
    textAlign: e.textAlign,
    fontColor: e.fontColor,
    boxStyle: ElementBoxStyle.fromStorage(
      extraStyles: e.extraStyles,
      fillHex: e.backgroundColor,
      borderHex: e.borderColor,
      borderWidth: e.borderWidth,
    ),
    condition: e.condition,
  );

  // ═════════════════════════════════════════════════════════════════════════
  // الورق
  // ═════════════════════════════════════════════════════════════════════════

  /// ⚠️ الهامشُ يطابق المسارَ القديمَ عن قصد: ٢ مم للحراريِّ و٤ لغيره
  /// (`templated_invoice_service.dart`). فالفرقُ بين النسختين يبقى في
  /// **التخطيط** وحدَه، لا في هامشٍ لا علاقةَ له بالموضوع.
  static PaperSpec buildPaper(InvoiceTemplate template) {
    final isThermal = template.paperWidth <= 80;

    // العرضُ الصالحُ للطباعة على الحراريّ أقلُّ من عرض الورق: رأسُ الطباعة
    // ~٧٢مم من ٨٠، والباقي هامشٌ عتاديٌّ لا يُطبع فيه.
    final widthMm = isThermal ? template.paperWidth - 8 : template.paperWidth;

    final margins = _marginsOf(template.margins, isThermal);
    final h = template.paperHeight;

    // الحراريُّ لفّةٌ تُقصّ عند آخر سطر، و`paperHeight` غيرُ مكتوبٍ في كثيرٍ
    // من ملفّات الأصول — وكلاهما «بلا قاع».
    if (isThermal || h == null || h <= 0) {
      return PaperSpec.continuous(widthMm: widthMm, margins: margins);
    }
    return PaperSpec(widthMm: widthMm, heightMm: h, margins: margins);
  }

  static MarginsMm _marginsOf(String json, bool isThermal) {
    final fallback = isThermal ? 2.0 : 4.0;
    try {
      final m = jsonDecode(json);
      if (m is Map) {
        double v(String k) => (m[k] as num?)?.toDouble() ?? fallback;
        return MarginsMm(
          top: v('top'),
          right: v('right'),
          bottom: v('bottom'),
          left: v('left'),
        );
      }
    } catch (_) {
      // هوامشُ غيرُ صالحةٍ لا تُسقط مطبوعاً — تعود إلى الافتراض.
    }
    return MarginsMm.all(fallback);
  }

  // ═════════════════════════════════════════════════════════════════════════
  // الجدول
  // ═════════════════════════════════════════════════════════════════════════

  /// أعمدةُ الجدول — من `columns_json` إن وُجد، وإلّا من أعلام `show*`.
  ///
  /// و`columns_json == null` تعني «كما كان» بالضبط: نفسُ الأعمدة الثمانية
  /// بنفس نِسَبها وبنفس ترتيبها المقيس على الورق (‏م · الصنف · الكود ·
  /// العدد · السعر · الخصم · الضريبة · الإجمالي، من اليمين).
  static TableSpec? buildTable(InvoiceTableSetting? s, PaperSpec paper) {
    final kind = _kindOf(s?.tableKind);

    final columns = _columnsFrom(s, kind);
    if (columns.isEmpty) return null;

    // العناوينُ الثنائيّةُ تُطفأ على الورق الضيّق — لا مكانَ لسطرين في ٥٨مم.
    final bilingual =
        paper.widthMm >= narrowPaperMm &&
        columns.any((c) => c.labelEn.isNotEmpty);

    // ⚠️ قيمةٌ واحدةٌ تُحسب مرّةً — لا `s!` بعد فحصٍ على تعبيرٍ آخر.
    //
    // كان هنا `(s?.headerFontSize ?? 9) > 1 ? s!.headerFontSize : 9`: الفحصُ
    // يمرّ بالبديل `9` بينما `s` نفسُها `null`، فينفجر عند `s!`. وقالبٌ بلا
    // إعداداتِ جدولٍ ليس حالةً نادرة — أسقط اثنَي عشرَ ملفَّ أصولٍ في أوّل
    // تشغيل.
    //
    // و`1.0` قيمةٌ مخزَّنةٌ معروفةٌ تعني «غيرُ مضبوط» (قاعدةُ المالك
    // 2026-08-12: المحرّرُ يعرض ٩ وتُخزَّن ١)، فتُعامَل كغياب.
    final stored = s?.headerFontSize;
    final headerSize = (stored == null || stored <= 1) ? 9.0 : stored;
    final style = _tableStyleFromJson(s?.columnsJson);
    final storedBodySize = (style['fontSize'] as num?)?.toDouble();
    final storedRowHeight = (style['rowHeightMm'] as num?)?.toDouble();
    final storedHeaderHeight = (style['headerRowHeightMm'] as num?)?.toDouble();

    return TableSpec(
      kind: kind,
      columns: columns,
      fontSize: storedBodySize == null || storedBodySize <= 1
          ? headerSize
          : storedBodySize,
      headerFontSize: headerSize,
      // These design values are read only from the versioned style JSON;
      // legacy table defaults cannot alter seeded output.
      rowHeightMm:
          storedRowHeight != null &&
              storedRowHeight <= 15 &&
              storedRowHeight > 0
          ? storedRowHeight
          : 6,
      headerRowHeightMm:
          storedHeaderHeight != null &&
              storedHeaderHeight >= 3 &&
              storedHeaderHeight <= 20
          ? storedHeaderHeight
          : null,
      bilingualHeaders: style['bilingualHeaders'] as bool? ?? bilingual,
      repeatHeader: style['repeatHeader'] as bool? ?? true,
      keepRowTogether: style['keepRowTogether'] as bool? ?? true,
      decimalPlaces: 2,
      outerBorder: style['outerBorder'] as bool? ?? false,
      horizontalLines: style['horizontalLines'] as bool? ?? false,
      verticalLines: style['verticalLines'] as bool? ?? false,
      lineWidth: (style['lineWidth'] as num?)?.toDouble() ?? 0.5,
      lineColorHex: style['lineColorHex'] as String?,
      headerBackgroundHex: style['headerBackgroundHex'] as String?,
      headerTextHex: style['headerTextHex'] as String?,
      alternateRowHex: style['alternateRowHex'] as String?,
      headerBottomRule: style['headerBottomRule'] as bool? ?? false,
      lineDash: style['lineDash'] as String? ?? 'solid',
      cellPaddingMm: ((style['cellPaddingMm'] as num?)?.toDouble() ?? 0).clamp(
        0,
        10,
      ),
      autoRowHeight: style['autoRowHeight'] == true,
      itemLayout: style['itemLayout'] == kItemLayoutStacked
          ? kItemLayoutStacked
          : kItemLayoutTable,
    );
  }

  static TableKind _kindOf(String? raw) {
    switch (raw) {
      case 'ledger':
        return TableKind.ledger;
      case 'report':
        return TableKind.report;
      default:
        return TableKind.items;
    }
  }

  /// نفس تعريفات أعمدة البنود الافتراضية دون تغيير القوالب المحفوظة.
  static List<TableColumn> get itemColumnCatalog =>
      _columnsFrom(null, TableKind.items);

  static List<TableColumn> _columnsFrom(
    InvoiceTableSetting? s,
    TableKind kind,
  ) {
    final custom = _columnsFromJson(s?.columnsJson);
    if (custom != null) return custom;

    // ⚠️ **جدولُ الحركة أعمدتُه غيرُ أعمدة الفاتورة**: أعلامُ `show*` تصف بنودَ
    //    فاتورةٍ (صنف · كميّة · سعر)، وكشفُ الحساب يحتاج (تاريخ · مستند ·
    //    بيان · مدين · دائن · رصيد). فقالبُ كشفٍ مبذورٌ بلا `columnsJson` كان
    //    يرث أعمدةَ الفاتورة فيخرج جدولُه **فارغاً بالكامل** — ستّةُ أعمدةٍ
    //    لا يقابل أيٌّ منها مفتاحاً في صفوف الحركة.
    if (kind == TableKind.ledger) return _ledgerColumns(s);

    // ترتيبُ القراءة (‏من حافّة البداية) — مقيسٌ من الورق لا مفترَض.
    //
    // ⚠️ **و`labelEn` على كلِّ عمودٍ عمداً**: `buildTable` تُشعل العناوينَ
    //    الثنائيّةَ بشرط `columns.any((c) => c.labelEn.isNotEmpty)`. وكانت
    //    أعمدةُ الفاتورة كلُّها بلا إنجليزيّ، فالشرطُ يفشل دائماً ولا يخرج
    //    رأسٌ ثنائيٌّ على A4 **أبداً** مهما فعل المستخدم — بينما التصميمُ
    //    (`PicPos Template Editor.dc.html:544`) يعرضه سطرين. والعناوينُ
    //    أدناه منقولةٌ منه حرفيّاً.
    return [
      TableColumn(
        key: 'index',
        labelAr: 'م',
        labelEn: '#',
        flex: 0.8,
        decimals: 0,
        visible: s?.showIndex ?? false,
      ),
      TableColumn(
        key: 'name',
        labelAr: 'الصنف',
        labelEn: 'Description',
        flex: 3.0,
        align: ColumnAlign.start,
        wrap: true,
        visible: s?.showProductName ?? true,
      ),
      TableColumn(
        key: 'code',
        labelAr: 'الكود',
        labelEn: 'Code',
        flex: 1.5,
        visible: s?.showProductCode ?? false,
      ),
      TableColumn(
        key: 'unit',
        labelAr: 'الوحدة',
        labelEn: 'Unit',
        flex: 1.0,
        decimals: 0,
        visible: s?.showUnit ?? false,
      ),
      TableColumn(
        key: 'quantity',
        labelAr: 'الكمية',
        labelEn: 'Qty',
        flex: 1.0,
        visible: s?.showQuantity ?? true,
      ),
      TableColumn(
        key: 'price',
        labelAr: 'السعر',
        labelEn: 'Price',
        flex: 1.2,
        visible: s?.showUnitPrice ?? true,
      ),
      TableColumn(
        key: 'discount',
        labelAr: 'الخصم',
        labelEn: 'Disc.',
        flex: 1.0,
        visible: s?.showDiscount ?? false,
      ),
      TableColumn(
        key: 'tax',
        labelAr: 'الضريبة',
        labelEn: 'VAT',
        flex: 1.0,
        visible: s?.showTax ?? false,
      ),
      TableColumn(
        key: 'total',
        labelAr: 'الإجمالي',
        labelEn: 'Amount',
        flex: 1.5,
        visible: s?.showTotal ?? true,
      ),
      TableColumn(
        key: 'barcode',
        labelAr: 'الباركود',
        labelEn: 'Barcode',
        flex: 1.6,
        decimals: 0,
        visible: s?.showBarcode ?? false,
      ),
      TableColumn(
        key: 'note',
        labelAr: 'ملاحظة',
        labelEn: 'Note',
        flex: 2.0,
        decimals: 0,
        align: ColumnAlign.start,
        wrap: true,
        visible: s?.showNotes ?? false,
      ),
    ];
  }

  /// أعمدةُ جدول الحركة — بمفاتيح [ledgerColumnKeys] نفسِها.
  ///
  /// والعرضُ النسبيُّ يُقرأ من `columnWidths` حين يحمله القالبُ المبذور،
  /// وإلّا فبنسبٍ مقيسةٍ من ملفّ الكشف: البيانُ أعرضُها والأرقامُ متساوية.
  static List<TableColumn> _ledgerColumns(InvoiceTableSetting? s) {
    final widths = _ledgerWidthsFrom(s?.columnWidths);
    double flex(String key, double fallback) => widths[key] ?? fallback;

    return [
      TableColumn(
        key: 'date',
        labelAr: 'التاريخ',
        labelEn: 'Date',
        flex: flex('date', 1.1),
        decimals: 0,
      ),
      TableColumn(
        key: 'document',
        labelAr: 'المستند',
        labelEn: 'Document',
        flex: flex('document', 1.1),
        decimals: 0,
      ),
      TableColumn(
        key: 'description',
        labelAr: 'البيان',
        labelEn: 'Description',
        flex: flex('description', 2.4),
        decimals: 0,
        align: ColumnAlign.start,
        wrap: true,
      ),
      TableColumn(
        key: 'debit',
        labelAr: 'مدين',
        labelEn: 'Debit',
        flex: flex('debit', 1.1),
        align: ColumnAlign.end,
      ),
      TableColumn(
        key: 'credit',
        labelAr: 'دائن',
        labelEn: 'Credit',
        flex: flex('credit', 1.1),
        align: ColumnAlign.end,
      ),
      TableColumn(
        key: 'balance',
        labelAr: 'الرصيد',
        labelEn: 'Balance',
        flex: flex('balance', 1.2),
        align: ColumnAlign.end,
      ),
    ];
  }

  /// `columnWidths` نصٌّ JSON قديمٌ قد يحمل مفاتيحَ خدمةٍ (`_decimalPlaces`).
  /// وقراءتُه لا تُسقط الأعمدةَ حين يكون معطوباً — تعود إلى النسب المقيسة.
  static Map<String, double> _ledgerWidthsFrom(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, double>{};
      for (final key in ledgerColumnKeys) {
        final v = decoded[key];
        if (v is num && v > 0) out[key] = v.toDouble();
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  static List<TableColumn>? _columnsFromJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      final entries = decoded is List
          ? decoded
          : decoded is Map
          ? decoded['columns']
          : null;
      if (entries is! List || entries.isEmpty) return null;
      final out = <TableColumn>[];
      for (final e in entries) {
        if (e is! Map) continue;
        final key = e['key'] as String?;
        if (key == null || key.isEmpty) continue;
        out.add(
          TableColumn(
            key: key,
            labelAr: e['labelAr'] as String? ?? '',
            labelEn: e['labelEn'] as String? ?? '',
            flex: (e['flex'] as num?)?.toDouble() ?? 1,
            decimals: (e['decimals'] as num?)?.toInt() ?? 2,
            align: _colAlignOf(e['align'] as String?),
            visible: e['visible'] as bool? ?? true,
            wrap: e['wrap'] as bool? ?? false,
            formula: e['formula'] as String?,
          ),
        );
      }
      return out.isEmpty ? null : out;
    } catch (_) {
      // JSON معطوبٌ لا يُفرِغ الجدول — يعود إلى الأعلام القديمة.
      return null;
    }
  }

  static Map<String, dynamic> _tableStyleFromJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded['style'] is Map
          ? Map<String, dynamic>.from(decoded['style'] as Map)
          : const {};
    } on FormatException {
      return const {};
    }
  }

  static ColumnAlign _colAlignOf(String? v) {
    switch (v) {
      case 'start':
      case 'left':
        return ColumnAlign.start;
      case 'end':
      case 'right':
        return ColumnAlign.end;
      default:
        return ColumnAlign.center;
    }
  }

  // ═════════════════════════════════════════════════════════════════════════
  // القيمُ والصفوف
  // ═════════════════════════════════════════════════════════════════════════

  /// خريطةُ «مفتاح ⇒ نصّ» لكلِّ مفتاحٍ يستعمله المستندُ فعلاً.
  ///
  /// تُبنى من مفاتيح المستند لا من قائمةٍ مكتوبةٍ في الكود: مفتاحٌ جديدٌ في
  /// قالبٍ جديدٍ يُحَلّ من يومه، ولا تنمو قائمةٌ يُنسى تحديثُها.
  /// [statement] لقطةُ كشف الحساب حين يكون المطبوعُ كشفاً — وتُسأل **أوّلاً**.
  ///
  /// ⚠️ والترتيبُ ليس تفصيلاً: مُحلِّلُ الكشف يُرجع `null` لكلِّ نوعٍ ليس له،
  /// فيُسأل مُحلِّلُ الفاتورة بعدَه. ولو عُكس لخطف `resolveContentValue`
  /// مفاتيحَ الكشف بـ`default: return ''` فخرجت الورقةُ بلا اسم طرفٍ ولا
  /// أرصدة. نفسُ عقدِ `shift` في المسار القديم.
  static Map<String, String> buildValues(
    TemplateDocument document,
    PrintPayload payload, {
    PartyStatementSnapshot? statement,
    ShiftClosingSnapshot? shift,
    ReceiptQr? receiptQr,
  }) {
    final out = <String, String>{};
    String resolve(String key) =>
        (shift == null
            ? null
            : resolveShiftClosingValue(
                key,
                shift,
                decimals: payload.decimals,
              )) ??
        (statement == null
            ? null
            : resolvePartyStatementValue(
                key,
                statement,
                decimals: payload.decimals,
              )) ??
        resolveContentValue(key, payload);
    for (final band in document.bands) {
      for (final el in band.elements) {
        for (final label in [el.labelAr, el.labelEn]) {
          for (final match in inlinePrintTokenPattern.allMatches(label ?? '')) {
            final key = match[1]!;
            out[key] = resolve(key);
          }
        }
        if (el.contentKey.isEmpty) continue;
        final key = el.contentKey;
        if (key == 'qr_code') {
          out[key] = receiptQr?.kind == ReceiptQrKind.none
              ? ''
              : receiptQr?.payload ?? payload.invoiceNumber;
          continue;
        }
        if (key == 'barcode') {
          out[key] = payload.invoiceNumber;
          continue;
        }

        out[key] = resolve(key);
      }
    }
    return out;
  }

  /// صفوفُ الجدول نصّاً — طولُ كلِّ صفٍّ يطابق [TableSpec.visibleColumns].
  static List<List<String>> buildRows(
    List<Map<String, dynamic>> items,
    TableSpec? table,
    int decimals,
  ) {
    if (table == null) return const [];
    final cols = table.visibleColumns;

    final rows = <List<String>>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      rows.add([for (final c in cols) _cell(c, item, i, decimals)]);
    }
    return rows;
  }

  static String _cell(
    TableColumn c,
    Map<String, dynamic> item,
    int index,
    int decimals,
  ) {
    double num0(String k) => (item[k] as num?)?.toDouble() ?? 0;
    String fmt(double v, {bool money = false}) =>
        v.toStringAsFixed(money ? decimals : c.decimals);

    switch (c.key) {
      case 'index':
        return '${index + 1}';
      case 'name':
      case 'product':
        // الملاحظةُ تلحق الاسمَ كما في المسار القديم. وإسقاطُها ليس تفصيلاً
        // تجميليّاً: «بدون ثلج» و«زيادة صوص» تعليماتُ تحضيرٍ يقرؤها المطبخُ
        // من الورقة — وقياسُ الهجرة أظهر ضياعَها في **كلِّ** قالبٍ فيه جدول.
        final name = item['name'] as String? ?? '';
        final note = (item['note'] as String?)?.trim() ?? '';
        return note.isEmpty ? name : '$name\n$note';
      case 'code':
        return item['code'] as String? ?? '';
      // ⚠️ الباركودُ **ليس** الكود: كانا يشتركان في هذه الحالة، فعمودُ
      //    الباركود كان يطبع كودَ الصنف. لم يظهر لأنّ العمودَين لم يُشعلا
      //    معاً قطُّ — ويظهر لحظةَ يفعل المستخدمُ ذلك.
      case 'barcode':
        return item['barcode'] as String? ?? '';
      case 'quantity':
        // ⚠️ بمنازل العمود لا بالاختصار إلى صحيح.
        //
        // كان هنا «الكميّةُ الصحيحةُ تُكتب ٢ لا ٢٫٠٠» — وهو تحسينٌ معقولٌ في
        // ذاته، لكنّ المسارَ القديم يكتب `2.00`. فكان كلُّ قالبٍ فيه جدولٌ
        // يخرج بعد الهجرة بكميّاتٍ مختلفةِ الشكل عمّا اعتاده المالك. وقاعدةُ
        // الهجرة: **يطبع بعدها نفسَ ما كان يطبعه**، لا ما نراه أجمل.
        return fmt(num0('quantity'));
      case 'price':
        return fmt(num0('price'), money: true);
      case 'discount':
        return fmt(num0('discount'), money: true);
      case 'tax':
        return fmt(num0('tax'), money: true);
      case 'total':
        return fmt(num0('total'), money: true);
      case 'note':
        return item['note'] as String? ?? '';
      default:
        final v = item[c.key];
        if (v == null) return '';
        if (v is num) return v.toDouble().toStringAsFixed(c.decimals);
        return '$v';
    }
  }
}
