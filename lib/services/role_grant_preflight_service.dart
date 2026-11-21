// Spec 078 — Pre-flight check for server per-user perms flag.
//
// Before an operator flips `server_per_user_perms_enabled` to ON,
// this service answers:
//   "Which roles are missing the default perms they SHOULD have?"
//
// "Missing" = a perm code listed in [RoleGrantMatrix.defaultGrants]
// for the role's name, but with no corresponding row in
// `role_permissions`. This is the failure mode that bit field smoke
// in Spec 077: the custom role "كاشير العقبة" never received
// `pos_shift_open` after the Batch 0.5 perm code was added, because
// `syncAllPermissions()` only inserts permission CODES — it doesn't
// grant them to existing roles.
//
// Custom roles (not in [RoleGrantMatrix]) are surfaced separately
// with a "manual grant required" note. The grant button does NOT
// touch them — only the operator decides what a custom role gets.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../core/config/picpos_bookings_retirement.dart';
import '../core/permissions/role_grant_matrix.dart';
import '../data/database/database.dart';
import 'picpos_bookings_retirement_task.dart';
import 'zero_cost_policy_default_migration_task.dart';
import 'warehouse_roles_seeder.dart';

/// بصمةُ مصفوفة المنح المطبَّقة على هذا التنصيب.
const String kRoleGrantMatrixFingerprint = 'role_grant_matrix_fingerprint';

/// بصمةٌ ثابتةٌ لمصفوفة المنح — تتغيّر بتغيّر المصفوفة وحدَها.
///
/// مرتَّبةٌ قصداً: `Map`/`Set` في دارت تحفظان ترتيبَ الإدراج، فإعادةُ ترتيب
/// أسطرٍ في الملفّ كانت ستغيّر البصمةَ بلا تغيّرِ معنى — فيُعاد المنحُ ويُداس
/// قرارُ المشغّل لسببٍ تجميليّ.
String computeRoleGrantMatrixFingerprint() {
  final roles = RoleGrantMatrix.defaultGrants.keys.toList()..sort();
  final canonical = <String, List<String>>{
    for (final r in roles)
      r: (RoleGrantMatrix.defaultGrants[r]!.toList()..sort()),
  };
  return sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
}

class RolePreflightReport {
  RolePreflightReport({
    required this.missingByKnownRole,
    required this.customRolesPresent,
  });

  /// For each known (matrix-listed) role, the set of perm codes it's
  /// missing per the matrix. A role with an empty set is fully
  /// configured.
  final Map<String, Set<String>> missingByKnownRole;

  /// Custom role names found in the DB that aren't in the matrix.
  /// These are surfaced for operator awareness — the grant function
  /// does NOT touch them.
  final List<String> customRolesPresent;

  /// Total missing (role, perm) pairs across known roles only.
  /// Doesn't count custom roles.
  int get totalMissingPairs =>
      missingByKnownRole.values.fold(0, (sum, s) => sum + s.length);

  /// `true` when every known role is fully configured (and the
  /// operator is comfortable with any custom-role state). The dialog
  /// uses this to enable the "Enable" button.
  bool get knownRolesAreReady => totalMissingPairs == 0;
}

class RoleGrantPreflightService {
  RoleGrantPreflightService(this.db);
  final AppDatabase db;

  /// Scan every role in the DB; for known roles diff against the
  /// matrix; for custom roles add them to the customRolesPresent
  /// list. Single round-trip's worth of queries.
  Future<RolePreflightReport> scanMissingGrants() async {
    final allRoles = await db.select(db.roles).get();
    final allPerms = await db.select(db.permissions).get();
    final permByCode = {for (final p in allPerms) p.code: p.id};
    final allRolePerms = await db.select(db.rolePermissions).get();
    final permIdsByRoleId = <int, Set<int>>{};
    for (final rp in allRolePerms) {
      (permIdsByRoleId[rp.roleId] ??= <int>{}).add(rp.permissionId);
    }

    final missing = <String, Set<String>>{};
    final customRoles = <String>[];

    for (final role in allRoles) {
      final expectedCodes = RoleGrantMatrix.defaultGrants[role.name];
      if (expectedCodes == null) {
        // Custom role — not in the matrix, surfaced for operator
        // awareness only. Admin ('مدير النظام') was historically
        // skipped here too because it relied on the seeder's
        // catch-all; Spec 086 adds a minimal admin safety-net entry
        // to the matrix, so admin now falls through to the regular
        // diff loop below.
        customRoles.add(role.name);
        continue;
      }
      final heldPermIds = permIdsByRoleId[role.id] ?? const <int>{};
      final missingForRole = <String>{};
      for (final code in expectedCodes) {
        final permId = permByCode[code];
        if (permId == null) {
          // Perm code not yet registered in the DB — syncAllPermissions
          // failed or hasn't run. Report it; operator should restart
          // the app to trigger the sync.
          missingForRole.add(code);
          continue;
        }
        if (!heldPermIds.contains(permId)) {
          missingForRole.add(code);
        }
      }
      if (missingForRole.isNotEmpty) {
        missing[role.name] = missingForRole;
      }
    }

    return RolePreflightReport(
      missingByKnownRole: missing,
      customRolesPresent: customRoles..sort(),
    );
  }

  /// Idempotent: inserts every (role, perm) pair that
  /// [scanMissingGrants] surfaced. Returns the count actually
  /// inserted (zero on second call).
  ///
  /// **First step**: calls `syncAllPermissions()` to ensure every
  /// perm code from `PermissionCodes.masterList` is present as a
  /// permissions-table row. This handles the upgrade case where
  /// Spec 077 Batch 0.5 added 4 new codes — on a DB created BEFORE
  /// the upgrade, those codes existed in the new app's masterList
  /// but never landed as rows until either `syncAllPermissions`
  /// ran on next startup OR this method ran. Without this step,
  /// the grant loop's `permIdByCode[code]` lookup returned null and
  /// the missing perms were silently skipped, leaving the operator
  /// confused by a "0 granted" message after the scan clearly
  /// surfaced N missing pairs.
  ///
  /// Custom roles are NEVER touched here.
  /// [grantMissingDefaults] مرّةً لكلّ **مصفوفة**، لا في كلّ إقلاع.
  ///
  /// ── فئةُ العطب (بلاغٌ ميدانيّ 2026-08-11) ─────────────────────────────
  /// «مع تحديد الصلاحيات للمستخدم لا تنطبق للمستخدم» — المشغّلُ ينزع صلاحيةً
  /// من دور الكاشير، فتُكتب صحيحةً في القاعدة، ثم يخرج ويدخل فيجدها عادت.
  ///
  /// السبب: [grantMissingDefaults] تُدرج كلَّ ما تمنحه المصفوفةُ وينقص الدورَ،
  /// وكانت تعمل في كلّ إقلاع. فهي متعادلةٌ **مع نفسها** لا مع قرار المشغّل:
  /// النزعُ نقصٌ في نظرها، فتردّه. ونفسُ فئة الخزائن تحت `111` — إصلاحُ
  /// إقلاعٍ يدوس اختياراً صريحاً.
  ///
  /// ── ولماذا بصمةٌ لا علَمٌ أعمى ────────────────────────────────────────
  /// الغرضُ الأصليُّ سليمٌ ويجب أن يبقى: ترقيةٌ تضيف `sales_create` للكاشير
  /// يجب أن تصل بلا أن يضغط المشغّلُ «منح الصلاحيات الافتراضية» — مقيسٌ
  /// ميدانياً (2026-05-17) أنهم لا يعرفون أن يضغطوا، فظلّ الكاشيرُ يصطدم
  /// بـ403. فعلَمٌ يُرفع مرّةً للأبد كان سيُعيد ذلك العطب.
  ///
  /// والبصمةُ تفرّق بين الحالتين: **تتغيّر مع المصفوفة وحدَها.** ترقيةٌ ⇒
  /// بصمةٌ جديدةٌ ⇒ تُطبَّق مرّةً. ونزعُ المشغّل لا يمسّ البصمةَ ⇒ لا يُردّ.
  ///
  /// ⚠️ والختمُ **بعد** النجاح لا قبله: فشلٌ في المنتصف يترك البصمةَ بلا
  /// ختمٍ فيُعاد في الإقلاع التالي، بدل أن يُحرق تنصيبٌ لم يُطبَّق عليه شيء.
  Future<int> grantMissingDefaultsOnce() async {
    // F.6 — شاشةُ الحجوزات انتقلت من `tables_view` إلى `bookings_view`؛ تُمنَح
    // لكلّ دورٍ يملك الأولى كي لا يفقد أحدٌ وصولَه. لها علَمُها هي (لا بصمةُ
    // المصفوفة) لأنّ المصدرَ حالةُ القاعدة لا المصفوفة.
    final healed = await grantBookingsViewToTablesViewHoldersOnce();
    // S2.2 — مهمّةُ إقلاعٍ لتقاعد الحجوزات تُحرّر الطاولات العالقة 🟣 مرّةً. هنا
    // لا في `database_startup.dart`: هذا النداءُ هو نقطةُ إقلاعِ التنصيبات
    // المستقلّة والخادم أصلاً (محاطٌ بـ try غيرِ قاتل، ولا يعمل على العميل)،
    // وملفُّ الإقلاع عند سقف حجمِه. لا أثرَ لها خارج PicPos.
    try {
      await PicposBookingsRetirementTask(db).run();
    } catch (_) {
      // غيرُ قاتلة: لا يُعلَّم العلَمُ فتُعاد في الإقلاع التالي.
    }
    // قرار المالك 2026-11-20: `zero_cost_policy` المبذورُ `warn` ⇒ `block` مرّةً.
    try {
      await ZeroCostPolicyDefaultMigrationTask(db).run();
    } catch (_) {
      // غيرُ قاتلة: العلَمُ لا يُختم فتُعاد في الإقلاع التالي.
    }
    final fingerprint = computeRoleGrantMatrixFingerprint();
    if (await db.getSettingValue(kRoleGrantMatrixFingerprint) == fingerprint) {
      return healed;
    }
    final inserted = await grantMissingDefaults();
    await db.setSetting(kRoleGrantMatrixFingerprint, fingerprint);
    return inserted + healed;
  }

  /// يمنح `bookings_view` لكلّ دورٍ يملك `tables_view` — **مرّةً واحدة**
  /// (علَمٌ في الإعدادات)، فلا يُرَدُّ نزعُ المشغّل لاحقاً. idempotent: إدراجٌ
  /// بلا تعارض، وإعادةُ التشغيل (أو ترحيلٌ مكافئ في epoch) لا تُكرّر شيئاً.
  ///
  /// الختمُ بعد النجاح فقط؛ وغيابُ أحد الكودَين من `permissions` (لم يُزرع بعد)
  /// يترك العلَمَ بلا ختمٍ فيُعاد في الإقلاع التالي.
  ///
  /// [bookingsRetired] (افتراضُه حارسُ PicPos، S2.2): الحجوزاتُ مخفيّةٌ فلا
  /// يُمنح `bookings_view` تلقائياً، **ولا يُختم العلَمُ** — فلو عادت الحجوزاتُ
  /// لاحقاً لا يضيع المنحُ الأصليّ.
  Future<int> grantBookingsViewToTablesViewHoldersOnce({
    bool bookingsRetired = kBookingsRetired,
  }) async {
    if (bookingsRetired) return 0;
    const flag = 'bookings_view_from_tables_view_backfill_done';
    if (await db.getSettingValue(flag) == 'true') return 0;
    final source = await (db.select(db.permissions)
          ..where((p) => p.code.equals('tables_view')))
        .getSingleOrNull();
    final target = await (db.select(db.permissions)
          ..where((p) => p.code.equals('bookings_view')))
        .getSingleOrNull();
    if (source == null || target == null) return 0;
    final holders = await (db.select(db.rolePermissions)
          ..where((rp) => rp.permissionId.equals(source.id)))
        .get();
    final already = await (db.select(db.rolePermissions)
          ..where((rp) => rp.permissionId.equals(target.id)))
        .get();
    final have = {for (final r in already) r.roleId};
    var inserted = 0;
    for (final roleId in {for (final h in holders) h.roleId}) {
      if (have.contains(roleId)) continue;
      await db.into(db.rolePermissions).insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: target.id,
            ),
            onConflict: DoNothing(target: []),
          );
      inserted++;
    }
    await db.setSetting(flag, 'true');
    return inserted;
  }

  /// ⚠️ يعمل بلا تسييج — يُدرج كلَّ ما تمنحه المصفوفةُ وينقص الدور، فيدوس
  /// أيَّ نزعٍ صريحٍ من المشغّل. لزرّ «منح الصلاحيات الافتراضية» الذي يطلبه
  /// المستخدمُ بنفسه. ومسارُ الإقلاع ينادي [grantMissingDefaultsOnce].
  Future<int> grantMissingDefaults() async {
    // Plan 2026-10-23 §B.4: the warehouse roles must exist before the scan.
    await ensureWarehouseRoles(db);
    // Ensure every code referenced by the matrix is present as a
    // permissions-table row BEFORE we try to grant any.
    await db.syncAllPermissions();

    // Re-scan after the sync — perm codes that were missing may
    // now exist, and the "missing pair" set might have changed.
    final report = await scanMissingGrants();
    if (report.totalMissingPairs == 0) return 0;

    final allRoles = await db.select(db.roles).get();
    final roleIdByName = {for (final r in allRoles) r.name: r.id};
    final allPerms = await db.select(db.permissions).get();
    final permIdByCode = {for (final p in allPerms) p.code: p.id};

    int inserted = 0;
    for (final entry in report.missingByKnownRole.entries) {
      final roleId = roleIdByName[entry.key];
      if (roleId == null) continue;
      for (final code in entry.value) {
        final permId = permIdByCode[code];
        if (permId == null) continue;
        await db.into(db.rolePermissions).insert(
              RolePermissionsCompanion.insert(
                roleId: roleId,
                permissionId: permId,
              ),
              // Bare `ON CONFLICT DO NOTHING`: drift drops `insertOrIgnore` on
              // postgres, so re-granting an existing permission raised 23505
              // and aborted the rest of the grant loop for that boot.
              onConflict: DoNothing(target: []),
            );
        inserted++;
      }
    }
    return inserted;
  }
}
