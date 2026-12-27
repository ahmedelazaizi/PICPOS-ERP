part of '../api_handler.dart';

extension ApiDataM1PosShifts on ApiHandler {
  Future<({int userId, int branchId, String deviceId})?> _m1ShiftScope(
    Request request, {
    String? permission,
  }) async {
    if (request.context['lanDeviceKind'] != LanDeviceRoutePolicy.posKind) {
      return null;
    }
    final userId = ApiUserCtx.userIdOf(request);
    final deviceId = request.context['lanDeviceId'] as String?;
    if (userId == null || deviceId == null || deviceId.isEmpty) return null;
    if (await ApiUserCtx.requirePermission(
          request,
          _db,
          PermissionCodes.posAccess,
        ) !=
        null) {
      return null;
    }
    if (permission != null &&
        await ApiUserCtx.requirePermission(request, _db, permission) != null) {
      return null;
    }
    final pairedBranch = request.context['lanDeviceBranchId'] as int?;
    final homeBranch = await _db.getUserBranchId(userId);
    final branchId = pairedBranch ?? homeBranch;
    if (branchId == null) return null;
    final access = await (_db.select(
      _db.userBranchAccess,
    )..where((a) => a.userId.equals(userId))).get();
    if (access.isNotEmpty && !access.any((a) => a.branchId == branchId)) {
      return null;
    }
    return (userId: userId, branchId: branchId, deviceId: deviceId);
  }

  String? _m1ShiftReason(String? notes) {
    if (notes == null) return null;
    for (final line in notes.split('\n')) {
      if (line.startsWith('Variance reason: ')) {
        return line.substring('Variance reason: '.length);
      }
    }
    return null;
  }

  Future<Response> _m1PosShiftCurrent(Request request) async {
    await _db.ensureM1PosShiftOperationsSchema();
    final scope = await _m1ShiftScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final shifts =
        await (_db.select(_db.shifts)
              ..where(
                (s) =>
                    s.userId.equals(scope.userId) &
                    s.branchId.equals(scope.branchId) &
                    s.status.isIn(['open', 'closing', 'needs_reconciliation']),
              )
              ..orderBy([(s) => OrderingTerm.desc(s.startTime)])
              ..limit(1))
            .get();
    final shift = shifts.isEmpty ? null : shifts.first;
    if (shift == null) {
      return _json({
        'shift': null,
        'serverTime': DateTime.now().toIso8601String(),
      });
    }
    final binding = await _openingOperation(shift.globalId ?? '');
    if (binding == null || binding['device_id'] != scope.deviceId) {
      return _json({
        'shift': null,
        'recoveryState': 'previous_device',
        'serverTime': DateTime.now().toIso8601String(),
      });
    }
    final sales = await _db.getShiftClosingAggregates(
      userId: scope.userId,
      includeAllUsers: false,
      shiftStart: shift.startTime,
      openingBalance: shift.openingBalance,
      branchId: scope.branchId,
      shiftId: shift.id,
    );
    return _json({
      'shift': {
        'globalId': shift.globalId,
        'shiftNumber': shift.id,
        'status': shift.status,
        'startTime': shift.startTime.toIso8601String(),
        'openingBalance': shift.openingBalance,
        'branchId': shift.branchId,
        'salesCount': sales.salesCount,
        'totalSales':
            sales.salesCash +
            sales.salesBank +
            sales.salesClick +
            sales.salesCredit,
      },
      'serverTime': DateTime.now().toIso8601String(),
    });
  }

  Future<Response> _m1PosShiftLookup(Request request) async {
    await _db.ensureM1PosShiftOperationsSchema();
    final scope = await _m1ShiftScope(request);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final gid = request.requestedUri.queryParameters['shiftGlobalId'];
    if (gid == null || gid.isEmpty || int.tryParse(gid) != null) {
      return _json({
        'error': 'validation_failed',
        'field': 'shiftGlobalId',
      }, statusCode: 422);
    }
    final shift = await (_db.select(
      _db.shifts,
    )..where((s) => s.globalId.equals(gid))).getSingleOrNull();
    if (shift == null)
      return _json({'error': 'shift_not_found'}, statusCode: 404);
    if (shift.branchId != scope.branchId) {
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    }
    final isOwner = shift.userId == scope.userId;
    final canViewFullReport = await _db.userHasPermission(
      scope.userId,
      PermissionCodes.reportsShifts,
    );
    if (!isOwner && !canViewFullReport) {
      return _json({'error': 'shift_not_found'}, statusCode: 404);
    }
    final opening = await _openingOperation(gid);
    if (isOwner && opening != null && opening['device_id'] != scope.deviceId) {
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    }
    final opRows = await _db
        .customSelect(
          'SELECT operation_id, operation_type, request_hash, phase, outcome '
          'FROM m1_pos_shift_operations WHERE shift_global_id = ? '
          'AND actor_user_id = ? AND branch_id = ? AND device_id = ? '
          'ORDER BY updated_at DESC LIMIT 1',
          variables: [
            Variable<String>(gid),
            Variable<int>(scope.userId),
            Variable<int>(scope.branchId),
            Variable<String>(scope.deviceId),
          ],
        )
        .get();
    final op = opRows.isEmpty ? null : opRows.single.data;
    final status = (shift.status == 'open' || shift.status == 'closed')
        ? shift.status
        : shift.status == 'closing'
        ? 'closing'
        : 'needs_reconciliation';
    final closedSnapshot = shift.status == 'closed'
        ? shift.closingSnapshot
        : null;
    final sales = await _db.getShiftClosingAggregates(
      userId: scope.userId,
      includeAllUsers: false,
      shiftStart: shift.startTime,
      openingBalance: shift.openingBalance,
      branchId: scope.branchId,
      shiftId: shift.id,
    );
    return _json({
      'shift': {
        'globalId': gid,
        'shiftNumber': shift.id,
        'status': status,
        'startTime': shift.startTime.toIso8601String(),
        'endTime': shift.endTime?.toIso8601String(),
        'openingBalance': shift.openingBalance,
        // Blind count: expected and variance are withheld until submitted.
        'expectedCash': shift.status == 'closed' ? shift.expectedCash : null,
        'actualCash': shift.status == 'closed' ? shift.actualCash : null,
        'variance': shift.status == 'closed' ? shift.variance : null,
        'closingSnapshot': closedSnapshot,
        'notes': shift.status == 'closed' ? shift.notes : null,
        'reason': shift.status == 'closed' ? _m1ShiftReason(shift.notes) : null,
        'salesCount': shift.status == 'closed'
            ? ShiftClosingSnapshot.tryDecode(
                    shift.closingSnapshot,
                  )?.invoiceCount ??
                  sales.salesCount
            : sales.salesCount,
        'totalSales': shift.status == 'closed'
            ? ShiftClosingSnapshot.tryDecode(
                    shift.closingSnapshot,
                  )?.totalSales ??
                  (sales.salesCash +
                      sales.salesBank +
                      sales.salesClick +
                      sales.salesCredit)
            : sales.salesCash +
                  sales.salesBank +
                  sales.salesClick +
                  sales.salesCredit,
      },
      'operation': op == null
          ? null
          : {
              'operationId': op['operation_id'],
              'type': op['operation_type'],
              'requestHash': op['request_hash'],
              'phase': op['phase'],
              'outcome': op['outcome'],
            },
      'serverTime': DateTime.now().toIso8601String(),
    });
  }

  Future<Response> _m1PosShiftOpen(Request request) async {
    await _db.ensureM1PosShiftOperationsSchema();
    final scope = await _m1ShiftScope(
      request,
      permission: PermissionCodes.posShiftOpen,
    );
    if (scope == null)
      return _json({'error': 'permission_denied'}, statusCode: 403);
    final key = request.headers['x-idempotency-key'];
    if (key == null || key.trim().isEmpty || key.length > 128) {
      return _json({
        'error': 'validation_failed',
        'field': 'x-idempotency-key',
      }, statusCode: 422);
    }
    final body = await _m1ShiftReadBody(request);
    if (body == null)
      return _json({'error': 'validation_failed'}, statusCode: 422);
    final gid = body['globalId'];
    final opening = _finiteNumber(body['openingBalance']);
    if (gid is! String ||
        gid.isEmpty ||
        gid.length > 128 ||
        opening == null ||
        opening < 0) {
      return _json({
        'error': 'validation_failed',
        'field': 'openingBalance',
      }, statusCode: 422);
    }
    final payload = <String, dynamic>{
      'v': 1,
      'type': 'open',
      'shiftGlobalId': gid,
      'openingBalance': opening,
      'actorUserId': scope.userId,
      'branchId': scope.branchId,
      'deviceId': scope.deviceId,
    };
    final hash = _shiftRequestHash(payload);
    final attemptToken = UuidV7.generate();
    final now = DateTime.now().millisecondsSinceEpoch;
    late Response response;
    try {
      await _db.transaction(() async {
        final prior = await _shiftOperation(scope, 'open', key);
        if (prior != null) {
          if (prior['request_hash'] != hash) {
            response = _json({
              'error': 'idempotency_conflict',
            }, statusCode: 409);
          } else if (prior['response_json'] != null) {
            response = _m1StoredShiftResponse(prior['response_json'] as String);
          } else {
            response = _json({
              'error': 'shift_state_conflict',
              'operationId': key,
            }, statusCode: 409);
          }
          return;
        }
        final denial = await hostShiftDrawerDenial(_db, scope.userId);
        if (denial != null) {
          response = _json(denial, statusCode: 422);
          return;
        }
        await _insertShiftOperation(
          scope,
          key,
          'open',
          gid,
          hash,
          attemptToken,
          'opening',
          'in_progress',
          now,
        );
        final raced = await _shiftOperation(scope, 'open', key);
        if (raced != null && raced['request_hash'] != hash) {
          response = _json({'error': 'idempotency_conflict'}, statusCode: 409);
          return;
        }
        if (raced != null && raced['execution_token'] != attemptToken) {
          response = raced['response_json'] == null
              ? _json({
                  'error': 'shift_state_conflict',
                  'operationId': key,
                }, statusCode: 409)
              : _m1StoredShiftResponse(raced['response_json'] as String);
          return;
        }
        if (raced != null && raced['response_json'] != null) {
          response = _m1StoredShiftResponse(raced['response_json'] as String);
          return;
        }
        final current =
            await (_db.select(_db.shifts)
                  ..where(
                    (s) =>
                        s.userId.equals(scope.userId) &
                        s.branchId.equals(scope.branchId) &
                        s.status.isIn(['open', 'closing', 'needs_reconciliation']),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (current != null) {
          response = _json({
            'error': 'shift_already_open',
            'shiftGlobalId': current.globalId,
          }, statusCode: 409);
          response = await _finishShiftOperation(
            scope,
            key,
            'open',
            'complete',
            'failed',
            response,
            attemptToken,
            now,
          );
          return;
        }
        await _db.customStatement(
          'INSERT INTO m1_pos_shift_open_claims(actor_user_id, branch_id, shift_global_id, terminal_id, device_id, claimed_at) '
          'VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(actor_user_id, branch_id) DO NOTHING',
          [
            scope.userId,
            scope.branchId,
            gid,
            scope.deviceId,
            scope.deviceId,
            now,
          ],
        );
        final claim = await _db
            .customSelect(
              'SELECT shift_global_id, device_id FROM m1_pos_shift_open_claims WHERE actor_user_id = ? AND branch_id = ?',
              variables: [
                Variable<int>(scope.userId),
                Variable<int>(scope.branchId),
              ],
            )
            .getSingle();
        if (claim.data['shift_global_id'] != gid ||
            claim.data['device_id'] != scope.deviceId) {
          response = _json({'error': 'shift_already_open'}, statusCode: 409);
          response = await _finishShiftOperation(
            scope,
            key,
            'open',
            'complete',
            'failed',
            response,
            attemptToken,
            now,
          );
          return;
        }
        try {
          await _db.transaction(() async {
          await _db.openShift(
            scope.userId,
            opening,
            branchId: scope.branchId,
            globalId: gid,
          );
          final opened = await (_db.select(
            _db.shifts,
          )..where((s) => s.globalId.equals(gid))).getSingle();
          await _finishShiftOperation(
            scope,
            key,
            'open',
            'complete',
            'committed',
            _json({
              'operationId': key,
              'shiftGlobalId': gid,
              'shiftNumber': opened.id,
              'status': 'open',
              'duplicate': false,
              'shift': {
                'globalId': gid,
                'shiftNumber': opened.id,
                'status': 'open',
                'startTime': opened.startTime.toIso8601String(),
                'openingBalance': opening,
                'branchId': scope.branchId,
              },
            }, statusCode: 201),
            attemptToken,
            now,
          );
          final stored = await _shiftOperation(scope, 'open', key);
          response = _m1StoredShiftResponse(stored!['response_json'] as String);
          });
        } catch (_) {
          await _db.customStatement(
            'DELETE FROM m1_pos_shift_open_claims WHERE actor_user_id = ? AND branch_id = ? AND shift_global_id = ?',
            [scope.userId, scope.branchId, gid],
          );
          response = _json({'error': 'shift_open_failed'}, statusCode: 500);
          response = await _finishShiftOperation(
            scope,
            key,
            'open',
            'complete',
            'failed',
            response,
            attemptToken,
            now,
          );
        }
      });
      return response;
    } catch (e, st) {
      return ApiErrors.failClean(e, st: st, code: 'shift_open_failed');
    }
  }

  Future<Response> _m1PosShiftClose(Request request) async {
    await _db.ensureM1PosShiftOperationsSchema();
    final scope = await _m1ShiftScope(
      request,
      permission: PermissionCodes.posShiftClose,
    );
    if (scope == null)
      return _json({'error': 'permission_denied'}, statusCode: 403);
    final key = request.headers['x-idempotency-key'];
    if (key == null || key.trim().isEmpty || key.length > 128) {
      return _json({
        'error': 'validation_failed',
        'field': 'x-idempotency-key',
      }, statusCode: 422);
    }
    final body = await _m1ShiftReadBody(request);
    if (body == null)
      return _json({'error': 'validation_failed'}, statusCode: 422);
    final gid = body['shiftGlobalId'];
    final actual = _finiteNumber(body['actualCash']);
    if (gid is! String ||
        gid.isEmpty ||
        int.tryParse(gid) != null ||
        actual == null ||
        actual < 0) {
      return _json({
        'error': 'validation_failed',
        'field': 'actualCash',
      }, statusCode: 422);
    }
    final reason = body['reason'] is String
        ? (body['reason'] as String).trim()
        : '';
    final limits = await m1ShiftVarianceLimits(_db);
    final proof = body['approvalProof'] is String
        ? body['approvalProof'] as String
        : request.headers['x-approval-proof'];
    final shift =
        await (_db.select(_db.shifts)..where(
              (s) =>
                  s.globalId.equals(gid) &
                  s.userId.equals(scope.userId) &
                  s.branchId.equals(scope.branchId),
            ))
            .getSingleOrNull();
    if (shift == null)
      return _json({'error': 'shift_not_found'}, statusCode: 404);
    final opening = await _openingOperation(gid);
    if (opening == null || opening['device_id'] != scope.deviceId) {
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    }
    final aggregate = await _db.getShiftClosingAggregates(
      userId: scope.userId,
      includeAllUsers: false,
      shiftStart: shift.startTime,
      openingBalance: shift.openingBalance,
      branchId: scope.branchId,
      shiftId: shift.id,
    );
    final expected = await _m1ShiftExpectedCash(shift);
    final variance = actual - expected;
    // Defect 376: refused before any operation row or status change, so the
    // shift stays open and the manager's force close remains the way out.
    // (The DAO enforces the same rule for any other caller.)
    if (shift.status != 'closed' &&
        ShiftExpectedNegativeException.violates(expected)) {
      return _json({
        'error': kShiftExpectedNegativeCode,
        'message': ShiftExpectedNegativeException.userMessage,
        'expectedCash': expected,
      }, statusCode: 409);
    }
    final canonical = <String, dynamic>{
      'v': 1,
      'type': 'close',
      'shiftGlobalId': gid,
      'actualCash': actual,
      'notes': body['notes'] is String ? body['notes'] : null,
      'reason': reason.isEmpty ? null : reason,
      'approvalProof': ?proof,
      'closingMethod': body['closingMethod'] == 'quick' ? 'quick' : 'normal',
      'actorUserId': scope.userId,
      'branchId': scope.branchId,
      'deviceId': scope.deviceId,
    };
    final hash = _shiftRequestHash(canonical);
    final attemptToken = UuidV7.generate();
    final prior = await _shiftOperation(scope, 'close', key);
    if (prior != null && prior['request_hash'] != hash) {
      return _json({'error': 'idempotency_conflict'}, statusCode: 409);
    }
    if (prior != null && prior['response_json'] != null) {
      return _m1StoredShiftResponse(prior['response_json'] as String);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (prior != null && prior['outcome'] == 'in_progress') {
      final lastUpdate = (prior['updated_at'] as num).toInt();
      if (now - lastUpdate < const Duration(seconds: 30).inMilliseconds) {
        return _json({
          'error': 'shift_close_in_progress',
          'operationId': key,
        }, statusCode: 409);
      }
      await _db.customStatement(
        "UPDATE m1_pos_shift_operations SET execution_token = ?, updated_at = ? WHERE device_id = ? AND actor_user_id = ? AND operation_type = ? AND operation_id = ? AND COALESCE(execution_token, '') = COALESCE(?, '') AND updated_at = ? AND outcome = ?",
        [
          attemptToken,
          now,
          scope.deviceId,
          scope.userId,
          'close',
          key,
          prior['execution_token'],
          lastUpdate,
          'in_progress',
        ],
      );
    } else if (prior != null && prior['outcome'] == 'needs_reconciliation') {
      await _db.customStatement(
        "UPDATE m1_pos_shift_operations SET execution_token = ?, phase = ?, outcome = ?, updated_at = ? WHERE device_id = ? AND actor_user_id = ? AND operation_type = ? AND operation_id = ? AND COALESCE(execution_token, '') = COALESCE(?, '') AND outcome = ?",
        [
          attemptToken,
          'closing',
          'in_progress',
          now,
          scope.deviceId,
          scope.userId,
          'close',
          key,
          prior['execution_token'],
          'needs_reconciliation',
        ],
      );
    }
    if (shift.status == 'closed' && prior == null) {
      return _json({'error': 'shift_already_closed'}, statusCode: 409);
    }
    final competing = await _db
        .customSelect(
          "SELECT operation_id, outcome FROM m1_pos_shift_operations WHERE shift_global_id = ? AND operation_type = 'close' AND outcome = 'committed' LIMIT 1",
          variables: [Variable<String>(gid)],
        )
        .getSingleOrNull();
    if (competing != null && competing.data['operation_id'] != key) {
      return _json({'error': 'shift_already_closed'}, statusCode: 409);
    }
    // M1 submits cash only: bank/click actual counts are not available.
    String? approver;
    if (shift.status != 'closed') {
      if (limits.reasonLimit != null &&
          variance.abs() > limits.reasonLimit! &&
          reason.isEmpty) {
        return _json({
          'error': 'variance_reason_required',
          'field': 'reason',
          'threshold': limits.reasonLimit,
          'variance': variance.abs(),
        }, statusCode: 422);
      }
      if (limits.criticalLimit != null &&
          variance.abs() > limits.criticalLimit!) {
        final approval = await m1ShiftVarianceApproval(
          request,
          _db,
          scope.userId,
          proof,
        );
        if (approval.error != null) {
          return _json({
            'error': 'variance_approval_required',
            'code': approval.error,
            'criticalLimit': limits.criticalLimit,
            'variance': variance.abs(),
          }, statusCode: 422);
        }
        approver = approval.approver;
      }
    }
    final user = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(scope.userId))).getSingle();
    final companyName = await _db.getSettingValue('company_name');
    if (prior == null) {
      await _insertShiftOperation(
        scope,
        key,
        'close',
        gid,
        hash,
        attemptToken,
        'closing',
        'in_progress',
        now,
      );
    }
    final ownedOperation = await _shiftOperation(scope, 'close', key);
    if (ownedOperation == null ||
        ownedOperation['execution_token'] != attemptToken) {
      return _json({
        'error': 'shift_close_in_progress',
        'operationId': key,
      }, statusCode: 409);
    }
    // The claim row serializes close requests across connections and permits
    // recovery only by the exact operation that owns the interrupted close.
    await _db.customStatement(
      'UPDATE m1_pos_shift_open_claims SET closing_operation_id = ? WHERE actor_user_id = ? AND branch_id = ? AND shift_global_id = ? AND device_id = ? AND (closing_operation_id IS NULL OR closing_operation_id = ?)',
      [key, scope.userId, scope.branchId, gid, scope.deviceId, key],
    );
    final closeClaim = await _db
        .customSelect(
          'SELECT closing_operation_id FROM m1_pos_shift_open_claims WHERE actor_user_id = ? AND branch_id = ? AND shift_global_id = ?',
          variables: [
            Variable<int>(scope.userId),
            Variable<int>(scope.branchId),
            Variable<String>(gid),
          ],
        )
        .getSingleOrNull();
    // A committed DAO close releases its claim even if the HTTP journal was interrupted.
    if (shift.status != 'closed' &&
        (closeClaim == null || closeClaim.data['closing_operation_id'] != key)) {
      final conflict = _json({
        'error': 'shift_state_conflict',
      }, statusCode: 409);
      return await _finishShiftOperation(
        scope,
        key,
        'close',
        'complete',
        'failed',
        conflict,
        attemptToken,
        now,
      );
    }
    if (shift.status == 'closed') {
      final recoveredResponse = _json({
        'operationId': key,
        'shiftGlobalId': gid,
        'shiftNumber': shift.id,
        'status': 'closed',
        'duplicate': false,
        'expectedCash': shift.expectedCash,
        'actualCash': shift.actualCash,
        'variance': shift.variance,
        'notes': shift.notes,
        'closingSnapshot': shift.closingSnapshot,
      });
      final storedResponse = await _finishShiftOperation(
        scope,
        key,
        'close',
        'complete',
        'committed',
        recoveredResponse,
        attemptToken,
        now,
      );
      await _db.customStatement(
        'DELETE FROM m1_pos_shift_open_claims WHERE actor_user_id = ? AND branch_id = ? AND shift_global_id = ?',
        [scope.userId, scope.branchId, gid],
      );
      return storedResponse;
    }
    // Conditional transition provides a durable single-close claim. A retry
    // may resume only the same journal operation in closing/reconciliation.
    if (shift.status == 'open' || shift.status == 'needs_reconciliation') {
      await _db.customStatement(
        "UPDATE shifts SET status = 'closing' WHERE global_id = ? AND user_id = ? AND branch_id = ? AND status IN ('open','needs_reconciliation')",
        [gid, scope.userId, scope.branchId],
      );
    } else if (shift.status != 'closing' || prior == null) {
      return _json({'error': 'shift_state_conflict'}, statusCode: 409);
    }
    final notes = [
      if (body['notes'] is String &&
          (body['notes'] as String).trim().isNotEmpty)
        (body['notes'] as String).trim(),
      if (reason.isNotEmpty) 'Variance reason: $reason',
      ?shiftVarianceApprovalNote(approver),
    ].join('\n');
    final requestedMethod = body['closingMethod'] == 'quick'
        ? 'quick'
        : 'normal';
    try {
      await m1LogShiftVarianceApproval(_db, user, shift.id, approver, variance);
      final closeResult = await _db.closeShiftWithAudit(
        shift.id,
        actual,
        notes: notes.isEmpty ? null : notes,
        closingMethod: requestedMethod,
        settlementAttribution: shiftSettlementAttribution(user, approver),
        closingSnapshot: null,
        closingSnapshotBuilder: (daoExpected, daoVariance, closedAt) {
          final aggregateAtClose = aggregate;
          return ShiftClosingSnapshot(
            invoiceCount: aggregateAtClose.salesCount,
            totalSales:
                aggregateAtClose.salesCash +
                aggregateAtClose.salesBank +
                aggregateAtClose.salesClick +
                aggregateAtClose.salesCredit,
            systemCash: daoExpected,
            systemCard: aggregateAtClose.systemBank,
            systemClick: aggregateAtClose.systemClick,
            actualCash: actual,
            actualCard: 0,
            actualClick: 0,
            cashVariance: daoVariance,
            cardVariance: 0,
            clickVariance: 0,
            totalVariance: daoVariance,
            totalExpenses:
                aggregateAtClose.expensesCash +
                aggregateAtClose.expensesBank +
                aggregateAtClose.expensesClick,
            cashRefunds: aggregateAtClose.returnsCash,
            cashIncome: aggregateAtClose.receiptCash,
            creditSales: aggregateAtClose.salesCredit,
            creditSalesCount: aggregateAtClose.salesCreditCount,
            openingBalance: shift.openingBalance,
            employeeName: user.displayName,
            companyName: companyName,
            closedAt: closedAt,
          ).encode();
        },
        onPhase: (phase) async {
          await _updateShiftPhase(
            scope,
            key,
            attemptToken,
            phase,
            'in_progress',
          );
          if (debugM1PosShiftFailPhase == phase) {
            debugM1PosShiftFailPhase = null;
            throw StateError('injected_shift_close_failure:$phase');
          }
        },
      );
      if (debugM1PosShiftFailPhase == 'after_close_dao') {
        debugM1PosShiftFailPhase = null;
        throw StateError('injected_shift_close_failure:after_close_dao');
      }
      final closed = await (_db.select(
        _db.shifts,
      )..where((s) => s.id.equals(shift.id))).getSingle();
      final response = _json({
        'operationId': key,
        'shiftGlobalId': gid,
        'shiftNumber': shift.id,
        'status': 'closed',
        'duplicate': prior != null,
        'expectedCash': closed.expectedCash,
        'actualCash': closed.actualCash,
        'variance': closed.variance,
        'reason': reason.isEmpty ? null : reason,
        'notes': closed.notes,
        'closingSnapshot': closed.closingSnapshot,
        'cashNotDeliveredAmount': ?closeResult.cashNotDeliveredAmount,
        'cashNotDeliveredReason': ?closeResult.cashNotDeliveredReason,
      });
      final storedResponse = await _finishShiftOperation(
        scope,
        key,
        'close',
        'complete',
        'committed',
        response,
        attemptToken,
        DateTime.now().millisecondsSinceEpoch,
      );
      await _db.customStatement(
        'DELETE FROM m1_pos_shift_open_claims WHERE actor_user_id = ? AND branch_id = ? AND shift_global_id = ?',
        [scope.userId, scope.branchId, gid],
      );
      return storedResponse;
    } catch (_) {
      await _db.customStatement(
        "UPDATE shifts SET status = 'needs_reconciliation' WHERE id = ? AND status <> 'closed'",
        [shift.id],
      );
      await _updateShiftPhase(
        scope,
        key,
        attemptToken,
        'needs_reconciliation',
        'needs_reconciliation',
      );
      return _json({
        'error': 'shift_needs_reconciliation',
        'shiftGlobalId': gid,
        'operationId': key,
      }, statusCode: 503);
    }
  }
}
