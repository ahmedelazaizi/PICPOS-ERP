import '../../core/logging/diagnostic_logger.dart';
import 'database.dart';
import 'sale_cost_resolver.dart';

/// مصدر التكلفة المعتمدة لصنف صادر مخزنياً (سند إخراج، قسيمة إخراج/تالف).
enum CostBasisSource {
  /// `products.cost_price`: المتوسط المرجّح للمنشأة (الحالة الطبيعية).
  productWac,

  /// `inventory_balances.average_cost` للمستودع: حارس لحالة `cost_price = 0`
  /// فقط (مثال: نواتج تشفية لم يُحدَّث متوسطها).
  warehouseAverage,

  /// متوسط الشراء بوحدة الأساس (`SaleCostResolver.purchaseAverageCost`).
  purchaseAverage,

  /// لا تكلفة معروفة ⇒ تُطبَّق `zero_cost_policy`.
  none,
}

class ResolvedCostBasis {
  const ResolvedCostBasis(this.cost, this.source);
  final double cost;
  final CostBasisSource source;
  bool get isKnown => cost > 0;
}

/// تُرمى حين لا توجد تكلفة معروفة لصنف يُصرف والسياسة `block`
/// (إعداد «السماح بالبيع بالتكلفة الصفرية» غير مفعّل). تعمل المعاملة rollback.
class OutboundCostRequiredException extends CostRequiredException {
  OutboundCostRequiredException(super.productId, super.productName);

  @override
  String toString() => 'Exception: تعذّر الصرف: الصنف "$productName" تكلفته '
      'صفرية ولا توجد له تكلفة معروفة (لا متوسط تكلفة ولا فاتورة شراء). '
      'أدخل فاتورة شراء أو سجّل تسوية جردية بتكلفة للصنف أولاً، أو فعّل '
      'إعداد «السماح بالبيع بالتكلفة الصفرية» ثم أعد المحاولة.';
}

/// مُحلِّل تكلفة واحد للصوادر المخزنية غير البيعية. الترتيب:
/// 1) `products.cost_price` (> 0) — المتوسط المرجّح للمنشأة، نفس أساس البيع.
/// 2) `inventory_balances.average_cost` للمستودع (> 0) — حارس للصفر فقط.
/// 3) متوسط الشراء بوحدة الأساس.
/// 4) لا شيء ⇒ `zero_cost_policy`: `block` يرمي
///    [OutboundCostRequiredException]، `warn` يسجّل ويحفظ بصفر، `allow` صامت.
/// لا يُغيّر `cost_price` أبداً (الصادر لا يمسّ المتوسط).
class CostBasisResolver {
  CostBasisResolver(this._db);
  final AppDatabase _db;

  Future<ResolvedCostBasis> resolveOutbound({
    required Product product,
    required int warehouseId,
  }) async {
    if (product.costPrice > 0) {
      return ResolvedCostBasis(product.costPrice, CostBasisSource.productWac);
    }
    final balance = await (_db.select(_db.inventoryBalances)
          ..where((b) => b.productId.equals(product.id))
          ..where((b) => b.warehouseId.equals(warehouseId)))
        .getSingleOrNull();
    if (balance != null && balance.averageCost > 0) {
      return ResolvedCostBasis(
          balance.averageCost, CostBasisSource.warehouseAverage);
    }
    final avg = await SaleCostResolver(_db).purchaseAverageCost(product.id);
    if (avg > 0) return ResolvedCostBasis(avg, CostBasisSource.purchaseAverage);
    return const ResolvedCostBasis(0, CostBasisSource.none);
  }

  /// [resolveOutbound] + تطبيق السياسة عند غياب التكلفة (للأصناف المتعقَّبة).
  Future<ResolvedCostBasis> resolveForIssue({
    required Product product,
    required int warehouseId,
    required double quantity,
    required String reference,
  }) async {
    final r = await resolveOutbound(product: product, warehouseId: warehouseId);
    if (r.isKnown || !product.trackInventory) return r;
    final policy = await SaleCostResolver(_db).policy();
    if (policy == 'block') {
      throw OutboundCostRequiredException(product.id, product.name);
    }
    if (policy == 'warn') {
      await DiagnosticLogger.log(
        'ZERO-COST',
        'outbound $reference productId=${product.id} '
            'warehouseId=$warehouseId qty=$quantity saved at zero cost under '
            'warn policy',
      );
    }
    return r;
  }
}
