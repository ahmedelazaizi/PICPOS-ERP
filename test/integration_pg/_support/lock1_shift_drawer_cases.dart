// LOCK-1 (owner, 2026-12-27): no shift for a user who must have a drawer and has
// none. Same cases on SQLite and PostgreSQL.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/user_cash_drawer_providers.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

const lock1Message =
    'لا يوجد صندوق مخصّص لك: اطلب من المدير تخصيصه من إدارة الصناديق ← صناديق المستخدمين';

void defineShiftDrawerCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ApiDataHandler data;
  late int manager, cashier, clerk;

  Future<int> user(String name, List<String> codes) async {
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: name, isSystemRole: const Value(false)));
    for (final code in codes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(role, p.id);
    }
    return db.createUser(
        username: name, password: 'pw-$name-1', displayName: name, roleId: role);
  }

  setUp(() async {
    db = await open();
    await db.syncDefaultAccounts();
    data = ApiDataHandler(db, {});
    const till = [PermissionCodes.posShiftOpen, PermissionCodes.posShiftClose];
    manager = await user('l1-mgr', [...till, PermissionCodes.treasuryManage]);
    cashier = await user('l1-cashier', till);
    clerk = await user('l1-clerk', const []);
  });
  tearDown(close);

  Future<(int, Map<String, dynamic>)> call(
      int session, Future<Response> Function(Request) route, Object body,
      {String method = 'POST'}) async {
    final r = await route(Request(method, Uri.parse('http://localhost/api/l1'),
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: session}));
    return (
      r.statusCode,
      jsonDecode(await r.readAsString()) as Map<String, dynamic>
    );
  }

  Future<int> shiftCount() async => (await db.select(db.shifts).get()).length;

  /// A shift as the version before this rule wrote it.
  Future<int> oldOpenShift(String gid) =>
      db.into(db.shifts).insert(ShiftsCompanion.insert(
          userId: cashier,
          startTime: DateTime.now().subtract(const Duration(hours: 1)),
          status: 'open',
          openingBalance: const Value(0),
          globalId: Value(gid)));

  test('the service refuses with the sentence and writes nothing', () async {
    await expectLater(
        db.openShift(cashier, 10),
        throwsA(isA<CashDrawerException>()
            .having((e) => e.code, 'code', 'cash_drawer_required')
            .having((e) => e.message, 'message', lock1Message)));
    expect(await shiftCount(), 0);

    await db.createUserCashDrawer(userId: cashier, actorUserId: manager);
    await db.openShift(cashier, 10);
    expect(await db.getCurrentOpenShift(cashier), isNotNull);
  });

  test('a new install: the first administrator and a treasury manager open',
      () async {
    await db.openShift(1, 0);
    await db.openShift(manager, 0);
    expect(await shiftCount(), 2);
  });

  test('the main refuses a client device, then accepts after the assignment',
      () async {
    final request = {
      'userId': cashier,
      'openingBalance': 5,
      'globalId': 'l1-open',
    };
    final (status, refused) =
        await call(cashier, data.postOpenShift, request);
    expect((status, refused['code'], refused['error']),
        (422, 'cash_drawer_required', lock1Message));
    expect(await shiftCount(), 0);

    final (assigned, _) = await call(
        manager, (r) => data.putUserCashDrawer(r, '$cashier'), {'create': true},
        method: 'PUT');
    expect(assigned, 200);
    final (again, opened) = await call(cashier, data.postOpenShift, request);
    expect(again, 200, reason: '$opened');
    expect((await db.getCurrentOpenShift(cashier))!.globalId, 'l1-open');
  });

  test('a shift already open goes on and closes', () async {
    final id = await oldOpenShift('l1-old');
    final (status, answer) =
        await call(cashier, data.postOpenShift, {'userId': cashier});
    expect((status, answer['shiftId']), (200, id),
        reason: 'the main names the shift that is open: $answer');
    final (closed, result) = await call(cashier, data.postCloseShift,
        {'shiftGlobalId': 'l1-old', 'userId': cashier, 'actualCash': 0});
    expect(closed, 200, reason: '$result');
    expect(await db.getCurrentOpenShift(cashier), isNull);
    await expectLater(
        db.openShift(cashier, 0), throwsA(isA<CashDrawerException>()));
  });

  test('a close whose open never arrived still reaches the main', () async {
    final (status, result) = await call(cashier, data.postCloseShift, {
      'shiftGlobalId': 'l1-device-only',
      'userId': cashier,
      'openingBalance': 0,
      'actualCash': 0,
      'openedAt': DateTime.now()
          .subtract(const Duration(hours: 2))
          .toIso8601String(),
    });
    expect(status, 200, reason: '$result');
    final row = (await db.select(db.shifts).get()).single;
    expect((row.globalId, row.status), ('l1-device-only', 'closed'));
  });

  test('a refused close of a shift the main never had leaves no open shift',
      () async {
    await db.setSetting('pos_shift_critical_threshold', '1');
    final request = {
      'shiftGlobalId': 'l1-refused',
      'userId': cashier,
      'openingBalance': 0,
      'actualCash': 5000,
    };
    final (status, result) =
        await call(cashier, data.postCloseShift, request);
    expect((status, result['error']), (422, 'variance_approval_required'));
    expect(await shiftCount(), 0,
        reason: 'otherwise a cashier without a drawer has an open shift');
    final (again, closed) = await call(
        cashier, data.postCloseShift, {...request, 'actualCash': 0});
    expect(again, 200, reason: '$closed');
    expect((await db.select(db.shifts).get()).single.status, 'closed');
  });

  // The other close tests now run with an assigned drawer; this is the fallback.
  test('a treasury manager without a drawer: the shortage hits the branch safe',
      () async {
    final branch = await db.createBranch(name: 'L1 branch', code: 'L1');
    final safe = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'L1 branch safe',
        safeType: const Value('cash'),
        branchId: Value(branch)));
    final shift = await db.openShift(manager, 0, branchId: branch);
    await db.createReceiptVoucher(
        amount: 100, category: 'sales', safeId: safe, userId: manager);
    await db.closeShiftWithAudit(shift, 90);

    final variances = await (db.select(db.safeTransactions)
          ..where((t) => t.category.equals('shift_variance')))
        .get();
    expect([for (final v in variances) (v.safeId, v.transactionType, v.amount)],
        [(safe, 'payment', 10.0)]);
    expect((await db.getSafeById(safe))!.balance, closeTo(0, 0.001),
        reason: 'the counted 90 went to the main safe');
    expect((await db.getCentralSafe())!.balance, closeTo(90, 0.001));
  });
  test('the manager is told about those who need a drawer, no one else',
      () async {
    final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    Future<List<int>> missing() async {
      container.invalidate(usersMissingDrawerProvider);
      final sub = container.listen(usersMissingDrawerProvider, (_, _) {});
      final rows = await container.read(usersMissingDrawerProvider.future);
      sub.close();
      return [for (final r in rows) r.userId];
    }

    expect(await missing(), [cashier],
        reason: 'not the clerk $clerk, not the manager, not the admin');
    await db.createUserCashDrawer(userId: cashier, actorUserId: manager);
    expect(await missing(), isEmpty);
  });
}
