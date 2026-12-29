// أنواعُ العروض الأربعةُ كما تطبّقها الجولةُ التلقائيّة على [items] في مكانها.
// خرجت من cart_controller.dart (سقف الحجم).
part of 'cart_controller.dart';

/// يسعّر حتى [maxSets] طقماً من الباقة [offer] على السطور العاديّة في [items].
///
/// الأصنافُ تُقاس على مستوى سعرٍ واحد ([priceLevel] أوّلاً): الكرتونةُ والسطرُ
/// المعدَّلُ سعرُه أو ذو الإضافات المدفوعة لا يدخل الطقم، والطقمُ الذي سعرُه
/// العاديُّ لا يزيد على سعر العرض يبقى بسعره.
Future<void> _applyBundleOffer(
  IProductRepository productRepo,
  Offer offer,
  List<OfferItem> offerItems,
  List<CartItemEntity> items, {
  required String priceLevel,
  required int maxSets,
  int requested = 0,
}) async {
  final needed = <int, double>{};
  for (final oi in offerItems) {
    if (oi.quantity <= 0) return;
    needed[oi.productId] = (needed[oi.productId] ?? 0) + oi.quantity;
  }
  if (needed.isEmpty || maxSets <= 0) return;
  final products = <ProductEntity>[];
  for (final id in needed.keys) {
    final product = await productRepo.getProductById(id);
    if (product == null) return;
    products.add(product);
  }

  for (final level in {priceLevel, ...kSalePriceLevels}) {
    final prices = [for (final p in products) productPriceAtLevel(p, level)];
    bool fits(CartItemEntity i, int p) =>
        i.productId == products[p].id &&
        i.combo == null &&
        !i.comboPortion &&
        !isOfferLine(i) &&
        i.itemType == CartItemType.normal &&
        i.quantityInBase == 1 &&
        // سطرُ قائمةِ القناة يدخل بسعر قائمته، ويوزَّع الطقمُ على أسعار البطاقة.
        (i.effectivePrice - (i.priceListId == null ? prices[p] : i.unitPrice))
                .abs() <
            0.0005;

    var sets = maxSets;
    for (var p = 0; p < products.length; p++) {
      final available = items
          .where((i) => fits(i, p))
          .fold<double>(0, (s, i) => s + i.quantity);
      final times =
          (available / needed[products[p].id]! + 1e-9).floor();
      if (times < sets) sets = times;
    }
    final priced = priceOfferSets(
      offerPrice: offer.offerPrice,
      sets: sets,
      items: [
        for (var p = 0; p < products.length; p++)
          (quantity: needed[products[p].id]!, basePrice: prices[p]),
      ],
    );
    if (priced == null) continue;
    // قائمةُ قناةٍ أرخصُ من الطقم: يبقى سعرُها.
    var normal = 0.0;
    for (var p = 0; p < products.length; p++) {
      final cheapest = items
          .where((i) => fits(i, p))
          .fold<double>(double.infinity,
              (low, i) => i.effectivePrice < low ? i.effectivePrice : low);
      normal += cheapest * needed[products[p].id]!;
    }
    if (NumberUtils.roundCurrency(normal - offer.offerPrice) <= 0) continue;

    final label = tr('عرض: {p0}{p1}',
        {'p0': offer.name, 'p1': sets > 1 ? ' x$sets' : ''});
    for (var p = 0; p < products.length; p++) {
      for (final segment in priced[p]) {
        var remaining = segment.quantity;
        for (var i = 0; i < items.length && remaining > 1e-9; i++) {
          final item = items[i];
          if (!fits(item, p)) continue;
          final taken = item.quantity < remaining ? item.quantity : remaining;
          items[i] = item.copyWith(
            quantity: taken,
            customPrice: segment.unitPrice,
            offerId: offer.id,
            offerBasePrice: item.effectivePrice,
            offerRequested: requested < sets ? requested : sets,
            note: composeOfferLineNote(label, item),
          );
          final rest = item.quantity - taken;
          if (rest > 1e-9) {
            // الزائدُ عن الأطقم بسعره العاديّ في سطرٍ مستقلّ.
            items.insert(i + 1, item.copyWith(quantity: rest));
          }
          remaining -= taken;
        }
      }
    }
    return;
  }
}

/// السعرُ عدّله الكاشيرُ بيده، أو حُفظ على طلب طاولة: لا يُطبَّق فوقه خصمُ عرض.
bool _isManuallyPriced(CartItemEntity i) =>
    i.priceFixed ||
    i.selectedUnitId == null &&
    i.quantityInBase == 1 &&
    (i.effectivePrice -
                i.unitPrice -
                i.modifiers.fold<double>(0, (s, m) => s + m.extraPrice))
            .abs() >
        0.0005;

/// Buy X Get Y: if product qty >= buyQuantity, add getQuantity free items.
Future<void> _applyBuyXGetYOffer(
  IOffersRepository offersRepo,
  IProductRepository productRepo,
  Offer offer,
  List<CartItemEntity> items, {
  required int maxSets,
}) async {
  // صفرٌ (بيانات قديمة) يقسم على صفر فيُسقط كلَّ العروض.
  if ((offer.buyQuantity ?? 0) <= 0 || (offer.getQuantity ?? 0) <= 0) return;
  final offerItems = await offersRepo.getOfferItems(offer.id);
  if (offerItems.isEmpty) return;

  var usesLeft = maxSets;
  for (final oi in offerItems) {
    // Count quantity of this product in cart (base items only)
    double cartQty = 0;
    for (final item in items) {
      if (item.productId == oi.productId &&
          item.combo == null &&
          !item.comboPortion &&
          !isOfferLine(item) &&
          item.quantityInBase == 1) {
        cartQty += item.quantity;
      }
    }

    var sets = (cartQty / offer.buyQuantity!).floor();
    if (sets > usesLeft) sets = usesLeft;
    if (sets <= 0) continue;
    usesLeft -= sets;
    final freeQty = sets * offer.getQuantity!;

    final product = await productRepo.getProductById(oi.productId);
    if (product == null) continue;

    // Add free items
    items.add(CartItemEntity(
      productId: product.id,
      categoryId: product.categoryId,
      productName: product.name,
      productCode: product.code,
      barcode: product.barcode,
      unitPrice: product.salePrice,
      quantity: freeQty.toDouble(),
      customPrice: 0, // Free!
      taxExempt: product.taxExempt,
      isSoldByWeight: product.isSoldByWeight,
      note: tr('عرض: {p0} (مجاني)', {'p0': offer.name}),
      offerId: offer.id,
      offerGift: true,
    ));
  }
}

/// Percentage discount: apply % off to matching products/categories.
Future<void> _applyPercentageOffer(
  IOffersRepository offersRepo,
  Offer offer,
  List<CartItemEntity> items,
) async {
  if (offer.discountValue == null || offer.discountValue! <= 0) return;
  final percent = offer.discountValue!.clamp(0.0, 100.0).toDouble();
  final percentText = percent == percent.roundToDouble()
      ? percent.toStringAsFixed(0)
      : '$percent';

  for (int i = 0; i < items.length; i++) {
    final item = items[i];
    if (isOfferLine(item) || _isManuallyPriced(item)) continue;

    bool matches = false;
    // Category match
    if (offer.categoryId != null && item.categoryId == offer.categoryId) {
      matches = true;
    }
    // Product-level match via offer items
    if (!matches) {
      final offerItems = await offersRepo.getOfferItems(offer.id);
      if (offerItems.any((oi) => oi.productId == item.productId)) {
        matches = true;
      }
    }
    // Min quantity check
    if (matches && offer.minQuantity != null && item.quantity < offer.minQuantity!) {
      matches = false;
    }

    if (matches) {
      items[i] = item.copyWith(
        customPrice: _offerPriceOf(offer, item),
        offerId: offer.id,
        offerBasePrice: item.effectivePrice,
        note: composeOfferLineNote(
          tr('عرض: {p0} (-{p1}%)', {'p0': offer.name, 'p1': percentText}),
          item,
        ),
      );
    }
  }
}

/// Fixed discount: subtract a fixed amount from matching product prices.
Future<void> _applyFixedDiscountOffer(
  IOffersRepository offersRepo,
  Offer offer,
  List<CartItemEntity> items,
) async {
  if (offer.discountValue == null || offer.discountValue! <= 0) return;

  for (int i = 0; i < items.length; i++) {
    final item = items[i];
    if (isOfferLine(item) || _isManuallyPriced(item)) continue;

    bool matches = false;
    if (offer.categoryId != null && item.categoryId == offer.categoryId) {
      matches = true;
    }
    if (!matches) {
      final offerItems = await offersRepo.getOfferItems(offer.id);
      if (offerItems.any((oi) => oi.productId == item.productId)) {
        matches = true;
      }
    }
    if (matches && offer.minQuantity != null && item.quantity < offer.minQuantity!) {
      matches = false;
    }

    if (matches) {
      items[i] = item.copyWith(
        customPrice: _offerPriceOf(offer, item),
        offerId: offer.id,
        offerBasePrice: item.effectivePrice,
        note: composeOfferLineNote(
          tr('عرض: {p0} (-{p1})', {'p0': offer.name, 'p1': offer.discountValue!.toStringAsFixed(AppConstants.decimalPlaces)}),
          item,
        ),
      );
    }
  }
}
