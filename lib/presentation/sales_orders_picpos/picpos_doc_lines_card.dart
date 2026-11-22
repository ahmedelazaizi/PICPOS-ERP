// بطاقةُ «الأصناف» المشتركةُ لطلب البيع وعرض السعر: بحثٌ/مسحٌ + جدولُ الأسطر.
//
// تعيد استعمالَ المعتمَد للفاتورة بدل نسخه: `UnifiedProductSearchField` للبحث،
// و`PicPosScanCapture` لالتقاط الماسح من أيّ حقل، و`PicPosInvoiceDensity`
// للمقاسات وحدودِ عرض الجدول. والإجماليُّ لكل سطر يأتي من
// `SalesDocumentTotals` (الدالة المشتركة) لا من حسابٍ محلّي.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/picpos_invoice_draft.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_invoice_scan_capture.dart';
import '../picpos_shell/picpos_surface.dart';
import '../widgets/unified_product_search_field.dart';
import 'picpos_doc_widgets.dart';

const Key picposDocSearchKey = Key('picpos_doc_search');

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
  });

  final List<SalesDocumentLine> lines;
  final SalesDocumentTotals totals;
  final List<PicPosProductOption> products;
  final ValueChanged<List<SalesDocumentLine>> onChanged;
  final PicPosInvoiceDensity density;
  final bool editable;
  final bool pricesIncludeTax;

  @override
  State<PicPosDocLinesCard> createState() => _PicPosDocLinesCardState();
}

class _PicPosDocLinesCardState extends State<PicPosDocLinesCard> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  late final PicPosScanCapture _scan;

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
    widget.onChanged(lines);
    _search.clear();
  }

  void _replace(int i, SalesDocumentLine l) {
    final lines = [...widget.lines];
    lines[i] = l;
    widget.onChanged(lines);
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
                  hintText: tr('امسح الباركود أو اكتب اسم الصنف…'),
                  hintStyle: TextStyle(fontSize: d.fieldText, color: muted),
                ),
              ),
            ),
          SizedBox(height: d.gap + 2),
          LayoutBuilder(builder: (context, c) {
            final min = picPosTableMinWidth(merged: false, textScale: scale);
            final w = math.max(c.maxWidth, min);
            final table = SizedBox(width: w, child: _table(context, w));
            if (w <= c.maxWidth) return table;
            return SingleChildScrollView(
              key: const Key('picpos_doc_table_scroll'),
              scrollDirection: Axis.horizontal,
              child: table,
            );
          }),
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

  Widget _table(BuildContext context, double width) {
    final d = widget.density;
    final muted = context.picposMuted;
    final head = TextStyle(
      fontSize: d.fieldLabel,
      fontWeight: FontWeight.w800,
      color: muted,
    );
    Widget h(int i, String t) => _cell(
          i,
          Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: head),
        );
    return Column(
      children: [
        Container(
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
            h(5, tr('الخصم')),
            h(6, tr('الضريبة')),
            h(7, tr('الإجمالي')),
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
          ),
        for (var i = 0; i < widget.lines.length; i++) _row(context, i),
      ],
    );
  }

  Widget _row(BuildContext context, int i) {
    final d = widget.density;
    final l = widget.lines[i];
    final muted = context.picposMuted;
    final totals = widget.totals;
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
            enabled: widget.editable,
            onCommit: (v) => _replace(i, l.copyWith(unitPrice: v)),
          ),
        ),
        _cell(5, _DiscountCell(
          key: Key('picpos_doc_disc_$i'),
          line: l,
          density: d,
          enabled: widget.editable,
          onChanged: (n) => _replace(i, n),
        )),
        _cell(
          6,
          Text(rate > 0 ? '${picposDocQty(rate)}%' : '—',
              style: TextStyle(fontSize: d.number, color: muted)),
        ),
        _cell(7, Text(picposDocMoney(total), style: num)),
        SizedBox(
          width: _delW,
          child: widget.editable
              ? IconButton(
                  key: Key('picpos_doc_del_$i'),
                  tooltip: tr('حذف السطر'),
                  iconSize: 18,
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

/// حقلٌ رقميٌّ يُثبَّت عند Enter أو فقد التركيز، ويتزامن مع القيمة الخارجية
/// حين لا يكون عليه التركيز.
class PicPosDocNumField extends StatefulWidget {
  const PicPosDocNumField({
    super.key,
    required this.value,
    required this.onCommit,
    required this.density,
    this.money = false,
    this.enabled = true,
  });

  final double value;
  final ValueChanged<double> onCommit;
  final PicPosInvoiceDensity density;
  final bool money;
  final bool enabled;

  @override
  State<PicPosDocNumField> createState() => _PicPosDocNumFieldState();
}

class _PicPosDocNumFieldState extends State<PicPosDocNumField> {
  late final TextEditingController _c;
  final _f = FocusNode();

  String _fmt(double v) =>
      widget.money ? picposDocMoney(v) : picposDocQty(v);

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: _fmt(widget.value));
    _f.addListener(() {
      if (!_f.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(PicPosDocNumField old) {
    super.didUpdateWidget(old);
    if (!_f.hasFocus && old.value != widget.value) _c.text = _fmt(widget.value);
  }

  void _commit() {
    final v = double.tryParse(_c.text.trim().replaceAll('٫', '.'));
    if (v == null || v.isNaN) {
      _c.text = _fmt(widget.value);
      return;
    }
    if (v != widget.value) widget.onCommit(v);
  }

  @override
  void dispose() {
    _f.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.density;
    return Container(
      constraints: const BoxConstraints(minWidth: 40),
      height: d.fieldHeightAt(picposDocTextScale(context)),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
      alignment: AlignmentDirectional.centerStart,
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: TextField(
        controller: _c,
        focusNode: _f,
        enabled: widget.enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.٫]'))],
        onSubmitted: (_) => _commit(),
        style: TextStyle(fontSize: d.number, fontWeight: FontWeight.w700),
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    );
  }
}

/// خصمُ السطر: يبدّل بين «نسبة %» و«قيمة ¤». المخزَّنُ نسبةٌ دائماً؛ والقيمةُ
/// تُحوَّل بلا تقريب (`withDiscountAmount`) وتُرفض الزائدةُ على السطر.
class _DiscountCell extends StatefulWidget {
  const _DiscountCell({
    super.key,
    required this.line,
    required this.density,
    required this.enabled,
    required this.onChanged,
  });

  final SalesDocumentLine line;
  final PicPosInvoiceDensity density;
  final bool enabled;
  final ValueChanged<SalesDocumentLine> onChanged;

  @override
  State<_DiscountCell> createState() => _DiscountCellState();
}

class _DiscountCellState extends State<_DiscountCell> {
  bool _percent = true;

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final d = widget.density;
    final shown = _percent ? l.discountPercent : l.discountAmount;
    return Row(
      children: [
        Expanded(
          child: PicPosDocNumField(
            key: ValueKey('disc_${_percent}_${l.productId}'),
            value: shown,
            density: d,
            money: !_percent,
            enabled: widget.enabled,
            onCommit: (v) {
              if (_percent) {
                if (v < 0 || v > 100) return;
                widget.onChanged(l.copyWith(discountPercent: v));
              } else {
                final n = l.withDiscountAmount(v);
                if (n != null) widget.onChanged(n);
              }
            },
          ),
        ),
        InkWell(
          key: const Key('picpos_doc_disc_toggle'),
          onTap: widget.enabled
              ? () => setState(() => _percent = !_percent)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _percent ? '%' : '¤',
              style: TextStyle(
                fontSize: d.number,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
