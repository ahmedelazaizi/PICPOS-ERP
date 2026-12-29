import '../../entities/cart_item_entity.dart';
import '../../entities/selected_modifier.dart';

/// بصمةُ إضافاتِ السطر: لا يهمّ ترتيبُ اختيارها.
String cartModifiersKey(List<SelectedModifier> modifiers) => (modifiers
        .map((m) => '${m.itemId}:${m.extraPrice}:${m.quantityLevel.code}')
        .toList()
      ..sort())
    .join('|');

/// Resolves the two cart-merge flags from the POS «منع تراكم الأصناف» setting.
///
/// The setting only ever meant one thing: **a weighed item gets its own line
/// per weighing**, so the cashier can see 0.750 + 0.400 as two readings from
/// the scale instead of an opaque 1.150. It was never meant to stop counted
/// items from accumulating — two taps on the same bottle of water is a
/// quantity of 2, not two lines.
///
/// The old call sites passed the raw setting as `forceNewEntry` for EVERY
/// product, which inverted it in practice: [AddToCartUseCase]'s
/// `(!isSoldByWeight || mergeWeight)` clause already blocked weighed items
/// from merging (callers never passed `mergeWeight` on the tap path), so the
/// toggle had no effect on weighed items at all and its entire effect landed
/// on counted ones — the exact opposite of its name and purpose.
///
/// Centralised here so the tap path, the barcode path and both product
/// brands can never drift apart on it again.
({bool forceNewEntry, bool mergeWeight}) resolveStackingFlags({
  required bool isSoldByWeight,
  required bool preventStacking,
}) =>
    (
      forceNewEntry: isSoldByWeight && preventStacking,
      mergeWeight: isSoldByWeight && !preventStacking,
    );

/// Use case for adding item to cart
///
/// Pure business logic - no UI or database dependencies
class AddToCartUseCase {
  /// Execute the use case
  ///
  /// Returns updated cart list with the new item added or quantity updated
  List<CartItemEntity> execute({
    required List<CartItemEntity> currentCart,
    required int productId,
    required String productName,
    required String productCode,
    required double unitPrice,
    double quantity = 1,
    double? customPrice,
    double taxRate = 0,
    bool taxExempt = false,
    bool isSoldByWeight = false,
    int? categoryId,
    bool forceNewEntry =
        false, // New: For offers - prevents merging with existing items
    bool mergeWeight =
        false, // When true, weight items accumulate quantity (barcode scans)
    int? unitId,
    String? unitName,
    double quantityInBase = 1,
    List<SelectedModifier> modifiers = const [],
    String? itemNote,
    String? note,
    int? priceListId,
    String? priceChannel,
  }) {
    // مفتاحُ الدمج: الصنفُ والوحدةُ والسعرُ وقائمتُه والإضافاتُ والملاحظة، على **كلّ**
    // السطور لا على أوّل سطرٍ للصنف.
    final modifiersKey = cartModifiersKey(modifiers);
    bool sameConfiguration(CartItemEntity item) =>
        item.quantityInBase == quantityInBase &&
        (quantityInBase == 1 || item.selectedUnitId == unitId) &&
        cartModifiersKey(item.modifiers) == modifiersKey &&
        (item.itemNote ?? '') == (itemNote ?? '') &&
        item.priceListId == priceListId;

    // Exception to the price key: merge at the base price into a line an offer
    // priced. The cart re-evaluates its offers right after every add: complete
    // sets keep the offer price and the extra units go back to the normal
    // price, whatever the scan order was.
    bool samePrice(CartItemEntity item) =>
        customPrice == null ||
        (customPrice - item.effectivePrice).abs() < 0.0005 ||
        ((item.offerBasePrice != null ||
                (item.note?.startsWith('عرض:') ?? false)) &&
            customPrice == (item.offerBasePrice ?? item.unitPrice));

    final existingIndex = currentCart.indexWhere(
      // سطرُ المرتجع بلا فاتورة (`returned`) لا يستقبل بيعاً: دمجُ وحدةِ بيعٍ
      // فيه كان سيقلبها مرتجعاً (بند ٤).
      (item) =>
          item.productId == productId &&
          item.itemType != CartItemType.returned &&
          !item.offerGift &&
          item.combo == null &&
          !item.comboPortion &&
          !(item.note?.startsWith('عرض (يدوي):') ?? false) &&
          sameConfiguration(item) &&
          samePrice(item),
    );

    // Don't merge if: sold by weight (unless mergeWeight) or forced new entry.
    final shouldMerge =
        existingIndex >= 0 &&
        (!isSoldByWeight || mergeWeight) &&
        !forceNewEntry;

    if (shouldMerge) {
      // Update existing item quantity (not for weight-based products)
      final target = currentCart[existingIndex];
      final updated = target.copyWith(quantity: target.quantity + quantity);

      return [
        ...currentCart.sublist(0, existingIndex),
        updated,
        ...currentCart.sublist(existingIndex + 1),
      ];
    } else {
      // Add new item
      final newItem = CartItemEntity(
        productId: productId,
        productName: productName,
        productCode: productCode,
        quantity: quantity,
        unitPrice: unitPrice,
        customPrice: customPrice,
        // B3: an exempt line stores rate 0 (`effectiveItemTaxRate`).
        taxRate: taxExempt ? 0 : taxRate,
        taxAmount: taxExempt
            ? 0
            : (quantity * (customPrice ?? unitPrice)) * (taxRate / 100),
        taxExempt: taxExempt,
        categoryId: categoryId,
        isSoldByWeight: isSoldByWeight,
        selectedUnitId: unitId,
        selectedUnitName: unitName,
        quantityInBase: quantityInBase,
        modifiers: modifiers,
        itemNote: itemNote,
        note: note,
        priceListId: priceListId,
        priceChannel: priceChannel,
      );

      return [...currentCart, newItem];
    }
  }
}
