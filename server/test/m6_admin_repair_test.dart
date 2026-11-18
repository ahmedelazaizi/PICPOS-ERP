@Tags(['postgres'])
library;

import 'dart:convert';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/harness.dart';

/// Review M4/M5: re-pairing a device id voids the commands queued for its old
/// pairing, and an ACTIVE device cannot be taken over by another user's code.
void main() {
  late Harness h;
  late Map<String, String> desk;
  final desktopKey = base64.encode(List<int>.generate(32, (i) => i));
  final phoneKey = base64.encode(List<int>.generate(32, (i) => 100 + i));
  const owner = 'u-owner';
  const other = 'u-other';

  Future<void> pushUsers() async {
    final (st, b) = await h.call('POST', '/desktop/users', headers: desk, body: {
      'users': [
        for (final g in [owner, other])
          {
            'globalId': g,
            'username': g,
            'displayName': g,
            'mobileEnabled': true,
            'mobilePasswordHash': hashPin('pw-$g', iterations: 1000),
            'permissions': ['mobile_admin_access', 'dashboard_sales_today'],
            'branchScope': <int>[],
            'require2fa': false,
            'version': 1,
          },
      ],
    });
    expect(st, 200, reason: '$b');
  }

  Future<(int, Map<String, dynamic>)> pair(String deviceId, String gid) async {
    final (cs, cb) = await h.call('POST', '/desktop/admin-pairing-codes', headers: desk, body: {'userGlobalId': gid});
    expect(cs, 201, reason: '$cb');
    return h.call('POST', '/manage/pair', body: {
      'code': cb['code'],
      'deviceId': deviceId,
      'deviceName': 'Pixel',
      'appVersion': '0.2.0',
      'devicePublicKey': phoneKey,
    });
  }

  setUp(() async {
    h = await Harness.start();
    final (st, b) = await h.call('POST', '/admin/desktop-links',
        headers: {'x-admin-key': Harness.adminKey}, body: {'companyGlobalId': Demo.companyGid, 'name': 'HQ'});
    expect(st, 201, reason: '$b');
    desk = {'authorization': 'Bearer ${b['linkSecret']}', 'x-desktop-link': b['linkId'] as String};
    final (ks, kb) = await h.call('POST', '/desktop/link/signing-key', headers: desk, body: {'publicKey': desktopKey});
    expect(ks, 204, reason: '$kb');
    await pushUsers();
  });
  tearDown(() async => h.stop());

  test('M5: re-pairing the same device id voids its queued commands (no false signature alarm later)', () async {
    final id = const Uuid().v4();
    expect((await pair(id, owner)).$1, 200);
    final row = (await h.db.query(
      'SELECT d.company_id, u.id, u.global_id FROM admin_devices d JOIN admin_users u ON u.id=d.user_id WHERE d.device_id=@d',
      {'d': id},
    )).single;
    final now = DateTime.now().millisecondsSinceEpoch;
    await h.db.query(
      '''INSERT INTO relay_queue(id,company_id,kind,type,params,payload_hash,user_id,user_global_id,device_id,status,created_at,expires_at)
      VALUES ('old-pairing-cmd',@c,'command','journal.approve',CAST('{"entryId":3}' AS JSONB),'h',@u,@g,@d,'queued',@n,@x)''',
      {'c': row[0], 'u': row[1], 'g': row[2], 'd': id, 'n': now, 'x': now + 86400000},
    );
    expect((await pair(id, owner)).$1, 200, reason: 'the same user may re-pair');
    final after = (await h.db.query("SELECT status, reason FROM relay_queue WHERE id='old-pairing-cmd'")).single;
    expect(after[0], 'expired');
    expect(after[1], 'device_revoked');
  });

  test('M4: another user cannot take over an active device; after an unpair they can', () async {
    final id = const Uuid().v4();
    final (s1, b1) = await pair(id, owner);
    expect(s1, 200);
    final (s2, b2) = await pair(id, other);
    expect(s2, 409, reason: '$b2');
    expect(b2['error'], 'device_owned_by_other_user');
    // The owner's pairing still works: the token was not replaced.
    final dh = {'authorization': 'Bearer ${b1['deviceToken']}', 'x-device-id': id};
    final (ls, lb) = await h.call('POST', '/manage/login', headers: dh, body: {'username': owner, 'password': 'pw-$owner'});
    expect(ls, 200, reason: '$lb');
    final (us, _) = await h.call('POST', '/manage/unpair', headers: {...dh, 'x-session-token': lb['sessionToken'] as String});
    expect(us, lessThan(300));
    expect((await pair(id, other)).$1, 200);
  });
}
