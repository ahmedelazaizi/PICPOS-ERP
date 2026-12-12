// منطق إدارة الصلاحيات الفردية لكل مستخدم ولكل فرع (schema 201، §3، أ-12).
//
// مصدر واحد للقواعد يستعمله: (أ) المضيف عبر `ApiUserPermissionsHandler`
// (مسارات HTTP)، و(ب) المستودع المحلي على المضيف/المستقل. فلا تتباعد القواعد.
// يعيد خرائط JSON بالشكل نفسه الذي يعيده المضيف عبر HTTP.
//
// القواعد:
//  • لا يعدّل المستخدم منحه ولا مجموعته هو (حتى مدير النظام: §3-ج صف 3(1)).
//  • لا يمنح أحدٌ ما لا يملكه في ذلك الفرع (مدير النظام مستثنى من هذه فقط)؛
//    وإلغاء `deny` يُعامَل منحاً.
//  • غير مدير النظام: لا «كل الفروع» (0) ولا فرعاً لا يصله.
//  • الكود الحرج (`criticalFinancialOps`) يُمنح بصف `allow` صريح من مدير
//    النظام وحده (§3-أ.3)؛ المنع (`deny`) عليه متاح لحامل الصلاحية.
//  • `reason` إلزامي، والتغيير يُكتب في `field_audit_logs`.
//  • لا صف في الصندوق الصادر: الكتابة على المضيف فقط.

import 'package:drift/drift.dart';

import '../core/permissions/permission_codes.dart';
import '../core/utils/uuid_v7.dart';
import '../data/database/daos/permissions_effective_report_dao.dart';
import '../data/database/database.dart';

/// رفض بكود ثابت ورسالة عربية (يُحوَّل إلى HTTP بنفس الحالة).
class UserPermException implements Exception {
  const UserPermException(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;

  @override
  String toString() => message;
}

class UserPermActor {
  const UserPermActor(this.id, this.name, this.isAdmin);
  final int id;
  final String name;
  final bool isAdmin;
}

class UserBranchPermissionsService {
  UserBranchPermissionsService(this.db);
  final AppDatabase db;

  static const int maxCodeLength = 100;
  static const int maxReasonLength = 500;
  static const Set<String> effects = {'allow', 'deny'};
  static const String manageCode = PermissionCodes.userPermissionsManage;

  /// أكواد الصلاحيات المعرَّفة في `PermissionCodes` (القائمة الرئيسية).
  static Set<String> get knownCodes =>
      {for (final e in PermissionCodes.masterList) e['code']!};

  Future<UserPermActor> actorFor(int id) async {
    final u = await db.getUserByIdRaw(id);
    final role = (u?.roleId == null) ? null : await db.getRoleById(u!.roleId!);
    final admin = id == 1 || role?.name == 'مدير النظام';
    return UserPermActor(id, u?.displayName ?? u?.username ?? '#$id', admin);
  }

  Future<Set<int>> _reachable(UserPermActor a) async =>
      (await db.getUserAccessibleBranchIds(a.id)).toSet();

  Future<User?> _liveUser(int id) async {
    final u = await db.getUserByIdRaw(id);
    return (u == null || u.deletedAt != null) ? null : u;
  }

  Future<Branche?> _liveBranch(int id) async {
    final b = await db.getBranchById(id);
    return (b == null || b.deletedAt != null) ? null : b;
  }

  static UserPermException _err(int s, String c, String m) =>
      UserPermException(s, c, m);

  static const _selfMsg = 'لا يعدّل المستخدم صلاحياته أو مجموعته بنفسه';

  Map<String, dynamic> _grantJson(UserBranchPermission g) => {
        'id': g.id,
        'userId': g.userId,
        'branchId': g.branchId,
        'permissionCode': g.permissionCode,
        'effect': g.effect,
        'grantedBy': g.grantedBy,
        'reason': g.reason,
        'createdAt': g.createdAt.toIso8601String(),
        'rowVersion': g.rowVersion,
      };

  /// منح المستخدم غير المحذوفة + مجموعاته في الفروع.
  Future<Map<String, dynamic>> readGrants(UserPermActor actor, int userId) async {
    if (userId <= 0) throw _err(400, 'user_id_required', 'معرّف المستخدم مطلوب');
    if (await _liveUser(userId) == null) {
      throw _err(404, 'user_not_found', 'المستخدم غير موجود');
    }
    final reach = actor.isAdmin ? null : await _reachable(actor);
    bool visible(int b) => reach == null || (b != 0 && reach.contains(b));
    final grants = await (db.select(db.userBranchPermissions)
          ..where((g) => g.userId.equals(userId) & g.deletedAt.isNull())
          ..orderBy([(g) => OrderingTerm.asc(g.id)]))
        .get();
    final access = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(userId)))
        .get();
    return {
      'userId': userId,
      'grants': [
        for (final g in grants)
          if (visible(g.branchId)) _grantJson(g),
      ],
      'access': [
        for (final a in access)
          if (visible(a.branchId)) {'branchId': a.branchId, 'roleId': a.roleId},
      ],
    };
  }

  /// منح/منع/إلغاء. [revoke] = إلغاء الصف (`deleted_at`).
  Future<Map<String, dynamic>> writeGrant(
    UserPermActor actor, {
    required int? userId,
    required int? branchId,
    required String code,
    required String effect,
    required String reason,
    bool revoke = false,
  }) async {
    code = code.trim();
    effect = effect.trim();
    reason = reason.trim();
    if (userId == null || userId <= 0 || branchId == null || branchId < 0) {
      throw _err(400, 'invalid_target', 'المستخدم أو الفرع غير صالح');
    }
    if (code.isEmpty || code.length > maxCodeLength) {
      throw _err(400, 'invalid_code',
          'كود الصلاحية مطلوب ولا يتجاوز $maxCodeLength حرفاً');
    }
    if (!effects.contains(effect)) {
      throw _err(400, 'invalid_effect', 'الأثر allow أو deny فقط');
    }
    if (reason.isEmpty) throw _err(422, 'reason_required', 'سبب التغيير مطلوب');
    if (reason.length > maxReasonLength) {
      throw _err(400, 'reason_too_long', 'السبب يتجاوز $maxReasonLength حرفاً');
    }
    if (!knownCodes.contains(code)) {
      throw _err(422, 'unknown_permission_code', 'كود الصلاحية غير معرَّف: $code');
    }
    if (await _liveUser(userId) == null) {
      throw _err(404, 'user_not_found', 'المستخدم غير موجود');
    }
    Branche? branch;
    if (branchId > 0) {
      branch = await _liveBranch(branchId);
      if (branch == null) {
        throw _err(404, 'branch_not_found', 'الفرع غير موجود أو محذوف');
      }
    }
    if (userId == actor.id) throw _err(403, 'self_escalation', _selfMsg);
    if (!actor.isAdmin) {
      if (branchId == 0) {
        throw _err(403, 'all_branches_admin_only', '«كل الفروع» لمدير النظام وحده');
      }
      if (!(await _reachable(actor)).contains(branchId)) {
        throw _err(403, 'branch_not_reachable', 'هذا الفرع خارج فروعك');
      }
    }

    final existing = await (db.select(db.userBranchPermissions)
          ..where((g) =>
              g.userId.equals(userId) &
              g.branchId.equals(branchId) &
              g.permissionCode.equals(code) &
              g.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (revoke && existing == null) {
      throw _err(404, 'grant_not_found', 'لا منح فردي لإلغائه');
    }
    // ما يعيد المنح (allow، أو إلغاء deny) يشترط أن يملكه الفاعل.
    final restores = revoke ? existing!.effect == 'deny' : effect == 'allow';
    if (restores) {
      if (PermissionCodes.criticalFinancialOps.contains(code) && !actor.isAdmin) {
        throw _err(403, 'critical_admin_only',
            'العملية المالية الحرجة لا يمنحها إلا مدير النظام: $code');
      }
      if (!actor.isAdmin) {
        final mine =
            (await db.getUserPermissionCodes(actor.id, branchId: branchId))
                .toSet();
        if (!mine.contains(code)) {
          throw _err(403, 'not_held_by_actor',
              'لا يمنح أحدٌ صلاحية لا يملكها: $code');
        }
      }
    }

    final label = branchId == 0 ? 'كل الفروع' : branch!.name;
    final now = DateTime.now();
    late final Map<String, dynamic> result;
    await db.transaction(() async {
      int rowId;
      String? oldValue;
      String? newValue;
      if (revoke) {
        rowId = existing!.id;
        oldValue = existing.effect;
        newValue = 'ملغى';
        await (db.update(db.userBranchPermissions)
              ..where((g) => g.id.equals(rowId)))
            .write(UserBranchPermissionsCompanion(
          deletedAt: Value(now),
          lastModifiedAt: Value(now),
          grantedBy: Value(actor.id),
          reason: Value(reason),
          rowVersion: Value(existing.rowVersion + 1),
        ));
      } else if (existing != null) {
        rowId = existing.id;
        oldValue = existing.effect;
        newValue = effect;
        if (existing.effect != effect) {
          await (db.update(db.userBranchPermissions)
                ..where((g) => g.id.equals(rowId)))
              .write(UserBranchPermissionsCompanion(
            effect: Value(effect),
            lastModifiedAt: Value(now),
            grantedBy: Value(actor.id),
            reason: Value(reason),
            rowVersion: Value(existing.rowVersion + 1),
          ));
        }
      } else {
        rowId = await db.into(db.userBranchPermissions).insert(
              UserBranchPermissionsCompanion.insert(
                userId: userId,
                branchId: Value(branchId),
                permissionCode: code,
                effect: Value(effect),
                grantedBy: Value(actor.id),
                reason: Value(reason),
                globalId: Value(UuidV7.generate()),
                // صريح: جدول PG قائم قد يخلو عموده من DEFAULT (23502).
                createdAt: Value(now),
                lastModifiedAt: Value(now),
              ),
            );
        newValue = effect;
      }
      final changed = oldValue != newValue;
      if (changed) {
        await db.logFieldChange(
          entityType: 'user_branch_permission',
          entityId: rowId,
          fieldName: 'صلاحية فردية $code — $label',
          fieldKey: 'effect',
          oldValue: oldValue,
          newValue: newValue,
          changedBy: actor.id,
          changedByName: actor.name,
          changeReason: reason,
        );
      }
      result = {
        'success': true,
        'id': rowId,
        'changed': changed,
        'effect': revoke ? null : effect,
        'revoked': revoke,
      };
    });
    return result;
  }

  /// تغيير مجموعة المستخدم في فرع؛ [roleId] فارغ/0 = المجموعة العامة.
  Future<Map<String, dynamic>> setBranchRole(
    UserPermActor actor, {
    required int? userId,
    required int? branchId,
    required int? roleId,
    required String reason,
  }) async {
    reason = reason.trim();
    if (userId == null || userId <= 0 || branchId == null || branchId <= 0) {
      throw _err(400, 'invalid_target', 'المستخدم أو الفرع غير صالح');
    }
    if (reason.isEmpty) throw _err(422, 'reason_required', 'سبب التغيير مطلوب');
    if (reason.length > maxReasonLength) {
      throw _err(400, 'reason_too_long', 'السبب يتجاوز $maxReasonLength حرفاً');
    }
    if (roleId == 0) roleId = null;
    if (await _liveUser(userId) == null) {
      throw _err(404, 'user_not_found', 'المستخدم غير موجود');
    }
    final branchRow = await _liveBranch(branchId);
    if (branchRow == null) {
      throw _err(404, 'branch_not_found', 'الفرع غير موجود أو محذوف');
    }
    final access = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(userId) & a.branchId.equals(branchId)))
        .getSingleOrNull();
    if (access == null) {
      throw _err(404, 'access_not_found', 'المستخدم غير مربوط بهذا الفرع');
    }
    Role? newRole;
    if (roleId != null) {
      newRole = await db.getRoleById(roleId);
      if (newRole == null || newRole.deletedAt != null) {
        throw _err(404, 'role_not_found', 'المجموعة غير موجودة');
      }
    }
    if (userId == actor.id) throw _err(403, 'self_escalation', _selfMsg);
    if (!actor.isAdmin) {
      if (!(await _reachable(actor)).contains(branchId)) {
        throw _err(403, 'branch_not_reachable', 'هذا الفرع خارج فروعك');
      }
      if (newRole != null) {
        final mine =
            (await db.getUserPermissionCodes(actor.id, branchId: branchId))
                .toSet();
        for (final p in await db.getPermissionsForRole(newRole.id)) {
          if (!mine.contains(p.code)) {
            throw _err(403, 'not_held_by_actor',
                'لا يمنح أحدٌ صلاحية لا يملكها: ${p.code}');
          }
        }
      }
    }
    final oldRole =
        access.roleId == null ? null : await db.getRoleById(access.roleId!);
    final changed = access.roleId != roleId;
    if (changed) {
      await db.transaction(() async {
        await (db.update(db.userBranchAccess)
              ..where((a) =>
                  a.userId.equals(userId) & a.branchId.equals(branchId)))
            .write(UserBranchAccessCompanion(roleId: Value(roleId)));
        await db.logFieldChange(
          entityType: 'user_branch_access',
          entityId: userId,
          fieldName: 'مجموعة المستخدم في الفرع ${branchRow.name}',
          fieldKey: 'role_id',
          oldValue: oldRole?.name ?? 'المجموعة العامة',
          newValue: newRole?.name ?? 'المجموعة العامة',
          changedBy: actor.id,
          changedByName: actor.name,
          changeReason: reason,
        );
      });
    }
    return {'success': true, 'changed': changed, 'roleId': roleId};
  }

  /// تقرير الصلاحية الفعلية لـ(مستخدم، فرع) مع سبب كل كود.
  Future<Map<String, dynamic>> effective(
    UserPermActor actor,
    int userId,
    int branchId,
  ) async {
    if (userId <= 0 || branchId < 0) {
      throw _err(400, 'invalid_target', 'المستخدم أو الفرع غير صالح');
    }
    if (await _liveUser(userId) == null) {
      throw _err(404, 'user_not_found', 'المستخدم غير موجود');
    }
    if (branchId > 0 && await _liveBranch(branchId) == null) {
      throw _err(404, 'branch_not_found', 'الفرع غير موجود أو محذوف');
    }
    if (!actor.isAdmin &&
        (branchId == 0 || !(await _reachable(actor)).contains(branchId))) {
      throw _err(403, 'branch_not_reachable', 'هذا الفرع خارج فروعك');
    }
    final report = await db.getEffectivePermissionReport(userId, branchId);
    return {
      'userId': userId,
      'branchId': branchId,
      'permissions': [
        for (final e in report)
          {'code': e.code, 'granted': e.granted, 'source': e.source.name},
      ],
    };
  }
}
