import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/providers/auth_providers.dart' show isSystemAdminRole;
import '../admin/data_wipe_service.dart';

/// The door of the maintenance tool: only a system administrator of the opened
/// database gets the operations, and they are recorded under that name.
class MaintenanceAccess {
  MaintenanceAccess(this._db, {this.backup = backupBeforeMaintenance});

  final AppDatabase _db;
  final MaintenanceBackup backup;

  /// Each wrong password makes the next answer slower.
  int _failures = 0;

  /// Returns the operations, or the reason for the refusal.
  Future<(DataWipeService?, String?)> signIn(
      String username, String password) async {
    final found = await _db.authenticateUser(username.trim(), password);
    if (found == null || found.user.deletedAt != null) {
      _failures++;
      await Future<void>.delayed(Duration(seconds: _failures.clamp(1, 30)));
      return (null, tr('اسم المستخدم أو كلمة المرور غير صحيحة'));
    }
    if (!isSystemAdminRole(found.role)) {
      return (null, tr('الأداة لمدير النظام فقط'));
    }
    return (
      DataWipeService(_db,
          userId: found.user.id,
          userName: found.user.displayName,
          backup: backup),
      null,
    );
  }
}
