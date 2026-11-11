import 'dart:async';

import 'package:picpos_api_client/picpos_api_client.dart';

/// Why the desktop could not be reached, as a stable key (`conn_<key>` in
/// strings.dart) a cashier can read.
String connectionFailureKey(Object error) {
  final api = error is M1PosApiError ? error.error : error;
  if (api is TimeoutException) return 'timeout';
  if (api is FormatException) return 'badReply';
  if (api is ApiError) {
    if (api.kind == ApiErrorKind.network) {
      final text = (api.message ?? '').toLowerCase();
      if (text.contains('timeout') || text.contains('timed out')) return 'timeout';
      if (text.contains('handshake') ||
          text.contains('certificate') ||
          text.contains('pinn')) {
        return 'certificate';
      }
      if (text.contains('refused')) return 'refused';
      if (text.contains('lookup') ||
          text.contains('unreachable') ||
          text.contains('no route')) {
        return 'unreachable';
      }
      return 'network';
    }
    if (api.code == ApiError.serverNotAcceptingCode) return 'restarting';
    if (api.code == ApiError.invalidApiTokenCode) return 'token';
    if (api.kind == ApiErrorKind.rateLimited) return 'rateLimited';
    if (api.kind == ApiErrorKind.unavailable) return 'serverError';
    if (api.kind == ApiErrorKind.unauthorized) return 'session';
  }
  return 'unknown';
}

/// Reachability of the desktop as the status badge shows it. One failed probe
/// is tolerated once the desktop has answered at least once (Wi-Fi blips, a
/// phone waking up); [failuresForOffline] consecutive failures flip it to
/// offline. Before the first success a single failure already counts, so the
/// first load shows its error immediately instead of pretending to connect.
class ConnectionTracker {
  ConnectionTracker({this.failuresForOffline = 2, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final int failuresForOffline;
  final DateTime Function() _now;
  DateTime? lastSuccess;
  Object? lastFailure;
  int consecutiveFailures = 0;

  bool get online => consecutiveFailures == 0 && lastSuccess != null;

  /// Show Â«ØºÙŠØ± Ù…ØªØµÙ„Â»: not reachable now, and not just a single blip.
  bool get offline =>
      consecutiveFailures >= failuresForOffline ||
      (consecutiveFailures > 0 && lastSuccess == null);

  void success() {
    lastSuccess = _now();
    consecutiveFailures = 0;
    lastFailure = null;
  }

  /// A check the cashier asked for (sync button, pull to refresh) is not a
  /// blip: one failure there is already «غير متصل».
  void confirmOffline() {
    if (consecutiveFailures > 0 && consecutiveFailures < failuresForOffline) {
      consecutiveFailures = failuresForOffline;
    }
  }

  void failure(Object error) {
    consecutiveFailures++;
    lastFailure = error;
  }
}
