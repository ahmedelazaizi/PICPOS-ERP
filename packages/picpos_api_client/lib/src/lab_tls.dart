import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Compile-time-only TLS exception for a deliberately pinned lab server.
abstract final class LabTls {
  static const pinSha256 = String.fromEnvironment('PICPOS_LAB_TLS_PIN_SHA256');

  static bool isActive({required bool releaseBuild, String pin = pinSha256}) =>
      releaseBuild && pin.isNotEmpty;

  static String fingerprintOfDer(List<int> der) =>
      sha256.convert(der).toString();

  /// Disables platform roots so every server leaf must match the pin.
  static http.Client createPinnedHttpClient(String pin) {
    final normalizedPin = pin.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(normalizedPin)) {
      throw const FormatException('invalid_lab_tls_pin');
    }
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..badCertificateCallback = (certificate, _, _) =>
          fingerprintOfDer(certificate.der) == normalizedPin;
    return IOClient(client);
  }
}
