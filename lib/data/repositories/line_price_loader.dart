// حقائقُ تسعير السطر من القاعدة لـ`resolveLinePrice`، للجهاز وللرئيسي.
import 'package:drift/drift.dart';

import '../../domain/entities/product_entity.dart';
import '../../domain/models/offer_rules.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../database/database.dart';
import '../mappers/product_mapper.dart';

class LinePriceFacts {
  const LinePriceFacts({
    required this.at,
    required this.products,
    required this.units,
    required this.rows,
    required this.offers,
  });

  final DateTime at;
  final Map<int, ProductEntity> products;

  /// وحداتُ الأصناف غيرُ المحذوفة بمعرّفاتها.
  final Map<int, ProductUnit> units;

  /// بنودُ كلّ صنفٍ في قوائم القنوات.
  final Map<int, List<ChannelPriceRow>> rows;

  /// العروضُ الساريةُ على كلّ صنف.
  final Map<int, List<Offer>> offers;

  /// سعرُ سطرٍ من [productId]، أو `null` لصنفٍ مجهول.
  ///
  /// [offerIds] يحصر العروضَ في معرّفاتٍ بعينها (`null` = كلُّ الساري).
  LinePriceQuote? quote({
    required int productId,
    required String channel,
    int? branchId,
    int? unitId,
    double quantity = 1,
    String customerLevel = 'retail',
    Set<int>? offerIds,
    double addOns = 0,
    double? manualPrice,
  }) {
    final product = products[productId];
    if (product == null) return null;
    return resolveLinePrice(
      product: product,
      channel: channel,
      at: at,
      unit: units[unitId],
      branchId: branchId,
      quantity: quantity,
      customerLevel: customerLevel,
      rows: rows[productId] ?? const [],
      offers: [
        for (final o in offers[productId] ?? const <Offer>[])
          if (offerIds == null || offerIds.contains(o.id)) o,
      ],
      addOns: addOns,
      manualPrice: manualPrice,
    );
  }
}

extension LinePriceLoading on AppDatabase {
  /// هل توجد قائمةُ قناةٍ سارية عند [at]؟ بلا أيٍّ منها لا يتغيّر سعرُ سطر.
  Future<bool> hasLiveChannelPriceList(DateTime at) async =>
      (await _channelLists()).any((l) => isPriceListLive(l, at));

  Future<List<PriceListData>> _channelLists() => (select(priceLists)
        ..where((l) => l.channel.isNotNull() & l.deletedAt.isNull()))
      .get();

  /// ما تسعّره قوائمُ [channel] السارية عند [at]، في أيّ فرع.
  Future<Set<int>> listedProductIds(String channel, DateTime at) async {
    final lists = [
      for (final l in await _channelLists())
        if (l.channel == channel && isPriceListLive(l, at)) l.id,
    ];
    if (lists.isEmpty) return const {};
    final items = await (select(priceListItems)
          ..where((i) => i.priceListId.isIn(lists) & i.deletedAt.isNull()))
        .get();
    return {for (final i in items) i.productId};
  }

  /// يحمّل ما يلزم لتسعير [productIds] عند [at]: لحظةُ البيع لا لحظةُ وصولها.
  /// [enforceUsageLimit] يُطفأ على الرئيسي كما في `verifyOfferLines`.
  Future<LinePriceFacts> loadLinePriceFacts(
    Set<int> productIds, {
    required DateTime at,
    bool enforceUsageLimit = true,
  }) async {
    final productRows = await (select(products)
          ..where((p) => p.id.isIn(productIds)))
        .get();
    final unitRows = await (select(productUnits)
          ..where((u) => u.productId.isIn(productIds) & u.deletedAt.isNull()))
        .get();
    final lists = {for (final l in await _channelLists()) l.id: l};
    final rows = <int, List<ChannelPriceRow>>{};
    if (lists.isNotEmpty) {
      final items = await (select(priceListItems)
            ..where((i) =>
                i.productId.isIn(productIds) &
                i.priceListId.isIn(lists.keys) &
                i.deletedAt.isNull()))
          .get();
      for (final i in items) {
        (rows[i.productId] ??= []).add((list: lists[i.priceListId]!, item: i));
      }
    }
    return LinePriceFacts(
      at: at,
      products: {for (final p in productRows) p.id: p.toEntity()},
      units: {for (final u in unitRows) u.id: u},
      rows: rows,
      offers: await _lineOffers(productRows, at, enforceUsageLimit),
    );
  }

  Future<Map<int, List<Offer>>> _lineOffers(
    List<Product> soldProducts,
    DateTime at,
    bool enforceUsageLimit,
  ) async {
    final live = [
      for (final o in await (select(offers)
            ..where((o) => o.isActive.equals(true)))
          .get())
        if (isLineDiscountOffer(o) &&
            offerStatus(o,
                    now: at,
                    withinTimeWindow: isOfferWithinHours(o, at),
                    ignoreUsageLimit: !enforceUsageLimit) ==
                OfferStatus.live)
          o,
    ];
    if (live.isEmpty) return const {};
    final items = await (select(offerItems)
          ..where((i) => i.offerId.isIn([for (final o in live) o.id])))
        .get();
    final members = {for (final i in items) (i.offerId, i.productId)};
    return {
      for (final p in soldProducts)
        p.id: [
          for (final o in live)
            if (members.contains((o.id, p.id)) ||
                (o.categoryId != null && o.categoryId == p.categoryId))
              o,
        ],
    };
  }
}
