// What a channel price list says each sale line must cost, computed on the host
// with the one pricing rule (`line_price_resolver.dart`). Used by the S-03
// guard; without a live channel list nothing is loaded and nothing changes.
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../core/utils/number_utils.dart';
import '../../data/database/database.dart';
import '../../data/repositories/channel_line_prices.dart';
import '../../data/repositories/line_price_loader.dart';
import '../../data/repositories/offer_price_verifier.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../tables_net/table_wire.dart'
    show kSaleTablePaymentGidsField, kTableSaleType;
import 'sale_line_v203_fields.dart';

export '../../data/repositories/channel_line_prices.dart' show ChannelLinePrice;

bool _isTableSale(Map<String, dynamic> data) =>
    data['saleType'] == kTableSaleType;

String saleChannelOf(Map<String, dynamic> data) =>
    priceChannelOf('${data['saleType'] ?? ''}', isTable: _isTableSale(data));

/// The branch of the sale, else the branch its phone is paired to, else the
/// branch of its warehouse (an A4 invoice names no branch).
Future<int?> saleBranchOf(
        Request request, AppDatabase db, Map<String, dynamic> data) async =>
    int.tryParse('${data['branchId']}') ??
    request.context['lanDeviceBranchId'] as int? ??
    (await db.getWarehouseById(int.tryParse('${data['warehouseId']}') ?? 0))
        ?.branchId;

Map _rawLine(Map<String, dynamic> data, int index) {
  final raw = data['items'];
  return raw is List && index < raw.length && raw[index] is Map
      ? raw[index] as Map
      : const {};
}

double _factorOf(SalesInvoiceItemsCompanion i) =>
    i.quantityInBase.present ? i.quantityInBase.value : 1;

/// The meals of the sale as they are priced: one line at the meal's price, its
/// components under it.
Future<ComboMealPrices> saleMealPrices(AppDatabase db,
        Map<String, dynamic> data, List<SalesInvoiceItemsCompanion> items,
        {required DateTime at}) =>
    db.comboMealPrices([
      for (final (index, item) in items.indexed)
        withSaleLineV203(
            item, Map<String, dynamic>.from(_rawLine(data, index))),
    ], data['globalId'] as String?, at: at);

/// The parsed sale [items] with the offer id each payload line claims; the claim
/// only says which offer [verifyOfferLines] must recompute. A meal of [meals]
/// stands at its own price and claims no offer.
List<OfferSaleLine> saleOfferLines(
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  ComboMealPrices? meals,
}) =>
    [
      for (final (index, i) in items.indexed)
        OfferSaleLine(
          productId: i.productId.value,
          quantity: i.quantity.value,
          unitPrice: meals?.meals[index]?.price ?? i.unitPrice.value,
          quantityInBase: _factorOf(i),
          offerId: meals != null && meals.meals.containsKey(index)
              ? null
              : int.tryParse('${_rawLine(data, index)['offerId']}'),
          onHostList: i.priceListId.present && i.priceListId.value != null,
        ),
    ];

/// The sale lines as the pricing rule reads them, add-ons at the host's prices.
///
/// `priceChannel` is the channel the device priced the line on: changing the
/// sale type never reprices a line, so one invoice may hold two channels. The
/// line is then held to that channel instead, and a table sale has only one.
Future<List<PricedSaleLine>> pricedSaleLines(AppDatabase db,
    Map<String, dynamic> data, List<SalesInvoiceItemsCompanion> items,
    {required DateTime at}) async {
  final isTable = _isTableSale(data);
  final meals = await saleMealPrices(db, data, items, at: at);
  Future<double?> addOns(int index) async {
    final own = await _addOnsOf(db, _rawLine(data, index)['config'],
        meal: meals.meals.containsKey(index));
    final meal = meals.meals[index];
    return own == null || meal == null ? own : own + meal.price - meal.package;
  }

  return [
    for (final (index, i) in items.indexed)
      PricedSaleLine(
        productId: i.productId.value,
        quantity: i.quantity.value,
        unitPrice: meals.meals[index]?.price ?? i.unitPrice.value,
        factor: _factorOf(i),
        unitName: _rawLine(data, index)['unitName'] as String?,
        offerId: int.tryParse('${_rawLine(data, index)['offerId']}'),
        addOns: await addOns(index),
        mealPortion: meals.portions.contains(index),
        channel: isTable
            ? null
            // Known channels only: an unknown name would drop the list and
            // open every card price, wholesale among them.
            : switch ('${_rawLine(data, index)['priceChannel']}'
                .trim()
                .toLowerCase()) {
                final c when PriceChannel.all.contains(c) => c,
                _ => null,
              },
      ),
  ];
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
  final rows = await tableOrderRowsOf(db, data);
  if (_isTableSale(data) && rows == null) return const {};

  final facts = await db.loadLinePriceFacts(
    {for (final i in items) i.productId.value},
    at: at,
    enforceUsageLimit: false,
  );
  final lines = await pricedSaleLines(db, data, items, at: at);
  return facts.channelPrices(
    lines,
    channel: saleChannelOf(data),
    branchId: await saleBranchOf(request, db, data),
    offerVerified: offerVerified,
    // A table line keeps the price it was ordered at.
    ordered: orderedAtTheirPrice(rows ?? const [], lines),
  );
}

/// The lines of the table orders the sale settles; `null` when it names none.
Future<List<TableOrderItem>?> tableOrderRowsOf(
        AppDatabase db, Map<String, dynamic> data) async =>
    switch (_isTableSale(data) ? data[kSaleTablePaymentGidsField] : null) {
      final List gids when gids.isNotEmpty =>
        await db.tableOrderRows([for (final g in gids) '$g']),
      _ => null,
    };

/// Price of the add-ons a line [config] names (design 203, 1-هـ), from the
/// host's own rows. `null`: no config, choices on a line that is no [meal], or
/// an add-on it does not know.
Future<double?> _addOnsOf(AppDatabase db, Object? config,
    {bool meal = false}) async {
  Object? parsed = config;
  if (config is String) {
    try {
      parsed = jsonDecode(config);
    } on FormatException {
      return null;
    }
  }
  if (parsed is! Map ||
      (!meal && (parsed['combo'] as List? ?? const []).isNotEmpty)) {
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
