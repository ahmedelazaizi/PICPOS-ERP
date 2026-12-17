part of '../api_data_handler.dart';

extension ApiDataShiftRecovery on ApiDataHandler {
  Future<Response?> _requireCountedShiftRecovery(
    Request request,
    int shiftId,
  ) async {
    final shift = await (db.select(
      db.shifts,
    )..where((s) => s.id.equals(shiftId))).getSingleOrNull();
    if (shift == null || shift.status == 'closed') return null;
    if (shift.userId == ApiUserCtx.userIdOf(request) &&
        !await db.hasM1ShiftOpening(shiftId))
      return null;
    return jsonResponse({
      'error': 'counted_force_close_required',
    }, statusCode: 403);
  }

  Future<Response> postForceCloseShift(Request request) async {
    final denied = await ApiUserCtx.requirePermission(
      request,
      db,
      PermissionCodes.posShiftForceClose,
    );
    if (denied != null) return denied;
    final body =
        jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    var shiftId = parseIntNullable(body['shiftId']);
    final globalId = body['shiftGlobalId'];
    if (globalId is String && globalId.isNotEmpty) {
      final shift = await (db.select(
        db.shifts,
      )..where((s) => s.globalId.equals(globalId))).getSingleOrNull();
      if (shift == null)
        return jsonResponse({'error': 'shift_not_found'}, statusCode: 404);
      shiftId = shift.id;
    }
    final cash = body['actualCash'];
    final reason = body['reason'];
    if (shiftId == null ||
        cash is! num ||
        !cash.isFinite ||
        cash < 0 ||
        reason is! String ||
        reason.trim().length < kForceCloseReasonMinLength) {
      return jsonResponse({
        'error': 'count_and_reason_required',
      }, statusCode: 422);
    }
    try {
      final targetShiftId = shiftId;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'postForceCloseShift',
        tables: const {
          'shifts',
          'safes',
          'safe_transactions',
          'journal_entries',
          'accounting',
        },
        body: () async {
          await db.forceCloseShift(
            targetShiftId,
            ApiUserCtx.userIdOf(request)!,
            cash.toDouble(),
            reason,
          );
          return jsonResponse({'success': true, 'shiftId': targetShiftId});
        },
      );
    } on StateError catch (error) {
      if (error.message == 'branch_scope_denied' ||
          error.message == 'permission_denied') {
        return jsonResponse({'error': error.message}, statusCode: 403);
      }
      rethrow;
    }
  }
}
