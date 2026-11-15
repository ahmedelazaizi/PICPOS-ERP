// T3 (owner: "purchase invoice from the warehouse phone"): a user holding
// `purchases_create` creates a purchase invoice from the phone. The invoice is
// made by the SAME `createPurchaseInvoice` the receipt `convert` and the
// desktop use, so stock movements, WAC costing, the journal entry, the supplier
// balance, the treasury leg and the branch (from the warehouse) behave
// identically. Nothing is computed here that the DAO owns.
//
//   GET  /api/m1/wh/purchase/suppliers?q=     predictive supplier search (no balances)
//   GET  /api/m1/wh/purchase/items?barcode=|q= items with trackExpiry, taxRate and, for
//                                              users holding `products_cost_view`, lastCost
//   GET  /api/m1/wh/purchase/options          scope warehouses + safes of the branch
//   POST /api/m1/wh/purchase-invoices         create (idempotent by X-Idempotency-Key AND globalId)
//
// All need `warehouse_mobile_access` + `purchases_create`; the warehouse must
// be in the caller's [WhScope]. A user without `purchases_create` gets 403 and
// the receipt flow is untouched.
import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../core/permissions/warehouse_permission_codes.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../data/database/database.dart';
import '../../../data/services/purchase_cost_policy.dart';
import '../server_purchase_totals.dart';
import 'wh_doc_store.dart';
import 'wh_http.dart';

const _perms = [WarehousePermissionCodes.warehouseMobileAccess, PermissionCodes.purchasesCreate];

class WhPurchaseInvoiceApi {
  WhPurchaseInvoiceApi(this.db) : _http = WhHttp(db), store = WhDocStore(db);
  final AppDatabase db;
  final WhHttp _http;
  final WhDocStore store;

  Future<Response> suppliers(Request request) => _http.run(request, _perms, (ctx) async {
        final q = (request.requestedUri.queryParameters['q'] ?? '').trim();
        final like = '%${q.replaceAll('%', '').replaceAll('_', '')}%';
        final rows = await (db.select(db.parties)
              ..where((p) =>
                  p.isSupplier.equals(true) &
                  p.isActive.equals(true) &
                  p.deletedAt.isNull() &
                  (q.isEmpty ? const Constant(true) : (p.name.like(like) | p.phone.like(like) | p.code.like(like))))
              ..orderBy([(p) => OrderingTerm.asc(p.name)])
              ..limit(20))
            .get();
        return WhHttp.json({
          'suppliers': [for (final p in rows) {'id': p.id, 'name': p.name, 'phone': p.phone}],
        });
      });

  Future<Response> items(Request request) => _http.run(request, _perms, (ctx) async {
        final params = request.requestedUri.queryParameters;
        final barcode = (params['barcode'] ?? '').trim();
        final q = (params['q'] ?? '').trim();
        if (barcode.isEmpty && q.length < 2) throw WhError('query_too_short', 400);
        final List<Product> found;
        if (barcode.isNotEmpty) {
          final byProduct = await db.getProductByBarcode(barcode);
          final unit = byProduct == null ? await db.getUnitByBarcode(barcode) : null;
          final byUnit = unit == null
              ? null
              : await (db.select(db.products)..where((p) => p.id.equals(unit.productId))).getSingleOrNull();
          final p = byProduct ?? byUnit;
          found = p == null ? const [] : [p];
        } else {
          final like = '%${q.replaceAll('%', '').replaceAll('_', '')}%';
          found = await (db.select(db.products)
                ..where((p) => p.isActive.equals(true) & (p.name.like(like) | p.code.like(like) | p.barcode.like(like)))
                ..limit(20))
              .get();
        }
        final seeCost = await db.userHasPermission(ctx.userId, PermissionCodes.productsCostView);
        final out = <Map<String, Object?>>[];
        for (final p in found) {
          double? last;
          if (seeCost) {
            last = await PurchaseCostPolicy(db).lastCost(p.id);
          }
          out.add({
            'id': p.id,
            'code': p.code,
            'barcode': p.barcode,
            'name': p.name,
            'trackExpiry': p.trackExpiry,
            'taxRate': p.taxRate,
            if (last != null) 'lastCost': fmtQty(last),
          });
        }
        return WhHttp.json({'items': out, 'costVisible': seeCost});
      });

  Future<List<Safe>> _safesOf(int branchId) => (db.select(db.safes)
        ..where((s) => s.isActive.equals(true) & (s.branchId.equals(branchId) | s.branchId.isNull()))
        ..orderBy([(s) => OrderingTerm.asc(s.id)]))
      .get();

  Future<Response> options(Request request) => _http.run(request, _perms, (ctx) async {
        return WhHttp.json({
          'warehouses': [for (final w in ctx.scope.warehouses) {'id': w.id, 'name': w.name}],
          'safes': [
            for (final s in await _safesOf(ctx.branchId)) {'id': s.id, 'name': s.name, 'type': s.safeType},
          ],
          'paymentTypes': ['credit', 'cash'],
        });
      });

  Future<Response> create(Request request) => _http.run(request, _perms, (ctx) async {
        final body = await WhHttp.body(request);
        final gid = '${body['globalId'] ?? ''}'.trim();
        final rawLines = body['lines'];
        final supplierId = (body['supplierId'] as num?)?.toInt();
        final warehouseId = (body['warehouseId'] as num?)?.toInt();
        if (gid.length < 8 || rawLines is! List || rawLines.isEmpty || supplierId == null || warehouseId == null) {
          throw WhError('bad_request', 400);
        }
        final out = await store.command(ctx, action: 'purchase_invoice_create', body: body, effect: () async {
          // A different command key carrying the SAME document id (a phone that
          // re-queued the form): answer the existing invoice, never a second one.
          final existing = await (db.select(db.purchaseInvoices)..where((i) => i.globalId.equals(gid))).getSingleOrNull();
          if (existing != null) {
            return (docId: null, result: {'invoiceId': existing.id, 'invoiceNumber': existing.invoiceNumber, 'duplicate': true});
          }
          if (!ctx.scope.allows(warehouseId)) throw WhError('warehouse_forbidden', 403);
          final supplier = await (db.select(db.parties)..where((p) => p.id.equals(supplierId))).getSingleOrNull();
          if (supplier == null || !supplier.isSupplier || supplier.deletedAt != null) throw WhError('supplier_not_found', 422);
          final supplierInvoiceNumber = (body['supplierInvoiceNumber'] as String?)?.trim();
          final duplicateSupplierInvoiceNumber = supplierInvoiceNumber != null &&
              supplierInvoiceNumber.isNotEmpty &&
              (await (db.select(db.purchaseInvoices)
                    ..where((i) =>
                        i.supplierId.equals(supplierId) &
                        i.supplierInvoiceNumber.equals(supplierInvoiceNumber) &
                        i.isDeleted.equals(false))
                    ..limit(1))
                  .get())
                  .isNotEmpty;

          // The order named by the phone (prefill / consumption), checked first:
          // a line left without a cost takes the ORDER's cost, so the phone
          // never has to be told what the order costs.
          int? sourceOrderId;
          final poItems = <PurchaseOrderItem>[];
          final poRef = (body['sourcePoRef'] as String?)?.trim();
          if (poRef != null && poRef.isNotEmpty) {
            final id = int.tryParse(poRef);
            final po = await (db.select(db.purchaseOrders)
                  ..where((p) => id == null ? p.globalId.equals(poRef) : (p.id.equals(id) | p.globalId.equals(poRef)))
                  ..limit(1))
                .getSingleOrNull();
            if (po == null) throw WhError('po_not_found', 404);
            if (!ctx.scope.allows(po.warehouseId)) throw WhError('warehouse_forbidden', 403);
            if (po.supplierId != supplierId) throw WhError('po_supplier_mismatch', 422);
            sourceOrderId = po.id;
            poItems.addAll(await db.getPurchaseOrderItems(po.id));
          }

          final seeCost = await db.userHasPermission(ctx.userId, PermissionCodes.productsCostView);
          final products = await db.getProductsByIds([
            for (final r in rawLines) ((r as Map)['productId'] as num?)?.toInt() ?? -1,
          ]);
          final items = <PurchaseInvoiceItemsCompanion>[];
          var gross = 0.0, taxTotal = 0.0, lineDiscounts = 0.0;
          for (final raw in rawLines) {
            final l = (raw as Map).cast<String, Object?>();
            final pid = (l['productId'] as num?)?.toInt();
            final p = pid == null ? null : products[pid];
            if (p == null) throw WhError('product_not_found', 422);
            final qty = parseQty(l['quantity']);
            final orderLine = poItems.where((i) => i.productId == p.id).firstOrNull;
            final costOmitted = l['unitCost'] == null || '${l['unitCost']}'.trim().isEmpty;
            // An omitted cost takes the order's cost, else the known last cost;
            // with neither known it stays a validation error (invalid_quantity).
            final knownCost = !costOmitted ? null : orderLine?.unitCost ?? await PurchaseCostPolicy(db).lastCost(p.id);
            final cost = knownCost != null && knownCost > 0 ? knownCost : parseQty(l['unitCost'], allowZero: true);
            final disc = l['discount'] == null ? 0.0 : parseQty(l['discount'], allowZero: true);
            final batch = (l['batchNumber'] as String?)?.trim();
            final expiry = l['expiryDate'] == null ? null : DateTime.tryParse('${l['expiryDate']}');
            if (p.trackExpiry && (batch == null || batch.isEmpty || expiry == null)) {
              throw WhError('batch_required', 422, {'productId': p.id});
            }
            final subtotal = qty * cost;
            if (disc > subtotal + 1e-9) throw WhError('invalid_discount', 422);
            gross += subtotal;
            lineDiscounts += disc;
            final lineGid = '${l['lineGlobalId'] ?? ''}'.trim();
            items.add(PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: p.id,
              quantity: qty,
              unitCost: cost,
              total: subtotal,
              discount: Value(disc),
              batchNumber: Value(batch == null || batch.isEmpty ? null : batch),
              expiryDate: Value(expiry),
              globalId: lineGid.length >= 8 ? Value(lineGid) : const Value.absent(),
            ));
          }
          final derived = await deriveServerPurchaseTotals(
            db,
            data: {'discount': body['discount']},
            rawItems: [
              for (final raw in rawLines)
                {'discount': (raw as Map)['discount']},
            ],
            items: items,
          );
          if (derived.mismatch.isNotEmpty) {
            throw WhError('totals_mismatch', 422, {'fields': derived.mismatch});
          }
          items
            ..clear()
            ..addAll(derived.items);
          taxTotal = derived.tax;
          final headerDiscount = body['discount'] == null ? 0.0 : parseQty(body['discount'], allowZero: true);
          // `discount` is the document TOTAL: it includes the line discounts.
          final discount = FinancialUtils.round(headerDiscount > lineDiscounts ? headerDiscount : lineDiscounts);
          if (discount > gross + taxTotal + 1e-9) throw WhError('invalid_discount', 422);
          final total = derived.total;

          final payType = '${body['paymentType'] ?? 'credit'}';
          if (payType != 'credit' && payType != 'cash') throw WhError('invalid_payment_type', 422);
          var paid = 0.0;
          int? safeId;
          if (payType == 'cash') {
            safeId = (body['safeId'] as num?)?.toInt();
            if (safeId != null) {
              final ok = (await _safesOf(ctx.branchId)).any((s) => s.id == safeId);
              if (!ok) throw WhError('safe_not_found', 422);
            } else if (await db.getDefaultSafeByType('cash') == null) {
              throw WhError('safe_required', 422);
            }
            paid = total;
          }

          final note = (body['notes'] as String?)?.trim();
          final int invoiceId;
          try {
            await PurchaseCostPolicy(db).enforce(ctx.userId, [
              for (final i in items) (productId: i.productId.value, unitCost: i.unitCost.value),
            ], sourceOrderId: sourceOrderId);
            invoiceId = await db.createPurchaseInvoice(
              supplierId: supplierId,
              warehouseId: warehouseId,
              items: items,
              paid: paid,
              paymentMethod: payType,
              safeId: safeId,
              supplierInvoiceNumber: supplierInvoiceNumber,
              notes: note == null || note.isEmpty ? '📱 ${ctx.deviceId}' : '$note 📱 ${ctx.deviceId}',
              userId: ctx.userId,
              discount: discount,
              globalId: gid,
              sourceOrderId: sourceOrderId,
            );
          } on PurchaseCostEditForbidden {
            throw WhError(PurchaseCostEditForbidden.code, 422);
          } on PurchaseOrderNotConsumable catch (e) {
            throw WhError(e.code, 409);
          }
          final inv = await (db.select(db.purchaseInvoices)..where((i) => i.id.equals(invoiceId))).getSingle();
          // `seeCost` only decides whether the answer carries money figures.
          return (
            docId: null,
            result: {
              'invoiceId': invoiceId,
              'invoiceNumber': inv.invoiceNumber,
              'supplierInvoiceNumber': inv.supplierInvoiceNumber,
              'duplicateSupplierInvoiceNumber': duplicateSupplierInvoiceNumber,
              'status': inv.status,
              if (seeCost) 'total': inv.total.toString(),
            },
          );
        });
        return WhHttp.json(out);
      });
}
