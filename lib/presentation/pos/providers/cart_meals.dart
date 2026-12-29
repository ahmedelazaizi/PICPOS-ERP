// الوجبةُ في السلّة سطرٌ واحدٌ للكاشير: كلُّ فعلٍ على سطرها يشمل مكوّناتها، فلا
// تصل الفاتورةَ وجبةٌ بحصصٍ أو كميّاتٍ لا يقبلها حفظُها.
//
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member
part of 'cart_controller.dart';

extension CartMeals on CartController {
  bool _isMeal(int index) =>
      index >= 0 &&
      index < state.items.length &&
      state.items[mealSpan(state.items, index).start].combo != null;

  List<CartItemEntity> _mealAt(int index) {
    final span = mealSpan(state.items, index);
    return state.items.sublist(span.start, span.end);
  }

  /// سعرُ الباقة: بلا إضافات البدائل ولا إضافات السطر.
  double _packageOf(CartItemEntity meal) => NumberUtils.roundCurrency(
      meal.combo!.price - meal.combo!.extras - _extrasOf(meal.modifiers));

  String? _mealNoteOf(CartItemEntity meal) => mealNote(mealParts(meal.combo!),
      composeCartItemNote(meal.modifiers, meal.itemNote));

  /// يضيف [quantity] وجبةً من [product] باختياراتها [choices]، ويضمّها إلى مثلها.
  /// [price] سعرُ الباقة؛ وقائمةُ القناة تتقدّمه. يرجع موضعَ سطرها.
  Future<int> addMeal(
    ProductEntity product,
    List<String> choices, {
    required double quantity,
    required double price,
    List<SelectedModifier> modifiers = const [],
    String? itemNote,
  }) async {
    final note =
        itemNote == null || itemNote.trim().isEmpty ? null : itemNote.trim();
    final menu = await ref.read(comboRepositoryProvider).menuOf(product.id);
    final extras = (menu?.extraOf(choices) ?? 0) + _extrasOf(modifiers);
    final channel = _channelFor(product.id);
    final chosen = [...choices]..sort();
    bool same(CartItemEntity i) =>
        i.combo != null &&
        i.productId == product.id &&
        i.itemType == CartItemType.normal &&
        i.priceChannel == channel &&
        listEquals([...i.combo!.choices]..sort(), chosen) &&
        cartModifiersKey(i.modifiers) == cartModifiersKey(modifiers) &&
        (i.itemNote ?? '') == (note ?? '');

    ({int at, LinePriceQuote? listed, double package}) target() {
      for (final (index, i) in state.items.indexed) {
        if (!same(i)) continue;
        final listed = listQuote(product.id, quantity: i.quantity + quantity);
        final package = listed?.listed ?? price;
        final before = i.priceListId == null
            ? package
            : listQuote(product.id, quantity: i.quantity)?.listed;
        if (i.priceListId == listed?.priceListId &&
            before != null &&
            (_packageOf(i) - before).abs() < 0.0005) {
          return (at: index, listed: listed, package: package);
        }
      }
      final listed = listQuote(product.id, quantity: quantity);
      return (at: -1, listed: listed, package: listed?.listed ?? price);
    }

    final fresh = target();
    final lines = await ref.read(comboRepositoryProvider).cartLines(
          CartItemEntity(
            productId: product.id,
            categoryId: product.categoryId,
            productName: product.name,
            productCode: product.code,
            barcode: product.barcode,
            quantity: quantity,
            unitPrice: NumberUtils.roundCurrency(fresh.package + extras),
            taxRate: product.taxExempt ? 0 : product.taxRate,
            taxExempt: product.taxExempt,
            modifiers: modifiers,
            itemNote: note,
            priceListId: fresh.listed?.priceListId,
            priceChannel: channel,
          ),
          choices,
        );
    lines[0] = lines[0].copyWith(note: _mealNoteOf(lines[0]));

    // السلّةُ قد تغيّرت أثناء القراءة.
    final now = target();
    var index = now.at;
    if (index < 0) {
      index = state.items.length;
      state = state.copyWith(items: [...state.items, ...lines]);
    } else {
      final group = [
        for (final line
            in mealAtPrice(_mealAt(index), now.package + extras))
          line.copyWith(quantity: line.quantity + quantity),
      ];
      group[0] = _onList(group[0], now.listed?.priceListId);
      state = state.copyWith(items: withMeal(state.items, index, group));
    }
    ref.read(checkoutControllerProvider.notifier).clearError();
    _logAction(
      'cart_add',
      product.id,
      tr('إضافة للسلة: {p0} × {quantity}',
          {'p0': product.name, 'quantity': quantity}),
      (now.package + extras) * quantity,
    );
    _tryAutoApplyOffers();
    return index;
  }

  CartItemEntity _onList(CartItemEntity meal, int? priceListId) {
    final channel = meal.priceChannel;
    return meal
        .copyWith(clearPriceList: true)
        .copyWith(priceListId: priceListId, priceChannel: channel);
  }

  void _setMealQuantity(int index, double quantity) {
    if (quantity <= 0) return _removeMeal(index);
    var group = _mealAt(index);
    final meal = group.first;
    if (meal.priceChannel case final channel?) {
      LinePriceQuote? at(double q) =>
          _quoteOf(meal.productId, channel: channel, quantity: q);
      final (current, next) = (at(meal.quantity), at(quantity));
      // سعرٌ وضعته القاعدةُ يتبع شريحةَ الكمية؛ واليدويُّ يبقى.
      if (current != null &&
          next != null &&
          current.priceListId == meal.priceListId &&
          (current.listed - _packageOf(meal)).abs() < 0.0005 &&
          (next.listed != current.listed ||
              next.priceListId != current.priceListId)) {
        group = mealAtPrice(
            group, meal.combo!.price - current.listed + next.listed);
        group[0] = _onList(group[0], next.priceListId);
      }
    }
    state = state.copyWith(
        items: withMeal(state.items, index,
            [for (final line in group) line.copyWith(quantity: quantity)]));
    _tryAutoApplyOffers();
    _logAction(
      'pos_item_qty_change',
      meal.productId,
      tr('تغيير كمية: {p0} إلى {quantity}',
          {'p0': meal.productName, 'quantity': quantity}),
      group.first.combo!.price * quantity,
    );
  }

  void _setMealPrice(int index, double price) {
    final group = _mealAt(index);
    final before = group.first.combo!.price;
    if (before == price) return;
    final priced = mealAtPrice(group, price);
    priced[0] = priced[0].copyWith(clearPriceList: true);
    state = state.copyWith(items: withMeal(state.items, index, priced));
    _logAction(
      'price_edit',
      priced.first.productId,
      tr('تعديل سعر: {p0}', {'p0': priced.first.productName}),
      priced.first.combo!.price * priced.first.quantity,
    );
  }

  void _setMealDiscount(int index, double percent) {
    final group = [
      for (final line in _mealAt(index))
        line.copyWith(discountPercent: percent.clamp(0, 100)),
    ];
    state = state.copyWith(items: withMeal(state.items, index, group));
    _logAction(
      'item_discount',
      group.first.productId,
      tr('خصم على صنف: {p0} — {p1}%', {
        'p0': group.first.productName,
        'p1': percent.toStringAsFixed(0),
      }),
      group.first.shownSubtotal * (percent / 100),
    );
  }

  void _removeMeal(int index) {
    final start = mealSpan(state.items, index).start;
    final group = _mealAt(index);
    final meal = group.first;
    _removedFrom[meal] = start;
    _removedPortions[meal] = group.sublist(1);
    state = state.copyWith(
      items: withMeal(state.items, index, const []),
      deletedItems: [...state.deletedItems, meal],
    );
    _logAction(
      'cart_remove',
      meal.productId,
      tr('إزالة من السلة: {p0} × {p1}',
          {'p0': meal.productName, 'p1': meal.quantity}),
      meal.shownNet,
    );
    _tryAutoApplyOffers();
  }

  void _setMealModifiers(int index, List<SelectedModifier> modifiers) {
    final group = _mealAt(index);
    final meal = group.first;
    if (cartModifiersKey(meal.modifiers) == cartModifiersKey(modifiers)) return;
    final priced = mealAtPrice(
        group,
        meal.combo!.price -
            _extrasOf(meal.modifiers) +
            _extrasOf(modifiers));
    priced[0] = priced[0].copyWith(modifiers: modifiers);
    priced[0] = priced[0].copyWith(note: _mealNoteOf(priced[0]));
    state = state.copyWith(items: withMeal(state.items, index, priced));
  }

  void _setMealNote(int index, String? note) {
    final group = _mealAt(index);
    group[0] = group[0].copyWith(
        itemNote: note, clearItemNote: note == null || note.isEmpty);
    group[0] = group[0].copyWith(note: _mealNoteOf(group[0]));
    state = state.copyWith(items: withMeal(state.items, index, group));
  }

  /// الوجبةُ [item] من [items] على مستوى السعر الجديد، ما لم يكن سعرُها يدوياً.
  List<CartItemEntity>? _mealAtLevel(
      List<CartItemEntity> items, int index, ProductEntity product) {
    final span = mealSpan(items, index);
    final group = items.sublist(span.start, span.end);
    final package = _packageOf(group.first);
    final fromCard = kSalePriceLevels.any((level) =>
        (productPriceAtLevel(product, level) - package).abs() < 0.0005);
    final next = productPriceAtLevel(product, state.priceLevel);
    if (!fromCard || next == package) return null;
    return mealAtPrice(group, group.first.combo!.price - package + next);
  }
}
