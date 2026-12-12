// REP-1 (ن-24): the minimum rep-app version gate (no PostgreSQL needed).
//  * disabled by default (empty minimum) so the current build keeps working;
//  * a version older than the minimum, a missing or an unparsable one is
//    refused with an explicit `426 app_update_required`;
//  * the minimum itself and newer versions pass.
import 'package:picpos_cloud/src/service/app_version_gate.dart';
import 'package:picpos_cloud/src/service/errors.dart';
import 'package:test/test.dart';

void main() {
  ApiError? refusal(AppVersionGate g, String? sent) {
    try {
      g.check(sent);
      return null;
    } on ApiError catch (e) {
      return e;
    }
  }

  test('the shipped default is OFF: nothing is refused, not even a missing header', () {
    final g = AppVersionGate(kMinSupportedAppVersion);
    expect(kMinSupportedAppVersion, isEmpty);
    expect(g.enabled, isFalse);
    expect(refusal(g, null), isNull);
    expect(refusal(g, '0.0.1'), isNull);
  });

  test('an older version is refused with an explicit app_update_required (426)', () {
    final g = AppVersionGate('0.2.0');
    final e = refusal(g, '0.1.0');
    expect(e, isNotNull);
    expect(e!.status, 426);
    expect(e.code, 'app_update_required');
    expect(e.toJson()['error'], 'app_update_required');
    expect(e.message, contains('0.2.0'));
  });

  test('a build that sends no version (or garbage) counts as older', () {
    final g = AppVersionGate('0.2.0');
    expect(refusal(g, null)?.code, 'app_update_required');
    expect(refusal(g, '')?.code, 'app_update_required');
    expect(refusal(g, 'abc')?.code, 'app_update_required');
  });

  test('the minimum and newer versions pass; build suffixes are ignored', () {
    final g = AppVersionGate('0.2.0');
    expect(refusal(g, '0.2.0'), isNull);
    expect(refusal(g, '0.2.0+7'), isNull);
    expect(refusal(g, '0.10.0'), isNull, reason: 'numeric, not lexicographic');
    expect(refusal(g, '1.0'), isNull);
    expect(refusal(g, '0.1.9'), isNotNull);
  });

  test('version parsing and comparison', () {
    expect(parseAppVersion('1.2.3+4'), [1, 2, 3]);
    expect(parseAppVersion('1.x'), isNull);
    expect(compareAppVersions([1, 2], [1, 2, 0]), 0);
    expect(compareAppVersions([1, 2, 1], [1, 2]), 1);
    expect(compareAppVersions([0, 9], [0, 10]), -1);
  });
}
