import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../../domain/models/quick_sale_policy.dart';
import '../../presentation/pos/providers/pos_closing_variance_notes.dart';
import 'approval_proof.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// Desktop pills persist zero-based indices, not monetary amounts. The legacy
/// API key was an amount and is consulted only when the new key is absent.
Future<({double? reasonLimit, double? criticalLimit})> m1ShiftVarianceLimits(
  AppDatabase db,
) async {
  final reasonRaw = await db.getSettingValue('pos_shift_diff_threshold');
  final criticalRaw = await db.getSettingValue('pos_shift_critical_threshold');
  final values = QuickSalePolicyValues({
    'pos_shift_diff_threshold': ?reasonRaw,
    'pos_shift_critical_threshold': ?criticalRaw,
  });
  var reasonLimit = quickSaleShiftDiffLimit(values);
  if (reasonRaw == null) {
    final legacy = await db.getSettingValue('pos_shift_variance_threshold');
    if (legacy != null) {
      final amount = double.tryParse(legacy);
      reasonLimit = amount != null && amount.isFinite && amount >= 0
          ? amount
          : null;
    }
  }
  return (
    reasonLimit: reasonLimit,
    criticalLimit: quickSaleShiftCriticalLimit(values),
  );
}

/// Explicit approval is required even when the closer holds this permission.
/// Validate scope before the shared gate consumes a single-operation proof.
Future<({String? approver, String? error})> m1ShiftVarianceApproval(
  Request request,
  AppDatabase db,
  int closerId,
  String? proof,
) async {
  if (proof == null || proof.isEmpty) {
    return (approver: null, error: 'variance_approval_required');
  }
  final claims = ApprovalProof.parse(proof);
  if (claims == null) return (approver: null, error: ApprovalCode.invalid);
  if (claims.scope != 'shift_variance') {
    return (approver: null, error: ApprovalCode.mismatch);
  }
  if (!await ApprovalGate.approverStillValid(db, claims)) {
    return (approver: null, error: ApprovalCode.approverInvalid);
  }
  final decision = await ApprovalGate.authorise(
    request.change(
      headers: {...request.headers, ApprovalGate.headerName: proof},
    ),
    db,
    closerId,
    Perm.approveHighValueReturn,
  );
  if (decision == null || !decision.isGranted) {
    return (approver: null, error: decision?.code ?? ApprovalCode.invalid);
  }
  final approver = await (db.select(
    db.users,
  )..where((u) => u.id.equals(claims.approverId))).getSingle();
  return (approver: approver.displayName, error: null);
}

/// A resumed close keeps exactly one approval audit row for this shift.
Future<void> m1LogShiftVarianceApproval(
  AppDatabase db,
  User closer,
  int shiftId,
  String? approver,
  double variance,
) async {
  if (approver == null) return;
  final prior =
      await (db.select(db.activityLogs)
            ..where(
              (l) =>
                  l.action.equals('shift_variance_approved') &
                  l.entityType.equals('shift') &
                  l.entityId.equals(shiftId),
            )
            ..limit(1))
          .getSingleOrNull();
  if (prior == null) {
    await logShiftVarianceApproval(db, closer, shiftId, approver, variance);
  }
}
