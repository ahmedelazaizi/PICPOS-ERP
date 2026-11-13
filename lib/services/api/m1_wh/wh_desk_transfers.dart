// Desktop warehouse-to-warehouse transfer approval flow (owner decision Q10,
// 2026-11): request -> approval -> dispatched (in transit) -> received -> closed.
//
// It is NOT a second implementation: documents are `wh_mobile_docs` rows of kind
// `transfer` and every stock/ledger step is [WhTransferService] (the phone's), so
// the phone and the desktop see the same transfers and goods_in_transit is
// accounted in ONE place. What this class adds over the phone routes:
//   * the caller is a signed-in DESKTOP user (not a paired phone): scope = his
//     branches/warehouses, no device/branch gate;
//   * locations (`fromLocationId`/`toLocationId` in the doc's data_json) and the
//     "quantity <= available at the source location" check at request time;
//   * `cancel` (before dispatch) and `close` (after a full receipt);
//   * a system administrator may decide on his own request (single-person
//     shops); every such use is written to the activity log as `wh_self_approval`.
//     Phone routes keep the strict four-eyes rule.
//   * every transition goes through [WhDocStore.command]: idempotent by key,
//     event row + hash-chained activity log inside the same transaction.
//
// Permissions (existing codes only): inventory_transfer = everything (request /
// dispatch / receive / close / cancel by the author / list); on top of it
// stock_adjust_approve = approve / reject / resolve a shortage / cancel
// someone else's request (same code the phone flow uses).
import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../core/permissions/warehouse_permission_codes.dart';
import '../../../data/database/database.dart';
import '../../activity_logger.dart';
import 'wh_doc_store.dart';
import 'wh_error_classifier.dart';
import 'wh_http.dart';
import 'wh_scope.dart';
import 'wh_transfer_service.dart';

/// Setting «تفعيل دورة موافقة التحويل بين المستودعات» - default ON (Q10).
const String kDeskTransferApprovalSetting = 'desktop_transfer_approval_enabled';

const _approvalActions = {'approve', 'approve_dispatch', 'reject', 'resolve'};
// `approve_dispatch` = «اعتماد وإرسال فوراً»: اعتمادٌ ثمّ إرسالٌ في **أمرٍ واحدٍ
// ذرّيّ** (فشلُ الإرسال — نقصُ مخزون — يُسقط الاعتماد أيضاً) بنفس شروط
// الاعتماد (صلاحيةُ الاعتماد + قاعدةُ العينين مع استثناء المدير) وبسجلّ التدقيق.
const kDeskTransferActions = {
  'approve', 'approve_dispatch', 'reject', 'dispatch', 'receive', 'cancel', 'close', 'resolve',
};

class WhDeskTransfers {
  WhDeskTransfers(this.db) : store = WhDocStore(db) {
    svc = WhTransferService(db, store);
  }
  final AppDatabase db;
  final WhDocStore store;
  late final WhTransferService svc;

  Future<bool> approvalEnabled() async => await db.getSettingValue(kDeskTransferApprovalSetting) != 'false';

  Future<void> setApprovalEnabled(bool on) => db.setSetting(kDeskTransferApprovalSetting, on ? 'true' : 'false');

  Future<bool> _isAdmin(int userId) async {
    final u = await (db.select(db.users)..where((x) => x.id.equals(userId))).getSingleOrNull();
    final roleId = u?.roleId;
    if (roleId == null) return false;
    final r = await db.getRoleById(roleId);
    return r != null && r.isSystemRole && r.name == 'مدير النظام';
  }

  Future<void> _need(int userId, String code) async {
    if (!await db.userHasPermission(userId, code)) throw WhError('permission_denied', 403);
  }

  /// Warehouses this desktop user may touch: active, in his branches and his
  /// warehouse scope (null scope = all).
  Future<WhScope> _scope(int userId) async {
    final branches = await db.isFullBranchAccessUser(userId) ? null : (await db.getUserAccessibleBranchIds(userId)).toSet();
    final userScope = await db.getWarehouseScopeForUser(userId);
    final rows = await (db.select(db.warehouses)
          ..where((w) => w.isActive.equals(true) & w.deletedAt.isNull())
          ..orderBy([(w) => OrderingTerm.asc(w.id)]))
        .get();
    return WhScope(branchId: 0, warehouses: [
      for (final w in rows)
        if ((userScope == null || userScope.contains(w.id)) &&
            (branches == null || (w.branchId != null && branches.contains(w.branchId))))
          w,
    ]);
  }

  Future<WhCtx> _ctx(int userId, String deviceId, String key) async => WhCtx(
        userId: userId,
        branchId: 0,
        deviceId: deviceId,
        scope: await _scope(userId),
        request: Request('POST', Uri.parse('http://desk/transfers'), headers: {'x-idempotency-key': key}),
      );

  // ───────────────────────────── availability ──────────────────────────────

  /// What the source can give for [productId]: the bin's quantity when bins are
  /// on and a location is named, else the warehouse balance.
  Future<double> available(int productId, int warehouseId, int? locationId) async {
    if (locationId != null && await db.warehouseBinsEnabled()) {
      await db.syncDefaultBinStock(productId, warehouseId);
      return db.locationStockQuantity(productId, warehouseId, locationId);
    }
    final b = await (db.select(db.inventoryBalances)
          ..where((x) => x.productId.equals(productId) & x.warehouseId.equals(warehouseId)))
        .getSingleOrNull();
    return b?.quantity ?? 0;
  }

  // ───────────────────────────── commands ──────────────────────────────────

  Future<Map<String, Object?>> create(int userId, String deviceId, String key, Map<String, Object?> body) async {
    try {
      await _need(userId, PermissionCodes.inventoryTransfer);
      final ctx = await _ctx(userId, deviceId, key);
      return await store.command(ctx, action: 'transfer:create', body: body, effect: () async {
        final from = (body['fromWarehouseId'] as num?)?.toInt();
        final lines = body['lines'];
        if (from != null && lines is List) {
          final fromLoc = (body['fromLocationId'] as num?)?.toInt();
          for (final raw in lines) {
            final l = (raw as Map).cast<String, Object?>();
            final pid = (l['productId'] as num?)?.toInt();
            if (pid == null) continue;
            final loc = (l['locationId'] as num?)?.toInt() ?? fromLoc;
            // Location membership first (a foreign bin has no meaningful stock).
            if (loc != null) {
              try {
                await db.assertLocationInWarehouse(loc, from);
              } on StateError {
                throw WhError('location_mismatch', 422, {'locationId': loc});
              }
            }
            if (parseQty(l['quantity']) > await available(pid, from, loc) + 1e-9) {
              throw WhError('insufficient_stock', 422, {'productId': pid});
            }
          }
        }
        final doc = await svc.request(ctx, body);
        return (docId: doc.id, result: {'doc': await deskJson(doc)});
      });
    } catch (e) {
      throw classifyWhFailure(e);
    }
  }

  Future<Map<String, Object?>> act(
    int userId,
    String deviceId,
    String key,
    String gid,
    String action,
    Map<String, Object?> body,
  ) async {
    try {
      if (!kDeskTransferActions.contains(action)) throw WhError('bad_request', 400);
      await _need(userId, PermissionCodes.inventoryTransfer);
      if (_approvalActions.contains(action)) await _need(userId, WarehousePermissionCodes.stockAdjustApprove);
      final ctx = await _ctx(userId, deviceId, key);
      final admin = await _isAdmin(userId);
      return await store.command(ctx, action: 'transfer:$action', body: {'gid': gid, ...body}, effect: () async {
        final doc = await store.mustGet(gid);
        if (doc.kind != 'transfer' ||
            !(ctx.scope.allows(doc.warehouseId) || (doc.toWarehouseId != null && ctx.scope.allows(doc.toWarehouseId!)))) {
          throw WhError('doc_not_found', 404);
        }
        final v = (body['expectedVersion'] as num?)?.toInt();
        store.requireVersion(doc, v);
        final self = admin && switch (action) {
          'approve' || 'approve_dispatch' || 'reject' => doc.createdBy == userId,
          'receive' => doc.data['dispatchedBy'] == userId,
          'resolve' => {doc.createdBy, doc.data['dispatchedBy'], doc.data['receivedBy']}.contains(userId),
          _ => false,
        };
        final res = switch (action) {
          'approve' => await _scoped(ctx, doc.warehouseId, () => svc.approve(doc, userId, expectedVersion: v, adminBypass: admin)),
          'approve_dispatch' => await _approveAndDispatch(ctx, doc, userId, v, admin),
          'reject' => await _scoped(ctx, doc.warehouseId, () => svc.reject(doc, userId, expectedVersion: v, adminBypass: admin)),
          'dispatch' => await svc.dispatch(doc, ctx, expectedVersion: v),
          'receive' => await svc.receive(doc, ctx, _received(body), expectedVersion: v,
              toLocationId: (body['toLocationId'] as num?)?.toInt(), adminBypass: admin),
          'resolve' => await _scoped(ctx, doc.warehouseId,
              () => svc.resolve(doc, userId, '${body['resolution'] ?? ''}', expectedVersion: v, adminBypass: admin)),
          'cancel' => await _cancel(doc, userId, v),
          _ => await svc.close(doc, userId, expectedVersion: v),
        };
        if (self) {
          await ActivityLogger(db).log(
            userId: userId,
            userName: 'admin#$userId',
            action: 'wh_self_approval',
            entityType: 'wh_mobile_doc',
            entityId: doc.id,
            description: 'wh_mobile_doc $action by its own maker/handler (system administrator)',
            deviceInfo: deviceId,
          );
        }
        return (docId: doc.id, result: {'doc': await deskJson(res)});
      });
    } catch (e) {
      throw classifyWhFailure(e);
    }
  }

  Future<WhDoc> _scoped(WhCtx ctx, int warehouseId, Future<WhDoc> Function() run) {
    if (!ctx.scope.allows(warehouseId)) throw WhError('warehouse_forbidden', 403);
    return run();
  }

  Future<WhDoc> _approveAndDispatch(WhCtx ctx, WhDoc doc, int userId, int? v, bool admin) async {
    final approved = await _scoped(ctx, doc.warehouseId, () => svc.approve(doc, userId, expectedVersion: v, adminBypass: admin));
    return svc.dispatch(approved, ctx);
  }

  Future<WhDoc> _cancel(WhDoc doc, int userId, int? v) async {
    if (doc.createdBy != userId) await _need(userId, WarehousePermissionCodes.stockAdjustApprove);
    return svc.cancel(doc, userId, expectedVersion: v);
  }

  Map<String, ({double ok, double damaged})> _received(Map<String, Object?> body) {
    final raw = body['lines'];
    if (raw is! List) throw WhError('bad_request', 400);
    final out = <String, ({double ok, double damaged})>{};
    for (final x in raw) {
      final l = (x as Map).cast<String, Object?>();
      final g = '${l['lineGlobalId'] ?? ''}';
      if (g.isEmpty || out.containsKey(g)) throw WhError('bad_request', 400);
      out[g] = (ok: parseQty(l['received'] ?? '0', allowZero: true), damaged: parseQty(l['damaged'] ?? '0', allowZero: true));
    }
    return out;
  }

  // ───────────────────────────── reading ───────────────────────────────────

  Future<List<Map<String, Object?>>> list(
    int userId, {
    List<String>? states,
    int? warehouseId,
    DateTime? from,
    DateTime? to,
  }) async {
    try {
      await _need(userId, PermissionCodes.inventoryTransfer);
      final scope = await _scope(userId);
      final docs = await store.list(kind: 'transfer', states: states, warehouseIds: scope.warehouseIds);
      final out = <Map<String, Object?>>[];
      for (final d in docs) {
        if (warehouseId != null && d.warehouseId != warehouseId && d.toWarehouseId != warehouseId) continue;
        final at = d.createdAt;
        if (from != null && at != null && at.isBefore(from)) continue;
        if (to != null && at != null && !at.isBefore(to)) continue;
        out.add(await deskJson(d));
      }
      return out;
    } catch (e) {
      throw classifyWhFailure(e);
    }
  }

  /// [WhDocStore.toJson] plus what the desktop shows: locations, who handled it,
  /// product names and the per-line received / damaged / short / lots.
  Future<Map<String, Object?>> deskJson(WhDoc d) async {
    final base = await store.toJson(d, withLines: false);
    final data = d.data;
    final lines = <Map<String, Object?>>[];
    for (final l in await store.lines(d.id)) {
      final p = await db.getProductById(l.productId);
      final ex = l.extra;
      lines.add({
        'lineGlobalId': l.gid,
        'productId': l.productId,
        'productName': p?.name ?? '#${l.productId}',
        'quantity': fmtQty(l.qty),
        if (l.locationId != null) 'locationId': l.locationId,
        'received': fmtQty((ex['received'] as num?)?.toDouble() ?? 0),
        'damaged': fmtQty((ex['damaged'] as num?)?.toDouble() ?? 0),
        'short': fmtQty((ex['short'] as num?)?.toDouble() ?? 0),
        'lots': [
          for (final lot in (ex['lots'] as List? ?? const [])) '${(lot as Map)['batchNumber']}',
        ],
      });
    }
    return {
      ...base,
      if (d.reason != null) 'note': d.reason,
      if (data['fromLocationId'] != null) 'fromLocationId': data['fromLocationId'],
      if (data['toLocationId'] != null) 'toLocationId': data['toLocationId'],
      if (data['dispatchedBy'] != null) 'dispatchedBy': data['dispatchedBy'],
      if (data['receivedBy'] != null) 'receivedBy': data['receivedBy'],
      'lines': lines,
    };
  }
}
