// حقلُ الرقم وخليّةُ الخصم لجدول الأسطر المشترك (طلب البيع وعرض السعر).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/line_discount.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../picpos_shell/picpos_surface.dart';
import 'picpos_doc_widgets.dart';

/// حقلٌ رقميٌّ يُثبَّت عند Enter أو فقد التركيز، ويتزامن مع القيمة الخارجية
/// حين لا يكون عليه التركيز. [onCommit] يُرجع `false` للرفض فتعود القيمةُ
/// السابقة. [onEnter] يُنفَّذ بعد التثبيت (نقلُ التركيز للحقل التالي).
class PicPosDocNumField extends StatefulWidget {
  const PicPosDocNumField({
    super.key,
    required this.value,
    required this.onCommit,
    required this.density,
    this.money = false,
    this.digits = 3,
    this.enabled = true,
    this.focusNode,
    this.onEnter,
  });

  final double value;
  final bool Function(double v) onCommit;
  final PicPosInvoiceDensity density;
  final bool money;

  /// خاناتُ عرض المبلغ في الحقل (الحسابُ بثلاث).
  final int digits;
  final bool enabled;
  final FocusNode? focusNode;
  final VoidCallback? onEnter;

  @override
  State<PicPosDocNumField> createState() => _PicPosDocNumFieldState();
}

class _PicPosDocNumFieldState extends State<PicPosDocNumField> {
  late final TextEditingController _c;
  late final FocusNode _f = widget.focusNode ?? FocusNode();
  late final bool _ownsNode = widget.focusNode == null;

  String _fmt(double v) =>
      widget.money ? v.toStringAsFixed(widget.digits) : picposDocQty(v);

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: _fmt(widget.value));
    _f.addListener(_onFocus);
  }

  void _onFocus() {
    if (_f.hasFocus) {
      _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
      return;
    }
    _commit();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_f.hasFocus) _c.text = _fmt(widget.value);
    });
  }

  @override
  void didUpdateWidget(PicPosDocNumField old) {
    super.didUpdateWidget(old);
    if (!_f.hasFocus &&
        (old.value != widget.value || old.money != widget.money)) {
      _c.text = _fmt(widget.value);
    }
  }

  void _commit() {
    final text = _c.text.trim();
    if (text == _fmt(widget.value)) return;
    final v = double.tryParse(text.replaceAll('٫', '.').replaceAll(',', ''));
    if (v == null || v.isNaN) {
      _c.text = _fmt(widget.value);
      return;
    }
    if (v == widget.value) return;
    if (!widget.onCommit(v)) _c.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    _f.removeListener(_onFocus);
    if (_ownsNode) _f.dispose();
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
        textDirection: TextDirection.ltr,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.٫,]'))],
        onSubmitted: (_) {
          _commit();
          widget.onEnter?.call();
        },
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

/// خصمُ السطر: يبدّل بين «نسبة %» و«مبلغ». المخزَّنُ نسبةٌ دائماً؛ والمبلغُ
/// يُحوَّل بلا تقريب (`withDiscountAmount`) ويُرفض الزائدُ على السطر **برسالة**
/// عبر [onReject] (كان صامتاً).
class PicPosDocDiscountCell extends StatefulWidget {
  const PicPosDocDiscountCell({
    super.key,
    required this.line,
    required this.density,
    required this.enabled,
    required this.onChanged,
    required this.onReject,
    this.digits = 3,
    this.focusNode,
    this.onEnter,
  });

  final SalesDocumentLine line;
  final PicPosInvoiceDensity density;
  final bool enabled;
  final ValueChanged<SalesDocumentLine> onChanged;
  final ValueChanged<String> onReject;
  final int digits;
  final FocusNode? focusNode;
  final VoidCallback? onEnter;

  @override
  State<PicPosDocDiscountCell> createState() => _PicPosDocDiscountCellState();
}

class _PicPosDocDiscountCellState extends State<PicPosDocDiscountCell> {
  bool _percent = true;

  bool _commit(double v) {
    final l = widget.line;
    if (_percent) {
      if (v < 0 || v > 100) {
        widget.onReject(tr('نسبة الخصم بين 0 و100.'));
        return false;
      }
      widget.onChanged(l.copyWith(discountPercent: v));
      return true;
    }
    final r = lineDiscountPercentFromAmount(
        lineSubtotal: l.grossSubtotal, amount: v);
    if (!r.isOk) {
      widget.onReject(r.error == LineDiscountAmountError.negative
          ? tr('مبلغ الخصم لا يكون سالباً.')
          : tr('مبلغ الخصم أكبر من قيمة السطر.'));
      return false;
    }
    widget.onChanged(l.copyWith(discountPercent: r.percent));
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final d = widget.density;
    return Row(
      children: [
        Expanded(
          child: PicPosDocNumField(
            value: _percent ? l.discountPercent : l.discountAmount,
            density: d,
            money: !_percent,
            digits: widget.digits,
            enabled: widget.enabled,
            focusNode: widget.focusNode,
            onEnter: widget.onEnter,
            onCommit: _commit,
          ),
        ),
        InkWell(
          key: const Key('picpos_doc_disc_toggle'),
          onTap: widget.enabled
              ? () => setState(() => _percent = !_percent)
              : null,
          child: Tooltip(
            message: tr('تبديل نوع الخصم: نسبة % أو مبلغ'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                _percent ? '%' : tr('مبلغ'),
                style: TextStyle(
                  fontSize: d.number,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}