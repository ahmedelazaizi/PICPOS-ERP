import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);
  late LanHost host;
  late HostFixture fixture;
  late LanDevice pos;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((branch) => branch.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    final permissions = await host.db.getAllPermissions();
    await host.db.setRolePermissions(fixture.mgrRoleId, permissions
        .where((p) => {'pos_access', 'pos_shift_open', 'pos_shift_close'}.contains(p.code))
        .map((p) => p.id).toList());
    await giveTill(host.db, fixture.mgrId);
    final base = await host.serve();
    pos = LanDevice(host.overHttp(base), 'alert-371-device', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await pos.pair(offer.code, kind: 'pos', branchId: fixture.branch1)).status, 200);
    expect((await pos.login('mgr1', HostFixture.mgrPw)).status, 200);
  });
  tearDown(() async {
    await pos.dispose();
    await host.close();
  });

  for (final missingSafe in [true, false]) {
    test('ALERT-371 M1 response reports missing central safe: $missingSafe', () async {
      const gid = 'alert-371-shift';
      final opened = await host.direct('POST', '/api/m1/pos/shifts/open',
          {...pos.headers(), 'x-idempotency-key': 'alert-371-open'},
          jsonEncode({'globalId': gid, 'openingBalance': 0}));
      expect(opened.status, 201, reason: '$opened');
      final shift = await (host.db.select(host.db.shifts)
            ..where((s) => s.globalId.equals(gid))).getSingle();
      final start = DateTime.now().subtract(const Duration(minutes: 2));
      await (host.db.update(host.db.shifts)..where((s) => s.id.equals(shift.id)))
          .write(ShiftsCompanion(startTime: Value(start)));
      final drawer = await host.db.into(host.db.safes).insert(SafesCompanion.insert(
        name: 'Alert 371 drawer', safeType: const Value('cash'),
        branchId: Value(fixture.branch1),
      ));
      await host.db.into(host.db.safeTransactions).insert(SafeTransactionsCompanion.insert(
        voucherNumber: 'ALERT-371-M1', safeId: drawer, transactionType: 'receipt',
        category: 'sale', amount: 22.75, balanceAfter: 22.75,
        userId: Value(fixture.mgrId), createdAt: Value(start.add(const Duration(minutes: 1))),
      ));
      await host.db.adjustSafeBalance(drawer, 22.75);
      if (missingSafe) {
        await (host.db.delete(host.db.safes)..where((s) => s.name.equals(kCentralSafeName))).go();
        await host.db.setSetting('network_mode', 'client');
      }
      final closed = await host.direct('POST', '/api/m1/pos/shifts/close',
          {...pos.headers(), 'x-idempotency-key': 'alert-371-close'},
          jsonEncode({'shiftGlobalId': gid, 'actualCash': 22.75}));
      expect(closed.status, 200, reason: '$closed');
      if (missingSafe) {
        expect(closed.json['cashNotDeliveredAmount'], closeTo(22.75, 0.001));
        expect(closed.json['cashNotDeliveredReason'], isNotEmpty);
        expect((await host.db.getSafeById(drawer))!.balance, closeTo(22.75, 0.001));
      } else {
        expect(closed.json.containsKey('cashNotDeliveredAmount'), isFalse);
        expect(closed.json.containsKey('cashNotDeliveredReason'), isFalse);
      }
    });
  }
}
