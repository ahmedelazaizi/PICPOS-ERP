import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../domain/models/line_discount.dart';
import '../../domain/models/picpos_invoice_draft.dart';
import 'picpos_line_number_field.dart';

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

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final percent = _asPercent;
    return Row(
      children: [
        Expanded(
          child: PicPosLineNumberField(
            fieldKey: ValueKey('discount_${line.productId}'),
            // المعروضُ هو المحصورُ في `appliedDiscount`.
            value: percent
                ? lineDiscountPercentOfAmount(
                    lineSubtotal: line.lineSubtotal,
                    amount: line.appliedDiscount)
                : line.appliedDiscount,
            format: (v) => percent
                ? (v == 0 ? '0' : v.toStringAsFixed(2))
                : v.toStringAsFixed(AppConstants.decimalPlaces),
            onCommit: (typed) => widget.onChanged(percent
                ? lineDiscountAmountFromPercentInput(
                    lineSubtotal: line.lineSubtotal, percent: typed)
                : typed),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٠-٩٫،]')),
            ],
            style: TextStyle(
              fontSize: FontScale.compat125,
              fontWeight: FontWeight.w700,
              color: widget.textColor,
            ),
          ),
        ),
        InkWell(
          key: ValueKey('discount_mode_${widget.line.productId}'),
          onTap: () => setState(() => _asPercent = !_asPercent),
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
