/// Connection code -> the normal pairing payload (CON-D, plan D11).
///
/// There is no new trust path: the code is decoded, the host it names must
/// present a certificate that matches the code's 80 fingerprint bits (one
/// handshake, nothing sent), and the result is an ordinary [PairingPayload]
/// carrying the FULL fingerprint, which the existing pinned pairing then uses
/// and stores exactly as for a scanned QR.
library;

import 'dart:async';
import 'dart:io';

import 'connection_code.dart';
import 'lan_pinning.dart';
import 'pairing_payload.dart';

/// Opens one handshake and returns the full fingerprint of the certificate
/// the host presented, or throws. Replaced in tests.
typedef FingerprintProbe = Future<String> Function(String host, int port, String prefixHex);

Future<String> _networkProbe(String host, int port, String prefixHex) => fetchFingerprintByPrefix(host, port, prefixHex);

/// Throws [ConnectionCodeException]: the decoder's reasons plus
/// `cert_mismatch` (the host's certificate does not match the code: not this
/// office, or its certificate was recreated) and `unreachable` (no answer).
/// The text of the code never appears in an error.
Future<PairingPayload> pairingPayloadFromConnectionCode(
  String typed,
  PairingKind kind, {
  FingerprintProbe? probe,
}) async {
  final code = ConnectionCode.decode(typed);
  final String full;
  try {
    full = await (probe ?? _networkProbe)(code.host, code.port, code.fingerprintPrefix);
  } on HandshakeException {
    throw const ConnectionCodeException('cert_mismatch');
  } on TlsException {
    throw const ConnectionCodeException('cert_mismatch');
  } on SocketException {
    throw const ConnectionCodeException('unreachable');
  } on TimeoutException {
    throw const ConnectionCodeException('unreachable');
  }
  final fp = normalizeFingerprint(full);
  if (fp == null || !code.matchesFingerprint(fp)) throw const ConnectionCodeException('cert_mismatch');
  return PairingPayload(version: 2, kind: kind, url: code.url, code: code.pairingCode, fingerprint: fp);
}