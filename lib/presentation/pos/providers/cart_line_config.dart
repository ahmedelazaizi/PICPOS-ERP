// تكوينُ سطرِ السلّة: الإضافةُ والإضافاتُ والملاحظةُ والوحدةُ ومستوى السعر.
// خرجت من cart_controller.dart (سقف الحجم).
//
// القاعدةُ الواحدة: **أساسُ السطر = سعرُه الحاليّ − إضافاتُه الحاليّة**. فتغييرُ
// الإضافات أو الملاحظة لا يمسّ سعرَ الوحدة ولا السعرَ اليدويّ.
//
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member
part of 'cart_controller.dart';

double _extrasOf(List<SelectedModifier> modifiers) =>
    modifiers.fold<double>(0, (sum, m) => sum + m.extraPrice);

/// [base] + إضافاتُ [modifiers]، مقرّباً ولا ينزل تحت الصفر.
double _priceWithExtras(double base, List<SelectedModifier> modifiers) {
  final price = NumberUtils.roundCurrency(base + _extrasOf(modifiers));
  return price < 0 ? 0 : price;
}

extension CartLineConfig on CartController {
  /// يضيف [quantity] من [product] ويُرجع فهرسَ السطر الذي تأثّر فعلاً، أو
  /// `null` إن رُفضت الإضافة (حارسُ المخزون).
  ///
  /// [customPrice] سعرُ الأساس (سعرُ الوحدة مثلاً) **قبل** الإضافات.
  int? addItem(
    ProductEntity product, {
    double quantity = 1,
    double? customPrice,
    bool forceNewEntry = false,
    bool mergeWeight = false,
    double? taxRate,
    String? note,
    int? unitId,
    String? unitName,
    double quantityInBase = 1,
    List<SelectedModifier> modifiers = const [],
    String? itemNote,
  }) {
    // Stock validation: block adding if out of stock and negative sale disabled
    // Exception: allow for credit payment (آجل) and exchange mode
    // Cluster 024 / Issue 2 — also honour the install-wide
    // `enable_negative_sales` setting. The previous guard only checked the
    // per-product flag, so even with the global toggle ON the operator
    // couldn't add an out-of-stock item from the POS grid.
    final globalNegativeSales =
        ref.read(enableNegativeSalesProvider).value ?? false;
    if (state.blocksAdd(product, globalNegativeSales: globalNegativeSales)) {
      return null; // Silently refuse — product card already shows "غير متوفر"
    }

    // الكميات **موجبة دايماً**. الاتجاه بييجي من `saleType` على المستند
    // (`sales_mutations_dao.dart:311`) — مش من إشارة السطر. كان فيه هنا
    // `state.isExchangeMode ? -quantity.abs() : quantity` وده كان بيقلب
    // اتجاه المخزون: سالب × مستند مرتجع = المخزون ينقص بدل ما يزيد.
    // Resolve effective price based on the customer's price level
    final cleanNote =
        itemNote == null || itemNote.trim().isEmpty ? null : itemNote.trim();
    final channel = _channelFor(product.id);

    // سعرُ الشريحة بكميةِ السطر بعد الضمّ لا بما أُضيف وحدَه.
    var before = state.items;
    final modifiersKey = cartModifiersKey(modifiers);
    final joined = channel == null ||
            forceNewEntry ||
            (product.isSoldByWeight && !mergeWeight)
        ? -1
        : before.indexWhere((i) =>
            i.combo == null &&
            !i.comboPortion &&
            i.productId == product.id &&
            i.priceChannel == channel &&
            i.itemType == CartItemType.normal &&
            i.quantityInBase == quantityInBase &&
            i.selectedUnitId == unitId &&
            cartModifiersKey(i.modifiers) == modifiersKey &&
            (i.itemNote ?? '') == (cleanNote ?? ''));
    final total = quantity + (joined < 0 ? 0 : before[joined].quantity);
    final listed = listQuote(product.id,
        quantity: total, unitId: unitId, factor: quantityInBase);
    if (joined >= 0) {
      before = [...before]..[joined] = _atQuantity(before[joined], total);
    }

    final effectivePrice = listed?.listed ?? _resolvePrice(product);
    final base = listed?.listed ?? customPrice ?? effectivePrice;
    final price = modifiers.isEmpty ? base : _priceWithExtras(base, modifiers);

    final updatedItems = _addToCartUseCase.execute(
      currentCart: before,
      productId: product.id,
      productName: product.name,
      productCode: product.code,
      unitPrice: effectivePrice,
      quantity: quantity,
      customPrice: price,
      taxRate: taxRate ?? product.taxRate,
      taxExempt: product.taxExempt,
      categoryId: product.categoryId,
      isSoldByWeight: product.isSoldByWeight,
      forceNewEntry: forceNewEntry,
      mergeWeight: mergeWeight,
      unitId: unitId,
      unitName: unitName,
      quantityInBase: quantityInBase,
      modifiers: modifiers,
      itemNote: cleanNote,
      note: composeCartItemNote(modifiers, cleanNote),
      priceListId: listed?.priceListId,
      priceChannel: channel,
    );
    final affected = updatedItems.length > before.length
        ? updatedItems.length - 1
        : List.generate(before.length, (i) => i)
            .firstWhere((i) => !identical(before[i], updatedItems[i]));
    state = state.copyWith(items: updatedItems);

    // Clear previous checkout errors when user modifies cart
    ref.read(checkoutControllerProvider.notifier).clearError();

    // Activity log - non-blocking
    _logAction(
      'cart_add',
      product.id,
      tr('إضافة للسلة: {p0} × {quantity}',
          {'p0': product.name, 'quantity': quantity}),
      price * quantity,
    );

    // Auto-apply offers after adding item
    _tryAutoApplyOffers();
    return affected;
  }

  /// Update modifiers (addons/options) for a specific cart item
  void updateItemModifiers(int index, List<SelectedModifier> modifiers) {
    if (index < 0 || index >= state.items.length) return;
    if (_isMeal(index)) return _setMealModifiers(index, modifiers);
    final item = state.items[index];
    // الإضافاتُ نفسُها (كتابةُ ملاحظةٍ من الحوار) لا تمسّ السعرَ ولا العرض.
    if (cartModifiersKey(item.modifiers) == cartModifiersKey(modifiers)) return;

    final wasOffer = isOfferLine(item);
    final plain = wasOffer ? detachOffer(item) : item;
    final base = wasOffer && item.offerBasePrice == null
        ? item.unitPrice
        : plain.effectivePrice - _extrasOf(item.modifiers);

    // شيل آخر معدِّل من صنف بلا ملاحظة يدوية ⇒ النص المركّب المفروض يبقى
    // فاضي. من غير `clearNote` كان بيفضل بالمعدِّلات القديمة رغم إن
    // `modifiers` بقت فاضية، فالمطبوع بيقول غير اللي في السلة.
    final composed = composeCartItemNote(modifiers, item.itemNote);
    final updatedItems = List<CartItemEntity>.from(state.items);
    updatedItems[index] = item.copyWith(
      modifiers: modifiers,
      note: composed,
      clearNote: composed == null,
      customPrice: _priceWithExtras(base, modifiers),
      clearOffer: true,
    );
    state = state.copyWith(items: updatedItems);
    if (wasOffer) _tryAutoApplyOffers();
  }

  /// Update manual note for a specific cart item
  void updateItemNote(int index, String? note) {
    if (index < 0 || index >= state.items.length) return;
    if (_isMeal(index)) return _setMealNote(index, note);
    final item = state.items[index];

    final composed = composeCartItemNote(item.modifiers, note);
    final updatedItems = List<CartItemEntity>.from(state.items);
    var updated = item.copyWith(
      itemNote: note,
      clearItemNote: note == null || note.isEmpty,
      note: composed,
      clearNote: composed == null,
    );
    // ملاحظةُ الكاشير لا تمحو اسمَ العرض: بدونه يُخصَم السطرُ مرّتين.
    if (isOfferLine(item) && isOfferLineNote(item.note)) {
      updated = updated.copyWith(
          note: composeOfferLineNote(item.note!.split(' | ').first, updated));
    }
    updatedItems[index] = updated;
    state = state.copyWith(items: updatedItems);
  }

  /// Update the selected unit for a cart item (UOM switching)
  /// Adjusts price to the unit's sale price and sets quantityInBase
  /// for correct base-unit stock deduction and COGS calculation.
  void updateItemUnit(
    int index, {
    required int unitId,
    required String unitName,
    required double quantityInBase,
    required double unitSalePrice,
  }) {
    if (index < 0 || index >= state.items.length || _isMeal(index)) return;
    final item = state.items[index];

    final updatedItems = List<CartItemEntity>.from(state.items);
    // الوحدةُ الجديدةُ لها سعرُها: يُفَكّ العرضُ ثمّ يُعاد تقييمُه عليها.
    final base = isOfferLine(item) ? detachOffer(item) : item;
    final channel = _channelFor(item.productId);
    final listed = listQuote(item.productId,
        quantity: item.quantity, unitId: unitId, factor: quantityInBase);
    final price = listed?.listed ?? unitSalePrice;
    updatedItems[index] = base.copyWith(
      selectedUnitId: unitId,
      selectedUnitName: unitName,
      quantityInBase: quantityInBase,
      unitPrice: listed?.listed ??
          // سطرٌ خرج من قائمته يعود أساسُه إلى سعر البطاقة.
          (item.priceListId == null ? null : _cardPriceOf(item.productId)),
      customPrice: item.modifiers.isEmpty
          ? price
          : _priceWithExtras(price, item.modifiers),
      clearPriceList: true,
    ).copyWith(priceListId: listed?.priceListId, priceChannel: channel);
    state = state.copyWith(items: updatedItems);
    _tryAutoApplyOffers();

    _logAction(
      'unit_change',
      item.productId,
      tr('تغيير وحدة: {p0} → {unitName} (×{quantityInBase})', {
        'p0': item.productName,
        'unitName': unitName,
        'quantityInBase': quantityInBase
      }),
      price * item.quantity,
    );
  }

  /// يعيد تسعيرَ **الحبّة العاديّة** على مستوى السعر الحاليّ مع إبقاء إضافاتها.
  /// الوحداتُ (الكرتونة…) والسعرُ اليدويُّ وسعرُ قائمة القناة لا يُمسّون.
  Future<void> recalculateAllPrices() async {
    if (state.items.isEmpty) return;

    final productRepo = ref.read(productRepositoryProvider);
    final products = <int, ProductEntity?>{};
    for (final id in {for (final i in state.items) i.productId}) {
      // Fetch fresh product info to get prices for all levels
      products[id] = await productRepo.getProductById(id);
    }

    final updatedItems = List<CartItemEntity>.from(state.items);
    var changed = false;
    for (var i = 0; i < updatedItems.length; i++) {
      final item = updatedItems[i];
      final product = products[item.productId];
      if (product == null || item.quantityInBase != 1) continue;
      if (item.priceListId != null || item.comboPortion) continue;
      if (item.combo != null) {
        final meal = _mealAtLevel(updatedItems, i, product);
        if (meal != null) {
          updatedItems.setRange(i, i + meal.length, meal);
          changed = true;
        }
        continue;
      }
      if (isManualOfferLine(item) || item.offerGift) continue;

      final auto = isAutoOfferLine(item);
      // سعرُ السطر قبل أيّ عرض.
      final listed =
          auto ? item.offerBasePrice ?? item.unitPrice : item.effectivePrice;
      // ما خالف «سعرَ المستوى + الإضافات» كتبه إنسانٌ أو وحدةٌ بسعرها.
      if ((listed - _extrasOf(item.modifiers) - item.unitPrice).abs() >
          0.0005) {
        continue;
      }

      final newUnit =
          CartController.resolveProductPrice(product, state.priceLevel);
      if (newUnit == item.unitPrice) continue;
      final newPrice = item.modifiers.isEmpty
          ? newUnit
          : _priceWithExtras(newUnit, item.modifiers);
      // على سطر العرض يتبع الأساسُ وحدَه؛ الجولةُ أدناه تعيد تسعيرَ العرض عليه.
      updatedItems[i] = auto
          ? item.copyWith(unitPrice: newUnit, offerBasePrice: newPrice)
          : item.copyWith(unitPrice: newUnit, customPrice: newPrice);
      changed = true;
    }

    if (changed) {
      state = state.copyWith(items: updatedItems);
      // Also re-apply offers as price changes might affect bundle calculations
      _tryAutoApplyOffers();
    }
  }
}
