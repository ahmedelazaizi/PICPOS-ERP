// LOCK-1 (owner, 2026-12-27): the phone does not collect. A Cashier phone and a
// desktop cashier claim the same `pos` code; the phone's token reaches its own
// `/api/m1/*` routes only, the desktop keeps every route it had.
import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/services/api/api_auth_middleware.dart';
import 'package:picpos_erp/services/api/lan_device_route_policy.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart';

/// What `PosSession.pair` generates: 16 random bytes as bare hex.
const _phoneId = '0f1e2d3c4b5a69788796a5b4c3d2e1f0';

void main() {
  late LanHost host;
  late HostFixture fx;

  setUp(() async {
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fx.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
  });
  tearDown(() => host.close());

  Future<LanDevice> paired(String id, {String? form}) async {
    final d = LanDevice(host.direct, id, rolesFrom: host.db);
    addTearDown(d.dispose);
    final offer = await host.issue(kind: 'pos', branchId: fx.branch1);
    final r = await d.pair(offer.code, kind: 'pos', form: form);
    expect(r.status, 200, reason: '$r');
    expect((await d.login('admin', kHostAdminPw)).status, 200);
    return d;
  }

  Future<String> storedKind(String id) async => (await host.db.customSelect(
          'SELECT device_kind AS k FROM lan_paired_devices WHERE device_id = ?',
          variables: [Variable<String>(id)]).getSingle())
      .read<String>('k');

  /// (method, path) of the desktop cashier: sale, table prices and payments.
  final desktopOnly = [
    ('POST', '/api/sales'),
    ('GET', '/api/sales'),
    ('POST', '/api/sales/return'),
    ('POST', '/api/receipts'),
    ('POST', '/api/shifts/open'),
    ('POST', '/api/shifts/close'),
    ('GET', '/api/products'),
    ('POST', '/api/settings'),
    ('POST', '/api/branches'),
    ('GET', '/api/m1/wh/desk/receipts'),
    for (final op in TableOp.values)
      (
        op.method,
        op.routePattern(forPhone: false).replaceAll(RegExp(r'<\w+>'), 'x'),
      ),
  ];

  Future<void> expectPhone(LanDevice d) async {
    for (final (method, path) in desktopOnly) {
      final r = await host.direct(
          method, path, d.headers(), method == 'GET' ? null : '{}');
      expect((r.status, r.json['error']), (403, 'device_scope'),
          reason: '$method $path: $r');
    }
    // Still a point of sale for its own routes, and still told if unpaired.
    for (final path in [
      '/api/m1/pos/shifts/current',
      '/api/m1/pos/bootstrap',
      '/api/m1/printers',
      '/api/branches',
      '/api/settings',
    ]) {
      final r = await d.get(path);
      expect(r.status, 200, reason: '$path: $r');
    }
  }

  test('a phone that says so is held to the phone routes', () async {
    await expectPhone(await paired('any-id', form: 'phone'));
    expect(await storedKind('any-id'), LanDeviceRoutePolicy.phoneKind);
  });

  test('a phone app older than the mark is known by its device id', () async {
    await expectPhone(await paired(_phoneId));
    expect(await storedKind(_phoneId), LanDeviceRoutePolicy.phoneKind);
  });

  test('a phone paired before the upgrade is closed without re-pairing',
      () async {
    final d = await paired(_phoneId);
    await host.db.customStatement(
        "UPDATE lan_paired_devices SET device_kind = 'pos' WHERE device_id = ?",
        [_phoneId]);
    final first = await d.post('/api/sales', {});
    expect((first.status, first.json['error']), (403, 'device_scope'));
    expect(await storedKind(_phoneId), LanDeviceRoutePolicy.phoneKind,
        reason: 'the first request writes the mark down');
    await expectPhone(d);
  });

  test('a desktop cashier paired with the same code loses nothing', () async {
    final id = UuidV7.generate();
    final d = await paired(id);
    expect(await storedKind(id), 'pos');
    for (final (method, path) in desktopOnly) {
      final r = await host.direct(
          method, path, d.headers(), method == 'GET' ? null : '{}');
      expect(r.json['error'], isNot('device_scope'), reason: '$method $path');
    }
    expect(await storedKind(id), 'pos');
  });

  test('the realtime channel is the desktop cashier\'s, not the phone\'s',
      () async {
    final phone = await paired(_phoneId);
    final desktop = await paired(UuidV7.generate());
    expect(
        await ApiAuthMiddleware.verifyCredential(phone.deviceToken!, phone.id),
        isFalse);
    expect(
        await ApiAuthMiddleware.verifyCredential(
            desktop.deviceToken!, desktop.id),
        isTrue);
  });

  test('the office still lists the phone as a cashier device', () async {
    await paired(_phoneId);
    final listed = (await host.pairing.listDevices()).single;
    expect((listed.deviceKind, listed.isPhone), ('pos', true));
  });

  test('every route the phone app names is open to it', () {
    final sources = [
      for (final f in Directory('mobile_pos/lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart')) f,
      for (final n in [
        'contracts',
        'device_lan_client',
        'm1_pos_client',
        'm1_tables_client',
      ])
        File('packages/picpos_api_client/lib/src/$n.dart'),
    ];
    final literal = RegExp(r"'(/api/[^'?]*)'");
    final named = <String>{
      for (final f in sources)
        for (final line in f.readAsLinesSync())
          if (!line.trimLeft().startsWith('//'))
            for (final m in literal.allMatches(line))
              m.group(1)!.replaceAll(RegExp(r'\$\{.*?\}|\$\w+'), 'x'),
    }..removeWhere((p) => p.startsWith('/api/m1/admin/')); // PicPos Admin only
    expect(named, containsAll(['/api/settings', '/api/m1/tables']));

    // Answered before the policy: public, or authorised by the token alone.
    const beforePolicy = {
      '/api/pair',
      '/api/health',
      '/api/devices/self-revoke',
    };
    for (final path in named.difference(beforePolicy)) {
      expect(
          LanDeviceRoutePolicy.allows(LanDeviceRoutePolicy.phoneKind, path,
              method: 'GET'),
          isTrue,
          reason: path);
    }
    for (final op in TableOp.values.where((o) => o.phone)) {
      final path = op
          .routePattern(forPhone: true)
          .replaceAll(RegExp(r'<\w+>'), 'x');
      expect(
          LanDeviceRoutePolicy.allows(LanDeviceRoutePolicy.phoneKind, path,
              method: op.method),
          isTrue,
          reason: path);
    }
  });
}
