// FYA-B / d3: names and shape of the "used" marker and the trusted floor
// (design.md section 4). They live in the existing `settings` table and in the
// device secure storage; no schema is involved. Pure Dart.

import 'dart:convert';

/// `fy_activation.used.<nonceHex8>`: one row per consumed code.
const String kFyUsedPrefix = 'fy_activation.used.';

/// Largest signed `issuedAt` ever accepted on this database.
const String kFyTrustedFloorKey = 'fy_activation.trusted_floor';

String fyUsedKey(String nonceHex) => '$kFyUsedPrefix$nonceHex';

/// What is stored under a used-marker key.
class FyUsedMarker {
  const FyUsedMarker({
    required this.fyStart,
    required this.yearId,
    required this.userId,
    required this.userName,
    required this.usedAtUtc,
    required this.issuedAt,
    required this.kid,
    required this.codeFp,
  });

  final String fyStart; // yyyy-MM-dd
  final int? yearId;
  final int userId;
  final String userName;
  final DateTime usedAtUtc;
  final DateTime issuedAt;
  final int kid;
  final String codeFp;

  FyUsedMarker withYear(int id) => FyUsedMarker(
        fyStart: fyStart,
        yearId: id,
        userId: userId,
        userName: userName,
        usedAtUtc: usedAtUtc,
        issuedAt: issuedAt,
        kid: kid,
        codeFp: codeFp,
      );

  String toJson() => jsonEncode({
        'fyStart': fyStart,
        'yearId': yearId,
        'userId': userId,
        'userName': userName,
        'usedAtUtc': usedAtUtc.toUtc().toIso8601String(),
        'issuedAt': issuedAt.toUtc().toIso8601String(),
        'kid': kid,
        'codeFp': codeFp,
      });

  /// Lenient: a marker only has to prove "used"; a damaged value still counts
  /// as used, with the details missing.
  static FyUsedMarker? tryParse(String? text) {
    if (text == null) return null;
    try {
      final m = jsonDecode(text);
      if (m is! Map<String, dynamic>) return null;
      return FyUsedMarker(
        fyStart: '${m['fyStart'] ?? ''}',
        yearId: m['yearId'] is int ? m['yearId'] as int : null,
        userId: m['userId'] is int ? m['userId'] as int : 0,
        userName: '${m['userName'] ?? ''}',
        usedAtUtc: DateTime.tryParse('${m['usedAtUtc']}')?.toUtc() ??
            DateTime.utc(1970),
        issuedAt: DateTime.tryParse('${m['issuedAt']}')?.toUtc() ??
            DateTime.utc(1970),
        kid: m['kid'] is int ? m['kid'] as int : 0,
        codeFp: '${m['codeFp'] ?? ''}',
      );
    } on FormatException {
      return null;
    }
  }
}

/// Parses a stored trusted floor (ISO-8601), or null.
DateTime? parseFyTrustedFloor(String? text) =>
    text == null ? null : DateTime.tryParse(text)?.toUtc();

DateTime? maxFloor(DateTime? a, DateTime? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a.isAfter(b) ? a : b;
}
