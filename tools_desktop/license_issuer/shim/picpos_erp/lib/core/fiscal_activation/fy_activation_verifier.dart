// FYA-A / d2: verifies a fiscal-year activation code (pure Dart, no I/O).
//
// Order follows design.md section 3-A, steps 2-8. The signature is checked
// BEFORE any payload field is read (only the key-selector byte is looked at,
// because it is needed to pick the key). Same principle as LicenseVerifier.
//
// Not covered here (later batches): already-used marker, requested-year match,
// existing year, device kind. Those need the database.

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'fy_activation_code.dart';
import 'fy_activation_keys.dart';

enum FyActivationRejection {
  /// Wrong length, characters or padding.
  format,

  /// Copy error caught by the check characters.
  typo,

  /// Format version this build does not know.
  version,

  /// `kid` is not in the key list.
  unknownKey,

  /// The key for this `kid` is a placeholder or malformed: nothing is accepted.
  notConfigured,

  /// Signature does not verify.
  signature,

  /// Signed for another machine id.
  wrongCompany,

  /// More than 7 days since issue, or the device clock looks rolled back.
  expired,

  /// Device clock is more than 24 hours before the issue time.
  clockBehind,
}

class FyActivationResult {
  const FyActivationResult._(this.payload, this.rejection, this.clockRolledBack);

  const FyActivationResult.valid(FyActivationPayload payload)
      : this._(payload, null, false);

  const FyActivationResult.rejected(FyActivationRejection reason,
      {bool clockRolledBack = false})
      : this._(null, reason, clockRolledBack);

  /// Present only when [isValid].
  final FyActivationPayload? payload;
  final FyActivationRejection? rejection;

  /// With [FyActivationRejection.expired]: the trusted floor shows the device
  /// clock was set back (message variant of design.md section 6).
  final bool clockRolledBack;

  bool get isValid => payload != null;
}

class FyActivationVerifier {
  FyActivationVerifier(Map<int, String> keys, {Ed25519? algorithm})
      : _keys = Map<int, String>.unmodifiable(keys),
        _algorithm = algorithm ?? Ed25519();

  /// Verifier over the public keys compiled into the app.
  FyActivationVerifier.production({Ed25519? algorithm})
      : this(kFyActivationPublicKeys, algorithm: algorithm);

  final Map<int, String> _keys;
  final Ed25519 _algorithm;

  /// [trustedFloor] = largest signed `issuedAt` ever accepted on this database.
  Future<FyActivationResult> verify(
    String text, {
    required String machineId,
    required DateTime nowUtc,
    DateTime? trustedFloor,
  }) async {
    FyActivationResult no(FyActivationRejection r) =>
        FyActivationResult.rejected(r);

    // 2-4: normalize, length, check characters, Base32 and padding.
    final decoded = FyCodeText.decode(text);
    final code = decoded.code;
    if (code == null) {
      return no(decoded.error == FyCodeError.typo
          ? FyActivationRejection.typo
          : FyActivationRejection.format);
    }

    // 5: version and key selector (the only byte read before the signature).
    final selector = code.payloadBytes[0];
    if ((selector >> 4) != kFyFormatVersion) {
      return no(FyActivationRejection.version);
    }
    final kid = selector & 0x0F;
    final publicKeyB64 = _keys[kid];
    if (publicKeyB64 == null) return no(FyActivationRejection.unknownKey);
    if (publicKeyB64 == kFyPublicKeyPlaceholder) {
      return no(FyActivationRejection.notConfigured);
    }
    final publicKeyBytes = _decodePublicKey(publicKeyB64);
    if (publicKeyBytes == null) return no(FyActivationRejection.notConfigured);

    // 6: signature over PICPOS-FYA1 || payload, before any field is read.
    try {
      final signed = await _algorithm.verify(
        fySignedMessage(code.payloadBytes),
        signature: Signature(
          code.signature,
          publicKey: SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519),
        ),
      );
      if (!signed) return no(FyActivationRejection.signature);
    } on Object {
      return no(FyActivationRejection.signature);
    }

    // Authenticated from here on: the fields may be read.
    final payload = FyActivationPayload.fromBytes(code.payloadBytes);

    // 7: company.
    final expected = fyMachineIdToSubject(machineId);
    if (expected == null || !_sameBytes(payload.subject, expected)) {
      return no(FyActivationRejection.wrongCompany);
    }

    // 8: clock and validity (UTC).
    final now = nowUtc.toUtc();
    final issuedAt = payload.issuedAtUtc;
    if (now.isBefore(issuedAt.subtract(const Duration(hours: 24)))) {
      return no(FyActivationRejection.clockBehind);
    }
    final expiresAt = payload.expiresAtUtc;
    if (now.isAfter(expiresAt)) return no(FyActivationRejection.expired);
    if (trustedFloor != null && trustedFloor.toUtc().isAfter(expiresAt)) {
      return const FyActivationResult.rejected(
        FyActivationRejection.expired,
        clockRolledBack: true,
      );
    }
    return FyActivationResult.valid(payload);
  }

  static Uint8List? _decodePublicKey(String value) {
    final unpadded = value.replaceAll('=', '');
    if (unpadded.isEmpty || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(unpadded)) {
      return null;
    }
    try {
      final bytes = base64Url
          .decode(unpadded.padRight((unpadded.length + 3) ~/ 4 * 4, '='));
      return bytes.length == 32 ? Uint8List.fromList(bytes) : null;
    } on FormatException {
      return null;
    }
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
