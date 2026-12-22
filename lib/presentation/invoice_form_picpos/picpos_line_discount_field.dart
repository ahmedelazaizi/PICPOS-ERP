import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/utils/number_utils.dart';
import '../../domain/models/line_discount.dart';
import '../../domain/models/picpos_invoice_draft.dart';

/// خانةُ خصمِ السطر في نموذج الفاتورة — مبلغٌ أو نسبةٌ (بند ٧).
///
/// التخزينُ **مبلغٌ دائماً** (`PicPosInvoiceLine.discount`، وعمودُ
/// `PurchaseInvoiceItems.discount`)؛ فالنسبةُ المُدخلةُ تُحوَّل إلى مبلغٍ مقرَّبٍ
/// بقاعدة النموذج نفسها ([lineDiscountAmountFromPercentInput]) فيُعرض ويُحفَظ
/// الرقمُ ذاتُه. والمبلغُ يُحصَر في إجماليّ السطر كما كان.
class PicPosLineDiscountField extends StatefulWidget {
  const PicPosLineDiscountField({
    super.key,
    required this.line,
    required this.onChanged,
    this.textColor,
  });

  final PicPosInvoiceLine line;
  final ValueChanged<double> onChanged;
  final Color? textColor;

  @override
  State<PicPosLineDiscountField> createState() =>
      _PicPosLineDiscountFieldState();
}

class _PicPosLineDiscountFieldState extends State<PicPosLineDiscountField> {
  bool _asPercent = false;
  late final TextEditingController _ctl = TextEditingController(text: _shown());

  String _shown() {
    final l = widget.line;
    if (_asPercent) {
      final pct = lineDiscountPercentOfAmount(
          lineSubtotal: l.lineSubtotal, amount: l.appliedDiscount);
      return pct == 0 ? '0' : pct.toStringAsFixed(2);
    }
    return l.appliedDiscount.toStringAsFixed(AppConstants.decimalPlaces);
  }

  @override
  void didUpdateWidget(covariant PicPosLineDiscountField old) {
    super.didUpdateWidget(old);
    // السطرُ تغيّر من الخارج (كمية/سعر) — أعِد عرضَ القيمة المحصورة.
    if (old.line.appliedDiscount != widget.line.appliedDiscount ||
        old.line.lineSubtotal != widget.line.lineSubtotal) {
      _ctl.text = _shown();
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit(String v) {
    final typed = NumberUtils.tryParseLocale(v);
    if (typed == null) {
      _ctl.text = _shown();
      return;
    }
    final amount = _asPercent
        ? lineDiscountAmountFromPercentInput(
            lineSubtotal: widget.line.lineSubtotal, percent: typed)
        : typed;
    widget.onChanged(amount);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: ValueKey('discount_${widget.line.productId}'),
            controller: _ctl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٠-٩]')),
            ],
            textAlign: TextAlign.start,
            style: TextStyle(
              fontSize: FontScale.compat125,
              fontWeight: FontWeight.w700,
              color: widget.textColor,
            ),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
            onSubmitted: _submit,
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
          ),
        ),
        InkWell(
          key: ValueKey('discount_mode_${widget.line.productId}'),
          onTap: () => setState(() {
            _asPercent = !_asPercent;
            _ctl.text = _shown();
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text(
              // رمزٌ مضغوط (¤ = مبلغ، % = نسبة): كلمةُ «قيمة» كانت تفرض حدّاً
              // أدنى يفوق عرضَ العمود فينهار حقلُ الإدخال إلى صفر.
              _asPercent ? '%' : '¤',
              style: const TextStyle(fontSize: FontScale.compat105, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }
}
