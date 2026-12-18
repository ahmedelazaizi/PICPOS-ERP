// مجاميع فاتورة JoFotara بمعادلات الدليل الرسمي v1.5 (المبيعات العامة).
//
// المعادلات كما وردت في نص الدليل نفسه (يضمّها الملحق §2.8):
//   LineExtensionAmount   = (quantity * unitPrice) - Discount
//   taxAmount (للسطر)     = (quantity * unitPrice - discount) * taxPercent
//   RoundingAmount        = (quantity * unitPrice - discount) + TaxAmount
//   TaxExclusiveAmount    = Sum(quantity * unitPrice)        ← قبل الخصم
//   AllowanceTotalAmount  = Sum(AllowanceCharge.Amount(Line))
//   TaxAmount             = Sum(taxAmount(Line))
//   TaxInclusiveAmount    = PayableAmount = Sum(RoundingAmount)
// كلها «يمكن التقريب لغاية 3 خانات وبحد أعلى 9 بفرق ≤ 0.001».
//
// فرقٌ عن الخطة (يُتَّبع الدليل): فاتورة الدخل بلا ضريبة ولا `RoundingAmount`
// في أسطرها، والمثال F3 يعطي `TaxInclusive = Payable = 109 = 116 - 7`؛ فتكون
// قيمتها `Sum(LineExtensionAmount)` عند `taxable: false`.
//
// لا تقريب لأي سطر قبل الجمع: الجمع على قيم التسع خانات، والتقريب إلى ثلاث
// منازل عند الكتابة فقط ([JoAmount.toXml]).
library;

import 'jo_amount.dart';

/// سطر مدخلات الحساب (السعر قبل الضريبة، والخصم موجب دائماً).
final class JoTotalsLine {
  const JoTotalsLine({
    required this.qty,
    required this.unitPriceExTax,
    required this.discount,
    required this.ratePct,
  });

  final JoAmount qty;
  final JoAmount unitPriceExTax;
  final JoAmount discount;

  /// نسبة الضريبة بالمئة (16 تعني 16%)، وصفر للمعفى والصفري.
  final JoAmount ratePct;

  /// سطرٌ من سعر **شامل** للضريبة: يُحوَّل إلى ما قبلها قبل الحساب (الملحق §2.8).
  factory JoTotalsLine.fromInclusive({
    required JoAmount qty,
    required JoAmount unitPriceInclusive,
    required JoAmount discount,
    required JoAmount ratePct,
  }) =>
      JoTotalsLine(
        qty: qty,
        unitPriceExTax: unitPriceInclusive.exclusiveOf(ratePct),
        discount: discount,
        ratePct: ratePct,
      );
}

/// مجاميع سطر واحد.
final class JoLineTotals {
  const JoLineTotals({
    required this.gross,
    required this.lineExtension,
    required this.tax,
    required this.rounding,
  });

  /// `quantity * unitPrice` قبل الخصم.
  final JoAmount gross;
  final JoAmount lineExtension;
  final JoAmount tax;

  /// `RoundingAmount`: المبلغ شاملاً الضريبة.
  final JoAmount rounding;
}

/// مجاميع الفاتورة.
final class JoTotals {
  const JoTotals({
    required this.taxExclusive,
    required this.allowance,
    required this.tax,
    required this.taxInclusive,
    required this.payable,
    required this.lines,
  });

  final JoAmount taxExclusive;
  final JoAmount allowance;
  final JoAmount tax;
  final JoAmount taxInclusive;
  final JoAmount payable;
  final List<JoLineTotals> lines;

  /// هل القيم **المكتوبة** (3 خانات) متسقة ضمن 0.001؟ ما تفحصه البوابة:
  /// `Inclusive = Exclusive - Allowance + Tax`.
  bool writtenValuesBalance({String tol = '0.001'}) {
    final ex = JoAmount.parse(taxExclusive.toXml());
    final al = JoAmount.parse(allowance.toXml());
    final tx = JoAmount.parse(tax.toXml());
    final inc = JoAmount.parse(taxInclusive.toXml());
    return (ex - al + tx).within(inc, tol: tol);
  }
}

/// يحسب المجاميع. [taxable] خطأ ⇒ فاتورة دخل: لا ضريبة إطلاقاً (الدليل ص18-21).
JoTotals computeJoTotals(List<JoTotalsLine> input, {bool taxable = true}) {
  final lines = <JoLineTotals>[];
  var exclusive = JoAmount.zero;
  var allowance = JoAmount.zero;
  var tax = JoAmount.zero;
  var inclusive = JoAmount.zero;
  for (final l in input) {
    final gross = l.qty * l.unitPriceExTax;
    final ext = gross - l.discount;
    final lineTax = taxable ? ext.pct(l.ratePct) : JoAmount.zero;
    final rounding = ext + lineTax;
    lines.add(JoLineTotals(
        gross: gross, lineExtension: ext, tax: lineTax, rounding: rounding));
    exclusive = exclusive + gross;
    allowance = allowance + l.discount;
    tax = tax + lineTax;
    inclusive = inclusive + rounding;
  }
  return JoTotals(
    taxExclusive: exclusive,
    allowance: allowance,
    tax: tax,
    taxInclusive: inclusive,
    payable: inclusive,
    lines: List.unmodifiable(lines),
  );
}
