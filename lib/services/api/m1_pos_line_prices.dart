// What the host says about a line of the cashier phone's direct sale before it is
// sold: its price on the channel price list, and whether the item may be sold
// there at all. The phone knows neither: it shows the prices of the catalog it
// was handed (`GET /api/m1/pos/bootstrap`).
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/repositories/channel_price_book.dart';
import '../../domain/pricing/line_price_resolver.dart';
import 'server_channel_price.dart' show saleChannelOf;
import 'server_price_discount_guard.dart' show saleInstantOf;

/// The phone states this on a line whose price the cashier typed.
const String kManualPriceField = 'manualPrice';

int _productIdOf(Object? line) =>
    line is Map ? int.tryParse('${line['productId'] ?? ''}') ?? 0 : 0;

/// [sale] with each line at the host's list price for its quantity. Only a price
/// the phone was handed is replaced (the card's price, or another tier of the
/// list); a typed one stays, and the price guard judges it.
Future<Map<String, dynamic>> m1ListPricedSale(
  AppDatabase db,
  Map<String, dynamic> sale, {
  required int branchId,
}) async {
  final items = sale['items'];
  if (items is! List || sale['saleType'] == 'return') return sale;
  final book = await ChannelPriceBook.load(db,
      channel: saleChannelOf(sale),
      productIds: {for (final i in items) _productIdOf(i)});
  if (book == null) return sale;
  return {
    ...sale,
    'items': [
      for (final item in items)
        item is Map ? await _listPriced(db, book, item, branchId) : item,
    ],
  };
}

Future<Map> _listPriced(
    AppDatabase db, ChannelPriceBook book, Map line, int branchId) async {
  final productId = _productIdOf(line);
  final price = double.tryParse('${line['unitPrice']}');
  final quantity = double.tryParse('${line['quantity']}');
  // A larger unit is priced by the guard; the phone sells the base unit only.
  final factor = double.tryParse('${line['quantityInBase'] ?? 1}');
  if (price == null ||
      quantity == null ||
      factor != 1 ||
      line[kManualPriceField] == true) {
    return line;
  }
  final listed =
      book.priceOf(productId, quantity: quantity, branchId: branchId);
  if (listed == null) return line;
  final card = (await db.getProductById(productId))?.salePrice;
  final handed = (card != null && (card - price).abs() <= kLinePriceTolerance) ||
      book.lists(productId, price, branchId: branchId);
  return handed ? {...line, 'unitPrice': listed.price} : line;
}

/// 422 when an item of [sale] may not be sold on its channel in [branchId];
/// `null` to proceed. A sale made before the item was barred is kept, and so is
/// one the host already saved.
Future<Response?> m1UnavailableItemDenial(
  Request request,
  AppDatabase db,
  Map<String, dynamic> sale, {
  required int branchId,
}) async {
  final items = sale['items'];
  if (items is! List || sale['saleType'] == 'return') return null;
  final blocked = await db.unavailableProductIds(
    branchId: branchId,
    channel: saleChannelOf(sale),
    productIds: {for (final i in items) _productIdOf(i)},
    asOf: saleInstantOf(request, sale),
  );
  if (blocked.isEmpty || await _isSaved(db, sale['globalId'])) return null;
  final product = await db.getProductById(blocked.first);
  return Response(
    422,
    body: jsonEncode({
      'error': 'validation_failed',
      'field': 'items',
      'code': 'item_unavailable',
      'productId': blocked.first,
      'message': tr('«{p0}» غير متاح للبيع في هذه القناة',
          {'p0': product?.name ?? '#${blocked.first}'}),
    }),
    headers: const {'content-type': 'application/json'},
  );
}

Future<bool> _isSaved(AppDatabase db, Object? globalId) async {
  if (globalId is! String || globalId.isEmpty) return false;
  final saved = await (db.select(db.salesInvoices)
        ..where((i) => i.globalId.equals(globalId))
        ..limit(1))
      .getSingleOrNull();
  return saved != null;
}

/// What the phone's one catalog must leave out: the items barred both from the
/// direct sale and from the tables. One barred from a single channel stays, and
/// the host refuses it there.
Future<Set<int>> m1HiddenProductIds(AppDatabase db, int branchId) async {
  final direct = await db.unavailableProductIds(
      branchId: branchId, channel: PriceChannel.pos);
  return direct.isEmpty
      ? direct
      : direct.intersection(await db.unavailableProductIds(
          branchId: branchId, channel: PriceChannel.tables));
}
