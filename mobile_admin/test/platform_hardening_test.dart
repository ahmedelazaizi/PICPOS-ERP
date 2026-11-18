// Source-level guards for the Android shell (S2): the platform layer cannot be
// run in a Dart test, so these read the files that carry the protections.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MainActivity sets FLAG_SECURE before the Flutter view is created', () {
    final source = File(
      'android/app/src/main/kotlin/com/picpos/admin/MainActivity.kt',
    ).readAsStringSync();
    expect(source, contains('override fun onCreate'));
    final flag = source.indexOf('FLAG_SECURE');
    expect(flag, isNonNegative);
    expect(source, contains('window.setFlags'));
    expect(
      flag,
      lessThan(source.indexOf('super.onCreate')),
      reason: 'the flag must be set before the content is attached',
    );
  });

  test('the manifest does not declare biometrics that are not implemented', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, isNot(contains('USE_BIOMETRIC')));
    expect(manifest.toLowerCase(), isNot(contains('biometric')));
    // The pubspec must not pull in a biometric plugin either.
    expect(File('pubspec.yaml').readAsStringSync(), isNot(contains('local_auth')));
  });

  test('the login screen no longer offers an authenticator code', () {
    final source = File('lib/screens/onboarding_screen.dart').readAsStringSync();
    expect(source, isNot(contains('totp')));
    expect(File('lib/admin_session.dart').readAsStringSync(), isNot(contains('totp')));
  });
}
