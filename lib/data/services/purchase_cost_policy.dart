import 'package:drift/drift.dart';

import '../../core/permissions/permission_codes.dart';
import '../../domain/models/purchase_line_discount.dart';
import '../database/database.dart';
import 'purchase_zero_cost_policy.dart' show assertPurchaseCostsAllowed;

typedef PurchaseCostLine = ({int productId, double unitCost});
typedef PurchaseEditCostLine = ({
  int productId,
  double quantity,
  double unitCost,
});
typedef _HeldCost = ({
  int productId,
  double quantity,
  double stored,
  double shown,
});

class PurchaseCostEditForbidden implements Exception {
  const PurchaseCostEditForbidden();
  static const code = 'cost_edit_forbidden';
  String get errorCode => code;
  @override
  String toString() => code;
}

/// Costs are in base units, just like purchase_invoice_items and PO lines.
class PurchaseCostPolicy {
  PurchaseCostPolicy(this.db);
  final AppDatabase db;

  Future<double> lastCost(int productId) async {
    final row =
        await (db.select(db.purchaseInvoiceItems)
              ..where((i) => i.productId.equals(productId))
              ..orderBy([(i) => OrderingTerm.desc(i.id)])
              ..limit(1))
            .getSingleOrNull();
    if (row != null) return row.unitCost;
    return (await db.getProductById(productId))?.costPrice ?? 0;
  }

  Future<Map<int, double>> defaults(
    Iterable<int> productIds, {
    int? sourceOrderId,
  }) async {
    final ids = productIds.toSet();
    if (ids.isEmpty) return {};
    final products = await db.getProductsByIds(ids.toList());
    final costs = {for (final id in ids) id: products[id]?.costPrice ?? 0.0};
    final latestId = db.purchaseInvoiceItems.id.max();
    final latest = await (db.selectOnly(db.purchaseInvoiceItems)
      ..addColumns([latestId])
      ..where(db.purchaseInvoiceItems.productId.isIn(ids))
      ..groupBy([db.purchaseInvoiceItems.productId])).get();
    final history = await (db.select(db.purchaseInvoiceItems)
      ..where((i) => i.id.isIn([for (final row in latest) row.read(latestId)!]))).get();
    for (final line in history) {
      costs[line.productId] = line.unitCost;
    }
    if (sourceOrderId != null) {
      final orderCosts = <int, double>{};
      for (final line in await db.getPurchaseOrderItems(sourceOrderId)) {
        orderCosts.putIfAbsent(line.productId, () => line.unitCost);
      }
      costs.addAll(orderCosts);
    }
    return costs;
  }

  /// The costs [invoiceId] already carries, one entry per line: `stored` is net
  /// of discounts, `shown` is before them, as the edit screen shows and sends it.
  Future<List<_HeldCost>> _invoiceCosts(int invoiceId) async {
    final items =
        await (db.select(db.purchaseInvoiceItems)
              ..where((i) => i.invoiceId.equals(invoiceId))
              ..orderBy([(i) => OrderingTerm.asc(i.id)]))
            .get();
    final invoice = await db.getPurchaseInvoiceById(invoiceId);
    final shown = resolvePurchaseLineGross(
      netPerLine: [
        for (final i in items)
          storedPurchaseLineNet(
            quantity: i.quantity,
            unitCost: i.unitCost,
            total: i.total,
            taxAmount: i.taxAmount,
          ),
      ],
      explicitDiscountPerLine: [for (final i in items) i.discount],
      documentDiscount: invoice?.discount ?? 0,
    );
    return [
      for (final (n, i) in items.indexed)
        (
          productId: i.productId,
          quantity: i.quantity,
          stored: i.unitCost,
          shown: i.quantity > 0 ? shown[n] / i.quantity : i.unitCost,
        ),
    ];
  }

  /// The unit costs an edit of [invoiceId] must post for [lines], in order.
  ///
  /// A cost that only repeats what the invoice holds comes back exact: 3 pieces
  /// at 10.000 are held at 3.33333… and shown as 3.333, and posting 3.333 would
  /// turn 10.000 into 9.999. Any other cost comes back as sent, for [enforce].
  ///
  /// [priced]: the sender stated the total its costs add up to. From someone who
  /// may edit costs that is a price (0.012 typed over 0.0124 means 120, not 124).
  Future<List<double>> keepStoredCosts(
    int? actorId,
    List<PurchaseEditCostLine> lines, {
    required int invoiceId,
    required bool priced,
  }) async {
    final mayEdit = actorId == null ||
        await db.userHasPermission(actorId, PermissionCodes.purchasesCostEdit);
    if (mayEdit && priced) return [for (final l in lines) l.unitCost];
    final held = await _invoiceCosts(invoiceId);
    final taken = <int>{};
    final kept = <double>[];
    for (final line in lines) {
      final same = [
        for (final (n, h) in held.indexed)
          if (h.productId == line.productId &&
              (repeatsPurchaseCost(line.unitCost, h.shown) ||
                  (!mayEdit && repeatsPurchaseCost(line.unitCost, h.stored))))
            n,
      ];
      if (same.isEmpty) {
        kept.add(line.unitCost);
        continue;
      }
      // One product on two lines may show one cost for two: the line of the same
      // quantity first, then the exact cost.
      final free = same.where((n) => !taken.contains(n)).toList();
      final pool = free.isEmpty ? same : free;
      final match = pool.firstWhere(
        (n) => (held[n].quantity - line.quantity).abs() < 1e-9,
        orElse: () => pool.firstWhere(
          (n) => (held[n].shown - line.unitCost).abs() <= 0.000001,
          orElse: () => pool.first,
        ),
      );
      taken.add(match);
      kept.add(held[match].shown);
    }
    return kept;
  }

  Future<void> enforce(
    int? actorId,
    List<PurchaseCostLine> lines, {
    int? sourceOrderId,
    int? invoiceId,
  }) async {
    // Decision 22: zero cost allowed by default (setting); negative never.
    await assertPurchaseCostsAllowed(db, lines.map((l) => l.unitCost));
    // No acting user = internal/system/import/seed path: not restricted.
    if (actorId == null) return;
    if (await db.userHasPermission(actorId, PermissionCodes.purchasesCostEdit)) {
      return;
    }
    final expected = await defaults(
      lines.map((l) => l.productId),
      sourceOrderId: sourceOrderId,
    );
    final original = invoiceId == null
        ? const <_HeldCost>[]
        : await _invoiceCosts(invoiceId);
    for (final line in lines) {
      final oldCosts = original
          .where((i) => i.productId == line.productId)
          .expand((i) => [i.stored, i.shown])
          .toList();
      final allowed = oldCosts.isEmpty ? [expected[line.productId] ?? 0.0] : oldCosts;
      // Nothing known yet (first purchase, no last cost / PO price): any cost.
      if (oldCosts.isEmpty && allowed.first <= 0 && line.unitCost.isFinite) continue;
      if (!line.unitCost.isFinite ||
          !allowed.any((cost) => repeatsPurchaseCost(line.unitCost, cost))) {
        throw const PurchaseCostEditForbidden();
      }
    }
  }
}
