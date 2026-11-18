@Tags(['postgres'])
library;

import 'dart:convert';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/harness.dart';

/// S3 (admin_security_plan §5.1.3): the cloud stores the phone's Ed25519 public
/// key and its `bindProof` at pairing and lists them for the desktop. It
/// verifies NOTHING (it does not know `bind`): the desktop is the judge.
void main() {
  late Harness h;
  late Map<String, String> desk;
  final desktopKey = base64.encode(List<int>.generate(32, (i) => i));
  final phoneKey1 = base64.encode(List<int>.generate(32, (i) => 100 + i));
  final phoneKey2 = base64.encode(List<int>.generate(32, (i) => 200 + i));
  // 43 chars of unpadded base64url = a 32-byte HMAC-SHA256.
  final proof1 = base64Url.encode(List<int>.filled(32, 9)).replaceAll('=', '');
  final proof2 = base64Url.encode(List<int>.filled(32, 8)).replaceAll('=', '');
  const gid = 'u-owner';
  const password = 'mobile-pass-1';

  Future<void> pushOwner({List<String>? perms, List<int> scope = const []}) async {
    final (st, b) = await h.call('POST', '/desktop/users', headers: desk, body: {
      'users': [
        {
          'globalId': gid,
          'username': 'owner',
          'displayName': 'Owner',
          'mobileEnabled': true,
          'mobilePasswordHash': hashPin(password, iterations: 1000),
          'permissions': perms ?? ['mobile_admin_access', 'dashboard_sales_today'],
          'branchScope': scope,
          'require2fa': false,
          'version': 1,
        },
      ],
    });
    expect(st, 200, reason: '$b');
  }

  Future<String> code() async {
    final (st, b) = await h.call('POST', '/desktop/admin-pairing-codes', headers: desk, body: {'userGlobalId': gid});
    expect(st, 201, reason: '$b');
    return b['code'] as String;
  }

  Future<(int, Map<String, dynamic>)> pair(String deviceId, {Map<String, Object?> extra = const {}}) async =>
      h.call('POST', '/manage/pair', body: {
        'code': await code(),
        'deviceId': deviceId,
        'deviceName': 'Pixel',
        'appVersion': '0.2.0',
        ...extra,
      });

  Future<Map<String, dynamic>> deviceOnDesktop(String deviceId) async {
    final (st, b) = await h.call('GET', '/desktop/admin-devices', headers: desk);
    expect(st, 200, reason: '$b');
    return (b['devices'] as List).cast<Map>().firstWhere((d) => d['deviceId'] == deviceId).cast<String, dynamic>();
  }

  setUp(() async {
    h = await Harness.start();
    final (st, b) = await h.call('POST', '/admin/desktop-links',
        headers: {'x-admin-key': Harness.adminKey}, body: {'companyGlobalId': Demo.companyGid, 'name': 'HQ'});
    expect(st, 201, reason: '$b');
    desk = {'authorization': 'Bearer ${b['linkSecret']}', 'x-desktop-link': b['linkId'] as String};
    final (ks, kb) =
        await h.call('POST', '/desktop/link/signing-key', headers: desk, body: {'publicKey': desktopKey});
    expect(ks, 204, reason: '$kb');
    await pushOwner();
  });
  tearDown(() async => h.stop());

  test('pair stores the device public key and bindProof; the desktop list returns them', () async {
    final id = const Uuid().v4();
    final before = DateTime.now().millisecondsSinceEpoch;
    final (st, b) = await pair(id, extra: {'devicePublicKey': phoneKey1, 'bindProof': proof1});
    expect(st, 200, reason: '$b');
    final d = await deviceOnDesktop(id);
    expect(d['devicePublicKey'], phoneKey1);
    expect(d['deviceKeyProof'], proof1);
    expect(d['deviceKeySetAt'], greaterThanOrEqualTo(before));
  });

  test('manual pairing (key without proof) is stored with a null proof', () async {
    final id = const Uuid().v4();
    final (st, b) = await pair(id, extra: {'devicePublicKey': phoneKey1});
    expect(st, 200, reason: '$b');
    final d = await deviceOnDesktop(id);
    expect(d['devicePublicKey'], phoneKey1);
    expect(d['deviceKeyProof'], isNull);
  });

  test('a v1 client (no key at all) still pairs and lists null key fields', () async {
    final id = const Uuid().v4();
    final (st, b) = await pair(id);
    expect(st, 200, reason: '$b');
    final d = await deviceOnDesktop(id);
    expect(d['devicePublicKey'], isNull);
    expect(d['deviceKeyProof'], isNull);
    expect(d['deviceKeySetAt'], isNull);
  });

  test('structurally invalid key / proof are refused before anything is stored', () async {
    final id = const Uuid().v4();
    var (st, b) = await pair(id, extra: {'devicePublicKey': 'abc', 'bindProof': proof1});
    expect(st, 400);
    expect(b['error'], 'invalid_device_public_key');
    (st, b) = await pair(id, extra: {'devicePublicKey': 42});
    expect(st, 400);
    expect(b['error'], 'invalid_device_public_key');
    (st, b) = await pair(id, extra: {'devicePublicKey': phoneKey1, 'bindProof': 'not-a-proof'});
    expect(st, 400);
    expect(b['error'], 'invalid_bind_proof');
    (st, b) = await pair(id, extra: {'bindProof': proof1});
    expect(st, 400);
    expect(b['error'], 'invalid_bind_proof', reason: 'a proof with no key to prove');
    final (_, list) = await h.call('GET', '/desktop/admin-devices', headers: desk);
    expect(list['devices'], isEmpty);
  });

  test('re-pairing replaces the key and proof (trust is never carried over)', () async {
    final id = const Uuid().v4();
    await pair(id, extra: {'devicePublicKey': phoneKey1, 'bindProof': proof1});
    final (st, b) = await pair(id, extra: {'devicePublicKey': phoneKey2, 'bindProof': proof2});
    expect(st, 200, reason: '$b');
    var d = await deviceOnDesktop(id);
    expect(d['devicePublicKey'], phoneKey2);
    expect(d['deviceKeyProof'], proof2);
    // Re-pair without a key: the stale key must not survive.
    final (s3, b3) = await pair(id);
    expect(s3, 200, reason: '$b3');
    d = await deviceOnDesktop(id);
    expect(d['devicePublicKey'], isNull);
    expect(d['deviceKeyProof'], isNull);
  });

  test('the cloud cannot verify a proof: any well-formed value is stored as given', () async {
    // It does not hold `bind`; rejecting bad proofs is the desktop job.
    final id = const Uuid().v4();
    final (st, _) = await pair(id, extra: {'devicePublicKey': phoneKey1, 'bindProof': proof2});
    expect(st, 200);
    expect((await deviceOnDesktop(id))['deviceKeyProof'], proof2);
  });

  test('admin.devices snapshot is accepted and readable by any app user, regardless of branch scope', () async {
    await pushOwner(scope: [2]);
    final signature = 'ed25519:${base64.encode(List<int>.filled(64, 7))}';
    final (ss, sb) = await h.call('POST', '/desktop/snapshots', headers: desk, body: {
      'items': [
        {
          'kind': 'admin.devices',
          'scope': 'all',
          'asOf': DateTime.now().toUtc().toIso8601String(),
          'payload': {
            'kind': 'admin.devices',
            'scope': 'all',
            'devices': <Object?>[],
            'capabilities': ['commands.v2'],
          },
          'signature': signature,
        },
        {
          'kind': 'kpi.today',
          'scope': 'all',
          'asOf': DateTime.now().toUtc().toIso8601String(),
          'payload': {'netSales': '1.000'},
          'signature': signature,
        },
      ],
    });
    expect(ss, 200, reason: '$sb');
    expect(sb['stored'], 2);

    final deviceId = const Uuid().v4();
    final (ps, pb) = await pair(deviceId, extra: {'devicePublicKey': phoneKey1});
    expect(ps, 200, reason: '$pb');
    final dh = {'authorization': 'Bearer ${pb['deviceToken']}', 'x-device-id': deviceId};
    final (ls, lb) = await h.call('POST', '/manage/login', headers: dh, body: {'username': 'owner', 'password': password});
    expect(ls, 200, reason: '$lb');
    final (gs, gb) = await h.call('GET', '/manage/snapshots', headers: {...dh, 'x-session-token': lb['sessionToken'] as String});
    expect(gs, 200, reason: '$gb');
    final kinds = {for (final i in gb['items'] as List) '${i['kind']}@${i['scope']}'};
    expect(kinds, contains('admin.devices@all'));
    // The branch-scoped user still cannot read the all-branches KPI.
    expect(kinds, isNot(contains('kpi.today@all')));
  });
}
