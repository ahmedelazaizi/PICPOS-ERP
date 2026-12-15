import 'dart:math';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

String _randomCode(Random r) => List.generate(8, (_) => _alphabet[r.nextInt(32)]).join();
String _randomHex(Random r, int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
String _randomIp(Random r) => List.generate(4, (i) => r.nextInt(i == 0 ? 223 : 256) + (i == 0 ? 1 : 0)).join('.');

ConnectionCode _random(Random r) => ConnectionCode.forOffer(
      pairingCode: _randomCode(r),
      fingerprintHex: _randomHex(r, 64),
      host: _randomIp(r),
      port: 1 + r.nextInt(65535),
    );

/// Independent re-computation of the two check symbols documented in
/// connection_code.dart, to build codes with another version / address.
String _reseal(List<int> payload) {
  final sum = payload.fold<int>(0, (a, b) => a + b) % 32;
  var weighted = 0;
  for (var i = 0; i < payload.length; i++) {
    weighted += (i + 1) * payload[i];
  }
  final all = [...payload, sum, weighted % 32];
  return all.map((s) => _alphabet[s]).join();
}

List<int> _symbols(String code) => [for (final c in code.replaceAll('-', '').split('')) _alphabet.indexOf(c)];

void main() {
  final fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';
  final sample = ConnectionCode.forOffer(pairingCode: '5QZEC2GU', fingerprintHex: fp, host: '192.168.1.3', port: 8080);

  group('shape', () {
    test('9 groups of 4, 44 characters, only alphabet symbols and dashes', () {
      final text = sample.encode();
      expect(text.length, 44);
      expect(text.split('-'), hasLength(9));
      expect(text.split('-').every((g) => g.length == 4), isTrue);
      expect(RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789-]+$').hasMatch(text), isTrue);
    });

    test('the alphabet has 32 symbols and drops 0 O 1 I', () {
      expect(connectionCodeAlphabet, _alphabet);
      expect(connectionCodeAlphabet.length, 32);
      for (final bad in ['0', 'O', '1', 'I']) {
        expect(connectionCodeAlphabet.contains(bad), isFalse);
      }
    });
  });

  group('round trip', () {
    test('the fixed sample decodes to the same values', () {
      final back = ConnectionCode.decode(sample.encode());
      expect(back.pairingCode, '5QZEC2GU');
      expect(back.fingerprintPrefix, fp.substring(0, 20));
      expect(back.host, '192.168.1.3');
      expect(back.port, 8080);
      expect(back.version, 1);
      expect(back.url.toString(), 'https://192.168.1.3:8080');
    });

    test('1000 seeded random values come back exactly', () {
      final r = Random(20261215);
      for (var i = 0; i < 1000; i++) {
        final c = _random(r);
        final back = ConnectionCode.decode(c.encode());
        expect(back.pairingCode, c.pairingCode);
        expect(back.fingerprintPrefix, c.fingerprintPrefix);
        expect(back.host, c.host);
        expect(back.port, c.port);
      }
    });

    test('edge ports and addresses', () {
      for (final (host, port) in [('1.0.0.0', 1), ('255.255.255.255', 65535), ('10.0.0.1', 443), ('127.0.0.1', 8443)]) {
        final c = ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: fp, host: host, port: port);
        final b = ConnectionCode.decode(c.encode());
        expect((b.host, b.port), (host, port));
      }
    });
  });

  group('80 bits of fingerprint', () {
    test('the code carries exactly 80 bits (20 hex), never fewer', () {
      expect(connectionCodeFingerprintBits, 80);
      expect(ConnectionCode.decode(sample.encode()).fingerprintPrefix.length * 4, 80);
    });

    test('every one of the 80 bits changes the code; bit 81 does not', () {
      final base = 'a' * 64;
      final baseText = ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: base, host: '10.0.0.1', port: 80).encode();
      // a hex char differing at each of the first 20 positions changes the code
      for (var i = 0; i < 20; i++) {
        final other = base.substring(0, i) + 'b' + base.substring(i + 1);
        final text = ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: other, host: '10.0.0.1', port: 80).encode();
        expect(text, isNot(baseText), reason: 'hex char $i must be in the code');
      }
      final beyond = base.substring(0, 20) + 'b' + base.substring(21);
      final same = ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: beyond, host: '10.0.0.1', port: 80).encode();
      expect(same, baseText);
    });

    test('a prefix that is not 80 bits cannot be encoded', () {
      expect(
        () => ConnectionCode(pairingCode: 'AAAA2222', fingerprintPrefix: 'ab12cd34', host: '10.0.0.1', port: 80).encode(),
        throwsArgumentError,
      );
    });

    test('matchesFingerprint compares the 80 bits', () {
      expect(sample.matchesFingerprint(fp), isTrue);
      expect(sample.matchesFingerprint(fp.toUpperCase()), isTrue);
      final off = fp.substring(0, 19) + (fp[19] == '0' ? '1' : '0') + fp.substring(20);
      expect(sample.matchesFingerprint(off), isFalse);
      expect(sample.matchesFingerprint('abc'), isFalse);
    });
  });

  group('reading what a person types or pastes', () {
    test('ignores dashes, spaces and letter case', () {
      final text = sample.encode();
      for (final variant in [
        text.toLowerCase(),
        text.replaceAll('-', ''),
        text.replaceAll('-', ' '),
        '  ${text.toLowerCase().replaceAll('-', ' - ')}  ',
        text.replaceAll('-', '\u2013'),
        '${text.substring(0, 10)}\u00A0${text.substring(10)}',
        text.replaceAll('-', '\n'),
      ]) {
        expect(ConnectionCode.decode(variant).pairingCode, '5QZEC2GU', reason: variant);
      }
    });

    test('regroup formats while typing', () {
      expect(ConnectionCode.regroup('k7mxp2rd9'), 'K7MX-P2RD-9');
      expect(ConnectionCode.regroup(sample.encode().toLowerCase().replaceAll('-', ' ')), sample.encode());
      // a wrong symbol is kept visible (decode reports it), only separators go
      expect(ConnectionCode.regroup('ab0d-1 x'), 'AB0D-1X');
      expect(ConnectionCode.regroup(''), '');
    });
  });

  group('refusals', () {
    String reasonOf(String text) {
      try {
        ConnectionCode.decode(text);
      } on ConnectionCodeException catch (e) {
        return e.reason;
      }
      return 'accepted';
    }

    test('wrong length', () {
      final text = ConnectionCode.decode(sample.encode()).encode();
      expect(reasonOf(''), 'bad_length');
      expect(reasonOf('ABCD-EFGH'), 'bad_length');
      expect(reasonOf(text.substring(0, text.length - 1)), 'bad_length');
      expect(reasonOf('${text}2'), 'bad_length');
      expect(reasonOf('{"v":2}'), 'bad_length');
    });

    test('a symbol outside the alphabet is refused (0 O 1 I and punctuation)', () {
      final plain = sample.encode().replaceAll('-', '');
      for (final bad in ['0', 'O', '1', 'I', '!', '_', '#', 'é', '\u0660']) {
        expect(reasonOf(bad + plain.substring(1)), 'bad_char', reason: bad);
        expect(reasonOf(plain.substring(0, 35) + bad), 'bad_char', reason: bad);
      }
    });

    test('changing ANY single character is detected (every position, every other symbol)', () {
      final r = Random(7);
      for (var n = 0; n < 8; n++) {
        final plain = (n == 0 ? sample : _random(r)).encode().replaceAll('-', '');
        for (var i = 0; i < plain.length; i++) {
          for (final s in _alphabet.split('')) {
            if (s == plain[i]) continue;
            final broken = plain.substring(0, i) + s + plain.substring(i + 1);
            expect(reasonOf(broken), 'bad_checksum', reason: 'pos $i -> $s');
          }
        }
      }
    });

    test('swapping two neighbouring different data symbols is detected', () {
      final r = Random(11);
      var swaps = 0;
      for (var n = 0; n < 20; n++) {
        final plain = _random(r).encode().replaceAll('-', '');
        for (var i = 0; i < 33; i++) {
          if (plain[i] == plain[i + 1]) continue;
          final swapped = plain.substring(0, i) + plain[i + 1] + plain[i] + plain.substring(i + 2);
          swaps++;
          expect(reasonOf(swapped), isNot('accepted'), reason: 'swap at $i');
        }
      }
      expect(swaps, greaterThan(500));
    });

    test('an unknown format version is refused (with a valid checksum)', () {
      final payload = _symbols(sample.encode()).sublist(0, 34);
      // version = top 2 bits of the first symbol
      for (final v in [0, 2, 3]) {
        final p = [...payload]..[0] = (payload[0] & 0x07) | (v << 3);
        expect(reasonOf(_reseal(p)), 'unsupported_version', reason: 'v$v');
      }
      expect(reasonOf(_reseal(payload)), 'accepted');
    });

    test('an all-zero address or port 0 is refused with a valid checksum', () {
      final zeroPort = _symbols(
        ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: fp, host: '10.0.0.1', port: 1).encode(),
      ).sublist(0, 34);
      // the port is the last 16 bits of the 170-bit stream: bits 154..169
      final bits = [for (final s in zeroPort) for (var i = 4; i >= 0; i--) (s >> i) & 1];
      for (var i = 154; i < 170; i++) {
        bits[i] = 0;
      }
      final p = [
        for (var i = 0; i < 170; i += 5) bits.sublist(i, i + 5).fold<int>(0, (a, b) => (a << 1) | b),
      ];
      expect(reasonOf(_reseal(p)), 'bad_address');
    });

    test('bad offers cannot be encoded', () {
      ConnectionCode make({String code = 'AAAA2222', String host = '10.0.0.1', int port = 80}) =>
          ConnectionCode(pairingCode: code, fingerprintPrefix: 'a' * 20, host: host, port: port);
      for (final c in [
        make(code: 'AAAA222'),
        make(code: 'AAAA222O'),
        make(host: 'office.local'),
        make(host: '10.0.0'),
        make(host: '256.1.1.1'),
        make(host: '01.1.1.1'),
        make(host: '0.0.0.0'),
        make(port: 0),
        make(port: 65536),
      ]) {
        expect(c.encode, throwsArgumentError);
      }
      expect(
        () => ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: 'abc', host: '10.0.0.1', port: 80),
        throwsArgumentError,
      );
    });

    test('exceptions and messages never contain the typed text', () {
      final text = sample.encode();
      final broken = '${text.substring(0, 5)}${text[5] == 'A' ? 'B' : 'A'}${text.substring(6)}';
      try {
        ConnectionCode.decode(broken);
        fail('must throw');
      } on ConnectionCodeException catch (e) {
        expect(e.toString(), 'ConnectionCodeException(bad_checksum)');
        expect(e.toString().contains('5QZE'), isFalse);
      }
    });
  });
}