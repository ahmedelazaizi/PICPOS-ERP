// v201 role grants for the new permission codes (schema_201_spec_v2 §8),
// split out of database_seeder_permissions.dart (file-size ratchet).
part of 'database.dart';

extension DatabaseSeederPermissionsV201 on AppDatabase {
  /// Inserts the 201 permission rows (names/categories from the master list) and
  /// grants the defaults to the roles the seeder just created. Fresh installs
  /// only (upgrades use [applyV201Permissions]).
  Future<void> seedV201Permissions() async {
    for (final p in PermissionCodes.masterList) {
      if (!kV201GrantsAdmin.contains(p['code'])) continue;
      await into(permissions).insert(
        PermissionsCompanion.insert(
          code: p['code']!,
          name: p['name']!,
          category: p['category']!,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }
    await grantV201RolePermissions();
  }

  /// Grants the 201 defaults ([kV201RoleGrants], shared with the role grant
  /// matrix) to the existing system roles. [only] limits it to the given codes —
  /// the upgrade path passes the new-code diff so an operator's removals of any
  /// other code are never re-granted (م-17). Idempotent (ON CONFLICT DO
  /// NOTHING). Admin is skipped for [PermissionCodes.criticalFinancialOps].
  Future<void> grantV201RolePermissions({Set<String>? only}) async {
    final permRows = await customSelect('SELECT id, code FROM permissions').get();
    final permIdByCode = {
      for (final r in permRows)
        r.data['code'] as String: (r.data['id'] as num).toInt(),
    };
    for (final entry in kV201RoleGrants.entries) {
      final roleRows = await customSelect(
        'SELECT id FROM roles WHERE name = ?',
        variables: [Variable<String>(entry.key)],
      ).get();
      for (final roleRow in roleRows) {
        final roleId = (roleRow.data['id'] as num).toInt();
        for (final code in entry.value) {
          if (only != null && !only.contains(code)) continue;
          final permId = permIdByCode[code];
          if (permId == null) continue;
          if (PermissionCodes.criticalFinancialOps.contains(code)) continue;
          await customStatement(
            'INSERT INTO role_permissions (role_id, permission_id) '
            'VALUES (?, ?) ON CONFLICT DO NOTHING',
            [roleId, permId],
          );
        }
      }
    }
  }
}
