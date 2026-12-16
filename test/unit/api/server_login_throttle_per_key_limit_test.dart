// CON-H: the optional per-call `maxAttempts` of ServerLoginThrottle. Every
// caller that omits it must behave exactly as before (5 / 15 minutes).
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/services/api/server_login_throttle.dart';

void main() {
  var now = DateTime(2026, 12, 20, 9);
  setUp(() {
    ServerLoginThrottle.reset();
    now = DateTime(2026, 12, 20, 9);
    ServerLoginThrottle.setClockForTesting(() => now);
  });
  tearDown(ServerLoginThrottle.reset);

  test('default limit is unchanged: 5 locks, 4 does not, 15 minutes', () {
    expect(ServerLoginThrottle.maxAttempts, 5);
    expect(ServerLoginThrottle.lockoutDuration, const Duration(minutes: 15));
    for (var i = 0; i < 4; i++) {
      ServerLoginThrottle.recordFailure('u:x');
    }
    expect(ServerLoginThrottle.isLockedOut('u:x'), isFalse);
    ServerLoginThrottle.recordFailure('u:x');
    expect(ServerLoginThrottle.isLockedOut('u:x'), isTrue);
    expect(ServerLoginThrottle.lockoutRemainingSeconds('u:x'), 900);
    now = now.add(ServerLoginThrottle.lockoutDuration);
    expect(ServerLoginThrottle.isLockedOut('u:x'), isFalse);
  });

  test('a custom limit locks at exactly that count, not at 5', () {
    for (var i = 0; i < 19; i++) {
      ServerLoginThrottle.recordFailure('k', maxAttempts: 20);
    }
    expect(ServerLoginThrottle.isLockedOut('k', maxAttempts: 20), isFalse);
    expect(ServerLoginThrottle.lockoutRemainingSeconds('k', maxAttempts: 20), 0);
    expect(ServerLoginThrottle.markLockoutAudited('k', maxAttempts: 20), isFalse);
    ServerLoginThrottle.recordFailure('k', maxAttempts: 20);
    expect(ServerLoginThrottle.isLockedOut('k', maxAttempts: 20), isTrue);
    expect(ServerLoginThrottle.lockoutRemainingSeconds('k', maxAttempts: 20), 900);
    expect(ServerLoginThrottle.markLockoutAudited('k', maxAttempts: 20), isTrue);
    expect(ServerLoginThrottle.markLockoutAudited('k', maxAttempts: 20), isFalse);
    now = now.add(ServerLoginThrottle.lockoutDuration);
    expect(ServerLoginThrottle.isLockedOut('k', maxAttempts: 20), isFalse);
  });

  test('a custom-limit key does not change other keys', () {
    for (var i = 0; i < 20; i++) {
      ServerLoginThrottle.recordFailure('wide', maxAttempts: 20);
    }
    for (var i = 0; i < 5; i++) {
      ServerLoginThrottle.recordFailure('plain');
    }
    expect(ServerLoginThrottle.isLockedOut('plain'), isTrue);
    expect(ServerLoginThrottle.isLockedOut('other'), isFalse);
    ServerLoginThrottle.recordSuccess('plain');
    expect(ServerLoginThrottle.isLockedOut('plain'), isFalse);
    expect(ServerLoginThrottle.isLockedOut('wide', maxAttempts: 20), isTrue);
  });
}
