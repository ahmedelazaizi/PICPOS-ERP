// بطاقةُ «الأصناف» المشتركةُ لطلب البيع وعرض السعر: بحثٌ/مسحٌ + جدولُ الأسطر.
//
// تعيد استعمالَ المعتمَد للفاتورة بدل نسخه: `UnifiedProductSearchField` للبحث،
// و`PicPosScanCapture` لالتقاط الماسح من أيّ حقل، و`PicPosInvoiceDensity`
// للمقاسات وحدودِ عرض الجدول. والإجماليُّ لكل سطر يأتي من
// `SalesDocumentTotals` (الدالة المشتركة) لا من حسابٍ محلّي.
//
// لوحةُ المفاتيح: بعد إضافة صنفٍ يُنقل التركيزُ إلى كميّته، وEnter ينقل
// كمية ← سعر ← خصم ← البحث. العنوانُ ثابتٌ فوق أسطرٍ تتمرّر داخلَ البطاقة،
// ومؤشّرُ التمرير الأفقيّ ظاهرٌ فلا يُقصّ عمودُ الحذف عند ٨٢٤.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/picpos_invoice_draft.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_invoice_scan_capture.dart';
import '../picpos_shell/picpos_surface.dart';
import '../widgets/unified_product_search_field.dart';
import 'picpos_doc_blockers.dart';
import 'picpos_doc_num_field.dart';
import 'picpos_doc_widgets.dart';

export 'picpos_doc_num_field.dart' show PicPosDocNumField;

const Key picposDocSearchKey = Key('picpos_doc_search');

/// أدنى عرضٍ لجدول الأسطر قبل التمرير الأفقي (بكسل عند مقياس ١٫٠).
const double kPicPosDocTableMin = 744;

class PicPosDocLinesCard extends StatefulWidget {
  const PicPosDocLinesCard({
    super.key,
    required this.lines,
    required this.totals,
    required this.products,
    required this.onChanged,
    required this.density,
    required this.editable,
    required this.pricesIncludeTax,
    this.moneyDigits = 3,
    this.errorText,
  });

  final List<SalesDocumentLine> lines;
  final SalesDocumentTotals totals;
  final List<PicPosProductOption> products;
  final ValueChanged<List<SalesDocumentLine>> onChanged;
  final PicPosInvoiceDensity density;
  final bool editable;
  final bool pricesIncludeTax;
  final int moneyDigits;

  /// رسالةُ التحقق **تحت بطاقة الأصناف** (مثل «أضف صنفاً»).
  final String? errorText;

  @override
  State<PicPosDocLinesCard> createState() => PicPosDocLinesCardState();
}

class PicPosDocLinesCardState extends State<PicPosDocLinesCard> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _hScroll = ScrollController();
  final _vScroll = ScrollController();
  final _qty = <FocusNode>[];
  final _price = <FocusNode>[];
  final _disc = <FocusNode>[];
  late final PicPosScanCapture _scan;
  String? _lineError;

  FocusNode _node(List<FocusNode> l, int i) {
    while (l.length <= i) {
      l.add(FocusNode());
    }
    return l[i];
  }

  /// F2: التركيزُ على حقل البحث.
  void focusSearch() => _focus.requestFocus();

  @override
  void initState() {
    super.initState();
    _scan = PicPosScanCapture(
      isActive: () => mounted && (ModalRoute.of(context)?.isCurrent ?? true),
      ownsFocus: () => _focus.hasFocus,
      onBarcode: _addByBarcode,
    )..attach();
  }

  @override
  void dispose() {
    _scan.detach();
    _search.dispose();
    _focus.dispose();
    _hScroll.dispose();
    _vScroll.dispose();
    for (final n in [..._qty, ..._price, ..._disc]) {
      n.dispose();
    }
    super.dispose();
  }

  bool _addByBarcode(String code) {
    if (!widget.editable) return false;
    for (final p in widget.products) {
      if (p.barcode.isNotEmpty && p.barcode == code) {
        _add(p);
        return true;
      }
    }
    return false;
  }

  void _add(PicPosProductOption p) {
    if (!widget.editable) return;
    final lines = [...widget.lines];
    final at = lines.indexWhere(
      (l) => l.productId == p.id && l.unitName == p.unitName,
    );
    final index = at >= 0 ? at : lines.length;
    if (at >= 0) {
      lines[at] = lines[at].copyWith(quantity: lines[at].quantity + 1);
    } else {
      lines.add(SalesDocumentLine(
        productId: p.id,
        productName: p.name,
        sku: p.barcode,
        quantity: 1,
        unitPrice: p.salePrice,
        unitName: p.unitName,
        taxRate: p.taxRate,
        taxExempt: p.taxExempt,
      ));
    }
    setState(() => _lineError = null);
    widget.onChanged(lines);
    _search.clear();
    // التركيزُ إلى كمية السطر بعد أن يُبنى (يُظلَّل رقمُها للكتابة فوقه).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node(_qty, index).requestFocus();
    });
  }

  bool _replace(int i, SalesDocumentLine l) {
    final lines = [...widget.lines];
    lines[i] = l;
    if (_lineError != null) setState(() => _lineError = null);
    widget.onChanged(lines);
    return true;
  }

  void _remove(int i) {
    final lines = [...widget.lines]..removeAt(i);
    widget.onChanged(lines);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.density;
    final scale = picposDocTextScale(context);
    final muted = context.picposMuted;
    final fh = d.fieldHeightAt(scale);
    return PicPosDocCard(
      key: const Key('picpos_doc_lines_card'),
      density: d,
      title: tr('الأصناف ({count})', {'count': widget.lines.length}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.editable)
            Container(
              height: fh,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: context.picposField,
                border: Border.all(
                    color: AppColors.primary.withValues(alpha: .55)),
                borderRadius: BorderRadius.circular(9),
              ),
              child: UnifiedProductSearchField<PicPosProductOption>(
                textFieldKey: picposDocSearchKey,
                items: widget.products,
                nameOf: (p) => p.name,
                barcodesOf: (p) => [p.barcode],
                priceOf: (p) => p.salePrice,
                controller: _search,
                focusNode: _focus,
                onSelected: _add,
                style: TextStyle(
                    fontSize: d.fieldText, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  icon: Icon(Icons.search, size: 17, color: muted),
                  hintText: tr('امسح الباركود أو اكتب اسم الصنف… (F2)'),
                  hintStyle: TextStyle(fontSize: d.fieldText, color: muted),
                ),
              ),
            ),
          SizedBox(height: d.gap + 2),
          LayoutBuilder(builder: (context, c) {
            // أضيق من حدّ الفاتورة (٧٩٦): هذا الجدول بلا عمود صورة، فيتّسع عند ٨٢٤
            // بلا تمريرٍ يقصّ عمودَ الحذف؛ وما دونه يتمرّر بمؤشّرٍ ظاهر.
            final min = kPicPosDocTableMin * (scale < 1 ? 1.0 : scale);
            final w = math.max(c.maxWidth, min);
            final table = SizedBox(width: w, child: _table(context));
            if (w <= c.maxWidth) return table;
            return Scrollbar(
              controller: _hScroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                key: const Key('picpos_doc_table_scroll'),
                controller: _hScroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 14),
                child: table,
              ),
            );
          }),
          if (_lineError != null)
            PicPosDocFieldNote(
                key: const Key('picpos_doc_line_error'),
                text: _lineError!,
                density: d),
          if (widget.errorText != null)
            PicPosDocFieldNote(
                key: const Key('picpos_doc_note_lines'),
                text: widget.errorText!,
                density: d),
        ],
      ),
    );
  }

  // أوزانُ الأعمدة: # · الصنف · الوحدة · الكمية · السعر · الخصم · الضريبة · الإجمالي
  static const _w = [4, 30, 10, 13, 12, 12, 8, 13];
  static const double _delW = 42;

  Widget _cell(int i, Widget child, {AlignmentGeometry? align}) => Expanded(
        flex: _w[i],
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 3),
          child: Align(
            alignment: align ?? AlignmentDirectional.centerStart,
            child: child,
          ),
        ),
      );

  Widget _table(BuildContext context) {
    final d = widget.density;
    final muted = context.picposMuted;
    final head = TextStyle(
      fontSize: d.fieldLabel,
      fontWeight: FontWeight.w800,
      color: muted,
    );
    Widget h(int i, String t) => _cell(
          i,
          Text(t, maxLines: 2, overflow: TextOverflow.ellipsis, style: head),
        );
    final maxRows = math.max(260.0, MediaQuery.sizeOf(context).height * .5);
    return Column(
      children: [
        // العنوانُ ثابتٌ: خارج قائمة الأسطر المتمرّرة.
        Container(
          key: const Key('picpos_doc_table_header'),
          padding: EdgeInsets.symmetric(vertical: d.rowPad + 4),
          decoration: BoxDecoration(
            color: context.picposField,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            h(0, '#'),
            h(1, tr('الصنف')),
            h(2, tr('الوحدة')),
            h(3, tr('الكمية')),
            h(4, tr('سعر الوحدة')),
            h(5, tr('الخصم %')),
            h(6, tr('الضريبة')),
            h(7, tr('الإجمالي شامل الضريبة')),
            const SizedBox(width: _delW),
          ]),
        ),
        if (widget.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Text(
              tr('لا أصناف بعد — ابحث عن صنف أو امسح الباركود'),
              key: const Key('picpos_doc_empty'),
              style: TextStyle(fontSize: d.fieldText, color: muted),
            ),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxRows),
            child: Scrollbar(
              controller: _vScroll,
              thumbVisibility: true,
              child: ListView.builder(
                key: const Key('picpos_doc_rows_scroll'),
                controller: _vScroll,
                shrinkWrap: true,
                itemCount: widget.lines.length,
                itemBuilder: (context, i) => _row(context, i),
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, int i) {
    final d = widget.density;
    final l = widget.lines[i];
    final muted = context.picposMuted;
    final totals = widget.totals;
    final digits = widget.moneyDigits;
    final total = i < totals.lineTotals.length ? totals.lineTotals[i] : 0.0;
    final num = TextStyle(
      fontSize: d.number,
      fontWeight: FontWeight.w700,
    );
    final rate = l.effectiveTaxRate;
    return Container(
      key: Key('picpos_doc_row_$i'),
      padding: EdgeInsets.symmetric(vertical: d.rowPad + 1),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Row(children: [
        _cell(0, Text('${i + 1}', style: num)),
        _cell(
          1,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.productName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: d.fieldText, fontWeight: FontWeight.w800)),
              if (l.sku.isNotEmpty)
                Text(l.sku,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: d.fieldLabel, color: muted)),
            ],
          ),
        ),
        _cell(
          2,
          Text(l.unitName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: d.fieldText)),
        ),
        _cell(
          3,
          PicPosDocNumField(
            key: Key('picpos_doc_qty_$i'),
            value: l.quantity,
            density: d,
            enabled: widget.editable,
            focusNode: _node(_qty, i),
            onEnter: () => _node(_price, i).requestFocus(),
            onCommit: (v) => _replace(i, l.copyWith(quantity: v)),
          ),
        ),
        _cell(
          4,
          PicPosDocNumField(
            key: Key('picpos_doc_price_$i'),
            value: l.unitPrice,
            density: d,
            money: true,
            digits: digits,
            enabled: widget.editable,
            focusNode: _node(_price, i),
            onEnter: () => _node(_disc, i).requestFocus(),
            onCommit: (v) => _replace(i, l.copyWith(unitPrice: v)),
          ),
        ),
        _cell(
            5,
            PicPosDocDiscountCell(
              key: Key('picpos_doc_disc_$i'),
              line: l,
              density: d,
              digits: digits,
              enabled: widget.editable,
              focusNode: _node(_disc, i),
              onEnter: _focus.requestFocus,
              onChanged: (n) => _replace(i, n),
              onReject: (m) => setState(() => _lineError = m),
            )),
        _cell(
          6,
          Text(rate > 0 ? '${picposDocQty(rate)}%' : '—',
              style: TextStyle(fontSize: d.number, color: muted)),
        ),
        _cell(7, Text(picposDocMoney(total, digits: digits), style: num)),
        SizedBox(
          width: _delW,
          child: widget.editable
              ? IconButton(
                  key: Key('picpos_doc_del_$i'),
                  tooltip: tr('حذف السطر'),
                  iconSize: IconScale.action,
                  color: AppColors.error,
                  onPressed: () => _remove(i),
                  icon: const Icon(Icons.delete_outline),
                )
              : null,
        ),
      ]),
    );
  }
}