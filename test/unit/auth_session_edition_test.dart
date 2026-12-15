// LITE-3 د-2: الجلسةُ تحمل الإصدارَ الفعليَّ والوحدات المحجوبة. الخادمُ الحقيقيُّ
// (LAN + SQLite) عبر المقبس: `POST /api/auth/session` و`GET /api/m1/wh/session`
// و`policy` في `GET /api/m1/pos/bootstrap`. الحقولُ القديمةُ باقيةٌ كما هي
// (توافقٌ عكسيٌّ كامل)، والإصدارُ لا يُقرأ من الطلب أبداً.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/services/api/edition_route_gate.dart';

import '../helpers/lan_host_harness.dart';

// بصمةُ شهادةٍ شكليّة: إقرانُ المستودع يشترط TLS.
const _fingerprint =
    'aa11bb22cc33dd44ee55ff6600778899aa11bb22cc33dd44ee55ff6600778899';

void main() {
  late LanHost host;
  late HostFixture fx;
  late String base;
  final devices = <LanDevice>[];

  setUp(() async {
    EffectiveEdition.debugOverride = null;
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    // إقرانُ جهاز POS يشترط أن يكون للفرع رمز.
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fx.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    base = await host.serve();
  });

  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    EffectiveEdition.debugOverride = null;
    await host.close();
  });

  Future<LanDevice> paired(String id, String kind) async {
    final d = LanDevice(host.overHttp(base), id, rolesFrom: host.db);
    devices.add(d);
    final offer = await host.issue(
        kind: kind,
        branchId: fx.branch1,
        fingerprint: kind == 'warehouse' ? _fingerprint : null);
    expect((await d.pair(offer.code, kind: kind, branchId: fx.branch1)).status,
        200);
    return d;
  }

  void expectLite(Map<String, dynamic> j) {
    expect(j['edition_effective'], 'lite');
    expect(j['edition_blocked_modules'], kLiteBlockedModules);
    expect(j['edition_blocked_modules'], hasLength(4));
  }

  void expectFull(Map<String, dynamic> j) {
    expect(j['edition_effective'], 'full');
    expect(j['edition_blocked_modules'], isEmpty);
  }

  group('POST /api/auth/session', () {
    test('lite: الحقولُ القديمةُ كما هي + الإصدارُ والقائمة', () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('s-lite', 'pos');
      final r = await d.login('admin', kHostAdminPw);
      expect(r.status, 200, reason: '$r');
      expect(r.json['token'], isA<String>());
      expect(r.json['userId'], isA<int>());
      expect(r.json['expiresInMs'], isA<int>());
      expectLite(r.json);
      expect(d.session, r.json['token']);
    });

    test('full: full وقائمةٌ فارغة، والقديمةُ كما هي', () async {
      EffectiveEdition.debugOverride = 'full';
      final d = await paired('s-full', 'pos');
      final r = await d.login('admin', kHostAdminPw);
      expect(r.status, 200, reason: '$r');
      expect(r.json['token'], isA<String>());
      expect(r.json['userId'], isA<int>());
      expect(r.json['expiresInMs'], isA<int>());
      expectFull(r.json);
    });

    test('كلمةُ مرورٍ خاطئة: 401 بلا حقول إصدار ولا رمز', () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('s-bad', 'pos');
      final r = await d.login('admin', 'WRONG-pw');
      expect(r.status, 401);
      expect(r.json.containsKey('token'), isFalse);
      expect(r.json.containsKey('edition_effective'), isFalse);
      expect(r.json.containsKey('edition_blocked_modules'), isFalse);
    });

    test('الإصدارُ لا يُقرأ من الطلب (جسم/رأس/استعلام)', () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('s-forge', 'pos');
      final r = await d.transport(
        'POST',
        '/api/auth/session?edition=full&edition_effective=full',
        {...d.headers(withSession: false), 'x-edition': 'full'},
        '{"username":"admin","password":"$kHostAdminPw",'
            '"edition":"full","edition_effective":"full",'
            '"edition_blocked_modules":[]}',
      );
      expect(r.status, 200, reason: '$r');
      expectLite(r.json);
    });
  });

  group('GET /api/m1/wh/session', () {
    test('lite: الحقلان إضافةً إلى user/device/permissions/warehouses',
        () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('w-lite', 'warehouse');
      expect((await d.login('admin', kHostAdminPw)).status, 200);
      final r = await d.get('/api/m1/wh/session');
      expect(r.status, 200, reason: '$r');
      for (final k in ['user', 'device', 'permissions', 'warehouses', 'serverTime']) {
        expect(r.json.containsKey(k), isTrue, reason: 'فُقد الحقل القديم $k');
      }
      expectLite(r.json);
    });

    test('full: قائمةٌ فارغة', () async {
      EffectiveEdition.debugOverride = 'full';
      final d = await paired('w-full', 'warehouse');
      expect((await d.login('admin', kHostAdminPw)).status, 200);
      final r = await d.get('/api/m1/wh/session');
      expect(r.status, 200, reason: '$r');
      expect(r.json['permissions'], isA<List>());
      expectFull(r.json);
    });

    test('الإصدارُ لا يُقرأ من الاستعلام', () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('w-forge', 'warehouse');
      expect((await d.login('admin', kHostAdminPw)).status, 200);
      final r = await d
          .get('/api/m1/wh/session?edition=full&edition_effective=full');
      expect(r.status, 200, reason: '$r');
      expectLite(r.json);
    });
  });

  group('policy في GET /api/m1/pos/bootstrap', () {
    test('lite: الحقلان داخل policy والمفاتيحُ القديمةُ باقية', () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('p-lite', 'pos');
      expect((await d.login('admin', kHostAdminPw)).status, 200);
      final r = await d.get('/api/m1/pos/bootstrap?pageSize=5');
      expect(r.status, 200, reason: '$r');
      final policy = r.json['policy'] as Map<String, dynamic>;
      expect(policy['serverEnforced'], isTrue);
      for (final k in ['terminalId', 'permissions', 'customers', 'decimals',
          'pricesIncludeTax', 'canEditPrice', 'canDiscount', 'canManageHolds']) {
        expect(policy.containsKey(k), isTrue, reason: 'فُقد الحقل القديم $k');
      }
      expectLite(policy);
      expect(r.json.containsKey('edition_effective'), isFalse,
          reason: 'الحقلان داخل policy فقط');
    });

    test('full: قائمةٌ فارغة داخل policy', () async {
      EffectiveEdition.debugOverride = 'full';
      final d = await paired('p-full', 'pos');
      expect((await d.login('admin', kHostAdminPw)).status, 200);
      final r = await d.get('/api/m1/pos/bootstrap?pageSize=5');
      expect(r.status, 200, reason: '$r');
      expectFull(r.json['policy'] as Map<String, dynamic>);
    });

    test('الإصدارُ لا يُقرأ من الاستعلام', () async {
      EffectiveEdition.debugOverride = 'lite';
      final d = await paired('p-forge', 'pos');
      expect((await d.login('admin', kHostAdminPw)).status, 200);
      final r = await d.get(
          '/api/m1/pos/bootstrap?pageSize=5&edition=full&edition_effective=full');
      expect(r.status, 200, reason: '$r');
      expectLite(r.json['policy'] as Map<String, dynamic>);
    });
  });
}