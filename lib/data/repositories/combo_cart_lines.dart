// الوجبةُ في السلّة: السطرُ الأبُ بصفر، وتحته سطرٌ لكلِّ مكوّنٍ بحصّته وضريبته،
// فيحسب محرّكُ الضريبة والخصم والمخزون القائم دون محرّكٍ ثانٍ. وكميّةُ سطر
// المكوّن هي عددُ الوجبات، ومعاملُ وحدته كميّتُه في الوجبة: حصّتُه بالفلس تبقى
// صحيحةً على مرتجع أيِّ عددٍ منها.
import '../../domain/entities/cart_item_entity.dart';
import '../database/database.dart';

extension ComboCartLines on AppDatabase {
  /// [meal] (سطرٌ واحدٌ بسعر الوجبة) ← الأبُ ومكوّناتُه. [newChoice] لاختيارٍ
  /// جديدٍ على هذا الجهاز لا لوجبةٍ محفوظةٍ على طلب.
  Future<List<CartItemEntity>> comboCartLines(
      CartItemEntity meal, List<String> choices,
      {bool newChoice = false}) async {
    final resolved = await comboMeal(
        meal.productId, choices, meal.effectivePrice,
        newChoice: newChoice);
    final portions = <CartItemEntity>[];
    for (final p in resolved.portions) {
      final product = (await getProductById(p.productId))!;
      portions.add(CartItemEntity(
        productId: product.id,
        categoryId: product.categoryId,
        productName: product.name,
        productCode: product.code,
        barcode: product.barcode,
        quantity: meal.quantity,
        unitPrice: p.share,
        quantityInBase: p.quantity,
        discountPercent: meal.discountPercent,
        taxRate: p.taxExempt ? 0 : p.taxRate,
        taxExempt: p.taxExempt,
        isSoldByWeight: product.isSoldByWeight,
        priceFixed: true,
        comboPortion: true,
      ));
    }
    return [
      // عرضٌ على صنف الوجبة لا يعيد تسعير أبيها.
      meal.copyWith(
          unitPrice: 0, customPrice: 0, combo: resolved, priceFixed: true),
      ...portions,
    ];
  }
}
