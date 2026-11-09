// ملخّصُ الضريبة بحسب النسبة — سطرٌ لكلّ نسبة («16%: خاضع 527.38 · ضريبة 84.38»).
//
// الصياغةُ نصّاً في `print_values.dart` (`formatTaxBreakdown`) لأنّها تحتاج
// أختامَ الاتّجاه هناك.
//
// خالصٌ: يُبنى من أسطرِ المستند مرّةً في طبقة البيانات ويُمرَّر في
// `PrintPayload`، فلا يعرف المحلِّلُ الجداولَ ولا النموذج.

/// ما خضع لنسبةٍ واحدة وضريبتُه.
class TaxBreakdownLine {
  const TaxBreakdownLine({
    required this.ratePercent,
    required this.taxable,
    required this.tax,
  });

  /// النسبةُ مئويّةً (16 لا 0.16).
  final double ratePercent;
  final double taxable;
  final double tax;
}

/// سطرُ مستندٍ لازمٌ لبناء الملخّص.
typedef TaxableLine = ({double ratePercent, double taxAmount, double lineTotal});

/// يجمع [lines] بنسبة الضريبة ويرتّب النسبَ تصاعديّاً.
///
/// الخاضعُ لنسبةٍ موجبةٍ يُشتقّ من الضريبة المخزَّنة نفسِها (`tax ÷ rate`)
/// لا من إجماليّ السطر: إجماليُّ السطر قد يكون شاملاً للضريبة أو غيرَ شامل
/// بحسب مسار الحفظ، والضريبةُ المخزَّنةُ هي ما احتُسب فعلاً. أمّا السطرُ
/// المعفى (نسبة ٠) فخاضعُه إجماليُّه ولا ضريبةَ عليه.
List<TaxBreakdownLine> buildTaxBreakdown(Iterable<TaxableLine> lines) {
  final byRate = <double, ({double taxable, double tax})>{};
  for (final l in lines) {
    final rate = l.ratePercent;
    final taxable = rate > 0 ? l.taxAmount * 100 / rate : l.lineTotal;
    final prev = byRate[rate];
    byRate[rate] = (
      taxable: (prev?.taxable ?? 0) + taxable,
      tax: (prev?.tax ?? 0) + l.taxAmount,
    );
  }
  final rates = byRate.keys.toList()..sort();
  return [
    for (final r in rates)
      TaxBreakdownLine(
        ratePercent: r,
        taxable: byRate[r]!.taxable,
        tax: byRate[r]!.tax,
      ),
  ];
}
