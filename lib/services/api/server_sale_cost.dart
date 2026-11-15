import 'package:drift/drift.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';
import '../../domain/models/return_original_link.dart';

// Kept only for mismatch diagnostics; serverSaleCostItems replaces it at write.
Value<double> untrustedSaleCost(Object? supplied) => supplied == null
    ? const Value.absent()
    : Value(double.tryParse('$supplied') ?? double.nan);

/// API costs are server snapshots, never client-provided valuation inputs.
Future<List<SalesInvoiceItemsCompanion>> serverSaleCostItems(
  AppDatabase db,
  List<SalesInvoiceItemsCompanion> lines, {
  int? originalInvoiceId,
}) async {
  final originalLines = originalInvoiceId == null
      ? <SalesInvoiceItem>[]
      : await (db.select(db.salesInvoiceItems)
              ..where(
                (row) =>
                    row.invoiceId.equals(originalInvoiceId) &
                    row.deletedAt.isNull(),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.id)]))
            .get();
  final authoritativeLines = <SalesInvoiceItemsCompanion>[];
  for (final line in lines) {
    final product = await (db.select(
      db.products,
    )..where((row) => row.id.equals(line.productId.value))).getSingle();
    final snapshots = originalLines.where((row) => row.productId == product.id);
    final cost = !product.trackInventory
        ? 0.0
        : snapshots.isEmpty
        ? product.costPrice
        : _originalBaseCost(snapshots);
    if (line.costPrice.present &&
        (!line.costPrice.value.isFinite ||
            (line.costPrice.value - cost).abs() > 0.0001)) {
      await DiagnosticLogger.log(
        'API-SALE-COST',
        'client_cost_overridden productId=${product.id} supplied=${line.costPrice.value} server=$cost originalInvoiceId=$originalInvoiceId',
      );
    }
    authoritativeLines.add(line.copyWith(costPrice: Value(cost)));
  }
  return authoritativeLines;
}

/// Legacy /api/sales also accepts return documents linked through notes.
Future<int?> serverReturnCostOriginalId(
  AppDatabase db,
  Map<String, dynamic> request,
) async {
  if (request['saleType'] != 'return') return null;
  final notes = request['notes'] as String?;
  final gid =
      request['originalInvoiceGlobalId'] as String? ??
      returnOriginalGidFromNote(notes);
  final id =
      int.tryParse('${request['originalInvoiceId']}') ??
      returnOriginalIdFromNote(notes);
  if (gid != null && gid.isNotEmpty) {
    final original = await (db.select(
      db.salesInvoices,
    )..where((row) => row.globalId.equals(gid))).getSingleOrNull();
    if (original != null) return original.id;
  }
  if (id == null || id == 0) return null;
  return (await (db.select(
    db.salesInvoices,
  )..where((row) => row.id.equals(id))).getSingleOrNull())?.id;
}

// Duplicate product lines have no request-side line identity in the API. Use
// their quantity-weighted frozen base cost rather than today's product average.
double _originalBaseCost(Iterable<SalesInvoiceItem> snapshots) {
  var baseQuantity = 0.0;
  var frozenCost = 0.0;
  for (final snapshot in snapshots) {
    final quantity = snapshot.quantity * snapshot.quantityInBase;
    baseQuantity += quantity;
    frozenCost += quantity * snapshot.costPrice;
  }
  return baseQuantity == 0
      ? snapshots.first.costPrice
      : frozenCost / baseQuantity;
}
