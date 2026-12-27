// J1-J4: pairing + permissions, cash sale, credit sale (403), mixed payment.
// Real devices (client mode, real interceptor) -> real HTTP -> PostgreSQL.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';

import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'http_dsl.dart';
import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late PgFleet f;
  late DevicePos cashier, manager;
  setUpAll(() async {
    f = await PgFleet.build();
    cashier = DevicePos(f, f.cashier, 'cashier');
    manager = DevicePos(f, f.manager, 'manager');
  });
  tearDownAll(() => f.dispose());

  Future<Set<String>> permsOf(dynamic db, String username) async {
    final r = await db.customSelect(
        'SELECT p.code AS code FROM users u JOIN role_permissions rp ON rp.role_id=u.role_id '
        'JOIN permissions p ON p.id=rp.permission_id WHERE u.username = ?',
        variables: [Variable.withString(username)]).get();
    return {for (final x in r) x.read<String>('code')};
  }

  group('J1 pairing + login + permissions', () {
    test('both devices are paired on the PG server (kind=client, branch B1)', () async {
      final r = await f.rows('SELECT device_kind, branch_id, revoked FROM lan_paired_devices '
          "WHERE device_kind='client'");
      expect(r.length, 2);
      for (final x in r) {
        expect(x['branch_id'], f.branch1);
        expect(x['revoked'], anyOf(isFalse, 0));
      }
      expect(f.cashier.deviceId, isNot(f.manager.deviceId));
    });

    test('permission sync: manager holds pos_payment_credit, cashier does not '
        '(server AND each device DB)', () async {
      for (final db in [f.serverDb, f.cashier.db]) {
        final p = await permsOf(db, 'cashier');
        expect(p, isNot(contains('pos_payment_credit')), reason: 'cashier: no credit');
        expect(p, contains('pos_access'));
      }
      for (final db in [f.serverDb, f.manager.db]) {
        expect(await permsOf(db, 'manager'), contains('pos_payment_credit'));
      }
    });

    test('login: cashier ok, wrong password denied, manager ok', () async {
      expect(await f.signIn(f.cashier, 'cashier', kCashPw), isNotNull);
      ApiRateLimiter.reset();
      expect(await f.loginDenied(f.cashier, 'cashier', 'wrong-password-XYZ'), isTrue);
      expect(await f.signIn(f.cashier, 'cashier', kCashPw), isNotNull);
      expect(await f.signIn(f.manager, 'manager', kMgrPw), isNotNull);
    });

    test('server: bearer without a device token is refused (401)', () async {
      final p = await f.peer(f.cashier);
      final bad = LanDevice(f.main.overHttp(f.base), 'ghost-device');
      final r = await bad.get('/api/users', withSession: false);
      expect(r.status, anyOf(401, 403));
      final ok = await p.get('/api/pos-terminals', withSession: false);
      expect(ok.status, 200);
    });
  });

  group('J2 cash sale from the cashier device', () {
    test('invoice stored ONCE with the device number; journal, stock, drawer', () async {
      await f.signIn(f.cashier, 'cashier', kCashPw);
      await cashier.openShift(opening: 0);
      expect(await eventually(() async => (await f.count('shifts', 'user_id=${cashier.userId}')) > 0), isTrue);
      final shifts = await f.rows("SELECT * FROM shifts WHERE user_id=${cashier.userId}");
      expect(shifts.length, 1, reason: 'shift open reached the server');
      expect(shifts.single['status'], 'open');

      final stock0 = await f.stockOf(f.productA);
      final inv0 = await f.count('sales_invoices');
      final r = await cashier.sell(items: [cashier.lineA(qty: 3)]);
      expect(r.isSuccess, isTrue, reason: failureOf(r));
      final no = await cashier.localNumber(r);
      final srv = await cashier.serverRowOf(r);
      expect(srv, isNotNull);
      expect(srv!['invoice_number'], no, reason: 'printed == stored');
      expect(await f.count('sales_invoices'), inv0 + 1, reason: 'stored once');
      expect((srv['total'] as num).toDouble(), closeTo(300, 0.001));
      expect((srv['paid'] as num).toDouble(), closeTo(300, 0.001));
      expect(srv['payment_method'], 'cash');
      expect(srv['user_id'], cashier.userId);

      final je = await f.journalOf(['sale', 'sales_invoice'], srv['id'] as int);
      expect(je.length, 1, reason: 'one journal entry per document');
      expect((je.single['d'] as num).toDouble(),
          closeTo((je.single['c'] as num).toDouble(), 0.005));
      expect(await f.stockOf(f.productA), closeTo(stock0 - 3, 0.001));
      final mv = await f.rows("SELECT quantity FROM stock_movements "
          "WHERE reference_id=${srv['id']} AND product_id=${f.productA}");
      expect(mv, isNotEmpty);
      final cashIn = await f.num1("SELECT coalesce(sum(amount),0) FROM safe_transactions "
          "WHERE reference_id=${srv['id']} AND safe_id=${f.cashSafeId}");
      expect(cashIn, closeTo(300, 0.001), reason: 'drawer got the cash');
      // client state: local cache row carries the SAME number, queue empty
      final local = await f.cashier.db.select(f.cashier.db.salesInvoices).get();
      expect(local.where((x) => x.invoiceNumber == no).length, 1);
      expect(await cashier.outbox(), isEmpty);
      await f.checkInvariants(ctx: 'J2');
    });
  });

  group('J2b client state after a sale', () {
    test('the device copy of an accepted sale has EXACTLY the sold lines (no duplicate item rows after the pull)', () async {
      await f.signIn(f.cashier, 'cashier', kCashPw);
      final r = await cashier.sell(items: [cashier.lineA(qty: 2)]);
      expect(r.isSuccess, isTrue, reason: failureOf(r));
      await f.quiesce();
      await f.deltaPull(f.cashier, ['sales_invoices']);
      await f.quiesce();
      final srv = (await cashier.serverRowOf(r))!;
      final srvItems = await f.count('sales_invoice_items', 'invoice_id=${srv['id']}');
      final local = await f.cashier.db.getSalesInvoiceItems((r as SaleSuccess).invoiceId);
      expect(local.length, srvItems, reason: 'local lines ==  server lines; got ${local.map((i) => '${i.id}:${i.quantity}').toList()}');
      expect(local.fold<double>(0, (s, i) => s + i.quantity), 2);
    });
  });

  group('J3 credit sale: cashier denied (403), manager succeeds', () {
    test('local gate denies the cashier before any I/O', () async {
      await f.signIn(f.cashier, 'cashier', kCashPw);
      final inv0 = await f.count('sales_invoices');
      final loc0 = await cashier.localInvoices();
      final r = await cashier.sell(method: 'credit', total: 100);
      expect(r.isFailure, isTrue);
      expect(await f.count('sales_invoices'), inv0);
      expect(await cashier.localInvoices(), loc0);
      expect(await cashier.outbox(), isEmpty);
    });

    test('server 403 permission_denied:pos_payment_credit (gate bypassed): '
        'nothing queued, nothing local, nothing on server', () async {
      await f.signIn(f.cashier, 'cashier', kCashPw);
      final inv0 = await f.count('sales_invoices');
      final loc0 = await cashier.localInvoices();
      final r = await cashier.sell(method: 'credit', total: 100, preVerified: true);
      expect(r.isFailure, isTrue, reason: 'server refusal must fail the sale');
      expect(failureOf(r), contains('pos_payment_credit'),
          reason: 'message carries the permission code: ${failureOf(r)}');
      expect(permissionDeniedCodeOf(failureOf(r)), 'pos_payment_credit');
      expect(await cashier.outbox(), isEmpty, reason: 'rejected != outage');
      expect(await cashier.localInvoices(), loc0, reason: 'no local accepted copy');
      expect(await f.count('sales_invoices'), inv0);
    });

    test('manager credit sale succeeds; customer balance == ledger', () async {
      await f.signIn(f.manager, 'manager', kMgrPw);
      await manager.openShift(opening: 0);
      final bal0 = await f.num1('SELECT balance FROM parties WHERE id=${f.customerId}');
      final r = await manager.sell(method: 'credit', total: 100, items: [manager.lineA()]);
      expect(r.isSuccess, isTrue, reason: failureOf(r));
      final srv = await manager.serverRowOf(r);
      expect(srv, isNotNull);
      expect((srv!['paid'] as num).toDouble(), closeTo(0, 0.001));
      expect(srv['customer_id'], f.customerId);
      final bal1 = await f.num1('SELECT balance FROM parties WHERE id=${f.customerId}');
      expect(bal1 - bal0, closeTo(100, 0.001), reason: 'customer owes the sale');
      final je = await f.journalOf(['sale', 'sales_invoice'], srv['id'] as int);
      expect(je.length, 1);
      await f.checkInvariants(ctx: 'J3');
    });
  });

  group('J4 mixed payment', () {
    test('cashier mixed payment: 403 pos_payment_multiple, nothing stored/queued', () async {
      // RC1: the default cashier role now HOLDS pos_payment_multiple. The
      // gate is still enforced, so the owner revokes it here to prove the 403.
      final cashierRole = (await f.serverDb.getAllRoles()).firstWhere((r) => r.name == 'كاشير');
      final multiple = (await f.serverDb.getAllPermissions()).firstWhere((p) => p.code == 'pos_payment_multiple');
      await f.serverDb.setRolePermissions(cashierRole.id, [
        for (final p in await f.serverDb.getPermissionsForRole(cashierRole.id))
          if (p.id != multiple.id) p.id,
      ]);
      await f.signIn(f.cashier, 'cashier', kCashPw);
      final inv0 = await f.count('sales_invoices');
      final r = await cashier.sell(method: 'mixed', total: 100, cash: 40, bank: 60);
      expect(r.isFailure, isTrue);
      expect(failureOf(r), contains('pos_payment_multiple'));
      expect(await cashier.outbox(), isEmpty);
      expect(await f.count('sales_invoices'), inv0);
    });

    test('cash 40 + card 60 split to drawer and bank (owner granted multiple)', () async {
      await f.grant('مدير فرع', ['pos_payment_multiple']);
      await f.signIn(f.manager, 'manager', kMgrPw);
      final r = await manager.sell(
          method: 'mixed', total: 100, paid: 100, cash: 40, bank: 60);
      expect(r.isSuccess, isTrue, reason: failureOf(r));
      final srv = await manager.serverRowOf(r);
      expect(srv, isNotNull);
      expect((srv!['cash_paid'] as num).toDouble(), closeTo(40, 0.001));
      expect((srv['bank_paid'] as num).toDouble(), closeTo(60, 0.001));
      final id = srv['id'];
      // LOCK-1: the cash goes to the manager's own drawer, not the cashier's.
      final till = (await f.serverDb.userCashDrawer(manager.userId))!.id;
      expect(till, isNot(f.cashSafeId));
      expect(
          await f.num1('SELECT coalesce(sum(amount),0) FROM safe_transactions '
              'WHERE reference_id=$id AND safe_id=$till'),
          closeTo(40, 0.001));
      expect(
          await f.num1('SELECT coalesce(sum(amount),0) FROM safe_transactions '
              'WHERE reference_id=$id AND safe_id=${f.bankSafeId}'),
          closeTo(60, 0.001));
      expect((await f.journalOf(['sale', 'sales_invoice'], id as int)).length, 1);
      await f.checkInvariants(ctx: 'J4');
    });
  });
}

