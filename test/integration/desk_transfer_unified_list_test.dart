// بلاغ المختبِر: «سند التحويل لا يظهر … ولا ينعكس على المخزون».
// القائمةُ الموحَّدة (دورة الموافقة + التحويل الفوريّ القديم) واختصارُ
// «اعتماد وإرسال فوراً» والأثرُ على المخزون في كلّ حالة. قاعدةٌ وخدماتٌ حقيقيّة.
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_desk_transfers.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_http.dart';
import 'package:picpos_erp/services/inventory/legacy_transfer_docs.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late WhDeskTransfers flow;
  late int rice;
  var seq = 0;

  setUp(() async {
    h = await WhHarness.create();
    flow = WhDeskTransfers(h.db);
    rice = await h.product('RICE');
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
  });
  tearDown(() => h.dispose());

  String key() => 'uni-key-${seq++}-${DateTime.now().microsecondsSinceEpoch}';

  Future<Map<String, Object?>> request(int user, {String gid = 'uni-transfer-0001'}) async {
    final out = await flow.create(user, 'desk-1', key(), {
      'globalId': gid,
      'fromWarehouseId': h.a1,
      'toWarehouseId': h.a2,
      'lines': [
        {'lineGlobalId': 'uline-$gid', 'productId': rice, 'quantity': '10'},
      ],
    });
    return (out['doc'] as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> act(int user, String action, {String gid = 'uni-transfer-0001'}) async =>
      ((await flow.act(user, 'desk-1', key(), gid, action, const {}))['doc'] as Map).cast<String, Object?>();

  Future<List<String>> movementTypes() async => [
        for (final r in await h.db
            .customSelect("SELECT movement_type FROM stock_movements WHERE reference_type = 'wh_transfer' ORDER BY id")
            .get())
          r.data['movement_type'] as String,
      ];

  Future<List<Map<String, Object?>>> unified() async => [
        ...await flow.list(h.supervisor),
        ...await loadLegacyTransferDocs(h.db),
      ];

  test('a request is listed at once with NO stock effect (what the tester saw)', () async {
    await request(h.keeper);
    final docs = await unified();
    expect(docs, hasLength(1));
    expect(docs.single['state'], 'requested');
    expect(await h.stock(rice, h.a1), 10);
    expect(await h.stock(rice, h.a2), 0);
    expect(await movementTypes(), isEmpty);
  });

  test('legacy immediate transfer appears in the SAME list and moves stock now', () async {
    await request(h.keeper);
    await h.db.transferStock(
      fromWarehouseId: h.a1,
      toWarehouseId: h.a2,
      items: [
        {'productId': rice, 'quantity': 4.0, 'costPrice': 10.0},
      ],
      notes: 'فوري',
      userId: h.keeper,
    );
    expect(await h.stock(rice, h.a1), 6);
    expect(await h.stock(rice, h.a2), 4);
    final docs = await unified();
    expect(docs, hasLength(2));
    final legacy = docs.singleWhere((d) => d['legacy'] == true);
    expect(legacy['state'], kLegacyTransferState);
    expect(legacy['warehouseId'], h.a1);
    expect(legacy['toWarehouseId'], h.a2);
    expect((legacy['lines'] as List).single['quantity'], 4.0);
    // filter by warehouse keeps both kinds
    expect(await loadLegacyTransferDocs(h.db, warehouseId: h.a2), hasLength(1));
    expect(await loadLegacyTransferDocs(h.db, warehouseId: h.b1), isEmpty);
  });

  test('approve + dispatch in one step: stock out, in transit, audited, atomic', () async {
    await request(h.keeper);
    final d = await act(h.supervisor, 'approve_dispatch');
    expect(d['state'], 'in_transit');
    expect(await h.stock(rice, h.a1), 0);
    expect(await h.stock(rice, h.a2), 0);
    expect(await movementTypes(), ['transfer_out']);
    final rows = await h.db
        .customSelect("SELECT action FROM activity_logs WHERE entity_type = 'wh_mobile_doc' ORDER BY id")
        .get();
    expect([for (final r in rows) r.data['action']], contains('wh_transfer:approve_dispatch'));
    // the receiving step still works afterwards
    final rec = await flow.act(h.supervisor2, 'desk-1', key(), 'uni-transfer-0001', 'receive', {
      'lines': [
        {'lineGlobalId': 'uline-uni-transfer-0001', 'received': '10', 'damaged': '0'},
      ],
    });
    expect((rec['doc'] as Map)['state'], 'received');
    expect(await h.stock(rice, h.a2), 10);
  });

  test('approve_dispatch is refused for a user without the approval permission', () async {
    await request(h.keeper);
    try {
      await act(h.keeper, 'approve_dispatch');
      fail('expected a WhError');
    } on WhError catch (e) {
      expect(e.code, 'permission_denied');
    }
    expect((await unified()).single['state'], 'requested');
    expect(await h.stock(rice, h.a1), 10);
  });

  test('approve_dispatch rolls back the approval when dispatch fails (no stock left)', () async {
    await request(h.keeper);
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: -10, type: 'adjustment');
    Object? err;
    try {
      await act(h.supervisor, 'approve_dispatch');
    } on WhError catch (e) {
      err = e;
    }
    expect(err, isA<WhError>());
    expect((await unified()).single['state'], 'requested', reason: 'approval must not stick');
    expect(await movementTypes(), isEmpty);
  });
}
