import 'dart:convert';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'harness.dart';
import 'signed_command.dart';

/// Shared setup of the CON-Q tests (command history and daily snapshot
/// history): a desktop link per company, mirrored app users and paired phones,
/// all through the real HTTP handler of [Harness] (its own schema per test).
class ConQFixture {
  ConQFixture(this.h);
  final Harness h;
  static const password = 'mobile-pass-1';
  static const companyBGid = '00000000-0000-4000-8000-00000000cb02';

  /// Mirrors a new company next to the demo one (like `e2e_server.dart`).
  Future<void> addCompanyB() => h.db.query(
    "INSERT INTO companies (global_id, name, currency, default_tax_rate, integrity_secret) "
    "VALUES (@g, 'Other Tenant', 'JOD', 0, 'x')",
    {'g': companyBGid},
  );

  /// Desktop link headers of [companyGid] with a (dummy) signing key set.
  Future<Map<String, String>> desktop([String? companyGid]) async {
    final (st, b) = await h.call(
      'POST',
      '/admin/desktop-links',
      headers: {'x-admin-key': Harness.adminKey},
      body: {'companyGlobalId': companyGid ?? Demo.companyGid},
    );
    expect(st, 201, reason: '$b');
    final desk = {
      'authorization': 'Bearer ${b['linkSecret']}',
      'x-desktop-link': b['linkId'] as String,
    };
    final (ks, kb) = await h.call(
      'POST',
      '/desktop/link/signing-key',
      headers: desk,
      body: {'publicKey': base64Encode(List<int>.filled(32, 0))},
    );
    expect(ks, 204, reason: '$kb');
    return desk;
  }

  static const defaultPermissions = [
    'mobile_admin_access',
    'sales_return_approve',
    'dashboard_sales_today',
    'dashboard_profit',
  ];

  Map<String, Object?> userRow(
    String gid,
    String name, {
    List<String> permissions = defaultPermissions,
    List<int> branchScope = const [],
  }) => {
    'globalId': gid,
    'username': name,
    'mobileEnabled': true,
    'mobilePasswordHash': hashPin(password, iterations: 1000),
    'permissions': permissions,
    'branchScope': branchScope,
    'version': 1,
  };

  /// Pushes [gid] from the desktop, pairs a brand-new device and logs in.
  /// Returns the phone headers (device auth + session token).
  Future<Map<String, String>> phone(
    Map<String, String> desk,
    String gid,
    String name, {
    List<String> permissions = defaultPermissions,
    List<int> branchScope = const [],
    String? deviceId,
  }) async {
    var (st, b) = await h.call(
      'POST',
      '/desktop/users',
      headers: desk,
      body: {
        'users': [
          userRow(gid, name, permissions: permissions, branchScope: branchScope),
        ],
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
    final did = deviceId ?? const Uuid().v4();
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

  /// A real signed-command POST; returns the command id.
  Future<String> send(
    Map<String, String> s,
    String uid,
    String type,
    Map<String, Object?> params,
  ) async {
    final body = signedCommandBody(
      did: s['x-device-id']!,
      uid: uid,
      type: type,
      params: params,
    );
    final (st, b) = await h.call('POST', '/manage/commands', headers: s, body: body);
    expect(st, 202, reason: '$b');
    return (body['envelope'] as Map)['id'] as String;
  }

  /// The desktop takes the queue and reports [results] (`/desktop/relay/*`).
  Future<void> desktopTakes(Map<String, String> desk) async {
    final (st, b) = await h.call('GET', '/desktop/relay/next?waitMs=0', headers: desk);
    expect(st, 200, reason: '$b');
  }

  Future<void> desktopReports(
    Map<String, String> desk,
    List<Map<String, Object?>> results,
  ) async {
    final (st, b) = await h.call(
      'POST',
      '/desktop/relay/results',
      headers: desk,
      body: {'results': results},
    );
    expect(st, 200, reason: '$b');
  }

  Future<(int, Map<String, dynamic>)> history(
    Map<String, String> s, [
    String query = '',
  ]) => h.call('GET', '/manage/commands$query', headers: s);

  /// Inserts a queue row directly (bulk/pagination tests); same columns the
  /// cloud writes on POST /manage/commands.
  Future<void> insertRow({
    required int companyId,
    required int userId,
    required String userGid,
    required String deviceId,
    required int createdAt,
    String type = 'approve.sales_return_draft',
    String status = 'queued',
  }) => h.db.query(
    '''INSERT INTO relay_queue
    (id,company_id,kind,type,params,payload_hash,user_id,user_global_id,device_id,status,created_at,expires_at)
    VALUES (@id,@c,'command',@t,CAST(@p AS JSONB),@h,@u,@g,@d,@s,@n,@x)''',
    {
      'id': randomCommandId(),
      'c': companyId,
      't': type,
      'p': jsonEncode({'draftId': createdAt}),
      'h': randomCommandId(),
      'u': userId,
      'g': userGid,
      'd': deviceId,
      's': status,
      'n': createdAt,
      'x': createdAt + const Duration(days: 7).inMilliseconds,
    },
  );

  /// `(company pk, user pk)` of an app user by global id.
  Future<(int, int)> userKeys(String gid) async {
    final r = await h.db.query(
      'SELECT company_id,id FROM admin_users WHERE global_id=@g',
      {'g': gid},
    );
    return (r.first[0] as int, r.first[1] as int);
  }
}
