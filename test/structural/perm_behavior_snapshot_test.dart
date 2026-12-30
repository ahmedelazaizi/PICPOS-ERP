// Perm-unification batch 3b: "zero behaviour change" proof.
//
// Compares the OUTPUT of everything batch 3b touches with the committed
// reference `test/structural/perm_behavior_snapshot.txt`, captured on the tree
// BEFORE any edit (HEAD e2e723e5):
//   * RoleGrantMatrix.defaultGrants (role order, code order) + fingerprint,
//   * the v201 grant sets (historical file, listed for completeness),
//   * the display categories (name, icon, colour, label per code, in order),
//   * knownUnenforced / picposParityGaps / kV201UnenforcedPermissionCodes,
//   * WebTablePolicy rules, screenActionCodes, strictPermissionScreens,
//     screenFigure*Codes (the other hand-kept registries),
//   * the rows planted by seedRolesAndPermissions (permissions, roles,
//     role_permissions, in insertion order) on a fresh in-memory database,
//   * the role_permissions rows planted by the PostgreSQL seeder code path
//     (seedInitialDataPostgresAtomic) run on the same engine over an empty
//     role_permissions table.
//
// Any difference fails. To re-capture (ONLY with an explicit decision):
//   PERM_SNAPSHOT_WRITE=1 flutter test test/structural/perm_behavior_snapshot_test.dart
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/financial_figures_access.dart';
import 'package:picpos_erp/core/permissions/permission_categories.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/permission_enforcement_registry.dart';
import 'package:picpos_erp/core/permissions/permission_master_entries_v201.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix_v201.dart';
import 'package:picpos_erp/core/permissions/screen_access_resolver.dart';
import 'package:picpos_erp/core/permissions/web_table_policy.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

const _snapshotPath = 'test/structural/perm_behavior_snapshot.txt';
// CON-U: re-captured on purpose for the owner decision 2026-12-16 («كاشير للبيع
// فقط، وكاشير متقدم له المرتجع»): the «كاشير» role lost 5 grants (24 -> 19) in the
// matrix and in both seeders, so the fingerprint and the cashier rows moved.
// DEC-1: `tables_pos_access` joined category[delivery] on purpose (owner decision
// 28-12): the roles screen had no box for the code that opens and closes tables.
// Report center (owner decision 28-12): three codes added for the admin only, and
// every role with `reports_view` got the codes its reports now ask for
// (`grantReportCodesToViewersOnce`); the matrix and its fingerprint did not move.
const _goldenFingerprint =
    '2cc0cc156d882400f30b0bb52b1b3b7153608dc5b932099d2ee467d6aff8ba22';

void _list(StringBuffer b, String title, Iterable<Object?> items) {
  final l = items.toList();
  b.writeln('## $title (${l.length})');
  for (var i = 0; i < l.length; i++) {
    b.writeln('$i\t${l[i]}');
  }
}

Future<List<String>> _roleGrantRows(AppDatabase db) async {
  final rows = await db.customSelect(
    'SELECT r.name AS role, p.code AS code FROM role_permissions rp '
    'JOIN roles r ON r.id = rp.role_id '
    'JOIN permissions p ON p.id = rp.permission_id ORDER BY rp.rowid',
  ).get();
  return [for (final r in rows) '${r.read<String>('role')}\t${r.read<String>('code')}'];
}

Future<String> _buildSnapshot() async {
  final b = StringBuffer();

  // ── 1. role grant matrix ─────────────────────────────────────────────────
  b.writeln('# ROLE GRANT MATRIX');
  b.writeln('fingerprint\t${computeRoleGrantMatrixFingerprint()}');
  b.writeln('fingerprintSettingKey\t$kRoleGrantMatrixFingerprint');
  b.writeln('kWarehouseClerkRole\t$kWarehouseClerkRole');
  b.writeln('kWarehouseSupervisorRole\t$kWarehouseSupervisorRole');
  for (final e in RoleGrantMatrix.defaultGrants.entries) {
    _list(b, 'defaultGrants[${e.key}]', e.value);
  }
  _list(b, 'knownRoleNames', RoleGrantMatrix.knownRoleNames);

  b.writeln('# V201 GRANT SETS');
  _list(b, 'kV201SeededCodes', kV201SeededCodes);
  _list(b, 'kV201GrantsAdmin', kV201GrantsAdmin);
  _list(b, 'kV201GrantsBranchManager', kV201GrantsBranchManager);
  _list(b, 'kV201GrantsAdvancedCashier', kV201GrantsAdvancedCashier);
  _list(b, 'kV201GrantsAccountant', kV201GrantsAccountant);
  _list(b, 'kV201GrantsWarehouseManager', kV201GrantsWarehouseManager);
  _list(b, 'kV201GrantsStockKeeper', kV201GrantsStockKeeper);
  _list(b, 'kV201GrantsOnUpgradeAlso', kV201GrantsOnUpgradeAlso);
  for (final e in kV201RoleGrants.entries) {
    _list(b, 'kV201RoleGrants[${e.key}]', e.value);
  }

  // ── 2. display categories ────────────────────────────────────────────────
  b.writeln('# DISPLAY CATEGORIES');
  for (final e in permissionCategories.entries) {
    final c = e.value;
    b.writeln('category\t${e.key}\tname=${c.name}'
        '\ticon=${c.icon.codePoint}/${c.icon.fontFamily}/${c.icon.fontPackage}'
        '\tcolor=${c.color.toARGB32()}');
    _list(b, 'category[${e.key}].permissions',
        c.permissions.entries.map((p) => '${p.key}\t${p.value}'));
  }
  _list(b, 'visiblePermissionCategories.keys',
      visiblePermissionCategories().keys);

  // ── 3. enforcement registries ────────────────────────────────────────────
  b.writeln('# ENFORCEMENT REGISTRIES');
  _list(b, 'knownUnenforced', PermissionEnforcementRegistry.knownUnenforced);
  _list(b, 'picposParityGaps', PermissionEnforcementRegistry.picposParityGaps);
  _list(b, 'kV201UnenforcedPermissionCodes', kV201UnenforcedPermissionCodes);

  // ── 4. other hand-kept registries ────────────────────────────────────────
  b.writeln('# SCREEN / FIGURE / WEB-TABLE REGISTRIES');
  _list(b, 'strictPermissionScreens',
      strictPermissionScreens.map((s) => s.name));
  for (final e in screenActionCodes.entries) {
    _list(b, 'screenActionCodes[${e.key.name}]', e.value);
  }
  for (final e in screenFigurePermissionCodes.entries) {
    _list(b, 'screenFigurePermissionCodes[${e.key.name}]', e.value);
  }
  for (final e in screenFigureAllOfCodes.entries) {
    _list(b, 'screenFigureAllOfCodes[${e.key.name}]', e.value);
  }
  for (final s in ScreenId.values) {
    b.writeln('screenPermissionSet[${s.name}]\t'
        '${screenPermissionSet(s, null).toList()}');
  }
  for (final e in WebTablePolicy.rules.entries) {
    b.writeln('webTable\t${e.key}\t${e.value.access.name}'
        '\t${e.value.anyOf.toList()}');
  }
  _list(b, 'forbiddenTables', WebTablePolicy.forbiddenTables);

  // ── 5. seeds: SQLite path (seedRolesAndPermissions + boot) ───────────────
  final db = AppDatabase.forTesting();
  try {
    b.writeln('# SEED: SQLite path (fresh in-memory database)');
    final perms = await db.customSelect(
      'SELECT id, code, name, category FROM permissions ORDER BY id',
    ).get();
    _list(b, 'permissions(id,code,name,category)', [
      for (final r in perms)
        '${r.read<int>('id')}\t${r.read<String>('code')}'
            '\t${r.read<String>('name')}\t${r.read<String>('category')}',
    ]);
    final roles = await db.customSelect(
      'SELECT id, name, description, is_system_role FROM roles ORDER BY id',
    ).get();
    _list(b, 'roles(id,name,description,is_system_role)', [
      for (final r in roles)
        '${r.read<int>('id')}\t${r.read<String>('name')}'
            '\t${r.read<String?>('description')}\t${r.data['is_system_role']}',
    ]);
    _list(b, 'role_permissions(role,code) in insertion order',
        await _roleGrantRows(db));
  } finally {
    await db.close();
  }

  // ── 6. seeds: PostgreSQL seeder code path on the in-memory engine ────────
  final pg = AppDatabase.forTesting();
  try {
    await pg.customSelect('SELECT 1').get(); // force creation + boot seeding
    await pg.customStatement('DELETE FROM role_permissions');
    await pg.seedInitialDataPostgresAtomic();
    b.writeln('# SEED: PostgreSQL seeder code path (empty role_permissions)');
    _list(b, 'role_permissions(role,code) in insertion order',
        await _roleGrantRows(pg));
  } finally {
    await pg.close();
  }
  return b.toString();
}

String _norm(String s) => s.replaceAll('\r\n', '\n');

void main() {
  // شاشاتُ «الكاملة»: الافتراضيُّ في الاختبارات «لايت».
  setUpAll(() => EffectiveEdition.debugOverride = 'full');
  tearDownAll(() => EffectiveEdition.debugOverride = null);
  test('the grant matrix fingerprint is still the golden value', () {
    expect(computeRoleGrantMatrixFingerprint(), _goldenFingerprint);
  });

  test('permission outputs equal the committed pre-3b snapshot', () async {
    final now = _norm(await _buildSnapshot());
    final file = File(_snapshotPath);
    if (Platform.environment['PERM_SNAPSHOT_WRITE'] == '1') {
      file.writeAsStringSync(now);
      return;
    }
    expect(file.existsSync(), isTrue, reason: '$_snapshotPath is missing');
    final golden = _norm(file.readAsStringSync());
    if (golden != now) {
      final g = golden.split('\n');
      final n = now.split('\n');
      final diffs = <String>[];
      final len = g.length > n.length ? g.length : n.length;
      for (var i = 0; i < len && diffs.length < 25; i++) {
        final a = i < g.length ? g[i] : '<eof>';
        final c = i < n.length ? n[i] : '<eof>';
        if (a != c) diffs.add('line ${i + 1}: golden="$a" now="$c"');
      }
      fail('behaviour snapshot differs (${g.length} vs ${n.length} lines):\n'
          '${diffs.join('\n')}');
    }
  });

  test('the snapshot covers every role and a non-trivial seed', () {
    final text = _norm(File(_snapshotPath).readAsStringSync());
    expect(text, contains('fingerprint\t$_goldenFingerprint'));
    for (final role in RoleGrantMatrix.defaultGrants.keys) {
      expect(text, contains('defaultGrants[$role]'));
    }
    expect(PermissionCodes.masterList, isNotEmpty);
    expect(text, contains('# SEED: SQLite path'));
    expect(text, contains('# SEED: PostgreSQL seeder code path'));
  });
}
