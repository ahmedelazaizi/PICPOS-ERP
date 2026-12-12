// ASM-1 (5): «أوامر الإدارة من هاتف المدير (السحابة) للمنح المشروط: رفض لا
// تنفيذ».
//
// (أ) بلا قاعدة: لكل أمرٍ من أوامر الهاتف الإدارية العشرة، المستخدم الذي يحمل
//     رمزه مشروطاً (`X` + `cond:X` كما يصدّرها الحاسوب) لا ينفّذ (`canExecute`)
//     ويبقى يرى (`has`)؛ والممنوح كاملاً ينفّذ.
// (ب) على PostgreSQL (مخطط مستقل لكل اختبار، TEST_DB_*): الأوامر العشرة من
//     هاتفٍ مقترن بجلسة حقيقية ⇒ 403 `approval_required` وصفر في طابور التنفيذ
//     وسطر تدقيق `admin_command_rejected` لكل أمر؛ والممنوح كاملاً ⇒ قبول وصفّ
//     واحد لكل أمر. يتخطّى نفسه بسببٍ واضح إن لم تكن القاعدة متاحة.
import 'dart:convert';
import 'dart:io';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:picpos_cloud/src/service/admin_commands.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/harness.dart';
import 'support/signed_command.dart';

AdminUser _userWith(List<String> permissions) => AdminUser({
      'id': 1,
      'global_id': 'g1',
      'username': 'u',
      'mobile_enabled': true,
      'permissions': permissions,
      'branch_scope': <int>[],
    });

/// معامِلات صالحة لكل أمر (المعرّف المطلوب، وسببٌ لأوامر الرفض).
Map<String, Object?> _params(String type) {
  final key = switch (type) {
    'approve.sales_return_draft' ||
    'reject.sales_return_draft' ||
    'approve.purchase_return_draft' ||
    'reject.purchase_return_draft' => 'draftId',
    'leave.approve' || 'leave.reject' => 'requestId',
    'payroll.approve' || 'payroll.reject' => 'runId',
    _ => 'entryId',
  };
  final rejecting = type.startsWith('reject.') || type.endsWith('.reject');
  return {key: 4, if (rejecting) 'reason': 'سبب اصطناعي'};
}

Future<String?> _pgUnavailable() async {
  final env = Platform.environment;
  final host = env['TEST_DB_HOST'] ?? 'localhost';
  final port = int.parse(env['TEST_DB_PORT'] ?? '55432');
  try {
    final s = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
    s.destroy();
    return null;
  } catch (_) {
    return 'PostgreSQL is not reachable at $host:$port (set TEST_DB_HOST/TEST_DB_PORT)';
  }
}

void _report(String line) => stdout.writeln('ASM1-5|$line');

Future<void> main() async {
  final commands = AdminCommands.commandPermissions;

  test('بلا قاعدة: كل أوامر الهاتف العشرة لا تُنفَّذ بالمنح المشروط وتُنفَّذ بالكامل', () {
    var condBlocked = 0, condVisible = 0, fullExec = 0;
    for (final e in commands.entries) {
      final cond = _userWith(['mobile_admin_access', e.value, 'cond:${e.value}']);
      final full = _userWith(['mobile_admin_access', e.value]);
      if (!cond.canExecute(e.value)) condBlocked++;
      if (cond.has(e.value)) condVisible++;
      if (full.canExecute(e.value)) fullExec++;
      expect(cond.canExecute(e.value), isFalse, reason: e.key);
      expect(cond.has(e.value), isTrue, reason: e.key);
      expect(full.canExecute(e.value), isTrue, reason: e.key);
    }
    _report('pure|commands=${commands.length}|codes=${commands.values.toSet().length}'
        '|conditional_blocked=$condBlocked|conditional_still_visible=$condVisible'
        '|full_executes=$fullExec');
  });

  final skipReason = await _pgUnavailable();
  group('PostgreSQL: أوامر الهاتف الإدارية', () {
    late Harness h;
    late Map<String, String> desk;
    const password = 'mobile-pass-1';

    Map<String, Object?> user(String gid, List<String> perms) => {
          'globalId': gid,
          'username': gid,
          'mobileEnabled': true,
          'mobilePasswordHash': hashPin(password, iterations: 1000),
          'permissions': perms,
          'branchScope': <int>[],
          'version': 1,
        };

    Future<Map<String, String>> pairLogin(String gid) async {
      var (st, b) = await h.call('POST', '/desktop/admin-pairing-codes',
          headers: desk, body: {'userGlobalId': gid});
      expect(st, 201, reason: '$b');
      final did = const Uuid().v4();
      (st, b) = await h.call('POST', '/manage/pair', body: {'code': b['code'], 'deviceId': did});
      expect(st, 200, reason: '$b');
      final dh = {'authorization': 'Bearer ${b['deviceToken']}', 'x-device-id': did};
      (st, b) = await h.call('POST', '/manage/login',
          headers: dh, body: {'username': gid, 'password': password});
      expect(st, 200, reason: '$b');
      return {...dh, 'x-session-token': b['sessionToken'] as String};
    }

    Future<int> count(String sql) async => (await h.db.query(sql)).first[0] as int;

    setUp(() async {
      h = await Harness.start();
      final (st, b) = await h.call('POST', '/admin/desktop-links',
          headers: {'x-admin-key': Harness.adminKey}, body: {'companyGlobalId': Demo.companyGid});
      expect(st, 201, reason: '$b');
      desk = {'authorization': 'Bearer ${b['linkSecret']}', 'x-desktop-link': b['linkId'] as String};
      await h.call('POST', '/desktop/link/signing-key',
          headers: desk, body: {'publicKey': base64Encode(List<int>.filled(32, 0))});
    });
    tearDown(() async => h.stop());

    test('المنح المشروط: الأوامر العشرة مرفوضة approval_required، لا شيء في الطابور، وسطر تدقيق لكلٍّ',
        () async {
      final codes = commands.values.toSet();
      final perms = ['mobile_admin_access', ...codes, for (final c in codes) 'cond:$c'];
      final (st0, b0) = await h.call('POST', '/desktop/users',
          headers: desk, body: {'users': [user('asm-cond', perms)]});
      expect(st0, 200, reason: '$b0');
      final s = await pairLogin('asm-cond');

      var rejected = 0;
      for (final type in commands.keys) {
        final (st, b) = await h.call('POST', '/manage/commands',
            headers: s,
            body: signedCommandBody(did: s['x-device-id']!, uid: 'asm-cond', type: type, params: _params(type)));
        expect([st, b['error']], [403, 'approval_required'], reason: type);
        if (st == 403 && b['error'] == 'approval_required') rejected++;
      }
      final queued = await count('SELECT count(*)::int FROM relay_queue');
      final audits = await count(
          "SELECT count(*)::int FROM audit_log WHERE action='admin_command_rejected' "
          "AND detail::text LIKE '%approval_required%'");
      _report('pg|conditional|commands=${commands.length}|rejected_approval_required=$rejected'
          '|queued=$queued|audit_rows=$audits');
      expect(rejected, commands.length);
      expect(queued, 0);
      expect(audits, commands.length);
    });

    test('المنح الكامل (ضابط): الأوامر العشرة مقبولة وصفّ واحد لكلٍّ في الطابور', () async {
      final codes = commands.values.toSet();
      final (st0, b0) = await h.call('POST', '/desktop/users',
          headers: desk, body: {'users': [user('asm-full', ['mobile_admin_access', ...codes])]});
      expect(st0, 200, reason: '$b0');
      final s = await pairLogin('asm-full');
      var accepted = 0;
      for (final type in commands.keys) {
        final (st, b) = await h.call('POST', '/manage/commands',
            headers: s,
            body: signedCommandBody(did: s['x-device-id']!, uid: 'asm-full', type: type, params: _params(type)));
        expect(st, anyOf(200, 201, 202), reason: '$type: $b');
        if (st >= 200 && st < 300) accepted++;
      }
      final queued = await count('SELECT count(*)::int FROM relay_queue');
      _report('pg|full|commands=${commands.length}|accepted=$accepted|queued=$queued');
      expect(accepted, commands.length);
      expect(queued, commands.length);
    });
  }, skip: skipReason, tags: ['postgres']);
}
