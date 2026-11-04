// Integration review 2026-11-04: a change written by one paired device reaches
// another paired device through the host API (write endpoint -> host SQLite ->
// GET /api/sync/pull watermark delta), over a real loopback socket.
//
// The pull is driven the way DeltaPullService drives it
// (lib/services/delta_pull_service.dart:655-773): the next `since` is the
// `serverTime` (epoch seconds) of the previous successful pull.
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/kitchen_repository_impl.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late HostFixture fx;
  late String base;
  final devices = <LanDevice>[];

  setUp(() async {
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    base = await host.serve();
  });

  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  Future<LanDevice> signedInClient(String id) async {
    final offer = await host.issue(kind: 'client', branchId: fx.branch1);
    final d = LanDevice(host.overHttp(base), id, rolesFrom: host.db);
    devices.add(d);
    expect((await d.pair(offer.code)).status, 200);
    expect((await d.login('admin', kHostAdminPw)).status, 200);
    return d;
  }

  Future<({List<Map<String, dynamic>> rows, int? serverTime})> pull(
    LanDevice d,
    String table,
    int? since,
  ) async {
    final r = await d.get(
      '/api/sync/pull?table=$table${since == null ? '' : '&since=$since'}',
    );
    expect(r.status, 200, reason: '$r');
    return (
      rows: (r.json['rows'] as List).cast<Map<String, dynamic>>(),
      serverTime: r.json['serverTime'] as int?,
    );
  }

  /// Waits until the wall clock is just past a second boundary so the steps
  /// that follow land inside one epoch second.
  Future<void> alignToSecondStart() async {
    final ms = DateTime.now().millisecondsSinceEpoch % 1000;
    await Future<void>.delayed(Duration(milliseconds: 1000 - ms + 5));
  }

  test('a product created on device A is stored once on the host and served to '
      'device B, with A\'s globalId, by a first (full) pull', () async {
    final a = await signedInClient('desk-A');
    final b = await signedInClient('desk-B');
    final body = {
      'code': 'SYNC-A-1',
      'name': 'صنف من الجهاز أ',
      'salePrice': 7.5,
      'globalId': 'f3b0c4a2-0000-4000-8000-00000000a001',
    };
    final created = await a.post('/api/products', body);
    expect(created.status, 200, reason: '$created');
    // A retry of the same write (offline outbox replay) is idempotent.
    final replay = await a.post('/api/products', body);
    expect(replay.json['serverId'], created.json['serverId']);

    final full = await pull(b, 'products', null);
    final hit = full.rows.where((r) => r['code'] == 'SYNC-A-1').toList();
    expect(hit, hasLength(1));
    expect(hit.single['sale_price'], 7.5);
    expect(hit.single['global_id'], 'f3b0c4a2-0000-4000-8000-00000000a001');
  });

  test(
    'a product created on device A arrives in device B\'s next delta pull',
    () async {
      final a = await signedInClient('desk-A');
      final b = await signedInClient('desk-B');
      final w0 = (await pull(b, 'products', null)).serverTime!;
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        (await a.post('/api/products', {
          'code': 'SYNC-A-2',
          'name': 'ب',
        })).status,
        200,
      );

      final stamped = (await pull(
        b,
        'products',
        null,
      )).rows.singleWhere((r) => r['code'] == 'SYNC-A-2')['last_modified_at'];
      final delta = await pull(b, 'products', w0);
      expect(
        delta.rows.where((r) => r['code'] == 'SYNC-A-2'),
        hasLength(1),
        reason: 'last_modified_at on the host = $stamped',
      );
    },
    skip:
        'DEFECT INT-03 (2026-11-04 review): on a SQLite host nothing stamps '
        'last_modified_at on INSERT (no insert trigger: database_pg_sync_infra.dart:16; '
        'insertProduct product_crud_dao.dart:479-524), while /api/sync/pull '
        'filters `last_modified_at IS NOT NULL AND > since` '
        '(api_get_sync_pull.dart:159-161). Run with --run-skipped.',
  );

  test(
    'a row stamped in the same second as the reader\'s watermark is still '
    'delivered by the next delta pull',
    () async {
      final a = await signedInClient('desk-A');
      final b = await signedInClient('desk-B');
      await alignToSecondStart();
      final w0 = (await pull(b, 'products', null)).serverTime!;
      expect(
        (await a.post('/api/products', {
          'code': 'SYNC-RACE-1',
          'name': 'ج',
        })).status,
        200,
      );
      // Stamp exactly as the PostgreSQL BEFORE INSERT trigger does (epoch
      // seconds of "now"; database_pg_sync_infra.dart:289-294).
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(nowSec, w0, reason: 'precondition: same second as the watermark');
      await host.db.customStatement(
        'UPDATE products SET last_modified_at = ? WHERE code = ?',
        [nowSec, 'SYNC-RACE-1'],
      );

      final delta = await pull(b, 'products', w0);
      expect(delta.rows.where((r) => r['code'] == 'SYNC-RACE-1'), hasLength(1));
    },
    skip:
        'DEFECT INT-05 (2026-11-04 review): the watermark is the second-granular '
        'serverTime taken after the query (api_get_sync_pull.dart:375-376) and '
        'the filter is strict `> since` (:160); DeltaPullService saves it as-is '
        '(delta_pull_service.dart:705, :773). Run with --run-skipped.',
  );

  group('kitchen work orders (KDS) reach a remote device', () {
    Future<int> sendToKitchen() async {
      final productId = await host.db.insertProduct(
        ProductsCompanion.insert(code: 'KDS-1', name: 'برجر'),
      );
      return KitchenRepositoryImpl(host.db).createWorkOrder(
        orderNumber: 'WO04-001',
        items: [
          WorkOrderItemData(
            productId: productId,
            productName: 'برجر',
            quantity: 2,
          ),
        ],
        station: 'grill',
        customerName: 'طاولة 4',
      );
    }

    test('a first (full) pull of work_orders carries a new order to another '
        'signed-in device', () async {
      final kds = await signedInClient('kds-1');
      final id = await sendToKitchen();

      final orders = await pull(kds, 'work_orders', null);
      final order = orders.rows.singleWhere((r) => r['id'] == id);
      expect(order['status'], 'pending');
      expect(order['station'], 'grill');
      final items = await pull(kds, 'work_order_items', null);
      expect(items.rows.where((r) => r['work_order_id'] == id), hasLength(1));
    });

    test(
      'a new order reaches the remote device through the watermark delta',
      () async {
        final kds = await signedInClient('kds-1');
        final w0 = (await pull(kds, 'work_orders', null)).serverTime!;
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        final id = await sendToKitchen();

        final delta = await pull(kds, 'work_orders', w0);
        expect(
          delta.rows.where((r) => r['id'] == id),
          hasLength(1),
          reason: 'rows=${delta.rows}',
        );
      },
      skip:
          'DEFECT INT-03 (2026-11-04 review): same root cause for work_orders - '
          'KitchenDao.createWorkOrder does not set last_modified_at '
          '(kitchen_dao.dart:26-37) and SQLite has no insert trigger. '
          'Run with --run-skipped.',
    );
  });
}
