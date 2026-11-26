import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/permission_codes.dart';
import '../../domain/models/user_branch_permissions.dart';
import '../../domain/repositories/user_branch_permissions_repository.dart';
import '../../services/host_schema_feature_guard.dart';
import '../../services/network_service.dart';
import '../repositories/user_branch_permissions_repository_impl.dart';
import 'providers.dart';

/// فرع/مجموعة كما تعرضهما شاشة الصلاحيات الفردية (بلا نماذج قاعدة).
class BranchOption {
  const BranchOption(this.id, this.name);
  final int id;
  final String name;
}

class RoleOption {
  const RoleOption(this.id, this.name);
  final int id;
  final String name;
}

final userBranchPermissionsRepositoryProvider =
    Provider<IUserBranchPermissionsRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final user = ref.watch(authProvider).user;
  return UserBranchPermissionsRepositoryImpl(
    db,
    actorId: user?.id ?? 0,
    viaHost: NetworkService.instance.isClient,
  );
});

/// فروع النظام غير المحذوفة.
final ubpBranchOptionsProvider = FutureProvider<List<BranchOption>>((ref) async {
  final branches = await ref.watch(allBranchesProvider.future);
  return [
    for (final b in branches)
      if (b.deletedAt == null) BranchOption(b.id, b.name),
  ];
});

/// المجموعات (الأدوار) غير المحذوفة.
final ubpRoleOptionsProvider = FutureProvider<List<RoleOption>>((ref) async {
  final roles = await ref.watch(allRolesProvider.future);
  return [
    for (final r in roles)
      if (r.deletedAt == null) RoleOption(r.id, r.name),
  ];
});

/// منح المستخدم ومجموعاته في الفروع.
final userBranchPermissionsProvider = FutureProvider.autoDispose
    .family<UserBranchPermissionsSnapshot, int>((ref, userId) {
  return ref.watch(userBranchPermissionsRepositoryProvider).load(userId);
});

/// الصلاحية الفعلية لـ(مستخدم، فرع) مع سبب كل كود.
final userEffectivePermissionsProvider = FutureProvider.autoDispose
    .family<List<EffectiveEntry>, ({int userId, int branchId})>((ref, key) {
  return ref
      .watch(userBranchPermissionsRepositoryProvider)
      .effective(key.userId, key.branchId);
});

/// هل تظهر الشاشة وأزرارها؟ (`user_permissions_manage` أو مدير النظام). بلا
/// قيمة بعد ⇒ `false` (يُغلق).
final canManageUserPermissionsProvider = Provider<bool>((ref) {
  final p = ref.watch(currentUserPermissionsProvider).value;
  if (p == null) return false;
  return p.contains('system_admin') ||
      p.contains('*') ||
      p.contains(PermissionCodes.userPermissionsManage);
});

/// «تتطلب ترقية الخادم إلى 201» أو `null` إن كانت الميزة متاحة. على العميل:
/// مخطط المضيف المرصود؛ على المضيف/المستقل: مخطط القاعدة المحلية.
final userBranchGrantsDisabledReasonProvider = Provider<String?>((ref) {
  final db = ref.watch(databaseProvider);
  return HostSchemaFeatureGuard.instance.disabledReason(
    HostSchemaFeature.individualBranchGrants,
    isClientMode: NetworkService.instance.isClient,
    localSchema: db.schemaVersion,
  );
});
