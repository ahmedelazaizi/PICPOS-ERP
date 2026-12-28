// ApiDataHandler - status and delete of a purchase order.
part of '../api_data_handler.dart';

const _poLockedMessages = {
  'po_already_converted': 'أمر الشراء محوَّل إلى فاتورة على الجهاز الرئيسي؛ لا تتغيّر حالته ولا يُحذف',
  'po_not_draft': 'لا يُحذف أمر شراء غير مسودة على الجهاز الرئيسي',
};

extension ApiDataPurchaseOrderStateRoutes on ApiDataHandler {
  Response get _poNotFound =>
      documentNotFound('أمر الشراء غير موجود على الجهاز الرئيسي');

  /// 409 for a stale device: an invoiced order keeps its state, and only a
  /// draft is deleted (the same rule the local DAO applies).
  Response? _poLocked(PurchaseOrderData po, {bool deleting = false}) {
    final code = po.convertedToInvoiceId != null
        ? 'po_already_converted'
        : (deleting && po.status != 'draft' ? 'po_not_draft' : null);
    if (code == null) return null;
    return jsonResponse({
      'success': false,
      'error': code,
      'code': code,
      'message': _poLockedMessages[code],
    }, statusCode: 409);
  }

  Future<PurchaseOrderData?> _namedPurchaseOrder(
      String id, Map<String, dynamic> body) async {
    final oid =
        await resolveDocumentId(db, 'purchase_orders', id, body['globalId']);
    return oid == null ? null : db.getPurchaseOrderById(oid);
  }

  Future<Response> putPurchaseOrderStatus(Request request, String id) async {
    try {
      // Spec 077 Batch 5 (Spec 060 Phase 2): per-user permission gate.
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.purchasesEdit);
      if (perm != null) return perm;
      final data = json.decode(await request.readAsString()) as Map<String, dynamic>;
      final po = await _namedPurchaseOrder(id, data);
      if (po == null) return _poNotFound;
      final locked = _poLocked(po);
      if (locked != null) return locked;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'putPurchaseOrderStatus',
        tables: const {'purchase_orders'},
        body: () async {
          await (db.update(db.purchaseOrders)..where((o) => o.id.equals(po.id)))
              .write(PurchaseOrdersCompanion(
                  status: Value(data['status'] as String)));
          return jsonResponse({'success': true});
        },
      );
    } catch (e) {
      return ApiErrors.fail(e, 'Failed to update purchase order status');
    }
  }

  Future<Response> deletePurchaseOrder(Request request, String id) async {
    try {
      // Spec 077 Batch 5 (Spec 060 Phase 2): per-user permission gate.
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.purchasesDelete);
      if (perm != null) return perm;
      final po = await _namedPurchaseOrder(id, await optionalJsonBody(request));
      if (po == null) return _poNotFound;
      final locked = _poLocked(po, deleting: true);
      if (locked != null) return locked;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'deletePurchaseOrder',
        tables: const {'purchase_orders'},
        body: () async {
          await db.transaction(() async {
            await (db.delete(db.purchaseOrderItems)
                  ..where((i) => i.orderId.equals(po.id)))
                .go();
            await (db.delete(db.purchaseOrders)..where((o) => o.id.equals(po.id)))
                .go();
          });
          broadcastRecordDeleted('purchase_orders', po.id);
          return jsonResponse({'success': true});
        },
      );
    } catch (e) {
      return ApiErrors.fail(e, 'Failed to delete purchase order');
    }
  }
}
