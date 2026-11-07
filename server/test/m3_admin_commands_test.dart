@Tags(['postgres'])
library;

import 'dart:convert';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';
import 'support/harness.dart';

void main() {
  late Harness h;
  late Map<String, String> desk;
  const userGid = 'm3-owner';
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
      body: {'publicKey': '${base64Encode(List<int>.filled(32, 0))}'},
    );
  }

  Map<String, Object?> user(
    String gid,
    String name,
    List<String> perms, {
    List<int> scope = const [],
  }) => {
    'globalId': gid,
    'username': name,
    'mobileEnabled': true,
    'mobilePasswordHash': hashPin(password, iterations: 1000),
    'permissions': ['mobile_admin_access', ...perms],
    'branchScope': scope,
    'version': 1,
  };
  Future<Map<String, String>> phone(
    String gid,
    String name, {
    List<String> permissions = const [
      'sales_return_approve',
      'purchases_return_approve',
      'hr_leave_approve',
      'hr_payroll_approve',
      'approve_journal',
    ],
    List<int> scope = const [],
  }) async {
    var (st, b) = await h.call(
      'POST',
      '/desktop/users',
      headers: desk,
      body: {
        'users': [user(gid, name, permissions, scope: scope)],
      },
    );
    expect(st, 200, reason: '$b');
    (st, b) = await h.call(
      'POST',
      '/desktop/admin-pairing-codes',
      headers: desk,
      body: {'userGlobalId': gid},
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

  setUp(() async {
    h = await Harness.start();
    await setupDesktop();
  });
  tearDown(() async => h.stop());

  test(
    'permission, branch scope, type and invalid params are enforced',
    () async {
      final limited = user(
        'limited',
        'limited',
        ['sales_return_approve'],
        scope: [2],
      );
      await h.call(
        'POST',
        '/desktop/users',
        headers: desk,
        body: {
          'users': [limited],
        },
      );
      final (st, pair) = await h.call(
        'POST',
        '/desktop/admin-pairing-codes',
        headers: desk,
        body: {'userGlobalId': 'limited'},
      );
      expect(st, 201);
      final did = const Uuid().v4();
      final (_, pb) = await h.call(
        'POST',
        '/manage/pair',
        body: {'code': pair['code'], 'deviceId': did},
      );
      final dh = {
        'authorization': 'Bearer ${pb['deviceToken']}',
        'x-device-id': did,
      };
      final (_, lb) = await h.call(
        'POST',
        '/manage/login',
        headers: dh,
        body: {'username': 'limited', 'password': password},
      );
      final sess = {...dh, 'x-session-token': lb['sessionToken'] as String};
      var (s, b) = await h.call(
        'POST',
        '/manage/commands',
        headers: sess,
        body: {
          'commandId': '12345678-1234-1234-1234-123456789abc',
          'type': 'journal.approve',
          'params': {'entryId': 4, 'branchId': 2},
        },
      );
      expect(s, 403);
      expect(b['error'], 'permission_denied');
      (s, b) = await h.call(
        'POST',
        '/manage/commands',
        headers: sess,
        body: {
          'commandId': '22345678-1234-1234-1234-123456789abc',
          'type': 'approve.sales_return_draft',
          'params': {'draftId': 4, 'branchId': 3},
        },
      );
      expect(s, 403);
      for (final bad in [
        {
          'commandId': '32345678-1234-1234-1234-123456789abc',
          'type': 'payroll.post',
          'params': {'runId': 4},
        },
        {
          'commandId': '42345678-1234-1234-1234-123456789abc',
          'type': 'leave.approve',
          'params': {},
        },
        {
          'commandId': 'bad',
          'type': 'leave.approve',
          'params': {'requestId': 4},
        },
      ]) {
        (s, b) = await h.call(
          'POST',
          '/manage/commands',
          headers: sess,
          body: bad,
        );
        expect(s, 400, reason: '$b');
      }
    },
  );

  test(
    'permission and branch checks cover every allowed command type',
    () async {
      const cases = <(String, String, String, Object)>[
        ('approve.sales_return_draft', 'draftId', 'sales_return_approve', 1),
        ('reject.sales_return_draft', 'draftId', 'sales_return_approve', 1),
        (
          'approve.purchase_return_draft',
          'draftId',
          'purchases_return_approve',
          1,
        ),
        (
          'reject.purchase_return_draft',
          'draftId',
          'purchases_return_approve',
          1,
        ),
        ('leave.approve', 'requestId', 'hr_leave_approve', 1),
        ('leave.reject', 'requestId', 'hr_leave_approve', 1),
        ('payroll.approve', 'runId', 'hr_payroll_approve', 1),
        ('payroll.reject', 'runId', 'hr_payroll_approve', 1),
        ('journal.approve', 'entryId', 'approve_journal', 1),
        ('journal.reject', 'entryId', 'approve_journal', 1),
      ];
      final noPermission = await phone(
        'm3-no-permission',
        'noperm',
        permissions: const [],
      );
      final scoped = await phone('m3-scoped', 'scoped', scope: const [2]);
      for (var i = 0; i < cases.length; i++) {
        final (type, idKey, _, idValue) = cases[i];
        final params = <String, Object?>{idKey: idValue, 'branchId': 3};
        if (type.startsWith('reject.') || type.endsWith('.reject'))
          params['reason'] = 'review reason';
        var (status, body) = await h.call(
          'POST',
          '/manage/commands',
          headers: noPermission,
          body: {
            'commandId':
                'a2345678-1234-1234-1234-${i.toString().padLeft(12, '0')}',
            'type': type,
            'params': params,
          },
        );
        expect(status, 403, reason: '$type $body');
        expect(body['error'], 'permission_denied');
        (status, body) = await h.call(
          'POST',
          '/manage/commands',
          headers: scoped,
          body: {
            'commandId':
                'b2345678-1234-1234-1234-${i.toString().padLeft(12, '0')}',
            'type': type,
            'params': params,
          },
        );
        expect(status, 403, reason: '$type $body');
        expect(body['error'], 'branch_scope_denied');
        (status, body) = await h.call(
          'POST',
          '/manage/commands',
          headers: noPermission,
          body: {
            'commandId':
                'c2345678-1234-1234-1234-${i.toString().padLeft(12, '0')}',
            'type': type,
            'params': {idKey: <Object?>[], 'reason': 'reason'},
          },
        );
        expect(status, 400, reason: '$type $body');
      }
    },
  );

  test('journal commands use entryId for approve and reject', () async {
    final session = await phone(userGid, 'owner');
    for (final type in ['journal.approve', 'journal.reject']) {
      final (status, body) = await h.call(
        'POST',
        '/manage/commands',
        headers: session,
        body: {
          'commandId': type == 'journal.approve'
              ? 'd2345678-1234-1234-1234-123456789abc'
              : 'e2345678-1234-1234-1234-123456789abc',
          'type': type,
          'params': {
            'entryId': 88412,
            if (type == 'journal.reject') 'reason': 'incorrect',
          },
        },
      );
      expect(status, 202, reason: '$type $body');
      expect(body['status'], 'queued');
    }
    final (_, relay) = await h.call(
      'GET',
      '/desktop/relay/next?waitMs=0',
      headers: desk,
    );
    final items = relay['items'] as List;
    expect(items, hasLength(2));
    expect(
      (items.firstWhere((e) => e['type'] == 'journal.approve')
          as Map)['params']['entryId'],
      88412,
    );
    expect(
      (items.firstWhere((e) => e['type'] == 'journal.reject')
          as Map)['params']['entryId'],
      88412,
    );
  });

  test(
    'concurrent identical command posts create one row and return same status',
    () async {
      final session = await phone(userGid, 'owner');
      final payload = {
        'commandId': 'f2345678-1234-1234-1234-123456789abc',
        'type': 'journal.approve',
        'params': {'entryId': 88412},
        'expectedVersion': 'opaque:v4',
      };
      final responses = await Future.wait([
        h.call('POST', '/manage/commands', headers: session, body: payload),
        h.call('POST', '/manage/commands', headers: session, body: payload),
      ]);
      expect(responses.map((e) => e.$1), everyElement(202));
      expect(responses.map((e) => e.$2['status']), everyElement('queued'));
      final count = await h.db.query(
        'SELECT count(*) FROM relay_queue WHERE id=@id',
        {'id': payload['commandId']},
      );
      expect(count.first[0], 1);
    },
  );

  test(
    'reject reason, idempotency, conflict, isolation and relay lifecycle',
    () async {
      final a = await phone(userGid, 'owner');
      const rejects = <(String, String, Object)>[
        ('reject.sales_return_draft', 'draftId', 42),
        ('reject.purchase_return_draft', 'draftId', 42),
        ('leave.reject', 'requestId', 42),
        ('payroll.reject', 'runId', 42),
        ('journal.reject', 'entryId', 42),
      ];
      for (var i = 0; i < rejects.length; i++) {
        final (type, idKey, value) = rejects[i];
        for (final reason in [null, '  \t']) {
          final (status, body) = await h.call(
            'POST',
            '/manage/commands',
            headers: a,
            body: {
              'commandId':
                  '52345678-1234-1234-1234-${(i * 2 + (reason == null ? 0 : 1)).toString().padLeft(12, '0')}',
              'type': type,
              'params': {idKey: value, if (reason != null) 'reason': reason},
            },
          );
          expect(status, 400, reason: '$type $body');
          expect(body['error'], 'reject_reason_required');
        }
      }
      final id = '62345678-1234-1234-1234-123456789abc';
      final payload = {
        'commandId': id,
        'type': 'leave.reject',
        'params': {'requestId': 42, 'reason': 'غير مناسب'},
        'expectedVersion': 'v1',
      };
      final (s, b) = await h.call(
        'POST',
        '/manage/commands',
        headers: a,
        body: payload,
      );
      expect(s, 202);
      expect(b['status'], 'queued');
      final (s2, b2) = await h.call(
        'POST',
        '/manage/commands',
        headers: a,
        body: payload,
      );
      expect(s2, 202);
      expect(b2['status'], 'queued');
      final (cs, cb) = await h.call(
        'POST',
        '/manage/commands',
        headers: a,
        body: {
          ...payload,
          'params': {'requestId': 42, 'reason': 'different'},
        },
      );
      expect(cs, 409);
      expect(cb['error'], 'command_id_conflict');
      final (isolated, _) = await h.call(
        'GET',
        '/manage/commands/$id',
        headers: await phone('another-user', 'other'),
      );
      expect(isolated, 404);
      final (q, qb) = await h.call(
        'GET',
        '/desktop/relay/next?waitMs=0',
        headers: desk,
      );
      expect(q, 200);
      expect((qb['items'] as List), hasLength(1));
      expect(
        ((qb['items'] as List).first as Map)['params']['reason'],
        'غير مناسب',
      );
      final (_, empty) = await h.call(
        'GET',
        '/desktop/relay/next?waitMs=0',
        headers: desk,
      );
      expect(empty['items'], isEmpty);
      final (rs, rb) = await h.call(
        'POST',
        '/desktop/relay/results',
        headers: desk,
        body: {
          'results': [
            {
              'id': id,
              'status': 'done',
              'payload': {'ok': true},
            },
          ],
        },
      );
      expect(rs, 200);
      expect((rb['results'] as List).single['status'], 'recorded');
      final (_, again) = await h.call(
        'POST',
        '/desktop/relay/results',
        headers: desk,
        body: {
          'results': [
            {'id': id, 'status': 'done'},
          ],
        },
      );
      expect((again['results'] as List).single['status'], 'already_final');
      final (gs, gb) = await h.call('GET', '/manage/commands/$id', headers: a);
      expect(gs, 200);
      expect(gb['status'], 'done');
      expect(gb['result'], {'ok': true});
      final audits = await h.db.query(
        "SELECT action, detail FROM audit_log WHERE entity='admin_command' ORDER BY id",
      );
      expect(audits.map((row) => row[0]), [
        'admin_command_created',
        'admin_command_rejected',
        'admin_command_executed',
      ]);
      final created = jsonDecode(audits[0][1] as String) as Map;
      expect(created['type'], 'leave.reject');
      expect(created['userGlobalId'], userGid);
      expect(created['detail'], 'reject:غير مناسب');
      final conflict = jsonDecode(audits[1][1] as String) as Map;
      expect(conflict['detail'], 'command_id_conflict');
      final executed = jsonDecode(audits[2][1] as String) as Map;
      expect(executed['type'], 'leave.reject');
      expect(executed['userGlobalId'], userGid);
    },
  );
}
