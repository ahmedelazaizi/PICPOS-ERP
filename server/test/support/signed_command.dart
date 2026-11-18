import 'dart:convert';
import 'dart:math';

/// A structurally valid `ed25519:` signature. The cloud cannot verify
/// signatures (the desktop does), so tests only need the shape.
String fakeSignature([int fill = 7]) =>
    'ed25519:${base64Encode(List<int>.filled(64, fill))}';

String randomCommandId() {
  final r = Random.secure();
  return [
    for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

const week = Duration(days: 7);

/// `POST /manage/commands` body: `{envelope, sig}` (admin_security_plan §5.2).
/// Times are epoch ms; [iat] defaults to now, [exp] to `iat + 7d`, [pinAt]
/// to `iat − 1s`.
Map<String, Object?> signedCommandBody({
  required String did,
  required String uid,
  required String type,
  required Map<String, Object?> params,
  Object? ev,
  String? id,
  int? iat,
  int? exp,
  int? pinAt,
  String aud = 'A1B2C3D4E5F60718293A4B5C6D7E8F90',
  String? sig,
}) {
  final issued = iat ?? DateTime.now().millisecondsSinceEpoch;
  return {
    'envelope': {
      'ctx': 'picpos.admin.cmd.v1',
      'v': 1,
      'aud': aud,
      'did': did,
      'uid': uid,
      'id': id ?? randomCommandId(),
      'type': type,
      'params': params,
      'ev': ev,
      'iat': issued,
      'exp': exp ?? issued + week.inMilliseconds,
      'pinAt': pinAt ?? issued - 1000,
    },
    'sig': sig ?? fakeSignature(),
  };
}
