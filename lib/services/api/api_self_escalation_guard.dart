// ربط قاعدتي منع التصعيد الذاتي (schema 201، §3-ج) بمسارات إدارة المستخدمين
// والأدوار الموجودة. المنطق النقي في
// `core/permissions/permission_self_escalation_guard.dart`؛ هنا تحميل الفاعل
// فقط (هويته من توكن الجلسة، وأكواده الفعلية في فرع الطلب المشتق).

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_self_escalation_guard.dart';
import '../../data/database/database.dart';
import 'api_request_branch.dart';
import 'api_user_context.dart';

class ApiSelfEscalationGuard {
  ApiSelfEscalationGuard._();

  static Response _deny(SelfEscalationReason reason, String code) => Response(
        403,
        body: reason == SelfEscalationReason.ownGrant
            ? '{"error":"لا يعدّل المستخدم صلاحياته أو مجموعته بنفسه"}'
            : '{"error":"لا يمنح أحدٌ صلاحية لا يملكها: $code"}',
        headers: const {'content-type': 'application/json'},
      );

  static Future<EscalationActor?> _actor(
    Request request,
    AppDatabase db,
  ) async {
    final userId = ApiUserCtx.userIdOf(request);
    if (userId == null) return null;
    final branch = (await ApiRequestBranch.resolve(request, db, userId)).branchId;
    final me = await db.getUserById(userId);
    final isAdmin = userId == 1 || me?.role?.name == 'مدير النظام';
    return EscalationActor(
      userId: userId,
      isSystemAdmin: isAdmin,
      effectiveCodes: (await db.getUserPermissionCodes(userId, branchId: branch))
          .toSet(),
    );
  }

  /// تعديل صلاحيات الدور [roleId] إلى [newCodes]: (أ) لا يعدّل مجموعته هو
  /// (العامة أو مجموعة أي فرع)، (ب) ما يُضاف فعلاً يجب أن يملكه الفاعل.
  static Future<Response?> guardRoleGrant(
    Request request,
    AppDatabase db, {
    required int roleId,
    required Iterable<String> newCodes,
  }) async {
    final actor = await _actor(request, db);
    if (actor == null || actor.isSystemAdmin) return null;
    final own = await ownRoleIds(db, actor.userId);
    final target = EscalationTarget(
      userId: own.contains(roleId) ? actor.userId : -1,
    );
    final current =
        (await db.getPermissionsForRole(roleId)).map((p) => p.code).toSet();
    if (target.userId == actor.userId) {
      return _deny(SelfEscalationReason.ownGrant, '');
    }
    for (final code in newCodes.where((c) => !current.contains(c))) {
      final r = checkNoSelfEscalation(actor, target, code, null);
      if (r != null) return _deny(r, code);
    }
    return null;
  }

  /// إسناد الدور [newRoleId] للمستخدم [targetUserId]: (أ) لا يغيّر مجموعته
  /// هو، (ب) كل أكواد الدور الجديد يجب أن يملكها الفاعل.
  static Future<Response?> guardUserRoleChange(
    Request request,
    AppDatabase db, {
    required int targetUserId,
    required int? newRoleId,
  }) async {
    final actor = await _actor(request, db);
    if (actor == null || actor.isSystemAdmin || newRoleId == null) return null;
    final target = EscalationTarget(userId: targetUserId);
    final codes =
        (await db.getPermissionsForRole(newRoleId)).map((p) => p.code);
    final own = checkNoSelfEscalation(actor, target, '', null);
    if (own == SelfEscalationReason.ownGrant) {
      return _deny(SelfEscalationReason.ownGrant, '');
    }
    for (final code in codes) {
      final r = checkNoSelfEscalation(actor, target, code, null);
      if (r != null) return _deny(r, code);
    }
    return null;
  }

  /// مجموعات المستخدم: العامة ومجموعات فروعه.
  static Future<Set<int>> ownRoleIds(AppDatabase db, int userId) async {
    final u = await db.getUserByIdRaw(userId);
    final rows = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(userId) & a.roleId.isNotNull()))
        .get();
    return {
      if (u?.roleId != null) u!.roleId!,
      for (final r in rows) r.roleId!,
    };
  }
}
