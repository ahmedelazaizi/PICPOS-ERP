// معنى عمود `sales_invoice_items.discount` في مكانٍ واحد. العمودُ **نسبةٌ مئوية**
// من كلِّ مسارات الكتابة؛ وتعديلُ الفاتورة كان يكتب فيه مبلغاً.
import 'dart:math' as math;

import 'financial_utils.dart';

/// نسبةُ خصم السطر.
///
/// يُقرأ العمودُ مبلغاً حين لا يصحّ نسبةً: فوق 100، أو نسبةٌ تخصم أكثر مما نقص
/// السطرُ فعلاً ([total] مقابل الكمية × السعر) والمبلغُ يساوي النقصَ بالفلس.
/// وما احتمل المعنيين (سطرٌ قيمتُه دون 100، أو بسعرٍ شامل) فنسبة، وصفرٌ محفوظٌ
/// يبقى صفراً.
double soldLineDiscountPercent({
  required double quantity,
  required double unitPrice,
  required double discount,
  required double total,
  required double taxAmount,
}) {
  if (discount <= 0) return 0;
  final gross = FinancialUtils.calculateLineSubtotal(quantity, unitPrice);
  if (gross <= 0) return discount;
  final asPercent = FinancialUtils.toMinorUnits(
      FinancialUtils.calculateDiscountFromPercent(gross, discount));
  final asAmount = FinancialUtils.toMinorUnits(discount);
  // نقصُ السطر قبل الضريبة، وبالأسعار الشاملة.
  final lost = [
    FinancialUtils.toMinorUnits(gross - (total - taxAmount)),
    FinancialUtils.toMinorUnits(gross - total),
  ];
  final isAmount = discount > 100 ||
      lost.every((l) => asPercent > l + 1) &&
          lost.any((l) => (asAmount - l).abs() <= 1);
  return isAmount ? math.min(100, discount / gross * 100) : discount;
}

/// مبلغُ خصم [ofQuantity] من السطر (الافتراضيُّ السطرُ كلُّه)، بتقريب الفاتورة
/// نفسِه: تُقرَّب قيمةُ السطر ثم خصمُها.
double soldLineDiscountAmount({
  required double quantity,
  required double unitPrice,
  required double discount,
  required double total,
  required double taxAmount,
  double? ofQuantity,
}) =>
    FinancialUtils.calculateDiscountFromPercent(
      FinancialUtils.calculateLineSubtotal(ofQuantity ?? quantity, unitPrice),
      soldLineDiscountPercent(
        quantity: quantity,
        unitPrice: unitPrice,
        discount: discount,
        total: total,
        taxAmount: taxAmount,
      ),
    );
