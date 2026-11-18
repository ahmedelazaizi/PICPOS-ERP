import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app_lock.dart';
import 'package:picpos_admin/security/command_pin_window.dart';
import 'package:picpos_admin/security/pin_attempt_guard.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

class _Clock {
  DateTime now = DateTime.utc(2026, 12, 1, 9);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

const _good = '483921';

void main() {
  setUpAll(loadTestFonts);

  late _Clock clock;
  late MemorySecretStore secrets;
  late AdminSession session;

  Future<void> start(WidgetTester tester, {String pin = _good}) async {
    setSurface(tester, kPhone);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    clock = _Clock();
    secrets = MemorySecretStore();
    session = AdminSession(secrets, now: clock.call);
    // PBKDF2 yields on real timers, so it must run outside the fake clock.
    await tester.runAsync(() => session.setLocalPin(pin));
  }

  Future<void> pumpGate(WidgetTester tester) async {
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('ar')),
        title: (_) => 'test',
        home: AppLockGate(
          session: session,
          now: clock.call,
          child: const Center(child: Text('authenticated shell')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// PBKDF2 finishes on real timers, so pumpAndSettle alone can return early:
  /// wait (in real time) until the pressed button is enabled again.
  Future<void> settleBusy(WidgetTester tester, Finder button) async {
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (button.evaluate().isEmpty ||
          tester.widget<FilledButton>(button).onPressed != null) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> tryUnlock(WidgetTester tester, String pin) async {
    await tester.enterText(find.byKey(const Key('admin.appPinUnlock')), pin);
    final button = find.byKey(const Key('admin.appPinUnlockSubmit'));
    await tester.tap(button);
    await settleBusy(tester, button);
  }

  group('app lock uses the shared attempt counter', () {
    testWidgets('wrong PIN shows the attempts left before locking', (
      tester,
    ) async {
      await start(tester);
      await pumpGate(tester);
      await tryUnlock(tester, '000001');
      expect(find.textContaining('رمز قفل التطبيق غير صحيح'), findsOneWidget);
      expect(find.textContaining('4'), findsWidgets);
      expect(find.text('authenticated shell'), findsNothing);
    });

    testWidgets('fifth failure locks; right PIN is refused until it ends', (
      tester,
    ) async {
      await start(tester);
      await pumpGate(tester);
      await secrets.write(PinAttemptGuard.storageKey, '4|0');
      await tryUnlock(tester, '000001'); // fifth failure
      expect(find.textContaining('30'), findsWidgets);
      await tryUnlock(tester, _good);
      expect(find.text('authenticated shell'), findsNothing);
      expect(find.byKey(const Key('admin.appPinUnlock')), findsOneWidget);

      clock.advance(const Duration(seconds: 31));
      await tryUnlock(tester, _good);
      expect(find.text('authenticated shell'), findsOneWidget);
    });

    testWidgets('failures from before a restart still count', (tester) async {
      await start(tester);
      await secrets.write(
        PinAttemptGuard.storageKey,
        '5|${clock.now.add(const Duration(seconds: 30)).millisecondsSinceEpoch}',
      );
      await pumpGate(tester);
      await tryUnlock(tester, _good);
      expect(find.text('authenticated shell'), findsNothing);
    });

    testWidgets('tenth failure wipes the device', (tester) async {
      await start(tester);
      await secrets.write('admin.deviceToken', 'token');
      await pumpGate(tester);
      // Nine failures already recorded (a real run would take minutes of PBKDF2).
      await secrets.write(PinAttemptGuard.storageKey, '9|0');
      await tryUnlock(tester, '000001');
      expect(secrets.values, isEmpty);
      expect(find.text('authenticated shell'), findsNothing);
    });

    testWidgets('backgrounding and locking close the command window', (
      tester,
    ) async {
      await start(tester);
      await pumpGate(tester);
      await tryUnlock(tester, _good);
      session.commandPinWindow.open();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(session.commandPinWindow.isOpen, isFalse);
    });

    testWidgets('unlocking the app does not open the command window', (
      tester,
    ) async {
      await start(tester);
      await pumpGate(tester);
      await tryUnlock(tester, _good);
      expect(find.text('authenticated shell'), findsOneWidget);
      expect(session.commandPinWindow.isOpen, isFalse);
    });
  });

  group('requireCommandPin', () {
    Future<void> pumpHost(
      WidgetTester tester,
      void Function(bool?) onResult,
    ) async {
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          title: (_) => 'test',
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const Key('host.go'),
                onPressed: () async =>
                    onResult(await requireCommandPin(context, session)),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('host.go')));
      await tester.pumpAndSettle();
    }

    Future<void> submit(WidgetTester tester, String pin) async {
      await tester.enterText(find.byKey(const Key('admin.commandPin')), pin);
      final button = find.byKey(const Key('admin.commandPinSubmit'));
      await tester.tap(button);
      await settleBusy(tester, button);
    }

    testWidgets('asks even while the app is open; one entry opens 5 minutes', (
      tester,
    ) async {
      await start(tester);
      final results = <bool?>[];
      await pumpHost(tester, results.add);
      await open(tester);
      expect(find.byKey(const Key('admin.commandPin')), findsOneWidget);
      await submit(tester, _good);
      expect(results, [true]);
      expect(session.commandPinWindow.isOpen, isTrue);

      await open(tester); // inside the window: no dialog
      expect(find.byKey(const Key('admin.commandPin')), findsNothing);
      expect(results, [true, true]);

      clock.advance(kCommandPinWindow + const Duration(milliseconds: 1));
      await open(tester); // window lapsed: asks again
      expect(find.byKey(const Key('admin.commandPin')), findsOneWidget);
      expect(results, [true, true]);
    });

    testWidgets('wrong PIN keeps the dialog and counts; cancel returns false', (
      tester,
    ) async {
      await start(tester);
      final results = <bool?>[];
      await pumpHost(tester, results.add);
      await open(tester);
      await submit(tester, '000001');
      expect(find.byKey(const Key('admin.commandPin')), findsOneWidget);
      expect(await session.pinFailureCount(), 1);
      expect(session.commandPinWindow.isOpen, isFalse);
      await tester.tap(find.byKey(const Key('admin.commandPinCancel')));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('command and lock screens share the failure counter', (
      tester,
    ) async {
      await start(tester);
      await secrets.write(PinAttemptGuard.storageKey, '4|0'); // from the lock screen
      final results = <bool?>[];
      await pumpHost(tester, results.add);
      await open(tester);
      await submit(tester, '000001'); // fifth overall -> locked
      expect(find.textContaining('30'), findsWidgets);
      await submit(tester, _good);
      expect(session.commandPinWindow.isOpen, isFalse);
      expect(results, isEmpty);
    });

    testWidgets('tenth failure wipes and closes the dialog with false', (
      tester,
    ) async {
      await start(tester);
      await secrets.write('admin.deviceToken', 'token');
      final results = <bool?>[];
      await pumpHost(tester, results.add);
      await open(tester);
      await secrets.write(PinAttemptGuard.storageKey, '9|0');
      await submit(tester, '000001');
      expect(secrets.values, isEmpty);
      expect(results, [false]);
      expect(find.byKey(const Key('admin.commandPin')), findsNothing);
    });

    testWidgets('a 4-digit PIN must be changed before commands are allowed', (
      tester,
    ) async {
      await start(tester, pin: '4829');
      final results = <bool?>[];
      await pumpHost(tester, results.add);
      await open(tester);
      await submit(tester, '4829');
      expect(results, isEmpty);
      expect(session.commandPinWindow.isOpen, isFalse);
      expect(find.byKey(const Key('admin.commandPinNew')), findsOneWidget);

      Future<void> change(String a, String b) async {
        await tester.enterText(find.byKey(const Key('admin.commandPinNew')), a);
        await tester.enterText(
          find.byKey(const Key('admin.commandPinNewConfirm')),
          b,
        );
        final button = find.byKey(const Key('admin.commandPinChange'));
        await tester.tap(button);
        await settleBusy(tester, button);
      }

      await change('123456', '123456'); // trivial
      expect(find.byKey(const Key('admin.commandPinNew')), findsOneWidget);
      await change('829164', '829165'); // mismatch
      expect(find.byKey(const Key('admin.commandPinNew')), findsOneWidget);
      expect(results, isEmpty);
      await change('829164', '829164');
      expect(results, [true]);
      expect(session.commandPinWindow.isOpen, isTrue);
      expect(await tester.runAsync(() => session.verifyLocalPin('829164')), isTrue);
      expect(await tester.runAsync(() => session.verifyLocalPin('4829')), isFalse);
    });
  });
}
