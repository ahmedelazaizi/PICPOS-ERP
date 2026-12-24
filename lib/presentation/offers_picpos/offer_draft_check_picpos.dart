// فحصُ مسوّدة العرض قبل الحفظ: مدخلاتُ نوعه ثمّ أنّ الباقةَ تخفيضٌ فعلاً.
// خرج من offer_dialogs_picpos.dart (سقف الحجم).
part of 'offers_picpos_screen.dart';

/// رسالةُ سبب رفض الحفظ، أو `null`.
Future<String?> _offerDraftError(
  IProductRepository productRepo,
  List<Map<String, dynamic>> selectedItems, {
  required String type,
  required double price,
  required TextEditingController discount,
  required TextEditingController buyQty,
  required TextEditingController getQty,
  required TextEditingController minQty,
  required TextEditingController maxUses,
  required TextEditingController timeStart,
  required TextEditingController timeEnd,
  required DateTime? startDate,
  required DateTime? endDate,
}) async {
  final priced = <({double quantity, double salePrice})>[];
  for (final item in selectedItems) {
    final p = await productRepo.getProductById(item['productId'] as int);
    if (p == null) continue;
    priced.add((
      quantity: item['quantity'] as double,
      salePrice: p.salePrice,
    ));
  }
  final inputError = offerInputError(
    type: type,
    discountText: discount.text,
    buyQtyText: buyQty.text,
    getQtyText: getQty.text,
    minQtyText: minQty.text,
    maxUsesText: maxUses.text,
    timeStartText: timeStart.text,
    timeEndText: timeEnd.text,
    startDate: startDate,
    endDate: endDate,
    items: priced,
  );
  if (inputError != null) return inputError;

  // دفاع في العمق: عرض حزمة سعره ≥ مجموع أسعار بيع أصنافه بيرفع الأسعار بدل
  // ما يخفّضها. الحارس الحقيقي عند التطبيق (`CartPricingService`) لأن
  // `salePrice` ممكن ينزل على جهاز تاني بعد الحفظ — ده هنا عشان نمسك غلطة
  // الكتابة وقت ما الموظف لسه شايف الشاشة.
  if (type != 'bundle') return null;
  final normalTotal =
      priced.fold<double>(0, (s, i) => s + i.salePrice * i.quantity);
  if (normalTotal <= 0 || price < normalTotal) return null;
  return tr('سعر العرض ({price}) أعلى من أو يساوي مجموع أسعار بيع الأصناف ({normalTotal}) — العرض بهذا السعر سيرفع الأسعار بدل خفضها.', {'price': price, 'normalTotal': normalTotal});
}
