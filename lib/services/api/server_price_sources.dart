// Where each saved sale line got its price: the price list and the offer the main
// itself finds behind it, never the ids the device sent (design 203, 4-أ).
import 'package:drift/drift.dart' show Value;
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../../data/repositories/channel_line_prices.dart';
import '../../data/repositories/line_price_loader.dart';
import '../../data/repositories/offer_price_verifier.dart';
import '../../domain/pricing/line_price_resolver.dart';
import 'server_channel_price.dart';
import 'server_late_price.dart';
import 'server_price_discount_guard.dart' show saleInstantOf;

export 'server_late_price.dart' show recordLatePriceReview;

/// [items] of an accepted sale with their `price_list_id` and `offer_id`. A
/// price nothing explains (typed by hand) has neither.
Future<List<SalesInvoiceItemsCompanion>> withHostPriceSources(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items,
) async {
  if (data['saleType'] == 'return') return items;
  final at = saleInstantOf(request, data);
  final claimed = items.any((i) =>
      (i.priceListId.present && i.priceListId.value != null) ||
      (i.offerId.present && i.offerId.value != null));
  if (!claimed && !await db.hasLiveChannelPriceList(at)) return items;

  final lines = saleOfferLines(data, items,
      meals: await saleMealPrices(db, data, items, at: at));
  final offers =
      await verifyOfferLines(db, lines, at: at, enforceUsageLimit: false);
  final listed = await loadChannelLinePrices(request, db, data, items,
      at: at, offerVerified: offers.verified);
  final ordered = await tableOrderRowsOf(db, data) ?? const [];
  LateSale? inItsTime;
  if (claimed) {
    inItsTime = await loadLateSale(db, data, items,
        at: at, branchId: await saleBranchOf(request, db, data));
  }

  PriceOrigin originOf(int index) {
    final price = lines[index].unitPrice;
    final row = ordered
        .where((o) =>
            o.productId == lines[index].productId &&
            (o.unitPrice - price).abs() <= kLinePriceTolerance)
        .firstOrNull;
    if (row != null) return (priceListId: row.priceListId, offerId: row.offerId);
    // A hand-typed price on a listed line is not the offer's price either.
    final list = listed[index];
    final discounted = offers.verified.contains(index) &&
        (list == null || list.accepts(price));
    return list?.originOf(price) ??
        (discounted
            ? (priceListId: null, offerId: lines[index].offerId)
            : null) ??
        inItsTime?.originOf(index) ??
        (priceListId: null, offerId: null);
  }

  return [
    for (final (index, item) in items.indexed)
      item.copyWith(
        priceListId: Value(originOf(index).priceListId),
        offerId: Value(originOf(index).offerId),
      ),
  ];
}
