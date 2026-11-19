// Opt-in real PG -> signed snapshot -> phone -> signed command -> executor host.
// This is a harness; readiness is not an approval-test pass.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';
import 'package:picpos_erp/services/admin_commands/admin_setting_keys.dart';
import 'package:picpos_erp/services/admin_commands/admin_pair_bind_store.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_signing_key.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_user_mirror.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_relay_worker.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_sync_service.dart';
import '../../test/pg_e2e/pg_world.dart';

void main() {
  test(
    'serve real round13 admin decisions until stop file',
    () async {
      expect(safePgConfig().database, 'picpos_qa_phone13_admin');
      // ignore: invalid_use_of_visible_for_testing_member (tool lives outside test/)
      DiagnosticLogger.enableTestMode();
      final dir = Directory(r'D:\qa\phone-tmp\round13_admin_real');
      final link =
          jsonDecode(File('${dir.path}/bootstrap.json').readAsStringSync())
              as Map;
      expect(link['url'], 'http://127.0.0.1:18081');
      final db = extraPg();
      addTearDown(db.close);
      final secretsFile = File('${dir.path}/desktop-secrets.json');
      final secrets = secretsFile.existsSync()
          ? Map<String, String>.from(
              jsonDecode(secretsFile.readAsStringSync()) as Map,
            )
          : <String, String>{};
      Future<String?> readSecret(String key) async => secrets[key];
      Future<void> writeSecret(String key, String value) async {
        secrets[key] = value;
        await secretsFile.writeAsString(jsonEncode(secrets));
      }

      final store = CloudLinkConfigStore(
        db,
        readSecret: readSecret,
        writeSecret: writeSecret,
      );
      final signer = await AdminSigningKey(store).load();
      final publicKey = await signer.publicKeyBase64();
      final api = CloudLinkApi(
        CloudLinkCredentials(
          baseUrl: link['url'] as String,
          linkId: link['linkId'] as String,
          secret: link['secret'] as String,
        ),
      );
      final admin = (await db.select(db.users).get()).singleWhere(
        (u) => u.username == 'admin',
      );
      expect(admin.id, 1);
      expect(admin.globalId, isNotNull);
      final mirror = AdminUserMirror(db);
      await mirror.setMobilePassword(admin.globalId!, 'PhoneAdmin#2026');
      await mirror.push(api);
      await api.pushAdminSigningKey(publicKey);
      if (await db.getSettingValue('phone13_admin_drafts') == null) {
        final accounts = await db.select(db.accounts).get();
        final debit = accounts.singleWhere((a) => a.code == '111-00006').id;
        final credit = accounts.singleWhere((a) => a.code == '4121').id;
        await db.transaction(() async {
          for (final action in ['approve', 'reject']) {
            await db.createDraftJournalEntry(
              description: 'PHONE13 $action one JOD',
              date: DateTime.now(),
              createdBy: 2,
              lines: [
                JournalLine(accountId: debit, debit: 1),
                JournalLine(accountId: credit, credit: 1),
              ],
            );
          }
          await db.setSetting('phone13_admin_drafts', 'created');
        });
      }
      final binds = AdminPairBindStore(
        readSecret: readSecret,
        writeSecret: writeSecret,
      );
      final keys = AdminDeviceKeys(db);
      final builder = AdminSnapshotBuilder(db, signer);
      Future<void> publish() async {
        final devices = await api.adminDevices();
        final result = await keys.reconcile(devices, binds);
        await keys.logAlerts(result.alerts);
        final now = DateTime.now().toUtc();
        await api.pushAdminSnapshots([
          ...await builder.approvals(now),
          await builder.adminDevices(now),
        ]);
      }

      Future<void> issue() async {
        final offer = await api.adminPairingCode(admin.globalId!);
        final code = offer['code'] as String;
        final bind = await binds.issue(
          code: code,
          userGlobalId: admin.globalId!,
        );
        final qr = CloudPairingQr.encode(
          kind: CloudPairingKind.admin,
          cloudUrl: link['url'] as String,
          code: code,
          expiresAt: DateTime.now().add(const Duration(minutes: 9)),
          desktopSigningKey: publicKey,
          bind: bind,
        );
        await File('${dir.path}/host.json').writeAsString(
          jsonEncode({
            'url': link['url'],
            'code': code,
            'qr': qr,
            'publicKey': publicKey,
            'fingerprint': await signingKeyFingerprint(publicKey),
          }),
        );
      }

      // RC1 (2f3e99e8): the kill switch is OFF unless == 'true'. Enabled
      // explicitly, for THIS round's isolated desktop DB only.
      await db.setSetting(kAdminRemoteCommandsSettingKey, 'true');
      expect(await AdminRemoteCommandsSwitch.isEnabled(db), isTrue);
      expect(await db.getSettingValue('admin_remote_commands_enabled'), 'true');
      await publish();
      await issue();
      final worker = CloudRelayWorker(
        api: api,
        executor: AdminCommandExecutor(
          db,
          null,
          () async => commandAudience(publicKey),
        ),
      );
      worker.start();
      addTearDown(worker.stop);
      final deadline = DateTime.now().add(const Duration(minutes: 65));
      while (!File('${dir.path}/stop').existsSync() &&
          DateTime.now().isBefore(deadline)) {
        final issueFile = File('${dir.path}/issue');
        if (issueFile.existsSync()) {
          issueFile.deleteSync();
          await issue();
        }
        await publish();
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    },
    timeout: Timeout.none,
    skip: Platform.environment['PHONE13_ADMIN_HOST'] != '1',
  );
}
