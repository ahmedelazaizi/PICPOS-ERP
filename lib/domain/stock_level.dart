/// Stock-level rules shared by the item card chip and tests.
///
/// products.reorder_point complements min_stock: a positive reorder point
/// makes stock at or below it «منخفض» in addition to the minimum-stock rule.
/// A null / 0 reorder point is ignored.
bool isLowByReorderPoint(double stock, double? reorderPoint) =>
    reorderPoint != null && reorderPoint > 0 && stock <= reorderPoint;

/// True when [stock] is low by the minimum-stock rule (stock <= minStock)
/// or by [isLowByReorderPoint].
bool isLowStockLevel(double stock, double minStock, {double? reorderPoint}) =>
    stock <= minStock || isLowByReorderPoint(stock, reorderPoint);