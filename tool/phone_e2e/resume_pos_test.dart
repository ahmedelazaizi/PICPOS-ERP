// Resume the existing QA seed without changing any business data.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/network_service.dart';
import '../../test/http_e2e/pg_fleet.dart' show PgFleet;
import '../../test/pg_e2e/pg_world.dart' show extraPg, safePgConfig;

void main() {
  test('resume phone QA host with one active pairing offer', () async {
    expect(safePgConfig().database, 'picpos_qa_phone');
    final dir = Directory(Platform.environment['PICPOS_DATA_DIR'] ?? '');
    expect(dir.absolute.path.startsWith(r'D:\qa\phone-tmp\'), isTrue);
    PgFleet.bindEnvironment();
    HttpOverrides.global = null;
    final db = extraPg();
    addTearDown(db.close);
    expect(await db.getSettingValue('phone_qa_seeded'), isNotNull);
    final users = await db.select(db.users).get();
    final admin = users.firstWhere((u) => u.username == 'admin').id;
    final branch = (await db.select(db.branches).get()).firstWhere((b) => b.code == 'B1').id;
    final network = NetworkService.instance;
    network.debugSetModeForTests(NetworkMode.server);
    expect(await network.startServer(db, port: 18443), isTrue);
    addTearDown(network.stopServer);
    final kind = Platform.environment['PHONE_KIND'] ?? 'pos';
    Future<void> issue() async {
      final offer = await network.issueLanPairingCode(actorUserId: admin,
          deviceKind: kind, branchId: branch);
      expect(offer, isNotNull);
      File('${dir.path}/pos-host.json').writeAsStringSync(jsonEncode({
        'url': 'https://127.0.0.1:18443', 'code': offer!.code,
        'kind': kind, 'fingerprint': network.serverCertFingerprint,
      }));
      // ignore: avoid_print
      print('PHONE_POS_READY');
    }
    await issue();
    final stop = File('${dir.path}/pos-stop');
    final refresh = File('${dir.path}/pos-issue');
    final deadline = DateTime.now().add(const Duration(minutes: 50));
    while (!stop.existsSync() && DateTime.now().isBefore(deadline)) {
      if (refresh.existsSync()) {
        refresh.deleteSync();
        await issue();
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }, timeout: Timeout.none,
      skip: Platform.environment['PHONE_HOST'] != '1' ? 'PHONE_HOST!=1' : false);
}
