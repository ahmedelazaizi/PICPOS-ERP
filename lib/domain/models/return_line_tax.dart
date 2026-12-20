/// ضريبةُ مرتجعٍ جزئيٍّ لسطرٍ — مصدرٌ واحدٌ لكل مسارات المرتجع.
///
/// القاعدةُ: الضريبةُ تُقرَّب **مرةً واحدة** بدقة العملة، والصافي يُشتقّ من
/// المبلغ بالطرح (لا يُقرَّب مستقلاً)، والمرتجعُ **الأخير** للسطر يأخذ ما بقي
/// من ضريبته حتى لا تتراكم فروقُ التقريب بين مرتجعاتٍ متتالية.
///
/// التراكمي: `ضريبة المرتجع k = round(T × cum_k / Q) − round(T × cum_(k-1) / Q)`
/// فمجموعُ ما رُدَّ من ضريبة السطر لا يتجاوز `T` أبداً ويساويه عند اكتمال
/// الكمية. خالصةٌ عمداً (بلا قاعدة بيانات).
library;

import 'dart:math' as math;

/// سماحيةُ كمّيةٍ تعدّ المرتجعَ «آخرَ» مرتجعٍ للسطر (نصف خطوة الكمية 3 خانات).
const double kReturnLineQtyEpsilon = 0.0005;

double _roundTo(double value, int decimalPlaces) =>
    double.parse(value.toStringAsFixed(decimalPlaces));

/// ضريبةُ [returnQty] من سطرٍ كميّتُه [lineQty] وضريبتُه المخزَّنة [lineTax]،
/// علماً أن [previouslyReturnedQty] (بوحدة بيع السطر) رُدّت قبلها.
double returnLineTax({
  required double lineTax,
  required double lineQty,
  required double returnQty,
  double previouslyReturnedQty = 0,
  int decimalPlaces = 3,
}) {
  if (lineQty <= 0 || returnQty <= 0 || lineTax <= 0) return 0.0;
  final prev = previouslyReturnedQty.clamp(0.0, lineQty).toDouble();
  final cumulative = prev + returnQty;
  final tax = _roundTo(lineTax, decimalPlaces);
  final taxBefore = _roundTo(lineTax * prev / lineQty, decimalPlaces);
  final taxAfter = cumulative >= lineQty - kReturnLineQtyEpsilon
      ? tax
      : _roundTo(lineTax * cumulative / lineQty, decimalPlaces);
  return _roundTo(math.max(0.0, taxAfter - taxBefore), decimalPlaces);
}

/// يوزّع [returnedBaseByProduct] (صافي المرتجع السابق بوحدة الأساس لكل صنف)
/// على أسطر الفاتورة بالتسلسل، فيعيد لكل سطرٍ ما رُدّ منه سابقاً **بوحدة بيع
/// السطر** (بحدّ كميّته). أسطرُ الصنف الواحد تمتلئ بالترتيب.
Map<int, double> previouslyReturnedByLine({
  required Iterable<({int id, int productId, double quantity, double qtyInBase})>
      lines,
  required Map<int, double> returnedBaseByProduct,
}) {
  final left = Map<int, double>.from(returnedBaseByProduct);
  final out = <int, double>{};
  for (final l in lines) {
    final factor = l.qtyInBase > 0 ? l.qtyInBase : 1.0;
    final avail = (left[l.productId] ?? 0.0) / factor;
    final taken = avail <= 0 ? 0.0 : math.min(avail, l.quantity);
    out[l.id] = taken;
    left[l.productId] = (left[l.productId] ?? 0.0) - taken * factor;
  }
  return out;
}
