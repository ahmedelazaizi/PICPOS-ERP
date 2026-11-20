// ApiDataHandler - the `type == 'out'` branch of `POST /api/inventory/bond`
// (issue voucher «سند إخراج»). Part of inventory plan P2b.
part of '../api_data_handler.dart';

/// Issue-voucher support of [ApiDataHandler].
extension ApiDataInventoryIssueRoutes on ApiDataHandler {
  /// Takes stock OUT of one warehouse through `InventoryService.createIssueBond`
  /// (negative `bond_out` movement at the item's weighted-average cost via
  /// CostBasisResolver, stock guard, journal Dr shrinkage / Cr inventory,
  /// atomic). 422 `cost_required` when `zero_cost_policy=block` and no cost is
  /// known. The permission gate has
  /// already run in `postInventoryBond`.
  ///
  /// Body: `warehouseId|warehouseGlobalId`, optional header `locationId|
  /// locationGlobalId`, `items[{productId|productGlobalId, quantity, locationId|
  /// locationGlobalId}]` (either sign of `quantity` issues), `notes`, `date`,
  /// `globalId` (a repeat returns the first bond with `dedup: true`). The unit
  /// cost is the server's, never the caller's.
  ///
  /// 409 `insufficient_stock` (warehouse or bin short), 422 `location_*`
  /// (wrong warehouse, inactive, unknown), 403 `warehouse_scope`.
  Future<Response> _postIssueBond(Request request, Map<String, dynamic> data) async {
    final warehouseId = await _resolveWarehouseId(
      parseInt(data['warehouseId']),
      warehouseGlobalId: data['warehouseGlobalId'] as String?,
    );
    final denied = await _warehouseScopeDenied(request, warehouseId);
    if (denied != null) return denied;

    final incomingGlobalId = (data['globalId'] as String?)?.trim();
    Future<InventoryBond?> existing() async {
      if (incomingGlobalId == null || incomingGlobalId.isEmpty) return null;
      return (db.select(db.inventoryBonds)
            ..where((b) => b.globalId.equals(incomingGlobalId))
            ..limit(1))
          .getSingleOrNull();
    }

    final headerLocation =
        await _bodyLocationId(data, 'locationId', 'locationGlobalId');
    final lines = <InventoryBondItemsCompanion>[];
    for (final item in (data['items'] as List? ?? const [])) {
      final m = item as Map<String, dynamic>;
      final productId = await resolveProductId(
        clientProductId: parseIntNullable(m['productId']),
        productGlobalId: m['productGlobalId'] as String?,
        fallbackCode: m['productCode'] as String?,
        fallbackName: m['productName'] as String?,
      );
      if (productId == null) {
        throw Exception(
            'Validation Error: inventory bond item missing productId/productGlobalId');
      }
      final qty = parseDouble(m['quantity']).abs();
      if (qty <= 0) {
        return errorResponse('Issue quantity must be non-zero', statusCode: 400);
      }
      final lineLocation = await _bodyLocationId(m, 'locationId', 'locationGlobalId');
      lines.add(InventoryBondItemsCompanion.insert(
        bondId: 0,
        productId: productId,
        quantity: qty,
        // absent (not Value(null)) so a line without its own location
        // inherits the header's
        locationId: lineLocation == null ? const Value.absent() : Value(lineLocation),
      ));
    }
    if (lines.isEmpty) {
      return errorResponse('Validation Error: bond items list is empty', statusCode: 400);
    }

    final date = DateTime.tryParse(data['date'] as String? ?? '');
    final userId = ApiUserCtx.userIdOf(request) ??
        await _resolveUserIdNullable(parseIntNullable(data['userId']),
            fallbackUsername: data['createdByUsername'] as String?);
    final service = InventoryService(db, SettingsRepositoryImpl(db));
    return ApiHandlerBase.withBroadcast<Response>(
      endpointLabel: 'postInventoryBondOut',
      tables: const {
        'inventory_bonds', 'inventory', 'stock_movements', 'products',
        'accounting', 'journal_entries', 'location_stock',
      },
      body: () async {
        // The duplicate check runs INSIDE the transaction that moves the stock.
        (int, bool) result;
        try {
          result = await db.transaction(() async {
            final dup = await existing();
            if (dup != null) return (dup.id, true);
            final id = await service.createIssueBond(
              items: lines,
              warehouseId: warehouseId,
              locationId: headerLocation,
              notes: data['notes'] as String?,
              userId: userId,
              date: date,
              globalId: incomingGlobalId,
              bondNumber: data['bondNumber'] as String?, // NUM-R6
            );
            return (id, false);
          });
        } on OutboundCostRequiredException {
          // zero_cost_policy=block and no known cost: the whole bond rolled back.
          return errorResponse('cost_required', statusCode: 422);
        } on Exception catch (e) {
          // the loser of a race hits the UNIQUE global id of the winner's bond
          final winner = isUniqueViolation(e) ? await existing() : null;
          if (winner == null) rethrow;
          result = (winner.id, true);
        }
        return jsonResponse({
          'success': true,
          'serverId': result.$1,
          if (result.$2) 'dedup': true,
        });
      },
    );
  }
}
