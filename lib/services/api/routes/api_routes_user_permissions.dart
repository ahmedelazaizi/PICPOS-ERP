// ApiHandler - الصلاحيات الفردية لكل مستخدم ولكل فرع (schema 201، §3).
part of '../api_handler.dart';

/// مسارات إدارة المنح الفردية والمجموعة لكل فرع. كلها بكود
/// `user_permissions_manage` داخل المعالج (`ApiUserPermissionsHandler`).
extension ApiHandlerUserPermissionRoutes on ApiHandler {
  void _registerUserPermissionRoutes(Router router) {
    final perms = ApiUserPermissionsHandler(_db, _wsClients);
    router.get('/api/user-branch-permissions', perms.getGrants);
    router.put('/api/user-branch-permissions', perms.putGrant);
    router.put('/api/user-branch-access/<user>/<branch>/role',
        perms.putAccessRole);
    router.get('/api/user-effective-permissions', perms.getEffective);
  }
}
