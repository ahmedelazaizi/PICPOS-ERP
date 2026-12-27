// ApiHandler - restaurant tables for the Cashier phone: `/api/m1/tables/**`.
//
// The phone is a waiter: it reads the floor, opens, adds items and sends them to
// the kitchen. Only the [TableOp]s marked `phone` are registered, so there is no
// payment route here (collection stays on the cashier devices). Past the device
// scope a request takes the same gate as the LAN routes with a phone actor, so
// the main reprices every line and ignores the prices the phone sent.
part of '../api_handler.dart';

/// restaurant tables routes of the phone (see [ApiHandler]).
extension ApiHandlerM1TableRoutes on ApiHandler {
  void _registerM1TableRoutes(Router router) {
    for (final op in TableOp.values) {
      if (!op.phone) continue;
      router.add(op.method, op.routePattern(forPhone: true),
          (Request request) => _m1TableRequest(op, request));
    }
  }

  Future<Response> _m1TableRequest(TableOp op, Request request) async {
    // A lapsed session is 401 (the phone signs in again), not a scope refusal.
    final denied =
        await ApiUserCtx.requirePermission(request, _db, op.permission);
    if (denied?.statusCode == 401) return denied!;
    final scope = await _m1PosDeviceScope(request);
    if (scope == null) {
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    }
    final (_, branchId) = scope;
    return _tableRequest(op, request, phoneBranchId: branchId);
  }

  /// A phone adds only what its branch's catalog (`bootstrap`) holds.
  Future<void> _m1RequireBranchProducts(
      SubmitTableCartCommand command, int branchId) async {
    final warehouses = await (_db.select(_db.warehouses)
          ..where((w) => w.branchId.equals(branchId)))
        .get();
    final allowed = {for (final w in warehouses) w.id};
    final products = await (_db.select(_db.products)
          ..where((p) =>
              p.id.isIn({for (final l in command.lines) l.productId}) |
              p.globalId.isIn({for (final l in command.lines) ?l.productGid})))
        .get();
    for (final line in command.lines) {
      // The line's product as the kitchen executor resolves it: gid first.
      final product = products.where((p) => line.productGid == null
          ? p.id == line.productId
          : p.globalId == line.productGid);
      final warehouse = product.firstOrNull?.warehouseId;
      if (warehouse != null && !allowed.contains(warehouse)) {
        throw TableApiException(TableErrorCode.validationFailed,
            serverMessage: tr('الصنف «{p0}» غير متاح على الجهاز الرئيسي.',
                {'p0': product.first.name}));
      }
    }
  }

  /// The phone collects no table bill: its sale route takes no table invoice.
  Response? _m1TableSaleRefusal(Map<String, dynamic> sale) =>
      sale['saleType'] != kTableSaleType
          ? null
          : _json({'error': 'pos_scope_denied', 'field': 'saleType'},
              statusCode: 403);
}
