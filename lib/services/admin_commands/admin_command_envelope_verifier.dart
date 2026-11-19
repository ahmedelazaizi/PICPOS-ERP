import 'package:picpos_api_client/picpos_api_client.dart';

import '../../data/database/database.dart';
import 'admin_device_keys.dart';
import 'admin_setting_keys.dart';

/// Local master switch for every remote admin command (admin_security_plan
/// §4.4.4). A plain local setting, OFF unless the owner explicitly turned it
/// on from the local UI (RC1 default-deny: a missing or unrecognised value
/// means off); while it is off the executor refuses all commands with
/// `remote_commands_disabled`.
abstract final class AdminRemoteCommandsSwitch {
  static const settingKey = kAdminRemoteCommandsSettingKey;

  static Future<bool> isEnabled(AppDatabase db) async => (await db.getSettingValue(settingKey)) == 'true';

  static Future<void> setEnabled(AppDatabase db, bool enabled) => db.setSetting(settingKey, '$enabled');
}

/// What the desktop concluded about one relayed command.
class AdminCommandCheck {
  const AdminCommandCheck.accepted(CommandEnvelope this.envelope, {required this.fingerprint})
    : rejection = null,
      signatureTrusted = true;

  const AdminCommandCheck.rejected(
    String this.rejection, {
    this.signatureTrusted = false,
    this.fingerprint = '',
  }) : envelope = null;

  final CommandEnvelope? envelope;

  /// A [CommandRejectCodes] value; null when accepted.
  final String? rejection;

  /// True when the Ed25519 signature was valid and the rejection came after
  /// it, so the envelope's `id` may be recorded in the ledger. A rejection
  /// before that point proves nothing about the sender and must not claim an
  /// id (a hostile cloud could otherwise pre-empt the real command).
  final bool signatureTrusted;

  /// Fingerprint of the pinned device key (empty when none).
  final String fingerprint;

  bool get accepted => envelope != null;
}

/// §5.5 steps 2–7: shape, signature presence, `aud`, registry state of `did`,
/// the Ed25519 signature, `uid`, and the time/PIN rules. The desktop's own
/// registry ([AdminDeviceKeys]) and signing-key audience are the only sources
/// of trust; the cloud's claims are cross-checked, never believed.
class AdminCommandVerifier {
  AdminCommandVerifier(this.keys, {required this.audience, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AdminDeviceKeys keys;

  /// The audience this desktop answers to (`commandAudience` of its signing
  /// key), or null when it has no usable key (everything is then rejected).
  final Future<String?> Function() audience;
  final DateTime Function() _now;

  static const _afterSignature = {
    CommandRejectCodes.userMismatch,
    CommandRejectCodes.clockSkew,
    CommandRejectCodes.invalidExpiry,
    CommandRejectCodes.commandExpired,
    CommandRejectCodes.pinRequired,
  };

  Future<AdminCommandCheck> check(Object? envelope, Object? signature, {Object? cloudUserGlobalId}) async {
    if (envelope == null || signature == null || (signature is String && signature.isEmpty)) {
      return const AdminCommandCheck.rejected(CommandRejectCodes.unsignedCommand);
    }
    final CommandEnvelope parsed;
    try {
      parsed = CommandEnvelope.fromJson(envelope);
    } on FormatException {
      return const AdminCommandCheck.rejected(CommandRejectCodes.malformedCommand);
    }
    if (signature is! String) return const AdminCommandCheck.rejected(CommandRejectCodes.malformedCommand);
    final expectedAudience = await audience();
    if (expectedAudience == null || parsed.aud != expectedAudience) {
      return const AdminCommandCheck.rejected(CommandRejectCodes.audienceMismatch);
    }
    final row = await keys.get(parsed.deviceId);
    if (row == null) {
      // Never confirmed on this desktop (e.g. a manual pairing nobody
      // confirmed): no commands until its fingerprint is confirmed.
      return const AdminCommandCheck.rejected(CommandRejectCodes.deviceKeyUnverified);
    }
    if (row.revokedAt != null) {
      return AdminCommandCheck.rejected(CommandRejectCodes.deviceRevoked, fingerprint: row.fingerprint);
    }
    if (!row.isVerified) {
      return AdminCommandCheck.rejected(CommandRejectCodes.deviceKeyUnverified, fingerprint: row.fingerprint);
    }
    final verdict = await verifyCommandEnvelope(
      envelope,
      signature,
      devicePublicKeyBase64: row.publicKey,
      expectedAudience: expectedAudience,
      expectedDeviceId: row.deviceId,
      expectedUserId: row.userGlobalId,
      now: _now(),
    );
    final code = verdict.rejection;
    if (code != null) {
      return AdminCommandCheck.rejected(
        code,
        signatureTrusted: _afterSignature.contains(code),
        fingerprint: row.fingerprint,
      );
    }
    if (cloudUserGlobalId != parsed.userId) {
      return AdminCommandCheck.rejected(
        CommandRejectCodes.userMismatch,
        signatureTrusted: true,
        fingerprint: row.fingerprint,
      );
    }
    return AdminCommandCheck.accepted(verdict.envelope!, fingerprint: row.fingerprint);
  }
}
