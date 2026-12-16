// CON-U (3): owner decision 2026-12-16 (binding): «كاشير للبيع فقط، وكاشير
// متقدم له المرتجع». The default «كاشير» role must NOT hold pos_return,
// pos_exchange, mobile_admin_access, dashboard_access or dashboard_alerts;
// «كاشير متقدم» and «مدير فرع» keep them. Checked on the typed matrix AND on a
// freshly seeded database (the seeder is what new installs actually run).
// The decision affects NEW installs only: existing databases keep their rows.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

void main() {
  const removedFromCashier = <String>{
    Perm.posReturn,
    Perm.posExchange,
    Perm.mobileAdminAccess,
    Perm.dashboardAccess,
    Perm.dashboardAlerts,
  };

  group('matrix', () {
    test('basic cashier holds none of the five grants', () {
      final cashier = RoleGrantMatrix.defaultGrants['كاشير']!;
      for (final code in removedFromCashier) {
        expect(cashier.contains(code), isFalse,
            reason: 'كاشير must be sale-only (owner decision 2026-12-16): $code');
      }
    });

    test('basic cashier still sells (selling grants untouched)', () {
      final cashier = RoleGrantMatrix.defaultGrants['كاشير']!;
      for (final code in [
        Perm.posAccess,
        Perm.salesCreate,
        Perm.posPaymentCash,
        Perm.posShiftOpen,
        Perm.posShiftClose,
      ]) {
        expect(cashier.contains(code), isTrue, reason: code);
      }
    });

    for (final role in ['كاشير متقدم', 'مدير فرع']) {
      test('$role keeps the five grants', () {
        final grants = RoleGrantMatrix.defaultGrants[role]!;
        for (final code in removedFromCashier) {
          expect(grants.contains(code), isTrue, reason: '$role lost $code');
        }
      });
    }
  });

  group('fresh install (seeder)', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    Future<Set<String>> seededCodes(String role) async {
      final r = await (db.select(db.roles)..where((x) => x.name.equals(role)))
          .getSingle();
      return (await db.getPermissionsForRole(r.id)).map((p) => p.code).toSet();
    }

    test('seeded cashier role lacks the five grants', () async {
      final codes = await seededCodes('كاشير');
      for (final code in removedFromCashier) {
        expect(codes.contains(code), isFalse, reason: code);
      }
    });

    for (final role in ['كاشير متقدم', 'مدير فرع']) {
      test('seeded $role keeps the five grants', () async {
        final codes = await seededCodes(role);
        for (final code in removedFromCashier) {
          expect(codes.contains(code), isTrue, reason: '$role lost $code');
        }
      });
    }
  });
}
