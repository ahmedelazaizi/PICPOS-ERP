// FYA-A / d2: the activation-code verifier. Every code is signed inside the test
// with a key pair generated here; no real key is involved.
import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_keys.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_verifier.dart';

const _machine = '0123456789ABCDEF';
const _other = 'FEDCBA9876543210';
final _issuedAt = DateTime.utc(2026, 12, 14, 10);
final _expires = _issuedAt.add(const Duration(hours: 168));

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');

late SimpleKeyPair _kp1;
late SimpleKeyPair _kp2;
late SimpleKeyPair _stranger;
late FyActivationVerifier _verifier;
final _alg = Ed25519();

FyActivationPayload _payload({
  int ver = 1,
  int kid = 1,
  String machine = _machine,
  DateTime? issuedAt,
  int nonce = 0xA1B2C3D4,
}) =>
    FyActivationPayload(
      ver: ver,
      kid: kid,
      subject: fyMachineIdToSubject(machine)!,
      fyStartDays: DateTime.utc(2027, 1, 1).difference(kFyDayEpoch).inDays,
      issuedAtHours: (issuedAt ?? _issuedAt).difference(kFyHourEpoch).inHours,
      nonce: nonce,
    );

/// Signs [bytes] (default: the domain-separated message) and returns the text.
Future<String> _code(
  FyActivationPayload p, {
  SimpleKeyPair? signer,
  bool withPrefix = true,
  List<int> Function(List<int>)? tamperPayload,
  List<int> Function(List<int>)? tamperSignature,
}) async {
  final bytes = p.toBytes();
  final message = withPrefix ? signedMessage(p) : bytes;
  final sig = (await _alg.sign(message, keyPair: signer ?? _kp1)).bytes;
  return FyCodeText.encodeRaw(
    tamperPayload == null ? bytes : tamperPayload(bytes),
    tamperSignature == null ? sig : tamperSignature(sig),
  );
}

List<int> _flip(List<int> b, int index, [int bit = 0]) =>
    [...b]..[index] ^= 1 << bit;

Future<FyActivationResult> _verify(
  String text, {
  String machine = _machine,
  DateTime? now,
  DateTime? floor,
  FyActivationVerifier? verifier,
}) =>
    (verifier ?? _verifier).verify(
      text,
      machineId: machine,
      nowUtc: now ?? _issuedAt.add(const Duration(hours: 1)),
      trustedFloor: floor,
    );

void _rejected(FyActivationResult r, FyActivationRejection why) {
  expect(r.isValid, isFalse);
  expect(r.payload, isNull, reason: 'no payload may leak on rejection');
  expect(r.rejection, why);
}

void main() {
  setUpAll(() async {
    _kp1 = await _alg.newKeyPair();
    _kp2 = await _alg.newKeyPair();
    _stranger = await _alg.newKeyPair();
    _verifier = FyActivationVerifier({
      1: _b64u((await _kp1.extractPublicKey()).bytes),
      2: _b64u((await _kp2.extractPublicKey()).bytes),
    });
  });

  group('valid code', () {
    test('is accepted and exposes the authenticated fields', () async {
      final r = await _verify(await _code(_payload()));
      expect(r.isValid, isTrue);
      expect(r.rejection, isNull);
      expect(r.payload!.subjectHex, _machine);
      expect(r.payload!.fyStart, DateTime.utc(2027, 1, 1));
      expect(r.payload!.issuedAtUtc, _issuedAt);
      expect(r.payload!.kid, 1);
      expect(r.payload!.nonce, 0xA1B2C3D4);
    });

    test('the reserve key (kid 2) works with its own signature', () async {
      expect((await _verify(await _code(_payload(kid: 2), signer: _kp2))).isValid,
          isTrue);
    });

    test('kid 2 signed by the kid 1 key is a signature failure', () async {
      _rejected(await _verify(await _code(_payload(kid: 2), signer: _kp1)),
          FyActivationRejection.signature);
    });

    test('hand-typed spelling and a differently written machine id work',
        () async {
      final t = (await _code(_payload()))
          .toLowerCase()
          .replaceAll('O', '0')
          .replaceAll('-', ' ');
      expect((await _verify(t, machine: '0123-4567-89ab-cdef')).isValid, isTrue);
    });
  });

  group('text errors', () {
    test('garbage and truncated codes are format errors', () async {
      final good = await _code(_payload());
      _rejected(await _verify(''), FyActivationRejection.format);
      _rejected(await _verify('hello'), FyActivationRejection.format);
      _rejected(await _verify(good.substring(0, good.length - 6)),
          FyActivationRejection.format);
    });

    test('a copy error is a typo, not a forgery', () async {
      final good = await _code(_payload());
      final i = good.indexOf('-') + 3;
      final bad = '${good.substring(0, i)}${good[i] == 'A' ? 'B' : 'A'}${good.substring(i + 1)}';
      _rejected(await _verify(bad), FyActivationRejection.typo);
    });
  });

  group('forged codes are signature failures', () {
    test('one flipped signature bit', () async {
      for (final i in [0, 31, 63]) {
        _rejected(
            await _verify(await _code(_payload(),
                tamperSignature: (s) => _flip(s, i, 3))),
            FyActivationRejection.signature);
      }
    });

    test('one flipped payload bit with check characters recomputed', () async {
      // encodeRaw recomputes the check characters, so only the signature can
      // catch it. Bytes 9..17 are the fyStart / issuedAt / nonce fields.
      for (final i in [9, 11, 14, 17]) {
        _rejected(
            await _verify(
                await _code(_payload(), tamperPayload: (b) => _flip(b, i))),
            FyActivationRejection.signature);
      }
    });

    test('signed by a different key', () async {
      _rejected(await _verify(await _code(_payload(), signer: _stranger)),
          FyActivationRejection.signature);
    });

    test('signed without the PICPOS-FYA1 prefix', () async {
      _rejected(await _verify(await _code(_payload(), withPrefix: false)),
          FyActivationRejection.signature);
    });

    test('an all-zero signature', () async {
      _rejected(
          await _verify(await _code(_payload(),
              tamperSignature: (s) => List<int>.filled(64, 0))),
          FyActivationRejection.signature);
    });

    test('payload for another company forged by editing the subject is a '
        'signature failure, not wrongCompany (fields unread before the '
        'signature)', () async {
      final r = await _verify(await _code(_payload(machine: _other),
          tamperPayload: (b) => [...b]..setRange(1, 9, fyMachineIdToSubject(_machine)!)));
      _rejected(r, FyActivationRejection.signature);
      final r2 = await _verify(await _code(_payload(),
          tamperPayload: (b) => _flip(b, 3)));
      _rejected(r2, FyActivationRejection.signature);
    });
  });

  group('version and key selection', () {
    test('an unknown format version is refused as version', () async {
      _rejected(await _verify(await _code(_payload(ver: 2))),
          FyActivationRejection.version);
      _rejected(await _verify(await _code(_payload(ver: 0))),
          FyActivationRejection.version);
    });

    test('an unknown kid is refused as unknownKey', () async {
      for (final kid in [0, 3, 15]) {
        _rejected(await _verify(await _code(_payload(kid: kid))),
            FyActivationRejection.unknownKey);
      }
    });

    test('a placeholder key rejects everything, even a perfect code', () async {
      final pub = _b64u((await _kp1.extractPublicKey()).bytes);
      final v = FyActivationVerifier({1: kFyPublicKeyPlaceholder, 2: pub});
      final code = await _code(_payload());
      _rejected(await _verify(code, verifier: v),
          FyActivationRejection.notConfigured);
      // the other slot keeps working
      expect(
          (await _verify(await _code(_payload(kid: 2), signer: _kp2),
                  verifier: FyActivationVerifier(
                      {1: pub, 2: _b64u((await _kp2.extractPublicKey()).bytes)})))
              .isValid,
          isTrue);
    });

    test('the compiled keys are the real ones; a test-key code is refused',
        () async {
      expect(kFyActivationPublicKeys.keys, containsAll([1, 2]));
      // الأصابع: أول 16 خانة سداسية من SHA-256 لبايتات المفتاح العام (32 بايت)،
      // كما طبعتها أداة التوليد عند المالك (2026-12-15).
      const fingerprints = {1: 'd295b11c0a5a4a26', 2: 'ff84b5b546794dd2'};
      for (final e in fingerprints.entries) {
        final b64 = kFyActivationPublicKeys[e.key]!;
        expect(b64, isNot(kFyPublicKeyPlaceholder));
        final bytes = base64Url.decode(base64Url.normalize(b64));
        expect(bytes.length, 32);
        expect(sha256.convert(bytes).toString().substring(0, 16), e.value,
            reason: 'kid ${e.key} public key does not match its fingerprint');
      }
      // مفتاحُ الاختبار ليس المفتاحَ الحقيقي: رمزٌ موقَّعٌ به يُرفض بالتوقيع.
      final prod = FyActivationVerifier.production();
      for (final kid in [1, 2]) {
        _rejected(
            await _verify(await _code(_payload(kid: kid)), verifier: prod),
            FyActivationRejection.signature);
      }
    });
    test('a malformed key is treated as not configured', () async {
      final code = await _code(_payload());
      for (final bad in ['', 'AAAA', '!!!!', _b64u(List.filled(31, 1))]) {
        _rejected(await _verify(code, verifier: FyActivationVerifier({1: bad})),
            FyActivationRejection.notConfigured);
      }
    });
  });

  group('company', () {
    test('a validly signed code for another machine is wrongCompany', () async {
      _rejected(await _verify(await _code(_payload(machine: _other))),
          FyActivationRejection.wrongCompany);
    });

    test('a malformed local machine id never matches', () async {
      final code = await _code(_payload());
      for (final m in ['', 'XYZ', '0123456789ABCDE']) {
        _rejected(await _verify(code, machine: m),
            FyActivationRejection.wrongCompany);
      }
    });
  });

  group('validity window (7 days from the issue hour)', () {
    test('exactly +168h is accepted, +168h +1 minute is expired', () async {
      final code = await _code(_payload());
      expect((await _verify(code, now: _expires)).isValid, isTrue);
      _rejected(
          await _verify(code, now: _expires.add(const Duration(minutes: 1))),
          FyActivationRejection.expired);
      _rejected(
          await _verify(code, now: _expires.add(const Duration(seconds: 1))),
          FyActivationRejection.expired);
    });

    test('exactly 24h behind is accepted, 24h +1 minute behind is clockBehind',
        () async {
      final code = await _code(_payload());
      final edge = _issuedAt.subtract(const Duration(hours: 24));
      expect((await _verify(code, now: edge)).isValid, isTrue);
      _rejected(
          await _verify(code, now: edge.subtract(const Duration(minutes: 1))),
          FyActivationRejection.clockBehind);
    });

    test('a local (non-UTC) DateTime is compared as the same instant',
        () async {
      final code = await _code(_payload());
      expect((await _verify(code, now: _expires.toLocal())).isValid, isTrue);
      _rejected(
          await _verify(code,
              now: _expires.add(const Duration(minutes: 1)).toLocal()),
          FyActivationRejection.expired);
    });

    test('the window is judged only after the signature and the company',
        () async {
      final stale = _issuedAt.subtract(const Duration(days: 30));
      final forged = await _code(_payload(issuedAt: stale),
          signer: _stranger);
      _rejected(await _verify(forged), FyActivationRejection.signature);
      _rejected(
          await _verify(await _code(_payload(machine: _other, issuedAt: stale))),
          FyActivationRejection.wrongCompany);
    });
  });

  group('trustedFloor (largest signed issuedAt already accepted)', () {
    test('a floor after the code expiry means the clock was rolled back',
        () async {
      final code = await _code(_payload());
      final r = await _verify(code,
          floor: _expires.add(const Duration(minutes: 1)));
      _rejected(r, FyActivationRejection.expired);
      expect(r.clockRolledBack, isTrue);
    });

    test('a floor equal to the expiry, earlier, or absent does not block',
        () async {
      final code = await _code(_payload());
      expect((await _verify(code, floor: _expires)).isValid, isTrue);
      expect((await _verify(code, floor: _issuedAt)).isValid, isTrue);
      expect((await _verify(code, floor: null)).isValid, isTrue);
    });

    test('a plain expiry is not flagged as a rolled-back clock', () async {
      final r = await _verify(await _code(_payload()),
          now: _expires.add(const Duration(days: 2)));
      _rejected(r, FyActivationRejection.expired);
      expect(r.clockRolledBack, isFalse);
    });
  });
}
