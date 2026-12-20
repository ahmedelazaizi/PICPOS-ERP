// FYA-A / d1: fiscal-year activation code encoding (pure Dart, no I/O).
//
// Binary layout (design.md section 1.1), big-endian everywhere:
//   byte 0      ver (high nibble) | kid (low nibble)
//   bytes 1-8   subject  = host machine id (16 hex chars = 8 bytes)
//   bytes 9-10  fyStart  = days since 2000-01-01 (uint16)
//   bytes 11-13 issuedAt = UTC hours since 2025-01-01 (uint24)
//   bytes 14-17 nonce    = uint32
// The signed message is [kFyDomainPrefix] followed by those 18 bytes. The code
// is the 18 payload bytes + the 64-byte Ed25519 signature (82 bytes), written
// as 132 Base32 characters + 3 check characters = 135 characters in 27 groups.
//
// This file only encodes and decodes. It never judges a signature and never
// reads a payload field on behalf of a verifier: see fy_activation_verifier.dart.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// RFC 4648 Base32 alphabet (same letters as the DB recovery code).
const String kFyAlphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// Domain separation prefix of the signed message.
const String kFyDomainPrefix = 'PICPOS-FYA1';

/// Prefix hashed together with the code bytes to build the check characters.
const String kFyCheckPrefix = 'FYA-CHK';

const int kFyFormatVersion = 1;
const int kFyPayloadLength = 18;
const int kFySignatureLength = 64;
const int kFyCodeByteLength = kFyPayloadLength + kFySignatureLength; // 82
const int kFyBodyChars = 132;
const int kFyCheckChars = 3;
const int kFyCodeChars = kFyBodyChars + kFyCheckChars; // 135
const int kFyGroupSize = 5;

/// Validity of a code from its issue hour (fixed in code by the owner decision).
const int kFyValidityHours = 168;

final DateTime kFyDayEpoch = DateTime.utc(2000, 1, 1);
final DateTime kFyHourEpoch = DateTime.utc(2025, 1, 1);

/// Machine id as shown by the app: 16 hex characters. Dashes, spaces and lower
/// case are tolerated. Returns the canonical upper-case form, or null.
String? normalizeFyMachineId(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\s-]'), '');
  if (!RegExp(r'^[0-9A-Fa-f]{16}$').hasMatch(cleaned)) return null;
  return cleaned.toUpperCase();
}

/// The 8 subject bytes for a machine id, or null when the id is malformed.
Uint8List? fyMachineIdToSubject(String machineId) {
  final normalized = normalizeFyMachineId(machineId);
  if (normalized == null) return null;
  return Uint8List.fromList([
    for (var i = 0; i < 16; i += 2)
      int.parse(normalized.substring(i, i + 2), radix: 16),
  ]);
}

class FyActivationPayload {
  FyActivationPayload({
    this.ver = kFyFormatVersion,
    required this.kid,
    required List<int> subject,
    required this.fyStartDays,
    required this.issuedAtHours,
    required this.nonce,
  }) : subject = Uint8List.fromList(subject) {
    _range('ver', ver, 0, 15);
    _range('kid', kid, 0, 15);
    _range('fyStartDays', fyStartDays, 0, 0xFFFF);
    _range('issuedAtHours', issuedAtHours, 0, 0xFFFFFF);
    _range('nonce', nonce, 0, 0xFFFFFFFF);
    if (this.subject.length != 8 || this.subject.any((b) => b < 0 || b > 255)) {
      throw ArgumentError.value(subject, 'subject', 'must be 8 bytes');
    }
  }

  /// Convenience for the issuer: dates instead of raw counters.
  factory FyActivationPayload.forDates({
    int kid = 1,
    required String machineId,
    required DateTime fyStart,
    required DateTime issuedAtUtc,
    required int nonce,
  }) {
    final subject = fyMachineIdToSubject(machineId);
    if (subject == null) {
      throw ArgumentError.value(machineId, 'machineId', 'not 16 hex chars');
    }
    return FyActivationPayload(
      kid: kid,
      subject: subject,
      fyStartDays: DateTime.utc(fyStart.year, fyStart.month, fyStart.day)
          .difference(kFyDayEpoch)
          .inDays,
      issuedAtHours: issuedAtUtc.toUtc().difference(kFyHourEpoch).inHours,
      nonce: nonce,
    );
  }

  /// Parses the 18 payload bytes. Judging the fields is the verifier's job.
  factory FyActivationPayload.fromBytes(List<int> bytes) {
    if (bytes.length != kFyPayloadLength) {
      throw const FormatException('payload must be $kFyPayloadLength bytes');
    }
    return FyActivationPayload(
      ver: bytes[0] >> 4,
      kid: bytes[0] & 0x0F,
      subject: bytes.sublist(1, 9),
      fyStartDays: (bytes[9] << 8) | bytes[10],
      issuedAtHours: (bytes[11] << 16) | (bytes[12] << 8) | bytes[13],
      nonce:
          (bytes[14] << 24) | (bytes[15] << 16) | (bytes[16] << 8) | bytes[17],
    );
  }

  final int ver;
  final int kid;
  final Uint8List subject;
  final int fyStartDays;
  final int issuedAtHours;
  final int nonce;

  DateTime get fyStart => kFyDayEpoch.add(Duration(days: fyStartDays));
  DateTime get issuedAtUtc => kFyHourEpoch.add(Duration(hours: issuedAtHours));
  DateTime get expiresAtUtc =>
      issuedAtUtc.add(const Duration(hours: kFyValidityHours));

  String get subjectHex => [
        for (final b in subject) b.toRadixString(16).padLeft(2, '0'),
      ].join().toUpperCase();

  String get nonceHex => nonce.toRadixString(16).padLeft(8, '0');

  Uint8List toBytes() {
    final out = Uint8List(kFyPayloadLength);
    out[0] = ((ver & 0x0F) << 4) | (kid & 0x0F);
    out.setRange(1, 9, subject);
    out[9] = (fyStartDays >> 8) & 0xFF;
    out[10] = fyStartDays & 0xFF;
    out[11] = (issuedAtHours >> 16) & 0xFF;
    out[12] = (issuedAtHours >> 8) & 0xFF;
    out[13] = issuedAtHours & 0xFF;
    out[14] = (nonce >> 24) & 0xFF;
    out[15] = (nonce >> 16) & 0xFF;
    out[16] = (nonce >> 8) & 0xFF;
    out[17] = nonce & 0xFF;
    return out;
  }

  static void _range(String name, int v, int min, int max) {
    if (v < min || v > max) {
      throw ArgumentError.value(v, name, 'must be within $min..$max');
    }
  }
}

/// The exact bytes that are signed: `PICPOS-FYA1` + payload bytes.
Uint8List fySignedMessage(List<int> payloadBytes) {
  if (payloadBytes.length != kFyPayloadLength) {
    throw ArgumentError.value(payloadBytes.length, 'payloadBytes', 'length');
  }
  return Uint8List.fromList([...ascii.encode(kFyDomainPrefix), ...payloadBytes]);
}

/// `signedMessage(payload)` of the plan: the same bytes for a typed payload.
Uint8List signedMessage(FyActivationPayload payload) =>
    fySignedMessage(payload.toBytes());

/// Why [FyCodeText.decode] refused a text.
enum FyCodeError {
  /// Wrong length, a character outside the alphabet, or non-zero padding.
  format,

  /// Well-formed but the three check characters disagree: a copy error.
  typo,
}

class FyDecodedCode {
  FyDecodedCode(List<int> payloadBytes, List<int> signature)
      : payloadBytes = Uint8List.fromList(payloadBytes),
        signature = Uint8List.fromList(signature);

  /// Raw 18 bytes. Not parsed: nothing here is authenticated yet.
  final Uint8List payloadBytes;
  final Uint8List signature;
}

typedef FyDecodeResult = ({FyDecodedCode? code, FyCodeError? error});

class FyCodeText {
  FyCodeText._();

  /// Upper-cases ASCII letters, drops whitespace / dashes / bidi marks, reads
  /// Arabic-Indic digits as ASCII, and maps the look-alike digits that are not
  /// in the alphabet: `0->O`, `1->I`, `8->B`.
  static String normalize(String input) {
    final out = StringBuffer();
    for (var c in input.runes) {
      if (c >= 0x0660 && c <= 0x0669) {
        c = c - 0x0660 + 0x30;
      } else if (c >= 0x06F0 && c <= 0x06F9) {
        c = c - 0x06F0 + 0x30;
      }
      if (_ignorable(c)) continue;
      if (c >= 0x61 && c <= 0x7A) c -= 0x20;
      switch (c) {
        case 0x30:
          c = 0x4F; // 0 -> O
        case 0x31:
          c = 0x49; // 1 -> I
        case 0x38:
          c = 0x42; // 8 -> B
      }
      out.writeCharCode(c);
    }
    return out.toString();
  }

  /// 135 characters in 27 dash-separated groups of 5.
  static String encode(FyActivationPayload payload, List<int> signature) =>
      encodeRaw(payload.toBytes(), signature);

  /// Same as [encode] from raw bytes (used to test forged payloads).
  static String encodeRaw(List<int> payloadBytes, List<int> signature) {
    if (payloadBytes.length != kFyPayloadLength) {
      throw ArgumentError.value(payloadBytes.length, 'payloadBytes', 'length');
    }
    if (signature.length != kFySignatureLength) {
      throw ArgumentError.value(signature.length, 'signature', 'length');
    }
    final compact = encodeCompact(Uint8List.fromList([
      ...payloadBytes,
      ...signature,
    ]));
    return [
      for (var i = 0; i < compact.length; i += kFyGroupSize)
        compact.substring(i, i + kFyGroupSize),
    ].join('-');
  }

  /// 82 bytes -> 135 characters without separators.
  static String encodeCompact(Uint8List codeBytes) {
    if (codeBytes.length != kFyCodeByteLength) {
      throw ArgumentError.value(codeBytes.length, 'codeBytes', 'length');
    }
    return _base32(codeBytes) + _checkChars(codeBytes);
  }

  /// Fingerprint stored in logs instead of the code: first 16 lower-case hex
  /// characters of SHA-256 over the normalized 135-character text.
  static String fingerprint(String codeText) {
    final normalized = normalize(codeText);
    return sha256.convert(utf8.encode(normalized)).toString().substring(0, 16);
  }

  static FyDecodeResult decode(String text) {
    FyDecodeResult no(FyCodeError e) => (code: null, error: e);
    // Bound the work before touching a hostile paste.
    if (text.length > 4096) return no(FyCodeError.format);
    final normalized = normalize(text);
    if (normalized.length != kFyCodeChars) return no(FyCodeError.format);
    for (var i = 0; i < normalized.length; i++) {
      if (!kFyAlphabet.contains(normalized[i])) return no(FyCodeError.format);
    }

    final bytes = _unBase32(normalized.substring(0, kFyBodyChars));
    if (bytes == null) return no(FyCodeError.format); // non-zero padding bits
    if (_checkChars(bytes) != normalized.substring(kFyBodyChars)) {
      return no(FyCodeError.typo);
    }
    return (
      code: FyDecodedCode(
        bytes.sublist(0, kFyPayloadLength),
        bytes.sublist(kFyPayloadLength),
      ),
      error: null,
    );
  }

  static String _checkChars(Uint8List codeBytes) {
    final digest =
        sha256.convert([...ascii.encode(kFyCheckPrefix), ...codeBytes]).bytes;
    final bits = (digest[0] << 7) | (digest[1] >> 1); // first 15 bits
    return String.fromCharCodes([
      kFyAlphabet.codeUnitAt((bits >> 10) & 31),
      kFyAlphabet.codeUnitAt((bits >> 5) & 31),
      kFyAlphabet.codeUnitAt(bits & 31),
    ]);
  }

  static String _base32(Uint8List bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        out.write(kFyAlphabet[(buffer >> bits) & 31]);
      }
      buffer &= (1 << bits) - 1;
    }
    if (bits > 0) out.write(kFyAlphabet[(buffer << (5 - bits)) & 31]);
    return out.toString();
  }

  /// Returns null when the trailing padding bits are not all zero, so a code
  /// has exactly one textual form.
  static Uint8List? _unBase32(String body) {
    final out = <int>[];
    var buffer = 0;
    var bits = 0;
    for (var i = 0; i < body.length; i++) {
      buffer = (buffer << 5) | kFyAlphabet.indexOf(body[i]);
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.add((buffer >> bits) & 0xFF);
        buffer &= (1 << bits) - 1;
      }
    }
    if (buffer != 0) return null;
    return Uint8List.fromList(out);
  }

  static bool _ignorable(int c) =>
      (c >= 0x09 && c <= 0x0D) ||
      c == 0x20 ||
      c == 0x2D ||
      c == 0x85 ||
      c == 0xA0 ||
      c == 0x061C ||
      c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200F) || // spaces, zero-width, directional marks
      (c >= 0x2010 && c <= 0x2015) || // dash variants
      (c >= 0x2028 && c <= 0x202F) || // separators, bidi embeddings
      c == 0x205F ||
      c == 0x2060 ||
      (c >= 0x2066 && c <= 0x2069) ||
      c == 0x2212 ||
      c == 0x3000 ||
      c == 0xFE58 ||
      c == 0xFE63 ||
      c == 0xFEFF ||
      c == 0xFF0D;
}
