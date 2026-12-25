import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/permissions/permission_codes.dart';
import '../../services/client_write_interceptor.dart' show UnsentVoucher;
import '../../services/server_proxy.dart';
import '../../services/delta_pull_service.dart';
import '../database/sync_interceptor.dart';
import 'providers.dart';

/// The reason rule lives in the data layer; the dialog reads it from here so
/// the presentation layer never imports the database file directly.
export '../database/database.dart' show kForceCloseReasonMinLength;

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

/// The four figures a manager must see before counting a recovered shift.
/// All come from [AppDatabase.computeShiftDrawerScope] — the same call the
/// stored settlement uses — so the dialog shows exactly the number that
/// will be settled. Receipts/payments are the sums of the drawer rows it
/// returns (variance corrections are excluded there as well).
class ShiftRecoveryFigures {
  const ShiftRecoveryFigures({
    required this.opening,
    required this.receipts,
    required this.payments,
    required this.expected,
  });
  final double opening;
  final double receipts;
  final double payments;
  final double expected;
  bool get expectedNegative => expected < -0.0005;
}

final shiftRecoveryFiguresProvider = FutureProvider.autoDispose
    .family<ShiftRecoveryFigures, int>((ref, shiftId) async {
      final db = ref.read(databaseProvider);
      if (SyncInterceptor.isClientMode) {
        try {
          await DeltaPullService.instance.pullMultiple([
            'shifts',
            'safe_transactions',
          ]);
        } catch (_) {
          // Non-fatal: proceed with the locally cached rows.
        }
      }
      final shift = await (db.select(
        db.shifts,
      )..where((s) => s.id.equals(shiftId))).getSingle();
      final scope = await db.computeShiftDrawerScope(shift, DateTime.now());
      double sum(String type) => scope.drawerTxs
          .where((t) => t.category != 'shift_variance' && t.transactionType == type)
          .fold<double>(0, (total, t) => total + t.amount);
      return ShiftRecoveryFigures(
        opening: shift.openingBalance,
        receipts: sum('receipt'),
        payments: sum('payment'),
        expected: scope.expectedCash,
      );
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
      await UnsentVoucher.beforeClose(shift.id, direct: true);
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
