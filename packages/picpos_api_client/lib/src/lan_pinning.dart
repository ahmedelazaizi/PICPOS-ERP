/// LAN transport security for the Android apps (SEC-007).
///
/// The desktop host serves HTTPS with a self-signed certificate generated on
/// first run. There is no CA chain to validate, so identity is the SHA-256
/// fingerprint of the host certificate (DER), delivered out-of-band in the
/// pairing QR / code. This file turns that fingerprint into a pinned
/// `http.Client`:
///
///  * a certificate whose fingerprint equals the pin is accepted;
///  * anything else (including a CA-signed certificate for the same host) is
///    rejected - a pin is exact, so a man in the middle cannot get in;
///  * there is no "no pin => accept" mode here: [createPinnedLanClient]
///    requires a valid fingerprint, and [LanPairingPayload.parse] refuses a
///    payload without one;
///  * the system trust store is switched OFF (withTrustedRoots: false): the
///    pin callback runs for every certificate, so a certificate from a public
///    CA for the same host can no longer slip past the fingerprint check.
///
/// A connection code (connection_code.dart) carries only the first 80 bits of
/// the fingerprint; [fetchFingerprintByPrefix] turns that into the full
/// fingerprint BEFORE anything is sent, and the existing exact pin takes over.
///
/// Combine with `UrlPolicy.release` (https only) - the Android
/// network-security-config does not apply to Dart's `HttpClient`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

/// Normalises "AB:CD:..." / upper-case input to lower-case hex, or returns
/// null when it is not a SHA-256 digest.
String? normalizeFingerprint(String? raw) {
  if (raw == null) return null;
  final fp = raw.trim().toLowerCase().replaceAll(':', '');
  return _sha256Hex.hasMatch(fp) ? fp : null;
}

/// SHA-256 of a DER certificate, lower-case hex.
String certificateFingerprint(List<int> der) => sha256.convert(der).toString();

/// `badCertificateCallback` that accepts exactly the pinned certificate.
bool Function(X509Certificate, String, int) pinnedCertificateCallback(
  String fingerprintHex,
) {
  final pin = normalizeFingerprint(fingerprintHex);
  if (pin == null) {
    throw ArgumentError.value(fingerprintHex, 'fingerprintHex', 'not a SHA-256 fingerprint');
  }
  return (cert, host, port) => certificateFingerprint(cert.der) == pin;
}

/// True when [fullFingerprintHex] (SHA-256, 64 hex) starts with [prefixHex]
/// (at least 20 hex = 80 bits). Compares in constant time over the prefix.
bool fingerprintHasPrefix(String fullFingerprintHex, String prefixHex) {
  final full = normalizeFingerprint(fullFingerprintHex);
  final prefix = prefixHex.trim().toLowerCase().replaceAll(':', '');
  if (full == null || prefix.length < 20 || !RegExp(r'^[0-9a-f]+$').hasMatch(prefix)) return false;
  var diff = 0;
  for (var i = 0; i < prefix.length; i++) {
    diff |= full.codeUnitAt(i) ^ prefix.codeUnitAt(i);
  }
  return diff == 0;
}

/// Opens ONE TLS handshake to [host]:[port], accepts the host's certificate
/// only if its SHA-256 starts with [prefixHex] (>= 80 bits, from a connection
/// code), closes the socket WITHOUT sending a byte and returns the full
/// lower-case fingerprint to pin from then on.
///
/// Guarantees: the host that answered holds a certificate whose fingerprint
/// agrees with the code in 80+ bits (grinding a look-alike needs about 2^80
/// certificate generations); nothing secret (pairing code, tokens) is sent
/// before that check, and the caller pins the FULL fingerprint afterwards, so
/// a different certificate later fails the exact pin.
/// Does NOT guarantee: that the code itself was not read by someone else
/// (it is a ten-minute one-time offer); nor anything beyond the first 80 bits
/// of this single handshake. Throws [HandshakeException] / [SocketException] /
/// [TimeoutException] when the host does not match or is unreachable.
Future<String> fetchFingerprintByPrefix(
  String host,
  int port,
  String prefixHex, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final prefix = prefixHex.trim().toLowerCase().replaceAll(':', '');
  if (prefix.length < 20 || prefix.length > 64 || !RegExp(r'^[0-9a-f]+$').hasMatch(prefix)) {
    throw ArgumentError.value('<prefix>', 'prefixHex', 'needs at least 80 bits (20 hex)');
  }
  final socket = await SecureSocket.connect(
    host,
    port,
    context: SecurityContext(withTrustedRoots: false),
    timeout: timeout,
    onBadCertificate: (cert) => fingerprintHasPrefix(certificateFingerprint(cert.der), prefix),
  );
  try {
    final cert = socket.peerCertificate;
    final fp = cert == null ? null : certificateFingerprint(cert.der);
    if (fp == null || !fingerprintHasPrefix(fp, prefix)) {
      throw const HandshakeException('certificate does not match the connection code');
    }
    return fp;
  } finally {
    socket.destroy();
  }
}

/// HTTP client pinned to one LAN host certificate. Never use it for the cloud
/// (public CA) - use a normal client there.
http.Client createPinnedLanClient(
  String fingerprintHex, {
  Duration connectionTimeout = const Duration(seconds: 5),
}) {
  final inner = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = connectionTimeout
    ..badCertificateCallback = pinnedCertificateCallback(fingerprintHex);
  return IOClient(inner);
}

/// The pairing payload shown by the desktop (QR / clipboard JSON).
class LanPairingPayload {
  const LanPairingPayload({
    required this.host,
    required this.port,
    required this.pairingCode,
    required this.fingerprint,
  });

  final String host;
  final int port;
  final String pairingCode;

  /// SHA-256 (lower-case hex) of the host certificate.
  final String fingerprint;

  Uri get baseUri => Uri(scheme: 'https', host: host, port: port);

  /// Throws [FormatException] when a field is missing or when the payload has
  /// no certificate fingerprint (the host runs legacy plain HTTP): the apps
  /// refuse such a host rather than pair over cleartext.
  factory LanPairingPayload.parse(String raw) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('pairing payload is not JSON');
    }
    if (json is! Map) throw const FormatException('pairing payload is not an object');
    final host = (json['serverHost'] as String?)?.trim() ?? '';
    final port = json['port'] is int ? json['port'] as int : int.tryParse('${json['port']}');
    final code = (json['pairingCode'] as String?)?.trim().toUpperCase() ?? '';
    final fp = normalizeFingerprint(json['serverFingerprint'] as String?);
    if (host.isEmpty || port == null || code.isEmpty) {
      throw const FormatException('pairing payload is incomplete');
    }
    if (fp == null) {
      throw const FormatException(
        'pairing payload has no certificate fingerprint: the host is not using TLS',
      );
    }
    return LanPairingPayload(host: host, port: port, pairingCode: code, fingerprint: fp);
  }
}
