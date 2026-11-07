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

Future<HttpServer> _startSelfSignedServer() async {
  final context = SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_certificatePem))
    ..usePrivateKeyBytes(utf8.encode(_privateKeyPem));
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  server.listen((request) async {
    request.response.write('lab server');
    await request.response.close();
  });
  return server;
}

void main() {
  test('an absent build define leaves release URL policy unchanged', () {
    expect(LabTls.pinSha256, isEmpty);
    expect(LabTls.isActive(releaseBuild: true, pin: LabTls.pinSha256), isFalse);
    expect(
      UrlPolicy.release.allows(Uri.parse('http://192.168.1.5:8443')),
      isFalse,
    );
    expect(
      UrlPolicy.release.allows(Uri.parse('https://cloud.example')),
      isTrue,
    );
    expect(
      UrlPolicy.release.allows(Uri.parse('https://192.168.1.5:8443')),
      isTrue,
    );
  });

  test('lab pinning is active only for release builds with a nonempty pin', () {
    expect(LabTls.isActive(releaseBuild: true, pin: 'ab' * 32), isTrue);
    expect(LabTls.isActive(releaseBuild: false, pin: 'ab' * 32), isFalse);
    expect(LabTls.isActive(releaseBuild: true, pin: ''), isFalse);
  });

  test(
    'default HTTPS validation still rejects the self-signed server',
    () async {
      final server = await _startSelfSignedServer();
      final client = HttpClient();
      addTearDown(client.close);
      addTearDown(() => server.close(force: true));

      await expectLater(() async {
        final request = await client.getUrl(
          Uri.https('127.0.0.1:${server.port}', '/'),
        );
        await request.close();
      }, throwsA(isA<HandshakeException>()));
    },
  );

  test(
    'a pinned self-signed TLS leaf is accepted over a real TLS connection',
    () async {
      final server = await _startSelfSignedServer();
      final certificateDer = base64.decode(
        _certificatePem
            .split('\n')
            .where((line) => !line.startsWith('---'))
            .join(),
      );
      final pin = sha256.convert(certificateDer).toString();
      final client = LabTls.createPinnedHttpClient(pin);
      addTearDown(() => client.close());
      addTearDown(() => server.close(force: true));

      final response = await client.get(
        Uri.https('127.0.0.1:${server.port}', '/'),
      );
      expect(response.body, 'lab server');
    },
  );

  test('a mismatched leaf pin rejects a real TLS connection', () async {
    final server = await _startSelfSignedServer();
    final client = LabTls.createPinnedHttpClient('0' * 64);
    addTearDown(() => client.close());
    addTearDown(() => server.close(force: true));

    await expectLater(
      client.get(Uri.https('127.0.0.1:${server.port}', '/')),
      throwsA(isA<HandshakeException>()),
    );
  });

  test('the lab client requires an exact SHA-256 fingerprint', () {
    expect(
      () => LabTls.createPinnedHttpClient('not-a-fingerprint'),
      throwsFormatException,
    );
  });

  test('lab release URL policy admits an HTTPS LAN IP but never HTTP', () {
    final policy = UrlPolicy.labRelease;
    expect(policy.allows(Uri.parse('https://192.168.1.5:8443')), isTrue);
    expect(policy.allows(Uri.parse('http://192.168.1.5:8443')), isFalse);
  });
}
