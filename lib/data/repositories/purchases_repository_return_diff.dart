// Return-edit diff helpers + client warehouse scope, split out of
// purchases_repository_impl.dart (file-size ratchet). Pure extraction.
part of 'purchases_repository_impl.dart';

extension _PurchaseReturnDiff on PurchasesRepositoryImpl {
  /// Build the current-net returned items per product on [invoice] from
  /// the stock_movements ledger (purchase_return − purchase_return_reverse
  /// for this invoiceId). Returned with positive `returnQuantity` values
  /// so they're directly comparable to the user's requested edit.
  Future<List<PurchaseReturnItem>> _computeCurrentReturnedItems(
    PurchaseInvoiceData invoice,
  ) async {
    final invoiceItems = await _db.getPurchaseInvoiceItemsWithProduct(
      invoice.id,
    );
    final result = <PurchaseReturnItem>[];
    for (final pi in invoiceItems) {
      final movements =
          await (_db.select(_db.stockMovements)..where(
                (m) =>
                    m.productId.equals(pi.item.productId) &
                    m.referenceId.equalsNullable(invoice.id) &
                    (m.referenceType.equals('purchase_return') |
                        m.referenceType.equals('purchase_return_reverse')),
              ))
              .get();
      double net = 0;
      for (final mv in movements) {
        net += mv.quantity;
      }
      // Returns deduct stock (negative qty) — flip to "currently returned".
      final currentReturnedQty = -net;
      if (currentReturnedQty <= 0.001) continue;
      result.add(
        PurchaseReturnItem(
          itemId: pi.item.id,
          productId: pi.item.productId,
          returnQuantity: currentReturnedQty,
          unitCost: purchaseReturnLineAmount(
                unitCost: pi.item.unitCost,
                quantity: currentReturnedQty,
              ) /
              currentReturnedQty,
          taxAmount: pi.item.taxAmount,
          originalQuantity: pi.item.quantity,
          quantityInBase: 1.0,
        ),
      );
    }
    return result;
  }

  /// [items] وتكلفةُ كلٍّ منها قيمتُه المقرَّبة ÷ كمّيّته، فتتساوى الحركةُ والمتوسّطُ
  /// والقيدُ والمبلغُ المردود. انظر [purchaseReturnLineAmount].
  Future<List<PurchaseReturnItem>> _valuedReturnItems(
    int invoiceId,
    List<PurchaseReturnItem> items,
  ) async {
    final before = await _db.purchaseReturnedByLine(invoiceId);
    return [
      for (final i in items)
        if (i.returnQuantity > 0)
          PurchaseReturnItem(
            itemId: i.itemId,
            productId: i.productId,
            returnQuantity: i.returnQuantity,
            unitCost: purchaseReturnLineAmount(
                  unitCost: i.unitCost,
                  quantity: i.returnQuantity,
                  returnedBefore: before[i.itemId] ?? 0,
                ) /
                i.returnQuantity,
            taxAmount: i.taxAmount,
            originalQuantity: i.originalQuantity,
            quantityInBase: i.quantityInBase,
          )
        else
          i,
    ];
  }

  double _returnNet(List<PurchaseReturnItem> items) => purchaseReturnNet([
        for (final i in items)
          if (i.returnQuantity > 0) i.returnQuantity * i.unitCost,
      ]);

  /// True iff [a] and [b] describe the same set of (productId, qty, cost)
  /// tuples — used to short-circuit no-op edits.
  bool _returnItemsEqual(
    List<PurchaseReturnItem> a,
    List<PurchaseReturnItem> b,
  ) {
    final aActive = a.where((i) => i.returnQuantity > 0).toList();
    final bActive = b.where((i) => i.returnQuantity > 0).toList();
    if (aActive.length != bActive.length) return false;
    final am = <int, PurchaseReturnItem>{
      for (final i in aActive) i.productId: i,
    };
    for (final y in bActive) {
      final x = am[y.productId];
      if (x == null) return false;
      if ((x.returnQuantity - y.returnQuantity).abs() > 0.001) return false;
      // بالقيمة: تكلفةُ المردود مقرَّبةُ القيمة، وفرقُها يكبر مع الكسور.
      if ((x.unitCost - y.unitCost).abs() * y.returnQuantity > 0.001) {
        return false;
      }
    }
    return true;
  }

  /// Resolve the warehouse IDs for the current client's branch.
  /// Branch 1 (الإدارة) = full access (mirror of server) → returns empty = no filter.
  Future<List<int>> _getClientWarehouseIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final branchId = prefs.getInt('client_branch_id');
      if (branchId == null || branchId <= 1) return []; // Admin = see all
      final warehouses = await (_db.select(
        _db.warehouses,
      )..where((w) => w.branchId.equals(branchId))).get();
      return warehouses.map((w) => w.id).toList();
    } catch (e) {
      debugPrint('[PurchasesRepo] Error resolving client warehouse IDs: $e');
      return [];
    }
  }
}
