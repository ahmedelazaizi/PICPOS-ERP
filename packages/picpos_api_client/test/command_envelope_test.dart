import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

/// S1 «أوليات المغلّف» (.agents/qa/admin_security_plan.md §5.2/§5.3/§5.5).
void main() {
  // Fixed seeds: Ed25519 is deterministic, so vectors are reproducible.
  final deviceSeed = List<int>.generate(32, (i) => i + 1);
  final desktopSeed = List<int>.generate(32, (i) => 100 + i);
  final otherSeed = List<int>.generate(32, (i) => 200 + (i % 50));

  final t0 = DateTime.utc(2026, 11, 20, 10);
  final iat = t0.millisecondsSinceEpoch;
  const id = '00112233445566778899aabbccddeeff';

  late PayloadSigner device;
  late String devicePub;
  late String aud;
  late CommandEnvelope env;
  late SignedCommand signed;

  Future<SignedCommand> signMap(Map<String, Object?> m) async =>
      SignedCommand(envelope: m, signature: await device.sign(m));

  Future<CommandVerdict> verify(
    Object? envelope,
    String? sig, {
    String? key,
    String? audience,
    String? did = 'dev-1',
    String? uid = 'user-1',
    DateTime? now,
    bool Function(String)? isNonceUsed,
  }) => verifyCommandEnvelope(
    envelope,
    sig,
    devicePublicKeyBase64: key ?? devicePub,
    expectedAudience: audience ?? aud,
    expectedDeviceId: did,
    expectedUserId: uid,
    now: now ?? t0,
    isNonceUsed: isNonceUsed,
  );

  setUp(() async {
    device = await PayloadSigner.fromSeed(deviceSeed);
    devicePub = await device.publicKeyBase64();
    final desktop = await PayloadSigner.fromSeed(desktopSeed);
    aud = await commandAudience(await desktop.publicKeyBase64());
    env = CommandEnvelope.build(
      aud: aud,
      deviceId: 'dev-1',
      userId: 'user-1',
      id: id,
      type: 'journal.approve',
      params: {'entryId': 'e-9', 'branchId': 3},
      expectedVersion: 'v7',
      iat: iat,
      pinAt: iat - 50000,
    );
    signed = await signCommandEnvelope(env, device);
  });

  group('audience', () {
    test('aud is the key fingerprint without spaces', () async {
      final desktop = await PayloadSigner.fromSeed(desktopSeed);
      final pub = await desktop.publicKeyBase64();
      final fp = await signingKeyFingerprint(pub);
      expect(aud, fp.replaceAll(' ', ''));
      expect(aud, matches(RegExp(r'^[0-9A-F]{32}$')));
    });
    test('bad key encoding throws FormatException', () {
      expect(() => commandAudience('AAAA'), throwsFormatException);
    });
  });

  group('build', () {
    test('exp is exactly iat + 7 days; ctx and v fixed', () {
      expect(env.expiresAt - env.issuedAt, 7 * 24 * 3600 * 1000);
      expect(CommandEnvelopeLimits.validity, const Duration(days: 7));
      expect(CommandEnvelopeLimits.pinWindow, const Duration(minutes: 5));
      final j = env.toJson();
      expect(j['ctx'], 'picpos.admin.cmd.v1');
      expect(j['v'], 1);
      expect(j['exp'], iat + 604800000);
    });
    test('rejects malformed inputs', () {
      CommandEnvelope b({String? idv, Map<String, Object?>? params, int? pin}) =>
          CommandEnvelope.build(
            aud: aud,
            deviceId: 'd',
            userId: 'u',
            id: idv ?? id,
            type: 't',
            params: params ?? const {},
            iat: iat,
            pinAt: pin ?? iat,
          );
      expect(() => b(idv: 'short'), throwsFormatException);
      expect(() => b(idv: id.toUpperCase()), throwsFormatException);
      expect(() => b(idv: 'z' * 32), throwsFormatException);
      expect(() => b(params: {'amount': 1.5}), throwsFormatException);
    });
    test('newCommandId yields 32 lowercase hex and differs each call', () {
      final a = newCommandId();
      expect(a, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(newCommandId(), isNot(a));
    });
  });

  group('sign / verify', () {
    test('valid command verifies and round-trips every field', () async {
      final v = await verify(signed.envelope, signed.signature);
      expect(v.accepted, isTrue, reason: v.rejection);
      expect(v.rejection, isNull);
      final e = v.envelope!;
      expect(e.aud, aud);
      expect(e.deviceId, 'dev-1');
      expect(e.userId, 'user-1');
      expect(e.id, id);
      expect(e.type, 'journal.approve');
      expect(e.params, {'entryId': 'e-9', 'branchId': 3});
      expect(e.expectedVersion, 'v7');
      expect(e.issuedAt, iat);
      expect(e.expiresAt, iat + 604800000);
      expect(e.pinAt, iat - 50000);
    });

    test('signature is ed25519: format and deterministic', () async {
      expect(signed.signature, startsWith('ed25519:'));
      final again = await signCommandEnvelope(env, device);
      expect(again.signature, signed.signature);
    });

    test('signature verifies with plain PayloadVerifier over the canonical bytes', () async {
      final pv = PayloadVerifier.fromBase64(devicePub);
      expect(await pv.verify(signed.envelope, signed.signature), isTrue);
    });

    test('wire JSON round trip still verifies', () async {
      final wire = jsonEncode(signed.toJson());
      final back = SignedCommand.fromJson(jsonDecode(wire));
      final v = await verify(back.envelope, back.signature);
      expect(v.accepted, isTrue, reason: v.rejection);
    });

    test('key order does not change the signature', () async {
      final m = signed.envelope;
      final reversed = <String, Object?>{
        for (final k in m.keys.toList().reversed) k: m[k],
      };
      expect(canonicalJson(reversed), canonicalJson(m));
      final v = await verify(reversed, signed.signature);
      expect(v.accepted, isTrue, reason: v.rejection);
    });

    // Every single-field tamper must fail. `aud` is caught earlier by the
    // audience check, the rest by the signature.
    final tampers = <String, Object?>{
      'ctx': 'picpos.admin.cmd.v2',
      'v': 2,
      'aud': 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF',
      'did': 'dev-2',
      'uid': 'user-2',
      'id': 'ffffffffffffffffffffffffffffffff',
      'type': 'journal.reject',
      'params': {'entryId': 'e-10', 'branchId': 3},
      'ev': 'v8',
      'iat': iat + 1,
      'exp': iat + 604800001,
      'pinAt': iat - 49999,
    };
    for (final f in tampers.entries) {
      test('tampering "${f.key}" is rejected', () async {
        final m = {...signed.envelope, f.key: f.value};
        final v = await verify(m, signed.signature, did: null, uid: null);
        expect(v.accepted, isFalse);
        expect(v.envelope, isNull);
        expect(v.rejection, isNotNull);
        if (f.key == 'aud') {
          expect(v.rejection, CommandRejectCodes.audienceMismatch);
        } else if (f.key == 'ctx' || f.key == 'v') {
          expect(v.rejection, CommandRejectCodes.malformedCommand);
        } else {
          expect(v.rejection, CommandRejectCodes.signatureInvalid);
        }
      });
    }

    test('tampering a nested param value or adding a param is rejected', () async {
      for (final p in [
        {'entryId': 'e-9', 'branchId': 4},
        {'entryId': 'e-9', 'branchId': 3, 'extra': true},
        {'entryId': 'e-9'},
      ]) {
        final m = {...signed.envelope, 'params': p};
        final v = await verify(m, signed.signature);
        expect(v.rejection, CommandRejectCodes.signatureInvalid);
      }
    });

    test('removing or adding a top-level field is rejected', () async {
      final removed = {...signed.envelope}..remove('pinAt');
      expect((await verify(removed, signed.signature)).accepted, isFalse);
      final added = {...signed.envelope, 'admin': true};
      expect((await verify(added, signed.signature)).accepted, isFalse);
    });

    test('wrong signing key is rejected', () async {
      final other = await PayloadSigner.fromSeed(otherSeed);
      final v = await verify(
        signed.envelope,
        signed.signature,
        key: await other.publicKeyBase64(),
      );
      expect(v.rejection, CommandRejectCodes.signatureInvalid);
    });

    test('unknown device key', () async {
      final v = await verifyCommandEnvelope(
        signed.envelope,
        signed.signature,
        devicePublicKeyBase64: null,
        expectedAudience: aud,
        now: t0,
      );
      expect(v.rejection, CommandRejectCodes.deviceKeyUnknown);
    });

    test('a snapshot-style signature (no command ctx) cannot pass as a command', () async {
      final desktop = await PayloadSigner.fromSeed(desktopSeed);
      final snap = {'kind': 'kpi.today', 'scope': 'all', 'asOf': t0.toIso8601String()};
      final v = await verify(snap, await desktop.sign(snap));
      expect(v.accepted, isFalse);
    });
  });

  group('unsigned / malformed', () {
    test('missing signature -> unsigned_command', () async {
      expect((await verify(signed.envelope, null)).rejection, CommandRejectCodes.unsignedCommand);
      expect((await verify(signed.envelope, '')).rejection, CommandRejectCodes.unsignedCommand);
    });
    test('bad signature strings never throw and never verify', () async {
      final good = signed.signature.substring('ed25519:'.length);
      final cases = <String>[
        'ed25519:',
        'ed25519:%%%not-base64%%%',
        'ed25519:AAAA',
        'rsa:$good',
        good,
        'ed25519:$good$good',
        ' ${signed.signature}',
        'ED25519:$good',
        'ed25519:${'A' * 86}==',
      ];
      for (final s in cases) {
        final v = await verify(signed.envelope, s);
        expect(v.accepted, isFalse, reason: s);
        expect(v.rejection, CommandRejectCodes.signatureInvalid, reason: s);
      }
    });
    test('non-object envelopes are malformed', () async {
      for (final e in <Object?>[null, 'x', 7, <Object?>[], true]) {
        final v = await verify(e, signed.signature);
        expect(v.rejection, CommandRejectCodes.malformedCommand, reason: '$e');
      }
    });
    test('wrong field types and shapes are malformed', () async {
      final m = signed.envelope;
      final bad = <Map<String, Object?>>[
        {...m, 'iat': '1'},
        {...m, 'iat': 1.5},
        {...m, 'exp': null},
        {...m, 'pinAt': 'x'},
        {...m, 'params': 'x'},
        {...m, 'params': [1]},
        {...m, 'id': 5},
        {...m, 'id': 'abc'},
        {...m, 'type': ''},
        {...m, 'type': 3},
        {...m, 'did': ''},
        {...m, 'uid': null},
        {...m, 'aud': 1},
        {...m, 'ev': <Object?>[]},
        {...m, 'ev': 2.5},
      ];
      for (final e in bad) {
        final v = await verify(e, signed.signature);
        expect(v.rejection, CommandRejectCodes.malformedCommand, reason: '$e');
      }
    });
    test('SignedCommand.fromJson rejects malformed wire', () {
      for (final j in <Object?>[null, 'x', <String, Object?>{}, {'envelope': 1, 'sig': 's'}, {'envelope': <String, Object?>{}, 'sig': 5}]) {
        expect(() => SignedCommand.fromJson(j), throwsFormatException, reason: '$j');
      }
    });
    test('CommandEnvelope.fromJson throws FormatException on junk', () {
      expect(() => CommandEnvelope.fromJson({'ctx': 'x'}), throwsFormatException);
    });
  });

  group('audience / identity', () {
    test('aud of another desktop -> audience_mismatch', () async {
      final other = await PayloadSigner.fromSeed(otherSeed);
      final v = await verify(
        signed.envelope,
        signed.signature,
        audience: await commandAudience(await other.publicKeyBase64()),
      );
      expect(v.rejection, CommandRejectCodes.audienceMismatch);
    });
    test('did / uid not matching the registry -> rejected', () async {
      final d = await verify(signed.envelope, signed.signature, did: 'dev-X');
      expect(d.rejection, CommandRejectCodes.deviceKeyUnknown);
      final u = await verify(signed.envelope, signed.signature, uid: 'user-X');
      expect(u.rejection, CommandRejectCodes.userMismatch);
    });
  });

  group('time rules (desktop)', () {
    Future<CommandVerdict> at(DateTime now) => verify(signed.envelope, signed.signature, now: now);
    final exp = DateTime.fromMillisecondsSinceEpoch(iat + 604800000, isUtc: true);

    test('valid from issuance to exp, and within the 2 minute slack', () async {
      expect((await at(t0)).accepted, isTrue);
      expect((await at(exp)).accepted, isTrue);
      expect((await at(exp.add(const Duration(minutes: 2)))).accepted, isTrue);
    });
    test('1 ms past exp + slack -> command_expired', () async {
      final v = await at(exp.add(const Duration(minutes: 2, milliseconds: 1)));
      expect(v.rejection, CommandRejectCodes.commandExpired);
    });
    test('iat in the future beyond 5 minutes -> clock_skew; at 5 minutes ok', () async {
      expect((await at(t0.subtract(const Duration(minutes: 5)))).accepted, isTrue);
      final v = await at(t0.subtract(const Duration(minutes: 5, milliseconds: 1)));
      expect(v.rejection, CommandRejectCodes.clockSkew);
    });
    test('exp - iat must be within (0, 7d]', () async {
      for (final delta in [604800001, 0, -1]) {
        final m = {...signed.envelope, 'exp': iat + delta};
        final s = await signMap(m);
        final v = await verify(s.envelope, s.signature);
        expect(v.rejection, CommandRejectCodes.invalidExpiry, reason: '$delta');
      }
      final shorter = await signMap({...signed.envelope, 'exp': iat + 1000});
      expect((await verify(shorter.envelope, shorter.signature)).accepted, isTrue);
    });
    test('pinAt older than 5 minutes or after iat -> pin_required', () async {
      for (final pin in [iat - 300001, iat + 1]) {
        final s = await signMap({...signed.envelope, 'pinAt': pin});
        final v = await verify(s.envelope, s.signature);
        expect(v.rejection, CommandRejectCodes.pinRequired, reason: '$pin');
      }
      for (final pin in [iat - 300000, iat]) {
        final s = await signMap({...signed.envelope, 'pinAt': pin});
        expect((await verify(s.envelope, s.signature)).accepted, isTrue, reason: '$pin');
      }
    });
  });

  group('time rules (cloud admission of a new command)', () {
    test('accepts exact 7d, rejects other lifetimes and skew', () async {
      expect(env.admissionRejection(t0), isNull);
      expect(env.admissionRejection(t0.add(const Duration(minutes: 10))), isNull);
      expect(env.admissionRejection(t0.add(const Duration(minutes: 10, milliseconds: 1))),
          CommandRejectCodes.clockSkew);
      expect(env.admissionRejection(t0.subtract(const Duration(minutes: 2))), isNull);
      expect(env.admissionRejection(t0.subtract(const Duration(minutes: 2, milliseconds: 1))),
          CommandRejectCodes.clockSkew);
      final shorter = CommandEnvelope.fromJson({...env.toJson(), 'exp': iat + 1000});
      expect(shorter.admissionRejection(t0), CommandRejectCodes.invalidExpiry);
      final stale = CommandEnvelope.fromJson({...env.toJson(), 'pinAt': iat - 300001});
      expect(stale.admissionRejection(t0), CommandRejectCodes.pinRequired);
    });
  });

  group('nonce', () {
    test('a nonce already seen -> command_replayed, a fresh one passes', () async {
      final seen = <String>{id};
      final dup = await verify(signed.envelope, signed.signature, isNonceUsed: seen.contains);
      expect(dup.rejection, CommandRejectCodes.commandReplayed);
      final fresh = await verify(signed.envelope, signed.signature, isNonceUsed: <String>{}.contains);
      expect(fresh.accepted, isTrue);
    });
    test('ledger-style use: second verify of the same id is replayed', () async {
      final used = <String>{};
      final a = await verify(signed.envelope, signed.signature, isNonceUsed: used.contains);
      expect(a.accepted, isTrue);
      used.add(a.envelope!.id);
      final b = await verify(signed.envelope, signed.signature, isNonceUsed: used.contains);
      expect(b.rejection, CommandRejectCodes.commandReplayed);
    });
    test('replay is checked only after the signature (forged id leaks nothing)', () async {
      final forged = {...signed.envelope, 'type': 'journal.reject'};
      final v = await verify(forged, signed.signature, isNonceUsed: (_) => true);
      expect(v.rejection, CommandRejectCodes.signatureInvalid);
    });
  });

  group('canonical parity phone <-> desktop', () {
    test('golden canonical string (sorted keys, ints, no whitespace)', () {
      expect(
        canonicalJson(env.toJson()),
        '{"aud":"$aud","ctx":"picpos.admin.cmd.v1","did":"dev-1","ev":"v7",'
        '"exp":${iat + 604800000},"iat":$iat,"id":"$id","params":{"branchId":3,"entryId":"e-9"},'
        '"pinAt":${iat - 50000},"type":"journal.approve","uid":"user-1","v":1}',
      );
    });
    test('phone-built map and desktop-decoded wire JSON give identical bytes', () async {
      final phone = CommandEnvelope.build(
        aud: aud,
        deviceId: 'dev-1',
        userId: 'user-1',
        id: id,
        type: 'leave.approve',
        params: {
          'note': 'موافقة — إجازة \u00e9 😀 "q" \\ /',
          'days': [3, 4],
          'nested': {'z': null, 'a': true},
        },
        expectedVersion: 12,
        iat: iat,
        pinAt: iat,
      );
      final sc = await signCommandEnvelope(phone, device);
      final phoneBytes = canonicalJsonBytes(sc.envelope);
      // What the desktop receives: jsonEncode -> bytes -> jsonDecode.
      final wire = utf8.decode(utf8.encode(jsonEncode(sc.toJson())));
      final desk = SignedCommand.fromJson(jsonDecode(wire));
      expect(canonicalJsonBytes(desk.envelope), phoneBytes);
      final v = await verify(desk.envelope, desk.signature);
      expect(v.accepted, isTrue, reason: v.rejection);
      expect(canonicalJsonBytes(v.envelope!.toJson()), phoneBytes);
      expect(v.envelope!.expectedVersion, 12);
    });
    test('re-serialized envelope (parse -> toJson) is byte-identical', () {
      final again = CommandEnvelope.fromJson(env.toJson());
      expect(canonicalJsonBytes(again.toJson()), canonicalJsonBytes(env.toJson()));
    });
    test('null expectedVersion survives and verifies', () async {
      final e = CommandEnvelope.build(
        aud: aud, deviceId: 'dev-1', userId: 'user-1', id: id,
        type: 'leave.approve', params: const {}, iat: iat, pinAt: iat,
      );
      final sc = await signCommandEnvelope(e, device);
      final v = await verify(sc.envelope, sc.signature);
      expect(v.accepted, isTrue, reason: v.rejection);
      expect(v.envelope!.expectedVersion, isNull);
    });
  });

  group('bindProof', () {
    late String bind;
    setUp(() => bind = base64Url.encode(List<int>.generate(32, (i) => 7 * i + 1)).replaceAll('=', ''));

    test('newPairingBind is 32 random bytes, url-safe without padding', () {
      final a = newPairingBind();
      expect(a, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
      expect(decodePairingBind(a), hasLength(32));
      expect(newPairingBind(), isNot(a));
    });
    test('decodePairingBind rejects wrong length / junk', () {
      for (final s in ['', 'abc', 'A' * 44, '!' * 43, '${bind}AA']) {
        expect(() => decodePairingBind(s), throwsFormatException, reason: s);
      }
    });
    test('proof is deterministic base64url and verifies', () {
      final p = computeBindProof(bind: bind, deviceId: 'dev-1', devicePublicKey: devicePub, cloudCode: 'ABCDEFGH');
      expect(p, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
      expect(computeBindProof(bind: bind, deviceId: 'dev-1', devicePublicKey: devicePub, cloudCode: 'ABCDEFGH'), p);
      expect(verifyBindProof(proof: p, bind: bind, deviceId: 'dev-1', devicePublicKey: devicePub, cloudCode: 'ABCDEFGH'), isTrue);
    });
    test('the cloud code is normalized like PairingOffer.normalizeCode', () {
      final p = computeBindProof(bind: bind, deviceId: 'd', devicePublicKey: devicePub, cloudCode: 'ABCDEFGH');
      expect(verifyBindProof(proof: p, bind: bind, deviceId: 'd', devicePublicKey: devicePub, cloudCode: 'abcd-efgh'), isTrue);
    });
    test('proof matches an independent HMAC-SHA256 of the documented message', () {
      final msg = 'picpos.admin.devkey.v1|dev-1|$devicePub|ABCDEFGH';
      expect(msg, startsWith(bindProofContext));
      final expected = base64Url
          .encode(Hmac(sha256, decodePairingBind(bind)).convert(utf8.encode(msg)).bytes)
          .replaceAll('=', '');
      expect(computeBindProof(bind: bind, deviceId: 'dev-1', devicePublicKey: devicePub, cloudCode: 'ABCDEFGH'), expected);
    });
    test('any changed input or a wrong/malformed proof fails', () async {
      final other = await (await PayloadSigner.fromSeed(otherSeed)).publicKeyBase64();
      final p = computeBindProof(bind: bind, deviceId: 'dev-1', devicePublicKey: devicePub, cloudCode: 'ABCDEFGH');
      bool v({String? proof, String? b, String? d, String? k, String? c}) => verifyBindProof(
        proof: proof ?? p,
        bind: b ?? bind,
        deviceId: d ?? 'dev-1',
        devicePublicKey: k ?? devicePub,
        cloudCode: c ?? 'ABCDEFGH',
      );
      expect(v(), isTrue);
      expect(v(d: 'dev-2'), isFalse);
      expect(v(k: other), isFalse); // cloud swaps the device key
      expect(v(c: 'ABCDEFGJ'), isFalse);
      expect(v(b: newPairingBind()), isFalse);
      expect(v(proof: ''), isFalse);
      expect(v(proof: 'x'), isFalse);
      expect(v(proof: '${p.substring(0, 42)}A' == p ? 'B$p' : '${p.substring(0, 42)}A'), isFalse);
      expect(v(proof: '$p='), isFalse);
      expect(v(b: 'not-a-bind'), isFalse); // never throws
    });
  });

  group('PairingOffer v2', () {
    late String desktopKey;
    late String bind;
    setUp(() async {
      desktopKey = await (await PayloadSigner.fromSeed(desktopSeed)).publicKeyBase64();
      bind = newPairingBind();
    });

    test('v1 unchanged: no bind -> v:1 JSON without a bind key', () {
      final j = PairingOffer(cloudUrl: Uri.parse('https://c.example'), code: 'ABCDEFGH', desktopSigningKey: desktopKey).toQrJson();
      expect(j['v'], 1);
      expect(j.containsKey('bind'), isFalse);
      final o = PairingOffer.fromQr(jsonEncode(j));
      expect(o.bind, isNull);
    });
    test('v2 round trip carries bind', () {
      final qr = jsonEncode(PairingOffer(
        cloudUrl: Uri.parse('https://c.example'), code: 'ABCDEFGH', desktopSigningKey: desktopKey, company: 'ش', bind: bind,
      ).toQrJson());
      expect(jsonDecode(qr)['v'], 2);
      final o = PairingOffer.fromQr(qr);
      expect(o.bind, bind);
      expect(o.desktopSigningKey, desktopKey);
      expect(o.company, 'ش');
    });
    test('v2 with missing/invalid bind is invalid_qr', () {
      Map<String, Object?> base() => {'v': 2, 'cloudUrl': 'https://c.example', 'cloudCode': 'ABCDEFGH', 'desktopSigningKey': desktopKey};
      for (final b in <Object?>[null, '', 5, 'short', 'A' * 44]) {
        expect(
          () => PairingOffer.fromQr(jsonEncode({...base(), 'bind': ?b})),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', 'invalid_qr')),
          reason: '$b',
        );
      }
    });
    test('unknown versions are still rejected', () {
      for (final v in [0, 3, '2', null]) {
        expect(
          () => PairingOffer.fromQr(jsonEncode({'v': v, 'cloudUrl': 'https://c.example', 'cloudCode': 'ABCDEFGH', 'desktopSigningKey': desktopKey, 'bind': bind})),
          throwsFormatException,
          reason: '$v',
        );
      }
    });
    test('manual offers have no bind', () {
      expect(PairingOffer.manual(url: 'https://c.example', code: 'ABCDEFGH').bind, isNull);
    });
    test('CloudPairingQr: encode/parse v2 for admin, toOffer keeps bind; v1 unchanged', () {
      final now = DateTime.utc(2026, 1, 1);
      final raw = CloudPairingQr.encode(
        kind: CloudPairingKind.admin, cloudUrl: 'https://c.example', code: 'ABCDEFGH', desktopSigningKey: desktopKey, bind: bind,
      );
      expect(jsonDecode(raw)['v'], 2);
      final q = CloudPairingQr.parse(raw, expected: CloudPairingKind.admin, now: now);
      expect(q.bind, bind);
      expect(q.toOffer().bind, bind);
      final v1 = CloudPairingQr.encode(
        kind: CloudPairingKind.admin, cloudUrl: 'https://c.example', code: 'ABCDEFGH', desktopSigningKey: desktopKey,
      );
      expect(jsonDecode(v1)['v'], 1);
      expect(CloudPairingQr.parse(v1, expected: CloudPairingKind.admin, now: now).bind, isNull);
      // v2 without bind, or a LAN v2 payload (fp), is still refused.
      final noBind = jsonEncode({...jsonDecode(raw) as Map, 'bind': null});
      expect(() => CloudPairingQr.parse(noBind, expected: CloudPairingKind.admin, now: now), throwsFormatException);
      expect(() => CloudPairingQr.parse(raw, expected: CloudPairingKind.rep, now: now), throwsFormatException);
    });
  });

  group('contracts', () {
    test('SnapshotKinds.adminDevices + capability', () {
      expect(SnapshotKinds.adminDevices, 'admin.devices');
      expect(SnapshotKinds.approvals, isNot(contains(SnapshotKinds.adminDevices)));
      expect(AdminCapabilities.commandsV2, 'commands.v2');
    });
    test('reject codes are exactly the documented set', () {
      expect(CommandRejectCodes.all, {
        'unsigned_command',
        'signature_invalid',
        'device_key_unknown',
        'device_key_unverified',
        'device_revoked',
        'audience_mismatch',
        'command_expired',
        'clock_skew',
        'invalid_expiry',
        'pin_required',
        'remote_commands_disabled',
        // S1 additions
        'malformed_command',
        'user_mismatch',
        'command_replayed',
        // LITE-3e: the host's edition does not include the command's feature
        'edition_not_enabled',
        // CON-C: unexpected execution error / no cash safe for a cash refund
        'execution_failed',
        'no_cash_safe',
      });
      expect(CommandRejectCodes.executionFailed, 'execution_failed');
      expect(CommandRejectCodes.noCashSafe, 'no_cash_safe');
      expect(CommandRejectCodes.unsignedCommand, 'unsigned_command');
      expect(CommandRejectCodes.remoteCommandsDisabled, 'remote_commands_disabled');
    });
  });
}
