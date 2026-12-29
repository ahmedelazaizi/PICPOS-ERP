part of '../api_handler.dart';

/// Validation / repricing / audit helpers of the M1 POS hold routes, split out of
/// api_routes_m1_pos_holds.dart (file-size ratchet). Bodies moved verbatim.
extension ApiHandlerM1PosHoldsPricing on ApiHandler {
  bool _m1RepricingMatches(
    Object? expected,
    List<Map<String, Object?>> actual,
  ) => expected is List && jsonEncode(expected) == jsonEncode(actual);

  bool _m1ValidHoldItem(Map<String, dynamic> item) {
    final productId = item['productId'];
    final quantity = item['quantity'];
    final unitPrice = item['unitPrice'];
    final discount = item['discount'];
    return productId is num &&
        productId.isFinite &&
        productId > 0 &&
        productId % 1 == 0 &&
        quantity is num &&
        quantity.isFinite &&
        quantity > 0 &&
        unitPrice is num &&
        unitPrice.isFinite &&
        unitPrice >= 0 &&
        (discount == null ||
            (discount is num &&
                discount.isFinite &&
                discount >= 0 &&
                discount <= 100));
  }

  bool _m1ValidHeaderDiscount(Object? discount) =>
      discount == null ||
      (discount is num && discount.isFinite && discount >= 0);

  Map<int, double>? _m1PreservedPrices(
    List<Map<String, dynamic>> sourceItems,
    List<Map<String, dynamic>> requestedItems,
  ) {
    final sourcePrices = {
      for (final line in sourceItems)
        (line['productId'] as num).toInt(): (line['unitPrice'] as num)
            .toDouble(),
    };
    final preserved = <int, double>{};
    for (final line in requestedItems) {
      final productId = (line['productId'] as num).toInt();
      final sourcePrice = sourcePrices[productId];
      if (sourcePrice == null ||
          (line['unitPrice'] as num).toDouble() != sourcePrice) {
        return null;
      }
      preserved[productId] = sourcePrice;
    }
    return preserved;
  }

  List<Map<String, Object?>> _m1WithHeaderDiscountDifference(
    List<Map<String, Object?>> differences,
    Object? sourceDiscount,
    Object? requestedDiscount,
  ) {
    final oldDiscount = (sourceDiscount as num?)?.toDouble() ?? 0;
    final newDiscount = (requestedDiscount as num?)?.toDouble() ?? 0;
    if (oldDiscount == newDiscount) return differences;
    return [
      ...differences,
      {
        'kind': 'invoiceDiscount',
        'oldDiscount': oldDiscount,
        'newDiscount': newDiscount,
      },
    ];
  }

  Future<Response?> _m1EnforceHoldDiscounts(
    Request request,
    Map<String, dynamic> payload,
    List<Map<String, dynamic>> items,
  ) async {
    final hasDiscount =
        ((payload['discount'] as num?)?.toDouble() ?? 0) > 0 ||
        items.any((line) => ((line['discount'] as num?)?.toDouble() ?? 0) > 0);
    if (hasDiscount) {
      final denied = await ApiUserCtx.requirePermission(
        request,
        _db,
        PermissionCodes.posDiscount,
      );
      if (denied != null) return denied;
    }
    return enforceSalePriceDiscountPolicy(
      request,
      _db,
      payload,
      items.map(_m1HoldLineCompanion).toList(),
    );
  }

  SalesInvoiceItemsCompanion _m1HoldLineCompanion(Map<String, dynamic> line) {
    final quantity = (line['quantity'] as num).toDouble();
    final price = (line['unitPrice'] as num).toDouble();
    return SalesInvoiceItemsCompanion(
      productId: Value((line['productId'] as num).toInt()),
      quantity: Value(quantity),
      unitPrice: Value(price),
      total: Value(quantity * price),
      discount: Value((line['discount'] as num?)?.toDouble() ?? 0),
      taxRate: Value((line['taxRate'] as num?)?.toDouble() ?? 0),
      quantityInBase: Value((line['quantityInBase'] as num?)?.toDouble() ?? 1),
    );
  }

  Future<
    ({List<Map<String, dynamic>> items, List<Map<String, Object?>> differences})
  >
  _m1RepriceItems(
    List<Map<String, dynamic>> holdItems, {
    required int branchId,
    List<Map<String, dynamic>> sourceItems = const [],
    Map<int, double>? preservedPrices,
  }) async {
    final repricedItems = <Map<String, dynamic>>[];
    final differences = <Map<String, Object?>>[];
    final sourceByProduct = {
      for (final line in sourceItems) (line['productId'] as num).toInt(): line,
    };
    final warehouseIds =
        (await (_db.select(
              _db.warehouses,
            )..where((w) => w.branchId.equals(branchId))).get())
            .map((warehouse) => warehouse.id)
            .toList();
    final book = await ChannelPriceBook.load(_db, productIds: {
      for (final line in holdItems) (line['productId'] as num).toInt(),
    });
    for (final holdItem in holdItems) {
      final productId = (holdItem['productId'] as num).toInt();
      final product =
          await (_db.select(_db.products)..where(
                (p) =>
                    p.id.equals(productId) &
                    p.isActive.equals(true) &
                    (p.warehouseId.isNull() |
                        (warehouseIds.isEmpty
                            ? const Constant<bool>(false)
                            : p.warehouseId.isIn(warehouseIds))),
              ))
              .getSingleOrNull();
      if (product == null) {
        differences.add({'productId': productId, 'unavailable': true});
        repricedItems.add(Map<String, dynamic>.from(holdItem));
        continue;
      }
      final source = sourceByProduct[productId] ?? holdItem;
      final newPrice =
          book
              ?.priceOf(
                productId,
                quantity: (holdItem['quantity'] as num).toDouble(),
                branchId: branchId,
              )
              ?.price ??
          product.salePrice;
      // S-TAX: the phone states the rate it was handed, so a repriced line carries
      // the ONE effective rate (exempt -> 0, item rate, else company default), not
      // the raw product rate the sale guard no longer accepts.
      final effectiveRate = (await m1PosCatalogTaxRates(
        _db,
        [product],
        await _db.getTaxExemptProductIds([productId]),
      ))[productId]!;
      final oldPrice = (source['unitPrice'] as num).toDouble();
      final oldTaxRate = (source['taxRate'] as num?)?.toDouble();
      final oldStock = (source['currentServerStock'] as num?)?.toDouble();
      final oldDiscount = (source['discount'] as num?)?.toDouble() ?? 0;
      final newDiscount = (holdItem['discount'] as num?)?.toDouble() ?? 0;
      final priceChanged = oldPrice != newPrice;
      final taxChanged = oldTaxRate != null && oldTaxRate != effectiveRate;
      final stockChanged = oldStock != null && oldStock != product.currentStock;
      final discountChanged = oldDiscount != newDiscount;
      if (priceChanged || taxChanged || stockChanged || discountChanged)
        differences.add({
          'productId': productId,
          'oldPrice': oldPrice,
          'newPrice': newPrice,
          'oldTaxRate': oldTaxRate,
          'newTaxRate': effectiveRate,
          'oldStock': oldStock,
          'newStock': product.currentStock,
          if (discountChanged) 'oldDiscount': oldDiscount,
          if (discountChanged) 'newDiscount': newDiscount,
          'unavailable': false,
        });
      repricedItems.add({
        ...holdItem,
        'unitPrice': preservedPrices?[productId] ?? newPrice,
        'discount': newDiscount,
        'currentServerPrice': newPrice,
        'taxRate': effectiveRate,
        'currentServerStock': product.currentStock,
      });
    }
    return (items: repricedItems, differences: differences);
  }

  Future<void> _m1PosHoldAudit(
    String gid,
    int branch,
    int actor,
    String event, [
    String? reason,
  ]) => _db.customInsert(
    'INSERT INTO m1_pos_hold_events(hold_global_id, branch_id, actor_user_id, event_type, reason, occurred_at) VALUES(?, ?, ?, ?, ?, ?)',
    variables: [
      Variable<String>(gid),
      Variable<int>(branch),
      Variable<int>(actor),
      Variable<String>(event),
      Variable<String>(reason),
      Variable<int>(DateTime.now().millisecondsSinceEpoch),
    ],
  );
}
