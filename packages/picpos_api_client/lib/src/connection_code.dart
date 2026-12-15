/// The single-text "connection code" (CON-D, plan D11): one string the office
/// shows and the phone pastes, instead of address + pairing code + fingerprint.
///
/// Layout (version 1): 36 symbols, shown as 9 groups of 4 joined by `-`
/// (`XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`, 44 characters). The first
/// 34 symbols are a 170-bit stream, the last 2 are the check symbols:
///
///  * 2 bits  - format version (1; 0 is never issued);
///  * 40 bits - the one-time pairing code (8 symbols of [connectionCodeAlphabet],
///    the same 32 symbols the desktop draws it from, 5 bits each);
///  * 80 bits - the FIRST 10 BYTES of the SHA-256 fingerprint of the desktop's
///    TLS certificate (exactly 80 bits, never fewer: a public fingerprint can be
///    ground against, and 80 bits keeps that out of reach);
///  * 32 bits - the desktop's IPv4 address (there is no discovery yet, so the
///    code carries the address too);
///  * 16 bits - the LAN server port.
///
/// Check symbols: `c1` = sum of the 34 symbol values mod 32 (any single wrong
/// symbol changes it, so every single typing mistake is caught); `c2` = the
/// position-weighted sum mod 32 (any swap of two neighbouring different symbols
/// changes it while `c1` stays equal, so a transposition inside the data is
/// caught too). This detects typing mistakes BEFORE any connection; it is not
/// a MAC and adds no security: trust comes from the certificate fingerprint match.
///
/// Alphabet: `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`. It drops 0, O, 1 and I.
/// `L` is kept only because exactly 32 symbols are needed for 5 bits and this
/// is the alphabet the desktop already uses for pairing codes (8 pairing
/// characters then map 1:1); `L`'s only look-alikes (1, I) are absent, and the
/// decoder ignores case.
///
/// The pairing code and the fingerprint prefix are secrets of a ten-minute
/// one-time offer: this file never logs them and exception messages carry
/// only a stable reason.
library;

/// The 32 symbols (5 bits each) of a connection code and of the pairing code.
const String connectionCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Number of fingerprint bits a code carries. Never lower this.
const int connectionCodeFingerprintBits = 80;

/// Why a code was refused: `bad_length`, `bad_char`, `bad_checksum`,
/// `unsupported_version`, `bad_address`. Never carries the typed text.
class ConnectionCodeException implements Exception {
  const ConnectionCodeException(this.reason);
  final String reason;
  @override
  String toString() => 'ConnectionCodeException($reason)';
}

class ConnectionCode {
  const ConnectionCode({
    required this.pairingCode,
    required this.fingerprintPrefix,
    required this.host,
    required this.port,
    this.version = currentVersion,
  });

  static const int currentVersion = 1;
  static const int _payloadSymbols = 34;
  static const int _totalSymbols = _payloadSymbols + 2;

  /// Builds a code from what the desktop already has: the 8-symbol pairing
  /// code, the full SHA-256 fingerprint (64 hex, `:` and case tolerated),
  /// the IPv4 host and the port. Throws [ArgumentError] on bad input.
  factory ConnectionCode.forOffer({
    required String pairingCode,
    required String fingerprintHex,
    required String host,
    required int port,
  }) {
    final fp = fingerprintHex.trim().toLowerCase().replaceAll(':', '');
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(fp)) {
      throw ArgumentError.value('<fingerprint>', 'fingerprintHex', 'not a SHA-256 digest');
    }
    return ConnectionCode(
      pairingCode: pairingCode.trim().toUpperCase(),
      fingerprintPrefix: fp.substring(0, connectionCodeFingerprintBits ~/ 4),
      host: host.trim(),
      port: port,
    );
  }

  final int version;

  /// The one-time pairing code, 8 symbols of [connectionCodeAlphabet].
  final String pairingCode;

  /// First 80 bits of the certificate SHA-256, 20 lower-case hex characters.
  final String fingerprintPrefix;

  /// Dotted IPv4 of the desktop.
  final String host;
  final int port;

  /// `https://host:port`.
  Uri get url => Uri(scheme: 'https', host: host, port: port);

  /// True when [fullFingerprintHex] (64 hex, SHA-256 of the certificate)
  /// starts with the 80 bits this code carries. Constant time over the prefix.
  bool matchesFingerprint(String fullFingerprintHex) {
    final fp = fullFingerprintHex.trim().toLowerCase().replaceAll(':', '');
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(fp)) return false;
    return constantTimeEquals(fp.substring(0, fingerprintPrefix.length), fingerprintPrefix);
  }

  /// The grouped text, e.g. `K7MX-P2RD-...` (9 groups of 4).
  String encode() {
    _validate();
    final bits = <int>[];
    void put(int value, int width) {
      for (var i = width - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    put(version, 2);
    for (final ch in pairingCode.split('')) {
      put(connectionCodeAlphabet.indexOf(ch), 5);
    }
    for (var i = 0; i < fingerprintPrefix.length; i++) {
      put(int.parse(fingerprintPrefix[i], radix: 16), 4);
    }
    for (final o in host.split('.')) {
      put(int.parse(o), 8);
    }
    put(port, 16);

    final symbols = <int>[];
    for (var i = 0; i < bits.length; i += 5) {
      var v = 0;
      for (var j = 0; j < 5; j++) {
        v = (v << 1) | bits[i + j];
      }
      symbols.add(v);
    }
    final (c1, c2) = _checks(symbols);
    symbols
      ..add(c1)
      ..add(c2);
    final text = symbols.map((s) => connectionCodeAlphabet[s]).join();
    return [for (var i = 0; i < text.length; i += 4) text.substring(i, i + 4)].join('-');
  }

  /// Reads a typed or pasted code. Ignores case, spaces and dashes. Throws
  /// [ConnectionCodeException] (`bad_length`, `bad_char`, `bad_checksum`,
  /// `unsupported_version`, `bad_address`).
  factory ConnectionCode.decode(String input) {
    final text = normalize(input);
    if (text.length != _totalSymbols) throw const ConnectionCodeException('bad_length');
    final symbols = <int>[];
    for (final ch in text.split('')) {
      final v = connectionCodeAlphabet.indexOf(ch);
      if (v < 0) throw const ConnectionCodeException('bad_char');
      symbols.add(v);
    }
    final payload = symbols.sublist(0, _payloadSymbols);
    final (c1, c2) = _checks(payload);
    if (!_eq(c1, symbols[_payloadSymbols]) | !_eq(c2, symbols[_payloadSymbols + 1])) {
      throw const ConnectionCodeException('bad_checksum');
    }
    final bits = <int>[
      for (final s in payload)
        for (var i = 4; i >= 0; i--) (s >> i) & 1,
    ];
    var pos = 0;
    int take(int width) {
      var v = 0;
      for (var i = 0; i < width; i++) {
        v = (v << 1) | bits[pos++];
      }
      return v;
    }

    final version = take(2);
    if (version != currentVersion) throw const ConnectionCodeException('unsupported_version');
    final code = [for (var i = 0; i < 8; i++) connectionCodeAlphabet[take(5)]].join();
    final fp = [for (var i = 0; i < connectionCodeFingerprintBits ~/ 4; i++) take(4).toRadixString(16)].join();
    final octets = [for (var i = 0; i < 4; i++) take(8)];
    final port = take(16);
    if (port == 0 || octets.every((o) => o == 0)) throw const ConnectionCodeException('bad_address');
    return ConnectionCode(
      version: version,
      pairingCode: code,
      fingerprintPrefix: fp,
      host: octets.join('.'),
      port: port,
    );
  }

  /// Upper-cases and strips spaces, dashes and other separators a paste may
  /// bring (non-breaking and zero-width spaces, Unicode dashes).
  static String normalize(String input) => input
      .replaceAll(RegExp('[\\s\\u00A0\\u200B-\\u200F\\u202A-\\u202E\\u2010-\\u2015\\u2212\\-]'), '')
      .toUpperCase();

  /// Re-groups what the user has typed so far in blocks of 4 (for a field that
  /// formats while typing). Nothing but separators is dropped: a wrong symbol
  /// stays visible so [decode] can report it instead of it vanishing silently.
  static String regroup(String input) {
    final kept = normalize(input);
    return [for (var i = 0; i < kept.length; i += 4) kept.substring(i, i + 4 > kept.length ? kept.length : i + 4)]
        .join('-');
  }

  static bool _eq(int a, int b) => a == b;

  static (int, int) _checks(List<int> symbols) {
    var sum = 0;
    var weighted = 0;
    for (var i = 0; i < symbols.length; i++) {
      sum += symbols[i];
      weighted += (i + 1) * symbols[i];
    }
    return (sum % 32, weighted % 32);
  }

  void _validate() {
    if (version != currentVersion) throw ArgumentError.value(version, 'version', 'unsupported');
    if (pairingCode.length != 8 || pairingCode.split('').any((c) => !connectionCodeAlphabet.contains(c))) {
      throw ArgumentError.value('<code>', 'pairingCode', 'must be 8 symbols of the pairing alphabet');
    }
    if (!RegExp(r'^[0-9a-f]{20}$').hasMatch(fingerprintPrefix)) {
      throw ArgumentError.value('<fingerprint>', 'fingerprintPrefix', 'must be exactly 80 bits (20 hex)');
    }
    final octets = host.split('.');
    final ok = octets.length == 4 &&
        octets.every((o) => RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(o) && int.parse(o) <= 255) &&
        !octets.every((o) => o == '0');
    if (!ok) throw ArgumentError.value(host, 'host', 'not a dotted IPv4 address');
    if (port < 1 || port > 65535) throw ArgumentError.value(port, 'port', 'out of range');
  }
}

/// Equality that does not stop at the first difference.
bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
