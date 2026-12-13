// Edition gate B-1a: the claims carried by a signed PP2 licence key.
//
// Pure Dart (no Flutter). `parse` is called ONLY after the Ed25519 signature
// was verified, so no decision is ever made on unauthenticated bytes.
//
// RC1 rules (fail closed): see `.agents/qa/edition_gate_minimal_plan.md` §2.

const String kEditionFull = 'full';

/// Every edition name the format knows.
const Set<String> kKnownEditions = {'lite', 'restaurant', 'trade', 'full'};

/// Editions this build can actually enforce. RC1 = full only: a key for a
/// restricted edition is REJECTED (owner decision) rather than silently
/// granted everything.
const Set<String> kSupportedEditionsRc1 = {kEditionFull, 'lite'};

const int kMaxLicenseModules = 64;
const int kMaxLicenseIdLength = 64;
final RegExp _moduleId = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

enum LicenseRejection {
  format,
  signature,
  version,
  machine,
  issuedAt,
  editionUnsupported,
  editionInvalid,
  modulesInvalid,
  restrictionUnsupported,
  licenseIdInvalid,
}

class LicenseClaims {
  const LicenseClaims({
    required this.v,
    required this.machineId,
    required this.issuedAt,
    required this.edition,
    required this.modules,
    this.licenseId,
  });

  final int v;
  final String machineId;
  final DateTime issuedAt;
  final String edition;
  final List<String> modules;
  final String? licenseId;

  /// Parses an already signature-verified [payload].
  static ({LicenseClaims? claims, LicenseRejection? reason}) parse(
      Map<dynamic, dynamic> payload, String machineId) {
    ({LicenseClaims? claims, LicenseRejection? reason}) reject(
            LicenseRejection r) =>
        (claims: null, reason: r);

    if (payload['v'] != 2) return reject(LicenseRejection.version);
    if (payload['machineId'] != machineId) {
      return reject(LicenseRejection.machine);
    }
    final issuedRaw = payload['issuedAt'];
    final issuedAt = issuedRaw is String ? DateTime.tryParse(issuedRaw) : null;
    if (issuedAt == null) return reject(LicenseRejection.issuedAt);

    // edition: absent => full; present must be a known String.
    var edition = kEditionFull;
    if (payload.containsKey('edition')) {
      final e = payload['edition'];
      if (e is! String || !kKnownEditions.contains(e)) {
        return reject(LicenseRejection.editionInvalid);
      }
      if (!kSupportedEditionsRc1.contains(e)) {
        return reject(LicenseRejection.editionUnsupported);
      }
      edition = e;
    }

    // modules: absent => []; stored, not interpreted in RC1.
    var modules = const <String>[];
    if (payload.containsKey('modules')) {
      final m = payload['modules'];
      if (m is! List || m.length > kMaxLicenseModules) {
        return reject(LicenseRejection.modulesInvalid);
      }
      final seen = <String>{};
      for (final item in m) {
        if (item is! String || !_moduleId.hasMatch(item) || !seen.add(item)) {
          return reject(LicenseRejection.modulesInvalid);
        }
      }
      modules = List.unmodifiable(m.cast<String>());
    }

    // Restricting fields cannot be enforced in RC1; accepting-and-ignoring
    // them would grant a wider right than the one that was signed.
    if (payload['expiresAt'] != null ||
        payload['limits'] != null ||
        (payload.containsKey('type') && payload['type'] != 'perpetual')) {
      return reject(LicenseRejection.restrictionUnsupported);
    }

    String? licenseId;
    if (payload.containsKey('licenseId')) {
      final id = payload['licenseId'];
      if (id != null) {
        if (id is! String || id.length > kMaxLicenseIdLength) {
          return reject(LicenseRejection.licenseIdInvalid);
        }
        licenseId = id;
      }
    }

    return (
      claims: LicenseClaims(
        v: 2,
        machineId: machineId,
        issuedAt: issuedAt,
        edition: edition,
        modules: modules,
        licenseId: licenseId,
      ),
      reason: null,
    );
  }
}

/// Result of verifying a key: valid with [claims], or rejected with [reason].
class LicenseVerification {
  const LicenseVerification.valid(LicenseClaims this.claims) : reason = null;
  const LicenseVerification.rejected(LicenseRejection this.reason)
      : claims = null;

  final LicenseClaims? claims;
  final LicenseRejection? reason;
  bool get isValid => claims != null;
}
