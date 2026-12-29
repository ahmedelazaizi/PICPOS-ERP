// A return document carries its own `total` and `paid`. They pay money out, so
// they are held to its lines: a 0.507 drink is not refunded at the 4.060 of its
// invoice.
import 'dart:math' as math;

import '../../core/constants/app_constants.dart';
import '../../data/database/database.dart';
import '../../domain/models/return_refund_calculator.dart';
import 'server_totals_guard.dart';

double _base(double factor) => factor > 0 ? factor : 1.0;

/// The fields of [data] above what its [items] are worth: `total`, `paid`.
///
/// The worth is the larger of the lines at their own prices with their tax, and
/// of their share of [original] (`calculateReturnRefundTotal`, what our devices
/// send: it includes the share of the delivery fee).
Future<List<String>> returnAmountsAboveItems(
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  required SalesInvoiceData? original,
}) async {
  final total = finiteAmount(data['total']) ?? 0;
  final paid = finiteAmount(data['paid']) ?? 0;
  final own = items.fold<double>(
      0,
      (sum, i) =>
          sum +
          i.quantity.value * i.unitPrice.value +
          (i.taxAmount.present ? i.taxAmount.value : 0));
  final worth = original == null
      ? own
      : math.max(own, await _shareOfInvoice(db, original, items));
  // A cash invoice rounded up was paid above its total, and is given back so.
  final roundedUp = math.max(0.0, -(original?.roundingAdjustment ?? 0));
  return [
    if (total > worth + kServerTotalsTolerance) 'total',
    if (paid > total + roundedUp + kServerTotalsTolerance) 'paid',
  ];
}

/// The dearest sold lines first: the request need not say which it returns.
Future<double> _shareOfInvoice(AppDatabase db, SalesInvoiceData original,
    List<SalesInvoiceItemsCompanion> items) async {
  final sold = await db.getSalesInvoiceItems(original.id);
  double unitValue(SalesInvoiceItem i) =>
      i.quantity > 0 ? i.total / (i.quantity * _base(i.quantityInBase)) : 0;
  final left = <int, double>{};
  for (final i in items) {
    final factor =
        _base(i.quantityInBase.present ? i.quantityInBase.value : 1.0);
    left.update(i.productId.value, (v) => v + i.quantity.value * factor,
        ifAbsent: () => i.quantity.value * factor);
  }
  final quantities = <int, double>{};
  for (final line in [...sold]
    ..sort((a, b) => unitValue(b).compareTo(unitValue(a)))) {
    final want = left[line.productId] ?? 0;
    if (want <= 0) continue;
    final factor = _base(line.quantityInBase);
    final taken = math.min(want, line.quantity * factor);
    quantities[line.id] = taken / factor;
    left[line.productId] = want - taken;
  }
  return calculateReturnRefundTotal(
    lines: [
      for (final i in sold) (id: i.id, quantity: i.quantity, lineTotal: i.total),
    ],
    invoiceTotal: original.total,
    invoiceDeliveryFee: original.deliveryFee,
    returnQuantities: quantities,
    decimalPlaces: AppConstants.decimalPlaces,
  );
}
