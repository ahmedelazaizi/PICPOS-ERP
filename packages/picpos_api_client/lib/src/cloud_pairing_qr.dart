/// The pairing QR of the cloud-linked phone apps (Admin and Van / Rep).
///
/// Unlike the LAN apps (Cashier, Warehouse: `PairingPayload`, pinned to the
/// desktop certificate), these two apps talk to the company cloud, which is
/// reached over a public-CA https URL, so the QR carries no certificate
/// fingerprint. Admin additionally pins the desktop signing key (ADR-M3).
///
/// JSON: `{v:1, kind:'admin'|'rep', cloudUrl, cloudCode, exp?, desktopSigningKey?,
/// company?}`. An old Admin QR without `kind` (but with a signing key) is still
/// read as `admin`.
library;

import 'dart:convert';

import 'command_envelope.dart';
import 'manage_client.dart';
import 'mobile_password.dart';
import 'signature.dart';

/// Which cloud-linked app a QR is for.
enum CloudPairingKind { admin, rep }

/// The camera could not be used (permission denied or no camera). The
/// onboarding screens catch it and keep the manual entry visible.
class CameraUnavailableException implements Exception {
  const CameraUnavailableException({this.permissionDenied = false});
  final bool permissionDenied;
  @override
  String toString() => 'CameraUnavailableException(permissionDenied: $permissionDenied)';
}

class CloudPairingQr {
  const CloudPairingQr({
    required this.kind,
    required this.cloudUrl,
    required this.code,
    this.expiresAt,
    this.desktopSigningKey,
    this.company,
    this.bind,
    this.act,
  });

  final CloudPairingKind kind;
  final Uri cloudUrl;
  final String code;
  final DateTime? expiresAt;
  final String? desktopSigningKey;
  final String? company;

  /// v2 Admin QR only: the desktop's pairing secret (see [PairingOffer.bind]).
  final String? bind;
  final String? act;

  bool isExpired(DateTime now) => expiresAt != null && !now.isBefore(expiresAt!);

  /// Parses and validates [raw] for the app [expected]. Throws
  /// [FormatException] with a stable reason: `not_json`, `not_object`,
  /// `wrong_kind` (another app's QR, including a LAN one), `not_https`,
  /// `invalid_url`, `invalid_code`, `invalid_qr`, `expired`.
  factory CloudPairingQr.parse(String raw, {required CloudPairingKind expected, required DateTime now}) {
    final Object? m;
    try {
      m = jsonDecode(raw.trim());
    } on FormatException {
      throw const FormatException('not_json');
    }
    if (m is! Map) throw const FormatException('not_object');
    final key = m['desktopSigningKey'];
    final kindName = m['kind'] ?? (key is String ? 'admin' : null);
    if (m['v'] == 2 && m.containsKey('fp')) throw const FormatException('wrong_kind');
    // v2 = Admin QR carrying the pairing `bind` secret (admin_security_plan §5.1).
    if ((m['v'] != 1 && m['v'] != 2) || m['cloudUrl'] == null) {
      // A LAN payload or something else entirely.
      throw FormatException(m.containsKey('url') || m.containsKey('serverHost') ? 'wrong_kind' : 'invalid_qr');
    }
    final kind = CloudPairingKind.values.where((k) => k.name == kindName).firstOrNull;
    if (kind == null) throw const FormatException('invalid_qr');
    if (kind != expected) throw const FormatException('wrong_kind');

    final url = Uri.tryParse('${m['cloudUrl']}'.trim());
    if (url == null || url.host.isEmpty) throw const FormatException('invalid_url');
    if (!url.isScheme('https')) throw const FormatException('not_https');
    final code = PairingOffer.normalizeCode('${m['cloudCode'] ?? ''}');
    if (!PairingOffer.isValidCode(code)) throw const FormatException('invalid_code');
    if (kind == CloudPairingKind.admin) {
      if (key is! String) throw const FormatException('invalid_qr');
      try {
        PayloadVerifier.fromBase64(key); // validates the key encoding
      } on FormatException {
        throw const FormatException('invalid_qr');
      }
    }
    String? bind;
    if (m['v'] == 2) {
      final b = m['bind'];
      try {
        if (kind != CloudPairingKind.admin || b is! String) throw const FormatException('invalid_qr');
        decodePairingBind(b);
      } on FormatException {
        throw const FormatException('invalid_qr');
      }
      bind = b;
    }
    String? act;
    if (m.containsKey('act')) {
      final rawAct = m['act'];
      if (rawAct is! String) throw const FormatException('invalid_qr');
      try {
        act = canonicalActivationCode(rawAct);
      } on ActivationCodeException {
        throw const FormatException('invalid_qr');
      }
    }
    final exp = m['exp'];
    final parsed = CloudPairingQr(
      kind: kind,
      cloudUrl: url,
      code: code,
      expiresAt: exp is int ? DateTime.fromMillisecondsSinceEpoch(exp) : null,
      desktopSigningKey: key is String ? key : null,
      company: m['company'] is String ? m['company'] as String : null,
      bind: bind,
      act: act,
    );
    if (parsed.isExpired(now)) throw const FormatException('expired');
    return parsed;
  }

  /// The Admin session input (code + cloud URL + pinned signing key).
  PairingOffer toOffer() =>
      PairingOffer(cloudUrl: cloudUrl, code: code, desktopSigningKey: desktopSigningKey, company: company, bind: bind, act: act);

  /// What the desktop puts in the QR. A non-null [bind] (Admin only) makes it v2.
  static String encode({
    required CloudPairingKind kind,
    required String cloudUrl,
    required String code,
    DateTime? expiresAt,
    String? desktopSigningKey,
    String? company,
    String? bind,
    String? act,
  }) => jsonEncode({
    'v': bind == null ? 1 : 2,
    'kind': kind.name,
    'cloudUrl': cloudUrl,
    'cloudCode': code,
    'exp': ?expiresAt?.millisecondsSinceEpoch,
    'desktopSigningKey': ?desktopSigningKey,
    'company': ?company,
    'bind': ?bind,
    if (act != null) 'act': canonicalActivationCode(act),
  });
}
