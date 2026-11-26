import 'package:picpos_erp/domain/models/user_branch_permissions.dart';
import 'package:picpos_erp/domain/repositories/user_branch_permissions_repository.dart';

/// مستودع وهمي في الذاكرة لاختبارات شاشة الصلاحيات الفردية.
class FakeUbpRepo implements IUserBranchPermissionsRepository {
  FakeUbpRepo({
    required List<UserBranchGrant> grants,
    required List<UserBranchAccessEntry> access,
    this.userId = 7,
    Map<int, List<EffectiveEntry>>? reports,
  })  : grants = [...grants],
        access = [...access],
        reports = reports ?? {};

  final int userId;
  final List<UserBranchGrant> grants;
  final List<UserBranchAccessEntry> access;
  final Map<int, List<EffectiveEntry>> reports;

  /// سجل الاستدعاءات: `set:<branch>:<code>:<effect>:<reason>` وغيره.
  final List<String> calls = [];
  Object? loadError;
  Object? writeError;
  int loads = 0;
  int _nextId = 1000;

  @override
  Future<UserBranchPermissionsSnapshot> load(int userId) async {
    loads++;
    final e = loadError;
    if (e != null) throw e;
    return UserBranchPermissionsSnapshot(
        userId: userId, grants: [...grants], access: [...access]);
  }

  @override
  Future<List<EffectiveEntry>> effective(int userId, int branchId) async =>
      reports[branchId] ?? const [];

  void _maybeFail() {
    final e = writeError;
    if (e != null) throw e;
  }

  @override
  Future<void> setGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  }) async {
    _maybeFail();
    calls.add('set:$branchId:$code:$effect:$reason');
    grants.removeWhere((g) => g.branchId == branchId && g.code == code);
    grants.add(UserBranchGrant(
        id: _nextId++,
        branchId: branchId,
        code: code,
        effect: effect,
        reason: reason));
  }

  @override
  Future<void> revokeGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  }) async {
    _maybeFail();
    calls.add('revoke:$branchId:$code:$effect:$reason');
    grants.removeWhere((g) => g.branchId == branchId && g.code == code);
  }

  @override
  Future<void> setBranchRole({
    required int userId,
    required int branchId,
    required int? roleId,
    required String reason,
  }) async {
    _maybeFail();
    calls.add('role:$branchId:${roleId ?? 'null'}:$reason');
    final i = access.indexWhere((a) => a.branchId == branchId);
    if (i >= 0) access[i] = UserBranchAccessEntry(branchId: branchId, roleId: roleId);
  }
}
