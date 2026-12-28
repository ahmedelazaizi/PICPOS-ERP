// QS-د3 على PostgreSQL باتصالين مستقلّين: سندا صرفٍ من البيع السريع معاً لا
// يتجاوزان رصيدَ العميل ولا ما في الدرج، والمعرّفُ الواحد سندٌ واحد. يُتخطّى بلا
// PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط — `safePgConfig`).
@Tags(['qa'])
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/customer_refund_service.dart';
import 'package:picpos_erp/services/manager_approval_ledger.dart';
import 'package:picpos_erp/services/pos_customer_payment_rules.dart';

import 'pg_world.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN.'
      : false;

  late AppDatabase a;
  late AppDatabase b;
  late PgWorld w;

  Future<void> boot() async {
    a = await freshPg();
    w = await PgWorld.seed(a);
    b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();
  }

  Future<int> creditor(String name, double credit) async {
    final id = await a.insertParty(
        PartiesCompanion.insert(name: name, isCustomer: const Value(true)));
    await a.createReceiptVoucher(
        amount: credit,
        category: 'customer_payment',
        partyId: id,
        safeId: w.safe,
        userId: w.user);
    return id;
  }

  /// النتيجةُ أو الرفض.
  Future<Object> pay(AppDatabase db, int party, double amount, String id) async {
    try {
      return await PosCustomerPaymentRules.pay(db, (
        userId: w.user,
        partyId: party,
        safeId: w.safe,
        amount: amount,
        reason: 'تسوية رصيد',
        description: 'تسوية رصيد',
        globalId: id,
      ));
    } catch (e) {
      return e;
    }
  }

  Future<double> paid() => w.scalar(
      "SELECT coalesce(sum(amount),0) FROM safe_transactions "
      "WHERE category = 'customer_refund'");
  Future<double> drawer() =>
      w.scalar('SELECT balance FROM safes WHERE id = ${w.safe}');
  Future<double> deadlocks() => w.scalar('SELECT deadlocks FROM '
      'pg_stat_database WHERE datname = current_database()');

  const limit = Timeout(Duration(minutes: 3));

  test('credit 25.000, two payments of 15.000 at once: one succeeds',
      skip: skip, timeout: limit, () async {
    await boot();
    final c = await creditor('PG payee', 25);
    await a.createReceiptVoucher(
        amount: 75, category: 'other', safeId: w.safe, userId: w.user);
    final before = await deadlocks();
    final r = await Future.wait([pay(a, c, 15, 'x-1'), pay(b, c, 15, 'x-2')]);
    expect(r.whereType<PosPaymentResult>(), hasLength(1), reason: '$r');
    expect(r.whereType<CustomerRefundException>().single.code,
        'refund_exceeds_available');
    expect(await paid(), closeTo(15, 0.0005));
    expect((await a.getPartyById(c))!.balance, closeTo(-10, 0.0005));
    expect(await drawer(), closeTo(85, 0.0005));
    expect(await deadlocks(), before);
    await w.balanced();
  });

  test('two customers, 20.000 in the drawer, 15.000 each at once: one succeeds',
      skip: skip, timeout: limit, () async {
    await boot();
    final c1 = await creditor('PG payee 1', 25);
    final c2 = await creditor('PG payee 2', 25);
    await a.createPaymentVoucher(
        amount: 30, category: 'expense', safeId: w.safe, userId: w.user);
    expect(await drawer(), closeTo(20, 0.0005));
    final before = await deadlocks();
    final r = await Future.wait([pay(a, c1, 15, 'y-1'), pay(b, c2, 15, 'y-2')]);
    expect(r.whereType<PosPaymentResult>(), hasLength(1), reason: '$r');
    expect(r.whereType<PosPaymentRejected>().single.code, 'drawer_insufficient');
    expect(await drawer(), closeTo(5, 0.0005));
    expect(await paid(), closeTo(15, 0.0005));
    expect(await deadlocks(), before);
    await w.balanced();
  });

  test('a conditional grant: refused without an approval, and one approval '
      'pays one of two payments at once, with the approver on record',
      skip: skip, timeout: limit, () async {
    await boot();
    addTearDown(ManagerApprovalLedger.instance.clear);
    const code = PermissionCodes.customerRefund;
    final c = await creditor('PG payee', 25);
    final perm = (await a.getAllPermissions()).firstWhere((p) => p.code == code);
    final role = await a.insertRole(name: 'PG cashier, conditional');
    await a.setRolePermissions(role, [perm.id],
        modes: {perm.id: PermissionCodes.grantConditional});
    final managerRole = await a.insertRole(name: 'PG manager');
    await a.setRolePermissions(managerRole, [perm.id]);
    final manager = await a.createUser(
        username: 'pg_manager',
        password: 'pg-manager-pw-1',
        displayName: 'PG manager',
        roleId: managerRole);
    await (a.update(a.users)..where((u) => u.id.equals(w.user)))
        .write(UsersCompanion(roleId: Value(role)));

    expect(await pay(a, c, 10, 'k-0'), isA<PermissionDeniedException>());
    expect(await paid(), 0);
    ManagerApprovalLedger.instance
        .record(code, requesterId: w.user, approverId: manager);
    final r = await Future.wait([pay(a, c, 10, 'k-1'), pay(b, c, 10, 'k-2')]);
    expect(r.whereType<PosPaymentResult>(), hasLength(1), reason: '$r');
    expect(r.whereType<PermissionDeniedException>(), hasLength(1));
    expect(await paid(), closeTo(10, 0.0005));
    expect(await drawer(), closeTo(15, 0.0005));
    final approvers = await (a.select(a.fieldAuditLogs)
          ..where((l) => l.fieldKey.equals('approved_by')))
        .get();
    expect(approvers.single.newValue, contains('#$manager'));
    await w.balanced();
  });

  test('the same id from two connections at once: one voucher',
      skip: skip, timeout: limit, () async {
    await boot();
    final c = await creditor('PG payee', 25);
    final r = await Future.wait([pay(a, c, 10, 'z-1'), pay(b, c, 10, 'z-1')]);
    final done = r.whereType<PosPaymentResult>().toList();
    expect(done, hasLength(2), reason: '$r');
    expect(done.map((e) => e.voucherNumber).toSet(), hasLength(1));
    expect(await paid(), closeTo(10, 0.0005));
    expect((await a.getPartyById(c))!.balance, closeTo(-15, 0.0005));
    await w.balanced();
  });
}
