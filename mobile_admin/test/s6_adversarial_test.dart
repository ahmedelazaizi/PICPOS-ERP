// S6: adversarial tests for the phone side of the admin security chain
// (review C1, I1, M1, M2, M10). Each test is an attack that must fail.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/security/command_pin_window.dart';
import 'package:picpos_admin/security/pin_attempt_guard.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';

import 'support_signing.dart';

/// The app is killed while a guess is being verified: the verifier read throws.
class _Killed implements Exception {}

class _KillableStore extends MemorySecretStore {
  bool killOnVerifierRead = false;

  @override
  Future<String?> read(String key) async {
    if (killOnVerifierRead && key == AdminSession.localPinKey) {
      throw _Killed();
    }
    return super.read(key);
  }
}

class _Clock {
  DateTime now = DateTime.utc(2026, 12, 1, 9);
  DateTime call() => now;
}

const _good = '483921';

Future<void> _seedPaired(MemorySecretStore s) async {
  await s.write('admin.url', 'https://cloud.example');
  await s.write('admin.deviceToken', 'token');
  await s.write('admin.deviceId', 'dev');
  await s.write('admin.signingKey', base64.encode(List<int>.filled(32, 1)));
  await s.write('admin.sessionToken', 'session');
  await s.write(AdminSession.deviceSeedKey, 'seed');
}

void main() {
  group('C1: the tenth try cannot be defused by killing the app', () {
    test('kill during the tenth verification -> next start wipes the phone', () async {
      final clock = _Clock();
      final secrets = _KillableStore();
      final first = AdminSession(secrets, now: clock.call);
      await first.setLocalPin(_good);
      await _seedPaired(secrets);
      await secrets.write(PinAttemptGuard.storageKey, '9|0');

      secrets.killOnVerifierRead = true; // attacker kills the app mid-check
      await expectLater(first.checkPin('000001'), throwsA(isA<_Killed>()));
      secrets.killOnVerifierRead = false;

      // The guess was already counted and the wipe is pending.
      expect(secrets.values[PinAttemptGuard.wipePendingKey], '1');

      final restarted = AdminSession(secrets, now: clock.call);
      await restarted.restore();
      expect(secrets.values, isEmpty);
      expect(restarted.paired, isFalse);
    });

    test('a kill during any verification still counts the guess', () async {
      final secrets = _KillableStore();
      final session = AdminSession(secrets, now: _Clock().call);
      await session.setLocalPin(_good);
      await secrets.write(PinAttemptGuard.storageKey, '2|0');
      secrets.killOnVerifierRead = true;
      await expectLater(session.checkPin('000001'), throwsA(isA<_Killed>()));
      secrets.killOnVerifierRead = false;
      expect(await PinAttemptGuard(secrets, _Clock().call).failures(), 3);
    });

    test('the phone is wiped before the cloud answers (a hanging unpair)', () async {
      final secrets = MemorySecretStore();
      final hang = Completer<ApiResponse>();
      var unpairCalled = false;
      final transport = FakeTransport(
        TransportKind.cloud,
        handler: (r) {
          if (r.path == '/manage/unpair') {
            unpairCalled = true;
            return hang.future; // a network that silently drops packets
          }
          return const ApiResponse(404, '{}');
        },
      );
      final session = AdminSession(
        secrets,
        now: _Clock().call,
        clientFactory: (url, credentials) => CloudManageClient(
          transport: transport,
          headers: const ApiHeaderBuilder(appVersion: 't'),
          credentials: credentials,
        ),
      );
      await session.setLocalPin(_good);
      await _seedPaired(secrets);
      await session.restore();
      await secrets.write(PinAttemptGuard.storageKey, '9|0');

      final result = await session.checkPin('000001').timeout(
        const Duration(seconds: 5),
        onTimeout: () => fail('checkPin waited for the cloud'),
      );
      expect(result.outcome, PinOutcome.wiped);
      expect(secrets.values, isEmpty, reason: 'wiped while unpair() still hangs');
      await Future<void>.delayed(Duration.zero);
      expect(unpairCalled, isTrue, reason: 'revocation is still attempted, best effort');
      hang.complete(const ApiResponse(204, ''));
    });

    test('a wipe interrupted halfway is finished by restore()', () async {
      final secrets = MemorySecretStore();
      await secrets.write(PinAttemptGuard.wipePendingKey, '1');
      await secrets.write('admin.sessionToken', 'left-behind');
      await secrets.write(AdminSession.localPinKey, 'pbkdf2\$x');
      final session = AdminSession(secrets, now: _Clock().call);
      await session.restore();
      expect(secrets.values, isEmpty);
    });

    test('the AppLockGate entry point (hasLocalPin) also finishes a pending wipe', () async {
      final secrets = MemorySecretStore();
      await secrets.write(PinAttemptGuard.storageKey, '10|0');
      await secrets.write(AdminSession.localPinKey, 'pbkdf2\$x');
      final session = AdminSession(secrets, now: _Clock().call);
      expect(await session.hasLocalPin(), isFalse);
      expect(secrets.values, isEmpty);
    });

    test('the right PIN on the tenth try is not punished and clears the counter', () async {
      final secrets = MemorySecretStore();
      final session = AdminSession(secrets, now: _Clock().call);
      await session.setLocalPin(_good);
      await secrets.write(PinAttemptGuard.storageKey, '9|0');
      expect((await session.checkPin(_good)).ok, isTrue);
      expect(secrets.values.containsKey(PinAttemptGuard.storageKey), isFalse);
      expect(secrets.values.containsKey(PinAttemptGuard.wipePendingKey), isFalse);
    });

    test('a 4-digit PIN never signs a command, even if the window is forced open', () async {
      final secrets = MemorySecretStore();
      final session = AdminSession(secrets, now: _Clock().call);
      await session.setLegacyLocalPin('4829');
      session.commandPinWindow.open();
      await expectLater(
        session.signCommand(id: 'a' * 32, type: 'journal.approve', params: const {}),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'weak_command_pin')),
      );
    });
  });

  group('N7: concurrent checkPin calls each count a try', () {
    test('two taps in the same frame count as two failures, not one', () async {
      final secrets = MemorySecretStore();
      final session = AdminSession(secrets, now: _Clock().call);
      await session.setLocalPin(_good);
      final results = await Future.wait([
        session.checkPin('000001'),
        session.checkPin('000002'),
      ]);
      expect(await PinAttemptGuard(secrets, _Clock().call).failures(), 2);
      expect(results.map((r) => r.failures).toList(), [1, 2]);
    });

    test('a burst cannot take two guesses through one lock window', () async {
      final secrets = MemorySecretStore();
      final session = AdminSession(secrets, now: _Clock().call);
      await session.setLocalPin(_good);
      await secrets.write(PinAttemptGuard.storageKey, '4|0');
      final results = await Future.wait([
        session.checkPin('000001'), // 5th failure starts a 30 s lock
        session.checkPin('000002'), // arrives while that lock is in force
      ]);
      expect(results.map((r) => r.outcome).toList(), [PinOutcome.wrong, PinOutcome.locked]);
      expect(await PinAttemptGuard(secrets, _Clock().call).failures(), 5);
    });
  });

  group('M1: clocks', () {
    test('moving the phone clock back does not shorten a lock', () async {
      final clock = _Clock();
      final secrets = MemorySecretStore();
      final session = AdminSession(secrets, now: clock.call);
      await session.setLocalPin(_good);
      for (var i = 0; i < 5; i++) {
        await session.checkPin('000001');
      }
      clock.now = clock.now.subtract(const Duration(days: 1));
      final locked = await session.checkPin(_good);
      expect(locked.outcome, PinOutcome.locked);
      expect(locked.lockRemaining!, greaterThanOrEqualTo(const Duration(seconds: 30)));
    });

    test('moving the clock back closes the command PIN window', () {
      final clock = _Clock();
      final window = CommandPinWindow(clock.call)..open();
      expect(window.isOpen, isTrue);
      clock.now = clock.now.subtract(const Duration(minutes: 1));
      expect(window.isOpen, isFalse);
    });
  });

  group('I1: a lying serverTime cannot move iat', () {
    Future<AdminSession> loggedIn({required int serverTimeMs, required DateTime phoneNow, List<int>? laterServerTimes}) async {
      final transport = FakeTransport(
        TransportKind.cloud,
        handler: (r) {
          if (r.path == '/manage/login') {
            return ApiResponse(
              200,
              jsonEncode({
                'sessionToken': 's',
                'expiresAt': '2027-02-01T20:00:00.000Z',
                'serverTime': serverTimeMs,
                'user': {'globalId': ReadyPhone.userId, 'username': 'owner', 'permissions': <String>[]},
              }),
            );
          }
          if (r.path == '/manage/snapshots') {
            return ApiResponse(200, jsonEncode({'items': <Object>[], 'serverTime': phoneNow.millisecondsSinceEpoch + const Duration(days: 30).inMilliseconds}));
          }
          return const ApiResponse(404, '{}');
        },
      );
      final phone = await ReadyPhone.create(
        transport: transport,
        grants: const [],
        items: const {},
        now: () => phoneNow,
      );
      phone.session.verifier = PayloadVerifier.fromBase64(await phone.desktopSigner.publicKeyBase64());
      await phone.session.login('owner', 'pw');
      phone.session.commandPinWindow.open();
      return phone.session;
    }

    test('+30 days is refused: no signature, a clear reason', () async {
      final phoneNow = DateTime.utc(2026, 12, 1, 9);
      final session = await loggedIn(
        serverTimeMs: phoneNow.add(const Duration(days: 30)).millisecondsSinceEpoch,
        phoneNow: phoneNow,
      );
      expect(session.clockSkewed, isTrue);
      await expectLater(
        session.signCommand(id: 'b' * 32, type: 'journal.approve', params: const {}, expectedVersion: '1'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'clock_skew')),
      );
    });

    test('a 5-minute offset is learned; 11 minutes is not', () async {
      final phoneNow = DateTime.utc(2026, 12, 1, 9);
      final ok = await loggedIn(
        serverTimeMs: phoneNow.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        phoneNow: phoneNow,
      );
      expect(ok.clockSkewed, isFalse);
      expect(ok.correctedNow, phoneNow.add(const Duration(minutes: 5)));
      final bad = await loggedIn(
        serverTimeMs: phoneNow.add(const Duration(minutes: 11)).millisecondsSinceEpoch,
        phoneNow: phoneNow,
      );
      expect(bad.clockSkewed, isTrue);
    });

    test('snapshot answers carrying +30 days never move the clock', () async {
      final phoneNow = DateTime.utc(2026, 12, 1, 9);
      final session = await loggedIn(serverTimeMs: phoneNow.millisecondsSinceEpoch, phoneNow: phoneNow);
      expect(session.correctedNow, phoneNow);
      session.syncClock(null); // login without serverTime -> raw phone clock
      expect(session.clockSkewed, isFalse);
      expect(session.correctedNow, phoneNow);
    });
  });

  group('M2: pending signed commands survive a restart', () {
    test('saved, restored for the same user only, forgotten when final', () async {
      final secrets = MemorySecretStore();
      final phoneNow = DateTime.utc(2026, 12, 1, 9);
      final a = AdminSession(secrets, now: () => phoneNow)..userGlobalId = 'u1';
      final mine = SignedCommand(envelope: {'id': '1', 'uid': 'u1', 'exp': phoneNow.add(const Duration(days: 7)).millisecondsSinceEpoch}, signature: 'ed25519:x');
      final other = SignedCommand(envelope: {'id': '2', 'uid': 'u2', 'exp': phoneNow.add(const Duration(days: 7)).millisecondsSinceEpoch}, signature: 'ed25519:y');
      await Future.wait([a.savePendingCommand('k1', mine), a.savePendingCommand('k2', other)]);

      final b = AdminSession(secrets, now: () => phoneNow)..userGlobalId = 'u1';
      final loaded = await b.loadPendingCommands();
      expect(loaded.keys, ['k1'], reason: 'concurrent saves both landed; other user filtered');
      expect(loaded['k1']!.signature, 'ed25519:x');

      await b.forgetPendingCommand('k1');
      expect(await b.loadPendingCommands(), isEmpty);
    });

    test('a corrupt entry does not hide the others; wipe removes all', () async {
      final secrets = MemorySecretStore();
      await secrets.write(
        AdminSession.pendingCommandsKey,
        jsonEncode({
          'bad': 5,
          'good': {'envelope': {'id': '1', 'uid': 'u1'}, 'sig': 'ed25519:x'},
        }),
      );
      final s = AdminSession(secrets)..userGlobalId = 'u1';
      expect((await s.loadPendingCommands()).keys, ['good']);
      await s.wipe();
      expect(secrets.values, isEmpty);
    });
  });
}
