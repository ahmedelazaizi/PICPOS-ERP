import 'sales_book.dart';
import 'sales_queries.dart';

/// رقم كل سطر مكوّن في [rows] ← صنف الوجبة التي بيع فيها.
Map<int, int> mealProductsOf(Rows rows) {
  final products = {
    for (final r in rows)
      if (r['global_id'] case final String gid)
        gid: SalesQueries.intOf(r['product_id'])!,
  };
  return {
    for (final r in rows)
      if (products[r['parent_line_global_id']] case final int meal)
        SalesQueries.intOf(r['id'])!: meal,
  };
}

/// سطر المرتجع لا يذكر وجبته: تُعرف من سطر البيع الذي يسمّيه، وإلا فمن سطر
/// الصنف نفسه في [original]، والأقرب سعراً حين بيع منفرداً وفي وجبة.
void linkReturnedMeals(SaleDocument returned, SaleDocument? original) {
  if (original == null || original.lines.every((l) => l.mealProductId == null)) {
    return;
  }
  double price(SaleLine l) => l.quantityBase == 0 ? 0 : l.net / l.quantityBase;
  for (final line in returned.lines) {
    final named = original.lines
        .where((l) => l.globalId != null && l.globalId == line.originalGlobalId)
        .firstOrNull;
    final same = [
      for (final l in original.lines)
        if (l.productId == line.productId) l,
    ]..sort((a, b) => (price(a) - price(line))
        .abs()
        .compareTo((price(b) - price(line)).abs()));
    line.mealProductId = (named ?? same.firstOrNull)?.mealProductId;
  }
}

/// أسطر آباء الوجبات على [document].
Iterable<SaleLine> mealLinesOf(SaleDocument document) {
  final parents = {for (final l in document.lines) ?l.parentGlobalId};
  return document.lines.where((l) => parents.contains(l.globalId));
}

/// ما عاد من وجبات [original] كاملاً في مرتجع بلا مستند: حركة المخزون تذكر
/// المكوّنات وحدها. الوجبة تُعدّ مرتجعة إن عادت مكوّناتها المخزنية كلها
/// ([returned]، أو `null` بلا حركة) وبلغت قيمة المرتجع [value] قيمتها؛ فمرتجع
/// المشروب وحده ينقص قيمتها ولا يُنقص عددها.
Map<int, double> returnedMeals(
  SaleDocument original, {
  required Map<int, double>? returned,
  required int value,
}) {
  final left = {...?returned};
  var worth = value;
  final out = <int, double>{};
  for (final meal in mealLinesOf(original)) {
    final parts = [
      for (final l in original.lines)
        if (l.parentGlobalId == meal.globalId) l,
    ];
    final net = parts.fold<int>(0, (s, p) => s + p.net) / meal.quantityBase;
    var count = meal.quantityBase;
    // فلس لكل مكوّن: توزيع خصم الفاتورة يقرّب كل سطر على حدة.
    if (net > 0) {
      count = _least(count, ((worth + parts.length) / net).floorToDouble());
    }
    final stocked = [
      if (returned != null)
        for (final p in parts)
          if (p.ownStock) p,
    ];
    for (final p in stocked) {
      final each = p.quantityBase / meal.quantityBase;
      count = _least(
          count, ((left[p.productId] ?? 0) / each + 1e-6).floorToDouble());
    }
    if (count <= 0) continue;
    worth -= (net * count).round();
    for (final p in stocked) {
      left[p.productId] =
          left[p.productId]! - count * p.quantityBase / meal.quantityBase;
    }
    out[meal.productId] = (out[meal.productId] ?? 0) + count;
  }
  return out;
}

double _least(double a, double b) => a < b ? a : b;
