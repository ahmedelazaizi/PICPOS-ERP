// Real TLS handshakes against a loopback server (test-only self-signed
// certificate, the same fixture as lab_tls_test.dart): the prefix probe and
// the closed trust-store hole of createPinnedLanClient (D10).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

const _certificatePem = '''-----BEGIN CERTIFICATE-----
MIIBPTCB46ADAgECAhQoc6/a/PDxFntDgDMbYOao/XTFhDAKBggqhkjOPQQDAjAU
MRIwEAYDVQQDDAlsb2NhbGhvc3QwHhcNMjYxMTA2MTQwNDQxWhcNMzYxMTA0MTQw
NDQxWjAUMRIwEAYDVQQDDAlsb2NhbGhvc3QwWTATBgcqhkjOPQIBBggqhkjOPQMB
BwNCAATmhiRwC2dmsCaEtYycCbPh9+JOVEff44GY0lJShQYlljQhQHUwpbiFLsKl
79p/t37TkxSd3mnKKGp30bYpC/WXoxMwETAPBgNVHREECDAGhwR/AAABMAoGCCqG
SM49BAMCA0kAMEYCIQDrKDo1YDjDlAVSdiOd8aiUfvK0R9Qk1uq/CMhjtPJBjgIh
ALX90cNB+08HeV8L7S5Pc6j+keuka2fIyVlV7ey9zYBY
-----END CERTIFICATE-----''';

const _privateKeyPem = '''-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgqMztLMkhFYIn6WZ6
wnqrY2KD/qVsiebGYtfRCsN/qCehRANCAATmhiRwC2dmsCaEtYycCbPh9+JOVEff
44GY0lJShQYlljQhQHUwpbiFLsKl79p/t37TkxSd3mnKKGp30bYpC/WX
-----END PRIVATE KEY-----''';

final _der = base64.decode(_certificatePem.split('\n').where((l) => !l.startsWith('---')).join());
final _fp = sha256.convert(_der).toString();

Future<HttpServer> _server() async {
  final context = SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_certificatePem))
    ..usePrivateKeyBytes(utf8.encode(_privateKeyPem));
  final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
  server.listen((r) async {
    r.response.write('hello');
    await r.response.close();
  });
  return server;
}

String _flip(String hex, int i) => hex.substring(0, i) + (hex[i] == '0' ? '1' : '0') + hex.substring(i + 1);

void main() {
  group('fingerprintHasPrefix', () {
    test('needs a real 80-bit prefix and compares it', () {
      expect(fingerprintHasPrefix(_fp, _fp.substring(0, 20)), isTrue);
      expect(fingerprintHasPrefix(_fp, _fp.substring(0, 64)), isTrue);
      expect(fingerprintHasPrefix(_fp, _flip(_fp, 19).substring(0, 20)), isFalse);
      expect(fingerprintHasPrefix(_fp, _fp.substring(0, 19)), isFalse, reason: 'under 80 bits is never enough');
      expect(fingerprintHasPrefix(_fp, _fp.substring(0, 8)), isFalse);
      expect(fingerprintHasPrefix('nothex', _fp.substring(0, 20)), isFalse);
    });
  });

  group('fetchFingerprintByPrefix (real TLS)', () {
    test('returns the full fingerprint when the first 80 bits match', () async {
      final s = await _server();
      addTearDown(() => s.close(force: true));
      final full = await fetchFingerprintByPrefix('127.0.0.1', s.port, _fp.substring(0, 20));
      expect(full, _fp);
    });

    test('a different certificate is refused (one wrong bit within the 80)', () async {
      final s = await _server();
      addTearDown(() => s.close(force: true));
      for (final i in [0, 10, 19]) {
        await expectLater(
          fetchFingerprintByPrefix('127.0.0.1', s.port, _flip(_fp, i).substring(0, 20)),
          throwsA(isA<HandshakeException>()),
          reason: 'hex $i',
        );
      }
    });

    test('a prefix under 80 bits is refused before any connection', () {
      expect(() => fetchFingerprintByPrefix('127.0.0.1', 1, _fp.substring(0, 8)), throwsArgumentError);
    });

    test('nothing is listening: a socket error, not a hang', () async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = s.port;
      await s.close();
      await expectLater(
        fetchFingerprintByPrefix('127.0.0.1', port, _fp.substring(0, 20), timeout: const Duration(seconds: 2)),
        throwsA(isA<SocketException>()),
      );
    });

    test('the whole connection-code path: code -> payload with the full pin', () async {
      final s = await _server();
      addTearDown(() => s.close(force: true));
      final code = ConnectionCode.forOffer(pairingCode: 'AAAA2222', fingerprintHex: _fp, host: '127.0.0.1', port: s.port);
      final p = await pairingPayloadFromConnectionCode(code.encode(), PairingKind.pos);
      expect(p.fingerprint, _fp);
      // and the existing exact pin works over the same server
      final client = createPinnedLanClient(p.fingerprint);
      addTearDown(client.close);
      expect((await client.get(Uri.parse('https://127.0.0.1:${s.port}/'))).body, 'hello');
    });
  });

  group('createPinnedLanClient ignores the system trust store (D10)', () {
    test('a certificate the system trusts but whose fingerprint is not pinned is REJECTED', () async {
      // Make the process default context trust the test certificate, as if a
      // public CA had signed it. Control: a plain HttpClient now accepts it.
      SecurityContext.defaultContext.setTrustedCertificatesBytes(utf8.encode(_certificatePem));
      final s = await _server();
      addTearDown(() => s.close(force: true));
      final plain = HttpClient();
      addTearDown(plain.close);
      final control = await (await plain.getUrl(Uri.parse('https://127.0.0.1:${s.port}/'))).close();
      expect(control.statusCode, 200, reason: 'control: the system store really trusts this certificate');

      final wrongPin = _flip(_fp, 0);
      final pinned = createPinnedLanClient(wrongPin);
      addTearDown(pinned.close);
      await expectLater(
        pinned.get(Uri.parse('https://127.0.0.1:${s.port}/')),
        throwsA(anyOf(isA<HandshakeException>(), isA<HttpException>(), isA<Exception>())),
      );
      // while the right pin still works
      final right = createPinnedLanClient(_fp);
      addTearDown(right.close);
      expect((await right.get(Uri.parse('https://127.0.0.1:${s.port}/'))).statusCode, 200);
    });
  });
}