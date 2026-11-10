part of '../api_handler.dart';

/// Operation-journal / scope helpers of the M1 POS shift routes, split out of
/// api_data_m1_pos_shifts.dart (file-size ratchet). Bodies moved verbatim.
extension ApiDataM1PosShiftSupport on ApiHandler {
  Future<double> _m1ShiftExpectedCash(Shift shift) async {
    final now = DateTime.now();
    final cashSafes = await (_db.select(
      _db.safes,
    )..where((s) => s.safeType.equals('cash'))).get();
    final cashIds = cashSafes.map((s) => s.id).toSet();
    final ownTransactions =
        await (_db.select(_db.safeTransactions)..where(
              (t) =>
                  t.userId.equals(shift.userId) &
                  t.createdAt.isBetween(
                    Variable(shift.startTime),
                    Variable(now),
                  ),
            ))
            .get();
    var drawerIds = ownTransactions
        .map((t) => t.safeId)
        .where(cashIds.contains)
        .toSet();
    if (drawerIds.isEmpty) {
      drawerIds = {
        for (final safe in cashSafes)
          if (shift.branchId == null || safe.branchId == shift.branchId)
            safe.id,
      };
    }
    if (drawerIds.isEmpty) return shift.openingBalance;
    final drawerTransactions =
        await (_db.select(_db.safeTransactions)..where(
              (t) =>
                  t.safeId.isIn(drawerIds) &
                  t.createdAt.isBetween(
                    Variable(shift.startTime),
                    Variable(now),
                  ),
            ))
            .get();
    var receipts = 0.0;
    var payments = 0.0;
    for (final tx in drawerTransactions) {
      if (tx.category == 'shift_variance') continue;
      if (tx.transactionType == 'receipt') receipts += tx.amount;
      if (tx.transactionType == 'payment') payments += tx.amount;
    }
    return shift.openingBalance + receipts - payments;
  }

  Future<Response?> _m1PosSaleShiftGate(
    Request request,
    Map<String, dynamic> body, {
    required int actorUserId,
    required int branchId,
  }) async {
    final gid = body['shiftGlobalId'];
    if (gid == null)
      return null; // compatibility until the mobile outbox phase.
    if (gid is! String || gid.isEmpty || int.tryParse(gid) != null) {
      return _json({
        'error': 'validation_failed',
        'field': 'shiftGlobalId',
      }, statusCode: 422);
    }
    final shift =
        await (_db.select(_db.shifts)..where(
              (s) =>
                  s.globalId.equals(gid) &
                  s.userId.equals(actorUserId) &
                  s.branchId.equals(branchId),
            ))
            .getSingleOrNull();
    if (shift == null)
      return _json({'error': 'shift_not_found'}, statusCode: 404);
    if (shift.status != 'open') {
      return _json({
        'error': 'shift_closed_manual_reconciliation',
        'shiftGlobalId': gid,
      }, statusCode: 409);
    }
    return null;
  }

  Response _m1StoredShiftResponse(String raw) {
    final payload = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final status = payload.remove('_httpStatus');
    return _json(payload, statusCode: status is int ? status : 200);
  }

  Future<Map<String, dynamic>?> _m1ShiftReadBody(Request request) async {
    try {
      final decoded = jsonDecode(await request.readAsString());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  double? _finiteNumber(Object? value) {
    final parsed = double.tryParse('$value');
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  String _shiftRequestHash(Map<String, dynamic> canonical) =>
      sha256.convert(utf8.encode(jsonEncode(canonical))).toString();

  Future<Map<String, dynamic>?> _shiftOperation(
    ({int userId, int branchId, String deviceId}) scope,
    String type,
    String key,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM m1_pos_shift_operations WHERE device_id = ? AND actor_user_id = ? AND operation_type = ? AND operation_id = ? LIMIT 1',
          variables: [
            Variable<String>(scope.deviceId),
            Variable<int>(scope.userId),
            Variable<String>(type),
            Variable<String>(key),
          ],
        )
        .get();
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.single.data);
  }

  Future<Map<String, dynamic>?> _openingOperation(String gid) async {
    final rows = await _db
        .customSelect(
          "SELECT * FROM m1_pos_shift_operations WHERE shift_global_id = ? AND operation_type = 'open' AND outcome = 'committed' ORDER BY updated_at DESC LIMIT 1",
          variables: [Variable<String>(gid)],
        )
        .get();
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.single.data);
  }

  Future<void> _insertShiftOperation(
    ({int userId, int branchId, String deviceId}) scope,
    String key,
    String type,
    String gid,
    String hash,
    String executionToken,
    String phase,
    String outcome,
    int now,
  ) async {
    await _db.customStatement(
      'INSERT INTO m1_pos_shift_operations(operation_id, operation_type, actor_user_id, branch_id, terminal_id, device_id, shift_global_id, request_hash, execution_token, phase, outcome, created_at, updated_at) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(device_id, actor_user_id, operation_type, operation_id) DO NOTHING',
      [
        key,
        type,
        scope.userId,
        scope.branchId,
        scope.deviceId,
        scope.deviceId,
        gid,
        hash,
        executionToken,
        phase,
        outcome,
        now,
        now,
      ],
    );
  }

  Future<void> _updateShiftPhase(
    ({int userId, int branchId, String deviceId}) scope,
    String key,
    String executionToken,
    String phase,
    String outcome,
  ) async {
    await _db.customStatement(
      'UPDATE m1_pos_shift_operations SET phase = ?, outcome = ?, updated_at = ? WHERE device_id = ? AND actor_user_id = ? AND operation_type = \'close\' AND operation_id = ? AND execution_token = ?',
      [
        phase,
        outcome,
        DateTime.now().millisecondsSinceEpoch,
        scope.deviceId,
        scope.userId,
        key,
        executionToken,
      ],
    );
  }

  Future<Response> _finishShiftOperation(
    ({int userId, int branchId, String deviceId}) scope,
    String key,
    String type,
    String phase,
    String outcome,
    Response response,
    String executionToken,
    int now,
  ) async {
    final text = await response.readAsString();
    final map = Map<String, dynamic>.from(jsonDecode(text) as Map)
      ..['_httpStatus'] = response.statusCode;
    await _db.customStatement(
      'UPDATE m1_pos_shift_operations SET phase = ?, outcome = ?, response_json = ?, updated_at = ?, completed_at = ? WHERE device_id = ? AND actor_user_id = ? AND operation_type = ? AND operation_id = ? AND execution_token = ?',
      [
        phase,
        outcome,
        jsonEncode(map),
        now,
        now,
        scope.deviceId,
        scope.userId,
        type,
        key,
        executionToken,
      ],
    );
    return Response(response.statusCode, body: text, headers: response.headers);
  }
}
