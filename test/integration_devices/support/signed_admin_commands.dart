import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';

/// A pretend office desktop key + admin phone, and the relay items the phone
/// would produce (admin_security_plan §5.2). Tests mutate [relayItem]'s
/// arguments to play a malicious cloud.
class SignedAdminHarness {
  SignedAdminHarness._({
    required this.desktop,
    required this.phone,
    required this.audience,
    required this.phonePublicKey,
    required this.deviceId,
    required this.userGlobalId,
  });

  final PayloadSigner desktop;
  final PayloadSigner phone;

  /// What the desktop expects in `aud`.
  final String audience;
  final String phonePublicKey;
  final String deviceId;
  final String userGlobalId;

  static Future<SignedAdminHarness> create({
    required String userGlobalId,
    String deviceId = 'phone-s5',
    int phoneSeed = 11,
    int desktopSeed = 3,
  }) async {
    final desktop = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => desktopSeed * 5 + i));
    final phone = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => phoneSeed * 7 + i));
    return SignedAdminHarness._(
      desktop: desktop,
      phone: phone,
      audience: await commandAudience(await desktop.publicKeyBase64()),
      phonePublicKey: await phone.publicKeyBase64(),
      deviceId: deviceId,
      userGlobalId: userGlobalId,
    );
  }

  Future<String?> audienceProvider() async => audience;

  /// Pins the phone key as the desktop does after a fingerprint confirmation.
  Future<void> trust(AppDatabase db, {DateTime Function()? now}) async {
    await AdminDeviceKeys(db, now: now).confirmManually(
      deviceId: deviceId,
      userGlobalId: userGlobalId,
      publicKey: phonePublicKey,
      shownFingerprint: await signingKeyFingerprint(phonePublicKey),
    );
  }

  /// A stable 32-hex id for a human-readable test label.
  static String idFor(String label) => sha256.convert(utf8.encode(label)).toString().substring(0, 32);

  /// The relay item for one command. [signer] defaults to the trusted phone
  /// key; [sign] false leaves it unsigned. [cloudUser]/[cloudParams] are the
  /// unsigned fields a cloud relays beside the envelope.
  Future<Map<String, dynamic>> relayItem({
    required String id,
    required String type,
    required Map<String, Object?> params,
    Object? ev,
    int? iat,
    int? exp,
    int? pinAt,
    String? aud,
    String? did,
    String? uid,
    String? cloudUser,
    PayloadSigner? signer,
    bool sign = true,
    DateTime? now,
  }) async {
    final issued = iat ?? (now ?? DateTime.now()).millisecondsSinceEpoch;
    final envelope = <String, Object?>{
      'ctx': commandEnvelopeContext,
      'v': commandEnvelopeVersion,
      'aud': aud ?? audience,
      'did': did ?? deviceId,
      'uid': uid ?? userGlobalId,
      'id': id,
      'type': type,
      'params': params,
      'ev': ev,
      'iat': issued,
      'exp': exp ?? issued + CommandEnvelopeLimits.validity.inMilliseconds,
      'pinAt': pinAt ?? issued - 1000,
    };
    return {
      'id': id,
      'kind': 'command',
      'type': type,
      'params': params,
      'user': {'globalId': cloudUser ?? uid ?? userGlobalId},
      'deviceId': did ?? deviceId,
      if (ev != null) 'expectedVersion': ev,
      'envelope': envelope,
      if (sign) 'sig': await (signer ?? phone).sign(envelope),
    };
  }

  /// Converts a pre-v2 test command (`id`/`type`/`params`/`expectedVersion`/
  /// `user`) into the signed relay item the executor now requires.
  /// The same legacy command always yields the same signed bytes (a real
  /// phone re-sends stored bytes on retry), so a replay test replays them.
  Future<Map<String, dynamic>> fromLegacy(Map<String, dynamic> legacy) async =>
      _legacy[jsonEncode(legacy)] ??= await relayItem(
        id: idFor('${legacy['id']}'),
        type: '${legacy['type']}',
        params: Map<String, Object?>.from(legacy['params'] as Map),
        ev: legacy['expectedVersion'],
        cloudUser: '${(legacy['user'] as Map)['globalId']}',
        uid: userGlobalId,
      );

  final Map<String, Map<String, dynamic>> _legacy = {};
}
