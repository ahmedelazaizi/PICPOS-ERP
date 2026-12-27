// CON-U (2): the legacy `/api/shifts/close` route enforces the SAME critical
// shift-variance rule as `/api/m1/pos/shifts/close` (one policy:
// `m1_shift_variance_policy.dart`). Above the critical limit a manager approval
// proof is mandatory (refused with `variance_approval_required`, the code the
// phone route answers with); with a valid proof the close succeeds; under the
// limit it needs nothing; a system administrator (role bypass) closes as before.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';

import '../scenarios/scenario_world.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late ScenarioWorld w;
  const adminId = 1;

  setUp(() async {
    ApiSessionToken.deriveKey('con-u-seed');
    ApprovalProofStore.resetForTesting();
    // openShift:false — each test opens its own shift with a known opening cash.
    w = await ScenarioWorld.create(openShift: false);
    await w.grant(PermissionCodes.posShiftClose);
    // Critical limit index 1 = 100 (same scale the phone route tests use).
    await w.db.setSetting('pos_shift_critical_threshold', '1');
  });

  tearDown(() async {
    ApiSessionToken.clearKey();
    await w.dispose();
  });

  Future<Response> close(
    int shiftId,
    double actual, {
    int? as,
    String? proof,
  }) =>
      ApiDataHandler(w.db, {}).postCloseShift(Request(
        'POST',
        Uri.parse('http://localhost/api/shifts/close'),
        body: jsonEncode({
          'shiftId': shiftId,
          'userId': as ?? w.userId,
          'actualCash': actual,
        }),
        headers: {
          'content-type': 'application/json',
          if (proof != null) ApprovalGate.headerName: proof,
        },
        context: {ApiUserCtx.userIdKey: as ?? w.userId},
      ));

  Future<String> status(int shiftId) async => (await (w.db.select(w.db.shifts)
            ..where((s) => s.id.equals(shiftId)))
          .getSingle())
      .status;

  String mintProof({String scope = 'shift_variance'}) => ApprovalProof.mint(
        permission: 'approve_high_value_return',
        requesterId: w.userId,
        approverId: adminId,
        scope: scope,
      )!;

  test('variance above the critical limit without approval is refused',
      () async {
    await giveTill(w.db, w.userId);
    final id = await w.db.openShift(w.userId, 1000);
    final r = await close(id, 700); // variance -300 > 100
    expect(r.statusCode, 422);
    final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
    expect(body['error'], 'variance_approval_required');
    expect(body['criticalLimit'], 100);
    expect(body['variance'], 300);
    expect(await status(id), 'open', reason: 'a refused close must not close');
  });

  test('a proof of the wrong scope is refused with the same code as the phone route',
      () async {
    await giveTill(w.db, w.userId);
    final id = await w.db.openShift(w.userId, 1000);
    final r = await close(id, 700, proof: mintProof(scope: 'returns'));
    expect(r.statusCode, 422);
    final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
    expect(body['error'], 'variance_approval_required');
    expect(body['code'], ApprovalCode.mismatch);
    expect(await status(id), 'open');
  });

  test('variance above the limit with a valid manager approval closes',
      () async {
    await giveTill(w.db, w.userId);
    final id = await w.db.openShift(w.userId, 1000);
    final r = await close(id, 700, proof: mintProof());
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(await status(id), 'closed');
  });

  test('variance under the limit needs no approval', () async {
    await giveTill(w.db, w.userId);
    final id = await w.db.openShift(w.userId, 1000);
    final r = await close(id, 950); // variance -50 <= 100
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(await status(id), 'closed');
  });

  test('system administrator (role bypass) closes above the limit as before',
      () async {
    await giveTill(w.db, adminId);
    final id = await w.db.openShift(adminId, 1000);
    final r = await close(id, 700, as: adminId);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(await status(id), 'closed');
  });
}
