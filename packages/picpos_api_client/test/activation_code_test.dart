import 'dart:convert';
import 'dart:math';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const code = 'ABCD2345EFGH6789';
final key = base64.encode(List.filled(32, 7));
final now = DateTime.utc(2030);

CloudPairingQr parse(String raw) => CloudPairingQr.parse(
    raw, expected: CloudPairingKind.admin, now: now);

String qr({String? act}) => CloudPairingQr.encode(
    kind: CloudPairingKind.admin, cloudUrl: 'https://cloud.example',
    code: 'ABCDEFGH', desktopSigningKey: key, act: act);

void main() {
  test('generated codes are unique, valid and reasonably distributed', () {
    final random = Random(1942);
    final seen = <String>{};
    final counts = {for (final c in alphabet.split('')) c: 0};
    for (var i = 0; i < 5000; i++) {
      final generated = generateActivationCode(random: random);
      expect(generated.length, 16);
      expect(seen.add(generated), isTrue);
      for (final c in generated.split('')) {
        expect(alphabet.contains(c), isTrue);
        counts[c] = counts[c]! + 1;
      }
    }
    for (final count in counts.values) {
      expect(count, inInclusiveRange(2100, 2900));
    }
    expect(generateActivationCode(), matches(RegExp('^[$alphabet]{16}\$')));
  });

  test('canonicalization accepts separators, case and localized digits', () {
    expect(canonicalActivationCode(' abcd-٢٣٤٥ efgh-۶۷۸۹ '), code);
    expect(formatActivationCode(code), 'ABCD-2345-EFGH-6789');
  });

  test('invalid inputs have stable reasons and never disclose input', () {
    for (final entry in {'secret': 'bad_length', 'ABCD2345EFGH6780': 'bad_char'}.entries) {
      try {
        canonicalActivationCode(entry.key);
        fail('invalid input accepted');
      } on ActivationCodeException catch (error) {
        expect(error.reason, entry.value);
        expect(error.toString(), isNot(contains(entry.key)));
      }
    }
  });

  test('password hash requires canonical form', () async {
    final stored = await hashMobilePassword(code, iterations: 1000, salt: List.filled(16, 4));
    expect(await verifyMobilePassword(code, stored), isTrue);
    expect(await verifyMobilePassword('abcd-2345-efgh-6789', stored), isFalse);
    expect(await verifyMobilePassword(canonicalActivationCode('abcd-2345-efgh-6789'), stored), isTrue);
  });

  test('QR round trip carries canonical activation to offers', () {
    final raw = qr(act: code);
    final parsed = parse(raw);
    expect(parsed.act, code);
    expect(parsed.toOffer().act, code);
    final offer = PairingOffer.fromQr(raw);
    expect(offer.act, code);
    expect(offer.toQrJson()['act'], code);
    expect(parsed.toString(), isNot(contains(code)));
    expect(offer.toString(), isNot(contains(code)));
  });

  test('legacy and unknown QR fields remain compatible', () {
    final original = jsonDecode(qr()) as Map<String, dynamic>;
    expect(original.containsKey('act'), isFalse);
    expect(parse(jsonEncode(original)).act, isNull);
    final newer = {...original, 'act': code, 'future': 'ignored'};
    expect(parse(jsonEncode(newer)).act, code);
    final legacyView = {...newer}..remove('act');
    final parsedLegacy = parse(jsonEncode(legacyView));
    expect(parsedLegacy.code, parse(jsonEncode(original)).code);
    expect(parsedLegacy.cloudUrl, parse(jsonEncode(original)).cloudUrl);
    expect(PairingOffer.fromQr(jsonEncode(legacyView)).code, 'ABCDEFGH');
  });

  test('invalid act is rejected without revealing its text', () {
    for (final invalid in ['ABCD2345EFGH6780', null, 42]) {
      final payload = (jsonDecode(qr()) as Map<String, dynamic>)..['act'] = invalid;
      for (final read in [parse, PairingOffer.fromQr]) {
        try {
          read(jsonEncode(payload));
          fail('invalid activation accepted');
        } on FormatException catch (error) {
          expect(error.message, 'invalid_qr');
          if (invalid is String) expect(error.toString(), isNot(contains(invalid)));
        }
      }
    }
  });
}
