import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

const _fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';

void main() {
  group('old payloads still read (D11: read-only, tolerant)', () {
    test('the old three-key QR (v1) reads as before', () {
      final p = PairingPayload.parse(jsonEncode({
        'serverHost': '192.168.1.3',
        'port': 8080,
        'pairingCode': 'abcd2345',
        'serverFingerprint': _fp,
      }));
      expect(p.version, 1);
      expect(p.url.toString(), 'https://192.168.1.3:8080');
      expect(p.code, 'ABCD2345');
      expect(p.fingerprint, _fp);
      expect(p.alt, isEmpty);
      expect(p.officeId, isNull);
      expect(p.officeName, isNull);
    });

    test('a v2 payload without alt/id/name reads as before', () {
      final p = PairingPayload.parse(jsonEncode({
        'v': 2, 'kind': 'pos', 'url': 'https://192.168.1.3:8080', 'code': 'abcd2345', 'fp': _fp, 'exp': 4102444800000,
      }));
      expect(p.kind, PairingKind.pos);
      expect(p.alt, isEmpty);
      expect(p.officeId, isNull);
    });

    test('alt, id and name are read when present', () {
      final p = PairingPayload.parse(jsonEncode({
        'v': 2, 'kind': 'pos', 'url': 'https://192.168.1.3:8080', 'code': 'abcd2345', 'fp': _fp,
        'alt': ['192.168.1.4', ' 10.0.0.2 '], 'id': '0123456789abcdef', 'name': 'محل النور',
      }));
      expect(p.alt, ['192.168.1.4', '10.0.0.2']);
      expect(p.officeId, '0123456789abcdef');
      expect(p.officeName, 'محل النور');
    });

    test('malformed alt/id/name are ignored, never an error', () {
      final p = PairingPayload.parse(jsonEncode({
        'v': 2, 'kind': 'pos', 'url': 'https://192.168.1.3:8080', 'code': 'abcd2345', 'fp': _fp,
        'alt': 'not-a-list', 'id': 5, 'name': '   ',
      }));
      expect(p.alt, isEmpty);
      expect(p.officeId, isNull);
      expect(p.officeName, isNull);
      final q = PairingPayload.parse(jsonEncode({
        'v': 2, 'kind': 'pos', 'url': 'https://192.168.1.3:8080', 'code': 'abcd2345', 'fp': _fp,
        'alt': [1, null, '', 'ok'],
      }));
      expect(q.alt, ['ok']);
    });
  });

  group('pairingPayloadFromConnectionCode', () {
    final code = ConnectionCode.forOffer(pairingCode: '5QZEC2GU', fingerprintHex: _fp, host: '192.168.1.3', port: 8080);
    final fakeFull = _fp;

    test('builds an ordinary payload with the FULL fingerprint the host proved', () async {
      String? probedPrefix;
      final p = await pairingPayloadFromConnectionCode(code.encode(), PairingKind.pos, probe: (h, port, prefix) async {
        probedPrefix = prefix;
        expect((h, port), ('192.168.1.3', 8080));
        return fakeFull;
      });
      expect(probedPrefix, _fp.substring(0, 20));
      expect(p.kind, PairingKind.pos);
      expect(p.url.toString(), 'https://192.168.1.3:8080');
      expect(p.code, '5QZEC2GU');
      expect(p.fingerprint, _fp);
      expect(p.fingerprint.length, 64);
    });

    test('a broken code never reaches the network', () async {
      var probed = false;
      Future<String> probe(String a, int b, String c) async {
        probed = true;
        return _fp;
      }

      final text = code.encode();
      final broken = text.substring(0, 6) + (text[6] == 'A' ? 'B' : 'A') + text.substring(7);
      await expectLater(
        pairingPayloadFromConnectionCode(broken, PairingKind.pos, probe: probe),
        throwsA(isA<ConnectionCodeException>().having((e) => e.reason, 'reason', 'bad_checksum')),
      );
      expect(probed, isFalse);
    });

    test('a host whose certificate does not match the code is refused', () async {
      final other = 'ff${_fp.substring(2)}';
      await expectLater(
        pairingPayloadFromConnectionCode(code.encode(), PairingKind.pos, probe: (a, b, c) async => other),
        throwsA(isA<ConnectionCodeException>().having((e) => e.reason, 'reason', 'cert_mismatch')),
      );
    });

    test('network failures become stable reasons without the code text', () async {
      Future<void> expectReason(Object error, String reason) async {
        try {
          await pairingPayloadFromConnectionCode(code.encode(), PairingKind.pos, probe: (a, b, c) async => throw error);
          fail('must throw');
        } on ConnectionCodeException catch (e) {
          expect(e.reason, reason);
          expect(e.toString(), isNot(contains('5QZE')));
        }
      }

      await expectReason(const HandshakeException('x'), 'cert_mismatch');
      await expectReason(const SocketException('x'), 'unreachable');
      await expectReason(TimeoutException('x'), 'unreachable');
    });
  });
}