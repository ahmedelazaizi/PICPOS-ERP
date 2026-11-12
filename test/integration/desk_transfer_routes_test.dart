// Q10: the desktop routes of the transfer approval flow
// (/api/m1/wh/desk/transfers*) through the real router and device middleware.
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int rice;

  setUp(() async {
    h = await WhHarness.create();
    await h.pairKind('desk-pos', 'pos');
    rice = await h.product('RICE');
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
  });
  tearDown(() => h.dispose());

  Future<WhReply> desk(String method, String path, int user, {Object? body, String device = 'desk-pos'}) =>
      h.call(method, '/api/m1/wh/desk/transfers$path', user: user, body: body, device: device);

  Map<String, Object?> req(String gid) => {
        'globalId': gid,
        'fromWarehouseId': h.a1,
        'toWarehouseId': h.a2,
        'lines': [
          {'lineGlobalId': 'l-$gid', 'productId': rice, 'quantity': '10'},
        ],
      };

  test('a paired phone is refused on the desk routes', () async {
    final r = await desk('GET', '', h.keeper, device: 'wh-A');
    expect(r.status, 403);
    expect(r.error, 'device_scope');
  });

  test('desktop session: request -> approve -> dispatch -> receive over HTTP', () async {
    final c = await desk('POST', '', h.keeper, body: req('route-transfer-1'));
    expect(c.status, 200, reason: c.text);
    expect((c.json['doc'] as Map)['state'], 'requested');
    expect((await desk('POST', '/route-transfer-1/approve', h.supervisor, body: {})).status, 200);
    expect((await desk('POST', '/route-transfer-1/dispatch', h.keeper, body: {})).status, 200);
    expect(await h.stock(rice, h.a1), 0);
    final rc = await desk('POST', '/route-transfer-1/receive', h.supervisor2, body: {
      'lines': [
        {'lineGlobalId': 'l-route-transfer-1', 'received': '10', 'damaged': '0'},
      ],
    });
    expect(rc.status, 200, reason: rc.text);
    expect(await h.stock(rice, h.a2), 10);
    final list = await desk('GET', '?state=received', h.keeper);
    expect((list.json['docs'] as List), hasLength(1));
  });

  test('refusals keep their stable code over HTTP', () async {
    await desk('POST', '', h.supervisor, body: req('route-transfer-2'));
    final self = await desk('POST', '/route-transfer-2/approve', h.supervisor, body: {});
    expect(self.status, 403);
    expect(self.error, 'self_approval');
    final denied = await desk('POST', '/route-transfer-2/approve', h.keeper, body: {});
    expect(denied.status, 403);
    final unknown = await desk('POST', '/route-transfer-2/explode', h.supervisor2, body: {});
    expect(unknown.status, 400);
  });
}
