// «الاعتماد من الهاتف» made simple (plan D27, D29, D30): one PIN rule at
// creation, no second password right after signing in, no raw category key.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/app_lock.dart';
import 'package:picpos_admin/l10n/command_strings.dart';
import 'package:picpos_admin/l10n/strings.dart';
import 'package:picpos_admin/screens/approvals_page.dart';
import 'package:picpos_admin/security/command_pin.dart';
import 'package:picpos_admin/security/command_pin_window.dart';
import 'package:picpos_admin/security/pin_policy.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _loginAnswer =
    '{"sessionToken":"session-secret","expiresAt":"2027-02-01T20:00:00.000Z",'
    '"user":{"globalId":"u1","username":"owner","permissions":["sales_return_approve"]},'
    '"serverTime":null}';

class _Clock {
  DateTime now = DateTime.utc(2026, 12, 15, 9);
  DateTime call() => now;
}

Future<void> _waitUntilGone(WidgetTester tester, Finder button) async {
  for (var i = 0; i < 300; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    if (button.evaluate().isEmpty ||
        tester.widget<FilledButton>(button).onPressed != null) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);

  group('D27 — one PIN rule (pure)', () {
    test('assessPinDraft follows the typed shape', () {
      expect(assessPinDraft(''), PinDraft.empty);
      expect(assessPinDraft('48'), PinDraft.tooShort);
      expect(assessPinDraft('4829'), PinDraft.tooShort);
      expect(assessPinDraft('48a921'), PinDraft.notDigits);
      expect(assessPinDraft('4839210'), PinDraft.notDigits);
      for (final weak in ['000000', '111111', '123456', '654321', '121212']) {
        expect(assessPinDraft(weak), PinDraft.trivial, reason: weak);
      }
      expect(assessPinDraft('483921'), PinDraft.ok);
    });

    test('creating a PIN refuses every weak value and stores nothing', () async {
      for (final weak in [
        '000000',
        '123456',
        '654321',
        '121212',
        '1234',
        '4829',
        '48392',
      ]) {
        final secrets = MemorySecretStore();
        final session = AdminSession(secrets);
        await expectLater(
          session.setLocalPin(weak),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              'weak_command_pin',
            ),
          ),
          reason: weak,
        );
        expect(secrets.values[AdminSession.localPinKey], isNull, reason: weak);
        expect(session.localPinConfigured, isFalse, reason: weak);
      }
      await expectLater(
        AdminSession(MemorySecretStore()).setLocalPin('48x921'),
        throwsA(isA<FormatException>()),
      );
    });

    test('a strong PIN is accepted and already counts as command-grade', () async {
      final session = AdminSession(MemorySecretStore());
      await session.setLocalPin('483921');
      expect(session.localPinConfigured, isTrue);
      expect(await session.localPinMeetsCommandPolicy(), isTrue);
    });
  });

  group('D29 — the recent sign-in covers the PIN change', () {
    late _Clock clock;
    late AdminSession session;
    late List<String> calls;

    Future<void> setUpPhone({required bool signedIn}) async {
      clock = _Clock();
      calls = [];
      final transport = FakeTransport(
        TransportKind.cloud,
        handler: (request) {
          calls.add('${request.method} ${request.path}');
          switch (request.path) {
            case '/manage/pair':
              return ApiResponse(
                200,
                jsonEncode({
                  'deviceToken': 'device-secret',
                  'deviceId': (request.body as Map)['deviceId'],
                  'desktopSigningKey':
                      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
                  'company': {'name': 'Shop', 'currency': 'JOD', 'decimals': 3},
                }),
              );
            case '/manage/login':
              return (request.body as Map)['password'] == 'office-pw-8'
                  ? const ApiResponse(200, _loginAnswer)
                  : const ApiResponse(401, '{"error":"invalid_credentials"}');
            case '/manage/snapshots':
              return const ApiResponse(200, '{"items":[]}');
          }
          return const ApiResponse(404, '{"error":"not_found"}');
        },
      );
      session = AdminSession(
        MemorySecretStore(),
        now: clock.call,
        clientFactory: (url, credentials) => CloudManageClient(
          transport: transport,
          headers: const ApiHeaderBuilder(appVersion: 'test'),
          credentials: credentials,
        ),
      );
      await session.pair(
        PairingOffer.manual(url: 'https://cloud.example', code: 'ABCDEFGH'),
        confirmKey: (_) async => true,
      );
      await session.setLegacyLocalPin('4829'); // a phone from an older version
      if (signedIn) await session.login('owner', 'office-pw-8');
    }

    int loginCount() => calls.where((c) => c == 'POST /manage/login').length;

    test('window constant is 10 minutes', () {
      expect(kRecentLoginWindow, const Duration(minutes: 10));
    });

    test('right after signing in, no password is needed or sent', () async {
      await setUpPhone(signedIn: true);
      expect(loginCount(), 1);
      await session.upgradeCommandPin(newPin: '829164');
      expect(loginCount(), 1, reason: 'no second /manage/login');
      expect(await session.localPinMeetsCommandPolicy(), isTrue);
      expect(await session.verifyLocalPin('829164'), isTrue);
    });

    test('still inside the window at 9 minutes, closed after 10', () async {
      await setUpPhone(signedIn: true);
      clock.now = clock.now.add(const Duration(minutes: 9, seconds: 59));
      expect(session.recentLogin.isOpen, isTrue);
      clock.now = clock.now.add(const Duration(seconds: 2));
      expect(session.recentLogin.isOpen, isFalse);
      await expectLater(
        session.upgradeCommandPin(newPin: '829164'),
        throwsA(isA<StateError>()),
      );
      expect(await session.verifyLocalPin('4829'), isTrue, reason: 'unchanged');
      expect(await session.localPinMeetsCommandPolicy(), isFalse);
    });

    test('without any sign-in the password is required', () async {
      await setUpPhone(signedIn: false);
      await expectLater(
        session.upgradeCommandPin(newPin: '829164'),
        throwsA(isA<StateError>()),
      );
      expect(await session.localPinMeetsCommandPolicy(), isFalse);
    });

    test('after the window the password still works and reopens it', () async {
      await setUpPhone(signedIn: true);
      clock.now = clock.now.add(const Duration(minutes: 11));
      await expectLater(
        session.upgradeCommandPin(cloudPassword: 'wrong', newPin: '829164'),
        throwsA(isA<ApiError>()),
      );
      expect(await session.localPinMeetsCommandPolicy(), isFalse);
      await session.upgradeCommandPin(
        cloudPassword: 'office-pw-8',
        newPin: '829164',
      );
      expect(session.recentLogin.isOpen, isTrue);
      expect(await session.localPinMeetsCommandPolicy(), isTrue);
    });

    test('sign-out, session loss and wipe close the window', () async {
      await setUpPhone(signedIn: true);
      await session.clearSession();
      expect(session.recentLogin.isOpen, isFalse);
      await session.login('owner', 'office-pw-8');
      expect(session.recentLogin.isOpen, isTrue);
      await session.logout();
      expect(session.recentLogin.isOpen, isFalse);
      await session.login('owner', 'office-pw-8');
      await session.wipe();
      expect(session.recentLogin.isOpen, isFalse);
    });

    test('a failed sign-in never opens the window', () async {
      await setUpPhone(signedIn: false);
      await expectLater(
        session.login('owner', 'not-the-password'),
        throwsA(isA<ApiError>()),
      );
      expect(session.recentLogin.isOpen, isFalse);
    });

    test('refusal reasons stay distinct, never all «wrong password»', () {
      ApiError e(int status, String code) =>
          ApiError.fromResponse(status, jsonEncode({'error': code}));
      expect(changeFailureKey(e(401, 'invalid_credentials')), 'invalid_credentials');
      expect(changeFailureKey(e(429, 'user_locked')), 'user_locked');
      expect(changeFailureKey(e(429, 'too_many_attempts')), 'too_many_attempts');
      expect(changeFailureKey(e(403, 'mobile_access_denied')), 'mobile_access_denied');
      expect(changeFailureKey(e(401, 'invalid_session')), 'sessionExpired');
      expect(changeFailureKey(e(503, 'down')), 'approvalNetworkError');
    });
  });

  group('D27 — the setup screen', () {
    late AdminSession session;

    Future<void> pumpSetup(WidgetTester tester) async {
      setSurface(tester, kPhone);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      session = AdminSession(MemorySecretStore());
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          title: (_) => 'test',
          home: AppLockGate(
            session: session,
            child: const Center(child: Text('inside')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester, String pin) async {
      await tester.enterText(find.byKey(const Key('admin.appPinSetup')), pin);
      await tester.enterText(find.byKey(const Key('admin.appPinConfirm')), pin);
      final button = find.byKey(const Key('admin.appPinSave'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await _waitUntilGone(tester, button);
    }

    testWidgets('the rule is shown before typing and the hint is live', (
      tester,
    ) async {
      await pumpSetup(tester);
      final rule = tester.widget<Text>(find.byKey(const Key('admin.appPinRule')));
      expect(rule.data, contains('6 أرقام'));
      expect(find.byKey(const Key('admin.appPinHint.empty')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('admin.appPinSetup')), '48');
      await tester.pump();
      expect(find.byKey(const Key('admin.appPinHint.tooShort')), findsOneWidget);
      expect(find.textContaining('2 من 6'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('admin.appPinSetup')), '123456');
      await tester.pump();
      expect(find.byKey(const Key('admin.appPinHint.trivial')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('admin.appPinSetup')), '483921');
      await tester.pump();
      expect(find.byKey(const Key('admin.appPinHint.ok')), findsOneWidget);
    });

    testWidgets('123456 and 000000 are refused and nothing is stored', (
      tester,
    ) async {
      await pumpSetup(tester);
      for (final weak in ['123456', '000000', '654321', '4829']) {
        await save(tester, weak);
        expect(find.text('inside'), findsNothing, reason: weak);
        expect(
          find.text('الرمز يجب أن يكون 6 أرقام، غير مكرر وغير متسلسل'),
          findsOneWidget,
          reason: weak,
        );
        expect(session.localPinConfigured, isFalse, reason: weak);
      }
    });

    testWidgets('a strong PIN opens the app', (tester) async {
      await pumpSetup(tester);
      await save(tester, '483921');
      expect(find.text('inside'), findsOneWidget);
      expect(await tester.runAsync(session.localPinMeetsCommandPolicy), isTrue);
    });

    testWidgets('a weak PIN from an older version gets one gentle notice', (
      tester,
    ) async {
      setSurface(tester, kPhone);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      session = AdminSession(MemorySecretStore());
      await tester.runAsync(() => session.setLegacyLocalPin('4829'));
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          title: (_) => 'test',
          home: Scaffold(
            body: AppLockGate(
              session: session,
              child: const Center(child: Text('inside')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('admin.appPinUnlock')), '4829');
      final submit = find.byKey(const Key('admin.appPinUnlockSubmit'));
      await tester.tap(submit);
      await _waitUntilGone(tester, submit);
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.text('inside'), findsOneWidget, reason: 'never blocked');
      expect(find.byKey(const Key('admin.weakPinNotice')), findsOneWidget);
      expect(
        await tester.runAsync(() => session.verifyLocalPin('4829')),
        isTrue,
        reason: 'data kept, PIN untouched',
      );
    });
  });

  group('D30 — approval categories read in Arabic', () {
    test('every approvals kind has an Arabic and an English label', () {
      for (final kind in SnapshotKinds.approvals) {
        final key = approvalKindKey(kind);
        expect(key, isNot('kind_other'), reason: kind);
        final (ar, en) = commandStrings[key]!;
        expect(ar, isNotEmpty);
        expect(en, isNotEmpty);
        expect(ar, isNot(contains('approvals.')), reason: kind);
        expect(RegExp(r'[\u0600-\u06FF]').hasMatch(ar), isTrue, reason: kind);
        expect(en, isNot(contains('approvals.')), reason: kind);
      }
      expect(approvalKindKey('approvals.unknown_new'), 'kind_other');
    });
  });

  group('D28 — live checklist instead of the fixed message', () {
    testWidgets(
      'each missing condition has its line and the page turns «مفعَّل» by itself',
      (tester) async {
        setSurface(tester, kPhone);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final desktop = await PayloadSigner.fromSeed(
          List<int>.generate(32, (i) => 70 + i),
        );
        final desktopKey = await desktop.publicKeyBase64();
        var snapshots = <Map<String, Object?>>[];
        String? devicePublicKey;
        var snapshotReads = 0;
        final transport = FakeTransport(
          TransportKind.cloud,
          handler: (request) {
            switch ('${request.method} ${request.path}') {
              case 'POST /manage/pair':
                devicePublicKey = (request.body as Map)['devicePublicKey'] as String?;
                return ApiResponse(
                  200,
                  jsonEncode({
                    'deviceToken': 'device-secret',
                    'deviceId': (request.body as Map)['deviceId'],
                    'desktopSigningKey': desktopKey,
                    'company': {'name': 'Shop', 'currency': 'JOD', 'decimals': 3},
                  }),
                );
              case 'POST /manage/login':
                return const ApiResponse(200, _loginAnswer);
              case 'GET /manage/snapshots':
                snapshotReads++;
                return ApiResponse(200, jsonEncode({'items': snapshots}));
            }
            return const ApiResponse(404, '{"error":"not_found"}');
          },
        );
        final session = AdminSession(
          MemorySecretStore(),
          clientFactory: (url, credentials) => CloudManageClient(
            transport: transport,
            headers: const ApiHeaderBuilder(appVersion: 'test'),
            credentials: credentials,
          ),
        );
        await tester.runAsync(() async {
          await session.pair(
            PairingOffer(
              cloudUrl: Uri.parse('https://cloud.example'),
              code: 'ABCDEFGH',
              desktopSigningKey: desktopKey,
            ),
          );
          await session.setLocalPin('483921');
        });
        final approvals = await buildSignedSnapshot(
          desktop,
          kind: SnapshotKinds.approvalsSalesReturns,
          scope: 'all',
          asOf: DateTime.now().toUtc(),
          data: {
            'items': [
              {
                'draftId': 'sr1',
                'ref': 'SR-1',
                'summary': 'Return of one item',
                'status': 'draft',
              },
            ],
          },
        );
        snapshots = [approvals];
        await tester.runAsync(() => session.login('owner', 'office-pw-8'));

        await tester.pumpWidget(
          PicPosMaterialApp(
            settings: PicPosAppSettings(locale: const Locale('ar')),
            title: (_) => 'test',
            home: Scaffold(body: ApprovalsPage(session: session)),
          ),
        );
        await tester.pumpAndSettle();

        // Not verified yet: the fingerprint line is open, the PIN line is done.
        expect(find.byKey(const Key('approval.step.verify.todo')), findsOneWidget);
        expect(find.byKey(const Key('approval.step.pin.done')), findsOneWidget);
        expect(find.textContaining('وثّق بصمة هذا الجهاز'), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsNothing);
        expect(find.byKey(const Key('approval.ready')), findsNothing);

        // The office computer verifies the phone and syncs.
        final fingerprint = await signingKeyFingerprint(devicePublicKey!);
        snapshots = [
          approvals,
          await buildSignedSnapshot(
            desktop,
            kind: SnapshotKinds.adminDevices,
            scope: 'all',
            asOf: DateTime.now().toUtc(),
            data: {
              'devices': [
                AdminDeviceEntry(
                  deviceId: session.client!.credentials.deviceId!,
                  fingerprint: fingerprint,
                  verifiedAt: 1,
                ).toJson(),
              ],
              'capabilities': [AdminCapabilities.commandsV2],
            },
          ),
        ];
        final readsBefore = snapshotReads;
        // No reopening: only time passes.
        await tester.pump(kReadinessPoll + const Duration(seconds: 1));
        for (var i = 0; i < 100; i++) {
          if (find.byKey(const Key('approval.ready')).evaluate().isNotEmpty) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        expect(snapshotReads, greaterThan(readsBefore));
        expect(find.byKey(const Key('approval.notReady')), findsNothing);
        expect(find.byKey(const Key('approval.ready')), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsWidgets);
      },
    );
  });

  group('End to end — a new phone from zero to an approval', () {
    testWidgets(
      'one sign-in, one strong PIN, approve: no change-PIN screen, no second password',
      (tester) async {
        setSurface(tester, kPhone);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final desktop = await PayloadSigner.fromSeed(
          List<int>.generate(32, (i) => 50 + i),
        );
        final desktopKey = await desktop.publicKeyBase64();
        List<Map<String, Object?>> snapshots = [];
        String? devicePublicKey;
        final transport = FakeTransport(
          TransportKind.cloud,
          handler: (request) {
            switch ('${request.method} ${request.path}') {
              case 'POST /manage/pair':
                devicePublicKey = (request.body as Map)['devicePublicKey'] as String?;
                return ApiResponse(
                  200,
                  jsonEncode({
                    'deviceToken': 'device-secret',
                    'deviceId': (request.body as Map)['deviceId'],
                    'desktopSigningKey': desktopKey,
                    'company': {'name': 'Shop', 'currency': 'JOD', 'decimals': 3},
                  }),
                );
              case 'POST /manage/login':
                return const ApiResponse(200, _loginAnswer);
              case 'GET /manage/snapshots':
                return ApiResponse(200, jsonEncode({'items': snapshots}));
              case 'POST /manage/commands':
                return const ApiResponse(
                  200,
                  '{"status":"done","result":{"ok":true}}',
                );
            }
            return const ApiResponse(404, '{"error":"not_found"}');
          },
        );
        final secrets = MemorySecretStore();
        final session = AdminSession(
          secrets,
          clientFactory: (url, credentials) => CloudManageClient(
            transport: transport,
            headers: const ApiHeaderBuilder(appVersion: 'test'),
            credentials: credentials,
          ),
        );
        await tester.pumpWidget(
          PicPosAdminApp(settings: PicPosAppSettings(), session: session),
        );
        await tester.enterText(
          find.byKey(const Key('admin.offer')),
          jsonEncode(
            PairingOffer(
              cloudUrl: Uri.parse('https://cloud.example'),
              code: 'ABCDEFGH',
              desktopSigningKey: desktopKey,
            ).toQrJson(),
          ),
        );
        await tester.ensureVisible(find.byKey(const Key('admin.pair')));
        await tester.tap(find.byKey(const Key('admin.pair')));
        await tester.pumpAndSettle();

        // The office computer has verified this phone (signed list) and holds
        // one sales return waiting.
        final fingerprint = await signingKeyFingerprint(devicePublicKey!);
        snapshots = [
          await buildSignedSnapshot(
            desktop,
            kind: SnapshotKinds.adminDevices,
            scope: 'all',
            asOf: DateTime.now().toUtc(),
            data: {
              'devices': [
                AdminDeviceEntry(
                  deviceId: session.client!.credentials.deviceId!,
                  fingerprint: fingerprint,
                  verifiedAt: 1,
                ).toJson(),
              ],
              'capabilities': [AdminCapabilities.commandsV2],
            },
          ),
          await buildSignedSnapshot(
            desktop,
            kind: SnapshotKinds.approvalsSalesReturns,
            scope: 'all',
            asOf: DateTime.now().toUtc(),
            data: {
              'items': [
                {
                  'draftId': 'sr1',
                  'ref': 'SR-1',
                  'summary': 'Return of one item',
                  'status': 'draft',
                },
              ],
            },
          ),
        ];

        // 1) The mobile password, once.
        await tester.enterText(find.byKey(const Key('admin.username')), 'owner');
        await tester.enterText(find.byKey(const Key('admin.password')), 'office-pw-8');
        await tester.tap(find.byKey(const Key('admin.login')));
        await tester.pumpAndSettle();

        // 2) The PIN, once, under the visible rule: weak ones are refused.
        expect(find.byKey(const Key('admin.appPinRule')), findsOneWidget);
        for (final weak in ['123456', '000000']) {
          await tester.enterText(find.byKey(const Key('admin.appPinSetup')), weak);
          await tester.enterText(find.byKey(const Key('admin.appPinConfirm')), weak);
          final save = find.byKey(const Key('admin.appPinSave'));
          await tester.ensureVisible(save);
          await tester.tap(save);
          await _waitUntilGone(tester, save);
          expect(find.byKey(const Key('admin.appPinSetup')), findsOneWidget);
        }
        await tester.enterText(find.byKey(const Key('admin.appPinSetup')), '483921');
        await tester.enterText(find.byKey(const Key('admin.appPinConfirm')), '483921');
        final save = find.byKey(const Key('admin.appPinSave'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await _waitUntilGone(tester, save);
        expect(find.byKey(const Key('admin.appPinSetup')), findsNothing);

        // 3) Approve the return.
        await tester.tap(find.text('الموافقات').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('approvals.'), findsNothing);
        expect(find.textContaining('مرتجع مبيعات · SR-1'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.check_circle_outline).first);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('admin.commandPin')), '483921');
        final confirm = find.byKey(const Key('admin.commandPinSubmit'));
        await tester.tap(confirm);
        await _waitUntilGone(tester, confirm);

        expect(find.byKey(const Key('admin.commandPinNew')), findsNothing);
        expect(find.byKey(const Key('admin.commandPinPassword')), findsNothing);
        expect(find.text('غيّر رمز القفل'), findsNothing);
        expect(
          transport.requests.where((r) => r.path == '/manage/login'),
          hasLength(1),
          reason: 'the mobile password was sent exactly once',
        );
        expect(
          transport.requests.where((r) => r.path == '/manage/commands'),
          hasLength(1),
        );
      },
    );
  });

  // Keeps the table honest: the strings these tests assert exist.
  test('the strings used by the setup screen exist in both languages', () {
    for (final key in [
      'appPinRule',
      'pinHintEmpty',
      'pinHintTooShort',
      'pinHintNotDigits',
      'pinHintTrivial',
      'pinHintOk',
      'weakPinNotice',
      'weakPinNoticeAction',
      'commandPinChangeBodyRecent',
      'password_required',
    ]) {
      final entry = S.table.entries[key];
      expect(entry, isNotNull, reason: key);
      expect(entry!.$1, isNotEmpty);
      expect(entry.$2, isNotEmpty);
    }
  });
}
