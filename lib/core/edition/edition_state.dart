// Edition gate B-1b: the in-memory entitlement derived from the VERIFIED
// licence key (or the build flavour). Never written to `settings` — an
// editable setting would be a new bypass; the key itself is already stored.
//
// RC1: every state resolves to `full`. An unactivated install is a full-edition
// TRIAL with the 50/50/50 limits (enforced by TrialState, untouched here).
// Static like TrialState because DAOs read it without a `Ref`.

import 'license_claims.dart';

enum EntitlementSource { trial, license, fullBuild }

class LicenseEntitlement {
  const LicenseEntitlement({
    required this.edition,
    required this.modules,
    required this.source,
    this.licenseId,
  });

  final String edition;
  final List<String> modules;
  final EntitlementSource source;
  final String? licenseId;

  static const LicenseEntitlement trialFull = LicenseEntitlement(
    edition: kEditionFull,
    modules: <String>[],
    source: EntitlementSource.trial,
  );

  /// Text for the `[EDITION]` log line (separate from the pinned `[TRIAL]` one).
  String logLine() => '[EDITION] edition=$edition source=${source.name}';
}

class EditionState {
  EditionState._();

  /// Written ONLY by `license_service.dart` and `trial_bootstrap.dart`
  /// (guarded by test/structural/edition_state_writers_test.dart).
  static LicenseEntitlement current = LicenseEntitlement.trialFull;

  static LicenseEntitlement resolve({
    LicenseClaims? claims,
    required bool fullBuild,
  }) {
    if (fullBuild) {
      return const LicenseEntitlement(
        edition: kEditionFull,
        modules: <String>[],
        source: EntitlementSource.fullBuild,
      );
    }
    if (claims != null) {
      return LicenseEntitlement(
        edition: claims.edition,
        modules: claims.modules,
        source: EntitlementSource.license,
        licenseId: claims.licenseId,
      );
    }
    return LicenseEntitlement.trialFull;
  }
}
