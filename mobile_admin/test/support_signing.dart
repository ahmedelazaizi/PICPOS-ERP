import 'dart:convert';

import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';

/// A phone that is fully ready for signed commands (S5), plus the pieces a
/// test needs to check what it signed: the office computer's key, the phone's
/// public key and its ids.
class ReadyPhone {
  ReadyPhone._(this.session, this.secrets, this.desktopSigner, this.devicePublicKey);

  final AdminSession session;
  final MemorySecretStore secrets;
  final PayloadSigner desktopSigner;
  final String devicePublicKey;

  static const deviceId = 'device';
  static const userId = 'user-global-1';
  static const pin = '483921';

  /// [verified] / [v2] / [withPin] switch off one precondition of
  /// `commandsReady` at a time. [now] is the phone clock.
  static Future<ReadyPhone> create({
    required FakeTransport transport,
    required List<String> grants,
    required Map<String, List<Map<String, Object?>>> items,
    bool verified = true,
    bool v2 = true,
    bool withPin = true,
    DateTime Function()? now,
  }) async {
    final secrets = MemorySecretStore();
    final desktop = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 90 + i));
    final seed = List<int>.generate(32, (i) => 7 + i);
    final device = await PayloadSigner.fromSeed(seed);
    final devicePub = await device.publicKeyBase64();
    await secrets.write(AdminSession.deviceSeedKey, base64.encode(seed));
    await secrets.write('admin.signingKey', await desktop.publicKeyBase64());
    final session = AdminSession(secrets, now: now)
      ..client = CloudManageClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: 'widget-test'),
        credentials: const ApiCredentials(
          deviceId: deviceId,
          deviceToken: 'token',
          sessionToken: 'session',
        ),
      )
      ..permissions = grants
      ..userGlobalId = userId
      ..deviceFingerprint = await signingKeyFingerprint(devicePub);
    session.snapshots = VerifiedSnapshots(
      items: [
        for (final entry in items.entries)
          SignedPayload(
            kind: entry.key,
            scope: 'all',
            asOf: DateTime.utc(2026, 1, 1),
            payload: {'items': entry.value},
            signature: 'verified-fixture',
          ),
        SignedPayload(
          kind: SnapshotKinds.adminDevices,
          scope: 'all',
          asOf: DateTime.utc(2026, 1, 1),
          payload: {
            'devices': [
              if (verified)
                AdminDeviceEntry(
                  deviceId: deviceId,
                  fingerprint: session.deviceFingerprint!,
                  verifiedAt: 1,
                ).toJson(),
            ],
            'capabilities': [if (v2) AdminCapabilities.commandsV2],
          },
          signature: 'verified-fixture',
        ),
      ],
      rejected: 0,
    );
    if (withPin) await session.setLocalPin(pin);
    return ReadyPhone._(session, secrets, desktop, devicePub);
  }

  /// What the office computer concludes about a posted `{envelope, sig}` body.
  Future<CommandVerdict> verify(Object? body, {DateTime? now}) async {
    final m = body as Map;
    return verifyCommandEnvelope(
      m['envelope'],
      m['sig'] as String?,
      devicePublicKeyBase64: devicePublicKey,
      expectedAudience: await commandAudience(await desktopSigner.publicKeyBase64()),
      expectedDeviceId: deviceId,
      expectedUserId: userId,
      now: now ?? DateTime.now(),
    );
  }
}
