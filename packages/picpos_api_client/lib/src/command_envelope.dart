/// Signed command envelope of «PicPos إدارة» (.agents/qa/admin_security_plan.md
/// §5.2–§5.5): every remote command is signed on the phone with the device's
/// Ed25519 key and verified by the office desktop — the cloud relays it but
/// can neither forge, alter nor replay it.
///
/// Pure Dart, shared byte-for-byte by the phone (builds + signs) and the
/// desktop (verifies): both go through [canonicalJsonBytes]. Nothing here is
/// wired into a screen or a route yet (S1 primitives only).
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'canonical_json.dart';
import 'contracts.dart';
import 'signature.dart';

/// Time rules of the envelope (§5.3), the same constants on every side.
abstract final class CommandEnvelopeLimits {
  /// `exp = iat + validity` for every command type.
  static const validity = Duration(days: 7);

  /// Max age of the PIN entry (`pinAt`) relative to `iat`.
  static const pinWindow = Duration(minutes: 5);

  /// Desktop: a command is still accepted this long after `exp`.
  static const expirySlack = Duration(minutes: 2);

  /// Desktop: `iat` may be at most this far ahead of the desktop clock.
  static const desktopFutureSkew = Duration(minutes: 5);

  /// Cloud admission of a new command: `iat ∈ [now − past, now + future]`.
  static const cloudPastSkew = Duration(minutes: 10);
  static const cloudFutureSkew = Duration(minutes: 2);
}

/// `ctx` value that separates a command signature from a snapshot signature.
const commandEnvelopeContext = 'picpos.admin.cmd.v1';

/// Envelope format version.
const commandEnvelopeVersion = 1;

/// Domain-separation prefix of the `bindProof` HMAC message.
const bindProofContext = 'picpos.admin.devkey.v1';

final _idRe = RegExp(r'^[0-9a-f]{32}$');
final _b64UrlNoPad32 = RegExp(r'^[A-Za-z0-9_-]{43}$');

const _fields = {
  'ctx', 'v', 'aud', 'did', 'uid', 'id', 'type', 'params', 'ev', 'iat', 'exp', 'pinAt',
};

/// The audience of a command: the fingerprint of the desktop signing key
/// pinned at pairing, without the grouping spaces (32 upper-case hex chars).
/// Throws [FormatException] when [desktopSigningKeyBase64] is not a 32-byte key.
Future<String> commandAudience(String desktopSigningKeyBase64) async =>
    (await signingKeyFingerprint(desktopSigningKeyBase64)).replaceAll(' ', '');

/// A fresh command id / nonce: 128 random bits as 32 lower-case hex digits.
String newCommandId() {
  final r = Random.secure();
  return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

/// One admin command. [toJson] is the exact map that gets signed.
class CommandEnvelope {
  const CommandEnvelope._({
    required this.aud,
    required this.deviceId,
    required this.userId,
    required this.id,
    required this.type,
    required this.params,
    required this.expectedVersion,
    required this.issuedAt,
    required this.expiresAt,
    required this.pinAt,
  });

  /// Builds a new command with `exp = iat + 7 days`. [iat] and [pinAt] are
  /// epoch milliseconds (the phone clock corrected by the cloud `serverTime`).
  /// Throws [FormatException] on any malformed input.
  factory CommandEnvelope.build({
    required String aud,
    required String deviceId,
    required String userId,
    required String id,
    required String type,
    required Map<String, Object?> params,
    Object? expectedVersion,
    required int iat,
    required int pinAt,
  }) => CommandEnvelope._validated(
    aud: aud,
    deviceId: deviceId,
    userId: userId,
    id: id,
    type: type,
    params: params,
    expectedVersion: expectedVersion,
    issuedAt: iat,
    expiresAt: iat + CommandEnvelopeLimits.validity.inMilliseconds,
    pinAt: pinAt,
  );

  /// Strict parser: exactly the documented fields, right types, `ctx`/`v`
  /// matching. Throws [FormatException] otherwise.
  factory CommandEnvelope.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('envelope is not an object');
    for (final k in json.keys) {
      if (k is! String || !_fields.contains(k)) throw FormatException('unexpected field $k');
    }
    if (json.length != _fields.length) throw const FormatException('missing field');
    if (json['ctx'] != commandEnvelopeContext) throw const FormatException('bad ctx');
    if (json['v'] != commandEnvelopeVersion) throw const FormatException('bad v');
    final params = json['params'];
    if (params is! Map) throw const FormatException('params is not an object');
    return CommandEnvelope._validated(
      aud: _str(json['aud'], 'aud'),
      deviceId: _str(json['did'], 'did'),
      userId: _str(json['uid'], 'uid'),
      id: _str(json['id'], 'id'),
      type: _str(json['type'], 'type'),
      params: {for (final e in params.entries) _key(e.key): e.value},
      expectedVersion: json['ev'],
      issuedAt: _int(json['iat'], 'iat'),
      expiresAt: _int(json['exp'], 'exp'),
      pinAt: _int(json['pinAt'], 'pinAt'),
    );
  }

  factory CommandEnvelope._validated({
    required String aud,
    required String deviceId,
    required String userId,
    required String id,
    required String type,
    required Map<String, Object?> params,
    required Object? expectedVersion,
    required int issuedAt,
    required int expiresAt,
    required int pinAt,
  }) {
    for (final (name, v) in [('aud', aud), ('did', deviceId), ('uid', userId), ('type', type)]) {
      if (v.isEmpty) throw FormatException('empty $name');
    }
    if (!_idRe.hasMatch(id)) throw const FormatException('id must be 32 lower-case hex digits');
    if (expectedVersion != null && expectedVersion is! String && expectedVersion is! int) {
      throw const FormatException('ev must be a string, an int or null');
    }
    _checkJson(params, r'$.params');
    return CommandEnvelope._(
      aud: aud,
      deviceId: deviceId,
      userId: userId,
      id: id,
      type: type,
      params: Map.unmodifiable(params),
      expectedVersion: expectedVersion,
      issuedAt: issuedAt,
      expiresAt: expiresAt,
      pinAt: pinAt,
    );
  }

  /// Fingerprint of the target desktop's signing key (see [commandAudience]).
  final String aud;
  final String deviceId;
  final String userId;

  /// 128-bit command id; doubles as the nonce.
  final String id;
  final String type;
  final Map<String, Object?> params;

  /// `ev`: String, int or null.
  final Object? expectedVersion;

  /// `iat` / `exp` / `pinAt` in epoch milliseconds.
  final int issuedAt;
  final int expiresAt;
  final int pinAt;

  Map<String, Object?> toJson() => {
    'ctx': commandEnvelopeContext,
    'v': commandEnvelopeVersion,
    'aud': aud,
    'did': deviceId,
    'uid': userId,
    'id': id,
    'type': type,
    'params': params,
    'ev': expectedVersion,
    'iat': issuedAt,
    'exp': expiresAt,
    'pinAt': pinAt,
  };

  /// Desktop (final judge) time rules, §5.3. Returns a
  /// [CommandRejectCodes] value, or null when the command is timely.
  String? desktopTimeRejection(DateTime now) {
    final nowMs = now.millisecondsSinceEpoch;
    final life = expiresAt - issuedAt;
    if (life <= 0 || life > CommandEnvelopeLimits.validity.inMilliseconds) {
      return CommandRejectCodes.invalidExpiry;
    }
    if (issuedAt > nowMs + CommandEnvelopeLimits.desktopFutureSkew.inMilliseconds) {
      return CommandRejectCodes.clockSkew;
    }
    if (nowMs > expiresAt + CommandEnvelopeLimits.expirySlack.inMilliseconds) {
      return CommandRejectCodes.commandExpired;
    }
    return _pinRejection();
  }

  /// Cloud admission of a *new* command, §5.3 (structural early check; the
  /// cloud cannot verify the signature). Null when admissible.
  String? admissionRejection(DateTime now) {
    final nowMs = now.millisecondsSinceEpoch;
    if (expiresAt - issuedAt != CommandEnvelopeLimits.validity.inMilliseconds) {
      return CommandRejectCodes.invalidExpiry;
    }
    if (issuedAt < nowMs - CommandEnvelopeLimits.cloudPastSkew.inMilliseconds ||
        issuedAt > nowMs + CommandEnvelopeLimits.cloudFutureSkew.inMilliseconds) {
      return CommandRejectCodes.clockSkew;
    }
    return _pinRejection();
  }

  String? _pinRejection() {
    final age = issuedAt - pinAt;
    if (age < 0 || age > CommandEnvelopeLimits.pinWindow.inMilliseconds) {
      return CommandRejectCodes.pinRequired;
    }
    return null;
  }

  static String _str(Object? v, String name) {
    if (v is! String) throw FormatException('$name must be a string');
    return v;
  }

  static int _int(Object? v, String name) {
    if (v is! int) throw FormatException('$name must be an integer');
    return v;
  }

  static String _key(Object? k) {
    if (k is! String) throw const FormatException('non-string key in params');
    return k;
  }

  /// Only plain JSON values (null, bool, int, String, List, String-keyed Map):
  /// no doubles (amounts travel as decimal strings) and no DateTime.
  static void _checkJson(Object? v, String path) {
    switch (v) {
      case null || bool() || int() || String():
        return;
      case List<Object?> l:
        for (var i = 0; i < l.length; i++) {
          _checkJson(l[i], '$path[$i]');
        }
      case Map<Object?, Object?> m:
        for (final e in m.entries) {
          final k = e.key;
          if (k is! String) throw FormatException('non-string key at $path');
          _checkJson(e.value, '$path.$k');
        }
      default:
        throw FormatException('unsupported ${v.runtimeType} at $path');
    }
  }
}

/// `{envelope, sig}` as sent on `POST /manage/commands` and relayed to the
/// desktop. [envelope] is kept as the raw signed map.
class SignedCommand {
  const SignedCommand({required this.envelope, required this.signature});

  final Map<String, Object?> envelope;

  /// `ed25519:<base64>`.
  final String signature;

  /// Throws [FormatException] when [json] is not `{envelope: {...}, sig: ''}`.
  factory SignedCommand.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('signed command is not an object');
    final e = json['envelope'];
    final s = json['sig'];
    if (e is! Map || s is! String) throw const FormatException('envelope/sig missing');
    return SignedCommand(
      envelope: {for (final x in e.entries) CommandEnvelope._key(x.key): x.value},
      signature: s,
    );
  }

  Map<String, Object?> toJson() => {'envelope': envelope, 'sig': signature};
}

/// Signs [envelope] with the device key (§5.2).
Future<SignedCommand> signCommandEnvelope(CommandEnvelope envelope, PayloadSigner deviceSigner) async {
  final m = envelope.toJson();
  return SignedCommand(envelope: m, signature: await deviceSigner.sign(m));
}

/// Outcome of [verifyCommandEnvelope]: either the parsed [envelope], or the
/// [rejection] code (a [CommandRejectCodes] value).
class CommandVerdict {
  const CommandVerdict.accepted(CommandEnvelope this.envelope) : rejection = null;
  const CommandVerdict.rejected(String this.rejection) : envelope = null;

  final CommandEnvelope? envelope;
  final String? rejection;
  bool get accepted => envelope != null;
}

/// The desktop's cryptographic and temporal judgement of one command (§5.5
/// steps 2–7). Never throws. Checks, in order: shape and `ctx`/`v`,
/// signature present, `aud`, device key known, Ed25519 signature, `did`/`uid`
/// against the registry, time/PIN rules, then nonce replay.
///
/// [envelope] is the raw received map (so any extra or altered field breaks
/// the signature); callers must read `type`/`params`/`ev` from
/// [CommandVerdict.envelope] only. Registry facts (device verified/revoked,
/// kill switch, stored results) are the caller's: pass [devicePublicKeyBase64]
/// for a verified, non-revoked device only. [isNonceUsed] answers "was this
/// `id` already stored?".
Future<CommandVerdict> verifyCommandEnvelope(
  Object? envelope,
  String? signature, {
  required String? devicePublicKeyBase64,
  required String expectedAudience,
  String? expectedDeviceId,
  String? expectedUserId,
  required DateTime now,
  bool Function(String id)? isNonceUsed,
}) async {
  CommandVerdict no(String code) => CommandVerdict.rejected(code);
  final CommandEnvelope parsed;
  try {
    parsed = CommandEnvelope.fromJson(envelope);
  } on FormatException {
    return no(CommandRejectCodes.malformedCommand);
  }
  if (signature == null || signature.isEmpty) return no(CommandRejectCodes.unsignedCommand);
  if (parsed.aud != expectedAudience) return no(CommandRejectCodes.audienceMismatch);
  final PayloadVerifier verifier;
  try {
    if (devicePublicKeyBase64 == null) return no(CommandRejectCodes.deviceKeyUnknown);
    verifier = PayloadVerifier.fromBase64(devicePublicKeyBase64);
  } on FormatException {
    return no(CommandRejectCodes.deviceKeyUnknown);
  }
  if (!await verifier.verify(envelope, signature)) return no(CommandRejectCodes.signatureInvalid);
  if (expectedDeviceId != null && parsed.deviceId != expectedDeviceId) {
    return no(CommandRejectCodes.deviceKeyUnknown);
  }
  if (expectedUserId != null && parsed.userId != expectedUserId) {
    return no(CommandRejectCodes.userMismatch);
  }
  final timing = parsed.desktopTimeRejection(now);
  if (timing != null) return no(timing);
  if (isNonceUsed != null && isNonceUsed(parsed.id)) return no(CommandRejectCodes.commandReplayed);
  return CommandVerdict.accepted(parsed);
}

// ---- bindProof (§5.1) -------------------------------------------------------

/// A fresh pairing secret: 32 random bytes as unpadded base64url. The desktop
/// puts it in the QR and keeps it; it never goes to the cloud.
String newPairingBind() {
  final r = Random.secure();
  return _b64u([for (var i = 0; i < 32; i++) r.nextInt(256)]);
}

/// Decodes a pairing `bind` (strict, canonical). Throws [FormatException]
/// unless it is the unpadded base64url of exactly 32 bytes.
List<int> decodePairingBind(String bind) {
  if (!_b64UrlNoPad32.hasMatch(bind)) throw const FormatException('invalid bind');
  final bytes = base64Url.decode('$bind=');
  if (bytes.length != 32 || _b64u(bytes) != bind) throw const FormatException('invalid bind');
  return bytes;
}

/// `base64url(HMAC-SHA256(bind, "picpos.admin.devkey.v1|did|devicePub|code"))`
/// (unpadded). [cloudCode] is normalized like `PairingOffer.normalizeCode`
/// (upper case, spaces and dashes removed). Throws [FormatException] for an
/// invalid [bind].
String computeBindProof({
  required String bind,
  required String deviceId,
  required String devicePublicKey,
  required String cloudCode,
}) {
  final code = cloudCode.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  final msg = '$bindProofContext|$deviceId|$devicePublicKey|$code';
  return _b64u(Hmac(sha256, decodePairingBind(bind)).convert(utf8.encode(msg)).bytes);
}

/// Constant-time check of a [proof] from the cloud. Never throws.
bool verifyBindProof({
  required String proof,
  required String bind,
  required String deviceId,
  required String devicePublicKey,
  required String cloudCode,
}) {
  final String expected;
  try {
    expected = computeBindProof(
      bind: bind,
      deviceId: deviceId,
      devicePublicKey: devicePublicKey,
      cloudCode: cloudCode,
    );
  } on FormatException {
    return false;
  }
  if (proof.length != expected.length) return false;
  var diff = 0;
  for (var i = 0; i < expected.length; i++) {
    diff |= proof.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return diff == 0;
}

String _b64u(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
