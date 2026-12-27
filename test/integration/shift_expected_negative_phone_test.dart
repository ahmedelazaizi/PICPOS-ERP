// العيب 376: مسار الهاتف `/api/m1/pos/shifts/close` يرفض الإغلاق العادي لوردية
// متوقعها النقدي سالب (409 shift_expected_negative) قبل أي كتابة؛ الوردية تبقى
// مفتوحة بلا عملية إغلاق؛ والمتوقع الصفر والموجب يمرّان.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

const _message =
    'المتوقع في هذه الوردية سالب (مرتجعات نقدية فاقت المقبوض). '
    'لا تُغلق من هنا: يغلقها المدير بالإغلاق القسري مع سبب';

void main() {
  late LanHost host;
  late HostFixture fixture;
  late LanDevice pos;
  var serial = 0;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    final permissions = await host.db.getAllPermissions();
    await host.db.setRolePermissions(
      fixture.mgrRoleId,
      permissions
          .where(
            (p) => {'pos_access', 'pos_shift_open', 'pos_shift_close'}
                .contains(p.code),
          )
          .map((p) => p.id)
          .toList(),
    );
    await giveTill(host.db, fixture.mgrId);
    pos = LanDevice(host.direct, 'neg-expected-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect(
      (await pos.pair(offer.code, kind: 'pos', branchId: fixture.branch1))
          .status,
      200,
    );
    expect((await pos.login('mgr1', HostFixture.mgrPw)).status, 200);
  });
  tearDown(() async {
    await pos.dispose();
    await host.close();
  });

  Future<String> open() async {
    final gid = 'neg-shift-${serial++}';
    final r = await host.direct(
      'POST',
      '/api/m1/pos/shifts/open',
      {...pos.headers(), 'x-idempotency-key': 'open-$gid'},
      jsonEncode({'globalId': gid, 'openingBalance': 0}),
    );
    expect(r.status, 201, reason: '$r');
    return gid;
  }

  Future<ApiResp> close(String gid, double actual) => host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': 'close-${serial++}'},
        jsonEncode({'shiftGlobalId': gid, 'actualCash': actual}),
      );

  /// يُرجع بدء الوردية ساعةً للخلف ويضيف حركة نقدية على الدرج.
  Future<void> addDrawerMove(String gid, String type, double amount) async {
    final shift = await (host.db.select(host.db.shifts)
          ..where((s) => s.globalId.equals(gid)))
        .getSingle();
    final start = DateTime.now().subtract(const Duration(hours: 1));
    await (host.db.update(host.db.shifts)..where((s) => s.id.equals(shift.id)))
        .write(ShiftsCompanion(startTime: Value(start)));
    final safe = await host.db.getDefaultSafeByType('cash');
    final safeId = safe?.id ??
        await host.db.into(host.db.safes).insert(
              SafesCompanion.insert(
                name: 'drawer',
                safeType: const Value('cash'),
              ),
            );
    await host.db.into(host.db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: 'NEG-${serial++}',
            safeId: safeId,
            transactionType: type,
            category: type == 'payment' ? 'sales_return' : 'sale',
            amount: amount,
            balanceAfter: 0,
            userId: Value(shift.userId),
            createdAt: Value(start.add(const Duration(minutes: 5))),
          ),
        );
  }

  Future<Shift> row(String gid) => (host.db.select(host.db.shifts)
        ..where((s) => s.globalId.equals(gid)))
      .getSingle();

  Future<int> closeOps(String gid) async => (await host.db.customSelect(
        "SELECT COUNT(*) AS n FROM m1_pos_shift_operations WHERE shift_global_id = ? AND operation_type = 'close'",
        variables: [Variable<String>(gid)],
      ).getSingle())
          .data['n'] as int;

  test('expected -10 is refused with 409; shift open, no close operation, then 0 passes',
      () async {
    final gid = await open();
    await addDrawerMove(gid, 'payment', 10);

    final refused = await close(gid, 0);
    expect(refused.status, 409, reason: '$refused');
    expect(refused.json['error'], 'shift_expected_negative');
    expect(refused.json['message'], _message);
    expect(refused.json['expectedCash'], -10);
    final s = await row(gid);
    expect(s.status, 'open');
    expect(s.endTime, isNull);
    expect(s.expectedCash, isNull);
    expect(await closeOps(gid), 0);

    // expected becomes exactly 0: the ordinary close is allowed again.
    await addDrawerMove(gid, 'receipt', 10);
    final ok = await close(gid, 0);
    expect(ok.status, 200, reason: '$ok');
    expect((await row(gid)).status, 'closed');
  });

  test('positive expected closes', () async {
    final gid = await open();
    await addDrawerMove(gid, 'receipt', 20);
    final ok = await close(gid, 20);
    expect(ok.status, 200, reason: '$ok');
    expect(ok.json['expectedCash'], 20);
  });
}
