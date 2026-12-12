import 'errors.dart';

/// REP-1 (ن-24): minimum supported rep-app version.
///
/// Empty ⇒ the gate is OFF (default: it must not break the current build,
/// which sends no version at all). A deployment turns it on with the
/// `PICPOS_MIN_APP_VERSION` environment variable (e.g. `0.2.0`) or the
/// `minAppVersion` argument of `CloudApp`.
const kMinSupportedAppVersion = '';

/// Header the rep app sends on every `/mobile/*` data request.
const kAppVersionHeader = 'x-app-version';

/// Error code of a refused too-old build (HTTP 426). The device keeps its
/// pending documents and shows «يلزم تحديث التطبيق».
const kAppUpdateRequired = 'app_update_required';

/// `1.2.3` / `1.2.3+4` → `[1, 2, 3]`; null when it is not a dotted number list.
List<int>? parseAppVersion(String? raw) {
  if (raw == null) return null;
  final core = raw.trim().split(RegExp(r'[+\-]')).first;
  if (core.isEmpty) return null;
  final parts = <int>[];
  for (final p in core.split('.')) {
    final n = int.tryParse(p);
    if (n == null || n < 0) return null;
    parts.add(n);
  }
  return parts;
}

/// Negative when [a] < [b]; missing components count as 0.
int compareAppVersions(List<int> a, List<int> b) {
  for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x < y ? -1 : 1;
  }
  return 0;
}

/// Refuses a request from an app older than [minVersion].
class AppVersionGate {
  AppVersionGate(String? minVersion) : _min = parseAppVersion(minVersion);

  final List<int>? _min;
  bool get enabled => _min != null;

  /// Throws `ApiError(426, app_update_required)` when the gate is on and the
  /// sent version is missing, unparsable or older than the minimum.
  void check(String? sent) {
    final min = _min;
    if (min == null) return;
    final v = parseAppVersion(sent);
    if (v == null || compareAppVersions(v, min) < 0) {
      throw ApiError(426, kAppUpdateRequired, 'minimum app version is ${min.join('.')}');
    }
  }
}
