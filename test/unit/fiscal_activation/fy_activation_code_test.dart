// FYA-A / d1: encoding of the fiscal-year activation code (golden + property).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';

List<int> _unhex(String h) => [
      for (var i = 0; i < h.length; i += 2)
        int.parse(h.substring(i, i + 2), radix: 16),
    ];

String _hex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

Map<String, dynamic> _golden() => jsonDecode(
    File('test/fixtures/fy_activation_golden.json').readAsStringSync())
    as Map<String, dynamic>;

List<Map<String, dynamic>> _vectors() =>
    (_golden()['vectors'] as List).cast<Map<String, dynamic>>();

FyActivationPayload _payload({int nonce = 0x12345678}) =>
    FyActivationPayload.forDates(
      machineId: '0123456789ABCDEF',
      fyStart: DateTime.utc(2027, 1, 1),
      issuedAtUtc: DateTime.utc(2026, 12, 14, 10),
      nonce: nonce,
    );

/// A syntactically perfect code (the signature is random bytes: d1 never
/// judges signatures).
String _someCode({int nonce = 0x12345678}) => FyCodeText.encodeRaw(
      _payload(nonce: nonce).toBytes(),
      List<int>.generate(64, (i) => (i * 37 + nonce) & 0xFF),
    );

void main() {
  group('golden vectors (shared with the issuer tool tests)', () {
    test('the fixture is marked TEST-ONLY', () {
      final g = _golden();
      expect(g['marker'], 'TEST-ONLY');
      expect(g['warning'], contains('TEST-ONLY'));
    });

    for (final v in _vectors()) {
      test('vector ${v['name']} reproduces byte for byte', () {
        final p = FyActivationPayload.forDates(
          kid: v['kid'] as int,
          machineId: v['machine_id'] as String,
          fyStart: DateTime.parse(v['fy_start'] as String),
          issuedAtUtc:
              kFyHourEpoch.add(Duration(hours: v['issued_at_hours'] as int)),
          nonce: v['nonce'] as int,
        );
        expect(_hex(p.toBytes()), v['payload_hex']);
        final sig = _unhex(v['signature_hex'] as String);
        expect(FyCodeText.encode(p, sig), v['code']);

        final d = FyCodeText.decode(v['code'] as String);
        expect(d.error, isNull);
        expect(_hex(d.code!.payloadBytes), v['payload_hex']);
        expect(_hex(d.code!.signature), v['signature_hex']);
      });
    }
  });

  group('layout', () {
    test('every field sits at its documented byte, big-endian', () {
      final p = FyActivationPayload(
        kid: 5,
        subject: [1, 2, 3, 4, 5, 6, 7, 8],
        fyStartDays: 0x0102,
        issuedAtHours: 0x030405,
        nonce: 0x06070809,
      );
      expect(p.toBytes(), [
        0x15, // ver 1 | kid 5
        1, 2, 3, 4, 5, 6, 7, 8,
        0x01, 0x02,
        0x03, 0x04, 0x05,
        0x06, 0x07, 0x08, 0x09,
      ]);
    });

    test('signed message = PICPOS-FYA1 + payload', () {
      final p = _payload();
      final m = signedMessage(p);
      expect(m.length, 11 + 18);
      expect(ascii.decode(m.sublist(0, 11)), 'PICPOS-FYA1');
      expect(m.sublist(11), p.toBytes());
    });

    test('fyStart is days since 2000-01-01 and issuedAt hours since 2025-01-01',
        () {
      final p = _payload();
      expect(p.fyStart, DateTime.utc(2027, 1, 1));
      expect(p.fyStartDays, DateTime.utc(2027, 1, 1).difference(kFyDayEpoch).inDays);
      expect(p.issuedAtUtc, DateTime.utc(2026, 12, 14, 10));
      expect(p.expiresAtUtc, DateTime.utc(2026, 12, 21, 10));
      expect(p.subjectHex, '0123456789ABCDEF');
    });
  });

  group('round trip at the limits', () {
    final cases = <String, FyActivationPayload>{
      'fyStart 2020-01-01, issuedAt 0': FyActivationPayload.forDates(
        machineId: '0000000000000000',
        fyStart: DateTime.utc(2020, 1, 1),
        issuedAtUtc: kFyHourEpoch,
        nonce: 0,
      ),
      'fyStart 2050-12-31, issuedAt max': FyActivationPayload.forDates(
        kid: 15,
        machineId: 'FFFFFFFFFFFFFFFF',
        fyStart: DateTime.utc(2050, 12, 31),
        issuedAtUtc: kFyHourEpoch.add(const Duration(hours: 0xFFFFFF)),
        nonce: 0xFFFFFFFF,
      ),
    };
    cases.forEach((name, p) {
      test(name, () {
        final sig = List<int>.generate(64, (i) => 255 - i);
        final text = FyCodeText.encode(p, sig);
        final d = FyCodeText.decode(text).code!;
        final back = FyActivationPayload.fromBytes(d.payloadBytes);
        expect(back.kid, p.kid);
        expect(back.subject, p.subject);
        expect(back.fyStart, p.fyStart);
        expect(back.issuedAtHours, p.issuedAtHours);
        expect(back.nonce, p.nonce);
        expect(d.signature, sig);
      });
    });

    test('text shape: 135 characters, 27 groups of 5', () {
      final t = _someCode();
      expect(t, matches(RegExp(r'^([A-Z2-7]{5}-){26}[A-Z2-7]{5}$')));
      expect(t.replaceAll('-', '').length, 135);
    });

    test('payload ranges are enforced', () {
      expect(() => FyActivationPayload(kid: 16, subject: List.filled(8, 0), fyStartDays: 0, issuedAtHours: 0, nonce: 0), throwsArgumentError);
      expect(() => FyActivationPayload(kid: 1, subject: List.filled(7, 0), fyStartDays: 0, issuedAtHours: 0, nonce: 0), throwsArgumentError);
      expect(() => FyActivationPayload(kid: 1, subject: List.filled(8, 0), fyStartDays: 0x10000, issuedAtHours: 0, nonce: 0), throwsArgumentError);
      expect(() => FyActivationPayload(kid: 1, subject: List.filled(8, 0), fyStartDays: 0, issuedAtHours: 0x1000000, nonce: 0), throwsArgumentError);
      expect(() => FyActivationPayload(kid: 1, subject: List.filled(8, 0), fyStartDays: 0, issuedAtHours: 0, nonce: 0x100000000), throwsArgumentError);
      expect(() => FyActivationPayload.fromBytes(List.filled(17, 0)), throwsFormatException);
      expect(() => FyCodeText.encodeRaw(List.filled(18, 0), List.filled(63, 0)), throwsArgumentError);
      expect(() => FyCodeText.encodeRaw(List.filled(19, 0), List.filled(64, 0)), throwsArgumentError);
    });
  });

  group('normalization', () {
    test('look-alike digits map to letters: 0->O 1->I 8->B', () {
      expect(FyCodeText.normalize('0'), 'O');
      expect(FyCodeText.normalize('1'), 'I');
      expect(FyCodeText.normalize('8'), 'B');
      expect(FyCodeText.normalize('0-1 8'), 'OIB');
    });

    test('lower case, dashes, spaces, line breaks and bidi marks are dropped',
        () {
      final t = _someCode();
      final messy = '\u202B ${t.toLowerCase().replaceAll('-', ' \r\n')}\u200F\u2013 ';
      expect(FyCodeText.decode(messy).error, isNull);
      expect(FyCodeText.decode(messy).code!.payloadBytes,
          FyCodeText.decode(t).code!.payloadBytes);
    });

    test('a code typed with 0/1/8 for O/I/B decodes to the same bytes', () {
      var sawAll = false;
      for (var n = 1; n <= 40; n++) {
        final t = _someCode(nonce: n);
        final typed =
            t.replaceAll('O', '0').replaceAll('I', '1').replaceAll('B', '8');
        final a = FyCodeText.decode(t);
        final b = FyCodeText.decode(typed);
        expect(b.error, isNull, reason: typed);
        expect(b.code!.payloadBytes, a.code!.payloadBytes);
        expect(b.code!.signature, a.code!.signature);
        if (t.contains('O') && t.contains('I') && t.contains('B')) {
          sawAll = true;
        }
      }
      expect(sawAll, isTrue, reason: 'the sample must exercise O, I and B');
    });

    test('Arabic-Indic digits are read as ASCII digits', () {
      expect(FyCodeText.normalize('٢٣٤٥٦٧'), '234567');
      expect(FyCodeText.normalize('۲۳'), '23');
    });

    test('non-ASCII look-alikes do not become alphabet letters', () {
      // dotless i and long s upper-case to ASCII in Unicode; they must not.
      expect(FyCodeText.normalize('ıſ'), isNot(contains('I')));
      expect(FyCodeText.decode('ı' * 135).error, FyCodeError.format);
      expect(FyCodeText.decode('ſ' * 135).error, FyCodeError.format);
    });
  });

  group('format errors', () {
    test('wrong length is a format error', () {
      final c = _someCode().replaceAll('-', '');
      expect(FyCodeText.decode(c.substring(1)).error, FyCodeError.format);
      expect(FyCodeText.decode('${c}A').error, FyCodeError.format);
      expect(FyCodeText.decode(c.substring(0, 134)).error, FyCodeError.format);
      expect(FyCodeText.decode('').error, FyCodeError.format);
      expect(FyCodeText.decode('-- --').error, FyCodeError.format);
    });

    test('a character outside the alphabet is a format error at every position',
        () {
      final c = _someCode().replaceAll('-', '');
      for (var i = 0; i < 135; i++) {
        for (final bad in ['9', '!', 'é', '=']) {
          final t = c.substring(0, i) + bad + c.substring(i + 1);
          expect(FyCodeText.decode(t).error, FyCodeError.format,
              reason: 'position $i char $bad');
        }
      }
    });

    test('an oversized paste is refused before any work', () {
      expect(FyCodeText.decode('A' * 100000).error, FyCodeError.format);
      expect(FyCodeText.decode(' ' * 5000 + _someCode()).error,
          FyCodeError.format);
    });
  });

  group('copy errors', () {
    test('changing any single character is never accepted (all 135 positions)',
        () {
      for (var n = 1; n <= 3; n++) {
        final c = _someCode(nonce: n).replaceAll('-', '');
        for (var i = 0; i < 135; i++) {
          final replacement =
              kFyAlphabet[(kFyAlphabet.indexOf(c[i]) + 1) % 32];
          final t = c.substring(0, i) + replacement + c.substring(i + 1);
          final r = FyCodeText.decode(t);
          expect(r.code, isNull, reason: 'nonce $n position $i accepted');
          expect(r.error, anyOf(FyCodeError.typo, FyCodeError.format));
        }
      }
    });

    test('a body change with intact check characters is a typo', () {
      final c = _someCode().replaceAll('-', '');
      final t = '${c.substring(0, 40)}${c[40] == 'A' ? 'B' : 'A'}${c.substring(41)}';
      expect(FyCodeText.decode(t).error, FyCodeError.typo);
    });

    test('a check-character change is a typo', () {
      final c = _someCode().replaceAll('-', '');
      for (var i = 132; i < 135; i++) {
        final t = c.substring(0, i) +
            (c[i] == 'A' ? 'B' : 'A') +
            c.substring(i + 1);
        expect(FyCodeText.decode(t).error, FyCodeError.typo, reason: '$i');
      }
    });

    test('non-zero padding bits are a format error, never a second spelling',
        () {
      final c = _someCode().replaceAll('-', '');
      // Char 132 carries 1 data bit and 4 padding bits. Setting a padding bit
      // leaves the 82 decoded bytes (and so the check characters) unchanged.
      final last = kFyAlphabet.indexOf(c[131]);
      expect(last & 15, 0, reason: 'canonical padding is zero');
      for (var bit = 0; bit < 4; bit++) {
        final t = c.substring(0, 131) +
            kFyAlphabet[last | (1 << bit)] +
            c.substring(132);
        expect(FyCodeText.decode(t).error, FyCodeError.format,
            reason: 'padding bit $bit');
      }
    });
  });

  group('fingerprint', () {
    test('16 lower-case hex, independent of spelling', () {
      final c = _someCode();
      final fp = FyCodeText.fingerprint(c);
      expect(fp, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(FyCodeText.fingerprint(c.toLowerCase().replaceAll('-', ' ')), fp);
      expect(FyCodeText.fingerprint(_someCode(nonce: 9)), isNot(fp));
    });
  });

  test('machine id normalization', () {
    expect(normalizeFyMachineId('0123-4567-89ab-cdef'), '0123456789ABCDEF');
    expect(normalizeFyMachineId(' 0123 4567 89AB CDEF '), '0123456789ABCDEF');
    expect(normalizeFyMachineId('0123456789ABCDE'), isNull);
    expect(normalizeFyMachineId('0123456789ABCDEG'), isNull);
    expect(fyMachineIdToSubject('0123456789ABCDEF'),
        [0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF]);
  });
}
