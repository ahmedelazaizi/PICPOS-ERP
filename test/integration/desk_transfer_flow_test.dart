// Q10 / P8: the desktop transfer approval flow (request -> approve -> dispatch ->
// receive -> close) on the SAME documents and accounting as the phone's staged
// transfer. Real database, real services; no HTTP (see desk_transfer_routes_test).
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_desk_transfers.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_http.dart';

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

  String key() => 'desk-key-${seq++}-${DateTime.now().microsecondsSinceEpoch}';

  Future<double> git() async {
    final acc = (await h.db.getAccountByPurpose('goods_in_transit'))!;
    final r = await h.db.customSelect(
        'SELECT COALESCE(SUM(debit),0) - COALESCE(SUM(credit),0) AS b FROM journal_entry_lines WHERE account_id = ?',
        variables: [Variable<int>(acc.id)]).getSingle();
    return (r.data['b'] as num).toDouble();
  }

  Future<Map<String, Object?>> request(int user,
      {String qty = '10', String gid = 'desk-transfer-0001', int? fromLoc, int? toLoc, int? from, int? to}) async {
    final out = await flow.create(user, 'desk-1', key(), {
      'globalId': gid,
      'fromWarehouseId': from ?? h.a1,
      'toWarehouseId': to ?? h.a2,
      'fromLocationId': ?fromLoc,
      'toLocationId': ?toLoc,
      'lines': [
        {'lineGlobalId': 'dline-$gid', 'productId': rice, 'quantity': qty},
      ],
    });
    return (out['doc'] as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> act(int user, String action, {String gid = 'desk-transfer-0001', Map<String, Object?> body = const {}}) async =>
      ((await flow.act(user, 'desk-1', key(), gid, action, body))['doc'] as Map).cast<String, Object?>();

  Map<String, Object?> rcv(double ok, {double damaged = 0, String gid = 'desk-transfer-0001', int? toLoc}) => {
        'toLocationId': ?toLoc,
        'lines': [
          {'lineGlobalId': 'dline-$gid', 'received': '$ok', 'damaged': '$damaged'},
        ],
      };

  Future<WhError> refused(Future<Object?> f) async {
    try {
      await f;
    } on WhError catch (e) {
      return e;
    }
    fail('expected a WhError');
  }

  Future<List<String>> movementTypes() async => [
        for (final r in await h.db
            .customSelect("SELECT movement_type FROM stock_movements WHERE reference_type = 'wh_transfer' ORDER BY id")
            .get())
          r.data['movement_type'] as String,
      ];

  test('the approval setting defaults to ON and can be turned off', () async {
    expect(await flow.approvalEnabled(), isTrue);
    await flow.setApprovalEnabled(false);
    expect(await flow.approvalEnabled(), isFalse);
    await flow.setApprovalEnabled(true);
    expect(await flow.approvalEnabled(), isTrue);
  });

  test('full lifecycle: stock, in-transit and ledger at every step', () async {
    final d = await request(h.keeper);
    expect(d['state'], 'requested');
    expect(await h.stock(rice, h.a1), 10, reason: 'a request moves nothing');
    expect(await git(), 0);
    expect(await movementTypes(), isEmpty);

    expect((await act(h.supervisor, 'approve'))['state'], 'approved');
    expect(await h.stock(rice, h.a1), 10, reason: 'approval moves nothing');
    expect(await git(), 0);

    final dispatched = await act(h.keeper, 'dispatch');
    expect(dispatched['state'], 'in_transit');
    expect(await h.stock(rice, h.a1), 0);
    expect(await h.stock(rice, h.a2), 0, reason: 'in transit: in neither warehouse');
    expect(await git(), closeTo(100, 1e-6));

    final received = await act(h.supervisor2, 'receive', body: rcv(10));
    expect(received['state'], 'received');
    expect(await h.stock(rice, h.a1), 0);
    expect(await h.stock(rice, h.a2), 10);
    expect(await git(), closeTo(0, 1e-6));
    expect(await movementTypes(), ['transfer_out', 'transfer_in']);

    final closed = await act(h.keeper, 'close');
    expect(closed['state'], 'closed');
    expect(await h.stock(rice, h.a2), 10);
    // the phone sees the very same document
    await h.db.setSetting('wh_staged_transfers_enabled', 'true'); // the phone's own switch
    final seenByPhone = await h.call('GET', '/api/m1/wh/transfers', user: h.keeper);
    expect(seenByPhone.text, contains('desk-transfer-0001'), reason: 'same wh_mobile_docs row');
  });

  test('every transition is written to the audit log', () async {
    await request(h.keeper);
    await act(h.supervisor, 'approve');
    await act(h.keeper, 'dispatch');
    await act(h.supervisor2, 'receive', body: rcv(10));
    await act(h.keeper, 'close');
    final rows = await h.db
        .customSelect("SELECT action FROM activity_logs WHERE entity_type = 'wh_mobile_doc' ORDER BY id")
        .get();
    expect([for (final r in rows) r.data['action']],
        ['wh_transfer:create', 'wh_transfer:approve', 'wh_transfer:dispatch', 'wh_transfer:receive', 'wh_transfer:close']);
  });

  test('rejection ends the document and moves nothing', () async {
    await request(h.keeper);
    expect((await act(h.supervisor, 'reject'))['state'], 'rejected');
    expect(await h.stock(rice, h.a1), 10);
    expect(await git(), 0);
    expect((await refused(act(h.keeper, 'dispatch'))).code, 'invalid_transition');
  });

  test('cancel before dispatch returns nothing because nothing left', () async {
    await request(h.keeper);
    await act(h.supervisor, 'approve');
    expect((await act(h.keeper, 'cancel'))['state'], 'cancelled');
    expect(await h.stock(rice, h.a1), 10);
    expect(await h.stock(rice, h.a2), 0);
    expect(await git(), 0);
    expect(await movementTypes(), isEmpty);
    expect((await refused(act(h.keeper, 'dispatch'))).code, 'invalid_transition');
  });

  test('a request above the source balance is refused and nothing is stored', () async {
    final e = await refused(request(h.keeper, qty: '11'));
    expect(e.code, 'insufficient_stock');
    expect(await flow.list(h.keeper), isEmpty);
  });

  test('source = destination is refused', () async {
    expect((await refused(request(h.keeper, to: h.a1))).code, 'same_warehouse');
  });

  group('locations', () {
    late int srcBin, dstBin;
    setUp(() async {
      srcBin = await h.db.saveWarehouseLocation(warehouseId: h.a1, binCode: 'A-01');
      dstBin = await h.db.saveWarehouseLocation(warehouseId: h.a2, binCode: 'B-01');
    });

    test('a location of the other warehouse is refused (source and destination)', () async {
      expect((await refused(request(h.keeper, fromLoc: dstBin))).code, 'location_mismatch');
      expect((await refused(request(h.keeper, toLoc: srcBin))).code, 'location_mismatch');
      expect(await flow.list(h.keeper), isEmpty);
    });

    test('locations are stored on the document and stamped on both movements (bins off)', () async {
      await request(h.keeper, fromLoc: srcBin, toLoc: dstBin);
      await act(h.supervisor, 'approve');
      final d = await act(h.keeper, 'dispatch');
      expect(d['fromLocationId'], srcBin);
      expect(d['toLocationId'], dstBin);
      await act(h.supervisor2, 'receive', body: rcv(10));
      final rows = await h.db
          .customSelect("SELECT movement_type, location_id FROM stock_movements WHERE reference_type = 'wh_transfer' ORDER BY id")
          .get();
      expect([for (final r in rows) (r.data['movement_type'], r.data['location_id'])],
          [('transfer_out', srcBin), ('transfer_in', dstBin)]);
    });

    test('bins on: the source bin is the availability limit and bin stock follows the goods', () async {
      await h.db.enableWarehouseBins();
      final def = (await h.db.locationsForWarehouse(h.a1)).singleWhere((r) => r['is_default'] == 1)['id'] as int;
      await h.db.moveStockBetweenBins(fromLocationId: def, toLocationId: srcBin, productId: rice, quantity: 4);

      expect(await flow.available(rice, h.a1, srcBin), 4);
      expect(await flow.available(rice, h.a1, null), 10);
      expect((await refused(request(h.keeper, qty: '5', fromLoc: srcBin))).code, 'insufficient_stock');

      await request(h.keeper, qty: '3', fromLoc: srcBin, toLoc: dstBin);
      await act(h.supervisor, 'approve');
      await act(h.keeper, 'dispatch');
      expect(await h.db.locationStockQuantity(rice, h.a1, srcBin), 1);
      expect(await h.stock(rice, h.a1), 7);
      await act(h.supervisor2, 'receive', body: rcv(3));
      expect(await h.db.locationStockQuantity(rice, h.a2, dstBin), 3);
      expect(await h.stock(rice, h.a2), 3);
      expect(await h.db.warehouseBinDiscrepancies(), isEmpty);
    });
  });

  group('permissions and four-eyes', () {
    test('a user without inventory_transfer cannot even request', () async {
      expect((await refused(request(h.clerk))).code, 'permission_denied');
    });

    test('a clerk-level user cannot approve', () async {
      await request(h.keeper);
      expect((await refused(act(h.keeper, 'approve'))).code, 'permission_denied');
    });

    test('the maker cannot approve his own request', () async {
      await request(h.supervisor);
      expect((await refused(act(h.supervisor, 'approve'))).code, 'self_approval');
      expect((await act(h.supervisor2, 'approve'))['state'], 'approved');
    });

    test('the sender does not confirm arrival', () async {
      await request(h.keeper);
      await act(h.supervisor, 'approve');
      await act(h.supervisor2, 'dispatch');
      expect((await refused(act(h.supervisor2, 'receive', body: rcv(10)))).code, 'self_approval');
    });

    test('a system administrator may approve his own request, and it is logged', () async {
      await request(h.admin);
      expect((await act(h.admin, 'approve'))['state'], 'approved');
      final rows = await h.db.customSelect("SELECT action FROM activity_logs WHERE action = 'wh_self_approval'").get();
      expect(rows, hasLength(1));
    });

  });

  test('partial receipt: the rest stays in transit until the shortage is resolved', () async {
    await request(h.keeper);
    await act(h.supervisor, 'approve');
    await act(h.keeper, 'dispatch');
    final r = await act(h.supervisor2, 'receive', body: rcv(6));
    expect(r['state'], 'received_short');
    expect(await h.stock(rice, h.a2), 6);
    expect(await git(), closeTo(40, 1e-6), reason: '4 x 10 still in transit');

    // keeper made it, supervisor2 received it: a third person settles the shortage
    final closed = await act(h.supervisor, 'resolve', body: {'resolution': 'return_to_source'});
    expect(closed['state'], 'closed');
    expect(await h.stock(rice, h.a1), 4, reason: 'the short quantity went back to the source');
    expect(await git(), closeTo(0, 1e-6));
  });

  test('over-receipt is refused', () async {
    await request(h.keeper);
    await act(h.supervisor, 'approve');
    await act(h.keeper, 'dispatch');
    expect((await refused(act(h.supervisor2, 'receive', body: rcv(11)))).code, 'over_receipt');
    expect(await h.stock(rice, h.a2), 0);
  });

  test('dispatch is idempotent per command key', () async {
    await request(h.keeper);
    await act(h.supervisor, 'approve');
    final k = key();
    await flow.act(h.keeper, 'desk-1', k, 'desk-transfer-0001', 'dispatch', {});
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
    final again = await flow.act(h.keeper, 'desk-1', k, 'desk-transfer-0001', 'dispatch', {});
    expect(again['replayed'], isTrue);
    expect(await h.stock(rice, h.a1), 10, reason: 'moved once only');
  });

  test('a stale decision is refused', () async {
    final d = await request(h.keeper);
    await act(h.supervisor, 'approve');
    final e = await refused(act(h.supervisor2, 'reject', body: {'expectedVersion': d['version']}));
    expect(e.code, 'stale');
  });

  test('the list filters by state, warehouse and date', () async {
    await request(h.keeper);
    await request(h.keeper, gid: 'desk-transfer-0002', qty: '1');
    await act(h.supervisor, 'approve', gid: 'desk-transfer-0002');
    expect(await flow.list(h.keeper), hasLength(2));
    expect(await flow.list(h.keeper, states: ['approved']), hasLength(1));
    expect(await flow.list(h.keeper, warehouseId: h.a2), hasLength(2));
    expect(await flow.list(h.keeper, warehouseId: h.b1), isEmpty);
    expect(await flow.list(h.keeper, from: DateTime.now().add(const Duration(days: 1))), isEmpty);
    expect(await flow.list(h.keeper, to: DateTime.now().add(const Duration(days: 1))), hasLength(2));
  });
}
