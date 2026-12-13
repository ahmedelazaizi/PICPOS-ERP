// Edition gate B-1a: edition/modules claims in the signed PP2 key (RC1 = full).
// Key pairs are generated in memory; no tool/ script and no real key file.
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';
import 'package:picpos_erp/core/edition/license_payload.dart';
import 'package:picpos_erp/core/utils/license_encoding.dart';
import 'package:picpos_erp/services/license_service.dart';

const _m = 'MACHINE-A';
const _issued = '2026-01-01T00:00:00.000Z';

class _Signer {
  _Signer(this.keyPair, this.verifier);
  final SimpleKeyPair keyPair;
  final LicenseVerifier verifier;
  static final _alg = Ed25519();

  static Future<_Signer> create() async {
    final kp = await _alg.newKeyPair();
    final pub = await kp.extractPublicKey();
    return _Signer(kp, LicenseVerifier(encodeUnpaddedBase64Url(pub.bytes)));
  }

  Future<String> sign(Map<String, Object?> payload, {SimpleKeyPair? by}) async {
    final bytes = utf8.encode(jsonEncode(payload));
    final sig = await _alg.sign(bytes, keyPair: by ?? keyPair);
    return 'PP2-${encodeUnpaddedBase64Url(bytes)}.'
        '${encodeUnpaddedBase64Url(sig.bytes)}';
  }
}

Map<String, Object?> _base([Map<String, Object?> extra = const {}]) =>
    {'v': 2, 'machineId': _m, 'issuedAt': _issued, ...extra};

void main() {
  late _Signer s;
  setUp(() async => s = await _Signer.create());

  Future<LicenseVerification> check(Map<String, Object?> p) async =>
      s.verifier.verifyDetailed(await s.sign(p), _m);

  test('T1 key without edition is full with no modules', () async {
    final r = await check(_base());
    expect(r.isValid, isTrue);
    expect(r.claims!.edition, 'full');
    expect(r.claims!.modules, isEmpty);
    expect(r.claims!.licenseId, isNull);
  });

  test('T2 explicit full + modules + licenseId round-trip', () async {
    final r = await check(_base(
        {'edition': 'full', 'modules': ['pos_core', 'reports'], 'licenseId': 'L-1'}));
    expect(r.isValid, isTrue);
    expect(r.claims!.edition, 'full');
    expect(r.claims!.modules, ['pos_core', 'reports']);
    expect(r.claims!.licenseId, 'L-1');
  });

  test('T3 restricted editions are rejected in RC1', () async {
    for (final e in ['restaurant', 'trade']) {
      final key = await s.sign(_base({'edition': e}));
      final r = await s.verifier.verifyDetailed(key, _m);
      expect(r.reason, LicenseRejection.editionUnsupported, reason: e);
      expect(await s.verifier.verify(key, _m), isFalse, reason: e);
    }
  });

  test('T3b lite licence is accepted and carries the lite edition', () async {
    final r = await check(_base({'edition': 'lite'}));
    expect(r.isValid, isTrue);
    expect(r.claims!.edition, 'lite');
  });

  test('T4 invalid edition values are rejected', () async {
    for (final e in <Object?>['gold', 123, null, '']) {
      final r = await check(_base({'edition': e}));
      expect(r.reason, LicenseRejection.editionInvalid, reason: '$e');
    }
  });

  test('T5 invalid modules are rejected', () async {
    final bad = <Object?>[
      'restaurant',
      [1],
      ['a', 'a'],
      List.generate(65, (i) => 'm$i'),
      ['Bad-Id'],
    ];
    for (final m in bad) {
      final r = await check(_base({'modules': m}));
      expect(r.reason, LicenseRejection.modulesInvalid, reason: '$m');
    }
  });

  test('T6 tampering edition full -> lite breaks the signature', () async {
    final key = await s.sign(_base({'edition': 'full'}));
    final sig = key.split('.')[1];
    final forged = utf8.encode(jsonEncode(_base({'edition': 'lite'})));
    final tampered = 'PP2-${encodeUnpaddedBase64Url(forged)}.$sig';
    final r = await s.verifier.verifyDetailed(tampered, _m);
    expect(r.reason, LicenseRejection.signature);
  });

  test('T7 signed by another private key is rejected as signature', () async {
    final other = await Ed25519().newKeyPair();
    final key = await s.sign(_base({'edition': 'full'}), by: other);
    final r = await s.verifier.verifyDetailed(key, _m);
    expect(r.reason, LicenseRejection.signature);
  });

  test('T8 restricting fields are rejected', () async {
    final variants = <Map<String, Object?>>[
      {'expiresAt': '2027-01-01T00:00:00Z'},
      {'limits': {'invoices': 10}},
      {'type': 'trial'},
    ];
    for (final v in variants) {
      final r = await check(_base(v));
      expect(r.reason, LicenseRejection.restrictionUnsupported, reason: '$v');
    }
    // null expiresAt and type=perpetual are not restrictions
    expect((await check(_base({'expiresAt': null, 'type': 'perpetual'}))).isValid,
        isTrue);
  });

  test('T9 unknown non-restricting field is ignored', () async {
    expect((await check(_base({'note': 'hello'}))).isValid, isTrue);
  });

  test('T10 signature is checked before any claim: bad sig + bad edition',
      () async {
    final key = await s.sign(_base({'edition': 'gold'}));
    final parts = key.split('.');
    final other = await Ed25519().newKeyPair();
    final forgedSig = await Ed25519()
        .sign(utf8.encode('x'), keyPair: other); // valid length, wrong sig
    final bad = '${parts[0]}.${encodeUnpaddedBase64Url(forgedSig.bytes)}';
    final r = await s.verifier.verifyDetailed(bad, _m);
    expect(r.reason, LicenseRejection.signature);
  });

  test('T11 buildLicensePayload defaults sign and verify', () async {
    final p = buildLicensePayload(machineId: _m, issuedAt: _issued);
    expect(p['v'], 2);
    expect(p['edition'], 'full');
    expect(p['modules'], isEmpty);
    expect((await check(p)).isValid, isTrue);
  });

  test('machine mismatch / malformed keep their reasons', () async {
    final key = await s.sign(_base());
    expect((await s.verifier.verifyDetailed(key, 'OTHER')).reason,
        LicenseRejection.machine);
    expect((await s.verifier.verifyDetailed('ABCD-EFGH', _m)).reason,
        LicenseRejection.format);
  });
}
