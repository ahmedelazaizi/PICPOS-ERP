import 'trial_policy.dart';

// يقرؤه طبقةُ DAO (ملفات `part` لا تستورد): الإصدار الفعلي lite/full.
export '../edition/effective_edition.dart' show EffectiveEdition;

/// Static global state for Trial and Licensing.
/// Moved out of LicenseService to break circular dependency with database layer.
class TrialState {
  /// Whether the app has been verified as activated
  static bool isActivatedCached = false;

  /// Whether the trial limits are ENFORCED in this process.
  ///
  /// `false` by default so unit/widget tests (which create hundreds of rows)
  /// are unaffected; the production entry point (`main.dart`) sets it to
  /// `true` for every build except an explicit `FULL_BUILD=true` build
  /// (see `TrialBuild.fullBuild`). Root cause of "delivered builds were not
  /// trial": enforcement used to hide behind `AppConfig.isDemo`
  /// (`--dart-define=IS_DEMO`, default false, passed by no build script).
  static bool enforcementEnabled = false;

  /// Current trial policy in effect
  static TrialPolicy activePolicy = TrialPolicy.defaultTrial;

  /// Whether the app is currently in trial mode (not full version)
  static bool get isTrial => activePolicy.hasLimits && !isActivatedCached;

  /// Whether creation limits must be enforced right now.
  static bool get limitsActive => enforcementEnabled && isTrial;

  /// Whether to show a watermark on receipts
  static bool get showWatermark => isTrial && activePolicy.watermark;
}
