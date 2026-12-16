// «رمز التفعيل» (A3+A4): the phone saves the office's activation code in the
// Keystore at pairing, signs in with it by itself and, when the session ends,
// makes ONE silent attempt after the app lock is open.
//
// The fake cloud answers with the shape of server/lib/src/service/
// admin_service.dart: `pair` -> {deviceToken, deviceId, user{globalId,
// username, displayName}, company, desktopSigningKey}; `login` ->
// {sessionToken, expiresAt, user, serverTime}; failures -> `{error: code}`
// with 401 invalid_credentials, 403 mobile_access_denied, 429 user_locked.
// Assumed (not read from the server): the 429 `retryAfterSeconds` field.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/security/pin_attempt_guard.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _code = 'ABCD2345EFGH6789';
const _pin = '483921';

enum _Login { ok, invalid, denied, network, locked }

class _Cloud {
  _Cloud(this.key);
  final String key;
  final secrets = MemorySecretStore();
  _Login mode = _Login.ok;
  String loginName = 'owner';
  bool snapshotsUnauthorized = false;
  final loginBodies = <Map<Object?, Object?>>[];
  String? credentialAtFirstLogin;
  late final transport = FakeTransport(
    TransportKind.cloud,
    handler: (request) {
      switch ('${request.method} ${request.path}') {
        case 'POST /manage/pair':
          return ApiResponse(
            200,
            jsonEncode({
              'deviceToken': 'device-secret',
              'deviceId': (request.body as Map)['deviceId'],
              'user': {
                'globalId': 'u1',
                'username': 'owner',
                'displayName': 'Owner',
              },
              'company': {'name': 'Shop', 'currency': 'JOD', 'decimals': 3},
              'desktopSigningKey': key,
            }),
          );
        case 'POST /manage/login':
          loginBodies.add(Map.of(request.body as Map));
          credentialAtFirstLogin ??=
              secrets.values[AdminSession.activationSecretKey];
          switch (mode) {
            case _Login.ok:
              return ApiResponse(
                200,
                jsonEncode({
                  'sessionToken': 'session-${loginBodies.length}',
                  'expiresAt': '2027-02-01T20:00:00.000Z',
                  'user': {
                    'globalId': 'u1',
                    'username': loginName,
                    'displayName': 'Owner',
                    'permissions': ['approvals.view'],
                  },
                  'serverTime': DateTime.now().millisecondsSinceEpoch,
                }),
              );
            case _Login.invalid:
              return const ApiResponse(401, '{"error":"invalid_credentials"}');
            case _Login.denied:
              return const ApiResponse(403, '{"error":"mobile_access_denied"}');
            case _Login.locked:
              return const ApiResponse(
                429,
                '{"error":"user_locked","retryAfterSeconds":900}',
              );
            case _Login.network:
              throw ApiError.network('offline');
          }
        case 'GET /manage/snapshots':
          if (snapshotsUnauthorized) {
            return const ApiResponse(401, '{"error":"unauthorized"}');
          }
          return const ApiResponse(200, '{"items":[]}');
        case 'POST /manage/unpair':
          return const ApiResponse(200, '{}');
      }
      return const ApiResponse(404, '{"error":"not_found"}');
    },
  );

  int get logins => loginBodies.length;

  AdminSession session([MemorySecretStore? store]) => AdminSession(
    store ?? secrets,
    clientFactory: (url, credentials) => CloudManageClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: '0.1.0'),
      credentials: credentials,
    ),
  );

  PairingOffer offer({String? act = _code}) => PairingOffer(
    cloudUrl: Uri.parse('https://cloud.example'),
    code: 'ABCDEFGH',
    desktopSigningKey: key,
    act: act,
  );
}

Future<_Cloud> _cloud() async {
  final signer = await PayloadSigner.fromSeed(List<int>.filled(32, 3));
  return _Cloud(await signer.publicKeyBase64());
}

void main() {
  setUpAll(loadTestFonts);

  group('A3: pairing with an activation code', () {
    test('the code is saved BEFORE login, then login runs with the paired '
        'user name and the canonical code', () async {
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer());

      expect(cloud.credentialAtFirstLogin, _code);
      expect(cloud.logins, 1);
      expect(cloud.loginBodies.single['username'], 'owner');
      expect(cloud.loginBodies.single['password'], _code);
      expect(session.loggedIn, isTrue);
      expect(session.recentLogin.isOpen, isFalse);
      expect(cloud.secrets.values[AdminSession.activationSecretKey], _code);
    });

    test('killed between pairing and sign-in: the code survives and the '
        'sign-in is retried by a new session', () async {
      final cloud = await _cloud()..mode = _Login.network;
      await cloud.session().pair(cloud.offer());
      expect(cloud.secrets.values[AdminSession.activationSecretKey], _code);
      expect(cloud.logins, 1);

      cloud.mode = _Login.ok;
      final restarted = cloud.session(); // the app was killed: new session
      await restarted.restore();
      expect(restarted.paired, isTrue);
      expect(restarted.loggedIn, isFalse);
      expect(restarted.hasActivationCredential, isTrue);
      expect(await restarted.silentRelogin(), SilentSignInResult.signedIn);
      expect(cloud.logins, 2);
      expect(cloud.loginBodies.last['username'], 'owner');
      expect(cloud.loginBodies.last['password'], _code);
      expect(restarted.loggedIn, isTrue);
    });

    test('a QR without `act` keeps the old path: no credential, no automatic '
        'sign-in, and a typed password is never saved', () async {
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer(act: null));
      expect(cloud.logins, 0);
      expect(session.hasActivationCredential, isFalse);
      expect(session.loggedIn, isFalse);
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);

      await session.login('owner', 'MyOfficePass99');
      expect(cloud.loginBodies.single['password'], 'MyOfficePass99');
      expect(session.loggedIn, isTrue);
      expect(session.hasActivationCredential, isFalse);
      for (final value in cloud.secrets.values.values) {
        expect(value.contains('MyOfficePass99'), isFalse);
      }
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
    });

    test('pairing without a code drops a code left by an unfinished pairing',
        () async {
      final cloud = await _cloud();
      await cloud.secrets.write(AdminSession.activationSecretKey, _code);
      final session = cloud.session();
      await session.pair(cloud.offer(act: null));
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
      expect(session.hasActivationCredential, isFalse);
    });

    test('a malformed code is refused before anything is sent and the '
        'message never carries it', () async {
      final cloud = await _cloud();
      final session = cloud.session();
      await expectLater(
        session.pair(cloud.offer(act: 'ABCD-0O1I-EFGH-6789')),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'invalid_activation_code',
          ),
        ),
      );
      expect(cloud.transport.requests, isEmpty);
      expect(cloud.secrets.values, isEmpty);
    });

    test('wipe deletes the saved code', () async {
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer());
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isTrue);
      await session.wipe();
      expect(cloud.secrets.values, isEmpty);
      expect(session.hasActivationCredential, isFalse);
    });

    test('unpairing from the phone deletes the saved code', () async {
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer());
      await session.unpairAndWipe();
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
    });

    test('the tenth wrong lock PIN wipes the saved code too', () async {
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer());
      await session.setLocalPin(_pin);
      // Nine counted wrong tries already happened; the tenth wipes.
      await cloud.secrets.write(PinAttemptGuard.storageKey, '9|0');
      await session.checkPin('000000');
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
      expect(session.paired, isFalse);
    });

    test('the code is written to no store but the secret store and to no log',
        () async {
      final logs = <String>[];
      final previous = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add('$message');
      addTearDown(() => debugPrint = previous);
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer());
      await session.setLocalPin(_pin);
      expect(
        [
          for (final e in cloud.secrets.values.entries)
            if (e.value.contains(_code)) e.key,
        ],
        [AdminSession.activationSecretKey],
      );
      cloud.mode = _Login.invalid;
      await session.clearSession();
      await session.silentRelogin();
      expect(
        cloud.secrets.values.values.where((v) => v.contains(_code)),
        isEmpty,
      );
      expect(logs.where((l) => l.contains(_code)), isEmpty);
      expect(session.toString().contains(_code), isFalse);
    });
  });

  group('A4: one silent sign-in when the session ends', () {
    Future<(_Cloud, AdminSession)> signedIn() async {
      final cloud = await _cloud();
      final session = cloud.session();
      await session.pair(cloud.offer());
      cloud.loginBodies.clear();
      return (cloud, session);
    }

    test('an expired session -> exactly ONE silent attempt, even when asked '
        'again and again', () async {
      final (cloud, session) = await signedIn();
      cloud.snapshotsUnauthorized = true;
      await expectLater(session.refresh(), throwsA(isA<ApiError>()));
      expect(session.loggedIn, isFalse);
      cloud.mode = _Login.network;

      expect(await session.silentRelogin(), SilentSignInResult.deferred);
      await session.silentRelogin();
      await Future.wait([session.silentRelogin(), session.silentRelogin()]);
      expect(cloud.logins, 1);
      // Nothing was deleted and nothing consumed by the failure.
      expect(session.hasActivationCredential, isTrue);
      expect(cloud.secrets.values[AdminSession.activationSecretKey], _code);

      // The next app open gets its own single attempt.
      cloud.mode = _Login.ok;
      await session.restore();
      expect(await session.silentRelogin(), SilentSignInResult.signedIn);
      expect(cloud.logins, 2);
    });

    test('invalid_credentials -> the code is deleted, a message replaces the '
        'form and nothing is retried', () async {
      final (cloud, session) = await signedIn();
      await session.clearSession();
      cloud.mode = _Login.invalid;

      expect(await session.silentRelogin(), SilentSignInResult.ended);
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
      expect(session.hasActivationCredential, isFalse);
      expect(session.activationEnded, isTrue);
      await session.silentRelogin();
      await session.silentRelogin(userInitiated: true);
      expect(cloud.logins, 1);
    });

    test('mobile_access_denied is final as well', () async {
      final (cloud, session) = await signedIn();
      await session.clearSession();
      cloud.mode = _Login.denied;
      expect(await session.silentRelogin(), SilentSignInResult.ended);
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
      expect(cloud.logins, 1);
    });

    test('a network failure or a server lock keeps the code', () async {
      final (cloud, session) = await signedIn();
      await session.clearSession();
      cloud.mode = _Login.network;
      expect(await session.silentRelogin(), SilentSignInResult.deferred);
      expect(cloud.secrets.values[AdminSession.activationSecretKey], _code);
      cloud.mode = _Login.locked;
      expect(
        await session.silentRelogin(userInitiated: true),
        SilentSignInResult.deferred,
      );
      expect(cloud.secrets.values[AdminSession.activationSecretKey], _code);
      expect(session.activationEnded, isFalse);
    });

    test('a successful silent sign-in updates the saved user name', () async {
      final (cloud, session) = await signedIn();
      await session.clearSession();
      cloud.loginName = 'owner.renamed';
      expect(await session.silentRelogin(), SilentSignInResult.signedIn);
      expect(cloud.secrets.values['admin.username'], 'owner.renamed');
      expect(session.username, 'owner.renamed');
      expect(session.loggedIn, isTrue);
    });

    test('signing out does not sign straight back in; asking does', () async {
      final (cloud, session) = await signedIn();
      await session.logout();
      expect(await session.silentRelogin(), SilentSignInResult.deferred);
      expect(cloud.logins, 0);
      expect(
        await session.silentRelogin(userInitiated: true),
        SilentSignInResult.signedIn,
      );
      expect(cloud.logins, 1);
    });

    test('N1: the saved code never upgrades a weak lock PIN', () async {
      final (cloud, session) = await signedIn();
      await session.setLegacyLocalPin('1234');
      await session.clearSession();
      expect(await session.silentRelogin(), SilentSignInResult.signedIn);
      expect(session.recentLogin.isOpen, isFalse);
      final before = cloud.logins;
      await expectLater(
        session.upgradeCommandPin(newPin: _pin),
        throwsA(
          isA<StateError>().having((e) => e.message, 'm', 'password_required'),
        ),
      );
      expect(cloud.logins, before); // the code was not even tried
      expect(await session.verifyLocalPin('1234'), isTrue);
      expect(await session.localPinMeetsCommandPolicy(), isFalse);
    });
  });

  group('screens', () {
    testWidgets('QR with `act`: no name/password form, the lock PIN is asked '
        'next', (tester) async {
      setSurface(tester, kPhone);
      final cloud = await _cloud();
      final session = cloud.session();
      await tester.pumpWidget(
        PicPosAdminApp(settings: PicPosAppSettings(), session: session),
      );
      await tester.enterText(
        find.byKey(const Key('admin.offer')),
        jsonEncode(cloud.offer().toQrJson()),
      );
      await tester.ensureVisible(find.byKey(const Key('admin.pair')));
      await tester.tap(find.byKey(const Key('admin.pair')));
      await tester.pumpAndSettle();

      expect(cloud.loginBodies.single['password'], _code);
      expect(find.byKey(const Key('admin.username')), findsNothing);
      expect(find.byKey(const Key('admin.password')), findsNothing);
      expect(find.byKey(const Key('admin.appPinSetup')), findsOneWidget);
    });

    testWidgets('manual «رمز التفعيل» with Arabic digits, lower case and '
        'separators becomes canonical', (tester) async {
      setSurface(tester, kPhone);
      final cloud = await _cloud();
      final session = cloud.session();
      await tester.pumpWidget(
        PicPosAdminApp(settings: PicPosAppSettings(), session: session),
      );
      await tester.enterText(
        find.byKey(const Key('admin.url')),
        'https://cloud.example',
      );
      await tester.enterText(find.byKey(const Key('admin.code')), 'ABCDEFGH');
      await tester.ensureVisible(find.byKey(const Key('admin.activationCode')));
      await tester.enterText(
        find.byKey(const Key('admin.activationCode')),
        'abcd-٢٣٤٥ efgh ٦٧٨٩',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('admin.activationCode')))
            .controller!
            .text,
        'ABCD-2345-EFGH-6789',
      );
      await tester.ensureVisible(find.byKey(const Key('admin.pair')));
      await tester.tap(find.byKey(const Key('admin.pair')));
      await tester.pump(const Duration(milliseconds: 500)); // busy bar animates
      await tester.tap(find.byKey(const Key('admin.keyAccept')));
      await tester.pumpAndSettle();

      expect(cloud.secrets.values[AdminSession.activationSecretKey], _code);
      expect(cloud.loginBodies.single['password'], _code);
      expect(find.byKey(const Key('admin.password')), findsNothing);
      expect(find.byKey(const Key('admin.appPinSetup')), findsOneWidget);
    });

    testWidgets('a wrong typed code is refused and never fixed for the user',
        (tester) async {
      setSurface(tester, kPhone);
      final cloud = await _cloud();
      final session = cloud.session();
      await tester.pumpWidget(
        PicPosAdminApp(settings: PicPosAppSettings(), session: session),
      );
      await tester.enterText(
        find.byKey(const Key('admin.url')),
        'https://cloud.example',
      );
      await tester.enterText(find.byKey(const Key('admin.code')), 'ABCDEFGH');
      await tester.ensureVisible(find.byKey(const Key('admin.activationCode')));
      await tester.enterText(
        find.byKey(const Key('admin.activationCode')),
        'ABCD-0123-EFGH-6789',
      );
      await tester.ensureVisible(find.byKey(const Key('admin.pair')));
      await tester.tap(find.byKey(const Key('admin.pair')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin.error')), findsOneWidget);
      expect(cloud.transport.requests, isEmpty);
      expect(cloud.secrets.values, isEmpty);
    });

    testWidgets('a QR without `act` still shows the name and password form',
        (tester) async {
      setSurface(tester, kPhone);
      final cloud = await _cloud();
      final session = cloud.session();
      await tester.pumpWidget(
        PicPosAdminApp(settings: PicPosAppSettings(), session: session),
      );
      await tester.enterText(
        find.byKey(const Key('admin.offer')),
        jsonEncode(cloud.offer(act: null).toQrJson()),
      );
      await tester.ensureVisible(find.byKey(const Key('admin.pair')));
      await tester.tap(find.byKey(const Key('admin.pair')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin.username')), findsOneWidget);
      expect(find.byKey(const Key('admin.password')), findsOneWidget);
      expect(cloud.logins, 0);
    });

    testWidgets('after a restart the silent sign-in waits for the lock PIN '
        '(never before it)', (tester) async {
      setSurface(tester, kPhone);
      final cloud = await _cloud()..mode = _Login.network;
      final first = cloud.session();
      await tester.runAsync(() async {
        await first.pair(cloud.offer());
        await first.setLocalPin(_pin);
      });
      final loginsBeforeRestart = cloud.logins;
      cloud.mode = _Login.ok;

      final restarted = cloud.session();
      await tester.pumpWidget(
        PicPosAdminApp(settings: PicPosAppSettings(), session: restarted),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin.appPinUnlock')), findsOneWidget);
      expect(cloud.logins, loginsBeforeRestart);
      expect(find.byKey(const Key('admin.username')), findsNothing);

      await tester.enterText(find.byKey(const Key('admin.appPinUnlock')), _pin);
      await tester.tap(find.byKey(const Key('admin.appPinUnlockSubmit')));
      await tester.pumpAndSettle();
      expect(cloud.logins, loginsBeforeRestart + 1);
      expect(restarted.loggedIn, isTrue);
      expect(find.byKey(const Key('admin.appPinUnlock')), findsNothing);
    });

    testWidgets('a refused code shows the end-of-activation message instead '
        'of the password form', (tester) async {
      setSurface(tester, kPhone);
      final cloud = await _cloud()..mode = _Login.network;
      final first = cloud.session();
      await tester.runAsync(() async {
        await first.pair(cloud.offer());
        await first.setLocalPin(_pin);
      });
      cloud.mode = _Login.invalid;

      final restarted = cloud.session();
      await tester.pumpWidget(
        PicPosAdminApp(settings: PicPosAppSettings(), session: restarted),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('admin.appPinUnlock')), _pin);
      await tester.tap(find.byKey(const Key('admin.appPinUnlockSubmit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin.activationEnded')), findsOneWidget);
      expect(
        find.text('انتهى تفعيل هذا الهاتف؛ اطلب من المكتب تفعيلاً جديداً'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('admin.password')), findsNothing);
      expect(find.byKey(const Key('admin.username')), findsNothing);
      expect(cloud.secrets.values.containsKey(AdminSession.activationSecretKey),
          isFalse);
    });
  });
}
