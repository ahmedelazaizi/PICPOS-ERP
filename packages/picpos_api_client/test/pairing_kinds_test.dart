import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

final _fp = 'ab' * 32;
final _now = DateTime(2030, 1, 1, 12);
final _future = DateTime(2030, 1, 1, 12, 10).millisecondsSinceEpoch;
final _past = DateTime(2030, 1, 1, 11).millisecondsSinceEpoch;
final _key = base64.encode(List.filled(32, 7));

String _lan(String kind, {String? fp, String url = 'https://192.168.1.5:8443', int? exp}) => jsonEncode({
  'v': 2, 'kind': kind, 'url': url, 'code': 'PAIR1234', 'exp': exp ?? _future, 'fp': fp ?? _fp,
});

String _cloud(String kind, {String url = 'https://cloud.example', int? exp, String? key, String code = 'ABCDEFGH'}) =>
    jsonEncode({
      'v': 1, 'kind': kind, 'cloudUrl': url, 'cloudCode': code, 'exp': exp ?? _future,
      if (kind == 'admin') 'desktopSigningKey': key ?? _key,
    });

Matcher _reason(String why) => throwsA(isA<FormatException>().having((e) => e.message, 'message', why));

void main() {
  group('LAN payload (Cashier = pos, Warehouse = warehouse)', () {
    for (final kind in [PairingKind.pos, PairingKind.warehouse]) {
      final other = kind == PairingKind.pos ? PairingKind.warehouse : PairingKind.pos;
      test('${kind.name}: accepted for its own app, refused for the other app', () {
        final p = PairingPayload.parse(_lan(kind.name));
        p.requireFor(kind, _now);
        expect(p.kind, kind);
        expect(() => p.requireFor(other, _now), _reason('wrong_kind'));
      });
      test('${kind.name}: expired, no-TLS and missing fingerprint are refused', () {
        expect(() => PairingPayload.parse(_lan(kind.name, exp: _past)).requireFor(kind, _now), _reason('expired'));
        expect(() => PairingPayload.parse(_lan(kind.name, url: 'http://192.168.1.5:8080')), _reason('not_https'));
        expect(() => PairingPayload.parse(_lan(kind.name, fp: 'zz')), _reason('no_fingerprint'));
      });
    }

    test('a cloud (Admin / Van) QR scanned in a LAN app is "wrong kind"', () {
      expect(() => PairingPayload.parse(_cloud('admin')), _reason('wrong_kind'));
      expect(() => PairingPayload.parse(_cloud('rep')), _reason('wrong_kind'));
    });
  });

  group('Cloud QR (Admin, Van / Rep)', () {
    for (final kind in CloudPairingKind.values) {
      final other = kind == CloudPairingKind.admin ? CloudPairingKind.rep : CloudPairingKind.admin;
      test('${kind.name}: parses for its own app and carries the code and URL', () {
        final q = CloudPairingQr.parse(_cloud(kind.name), expected: kind, now: _now);
        expect(q.kind, kind);
        expect(q.cloudUrl, Uri.parse('https://cloud.example'));
        expect(q.code, 'ABCDEFGH');
        expect(q.expiresAt, DateTime.fromMillisecondsSinceEpoch(_future));
        expect(q.desktopSigningKey, kind == CloudPairingKind.admin ? _key : isNull);
      });
      test('${kind.name}: another app\'s QR is refused as wrong kind', () {
        expect(() => CloudPairingQr.parse(_cloud(other.name), expected: kind, now: _now), _reason('wrong_kind'));
        expect(() => CloudPairingQr.parse(_lan('pos'), expected: kind, now: _now), _reason('wrong_kind'));
        expect(() => CloudPairingQr.parse(_lan('warehouse'), expected: kind, now: _now), _reason('wrong_kind'));
      });
      test('${kind.name}: expired, no-TLS, bad code and junk are refused', () {
        expect(() => CloudPairingQr.parse(_cloud(kind.name, exp: _past), expected: kind, now: _now), _reason('expired'));
        expect(() => CloudPairingQr.parse(_cloud(kind.name, url: 'http://cloud.example'), expected: kind, now: _now),
            _reason('not_https'));
        expect(() => CloudPairingQr.parse(_cloud(kind.name, code: 'abc'), expected: kind, now: _now),
            _reason('invalid_code'));
        expect(() => CloudPairingQr.parse('nope', expected: kind, now: _now), _reason('not_json'));
        expect(() => CloudPairingQr.parse('[1]', expected: kind, now: _now), _reason('not_object'));
        expect(() => CloudPairingQr.parse('{"v":1}', expected: kind, now: _now), _reason('invalid_qr'));
      });
    }

    test('admin without (or with a malformed) signing key is refused', () {
      final noKey = jsonEncode({'v': 1, 'kind': 'admin', 'cloudUrl': 'https://c.example', 'cloudCode': 'ABCDEFGH'});
      expect(() => CloudPairingQr.parse(noKey, expected: CloudPairingKind.admin, now: _now), _reason('invalid_qr'));
      expect(() => CloudPairingQr.parse(_cloud('admin', key: 'AAAA'), expected: CloudPairingKind.admin, now: _now),
          _reason('invalid_qr'));
    });

    test('a legacy Admin QR (no kind, no exp) still parses and never expires', () {
      final legacy = jsonEncode({
        'v': 1, 'cloudUrl': 'https://c.example', 'cloudCode': 'ABCDEFGH', 'desktopSigningKey': _key,
      });
      final q = CloudPairingQr.parse(legacy, expected: CloudPairingKind.admin, now: _now);
      expect(q.kind, CloudPairingKind.admin);
      expect(q.expiresAt, isNull);
      expect(q.toOffer().desktopSigningKey, _key);
      expect(() => CloudPairingQr.parse(legacy, expected: CloudPairingKind.rep, now: _now), _reason('wrong_kind'));
    });

    test('encode round-trips through parse', () {
      final raw = CloudPairingQr.encode(
        kind: CloudPairingKind.rep,
        cloudUrl: 'https://c.example',
        code: 'ABCDEFGH',
        expiresAt: DateTime.fromMillisecondsSinceEpoch(_future),
      );
      final q = CloudPairingQr.parse(raw, expected: CloudPairingKind.rep, now: _now);
      expect(q.code, 'ABCDEFGH');
      expect(q.expiresAt, DateTime.fromMillisecondsSinceEpoch(_future));
    });
  });
}
