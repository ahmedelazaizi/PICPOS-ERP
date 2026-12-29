// أ8 — the device picks the channel a line was priced on (changing the sale type
// never reprices a line). Such a sale is kept; when the line's channel is cheaper
// than the invoice's, it is left for review.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import '../../core/constants/app_constants.dart';
import '../../data/database/database.dart';
import '../../data/repositories/channel_line_prices.dart';
import '../../data/repositories/line_price_loader.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../tables_net/table_wire.dart' show kTableSaleType;
import 'server_channel_price.dart';

/// Call it inside the sale's transaction.
Future<void> recordCheaperChannelReview(
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  required int saleId,
  required DateTime at,
  int? branchId,
}) async {
  // A table sale has one channel.
  if (data['saleType'] == kTableSaleType) return;
  final lines = await pricedSaleLines(db, data, items, at: at);
  final own = saleChannelOf(data);
  bool moved(PricedSaleLine l) =>
      !l.mealPortion && l.channel != null && l.channel != own;
  if (!lines.any(moved)) return;
  final facts = await db.loadLinePriceFacts(
      {for (final l in lines) l.productId},
      at: at, enforceUsageLimit: false);

  String money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
  final cheaper = <Map<String, dynamic>>[];
  for (final line in lines.where(moved)) {
    final owed = facts.quote(
      productId: line.productId,
      channel: own,
      branchId: branchId,
      unitId: facts.soldUnit(line)?.id,
      quantity: line.quantity,
      offerIds: {if (facts.namesLineOffer(line)) line.offerId!},
      addOns: line.addOns ?? 0,
    );
    if (owed == null || owed.price - line.unitPrice <= kLinePriceTolerance) {
      continue;
    }
    cheaper.add({
      'productId': line.productId,
      'name': facts.products[line.productId]?.name ?? '#${line.productId}',
      'quantity': line.quantity,
      'channel': line.channel,
      'soldAt': money(line.unitPrice),
      'invoiceChannelPrice': money(owed.price),
    });
  }
  if (cheaper.isEmpty) return;
  await db.into(db.syncConflictLog).insert(SyncConflictLogCompanion.insert(
        conflictTable: 'sales_invoices',
        recordId: '$saleId',
        resolution: 'pending_review',
        clientPayload: jsonEncode({
          'invoiceNumber': data['invoiceNumber'],
          'globalId': data['globalId'],
          'invoiceChannel': own,
          'lines': cheaper,
        }),
        reason: Value('سطرٌ بسعر قناةٍ أرخص من قناة الفاتورة: ${[
          for (final c in cheaper)
            '${c['name']} بيع بـ${c['soldAt']} وسعره في قناة الفاتورة '
                '${c['invoiceChannelPrice']}',
        ].join('، ')}'),
      ));
}
