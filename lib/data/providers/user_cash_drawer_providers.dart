// SAFE-1 — صناديقُ المستخدمين للواجهة: قراءةُ الربط وتغييرُه. القواعدُ كلُّها في
// `UserCashDrawerDao`؛ وعلى جهاز عميل تُنفَّذ على المضيف ثم تُنسخ هنا.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/permission_codes.dart';
import '../../services/delta_pull_service.dart';
import '../../services/server_proxy.dart';
import '../../services/shift_drawer_service.dart';
import '../database/sync_interceptor.dart';
import 'providers.dart';

typedef UserDrawerRow = ({
  int userId,
  String userName,
  int? safeId,
  String? safeName,
  double balance,
});

/// معرّف صندوق المستخدم المخصَّص، أو `null`.
final userCashDrawerIdProvider =
    FutureProvider.autoDispose.family<int?, int?>((ref, userId) async {
  if (userId == null) return null;
  return (await ref.read(databaseProvider).userCashDrawer(userId))?.id;
});

final userDrawersProvider =
    FutureProvider.autoDispose<List<UserDrawerRow>>((ref) async {
  final db = ref.watch(databaseProvider);
  final safeByUser = {
    for (final e in (await db.cashDrawerOwners()).entries) e.value: e.key,
  };
  final rows = <UserDrawerRow>[];
  final names = <int, String>{
    // صاحبٌ حُذف حسابُه يبقى ظاهراً برقمه، وإلّا تعذّر فصلُ صندوقه.
    for (final id in safeByUser.keys) id: '#$id',
    for (final u in await db.getAllUsersWithRoles())
      u.user.id:
          u.user.displayName.isEmpty ? u.user.username : u.user.displayName,
  };
  for (final MapEntry(key: userId, value: userName) in names.entries) {
    final id = safeByUser[userId];
    final safe = id == null ? null : await db.getSafeById(id);
    rows.add((
      userId: userId,
      userName: userName,
      safeId: safe?.id,
      safeName: safe?.name,
      balance: safe?.balance ?? 0,
    ));
  }
  return rows;
});

/// LOCK-1: يرمي [CashDrawerException] لمن لا يستطيع فتح وردية لغياب صندوقه.
final shiftDrawerCheckProvider = Provider<Future<void> Function(int userId)>(
  (ref) =>
      (userId) => requireShiftDrawerSynced(ref.read(databaseProvider), userId),
);

/// LOCK-1: من لا تُفتح لهم وردية حتى يُخصَّص لهم صندوق — مستخدمٌ فعّال يملك فتح
/// الوردية وليست له «إدارة الخزائن» ولا صندوق.
final usersMissingDrawerProvider = FutureProvider.autoDispose<
    List<({int userId, String userName})>>((ref) async {
  final db = ref.watch(databaseProvider);
  final owners = (await db.cashDrawerOwners()).values.toSet();
  return [
    for (final u in await db.getAllUsersWithRoles())
      if (u.user.isActive &&
          !owners.contains(u.user.id) &&
          await db.userHasPermission(u.user.id, PermissionCodes.posShiftOpen) &&
          !await db.userHasPermission(u.user.id, PermissionCodes.treasuryManage))
        (
          userId: u.user.id,
          userName:
              u.user.displayName.isEmpty ? u.user.username : u.user.displayName,
        ),
  ];
});

/// صناديقُ نقدٍ قائمة يجوز تخصيصُها: ليست رئيسية ولا افتراضية ولا مخصَّصة.
final assignableDrawersProvider =
    FutureProvider.autoDispose<List<SafeData>>((ref) async {
  final db = ref.watch(databaseProvider);
  final owned = await db.cashDrawerOwners();
  final central = await db.getCentralSafe();
  final all = await ref.watch(allSafesProvider.future);
  return [
    for (final s in all)
      if (s.safeType == 'cash' &&
          !s.isDefault &&
          s.id != central?.id &&
          !owned.containsKey(s.id))
        s,
  ];
});

final userCashDrawerActionsProvider =
    Provider<UserCashDrawerActions>(UserCashDrawerActions.new);

class UserCashDrawerActions {
  const UserCashDrawerActions(this._ref);

  final Ref _ref;

  AppDatabase get _db => _ref.read(databaseProvider);
  int? get _actor => _ref.read(authProvider).user?.id;

  Future<void> create(int userId) async {
    if (!SyncInterceptor.isClientMode) {
      await _db.createUserCashDrawer(userId: userId, actorUserId: _actor);
      return;
    }
    final reply = await ServerProxy.instance
        .put('/api/safes/user-drawer/$userId', {'create': true});
    // الحسابُ قبل الصندوق: الصندوقُ يشير إليه.
    await DeltaPullService.instance.pullMultiple(['accounts', 'safes']);
    final id = (reply['id'] as num?)?.toInt();
    if (id != null && await _db.getSafeById(id) != null) {
      await _db.mirrorCashDrawerOwner(id, userId);
    }
  }

  /// [safeId] `null` = فصلُ الصندوق عن المستخدم.
  Future<void> assign(int userId, int? safeId) async {
    if (!SyncInterceptor.isClientMode) {
      await _db.assignUserCashDrawer(
          userId: userId, safeId: safeId, actorUserId: _actor);
      return;
    }
    await ServerProxy.instance
        .put('/api/safes/user-drawer/$userId', {'safeId': safeId});
    final previous = (await _db.userCashDrawer(userId))?.id;
    if (safeId != null) {
      await _db.mirrorCashDrawerOwner(safeId, userId);
    } else if (previous != null) {
      await _db.mirrorCashDrawerOwner(previous, null);
    }
  }
}
