// CASH-2: a manager-password prompt is passed by who holds the permission of
// that very operation, by the system administrator or by the dedicated manager
// password — never by a role merely because it is a built-in one.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart'
    show adminPasswordServiceProvider;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/screens/purchases/purchase_invoices_controller.dart';
import 'package:picpos_erp/presentation/screens/sales_invoices_controller.dart';

import 'package:picpos_erp/services/api/server_login_throttle.dart';
import 'package:picpos_erp/services/manager_approval_ledger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../scenarios/scenario_world.dart';
import '../helpers/shift_drawer_fixture.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.user);
  final UserWithRole user;
  @override
  AuthState build() => AuthState(isAuthenticated: true, userWithRole: user);
}

class _Desk {
  _Desk(this.w, this.screen);
  final ScenarioWorld w;
  final ProviderContainer screen;

  static const cards = {
    'كاشير': 'cashier-7711',
    'مخزني': 'store-7712',
    'محاسب': 'books-7713',
    'مدير مالي': 'finance-7714',
    'مدير النظام': 'admin-7715',
    'c2 deleter': 'deleter-7716',
  };

  /// One user of every built-in role, one holder of both delete permissions;
  /// [signedIn] is at the screen.
  static Future<_Desk> create({String signedIn = 'كاشير'}) async {
    final w = await ScenarioWorld.create(openShift: false);
    final db = w.db;
    final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'c2 deleter', isSystemRole: const Value(false)));
    for (final code in [
      PermissionCodes.salesDelete,
      PermissionCodes.purchasesDelete
    ]) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    late UserWithRole session;
    for (final MapEntry(key: name, value: password) in cards.entries) {
      final role = await (db.select(db.roles)..where((r) => r.name.equals(name)))
          .getSingle();
      final id = await db.createUser(
          username: password.split('-').first,
          password: password,
          displayName: name,
          roleId: role.id);
      if (name == signedIn) {
        session = UserWithRole(
            user: await (db.select(db.users)..where((u) => u.id.equals(id)))
                .getSingle(),
            role: role);
      }
    }
    final screen = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider
          .overrideWith((ref) => w.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _SignedIn(session)),
    ]);
    addTearDown(() async {
      // The invoice lists keep refreshing after the call under test returns.
      await Future<void>.delayed(const Duration(seconds: 2));
      screen.dispose();
      await w.dispose();
    });
    return _Desk(w, screen);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Process-wide: a wrong try and an approval outlive the test's database.
    ServerLoginThrottle.reset();
    ManagerApprovalLedger.instance.clear();
  });

  test('sales: only a holder of sales_delete or the administrator', () async {
    final desk = await _Desk.create();
    final c = desk.screen.read(salesInvoicesControllerProvider.notifier);
    final passed = [
      for (final MapEntry(:key, :value) in _Desk.cards.entries)
        if (await c.verifyAdminPassword(value)) key,
    ];
    expect(passed, ['مدير النظام', 'c2 deleter']);
    expect(await c.verifyAdminPassword('nobody-1'), isFalse);
  });

  test('purchases: only a holder of purchases_delete or the administrator',
      () async {
    final desk = await _Desk.create();
    final c = desk.screen.read(purchaseInvoicesControllerProvider.notifier);
    final passed = [
      for (final MapEntry(:key, :value) in _Desk.cards.entries)
        if (await c.verifyAdminPassword(value)) key,
    ];
    expect(passed, ['مدير النظام', 'c2 deleter']);
  });

  test('the dedicated manager password still passes both', () async {
    final desk = await _Desk.create();
    await desk.screen
        .read(adminPasswordServiceProvider)
        .setPassword('manager-only-55');
    expect(
        await desk.screen
            .read(salesInvoicesControllerProvider.notifier)
            .verifyAdminPassword('manager-only-55'),
        isTrue);
    expect(
        await desk.screen
            .read(purchaseInvoicesControllerProvider.notifier)
            .verifyAdminPassword('manager-only-55'),
        isTrue);
  });

  test('a cashier card does not cancel the sale a deleter has on screen',
      () async {
    final desk = await _Desk.create();
    final product = await desk.w.addProduct('C2-M', stock: 5);
    final customer = await desk.w.addCustomer('c2');
    final sale = await desk.w.sell([desk.w.line(product, 1, 100)],
        customerId: customer, method: 'credit');
    final c = desk.screen.read(salesInvoicesControllerProvider.notifier);

    expect(await c.verifyAdminPassword(_Desk.cards['كاشير']!), isFalse);
    await expectLater(c.deleteInvoice(sale.invoiceId!, 'n', 100),
        throwsA(isA<PermissionDeniedException>()));
    expect(await c.verifyAdminPassword(_Desk.cards['c2 deleter']!), isTrue);
    await c.deleteInvoice(sale.invoiceId!, 'n', 100);
    expect((await desk.w.db.getSalesInvoiceById(sale.invoiceId!))?.status,
        anyOf(isNull, 'voided'));
  });

  test('closing a shift asks for pos_shift_close, whatever the method',
      () async {
    for (final method in ['normal', 'admin_password', 'msr_card']) {
      final desk = await _Desk.create();
      final db = desk.w.db;
      final cashier = desk.screen.read(authProvider).user!.id;
      await giveTill(db, cashier);
      await db.openShift(cashier, 100);
      desk.screen.listen(posClosingControllerProvider, (_, _) {});
      for (var i = 0; i < 200; i++) {
        if (!desk.screen.read(posClosingControllerProvider).isLoading) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final c = desk.screen.read(posClosingControllerProvider.notifier);
      c.updateActualCash(100);
      Future<Object?> close(String secret) async {
        c.setClosingMethod(method);
        try {
          return await c.handleClosing(
              printReport: false, password: secret, cardCode: secret);
        } catch (e) {
          return e;
        }
      }

      expect(await close(_Desk.cards['مخزني']!), isNot(true),
          reason: '$method: a storekeeper has no shift permission');
      expect((await db.getCurrentOpenShift(cashier)), isNotNull,
          reason: method);
      // The cashier is not locked out of closing the own shift.
      expect(await close(_Desk.cards['كاشير']!), true, reason: method);
      expect((await db.getCurrentOpenShift(cashier)), isNull, reason: method);
    }
  });

  test('no prompt reads "built-in role" as "manager"', () {
    // `isSystemRole` is true for the cashier, storekeeper and accountant too;
    // it means something only next to the administrator's name.
    final wrong = <String>[];
    for (final path in [
      'lib/app_main_screen_dialogs.dart',
      'lib/presentation/shell/app_shell.dart',
      'lib/presentation/pos/providers/pos_closing_controller.dart',
      'lib/presentation/screens/sales_invoices_controller.dart',
      'lib/presentation/screens/purchases/purchase_invoices_controller.dart',
      'lib/presentation/settings_picpos/screens/admin_home_settings_picpos.dart',
    ]) {
      for (final line in File(path).readAsLinesSync()) {
        if (line.trimLeft().startsWith('//')) continue;
        if (line.contains('isSystemRole')) wrong.add('$path: ${line.trim()}');
      }
    }
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });
}
