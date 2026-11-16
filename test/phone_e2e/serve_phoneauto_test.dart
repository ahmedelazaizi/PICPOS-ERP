// Dedicated entrypoint: same production TLS host and seed as manual rounds.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/network_service.dart';
import '../http_e2e/pg_fleet.dart' show PgFleet;
import '../pg_e2e/pg_world.dart' show extraPg, safePgConfig;
import 'serve_phone_test.dart' as seeded;

void main() {
  if (Platform.environment['PHONE_HOST'] != '1') {
    test('phone automation host is opt-in', () {}, skip: 'PHONE_HOST!=1');
    return;
  }
  if (safePgConfig().database != 'picpos_qa_phoneauto') {
    throw StateError('Only picpos_qa_phoneauto is allowed');
  }
  if (Platform.environment['PHONE_AUTO_RESUME'] != '1') {
    seeded.main();
    return;
  }
  test(
    'resume dedicated phone automation host without reseeding',
    () async {
      final dir = Directory(Platform.environment['PICPOS_DATA_DIR'] ?? '');
      expect(dir.absolute.path.startsWith(r'D:\qa\phone-tmp\'), isTrue);
      dir.createSync(recursive: true);
      PgFleet.bindEnvironment();
      HttpOverrides.global = null;
      final db = extraPg();
      addTearDown(db.close);
      expect(await db.getSettingValue('phone_qa_seeded'), isNotNull);
      final admin = (await db.select(db.users).get()).firstWhere(
        (u) => u.username == 'admin',
      );
      final branch = (await db.select(db.branches).get()).firstWhere(
        (b) => b.code == 'B1',
      );
      final network = NetworkService.instance;
      network.debugSetModeForTests(NetworkMode.server);
      expect(await network.startServer(db, port: 18443), isTrue);
      addTearDown(network.stopServer);
      Future<void> issue() async {
        final kindFile = File('${dir.path}/kind');
        final kind = kindFile.existsSync()
            ? kindFile.readAsStringSync().trim()
            : 'pos';
        expect(['pos', 'warehouse'], contains(kind));
        final offer = await network.issueLanPairingCode(
          actorUserId: admin.id,
          deviceKind: kind,
          branchId: branch.id,
        );
        expect(offer, isNotNull);
        await File('${dir.path}/host.json').writeAsString(
          jsonEncode({
            'url': 'https://127.0.0.1:18443',
            'fingerprint': network.serverCertFingerprint,
            'codes': {kind: offer!.code},
            'database': 'picpos_qa_phoneauto',
          }),
          flush: true,
        );
        // ignore: avoid_print
        print('PHONE_AUTO_HOST_READY');
      }

      await issue();
      final deadline = DateTime.now().add(const Duration(minutes: 95));
      final refresh = File('${dir.path}/issue');
      while (!File('${dir.path}/stop').existsSync() &&
          DateTime.now().isBefore(deadline)) {
        if (refresh.existsSync()) {
          refresh.deleteSync();
          await issue();
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    },
    timeout: Timeout.none,
  );
}
