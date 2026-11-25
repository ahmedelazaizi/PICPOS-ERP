part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// USER BRANCH PERMISSIONS — صلاحيات فردية لكل مستخدم ولكل فرع (v201، §3-ب)
// ═══════════════════════════════════════════════════════════════════════════
//
// مستخدم × فرع × كود صلاحية × أثر (`allow` | `deny`)، والمنع يغلب المنح.
// `branch_id = 0` يعني كل الفروع. الكتابة على المضيف فقط بمسار يحرسه
// `user_permissions_manage`. الفهرس الفريد الجزئي `ux_ubp_user_branch_code
// (user_id, branch_id, permission_code) WHERE deleted_at IS NULL` خام في
// `ensureSchemaV201()`.

/// 13 عموداً: 8 خاصة + 5 مزامنة.
@TableIndex(name: 'idx_ubp_user', columns: {#userId})
class UserBranchPermissions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get userId => integer().references(Users, #id)();

  /// `0` = كل الفروع. بلا FK: الصفر ليس فرعاً، ولتفادي NULL في الفهرس الفريد.
  IntColumn get branchId => integer().withDefault(const Constant(0))();

  /// الكود نصاً لا معرّف `permissions.id` (المعرّفات تختلف بين الأجهزة).
  TextColumn get permissionCode => text().withLength(max: 100)();

  /// `allow` | `deny` — بلا CHECK (تُفرض القيمتان في الكاتب).
  TextColumn get effect => text().withDefault(const Constant('allow'))();

  /// من منح أو منع.
  IntColumn get grantedBy => integer().nullable().references(Users, #id)();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة (§1)
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}
