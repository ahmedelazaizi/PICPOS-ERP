import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/security/command_pin_window.dart';
import 'package:picpos_admin/security/pin_attempt_guard.dart';
import 'package:picpos_admin/security/pin_policy.dart';
import 'package:picpos_device/picpos_device.dart';

class _Clock {
  DateTime now = DateTime.utc(2026, 12, 1, 9);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

void main() {
  group('command PIN policy', () {
    test('rejects trivial PINs', () {
      for (final pin in [
        '000000',
        '111111',
        '123456',
        '654321',
        '012345',
        '987654',
        '121212',
        '123123',
        '',
      ]) {
        expect(isTrivialPin(pin), isTrue, reason: pin);
      }
      for (final pin in ['483921', '135790', '102938', '829164']) {
        expect(isTrivialPin(pin), isFalse, reason: pin);
      }
    });

    test('commands need exactly six non-trivial digits', () {
      expect(meetsCommandPinPolicy('483921'), isTrue);
      expect(meetsCommandPinPolicy('4839'), isFalse);
      expect(meetsCommandPinPolicy('48392'), isFalse);
      expect(meetsCommandPinPolicy('4839211'), isFalse);
      expect(meetsCommandPinPolicy('48392a'), isFalse);
      expect(meetsCommandPinPolicy('123456'), isFalse);
    });
  });

  group('lock schedule', () {
    test('5/6/7/8/9 failures lock for 30s/1m/5m/15m/15m, below 5 none', () {
      expect([for (var i = 0; i <= 4; i++) pinLockFor(i)], everyElement(isNull));
      expect(pinLockFor(5), const Duration(seconds: 30));
      expect(pinLockFor(6), const Duration(minutes: 1));
      expect(pinLockFor(7), const Duration(minutes: 5));
      expect(pinLockFor(8), const Duration(minutes: 15));
      expect(pinLockFor(9), const Duration(minutes: 15));
    });

    test('guard counts, locks, survives a restart and resets', () async {
      final clock = _Clock();
      final secrets = MemorySecretStore();
      var guard = PinAttemptGuard(secrets, clock.call);
      for (var i = 1; i <= 4; i++) {
        final r = await guard.begin();
        expect(r.outcome, PinOutcome.wrong);
        expect(r.attemptsBeforeLock, 5 - i);
        expect(await guard.lockRemaining(), isNull);
      }
      final fifth = await guard.begin();
      expect(fifth.lockRemaining, const Duration(seconds: 30));
      expect(fifth.attemptsBeforeWipe, 5);

      // "Restart": a new guard over the same storage keeps the state.
      guard = PinAttemptGuard(secrets, clock.call);
      expect(await guard.failures(), 5);
      expect(await guard.lockRemaining(), const Duration(seconds: 30));
      clock.advance(const Duration(seconds: 31));
      expect(await guard.lockRemaining(), isNull);
      expect(await guard.failures(), 5, reason: 'time does not forgive');

      await guard.reset();
      expect(await guard.failures(), 0);
    });

    test('the tenth failure asks for a wipe', () async {
      final guard = PinAttemptGuard(MemorySecretStore(), _Clock().call);
      PinCheckResult? last;
      for (var i = 1; i <= 10; i++) {
        last = await guard.begin();
      }
      expect(last!.outcome, PinOutcome.wiped);
    });
  });

  group('command PIN window', () {
    test('is open for five minutes after a correct entry, then closes', () {
      final clock = _Clock();
      final window = CommandPinWindow(clock.call);
      expect(window.isOpen, isFalse);
      window.open();
      expect(window.isOpen, isTrue);
      expect(window.pinAt, clock.now);
      clock.advance(kCommandPinWindow);
      expect(window.isOpen, isTrue);
      clock.advance(const Duration(milliseconds: 1));
      expect(window.isOpen, isFalse);
      expect(window.pinAt, isNull);
    });

    test('close() drops it immediately', () {
      final window = CommandPinWindow(_Clock().call)..open();
      window.close();
      expect(window.isOpen, isFalse);
    });
  });

  group('AdminSession.checkPin (shared counter)', () {
    late _Clock clock;
    late MemorySecretStore secrets;
    late AdminSession session;

    setUp(() async {
      clock = _Clock();
      secrets = MemorySecretStore();
      session = AdminSession(secrets, now: clock.call);
      await session.setLocalPin('483921');
    });

    test('correct PIN resets the failures', () async {
      for (var i = 0; i < 3; i++) {
        expect((await session.checkPin('000001')).outcome, PinOutcome.wrong);
      }
      expect((await session.checkPin('483921')).ok, isTrue);
      expect(secrets.values.containsKey(PinAttemptGuard.storageKey), isFalse);
    });

    test('while locked even the right PIN is refused and not counted', () async {
      for (var i = 0; i < 5; i++) {
        await session.checkPin('000001');
      }
      final locked = await session.checkPin('483921');
      expect(locked.outcome, PinOutcome.locked);
      expect(locked.lockRemaining, const Duration(seconds: 30));
      expect(await PinAttemptGuard(secrets, clock.call).failures(), 5);
      clock.advance(const Duration(seconds: 31));
      expect((await session.checkPin('483921')).ok, isTrue);
    });

    test('the counter survives restarting the session object', () async {
      for (var i = 0; i < 5; i++) {
        await session.checkPin('000001');
      }
      final restarted = AdminSession(secrets, now: clock.call);
      expect((await restarted.checkPin('483921')).outcome, PinOutcome.locked);
    });

    test('tenth wrong PIN unpairs and wipes every secret', () async {
      await secrets.write('admin.deviceToken', 'token');
      await secrets.write('admin.signingKey', 'key');
      await secrets.write('admin.sessionToken', 'session');
      PinCheckResult? last;
      for (var i = 0; i < 10; i++) {
        clock.advance(const Duration(hours: 1));
        last = await session.checkPin('000001');
      }
      expect(last!.outcome, PinOutcome.wiped);
      expect(secrets.values, isEmpty);
      expect(session.paired, isFalse);
      expect(session.commandPinWindow.isOpen, isFalse);
    });

    test('a 4-digit PIN works for the lock but not for commands', () async {
      await session.setLegacyLocalPin('4829');
      expect((await session.checkPin('4829')).ok, isTrue);
      expect(await session.localPinMeetsCommandPolicy(), isFalse);
      await session.setLocalPin('483921');
      expect(await session.localPinMeetsCommandPolicy(), isTrue);
    });

    test('a pre-existing 6-digit PIN is recognised on first success', () async {
      await secrets.delete(AdminSession.commandPinOkKey);
      expect(await session.localPinMeetsCommandPolicy(), isFalse);
      await session.checkPin('483921');
      expect(await session.localPinMeetsCommandPolicy(), isTrue);
    });

    test('upgrading to a command PIN rejects weak values, and never without a cloud proof', () async {
      for (final weak in ['123456', '4829']) {
        await expectLater(
          session.upgradeCommandPin(cloudPassword: 'pw', newPin: weak),
          throwsA(isA<FormatException>()),
        );
      }
      // No paired cloud client: a strong PIN alone changes nothing (N1).
      await expectLater(
        session.upgradeCommandPin(cloudPassword: 'pw', newPin: '829164'),
        throwsA(isA<StateError>()),
      );
      expect(await session.verifyLocalPin('483921'), isTrue);
      expect(await session.verifyLocalPin('829164'), isFalse);
    });

    test('window closes on clearSession, logout and wipe', () async {
      for (final end in <Future<void> Function()>[
        session.clearSession,
        session.logout,
        session.wipe,
      ]) {
        session.commandPinWindow.open();
        await end();
        expect(session.commandPinWindow.isOpen, isFalse);
      }
    });
  });
}
