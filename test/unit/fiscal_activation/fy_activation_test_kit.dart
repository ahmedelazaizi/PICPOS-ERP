// FYA-B: shared helpers for the data-layer and service tests. Not a test file.
// Codes are signed inside the test with a key pair generated at run time; no
// real key and no literal seed is involved.
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_verifier.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

const kTestMachine = '0123456789ABCDEF';
const kOtherMachine = 'FEDCBA9876543210';

/// Issue hour used by the tests, far from today so the auto-created current
/// year never overlaps the years opened here.
final DateTime kTestIssuedAt = DateTime.utc(2040, 12, 20, 10);

/// The clock the services of the tests run on: one hour after issue.
final DateTime kTestNow = kTestIssuedAt.add(const Duration(hours: 1));

class FyTestIssuer {
  FyTestIssuer._(this._pair, this.publicKeyB64);

  final SimpleKeyPair _pair;
  final String publicKeyB64;
  final Ed25519 _alg = Ed25519();

  static Future<FyTestIssuer> create() async {
    final pair = await Ed25519().newKeyPair();
    final pub = await pair.extractPublicKey();
    return FyTestIssuer._(
      pair,
      base64Url.encode(pub.bytes).replaceAll('=', ''),
    );
  }

  /// Verifier that trusts only this issuer (as kid 1).
  FyActivationVerifier get verifier =>
      FyActivationVerifier({1: publicKeyB64});

  FyActivationPayload payload({
    String machine = kTestMachine,
    DateTime? fyStart,
    DateTime? issuedAt,
    int nonce = 0xA1B2C3D4,
  }) =>
      FyActivationPayload.forDates(
        machineId: machine,
        fyStart: fyStart ?? DateTime(2041, 1, 1),
        issuedAtUtc: issuedAt ?? kTestIssuedAt,
        nonce: nonce,
      );

  Future<String> code({
    String machine = kTestMachine,
    DateTime? fyStart,
    DateTime? issuedAt,
    int nonce = 0xA1B2C3D4,
  }) async {
    final p = payload(
        machine: machine, fyStart: fyStart, issuedAt: issuedAt, nonce: nonce);
    final sig = (await _alg.sign(signedMessage(p), keyPair: _pair)).bytes;
    return FyCodeText.encode(p, sig);
  }
}

/// In-memory stand-in for the device secure storage.
class FakeSecureStorage extends SecureStorageService {
  FakeSecureStorage([Map<String, String>? seed]) : data = {...?seed};

  final Map<String, String> data;
  bool failReads = false;

  @override
  Future<String?> read(String key) async {
    if (failReads) throw StateError('secure storage unavailable');
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}
