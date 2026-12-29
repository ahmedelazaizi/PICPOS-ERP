// سطورُ الفاتورة كما تُقرأ وتُطبع: الوجبةُ سطرٌ بسعر باقتها ومكوّناتُها تحته بلا
// أسعار (التصميم 4-ج). المحفوظُ أبٌ بصفرٍ وحصصٌ على مكوّناته؛ والمجموعُ واحد.
import '../entities/cart_meals.dart';

/// سطرُ فاتورةٍ كما حُفظ.
typedef SavedInvoiceLine = ({
  String? globalId,
  String? parentGlobalId,
  String name,
  double quantity,

  /// كميّةُ المكوّن في الوجبة الواحدة، أو معاملُ الوحدة.
  double quantityInBase,
  double unitPrice,
  double total,
  double discount,
  double tax,
  String? note,
});

/// سطرٌ يُعرض: [index] موضعُه فيما حُفظ.
class ShownInvoiceLine {
  const ShownInvoiceLine({
    required this.index,
    required this.unitPrice,
    required this.total,
    required this.discount,
    required this.tax,
    this.note,
    this.parts = const [],
  });

  final int index;
  final double unitPrice;
  final double total;
  final double discount;
  final double tax;

  /// ملاحظةُ السطر، ومعها مكوّناتُ الوجبة سطراً لكلٍّ منها.
  final String? note;

  /// مكوّناتُ الوجبة؛ فارغةٌ لسطرٍ عاديّ.
  final List<String> parts;
}

double _sum(Iterable<double> values) =>
    (values.fold<double>(0, (s, v) => s + v) * 1e6).round() / 1e6;

List<ShownInvoiceLine> invoiceLinesShown(List<SavedInvoiceLine> lines) {
  final own = {for (final l in lines) ?l.globalId};
  final children = <String, List<SavedInvoiceLine>>{};
  for (final l in lines) {
    if (own.contains(l.parentGlobalId)) {
      (children[l.parentGlobalId!] ??= []).add(l);
    }
  }
  return [
    for (final (index, l) in lines.indexed)
      if (!own.contains(l.parentGlobalId))
        if (children[l.globalId] case final meal?)
          () {
            final parts = [
              for (final p in meal)
                mealPartText(p.name,
                    l.quantity == 0 ? 1 : p.quantity * p.quantityInBase / l.quantity),
            ];
            return ShownInvoiceLine(
              index: index,
              unitPrice: _sum([l.unitPrice, for (final p in meal) p.unitPrice]),
              total: _sum([l.total, for (final p in meal) p.total]),
              discount: _sum([l.discount, for (final p in meal) p.discount]),
              tax: _sum([l.tax, for (final p in meal) p.tax]),
              note: mealNote(parts, noteWithoutMealParts(l.note)),
              parts: parts,
            );
          }()
        else
          ShownInvoiceLine(
            index: index,
            unitPrice: l.unitPrice,
            total: l.total,
            discount: l.discount,
            tax: l.tax,
            note: l.note,
          ),
  ];
}
