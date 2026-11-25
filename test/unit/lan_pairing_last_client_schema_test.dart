// مخطط 201 §7-ب (الشرط 3): `lan_paired_devices.last_client_schema` يُكتب من
// ترويسة `X-Client-Schema` عند كل طلب موثَّق. الهواتف لا ترسل الترويسة فلا
// يُلمس عمودها.
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_auth_middleware.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';

void main() {
  late AppDatabase db;
  late LanPairingService pairing;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.ensureLanPairingSchema();
    await db.ensureSchemaV201();
    pairing = LanPairingService.forTesting(
      db: db,
      installSecret: 'per-install-secret-with-at-least-32-bytes',
      makeCode: () => 'PAIR1234',
    );
    await pairing.initializeLegacyTransition();
    ApiAuthMiddleware.setToken('legacy-token');
    ApiAuthMiddleware.setPairingService(pairing);
  });

  tearDown(() async {
    ApiAuthMiddleware.clearPairingService();
    ApiAuthMiddleware.clearToken();
    await db.close();
  });

  Future<void> pairDevice(String id) async {
    final offer = await pairing.issuePairingCode(
        actorUserId: 1, serverHost: 'host', port: 8080);
    final r = await pairing.pair(LanPairingRequest(
      code: offer.code,
      deviceId: id,
      deviceName: 'dev $id',
      ip: '10.0.0.9',
    ));
    expect(r.status, LanPairingStatus.success);
  }

  Future<Response> call(String id, {String? schema}) {
    final handler = ApiAuthMiddleware.createMiddleware()(
        (request) async => Response.ok('ok'));
    return Future.value(handler(Request(
      'GET',
      Uri.parse('http://localhost/api/products'),
      headers: {
        'authorization': 'Bearer ${pairing.tokenForDevice(id)}',
        'x-device-id': id,
        'x-client-schema': ?schema,
      },
    )));
  }

  Future<Object?> stored(String id) async => (await db
          .customSelect(
              'SELECT last_client_schema AS s FROM lan_paired_devices '
              "WHERE device_id = '$id'")
          .getSingle())
      .data['s'];

  test('العمود الخام موجود وفارغ للجهاز المقترن حديثاً', () async {
    await pairDevice('desk-1');
    expect(await stored('desk-1'), isNull);
  });

  test('طلب موثَّق بترويسة 200 ثم 201: القيمة تتبع الأحدث', () async {
    await pairDevice('desk-1');
    expect((await call('desk-1', schema: '200')).statusCode, 200);
    expect(await stored('desk-1'), 200);
    expect((await call('desk-1', schema: '201')).statusCode, 200);
    expect(await stored('desk-1'), 201);
  });

  test('جهاز بلا ترويسة (هاتف) لا يُكتب له شيء ولا يمحو القيمة السابقة',
      () async {
    await pairDevice('phone-1');
    await call('phone-1');
    expect(await stored('phone-1'), isNull);
    await pairDevice('desk-2');
    await call('desk-2', schema: '201');
    await call('desk-2');
    expect(await stored('desk-2'), 201);
  });

  test('ترويسة غير رقمية تُتجاهل', () async {
    await pairDevice('desk-3');
    await call('desk-3', schema: 'abc');
    expect(await stored('desk-3'), isNull);
  });

  test('طلب غير موثَّق (رمز خاطئ) لا يكتب شيئاً', () async {
    await pairDevice('desk-4');
    final handler = ApiAuthMiddleware.createMiddleware()(
        (request) async => Response.ok('ok'));
    final r = await Future.value(handler(Request(
      'GET',
      Uri.parse('http://localhost/api/products'),
      headers: {
        'authorization': 'Bearer wrong-token',
        'x-device-id': 'desk-4',
        'x-client-schema': '201',
      },
    )));
    expect(r.statusCode, isNot(200));
    expect(await stored('desk-4'), isNull);
  });
}
