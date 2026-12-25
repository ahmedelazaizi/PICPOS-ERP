import 'package:drift/drift.dart';

import '../../core/permissions/permission_codes.dart';
import '../../domain/models/purchase_line_discount.dart';
import '../database/database.dart';
import 'purchase_zero_cost_policy.dart' show assertPurchaseCostsAllowed;

typedef PurchaseCostLine = ({int productId, double unitCost});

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

  /// The costs [invoiceId] already carries: as stored (net of discounts, rounded
  /// per unit), and as the edit screen shows and sends them back, before
  /// discounts and from the exact line net. 3 pieces at 10.000 are 3.333 and
  /// 3.333333.
  Future<List<PurchaseCostLine>> _invoiceCosts(int invoiceId) async {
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
      for (var n = 0; n < items.length; n++) ...[
        (productId: items[n].productId, unitCost: items[n].unitCost),
        if (items[n].quantity > 0)
          (productId: items[n].productId, unitCost: shown[n] / items[n].quantity),
      ],
    ];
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
        ? const <PurchaseCostLine>[]
        : await _invoiceCosts(invoiceId);
    for (final line in lines) {
      final oldCosts = original
          .where((i) => i.productId == line.productId)
          .map((i) => i.unitCost)
          .toList();
      final allowed = oldCosts.isEmpty ? [expected[line.productId] ?? 0.0] : oldCosts;
      // Nothing known yet (first purchase, no last cost / PO price): any cost.
      if (oldCosts.isEmpty && allowed.first <= 0 && line.unitCost.isFinite) continue;
      if (!line.unitCost.isFinite ||
          !allowed.any((cost) => (line.unitCost - cost).abs() <= 0.000001)) {
        throw const PurchaseCostEditForbidden();
      }
    }
  }
}
