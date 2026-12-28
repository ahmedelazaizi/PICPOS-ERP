import '../../core/config/maintenance_setting_keys.dart';
import '../../data/database/database.dart';
import '../../data/providers/auth_providers.dart' show isSystemAdminRole;

/// The moment real work was declared; null while the store is still trying out.
/// A value that cannot be read as a date still counts as declared.
Future<DateTime?> productionStartedAt(AppDatabase db) async {
  final value = (await db.getSettingValue(kProductionStartedAtSettingKey))?.trim();
  if (value == null || value.isEmpty) return null;
  return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
}

/// Declares production. A second call keeps the first date. [userId] must be a
/// system administrator; the declaration is written to the activity log.
Future<DateTime> declareProductionStarted(
  AppDatabase db, {
  required int userId,
  DateTime? now,
}) =>
    db.transaction(() async {
      final already = await productionStartedAt(db);
      if (already != null) return already;
      final admin = await (db.select(db.users)..where((u) => u.id.equals(userId)))
          .getSingleOrNull();
      final role = admin?.roleId == null
          ? null
          : await (db.select(db.roles)..where((r) => r.id.equals(admin!.roleId!)))
              .getSingleOrNull();
      if (admin == null || !isSystemAdminRole(role)) {
        throw StateError('production start: not a system administrator');
      }
      final at = now ?? DateTime.now();
      await db.setSetting(kProductionStartedAtSettingKey, at.toIso8601String());
      await db.logActivity(
        userId: userId,
        userName: admin.displayName,
        action: 'production_started',
        entityType: 'settings',
        description: 'إعلان بدء التشغيل الفعلي',
      );
      return at;
    });
