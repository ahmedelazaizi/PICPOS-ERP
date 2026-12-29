// تسعيرُ السلّة بقائمة القناة، بالدالّة التي يحاسب بها الرئيسي
// (`resolveLinePrice`). بلا قائمةِ قناةٍ سارية لا يُحمَّل شيءٌ ولا يتغيّر سعر.
//
// الحقائقُ تُحمَّل عند إدخال الصنف ([_CartLinePrices.loadPrices]) وتبقى لسطوره:
// تغييرُ الكمّيّة أو الوحدة بعدها فوريّ. والسطرُ يبقى على قناته: تغييرُ نوع البيع
// لا يعيد تسعيرَه.
part of 'cart_controller.dart';

extension CartSaleChannel on CartState {
  /// نوعُ البيع كما يُكتب على الفاتورة: منصّةُ التوصيل باسمها.
  String get saleType => orderType != 'delivery'
      ? orderType
      : priceLevel == 'retail' || priceLevel == 'wholesale'
          ? 'delivery'
          : priceLevel;

  /// القناةُ التي يُسعَّر بها السطرُ الجديد.
  String get priceChannel => priceChannelOf(saleType, isTable: isTable);
}

/// سعرُ [offer] على السطر [i]. على سعر قائمة: الخصمُ على السعر والإضافاتُ بعده،
/// كما يحسبه الرئيسي.
double _offerPriceOf(Offer offer, CartItemEntity i) {
  if (i.priceListId == null) {
    return offerDiscountedPrice(offer, i.effectivePrice);
  }
  return _priceWithExtras(
      offerDiscountedPrice(offer, i.effectivePrice - _extrasOf(i.modifiers)),
      i.modifiers);
}

mixin _CartLinePrices on Notifier<CartState> {
  final _priceFacts = <int, LinePriceFacts>{};
  int? _priceBranchId;

  /// يحمّل ما يلزم لتسعير [productIds] الآن؛ يُنادى قبل إدخالها.
  Future<void> loadPrices(Set<int> productIds) async {
    try {
      final db = ref.read(databaseProvider);
      final now = DateTime.now();
      if (!await db.hasLiveChannelPriceList(now)) {
        productIds.forEach(_priceFacts.remove);
        return;
      }
      final facts = await db.loadLinePriceFacts(productIds, at: now);
      final branch = await ref.read(branchRepositoryProvider).getActiveBranch();
      _priceBranchId = branch?.id;
      for (final id in productIds) {
        _priceFacts[id] = facts;
      }
    } catch (e) {
      // يبقى سعرُ البطاقة، والبوّابةُ تحكم عند الدفع.
      AppLogger.instance.warning('channel prices not loaded: $e');
    }
  }

  LinePriceQuote? _quoteOf(
    int productId, {
    required String channel,
    required double quantity,
    int? unitId,
    double factor = 1,
  }) {
    final facts = _priceFacts[productId];
    // وحدةٌ لا تعرفها البطاقة لا تُسعَّر بسعر الحبّة.
    if (facts == null ||
        (unitId == null ? factor != 1 : !facts.units.containsKey(unitId))) {
      return null;
    }
    return facts.quote(
      productId: productId,
      channel: channel,
      branchId: _priceBranchId,
      unitId: unitId,
      quantity: quantity,
      customerLevel: state.priceLevel,
      offerIds: const {},
    );
  }

  /// سعرُ قائمة القناة الحاليّة، أو `null` إن لم تسعّر قائمةٌ هذه الوحدة.
  LinePriceQuote? listQuote(int productId,
      {required double quantity, int? unitId, double factor = 1}) {
    final quote = _quoteOf(productId,
        channel: state.priceChannel,
        quantity: quantity,
        unitId: unitId,
        factor: factor);
    return quote?.priceListId == null ? null : quote;
  }

  /// قناةُ سطرٍ جديد من [productId]؛ `null` ما لم تُحمَّل له قوائم.
  String? _channelFor(int productId) =>
      _priceFacts.containsKey(productId) ? state.priceChannel : null;

  /// سعرُ الحبّة من البطاقة على مستوى العميل، أو `null` ما لم يُحمَّل الصنف.
  double? _cardPriceOf(int productId) {
    final product = _priceFacts[productId]?.products[productId];
    return product == null
        ? null
        : productPriceAtLevel(product, state.priceLevel);
  }

  /// [i] بالسعر [q]: أساسُ العرض يتبعه، وجولةُ العروض تعيد الخصم.
  CartItemEntity _pricedAs(CartItemEntity i, LinePriceQuote q) {
    final price = _priceWithExtras(q.listed, i.modifiers);
    final onOffer = isAutoOfferLine(i);
    return i.copyWith(
      unitPrice: q.priceListId != null ? q.listed : _cardPriceOf(i.productId),
      customPrice: onOffer ? null : price,
      offerBasePrice: onOffer ? price : null,
      clearPriceList: true,
    ).copyWith(priceListId: q.priceListId, priceChannel: i.priceChannel);
  }

  /// [i] بسعر شريحة [quantity] على قناته. سعرٌ لم تضعه القاعدةُ (يدويٌّ، أو من
  /// طلبٍ محفوظ، أو تغيّرت القائمةُ بعده) يبقى.
  CartItemEntity _atQuantity(CartItemEntity i, double quantity) {
    final channel = i.priceChannel;
    if (channel == null ||
        i.priceFixed ||
        i.offerGift ||
        i.itemType != CartItemType.normal) {
      return i;
    }
    LinePriceQuote? quote(double q) => _quoteOf(i.productId,
        channel: channel,
        quantity: q,
        unitId: i.selectedUnitId,
        factor: i.quantityInBase);
    final current = quote(i.quantity);
    final next = quote(quantity);
    if (current == null ||
        next == null ||
        current.priceListId != i.priceListId ||
        (next.priceListId == current.priceListId &&
            next.listed == current.listed)) {
      return i;
    }
    final base = (isAutoOfferLine(i)
            ? i.offerBasePrice ?? i.unitPrice
            : i.effectivePrice) -
        _extrasOf(i.modifiers);
    return (base - current.listed).abs() > kLinePriceTolerance
        ? i
        : _pricedAs(i, next);
  }
}
