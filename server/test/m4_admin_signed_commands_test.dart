@Tags(['postgres'])
library;

import 'dart:convert';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:picpos_cloud/src/service/admin_commands.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';
import 'support/harness.dart';
import 'support/signed_command.dart';

/// S4 «السحابة: الأوامر الموقَّعة» (.agents/qa/admin_security_plan.md §5.3,
/// §7.2): the cloud accepts only `{envelope, sig}`, does structural early
/// checks, stores and relays the envelope verbatim, expires/cancels/voids.
void main() {
  late Harness h;
  late Map<String, String> desk;
  const gid = 'm4-owner';
  const password = 'mobile-pass-1';

  Future<void> setupDesktop() async {
    final (st, b) = await h.call(
      'POST',
      '/admin/desktop-links',
      headers: {'x-admin-key': Harness.adminKey},
      body: {'companyGlobalId': Demo.companyGid},
    );
    expect(st, 201, reason: '$b');
    desk = {
      'authorization': 'Bearer ${b['linkSecret']}',
      'x-desktop-link': b['linkId'] as String,
    };
    await h.call(
      'POST',
      '/desktop/link/signing-key',
      headers: desk,
      body: {'publicKey': base64Encode(List<int>.filled(32, 0))},
    );
  }

  Map<String, Object?> userRow(
    String g,
    String name, {
    int version = 1,
    bool enabled = true,
  }) => {
    'globalId': g,
    'username': name,
    'mobileEnabled': enabled,
    'mobilePasswordHash': hashPin(password, iterations: 1000),
    'permissions': [
      'mobile_admin_access',
      'sales_return_approve',
      'hr_leave_approve',
      'approve_journal',
    ],
    'branchScope': <int>[],
    'version': version,
  };

  Future<Map<String, String>> phone(String g, String name) async {
    var (st, b) = await h.call(
      'POST',
      '/desktop/users',
      headers: desk,
      body: {
        'users': [userRow(g, name)],
      },
    );
    expect(st, 200, reason: '$b');
    (st, b) = await h.call(
      'POST',
      '/desktop/admin-pairing-codes',
      headers: desk,
      body: {'userGlobalId': g},
    );
    expect(st, 201, reason: '$b');
    final did = const Uuid().v4();
    (st, b) = await h.call(
      'POST',
      '/manage/pair',
      body: {'code': b['code'], 'deviceId': did},
    );
    expect(st, 200, reason: '$b');
    final dh = {
      'authorization': 'Bearer ${b['deviceToken']}',
      'x-device-id': did,
    };
    (st, b) = await h.call(
      'POST',
      '/manage/login',
      headers: dh,
      body: {'username': name, 'password': password},
    );
    expect(st, 200, reason: '$b');
    return {...dh, 'x-session-token': b['sessionToken'] as String};
  }

  Map<String, Object?> body(
    Map<String, String> s,
    String type,
    Map<String, Object?> params, {
    String uid = gid,
    String? did,
    Object? ev,
    String? id,
    int? iat,
    int? exp,
    int? pinAt,
  }) => signedCommandBody(
    did: did ?? s['x-device-id']!,
    uid: uid,
    type: type,
    params: params,
    ev: ev,
    id: id,
    iat: iat,
    exp: exp,
    pinAt: pinAt,
  );

  Future<(int, Map<String, dynamic>)> post(
    Map<String, String> s,
    Map<String, Object?> b,
  ) => h.call('POST', '/manage/commands', headers: s, body: b);

  String idOf(Map<String, Object?> b) => (b['envelope'] as Map)['id'] as String;
  int nowMs() => DateTime.now().millisecondsSinceEpoch;

  setUp(() async {
    h = await Harness.start();
    await setupDesktop();
  });
  tearDown(() async => h.stop());

  group('unsigned and malformed bodies are refused', () {
    test('legacy unsigned body, missing sig or missing envelope', () async {
      final s = await phone(gid, 'owner');
      final signed = body(s, 'journal.approve', {'entryId': 1});
      for (final bad in <Map<String, Object?>>[
        {
          'commandId': randomCommandId(),
          'type': 'journal.approve',
          'params': {'entryId': 1},
        },
        {'envelope': signed['envelope']},
        {'envelope': signed['envelope'], 'sig': ''},
        {'sig': signed['sig']},
      ]) {
        final (st, b) = await post(s, bad);
        expect(st, 400, reason: '$bad');
        expect(b['error'], 'unsigned_command');
      }
      final rows = await h.db.query('SELECT count(*) FROM relay_queue');
      expect(rows.first[0], 0);
    });

    test('structurally malformed envelope or signature', () async {
      final s = await phone(gid, 'owner');
      Map<String, Object?> mutate(void Function(Map<String, Object?> e) f) {
        final b = body(s, 'journal.approve', {'entryId': 1});
        f((b['envelope'] as Map).cast<String, Object?>());
        return b;
      }

      final cases = <String, Map<String, Object?>>{
        'extra field': mutate((e) => e['extra'] = 1),
        'missing field': mutate((e) => e.remove('pinAt')),
        'bad ctx': mutate((e) => e['ctx'] = 'picpos.snapshot.v1'),
        'bad version': mutate((e) => e['v'] = 2),
        'uppercase id': mutate((e) => e['id'] = 'A' * 32),
        'short id': mutate((e) => e['id'] = 'ab12'),
        'string iat': mutate((e) => e['iat'] = '1763900000000'),
        'double in params': mutate(
          (e) => e['params'] = {'entryId': 1, 'amount': 1.5},
        ),
        'bool ev': mutate((e) => e['ev'] = true),
        'params not object': mutate((e) => e['params'] = [1]),
        'bad sig prefix': {
          ...body(s, 'journal.approve', {'entryId': 1}),
          'sig': 'rsa:AAAA',
        },
        'short sig': {
          ...body(s, 'journal.approve', {'entryId': 1}),
          'sig': 'ed25519:${base64Encode([1, 2, 3])}',
        },
      };
      for (final e in cases.entries) {
        final (st, b) = await post(s, e.value);
        expect(st, 400, reason: e.key);
        expect(b['error'], 'malformed_command', reason: e.key);
      }
    });

    test('did and uid must match the authenticated device and user', () async {
      final s = await phone(gid, 'owner');
      var (st, b) = await post(
        s,
        body(s, 'journal.approve', {'entryId': 1}, did: const Uuid().v4()),
      );
      expect((st, b['error']), (403, 'device_mismatch'));
      (st, b) = await post(
        s,
        body(s, 'journal.approve', {'entryId': 1}, uid: 'someone-else'),
      );
      expect((st, b['error']), (403, 'user_mismatch'));
    });
  });

  group('§5.3 admission of a new command', () {
    test('exp − iat must be exactly 7 days', () async {
      final s = await phone(gid, 'owner');
      final iat = nowMs();
      for (final life in [
        week.inMilliseconds - 1,
        week.inMilliseconds + 1,
        const Duration(days: 30).inMilliseconds,
        0,
      ]) {
        final (st, b) = await post(
          s,
          body(s, 'journal.approve', {'entryId': 1}, iat: iat, exp: iat + life),
        );
        expect((st, b['error']), (400, 'invalid_expiry'), reason: '$life');
      }
    });

    test('iat window [now−10m, now+2m]', () async {
      final s = await phone(gid, 'owner');
      final now = nowMs();
      for (final off in [
        -const Duration(minutes: 11).inMilliseconds,
        const Duration(minutes: 3).inMilliseconds,
      ]) {
        final (st, b) = await post(
          s,
          body(s, 'journal.approve', {'entryId': 1}, iat: now + off),
        );
        expect((st, b['error']), (400, 'clock_skew'), reason: '$off');
      }
      for (final off in [
        -const Duration(minutes: 9).inMilliseconds,
        const Duration(minutes: 1).inMilliseconds,
      ]) {
        final (st, _) = await post(
          s,
          body(s, 'journal.approve', {'entryId': 1}, iat: now + off),
        );
        expect(st, 202, reason: '$off');
      }
    });

    test('iat − pinAt must be within [0, 5m]', () async {
      final s = await phone(gid, 'owner');
      final iat = nowMs();
      for (final age in [
        const Duration(minutes: 5, milliseconds: 1).inMilliseconds,
        -1,
        const Duration(hours: 1).inMilliseconds,
      ]) {
        final (st, b) = await post(
          s,
          body(s, 'journal.approve', {'entryId': 1}, iat: iat, pinAt: iat - age),
        );
        expect((st, b['error']), (400, 'pin_required'), reason: '$age');
      }
      final (st, _) = await post(
        s,
        body(
          s,
          'journal.approve',
          {'entryId': 1},
          iat: iat,
          pinAt: iat - const Duration(minutes: 5).inMilliseconds,
        ),
      );
      expect(st, 202);
    });

    test('rejections are audited and never stored', () async {
      final s = await phone(gid, 'owner');
      final iat = nowMs();
      final b = body(s, 'journal.approve', {'entryId': 1}, iat: iat, exp: iat);
      final (st, _) = await post(s, b);
      expect(st, 400);
      final audits = await h.db.query(
        "SELECT detail FROM audit_log WHERE entity='admin_command' AND global_id=@i",
        {'i': idOf(b)},
      );
      expect(
        jsonDecode(audits.single[0] as String)['detail'],
        'invalid_expiry',
      );
      expect((await h.db.query('SELECT count(*) FROM relay_queue')).first[0], 0);
    });
  });

  group('expires_at = min(exp, receipt + 7d)', () {
    test('an old iat keeps the earlier signed exp', () async {
      final s = await phone(gid, 'owner');
      final iat = nowMs() - const Duration(minutes: 9).inMilliseconds;
      final b = body(s, 'journal.approve', {'entryId': 1}, iat: iat);
      final (st, _) = await post(s, b);
      expect(st, 202);
      final r = await h.db.query(
        'SELECT expires_at, iat FROM relay_queue WHERE id=@i',
        {'i': idOf(b)},
      );
      expect(r.single[0], iat + week.inMilliseconds);
      expect(r.single[1], iat);
    });

    test('a future iat is capped at receipt + 7d', () async {
      final s = await phone(gid, 'owner');
      final before = nowMs();
      final iat = before + const Duration(minutes: 1).inMilliseconds;
      final b = body(s, 'journal.approve', {'entryId': 1}, iat: iat);
      final (st, _) = await post(s, b);
      final after = nowMs();
      expect(st, 202);
      final x =
          (await h.db.query(
                'SELECT expires_at FROM relay_queue WHERE id=@i',
                {'i': idOf(b)},
              )).single[0]
              as int;
      expect(x, lessThan(iat + week.inMilliseconds));
      expect(
        x,
        inInclusiveRange(
          before + week.inMilliseconds,
          after + week.inMilliseconds,
        ),
      );
    });
  });

  group('relay passes the envelope through untouched', () {
    test('desktop receives the exact envelope and signature', () async {
      final s = await phone(gid, 'owner');
      final b = body(
        s,
        'leave.reject',
        {
          'requestId': 9,
          'reason': 'غير مناسب',
          'nested': {
            'a': [1, 2, null, true],
          },
        },
        ev: 'v3',
      );
      expect((await post(s, b)).$1, 202);
      final (_, relay) = await h.call(
        'GET',
        '/desktop/relay/next?waitMs=0',
        headers: desk,
      );
      final item = (relay['items'] as List).single as Map;
      expect(item['envelope'], b['envelope']);
      expect(item['sig'], b['sig']);
    });

    test(
      'a malicious cloud rewriting the row columns cannot change what is relayed as the signed command',
      () async {
        final s = await phone(gid, 'owner');
        final b = body(s, 'journal.approve', {'entryId': 5}, ev: 'v1');
        expect((await post(s, b)).$1, 202);
        // The flat columns are rewritten (as a compromised cloud could do)…
        await h.db.query(
          '''UPDATE relay_queue SET type='journal.reject',
          params=CAST(@p AS JSONB), user_global_id='attacker' WHERE id=@i''',
          {
            'p': jsonEncode({'entryId': 666}),
            'i': idOf(b),
          },
        );
        final (_, relay) = await h.call(
          'GET',
          '/desktop/relay/next?waitMs=0',
          headers: desk,
        );
        final item = (relay['items'] as List).single as Map;
        // …but the envelope + signature the desktop verifies are the signed ones.
        expect(item['envelope'], b['envelope']);
        expect(item['sig'], b['sig']);
        expect((item['envelope'] as Map)['type'], 'journal.approve');
        expect((item['envelope'] as Map)['params'], {'entryId': 5});
      },
    );

    test('the cloud has no way to forge a new command on its own', () async {
      // An item can only enter the queue through POST /manage/commands, which
      // needs a device token + session and a well-formed signed body.
      final (st, b) = await h.call(
        'POST',
        '/manage/commands',
        body: signedCommandBody(
          did: 'x',
          uid: gid,
          type: 'journal.approve',
          params: {'entryId': 1},
        ),
      );
      expect(st, 401, reason: '$b');
    });
  });

  group('idempotency and the injected clock', () {
    late AdminCommands cmds;
    late AdminContext ctx;
    late AdminUser user;
    late DesktopContext dctx;
    var clock = DateTime.utc(2026, 11, 20, 10);

    Future<void> bind(Map<String, String> s) async {
      cmds = AdminCommands(h.db, h.services.app.admin!, clock: () => clock);
      ctx = await h.services.app.admin!.authenticateDevice(
        s['authorization']!.substring(7),
        s['x-device-id'],
      );
      user = await h.services.app.admin!.requireSession(
        ctx,
        s['x-session-token'],
      );
      dctx = DesktopContext(linkPk: 0, linkId: 'x', companyId: ctx.companyId);
    }

    setUp(() => clock = DateTime.now().toUtc());

    test(
      'retry of identical bytes returns the state even after the iat window; other bytes conflict',
      () async {
        final s = await phone(gid, 'owner');
        await bind(s);
        final b = body(
          s,
          'journal.approve',
          {'entryId': 1},
          iat: clock.millisecondsSinceEpoch,
        );
        final first = await cmds.create(ctx, user, b);
        expect(first['status'], 'queued');
        expect(first['serverTime'], clock.millisecondsSinceEpoch);
        clock = clock.add(const Duration(minutes: 30));
        final again = await cmds.create(ctx, user, b);
        expect(again['status'], 'queued');
        expect(again['serverTime'], clock.millisecondsSinceEpoch);
        final changed = body(
          s,
          'journal.approve',
          {'entryId': 2},
          id: idOf(b),
          iat: (b['envelope'] as Map)['iat'] as int,
        );
        await expectLater(
          cmds.create(ctx, user, changed),
          throwsA(
            isA<ApiError>().having((e) => e.code, 'code', 'command_id_conflict'),
          ),
        );
        // A brand-new command at the same stale iat is refused.
        await expectLater(
          cmds.create(
            ctx,
            user,
            body(
              s,
              'journal.approve',
              {'entryId': 3},
              iat: clock.millisecondsSinceEpoch - 31 * 60 * 1000,
            ),
          ),
          throwsA(isA<ApiError>().having((e) => e.code, 'code', 'clock_skew')),
        );
      },
    );

    test('next() stops delivering exactly at expires_at', () async {
      final s = await phone(gid, 'owner');
      await bind(s);
      final iat = clock.millisecondsSinceEpoch;
      final b = body(s, 'journal.approve', {'entryId': 1}, iat: iat);
      await cmds.create(ctx, user, b);
      final exp = iat + week.inMilliseconds;

      clock = DateTime.fromMillisecondsSinceEpoch(exp - 1, isUtc: true);
      final live = await cmds.next(dctx);
      expect(live, hasLength(1));
      expect((live.single['envelope'] as Map)['id'], idOf(b));

      clock = DateTime.fromMillisecondsSinceEpoch(exp, isUtc: true);
      expect(await cmds.next(dctx), isEmpty);
      final st = await cmds.status(ctx, user, idOf(b));
      expect(st['status'], 'expired');
      expect(st['reason'], 'expired');
      // The result of an expired command is no longer accepted.
      final res = await cmds.results(dctx, [
        {'id': idOf(b), 'status': 'done'},
      ]);
      expect(res.single['status'], 'already_final');
    });

    test('a delivered-but-unanswered command also expires', () async {
      final s = await phone(gid, 'owner');
      await bind(s);
      final iat = clock.millisecondsSinceEpoch;
      final b = body(s, 'journal.approve', {'entryId': 1}, iat: iat);
      await cmds.create(ctx, user, b);
      expect(await cmds.next(dctx), hasLength(1)); // delivered
      clock = DateTime.fromMillisecondsSinceEpoch(
        iat + week.inMilliseconds + 1,
        isUtc: true,
      );
      expect(await cmds.next(dctx), isEmpty);
      expect((await cmds.status(ctx, user, idOf(b)))['status'], 'expired');
    });
  });

  group('cancel', () {
    test('queued command: cancelled, never relayed, idempotent', () async {
      final s = await phone(gid, 'owner');
      final b = body(s, 'journal.approve', {'entryId': 1});
      expect((await post(s, b)).$1, 202);
      final id = idOf(b);
      var (st, r) = await h.call(
        'POST',
        '/manage/commands/$id/cancel',
        headers: s,
      );
      expect(st, 200, reason: '$r');
      expect(r['status'], 'expired');
      expect(r['reason'], 'cancelled');
      expect(r['serverTime'], isA<int>());
      (st, r) = await h.call(
        'POST',
        '/manage/commands/$id/cancel',
        headers: s,
      );
      expect((st, r['reason']), (200, 'cancelled'));
      final (_, relay) = await h.call(
        'GET',
        '/desktop/relay/next?waitMs=0',
        headers: desk,
      );
      expect(relay['items'], isEmpty);
      (st, r) = await h.call('GET', '/manage/commands/$id', headers: s);
      expect((r['status'], r['reason']), ('expired', 'cancelled'));
      final audits = await h.db.query(
        "SELECT action FROM audit_log WHERE entity='admin_command' AND global_id=@i ORDER BY id",
        {'i': id},
      );
      expect(audits.map((a) => a[0]), [
        'admin_command_created',
        'admin_command_cancelled',
      ]);
    });

    test('delivered, finished, foreign and unknown commands', () async {
      final s = await phone(gid, 'owner');
      final other = await phone('m4-other', 'other');
      final b = body(s, 'journal.approve', {'entryId': 1});
      await post(s, b);
      final id = idOf(b);
      var (st, r) = await h.call(
        'POST',
        '/manage/commands/$id/cancel',
        headers: other,
      );
      expect(st, 404, reason: 'another user must not cancel it');
      (st, r) = await h.call(
        'POST',
        '/manage/commands/${randomCommandId()}/cancel',
        headers: s,
      );
      expect(st, 404);
      await h.call('GET', '/desktop/relay/next?waitMs=0', headers: desk);
      (st, r) = await h.call(
        'POST',
        '/manage/commands/$id/cancel',
        headers: s,
      );
      expect((st, r['error']), (409, 'command_not_cancellable'));
      await h.call(
        'POST',
        '/desktop/relay/results',
        headers: desk,
        body: {
          'results': [
            {'id': id, 'status': 'done'},
          ],
        },
      );
      (st, r) = await h.call(
        'POST',
        '/manage/commands/$id/cancel',
        headers: s,
      );
      expect((st, r['error']), (409, 'command_not_cancellable'));
    });
  });

  group('pending commands are voided', () {
    Future<Map<String, Object?>> row(String id) async =>
        (await h.db.query(
          'SELECT status, reason FROM relay_queue WHERE id=@i',
          {'i': id},
        )).single.toColumnMap();

    test('desktop revokes the device', () async {
      final s = await phone(gid, 'owner');
      final b = body(s, 'journal.approve', {'entryId': 1});
      await post(s, b);
      final (st, _) = await h.call(
        'POST',
        '/desktop/admin-devices/${s['x-device-id']}/revoke',
        headers: desk,
      );
      expect(st, 200);
      expect(await row(idOf(b)), {'status': 'expired', 'reason': 'device_revoked'});
      final (_, relay) = await h.call(
        'GET',
        '/desktop/relay/next?waitMs=0',
        headers: desk,
      );
      expect(relay['items'], isEmpty);
    });

    test('the phone unpairs itself', () async {
      final s = await phone(gid, 'owner');
      final b = body(s, 'journal.approve', {'entryId': 1});
      await post(s, b);
      final (st, _) = await h.call('POST', '/manage/unpair', headers: s);
      expect(st, 204);
      expect(await row(idOf(b)), {'status': 'expired', 'reason': 'device_revoked'});
    });

    test('only the revoked device\'s commands are voided', () async {
      final a = await phone(gid, 'owner');
      final c = await phone('m4-other', 'other');
      final ba = body(a, 'journal.approve', {'entryId': 1});
      final bc = body(c, 'journal.approve', {'entryId': 2}, uid: 'm4-other');
      await post(a, ba);
      await post(c, bc);
      await h.call(
        'POST',
        '/desktop/admin-devices/${a['x-device-id']}/revoke',
        headers: desk,
      );
      expect((await row(idOf(ba)))['reason'], 'device_revoked');
      expect((await row(idOf(bc)))['status'], 'queued');
    });

    test('the user is disabled on the desktop', () async {
      final s = await phone(gid, 'owner');
      final b = body(s, 'journal.approve', {'entryId': 1});
      await post(s, b);
      final (st, r) = await h.call(
        'POST',
        '/desktop/users',
        headers: desk,
        body: {
          'users': [userRow(gid, 'owner', version: 2, enabled: false)],
        },
      );
      expect(st, 200, reason: '$r');
      expect(await row(idOf(b)), {'status': 'expired', 'reason': 'user_disabled'});
    });

    test('a finished command keeps its final state', () async {
      final s = await phone(gid, 'owner');
      final b = body(s, 'journal.approve', {'entryId': 1});
      await post(s, b);
      await h.call('GET', '/desktop/relay/next?waitMs=0', headers: desk);
      await h.call(
        'POST',
        '/desktop/relay/results',
        headers: desk,
        body: {
          'results': [
            {'id': idOf(b), 'status': 'done'},
          ],
        },
      );
      await h.call(
        'POST',
        '/desktop/admin-devices/${s['x-device-id']}/revoke',
        headers: desk,
      );
      expect((await row(idOf(b)))['status'], 'done');
    });
  });

  group('serverTime', () {
    test('login, create and status carry an explicit epoch ms', () async {
      final before = nowMs();
      final (ls, lb) = await (() async {
        await h.call(
          'POST',
          '/desktop/users',
          headers: desk,
          body: {
            'users': [userRow(gid, 'owner')],
          },
        );
        final (_, pc) = await h.call(
          'POST',
          '/desktop/admin-pairing-codes',
          headers: desk,
          body: {'userGlobalId': gid},
        );
        final did = const Uuid().v4();
        final (_, pb) = await h.call(
          'POST',
          '/manage/pair',
          body: {'code': pc['code'], 'deviceId': did},
        );
        return h.call(
          'POST',
          '/manage/login',
          headers: {
            'authorization': 'Bearer ${pb['deviceToken']}',
            'x-device-id': did,
          },
          body: {'username': 'owner', 'password': password},
        );
      })();
      expect(ls, 200);
      expect(lb['serverTime'], isA<int>());
      expect(lb['serverTime'] as int, inInclusiveRange(before, nowMs()));

      final s = await phone('m4-b', 'second');
      final b = body(s, 'journal.approve', {'entryId': 1}, uid: 'm4-b');
      final (_, created) = await post(s, b);
      expect(created['serverTime'] as int, inInclusiveRange(before, nowMs()));
      final (_, status) = await h.call(
        'GET',
        '/manage/commands/${idOf(b)}',
        headers: s,
      );
      expect(status['serverTime'] as int, inInclusiveRange(before, nowMs()));
    });
  });

  group('migration 11', () {
    test('adds the envelope columns on a fresh schema', () async {
      final cols = await h.db.query(
        '''SELECT column_name FROM information_schema.columns
        WHERE table_name='relay_queue' AND table_schema=current_schema()''',
      );
      expect(
        cols.map((c) => c[0]),
        containsAll(['envelope', 'signature', 'iat']),
      );
    });

    test(
      'upgrading from version 10 keeps legacy rows; they relay without an envelope',
      () async {
        final s = await phone(gid, 'owner');
        final uid =
            (await h.db.query(
                  'SELECT id FROM admin_users WHERE global_id=@g',
                  {'g': gid},
                )).single[0]
                as int;
        final companyId =
            (await h.db.query('SELECT id FROM companies LIMIT 1')).single[0]
                as int;
        // Simulate a database still at version 10 holding a pre-S4 row.
        await h.db.query('ALTER TABLE relay_queue DROP COLUMN envelope');
        await h.db.query('ALTER TABLE relay_queue DROP COLUMN signature');
        await h.db.query('ALTER TABLE relay_queue DROP COLUMN iat');
        await h.db.query(
          "DELETE FROM schema_migrations WHERE name='m4_relay_signed_commands'",
        );
        await h.db.query(
          '''INSERT INTO relay_queue(id,company_id,kind,type,params,payload_hash,user_id,user_global_id,device_id,status,created_at,expires_at)
          VALUES ('legacy-row-1',@c,'command','journal.approve',CAST('{"entryId":3}' AS JSONB),'h',@u,@g,@d,'queued',@n,@x)''',
          {
            'c': companyId,
            'u': uid,
            'g': gid,
            'd': s['x-device-id'],
            'n': nowMs(),
            'x': nowMs() + week.inMilliseconds,
          },
        );
        await h.db.migrate();
        await h.db.migrate(); // idempotent
        final (_, relay) = await h.call(
          'GET',
          '/desktop/relay/next?waitMs=0',
          headers: desk,
        );
        final item = (relay['items'] as List).single as Map;
        expect(item['id'], 'legacy-row-1');
        expect(item.containsKey('envelope'), isFalse);
        expect(item.containsKey('sig'), isFalse);
        expect(item['params'], {'entryId': 3});
      },
    );
  });
}
