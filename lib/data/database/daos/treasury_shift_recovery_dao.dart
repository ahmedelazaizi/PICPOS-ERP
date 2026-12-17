part of '../database.dart';

/// Owner decision 2026-12-17: no force close without a written reason of at
/// least this many characters (trimmed). One value for dialog, API and DAO.
const kForceCloseReasonMinLength = 3;

/// Recovery does not transfer ownership or trust a newly paired phone.
extension TreasuryShiftRecoveryDao on AppDatabase {
  Future<bool> hasM1ShiftOpening(int shiftId) async {
    await ensureM1PosShiftOperationsSchema();
    final bindings = await customSelect(
      "SELECT 1 FROM m1_pos_shift_operations o JOIN shifts s ON s.global_id = o.shift_global_id WHERE s.id = ? AND o.operation_type = 'open' AND o.outcome = 'committed' LIMIT 1",
      variables: [Variable<int>(shiftId)],
    ).get();
    return bindings.isNotEmpty;
  }

  Future<void> releaseM1ShiftClaim(String? globalId) async {
    if (globalId == null) return;
    await customStatement(
      'DELETE FROM m1_pos_shift_open_claims WHERE shift_global_id = ?',
      [globalId],
    );
  }

  Future<void> forceCloseShift(
    int shiftId,
    int actorUserId,
    double actualCash,
    String reason,
  ) async {
    if (!actualCash.isFinite ||
        actualCash < 0 ||
        reason.trim().length < kForceCloseReasonMinLength) {
      throw ArgumentError('Counted cash and written reason are required');
    }
    if (!await userHasPermission(
      actorUserId,
      PermissionCodes.posShiftForceClose,
    )) {
      throw StateError('permission_denied');
    }
    await ensureM1PosShiftOperationsSchema();
    await ensureLanPairingSchema();
    final countedCash = FinancialUtils.round(actualCash);
    await transaction(() async {
      if (isPostgres) {
        await customSelect(
          'SELECT id FROM shifts WHERE id = ? FOR UPDATE',
          variables: [Variable<int>(shiftId)],
        ).get();
      }
      final shift = await (select(
        shifts,
      )..where((s) => s.id.equals(shiftId))).getSingle();
      if (!await isFullBranchAccessUser(actorUserId)) {
        final branches = await getUserAccessibleBranchIds(actorUserId);
        if (shift.branchId == null || !branches.contains(shift.branchId)) {
          throw StateError('branch_scope_denied');
        }
      }
      if (shift.status == 'closed') {
        await releaseM1ShiftClaim(shift.globalId);
        return;
      }
      final actor = await (select(
        users,
      )..where((u) => u.id.equals(actorUserId))).getSingle();
      if (!actor.isActive || actor.isLocked)
        throw StateError('permission_denied');
      final owner = await (select(
        users,
      )..where((u) => u.id.equals(shift.userId))).getSingle();
      final attribution =
          '${actor.displayName} (#$actorUserId) — ${owner.displayName} (#${owner.id})';
      await closeShiftWithAudit(
        shiftId,
        countedCash,
        closingMethod: 'force_close',
        allowNegativeExpected: true,
        notes: reason.trim(),
        settlementAttribution: attribution,
      );
      await _revokeShiftOpeningDevice(shift.globalId);
      await logActivity(
        userId: actorUserId,
        userName: actor.displayName,
        action: 'shift_force_close',
        entityType: 'shift',
        entityId: shiftId,
        description: 'إغلاق قسري — $attribution — ${reason.trim()}',
        amount: countedCash,
        branchId: shift.branchId,
      );
    });
  }

  Future<void> _revokeShiftOpeningDevice(String? globalId) async {
    if (globalId == null) return;
    await customStatement(
      '''
      UPDATE lan_paired_devices SET revoked = 1 WHERE device_id IN (
        SELECT device_id FROM m1_pos_shift_operations
        WHERE shift_global_id = ? AND operation_type = 'open' AND outcome = 'committed'
      )
    ''',
      [globalId],
    );
  }
}
