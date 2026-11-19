import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/permissions/permission_codes.dart';
import '../../services/server_proxy.dart';
import '../../services/delta_pull_service.dart';
import '../database/sync_interceptor.dart';
import 'providers.dart';

/// المدير العام (hasSystemAdminBypass) أو من يملك pos_shift_force_close
/// يستطيع اختيار وردية مستخدم آخر ضمن نطاق فرعه.
///
/// keepAlive أثناء الحساب فقط: قارئ بلا مستمع (المتحكم عبر ref.read) لا
/// يُبقي المزوّد autoDispose حيّاً عبر الانتظار فيُتلَف قبل اكتماله.
final canSelectOthersShiftProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final link = ref.keepAlive();
  try {
    if (ref.watch(authProvider.select((s) => s.hasSystemAdminBypass))) {
      return true;
    }
    return await ref.watch(
      hasPermissionProvider(PermissionCodes.posShiftForceClose).future,
    );
  } finally {
    link.close();
  }
});

final recoverableShiftsProvider = FutureProvider.autoDispose<List<ShiftData>>((
  ref,
) async {
  final link = ref.keepAlive();
  try {
    if (!await ref.watch(canSelectOthersShiftProvider.future)) return [];
    final scope = await ref.watch(branchScopeProvider.future);
    final repo = ref.read(treasuryRepositoryProvider);
    if (scope.hasFullAccess) return await repo.getOpenShiftsForBranch();
    final shifts = <ShiftData>[];
    for (final branch in scope.allowedBranchIds!) {
      shifts.addAll(await repo.getOpenShiftsForBranch(branchId: branch));
    }
    return shifts;
  } finally {
    link.close();
  }
});
final requiresShiftRecoveryProvider = FutureProvider.autoDispose
    .family<bool, int>((ref, shiftId) async {
      return ref.read(databaseProvider).hasM1ShiftOpening(shiftId);
    });

final shiftRecoveryCloseProvider = Provider((ref) {
  return (ShiftData shift, double actualCash, String reason) async {
    final auth = ref.read(authProvider);
    if (auth.user == null ||
        !await ref.read(
          hasPermissionProvider(PermissionCodes.posShiftForceClose).future,
        )) {
      throw StateError('permission_denied');
    }
    if (SyncInterceptor.isClientMode) {
      await ServerProxy.instance.post('/api/shifts/force-close', {
        'shiftGlobalId': shift.globalId,
        'actualCash': actualCash,
        'reason': reason,
      });
      await DeltaPullService.instance.pullMultiple([
        'shifts',
        'safes',
        'safe_transactions',
        'journal_entries',
      ]);
    } else {
      await ref
          .read(databaseProvider)
          .forceCloseShift(shift.id, auth.user!.id, actualCash, reason);
    }
    ref.invalidate(recoverableShiftsProvider);
  };
});
