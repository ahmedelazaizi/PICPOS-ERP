@Tags(['qa', 'p0'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('RC1 fresh roles and additive fingerprint upgrade grant phone payments/returns, never cashier credit', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final roles = await db.getAllRoles();
    final permissions = await db.getAllPermissions();
    final transfer = permissions.firstWhere((p) => p.code == 'pos_payment_transfer');
    for (final name in ['كاشير', 'كاشير متقدم', 'مدير فرع']) {
      final role = roles.firstWhere((r) => r.name == name);
      final held = (await db.getPermissionsForRole(role.id)).map((p) => p.code).toSet();
      expect(held, containsAll({'pos_payment_card', 'pos_payment_transfer', 'pos_payment_multiple'}));
      // Owner 2026-11-15: sales_return_create is NOT a basic-cashier default.
      expect(held.contains('sales_return_create'), name != 'كاشير', reason: name);
      expect(held.contains('pos_payment_credit'), name == 'مدير فرع');
    }
    final cashier = roles.firstWhere((r) => r.name == 'كاشير');
    await (db.delete(db.rolePermissions)..where((r) =>
      r.roleId.equals(cashier.id) & r.permissionId.equals(transfer.id))).go();
    await db.setSetting(kRoleGrantMatrixFingerprint, 'pre-phone-rc1');
    final service = RoleGrantPreflightService(db);
    expect(await service.grantMissingDefaultsOnce(), greaterThanOrEqualTo(1));
    expect((await db.getPermissionsForRole(cashier.id)).map((p) => p.code), contains('pos_payment_transfer'));
    await (db.delete(db.rolePermissions)..where((r) =>
      r.roleId.equals(cashier.id) & r.permissionId.equals(transfer.id))).go();
    await service.grantMissingDefaultsOnce();
    expect((await db.getPermissionsForRole(cashier.id)).map((p) => p.code), isNot(contains('pos_payment_transfer')),
      reason: 'after upgrade, an explicit owner revocation survives the next boot');
  });
}
