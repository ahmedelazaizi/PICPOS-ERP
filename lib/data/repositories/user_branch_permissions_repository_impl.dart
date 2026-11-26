import 'dart:async';

import '../../core/i18n/tr.dart';
import '../../domain/models/user_branch_permissions.dart';
import '../../domain/repositories/user_branch_permissions_repository.dart';
import '../../services/server_proxy.dart';
import '../../services/server_rejected_exception.dart';
import '../../services/user_branch_permissions_service.dart';
import '../database/database.dart';

/// على المضيف/المستقل: تنفيذ محلي بقواعد الخدمة نفسها (وبوابة
/// `user_permissions_manage` أولاً). على عميل الشبكة: المضيف مباشرة عبر HTTP
/// (الكتابة على المضيف فقط، بلا صندوق صادر).
class UserBranchPermissionsRepositoryImpl
    implements IUserBranchPermissionsRepository {
  UserBranchPermissionsRepositoryImpl(
    this._db, {
    required this.actorId,
    required this.viaHost,
  }) : _service = UserBranchPermissionsService(_db);

  final AppDatabase _db;
  final UserBranchPermissionsService _service;
  final int actorId;

  /// `true` على عميل الشبكة.
  final bool viaHost;

  Future<T> _local<T>(
      Future<T> Function(UserPermActor actor) run) async {
    try {
      if (!await _db.userHasPermission(
          actorId, UserBranchPermissionsService.manageCode)) {
        throw UserPermException(
            403, 'permission_denied', tr('ليس لديك صلاحية إدارة الصلاحيات الفردية'));
      }
      return await run(await _service.actorFor(actorId));
    } on UserPermException catch (e) {
      throw UserPermissionsFailure(e.message, code: e.code, status: e.status);
    }
  }

  Future<T> _remote<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (e) {
      final r = serverRejectionOf(e);
      if (r != null) {
        throw UserPermissionsFailure(r.message,
            code: r.code, status: r.statusCode);
      }
      throw UserPermissionsFailure(
          tr('تعذّر الاتصال بالخادم، تحقّق من الشبكة وأعد المحاولة'),
          code: 'network');
    }
  }

  @override
  Future<UserBranchPermissionsSnapshot> load(int userId) async {
    if (viaHost) {
      return _remote(() async => UserBranchPermissionsSnapshot.fromJson(
          await ServerProxy.instance
              .getJson('/api/user-branch-permissions?userId=$userId')));
    }
    return _local((a) async => UserBranchPermissionsSnapshot.fromJson(
        await _service.readGrants(a, userId)));
  }

  List<EffectiveEntry> _entries(Map<String, dynamic> j) => [
        for (final e in (j['permissions'] as List? ?? const []))
          EffectiveEntry(
            code: '${(e as Map)['code']}',
            granted: e['granted'] == true,
            source: EffectiveSource.parse('${e['source']}'),
          ),
      ];

  @override
  Future<List<EffectiveEntry>> effective(int userId, int branchId) async {
    if (viaHost) {
      return _remote(() async => _entries(await ServerProxy.instance.getJson(
          '/api/user-effective-permissions?userId=$userId&branchId=$branchId')));
    }
    return _local(
        (a) async => _entries(await _service.effective(a, userId, branchId)));
  }

  Future<void> _write(
    int userId,
    int branchId,
    String code,
    String effect,
    String reason,
    bool revoke,
  ) async {
    if (viaHost) {
      await _remote(() => ServerProxy.instance.put('/api/user-branch-permissions', {
            'userId': userId,
            'branchId': branchId,
            'permissionCode': code,
            'effect': effect,
            'reason': reason,
            if (revoke) 'revoke': true,
          }));
      return;
    }
    await _local((a) => _service.writeGrant(a,
        userId: userId,
        branchId: branchId,
        code: code,
        effect: effect,
        reason: reason,
        revoke: revoke));
  }

  @override
  Future<void> setGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  }) =>
      _write(userId, branchId, code, effect, reason, false);

  @override
  Future<void> revokeGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  }) =>
      _write(userId, branchId, code, effect, reason, true);

  @override
  Future<void> setBranchRole({
    required int userId,
    required int branchId,
    required int? roleId,
    required String reason,
  }) async {
    if (viaHost) {
      await _remote(() => ServerProxy.instance.put(
          '/api/user-branch-access/$userId/$branchId/role',
          {'roleId': roleId, 'reason': reason}));
      return;
    }
    await _local((a) => _service.setBranchRole(a,
        userId: userId, branchId: branchId, roleId: roleId, reason: reason));
  }
}
