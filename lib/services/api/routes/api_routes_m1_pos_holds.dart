part of '../api_handler.dart';

extension ApiHandlerM1PosHolds on ApiHandler {
  void _registerM1PosHoldRoutes(Router router) {
    router.get('/api/m1/pos/holds', _m1PosHoldsList);
    router.post('/api/m1/pos/holds', _m1PosHoldsCreate);
    router.get('/api/m1/pos/holds/<id>', _m1PosHoldsGet);
    router.post('/api/m1/pos/holds/<id>/lock', _m1PosHoldsLock);
    router.put('/api/m1/pos/holds/<id>', _m1PosHoldsUpdate);
    router.post('/api/m1/pos/holds/<id>/cancel', _m1PosHoldsCancel);
    router.post('/api/m1/pos/holds/<id>/restore', _m1PosHoldsRestore);
  }

  Future<(int, int)?> _m1PosHoldScope(Request request) async {
    if (request.context['lanDeviceKind'] != LanDeviceRoutePolicy.posKind)
      return null;
    final user = ApiUserCtx.userIdOf(request);
    if (user == null) return null;
    if (await ApiUserCtx.requirePermission(
          request,
          _db,
          PermissionCodes.posAccess,
        ) !=
        null)
      return null;
    final branch = request.context['lanDeviceBranchId'] as int?;
    if (branch == null) return null;
    final allowed = await (_db.select(
      _db.userBranchAccess,
    )..where((a) => a.userId.equals(user))).get();
    if (allowed.isNotEmpty && !allowed.any((a) => a.branchId == branch))
      return null;
    await _db.ensureM1PosHoldsSchema();
    return (user, branch);
  }

  Future<bool> _m1CanManageHolds(int userId) =>
      _db.userHasPermission(userId, PermissionCodes.posManageHeldOrders);

  Future<Response> _m1PosHoldsList(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    final (user, branch) = scope;
    final manager = await _m1CanManageHolds(user);
    final now = DateTime.now().millisecondsSinceEpoch;
    final expiredRows = await _db
        .customSelect(
          'SELECT global_id FROM m1_pos_holds WHERE branch_id = ? AND status = \'active\' AND expires_at <= ?',
          variables: [Variable<int>(branch), Variable<int>(now)],
        )
        .get();
    for (final expiredRow in expiredRows) {
      final globalId = expiredRow.data['global_id'] as String;
      await _db.transaction(() async {
        final changed = await _db.customUpdate(
          'UPDATE m1_pos_holds SET status = \'expired\', updated_at = ? WHERE global_id = ? AND branch_id = ? AND status = \'active\' AND expires_at <= ?',
          variables: [
            Variable<int>(now),
            Variable<String>(globalId),
            Variable<int>(branch),
            Variable<int>(now),
          ],
        );
        if (changed == 1)
          await _m1PosHoldAudit(globalId, branch, user, 'archived', 'expired');
      });
    }
    final rows = await _db
        .customSelect(
          'SELECT * FROM m1_pos_holds WHERE branch_id = ? AND status IN (\'active\', \'expired\', \'cancelled\') ORDER BY created_at DESC',
          variables: [Variable<int>(branch)],
        )
        .get();
    return _json({
      'holds': [
        for (final r in rows)
          if (manager || r.data['owner_user_id'] == user) r.data,
      ],
    });
  }

  Future<Response> _m1PosHoldsGet(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    final (user, branch) = scope;
    final row = await _m1PosHoldRow(request.params['id'] ?? '', branch);
    if (row == null ||
        (row['owner_user_id'] != user && !await _m1CanManageHolds(user)))
      return _json({'error': 'hold_not_found'}, statusCode: 404);
    return _json(row);
  }

  Future<Map<String, dynamic>?> _m1PosHoldRow(
    String globalId,
    int branch,
  ) async =>
      (await _db
              .customSelect(
                'SELECT * FROM m1_pos_holds WHERE global_id = ? AND branch_id = ?',
                variables: [Variable<String>(globalId), Variable<int>(branch)],
              )
              .getSingleOrNull())
          ?.data;

  Future<Response> _m1PosHoldsCreate(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    try {
      final (user, branch) = scope;
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final gid = '${body['globalId'] ?? ''}';
      if (gid.isEmpty ||
          body['items'] is! List ||
          (body['items'] as List).isEmpty)
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final rawItems = body['items'] as List;
      if (rawItems.any((item) => item is! Map))
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final holdItems = rawItems
          .cast<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList();
      if (holdItems.any((item) => !_m1ValidHoldItem(item)) ||
          !_m1ValidHeaderDiscount(body['discount']))
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final duplicate = await _db
          .customSelect(
            'SELECT * FROM m1_pos_holds WHERE global_id = ?',
            variables: [Variable<String>(gid)],
          )
          .getSingleOrNull();
      if (duplicate != null) {
        final existing = duplicate.data;
        if (existing['branch_id'] != branch ||
            (existing['owner_user_id'] != user &&
                !await _m1CanManageHolds(user)))
          return _json({'error': 'hold_id_conflict'}, statusCode: 409);
        return _json(existing);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final repriced = await _m1RepriceItems(holdItems, branchId: branch);
      if (repriced.differences.any((change) => change['unavailable'] == true))
        return _json({'error': 'hold_product_unavailable'}, statusCode: 422);
      final discountDenied = await _m1EnforceHoldDiscounts(
        request,
        body,
        repriced.items,
      );
      if (discountDenied != null) return discountDenied;
      final payload = jsonEncode({
        'items': repriced.items,
        'discount': body['discount'] ?? 0,
        'customerId': body['customerId'],
        'note': body['note'],
      });
      final creation = await _db.transaction(() async {
        final inserted = await _db.customUpdate(
          'INSERT INTO m1_pos_holds(global_id, branch_id, owner_user_id, payload_json, status, created_at, expires_at, version, updated_at) VALUES(?, ?, ?, ?, \'active\', ?, ?, 1, ?) ON CONFLICT(global_id) DO NOTHING',
          variables: [
            Variable<String>(gid),
            Variable<int>(branch),
            Variable<int>(user),
            Variable<String>(payload),
            Variable<int>(now),
            Variable<int>(now + const Duration(hours: 24).inMilliseconds),
            Variable<int>(now),
          ],
        );
        final row = await _db
            .customSelect(
              'SELECT * FROM m1_pos_holds WHERE global_id = ?',
              variables: [Variable<String>(gid)],
            )
            .getSingleOrNull();
        if (inserted == 1 && row != null)
          await _m1PosHoldAudit(gid, branch, user, 'created');
        return (inserted: inserted, row: row);
      });
      final createdRow = creation.row;
      if (createdRow == null ||
          createdRow.data['branch_id'] != branch ||
          (createdRow.data['owner_user_id'] != user &&
              !await _m1CanManageHolds(user)))
        return _json({'error': 'hold_id_conflict'}, statusCode: 409);
      return _json(
        createdRow.data,
        statusCode: creation.inserted == 1 ? 201 : 200,
      );
    } catch (e) {
      return ApiErrors.failClean(e, code: 'hold_failed');
    }
  }

  Future<Response> _m1PosHoldsLock(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    final (user, branch) = scope;
    final gid = request.params['id'] ?? '';
    final row = await _m1PosHoldRow(gid, branch);
    if (row == null ||
        (row['owner_user_id'] != user && !await _m1CanManageHolds(user)))
      return _json({'error': 'hold_not_found'}, statusCode: 404);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (row['status'] != 'active' || (row['expires_at'] as num) <= now)
      return _json({'error': 'hold_expired'}, statusCode: 409);
    final lockExpiry = row['lock_expires_at'] as num?;
    if (lockExpiry != null && lockExpiry > now) {
      if (row['lock_owner'] != user)
        return _json({'error': 'hold_locked'}, statusCode: 409);
      return _json({
        ...row,
        'lockToken': row['lock_token'],
        'version': row['version'],
      });
    }
    final token = UuidV7.generate();
    final changed = await _db.customUpdate(
      'UPDATE m1_pos_holds SET lock_token = ?, lock_owner = ?, lock_expires_at = ? WHERE global_id = ? AND branch_id = ? AND status = \'active\' AND expires_at > ? AND (lock_expires_at IS NULL OR lock_expires_at <= ?)',
      variables: [
        Variable<String>(token),
        Variable<int>(user),
        Variable<int>(now + const Duration(minutes: 2).inMilliseconds),
        Variable<String>(gid),
        Variable<int>(branch),
        Variable<int>(now),
        Variable<int>(now),
      ],
    );
    if (changed != 1) return _json({'error': 'hold_locked'}, statusCode: 409);
    final lockedRow = await _m1PosHoldRow(gid, branch);
    return _json({
      ...lockedRow!,
      'lockToken': token,
      'version': row['version'],
    });
  }

  Future<Response> _m1PosHoldsUpdate(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    final (user, branch) = scope;
    final gid = request.params['id'] ?? '';
    try {
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final row = await _m1PosHoldRow(gid, branch);
      if (row == null ||
          (row['owner_user_id'] != user && !await _m1CanManageHolds(user)))
        return _json({'error': 'hold_not_found'}, statusCode: 404);
      final now = DateTime.now().millisecondsSinceEpoch;
      if (row['status'] != 'active' || (row['expires_at'] as num) <= now)
        return _json({'error': 'hold_expired'}, statusCode: 409);
      if (body['version'] != row['version'])
        return _json({
          'error': 'stale_version',
          'currentVersion': row['version'],
        }, statusCode: 409);
      if (row['lock_token'] != body['lockToken'] ||
          row['lock_owner'] != user ||
          (row['lock_expires_at'] as num? ?? 0) <= now)
        return _json({'error': 'hold_lock_required'}, statusCode: 409);
      if (body['items'] is! List || (body['items'] as List).isEmpty)
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final rawItems = body['items'] as List;
      if (rawItems.any((item) => item is! Map))
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final holdItems = rawItems
          .cast<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList();
      if (holdItems.any((item) => !_m1ValidHoldItem(item)) ||
          !_m1ValidHeaderDiscount(body['discount']))
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final sourcePayload =
          jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
      final sourceItems = (sourcePayload['items'] as List)
          .cast<Map<String, dynamic>>();
      final discount = body['discount'] ?? sourcePayload['discount'] ?? 0;
      final discountRequest = {...body, 'discount': discount};
      final keepOldPrice = body['keepOldPrice'] == true;
      final priceReason = '${body['priceReason'] ?? ''}'.trim();
      if (keepOldPrice &&
          (!await _db.userHasPermission(user, PermissionCodes.posPriceEdit) ||
              priceReason.isEmpty))
        return _json({
          'error': 'price_edit_permission_or_reason_required',
        }, statusCode: 403);
      final preservedPrices = keepOldPrice
          ? _m1PreservedPrices(sourceItems, holdItems)
          : null;
      if (keepOldPrice && preservedPrices == null)
        return _json({'error': 'source_price_mismatch'}, statusCode: 422);
      final repricing = await _m1RepriceItems(
        holdItems,
        branchId: branch,
        sourceItems: sourceItems,
        preservedPrices: preservedPrices,
      );
      final differences = _m1WithHeaderDiscountDifference(
        repricing.differences,
        sourcePayload['discount'],
        discount,
      );
      final discountDenied = await _m1EnforceHoldDiscounts(
        request,
        discountRequest,
        repricing.items,
      );
      if (discountDenied != null) return discountDenied;
      if (body['preview'] == true)
        return _json({
          'preview': true,
          'differences': differences,
          'globalId': gid,
        });
      if (repricing.differences.any((change) => change['unavailable'] == true))
        return _json({'error': 'hold_product_unavailable'}, statusCode: 409);
      if (differences.isNotEmpty &&
          (body['acceptRepricing'] != true ||
              !_m1RepricingMatches(body['expectedDifferences'], differences)))
        return _json({
          'error': body['acceptRepricing'] == true
              ? 'repricing_changed'
              : 'repricing_confirmation_required',
          'differences': differences,
        }, statusCode: 409);
      final payload = jsonEncode({
        'items': repricing.items,
        'discount': discount,
        'customerId': body['customerId'] ?? sourcePayload['customerId'],
        'note': body['note'] ?? sourcePayload['note'],
        if (keepOldPrice) 'priceEditReason': priceReason,
      });
      final changed = await _db.transaction(() async {
        final updateCount = await _db.customUpdate(
          'UPDATE m1_pos_holds SET payload_json = ?, version = version + 1, updated_at = ?, lock_token = NULL, lock_owner = NULL, lock_expires_at = NULL WHERE global_id = ? AND branch_id = ? AND version = ? AND lock_token = ? AND lock_owner = ? AND lock_expires_at > ? AND status = \'active\' AND expires_at > ?',
          variables: [
            Variable<String>(payload),
            Variable<int>(now),
            Variable<String>(gid),
            Variable<int>(branch),
            Variable<int>((row['version'] as num).toInt()),
            Variable<String>(body['lockToken'] as String),
            Variable<int>(user),
            Variable<int>(now),
            Variable<int>(now),
          ],
        );
        if (updateCount == 1)
          await _m1PosHoldAudit(
            gid,
            branch,
            user,
            'updated',
            keepOldPrice ? priceReason : null,
          );
        return updateCount;
      });
      if (changed != 1)
        return _json({
          'error': 'stale_version',
          'currentVersion': row['version'],
        }, statusCode: 409);
      return _json((await _m1PosHoldRow(gid, branch))!);
    } catch (e) {
      return ApiErrors.failClean(e, code: 'hold_update_failed');
    }
  }

  Future<Response> _m1PosHoldsCancel(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    final (user, branch) = scope;
    final gid = request.params['id'] ?? '';
    final row = await _m1PosHoldRow(gid, branch);
    if (row == null ||
        (row['owner_user_id'] != user && !await _m1CanManageHolds(user)))
      return _json({'error': 'hold_not_found'}, statusCode: 404);
    try {
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final reason = '${body['reason'] ?? ''}'.trim();
      if (reason.isEmpty)
        return _json({
          'error': 'cancellation_reason_required',
        }, statusCode: 422);
      final version = body['version'];
      if (version != row['version'])
        return _json({
          'error': 'stale_version',
          'currentVersion': row['version'],
        }, statusCode: 409);
      final now = DateTime.now().millisecondsSinceEpoch;
      final changed = await _db.transaction(() async {
        final updateCount = await _db.customUpdate(
          'UPDATE m1_pos_holds SET status = \'cancelled\', cancelled_reason = ?, version = version + 1, updated_at = ? WHERE global_id = ? AND branch_id = ? AND version = ? AND status = \'active\'',
          variables: [
            Variable<String>(reason),
            Variable<int>(now),
            Variable<String>(gid),
            Variable<int>(branch),
            Variable<int>((row['version'] as num).toInt()),
          ],
        );
        if (updateCount == 1) {
          await _m1PosHoldAudit(gid, branch, user, 'cancelled', reason);
          await _m1PosHoldAudit(gid, branch, user, 'archived', reason);
        }
        return updateCount;
      });
      if (changed != 1)
        return _json({'error': 'stale_version'}, statusCode: 409);
      return _json({
        'status': 'cancelled',
        'version': (row['version'] as num).toInt() + 1,
      });
    } catch (e) {
      return ApiErrors.failClean(e, code: 'hold_cancel_failed');
    }
  }

  Future<Response> _m1PosHoldsRestore(Request request) async {
    final scope = await _m1PosHoldScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posHoldOrder,
    );
    if (denied != null) return denied;
    final (user, branch) = scope;
    final sourceId = request.params['id'] ?? '';
    final source = await _m1PosHoldRow(sourceId, branch);
    if (source == null)
      return _json({'error': 'hold_not_found'}, statusCode: 404);
    if (source['status'] == 'cancelled')
      return _json({'error': 'hold_cancelled'}, statusCode: 409);
    final manager = await _m1CanManageHolds(user);
    if (source['owner_user_id'] != user && !manager)
      return _json({'error': 'hold_not_found'}, statusCode: 404);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (source['status'] != 'active' && source['status'] != 'expired')
      return _json({'error': 'hold_not_restorable'}, statusCode: 409);
    final expired =
        source['status'] == 'expired' || (source['expires_at'] as num) <= now;
    if (!expired)
      return _json({'error': 'active_hold_requires_lock'}, statusCode: 409);
    if (!manager)
      return _json({
        'error': 'restore_expired_requires_manager',
      }, statusCode: 403);
    try {
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final newId = '${body['globalId'] ?? ''}';
      if (newId.isEmpty || newId == sourceId)
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final duplicate = await _db
          .customSelect(
            'SELECT * FROM m1_pos_holds WHERE global_id = ?',
            variables: [Variable<String>(newId)],
          )
          .getSingleOrNull();
      if (duplicate != null) {
        final existing = duplicate.data;
        if (existing['branch_id'] != branch ||
            (existing['owner_user_id'] != user && !manager))
          return _json({'error': 'hold_id_conflict'}, statusCode: 409);
        return _json(existing);
      }
      final sourcePayload =
          jsonDecode(source['payload_json'] as String) as Map<String, dynamic>;
      final sourceItems = (sourcePayload['items'] as List)
          .cast<Map<String, dynamic>>();
      final keepOldPrice = body['keepOldPrice'] == true;
      final priceReason = '${body['priceReason'] ?? ''}'.trim();
      if (keepOldPrice &&
          (!await _db.userHasPermission(user, PermissionCodes.posPriceEdit) ||
              priceReason.isEmpty))
        return _json({
          'error': 'price_edit_permission_or_reason_required',
        }, statusCode: 403);
      if (!_m1ValidHeaderDiscount(sourcePayload['discount']))
        return _json({'error': 'validation_failed'}, statusCode: 422);
      final preservedPrices = keepOldPrice
          ? _m1PreservedPrices(sourceItems, sourceItems)
          : null;
      final repricing = await _m1RepriceItems(
        sourceItems,
        branchId: branch,
        sourceItems: sourceItems,
        preservedPrices: preservedPrices,
      );
      final discountDenied = await _m1EnforceHoldDiscounts(
        request,
        sourcePayload,
        repricing.items,
      );
      if (discountDenied != null) return discountDenied;
      final differences = repricing.differences;
      if (body['preview'] == true)
        return _json({
          'preview': true,
          'differences': differences,
          'sourceGlobalId': sourceId,
        });
      if (differences.any((change) => change['unavailable'] == true))
        return _json({'error': 'hold_product_unavailable'}, statusCode: 409);
      if (differences.isNotEmpty &&
          (body['acceptRepricing'] != true ||
              !_m1RepricingMatches(body['expectedDifferences'], differences)))
        return _json({
          'error': body['acceptRepricing'] == true
              ? 'repricing_changed'
              : 'repricing_confirmation_required',
          'differences': differences,
        }, statusCode: 409);
      final created = jsonEncode({
        ...sourcePayload,
        'items': repricing.items,
        if (keepOldPrice) 'priceEditReason': priceReason,
      });
      final restoration = await _db.transaction(() async {
        final inserted = await _db.customUpdate(
          'INSERT INTO m1_pos_holds(global_id, branch_id, owner_user_id, payload_json, status, created_at, expires_at, version, origin_hold_id, updated_at) VALUES(?, ?, ?, ?, \'active\', ?, ?, 1, ?, ?) ON CONFLICT(global_id) DO NOTHING',
          variables: [
            Variable<String>(newId),
            Variable<int>(branch),
            Variable<int>(user),
            Variable<String>(created),
            Variable<int>(now),
            Variable<int>(now + const Duration(hours: 24).inMilliseconds),
            Variable<int>((source['id'] as num).toInt()),
            Variable<int>(now),
          ],
        );
        final row = await _db
            .customSelect(
              'SELECT * FROM m1_pos_holds WHERE global_id = ?',
              variables: [Variable<String>(newId)],
            )
            .getSingleOrNull();
        if (inserted == 1 && row != null) {
          await _m1PosHoldAudit(
            sourceId,
            branch,
            user,
            'restored',
            'newHold=$newId',
          );
          if (expired && source['status'] == 'active') {
            final archived = await _db.customUpdate(
              'UPDATE m1_pos_holds SET status = \'expired\', updated_at = ? WHERE global_id = ? AND branch_id = ? AND status = \'active\' AND expires_at <= ?',
              variables: [
                Variable<int>(now),
                Variable<String>(sourceId),
                Variable<int>(branch),
                Variable<int>(now),
              ],
            );
            if (archived == 1)
              await _m1PosHoldAudit(
                sourceId,
                branch,
                user,
                'archived',
                'expired',
              );
          }
        }
        return (inserted: inserted, row: row);
      });
      final restoredRow = restoration.row;
      if (restoredRow == null ||
          restoredRow.data['branch_id'] != branch ||
          (restoredRow.data['owner_user_id'] != user && !manager))
        return _json({'error': 'hold_id_conflict'}, statusCode: 409);
      return _json(
        restoredRow.data,
        statusCode: restoration.inserted == 1 ? 201 : 200,
      );
    } catch (e) {
      return ApiErrors.failClean(e, code: 'hold_restore_failed');
    }
  }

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
      final oldPrice = (source['unitPrice'] as num).toDouble();
      final oldTaxRate = (source['taxRate'] as num?)?.toDouble();
      final oldStock = (source['currentServerStock'] as num?)?.toDouble();
      final oldDiscount = (source['discount'] as num?)?.toDouble() ?? 0;
      final newDiscount = (holdItem['discount'] as num?)?.toDouble() ?? 0;
      final priceChanged = oldPrice != product.salePrice;
      final taxChanged = oldTaxRate != null && oldTaxRate != product.taxRate;
      final stockChanged = oldStock != null && oldStock != product.currentStock;
      final discountChanged = oldDiscount != newDiscount;
      if (priceChanged || taxChanged || stockChanged || discountChanged)
        differences.add({
          'productId': productId,
          'oldPrice': oldPrice,
          'newPrice': product.salePrice,
          'oldTaxRate': oldTaxRate,
          'newTaxRate': product.taxRate,
          'oldStock': oldStock,
          'newStock': product.currentStock,
          if (discountChanged) 'oldDiscount': oldDiscount,
          if (discountChanged) 'newDiscount': newDiscount,
          'unavailable': false,
        });
      repricedItems.add({
        ...holdItem,
        'unitPrice': preservedPrices?[productId] ?? product.salePrice,
        'discount': newDiscount,
        'currentServerPrice': product.salePrice,
        'taxRate': product.taxRate,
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
