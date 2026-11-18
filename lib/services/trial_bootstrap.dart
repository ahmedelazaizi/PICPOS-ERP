import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/edition/edition_state.dart';
import '../core/trial/trial_limits.dart';
import '../core/trial/trial_state.dart';
import '../data/providers/providers.dart';
import 'license_service.dart';

/// Startup switch for the trial build (owner decision 2026-11-15).
///
/// Every delivered build is a TRIAL unless built with the explicit opt-in
/// `--dart-define=FULL_BUILD=true`. Enforcement is switched ON first (fail
/// closed), then the signed activation is verified from the key file / secure
/// storage; a valid key lifts the limits. Runs BEFORE the API server accepts
/// requests, so thin clients are limited from the first request.
Future<void> initTrialMode(AppDatabase db) async {
  TrialState.enforcementEnabled = !TrialBuild.fullBuild || AppConfig.isDemo;
  if (!TrialState.enforcementEnabled) {
    EditionState.current = EditionState.resolve(fullBuild: true);
    debugPrint(TrialBuild.logLine());
    debugPrint(EditionState.current.logLine());
    return;
  }
  final container = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  try {
    await container.read(licenseServiceProvider).refreshActivationStatus();
  } catch (e) {
    // Fail closed: stays a trial when verification itself fails.
    debugPrint('[TRIAL] activation check failed (staying trial): $e');
  } finally {
    container.dispose();
    debugPrint(TrialBuild.logLine());
  }
}
