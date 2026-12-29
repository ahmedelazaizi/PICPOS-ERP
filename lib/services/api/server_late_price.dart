// A sale made while the main was unreachable carries the prices of its own time.
// Its cash is taken, so it is neither refused nor repriced when a price changed
// before it arrived (design 203, §3): it is kept, and left for review.
//
// "Its own time" is proven from the main's price log (`line_price_history.dart`),
// never from what the device says: a price the item did not have then is still
// refused.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import '../../core/constants/app_constants.dart';
import '../../data/database/database.dart';
import '../../data/repositories/channel_line_prices.dart';
import '../../data/repositories/line_price_history.dart';
import '../../data/repositories/line_price_loader.dart';
import '../../data/repositories/offer_price_verifier.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../tables_net/table_wire.dart' show kTableSaleType;
import 'server_channel_price.dart';
import 'server_channel_review.dart';

/// The lines of a sale under the prices of the moment it was made.
class LateSale {
  LateSale._(this.facts, this.lines, this.offers, this.channel);

  final LinePriceFacts facts;
  final List<PricedSaleLine> lines;
  final OfferVerification offers;
  final Map<int, ChannelLinePrice> channel;

  /// Was the price of line [index] a price of its item then? Like the guard, a
  /// price above the card's lowest is not a loss (add-ons).
  bool accepts(int index) {
    final line = lines[index];
    if (channel[index] case final list?) return list.accepts(line.unitPrice);
    return offers.verified.contains(index) ||
        facts
            .cardPrices(line)
            .any((p) => p > 0 && line.unitPrice >= p - kLinePriceTolerance);
  }

  PriceOrigin? originOf(int index) =>
      channel[index]?.originOf(lines[index].unitPrice) ??
      (offers.verified.contains(index)
          ? (priceListId: null, offerId: lines[index].offerId)
          : null);
}

/// `null` when no price changed after [at]: the current prices then decide.
Future<LateSale?> loadLateSale(
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  required DateTime at,
  int? branchId,
}) async {
  final facts = await db.loadLinePriceFactsAsOf(
      {for (final i in items) i.productId.value},
      at: at);
  if (facts == null) return null;
  final offers = await verifyOfferLines(db, saleOfferLines(data, items),
      at: at, enforceUsageLimit: false, products: facts.products);
  final lines = await pricedSaleLines(db, data, items, at: at);
  return LateSale._(
    facts,
    lines,
    offers,
    facts.channelPrices(lines,
        channel: saleChannelOf(data),
        branchId: branchId,
        offerVerified: offers.verified),
  );
}

/// Leaves the saved sale [saleId] for review when a line was sold at a price
/// that has changed since. Call it inside the sale's transaction.
Future<void> recordLatePriceReview(
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  required int saleId,
  required DateTime at,
  int? branchId,
}) async {
  await recordCheaperChannelReview(db, data, items,
      saleId: saleId, at: at, branchId: branchId);
  // A table order keeps the price it was ordered at; that is no late sale.
  if (data['saleType'] == kTableSaleType) return;
  final meals = await db.comboMealsOfTheirTime(
      items, data['globalId'] as String?, at);
  final sale = await loadLateSale(db, data, items, at: at, branchId: branchId);
  if (sale == null && meals.isEmpty) return;
  final lines =
      sale?.lines ?? await pricedSaleLines(db, data, items, at: at);
  final now = await db.loadLinePriceFacts(
      {for (final l in lines) l.productId},
      at: DateTime.now(), enforceUsageLimit: false);
  final listedNow = now.channelPrices(lines,
      channel: saleChannelOf(data), branchId: branchId);

  String money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
  final changed = <Map<String, dynamic>>[];
  for (final (index, line) in lines.indexed) {
    bool has(List<double> prices) => prices
        .any((p) => (p - line.unitPrice).abs() <= kLinePriceTolerance);
    final current = listedNow[index]?.prices ?? now.cardPrices(line);
    final repriced = sale != null &&
        current.isNotEmpty &&
        !has(current) &&
        has(sale.channel[index]?.prices ?? sale.facts.cardPrices(line));
    final recomposed = meals.contains(index);
    if (!repriced && !recomposed) continue;
    changed.add({
      'productId': line.productId,
      'name': now.products[line.productId]?.name ?? '#${line.productId}',
      'quantity': line.quantity,
      'soldAt': money(line.unitPrice),
      'priceNow':
          money(current.isEmpty ? line.unitPrice : current.first),
      if (recomposed) 'meal': true,
    });
  }
  if (changed.isEmpty) return;
  await db.into(db.syncConflictLog).insert(SyncConflictLogCompanion.insert(
        conflictTable: 'sales_invoices',
        recordId: '$saleId',
        resolution: 'pending_review',
        clientPayload: jsonEncode({
          'invoiceNumber': data['invoiceNumber'],
          'globalId': data['globalId'],
          'soldAt': at.toIso8601String(),
          'lines': changed,
        }),
        reason: Value('بيع حُفظ بسعر وقته وقد تغيّر السعر على الرئيسي قبل وصوله: '
            '${[
          for (final c in changed)
            '${c['name']} بيع بـ${c['soldAt']} وسعره الآن ${c['priceNow']}'
                '${c['meal'] == true ? ' (وجبة تغيّرت مكوّناتها أو أسعارها)' : ''}',
        ].join('، ')}'),
      ));
}
