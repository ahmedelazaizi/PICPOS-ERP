// DEFECT-028 المرحلة C — تكلفة زيادة الجرد (فائض).
//
// تسوية الجرد كانت تقيّم الزيادة بـ`products.cost_price` ولا تحدّثه، فيبقى
// الصنف الداخل بالجرد بتكلفة صفر ويُضطر البيع إلى «إنقاذ بمتوسط المستودع».
// الآن الزيادة تدخل بتكلفة وحدة (من المستخدم، أو من [CostBasisResolver]) وتُمزج
// في المتوسط المرجّح للمنشأة قبل رفع الرصيد (كالشراء والتصنيع). عند غياب أي
// تكلفة تحكم `zero_cost_policy` (block يمنع، warn يسجّل ويحفظ بصفر، allow صامت)
// — الحارس لا يُتجاوز.
import 'cost_basis_resolver.dart';
import 'database.dart';

extension InventorySurplusCosting on AppDatabase {
  /// تكلفة وحدة زيادة جرد [quantity] (> 0) وتحديث `cost_price` بالمتوسط
  /// المرجّح. يجب استدعاؤها **قبل** `adjustStock` لأن المتوسط يقرأ الرصيد
  /// الحالي. [unitCost] تكلفة أدخلها المستخدم (تُعتمد إن كانت > 0).
  Future<double> costSurplusAndBlendWac({
    required int productId,
    required int warehouseId,
    required double quantity,
    required String reference,
    double? unitCost,
  }) async {
    final product = await getProductById(productId);
    if (product == null || quantity <= 0) return unitCost ?? 0;
    double cost;
    var blend = true;
    if (unitCost != null && unitCost > 0) {
      cost = unitCost;
    } else {
      final r = await CostBasisResolver(this).resolveForIssue(
        product: product,
        warehouseId: warehouseId,
        quantity: quantity,
        reference: reference,
      );
      cost = r.cost;
      // تكلفة المنشأة نفسها: المزج بها لا يغيّر شيئاً.
      blend = r.source != CostBasisSource.productWac;
    }
    if (cost > 0 && blend) {
      await updateProductWAC(
        productId: productId,
        newQuantity: quantity,
        newUnitCost: cost,
      );
    }
    return cost;
  }
}
