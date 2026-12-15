import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app_lock.dart';
import 'package:picpos_admin/security/command_pin_window.dart';
import 'package:picpos_admin/security/pin_attempt_guard.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';
import 'support_signing.dart';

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

  });

  // Review N1: a thief who guessed a weak lock PIN (1234) must not be able to
  // mint a command PIN from it alone; the cloud password is the extra proof.
  group('weak lock PIN -> command PIN upgrade needs the cloud password', () {
    late ReadyPhone phone;
    var loginCalls = 0;

    Future<void> startWeak(WidgetTester tester) async {
      setSurface(tester, kPhone);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      clock = _Clock();
      loginCalls = 0;
      final transport = FakeTransport(
        TransportKind.cloud,
        handler: (r) {
          if (r.path != '/manage/login') return const ApiResponse(404, '{}');
          loginCalls++;
          final body = r.body as Map;
          if (body['password'] != 'cloud-pw') {
            return const ApiResponse(401, '{"error":"invalid_credentials"}');
          }
          return ApiResponse(
            200,
            jsonEncode({
              'sessionToken': 'fresh',
              'expiresAt': '2027-02-01T20:00:00.000Z',
              'serverTime': clock.now.millisecondsSinceEpoch,
              'user': {
                'globalId': ReadyPhone.userId,
                'username': 'owner',
                'permissions': <String>[],
              },
            }),
          );
        },
      );
      phone = (await tester.runAsync(
        () => ReadyPhone.create(
          transport: transport,
          grants: const [],
          items: const {},
          withPin: false,
          now: clock.call,
        ),
      ))!;
      session = phone.session..username = 'owner';
      secrets = phone.secrets;
      await tester.runAsync(() => session.setLegacyLocalPin('4829'));
    }

    Future<void> openWeak(WidgetTester tester, List<bool?> results) async {
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          title: (_) => 'test',
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const Key('host.go'),
                onPressed: () async =>
                    results.add(await requireCommandPin(context, session)),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('host.go')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('admin.commandPin')), '4829');
      final submit = find.byKey(const Key('admin.commandPinSubmit'));
      await tester.tap(submit);
      await settleBusy(tester, submit);
      expect(find.byKey(const Key('admin.commandPinNew')), findsOneWidget);
    }

    Future<void> change(
      WidgetTester tester,
      String a,
      String b, {
      String? password,
    }) async {
      await tester.enterText(find.byKey(const Key('admin.commandPinNew')), a);
      await tester.enterText(find.byKey(const Key('admin.commandPinNewConfirm')), b);
      if (password != null) {
        await tester.enterText(find.byKey(const Key('admin.commandPinPassword')), password);
      }
      final button = find.byKey(const Key('admin.commandPinChange'));
      await tester.tap(button);
      await settleBusy(tester, button);
    }

    testWidgets('the old lock PIN alone opens nothing and keeps the PIN', (tester) async {
      await startWeak(tester);
      final results = <bool?>[];
      await openWeak(tester, results);
      await change(tester, '829164', '829164'); // no password at all
      expect(results, isEmpty, reason: 'the dialog stays open');
      expect(session.commandPinWindow.isOpen, isFalse);
      expect(await tester.runAsync(session.localPinMeetsCommandPolicy), isFalse);
      expect(await tester.runAsync(() => session.verifyLocalPin('4829')), isTrue);
      expect(loginCalls, 0, reason: 'nothing to verify without a password');
    });

    testWidgets('a wrong cloud password changes nothing', (tester) async {
      await startWeak(tester);
      final results = <bool?>[];
      await openWeak(tester, results);
      await change(tester, '829164', '829164', password: 'guess');
      expect(results, isEmpty);
      expect(session.commandPinWindow.isOpen, isFalse);
      expect(await tester.runAsync(() => session.verifyLocalPin('4829')), isTrue);
      expect(await tester.runAsync(() => session.verifyLocalPin('829164')), isFalse);
      expect(loginCalls, 1);
    });

    testWidgets('weak or mismatched new PINs are refused before any cloud call', (tester) async {
      await startWeak(tester);
      final results = <bool?>[];
      await openWeak(tester, results);
      await change(tester, '123456', '123456', password: 'cloud-pw'); // trivial
      await change(tester, '829164', '829165', password: 'cloud-pw'); // mismatch
      expect(results, isEmpty);
      expect(loginCalls, 0);
    });

    testWidgets('the right cloud password installs the command PIN', (tester) async {
      await startWeak(tester);
      final results = <bool?>[];
      await openWeak(tester, results);
      await change(tester, '829164', '829164', password: 'cloud-pw');
      expect(results, [true]);
      expect(session.commandPinWindow.isOpen, isTrue);
      expect(await tester.runAsync(() => session.verifyLocalPin('829164')), isTrue);
      expect(await tester.runAsync(() => session.verifyLocalPin('4829')), isFalse);
      expect(await tester.runAsync(session.localPinMeetsCommandPolicy), isTrue);
    });
  });
}
