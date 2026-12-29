// What a channel price list says each sale line must cost, computed on the host
// with the one pricing rule (`line_price_resolver.dart`). Used by the S-03
// guard; without a live channel list nothing is loaded and nothing changes.
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../core/utils/number_utils.dart';
import '../../data/database/database.dart';
import '../../data/repositories/line_price_loader.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../tables_net/table_wire.dart'
    show kSaleTablePaymentGidsField, kTableSaleType;

class ChannelLinePrice {
  const ChannelLinePrice(this.prices, {required this.exact});

  /// The list price, and the list price under the offer the line claims.
  final List<double> prices;

  /// `false` when the line does not say which add-ons it carries: a price above
  /// the list may then be add-ons, a price below it never is.
  final bool exact;

  bool accepts(double unitPrice) => exact
      ? prices.any((p) => (p - unitPrice).abs() <= kLinePriceTolerance)
      : prices.any((p) => unitPrice >= p - kLinePriceTolerance);
}

/// Channel-list prices of [items] by line index; a line no list settles is
/// absent. [offerVerified] are the lines `verifyOfferLines` recomputed.
Future<Map<int, ChannelLinePrice>> loadChannelLinePrices(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  required DateTime at,
  required Set<int> offerVerified,
}) async {
  if (!await db.hasLiveChannelPriceList(at)) return const {};
  final isTable = data['saleType'] == kTableSaleType;
  final ordered = isTable ? await _orderedPrices(db, data) : null;
  if (isTable && ordered == null) return const {};

  final facts = await db.loadLinePriceFacts(
    {for (final i in items) i.productId.value},
    at: at,
    enforceUsageLimit: false,
  );
  final channel = priceChannelOf('${data['saleType'] ?? ''}', isTable: isTable);
  final branchId = int.tryParse('${data['branchId']}') ??
      request.context['lanDeviceBranchId'] as int?;
  final raw = data['items'];

  final out = <int, ChannelLinePrice>{};
  for (final (index, item) in items.indexed) {
    final productId = item.productId.value;
    final factor = item.quantityInBase.present ? item.quantityInBase.value : 1.0;
    final line = raw is List && index < raw.length && raw[index] is Map
        ? raw[index] as Map
        : const {};
    final unit = _soldUnit(facts, productId, line['unitName'], factor);
    if (unit == null && factor != 1) continue;
    // A table line keeps the price it was ordered at.
    if (ordered != null &&
        ordered.any((o) =>
            o.productId == productId &&
            (o.unitPrice - item.unitPrice.value).abs() <=
                kLinePriceTolerance)) {
      continue;
    }
    final offerId = int.tryParse('${line['offerId']}');
    final discountsLine =
        (facts.offers[productId] ?? const []).any((o) => o.id == offerId);
    // A verified bundle or gift carries the price of its set.
    if (offerVerified.contains(index) && !discountsLine) continue;

    final addOns = await _addOnsOf(db, line['config']);
    LinePriceQuote? quote(Set<int> offerIds) => facts.quote(
          productId: productId,
          channel: channel,
          branchId: branchId,
          unitId: unit?.id,
          quantity: item.quantity.value,
          offerIds: offerIds,
          addOns: addOns ?? 0,
        );
    final listed = quote(const {});
    if (listed?.priceListId == null) continue;
    out[index] = ChannelLinePrice([
      listed!.price,
      if (discountsLine) quote({offerId!})!.price,
    ], exact: addOns != null);
  }
  return out;
}

ProductUnit? _soldUnit(
    LinePriceFacts facts, int productId, Object? name, double factor) {
  final units = facts.units.values.where((u) => u.productId == productId);
  final named = units.where((u) => name != null && u.unitName == name);
  if (named.length == 1) return named.single;
  if (factor == 1) return null;
  return units.where((u) => u.quantityInBase == factor).firstOrNull;
}

/// What the sale's own table orders hold; `null` when it names no order.
Future<List<({int productId, double unitPrice})>?> _orderedPrices(
    AppDatabase db, Map<String, dynamic> data) async {
  final gids = data[kSaleTablePaymentGidsField];
  if (gids is! List || gids.isEmpty) return null;
  final payments = await (db.select(db.tableOrderPayments)
        ..where((p) => p.globalId.isIn([for (final g in gids) '$g'])))
      .get();
  final lines = await (db.select(db.tableOrderItems)
        ..where((i) =>
            i.tableOrderId.isIn({for (final p in payments) p.tableOrderId})))
      .get();
  return [
    for (final l in lines) (productId: l.productId, unitPrice: l.unitPrice),
  ];
}

/// Price of the add-ons a line [config] names (design 203, 1-هـ), from the
/// host's own rows. `null`: no config, a combo, or an add-on it does not know.
Future<double?> _addOnsOf(AppDatabase db, Object? config) async {
  Object? parsed = config;
  if (config is String) {
    try {
      parsed = jsonDecode(config);
    } on FormatException {
      return null;
    }
  }
  if (parsed is! Map || (parsed['combo'] as List? ?? const []).isNotEmpty) {
    return null;
  }
  final chosen = <String, double>{};
  for (final m in parsed['mods'] as List? ?? const []) {
    if (m is! Map) return null;
    final quantity = double.tryParse('${m['q'] ?? 1}') ?? 0;
    if (quantity <= 0) return null;
    chosen['${m['i']}'] = (chosen['${m['i']}'] ?? 0) + quantity;
  }
  if (chosen.isEmpty) return 0;
  final rows = await db.customSelect(
    'SELECT global_id, extra_price FROM modifier_items WHERE deleted_at IS NULL '
    'AND global_id IN (${List.filled(chosen.length, '?').join(', ')})',
    variables: [for (final gid in chosen.keys) Variable.withString(gid)],
  ).get();
  if (rows.length != chosen.length) return null;
  return NumberUtils.roundCurrency(rows.fold(
      0,
      (sum, r) =>
          sum +
          (r.data['extra_price'] as num) * chosen[r.data['global_id']]!));
}
