// Branch-manager console («مدير الفروع», the mirror) permission - plan
// 2026-10-24 §B.12 / M1-M2.
//
// Kept out of permission_codes.dart, like warehouse_permission_codes.dart. Its
// master-list row lives in the registry and is generated into
// permission_codes.dart (tool/gen_permission_codes.dart); the category is the
// existing devices one.
abstract final class MirrorPermissionCodes {
  /// Sign in on a mirror device (the online branch-manager console). Enforced
  /// on the server (`POST /api/auth/session` from a `mirror` device answers
  /// 403 `mirror_console_denied` without it) and, in M2, on the device.
  static const String mirrorConsole = 'mirror_console';
}
