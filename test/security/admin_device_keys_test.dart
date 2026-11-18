// S3 (admin_security_plan §5.1, §8): the desktop is the judge of a phone's
// device key. A key is trusted only through a valid `bindProof` (QR v2, from a
// secret the cloud never sees) or an explicit fingerprint confirmation; a
// malicious cloud can neither register nor replace a key, and a local
// revocation holds even if the cloud keeps reporting the device as active.
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';
import 'package:picpos_erp/services/admin_commands/admin_pair_bind_store.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';

void main() {
  late AppDatabase db;
  late Map<String, String> secrets;
  late DateTime clock;
  late AdminPairBindStore binds;
  late AdminDeviceKeys keys;

  const user = 'u-owner';
  const code = 'ABCDEFGH';

  setUp(() {
    db = AppDatabase.forTesting();
    secrets = {};
    clock = DateTime.utc(2026, 11, 17, 10);
    binds = AdminPairBindStore(
      readSecret: (k) async => secrets[k],
      writeSecret: (k, v) async => secrets[k] = v,
      now: () => clock,
    );
    keys = AdminDeviceKeys(db, now: () => clock);
  });
  tearDown(() => db.close());

  Future<String> newPhoneKey([int seed = 1]) async =>
      PayloadSigner.fromSeed(List<int>.generate(32, (i) => seed * 7 + i)).then((s) => s.publicKeyBase64());

  /// What the cloud lists for a phone that paired with [bind] (QR v2).
  Future<Map<String, dynamic>> qrDevice(String deviceId, String bind, String pub, {String? forCode, String? gid}) async => {
    'deviceId': deviceId,
    'userGlobalId': gid ?? user,
    'devicePublicKey': pub,
    'deviceKeyProof': computeBindProof(bind: bind, deviceId: deviceId, devicePublicKey: pub, cloudCode: forCode ?? code),
    'deviceKeySetAt': clock.millisecondsSinceEpoch,
    'revoked': false,
  };

  Map<String, dynamic> manualDevice(String deviceId, String pub) => {
    'deviceId': deviceId,
    'userGlobalId': user,
    'devicePublicKey': pub,
    'deviceKeyProof': null,
    'deviceKeySetAt': clock.millisecondsSinceEpoch,
    'revoked': false,
  };

  Future<int> alertRows() async => (await db.customSelect(
    "SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'admin_device_key_alert'",
  ).getSingle()).read<int>('n');

  group('AdminPairBindStore', () {
    test('issue stores a 32-byte bind with the code and user; nothing else leaks the bind', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      expect(decodePairingBind(bind), hasLength(32));
      final pending = await binds.pending();
      expect(pending.single.code, code);
      expect(pending.single.userGlobalId, user);
      expect(pending.single.bind, bind);
    });

    test('records older than 24h are pruned, younger ones kept', () async {
      await binds.issue(code: 'AAAAAAAA', userGlobalId: user);
      clock = clock.add(const Duration(hours: 23, minutes: 59));
      expect(await binds.pending(), hasLength(1));
      clock = clock.add(const Duration(minutes: 2));
      expect(await binds.pending(), isEmpty);
    });

    test('consume removes one record; clear removes all', () async {
      await binds.issue(code: 'AAAAAAAA', userGlobalId: user);
      await binds.issue(code: 'BBBBBBBB', userGlobalId: user);
      await binds.consume('AAAAAAAA');
      expect((await binds.pending()).single.code, 'BBBBBBBB');
      await binds.clear();
      expect(await binds.pending(), isEmpty);
    });
  });

  group('bindProof verification (QR v2)', () {
    test('valid proof → verified, source qr, user taken from the bind record, bind consumed', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final pub = await newPhoneKey();
      final result = await keys.reconcile([await qrDevice('d1', bind, pub)], binds);
      expect(result.verified, ['d1']);
      expect(result.alerts, isEmpty);
      final row = (await keys.get('d1'))!;
      expect(row.isVerified, isTrue);
      expect(row.source, AdminKeySource.qr);
      expect(row.userGlobalId, user);
      expect(row.fingerprint, await signingKeyFingerprint(pub));
      expect(await keys.verifiedPublicKey('d1'), pub);
      expect(await binds.pending(), isEmpty, reason: 'single use');
    });

    test('wrong proof (computed with another secret) → not registered + security alert', () async {
      await binds.issue(code: code, userGlobalId: user);
      final pub = await newPhoneKey();
      final forged = await qrDevice('d1', newPairingBind(), pub);
      final result = await keys.reconcile([forged], binds);
      expect(result.verified, isEmpty);
      expect(result.alerts.single.code, AdminDeviceAlertCodes.bindProofInvalid);
      expect(result.alerts.single.deviceId, 'd1');
      expect(await keys.get('d1'), isNull);
      expect(await keys.verifiedPublicKey('d1'), isNull);
      expect((await binds.pending()), hasLength(1), reason: 'a forged proof must not burn the real bind');
    });

    test('proof bound to another device id or key does not verify', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final pub = await newPhoneKey();
      final other = await newPhoneKey(2);
      final good = await qrDevice('d1', bind, pub);
      expect((await keys.reconcile([{...good, 'deviceId': 'd2'}], binds)).verified, isEmpty);
      expect((await keys.reconcile([{...good, 'devicePublicKey': other}], binds)).verified, isEmpty);
      expect(await keys.verifiedPublicKey('d2'), isNull);
    });

    test('cloud claims another user for the device → rejected, nothing registered', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final pub = await newPhoneKey();
      final result = await keys.reconcile([await qrDevice('d1', bind, pub, gid: 'u-admin')], binds);
      expect(result.verified, isEmpty);
      expect(result.alerts.single.code, AdminDeviceAlertCodes.bindUserMismatch);
      expect(await keys.get('d1'), isNull);
    });

    test('a malicious cloud swapping the key of a verified device cannot replace it (old proof)', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final pub1 = await newPhoneKey();
      final good = await qrDevice('d1', bind, pub1);
      await keys.reconcile([good], binds);
      final evilPub = await newPhoneKey(9);
      final result = await keys.reconcile([{...good, 'devicePublicKey': evilPub}], binds);
      expect(result.verified, isEmpty);
      expect(result.alerts.map((a) => a.code), contains(AdminDeviceAlertCodes.bindProofInvalid));
      expect(await keys.verifiedPublicKey('d1'), pub1);
    });

    test('a malicious cloud swapping the key without any proof raises key_replacement_rejected', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final pub1 = await newPhoneKey();
      await keys.reconcile([await qrDevice('d1', bind, pub1)], binds);
      final result = await keys.reconcile([manualDevice('d1', await newPhoneKey(9))], binds);
      expect(result.alerts.single.code, AdminDeviceAlertCodes.keyReplacementRejected);
      expect(await keys.verifiedPublicKey('d1'), pub1);
    });

    test('re-pair with a fresh bind and proof replaces the key (trust is re-earned, not carried over)', () async {
      final bind1 = await binds.issue(code: code, userGlobalId: user);
      final pub1 = await newPhoneKey();
      await keys.reconcile([await qrDevice('d1', bind1, pub1)], binds);
      final bind2 = await binds.issue(code: 'ZZZZZZZZ', userGlobalId: user);
      final pub2 = await newPhoneKey(3);
      final result = await keys.reconcile([await qrDevice('d1', bind2, pub2, forCode: 'ZZZZZZZZ')], binds);
      expect(result.verified, ['d1']);
      expect(await keys.verifiedPublicKey('d1'), pub2);
    });

    test('an already verified device does not raise alerts on every sync', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final good = await qrDevice('d1', bind, await newPhoneKey());
      await keys.reconcile([good], binds);
      final again = await keys.reconcile([good], binds);
      expect(again.alerts, isEmpty);
      expect(again.verified, isEmpty);
    });
  });

  group('manual pairing (no bind)', () {
    test('a key the cloud lists without proof is NOT trusted: no commands until confirmed', () async {
      final pub = await newPhoneKey();
      final result = await keys.reconcile([manualDevice('d1', pub)], binds);
      expect(result.verified, isEmpty);
      expect(await keys.verifiedPublicKey('d1'), isNull);
      expect(AdminDeviceKeys.statusOf(null, manualDevice('d1', pub)), AdminKeyStatus.unverified);
    });

    test('an explicit fingerprint confirmation registers it with source manual', () async {
      final pub = await newPhoneKey();
      final fp = await signingKeyFingerprint(pub);
      final row = await keys.confirmManually(deviceId: 'd1', userGlobalId: user, publicKey: pub, shownFingerprint: fp);
      expect(row.source, AdminKeySource.manual);
      expect(await keys.verifiedPublicKey('d1'), pub);
    });

    test('confirmation of a fingerprint that does not belong to the key is refused', () async {
      final pub = await newPhoneKey();
      final otherFp = await signingKeyFingerprint(await newPhoneKey(5));
      await expectLater(
        keys.confirmManually(deviceId: 'd1', userGlobalId: user, publicKey: pub, shownFingerprint: otherFp),
        throwsA(isA<FormatException>()),
      );
      expect(await keys.verifiedPublicKey('d1'), isNull);
    });

    test('a locally revoked key cannot be confirmed again, a new key can', () async {
      final pub = await newPhoneKey();
      final fp = await signingKeyFingerprint(pub);
      await keys.confirmManually(deviceId: 'd1', userGlobalId: user, publicKey: pub, shownFingerprint: fp);
      await keys.revokeLocally('d1');
      await expectLater(
        keys.confirmManually(deviceId: 'd1', userGlobalId: user, publicKey: pub, shownFingerprint: fp),
        throwsA(isA<StateError>()),
      );
      final pub2 = await newPhoneKey(4);
      await keys.confirmManually(
        deviceId: 'd1',
        userGlobalId: user,
        publicKey: pub2,
        shownFingerprint: await signingKeyFingerprint(pub2),
      );
      expect(await keys.verifiedPublicKey('d1'), pub2);
    });

    test('a malformed public key is refused', () async {
      await expectLater(
        keys.confirmManually(deviceId: 'd1', userGlobalId: user, publicKey: 'abc', shownFingerprint: 'X'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('local revocation is immediate and wins over the cloud', () {
    test('revokeLocally untrusts the key at once, even if the cloud keeps listing it active', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final dev = await qrDevice('d1', bind, await newPhoneKey());
      await keys.reconcile([dev], binds);
      expect(await keys.verifiedPublicKey('d1'), isNotNull);

      await keys.revokeLocally('d1'); // no cloud call involved
      expect(await keys.verifiedPublicKey('d1'), isNull);
      expect((await keys.get('d1'))!.revokedAt, isNotNull);

      // A compromised cloud still says "active, same key, same proof".
      final result = await keys.reconcile([dev], binds);
      expect(result.verified, isEmpty);
      expect(await keys.verifiedPublicKey('d1'), isNull);
    });

    test('revoking a device the registry never saw leaves a tombstone no cloud list can revive', () async {
      await keys.revokeLocally('ghost');
      final bind = await binds.issue(code: code, userGlobalId: user);
      final dev = await qrDevice('ghost', bind, await newPhoneKey());
      final result = await keys.reconcile([dev], binds);
      expect(result.verified, isEmpty);
      expect(await keys.verifiedPublicKey('ghost'), isNull);
    });

    test('a genuine re-pair after the revocation (new key, newer proof) is accepted again', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      await keys.reconcile([await qrDevice('d1', bind, await newPhoneKey())], binds);
      await keys.revokeLocally('d1');
      clock = clock.add(const Duration(minutes: 5));
      final bind2 = await binds.issue(code: 'ZZZZZZZZ', userGlobalId: user);
      final pub2 = await newPhoneKey(6);
      final result = await keys.reconcile([await qrDevice('d1', bind2, pub2, forCode: 'ZZZZZZZZ')], binds);
      expect(result.verified, ['d1']);
      expect(await keys.verifiedPublicKey('d1'), pub2);
    });

    test('a revocation reported by the cloud is mirrored locally', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final dev = await qrDevice('d1', bind, await newPhoneKey());
      await keys.reconcile([dev], binds);
      await keys.reconcile([{...dev, 'revoked': true}], binds);
      expect(await keys.verifiedPublicKey('d1'), isNull);
    });

    test('the cloud can never un-revoke: revoked stays revoked when it reports active', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      final dev = await qrDevice('d1', bind, await newPhoneKey());
      await keys.reconcile([dev], binds);
      await keys.reconcile([{...dev, 'revoked': true}], binds);
      await keys.reconcile([dev], binds);
      expect(await keys.verifiedPublicKey('d1'), isNull);
    });

    test('clearAll (desktop key rotation) empties the registry', () async {
      final bind = await binds.issue(code: code, userGlobalId: user);
      await keys.reconcile([await qrDevice('d1', bind, await newPhoneKey())], binds);
      await keys.clearAll();
      expect(await keys.get('d1'), isNull);
      expect(await keys.verifiedDevices(), isEmpty);
    });
  });

  group('alerts', () {
    test('logAlerts writes one activity_logs row per distinct alert and never duplicates', () async {
      await binds.issue(code: code, userGlobalId: user);
      final forged = await qrDevice('d1', newPairingBind(), await newPhoneKey());
      final first = await keys.reconcile([forged], binds);
      await keys.logAlerts(first.alerts);
      final second = await keys.reconcile([forged], binds);
      await keys.logAlerts(second.alerts);
      expect(await alertRows(), 1);
      final row = await db.customSelect('SELECT description FROM activity_logs WHERE action = ?',
          variables: [Variable<String>('admin_device_key_alert')]).getSingle();
      expect(row.read<String>('description'), contains('d1'));
      expect(row.read<String>('description'), contains(AdminDeviceAlertCodes.bindProofInvalid));
    });
  });

  group('admin.devices snapshot', () {
    test('lists only verified, non-revoked devices with their fingerprints, signed by the desktop key', () async {
      final desktop = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 50 + i));
      final bind = await binds.issue(code: code, userGlobalId: user);
      final pub1 = await newPhoneKey();
      await keys.reconcile([await qrDevice('d1', bind, pub1), manualDevice('d2', await newPhoneKey(2))], binds);
      final pub3 = await newPhoneKey(3);
      await keys.confirmManually(
        deviceId: 'd3',
        userGlobalId: user,
        publicKey: pub3,
        shownFingerprint: await signingKeyFingerprint(pub3),
      );
      await keys.revokeLocally('d3');

      final raw = await AdminSnapshotBuilder(db, desktop).adminDevices(clock);
      final item = SignedPayload.fromJson(jsonDecode(jsonEncode(raw)) as Map<String, Object?>);
      expect(item.kind, SnapshotKinds.adminDevices);
      expect(await verifySnapshot(item, PayloadVerifier.fromBase64(await desktop.publicKeyBase64())), isTrue);
      final parsed = AdminDevicesSnapshot.fromPayload(item.payload);
      expect(parsed.devices.map((d) => d.deviceId), ['d1']);
      expect(parsed.isVerified('d1', await signingKeyFingerprint(pub1)), isTrue);
      expect(parsed.commandsV2, isTrue);
    });

    test('buildAll includes admin.devices', () async {
      final desktop = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 50 + i));
      final all = await AdminSnapshotBuilder(db, desktop).buildAll(clock);
      expect(all.map((s) => s['kind']), contains(SnapshotKinds.adminDevices));
    });
  });
}
