// «قيد الطريق» في أرصدة المخزون + سندات التحويل بكلّ حالاتها لمستودع/صنف.
// قاعدةٌ حقيقيّة وخدماتٌ حقيقيّة (نفس عدّة desk_transfer_flow_test).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/desk_transfer_provider.dart';
import 'package:picpos_erp/data/providers/in_transit_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/transfer_docs_for_providers.dart';
import 'package:picpos_erp/data/repositories/in_transit_stock_repository.dart';
import 'package:picpos_erp/presentation/inventory_picpos/widgets/in_transit_stock_indicator.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_docs_panel.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_desk_transfers.dart';
import 'package:picpos_erp/services/inventory/desk_transfer_gateway.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  // كلُّ اختبارٍ يبني قاعدةً حقيقيّةً ويمرّ بدورة التحويل — أبطأُ من الافتراضيّ.
  late WhHarness h;
  late WhDeskTransfers flow;
  late int rice;
  late int beans;
  var seq = 0;

  setUp(() async {
    h = await WhHarness.create();
    flow = WhDeskTransfers(h.db);
    rice = await h.product('RICE');
    beans = await h.product('BEANS');
    await h.db.adjustStock(
        productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
    await h.db.adjustStock(
        productId: beans, warehouseId: h.a1, quantity: 5, type: 'purchase', unitCost: 4);
  });
  tearDown(() => h.dispose());

  String key() => 'it-key-${seq++}-${DateTime.now().microsecondsSinceEpoch}';

  Future<void> request({String gid = 'it-transfer-1', String qty = '10', int? product}) =>
      flow.create(h.keeper, 'desk-1', key(), {
        'globalId': gid,
        'fromWarehouseId': h.a1,
        'toWarehouseId': h.a2,
        'lines': [
          {'lineGlobalId': 'l-$gid', 'productId': product ?? rice, 'quantity': qty},
        ],
      });

  Future<void> act(int user, String action,
          {String gid = 'it-transfer-1', Map<String, Object?> body = const {}}) =>
      flow.act(user, 'desk-1', key(), gid, action, body);

  Map<String, Object?> rcv(double ok, {String gid = 'it-transfer-1'}) => {
        'lines': [
          {'lineGlobalId': 'l-$gid', 'received': '$ok', 'damaged': '0'},
        ],
      };

  Future<Map<int, double>> inTransit([int? wh]) =>
      loadInTransitByProduct(h.db, warehouseId: wh ?? h.a1);

  group('loadInTransitByProduct', () {
    test('nothing before dispatch (requested / approved)', () async {
      await request();
      expect(await inTransit(), isEmpty);
      await act(h.supervisor, 'approve');
      expect(await inTransit(), isEmpty);
    });

    test('quantity appears after dispatch, only on the SOURCE side, and is '
        'cleared after a full receipt', () async {
      await request();
      await act(h.supervisor, 'approve');
      await act(h.keeper, 'dispatch');
      expect(await inTransit(h.a1), {rice: 10.0});
      expect(await inTransit(h.a2), isEmpty, reason: 'destination side');
      expect(await inTransit(null), {rice: 10.0}, reason: 'all warehouses');

      await act(h.supervisor2, 'receive', body: rcv(10));
      expect(await inTransit(h.a1), isEmpty);
    });

    test('short receipt keeps only the shortage in transit until resolved',
        () async {
      await request();
      await act(h.supervisor, 'approve');
      await act(h.keeper, 'dispatch');
      await act(h.supervisor2, 'receive', body: rcv(6));
      expect(await inTransit(), {rice: 4.0});
      await act(h.supervisor, 'resolve', body: {'resolution': 'return_to_source'});
      expect(await inTransit(), isEmpty);
    });

    test('sums several documents per product in one grouped read', () async {
      await request(gid: 'it-transfer-a', qty: '4');
      await request(gid: 'it-transfer-b', qty: '3');
      await request(gid: 'it-transfer-c', qty: '2', product: beans);
      for (final g in ['it-transfer-a', 'it-transfer-b', 'it-transfer-c']) {
        await act(h.supervisor, 'approve', gid: g);
        await act(h.keeper, 'dispatch', gid: g);
      }
      expect(await inTransit(), {rice: 7.0, beans: 2.0});
    });
  });

  group('transferDocsForProvider — every state', () {
    test('lists requested → in_transit → received → closed for warehouse and item',
        () async {
      Future<List<String>> states(int? wh, int? product) async {
        final c = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(h.db),
          deskTransferGatewayProvider.overrideWithValue(LocalDeskTransferGateway(h.db, () => h.keeper)),
        ]);
        final sub = c.listen(
            transferDocsForProvider((warehouseId: wh, productId: product)), (_, _) {});
        addTearDown(c.dispose);
        final d = await c.read(
            transferDocsForProvider((warehouseId: wh, productId: product)).future);
        sub.close();
        return [for (final x in d) '${x['state']}'];
      }


      await request();
      expect(await states(h.a1, rice), ['requested']);
      await act(h.supervisor, 'approve');
      expect(await states(h.a1, rice), ['approved']);
      await act(h.keeper, 'dispatch');
      expect(await states(h.a1, rice), ['in_transit']);
      expect(await states(h.a2, rice), ['in_transit'], reason: 'destination warehouse sees it too');
      expect(await states(h.a1, beans), isEmpty, reason: 'other item');
      await act(h.supervisor2, 'receive', body: rcv(10));
      expect(await states(h.a1, null), ['received']);
      await act(h.keeper, 'close');
      expect(await states(h.a1, rice), ['closed']);
    });

    test('rejected and cancelled documents are listed too', () async {
      await request(gid: 'it-transfer-r');
      await act(h.supervisor, 'reject', gid: 'it-transfer-r');
      await request(gid: 'it-transfer-c');
      await act(h.supervisor, 'approve', gid: 'it-transfer-c');
      await act(h.keeper, 'cancel', gid: 'it-transfer-c');
      final c = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(h.db),
          deskTransferGatewayProvider.overrideWithValue(LocalDeskTransferGateway(h.db, () => h.keeper)),
        ]);
      addTearDown(c.dispose);
      c.listen(transferDocsForProvider((warehouseId: h.a1, productId: rice)), (_, _) {});
      final d = await c.read(
          transferDocsForProvider((warehouseId: h.a1, productId: rice)).future);
      expect({for (final x in d) '${x['state']}'}, {'rejected', 'cancelled'});
    });
  });

  group('widgets', () {
    testWidgets('InTransitChip shows the quantity', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: InTransitChip(quantity: 7)),
      ));
      expect(find.byKey(const Key('in_transit_chip')), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
    });

    testWidgets('StockCellWithInTransit: chip only for products in transit',
        (tester) async {
      Future<void> pump(int productId) => tester.pumpWidget(ProviderScope(
            overrides: [
              inTransitByProductProvider
                  .overrideWith((ref, wh) async => {1: 4.0}),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: StockCellWithInTransit(
                    productId: productId, child: const Text('cell')),
              ),
            ),
          ));
      await pump(1);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('in_transit_chip')), findsOneWidget);
      expect(find.text('cell'), findsOneWidget);
      await pump(2);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('in_transit_chip')), findsNothing);
      expect(find.text('cell'), findsOneWidget);
    });

    testWidgets('TransferDocsPanel shows state chips and the stock-effect text',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          transferDocsForProvider.overrideWith((ref, q) async => [
                {
                  'globalId': 'g1',
                  'bondNumber': 'T-1',
                  'state': 'in_transit',
                  'warehouseId': 1,
                  'toWarehouseId': 2,
                  'createdAt': DateTime(2026, 1, 1).millisecondsSinceEpoch,
                  'lines': [
                    {'productId': 9, 'quantity': '3'}
                  ],
                },
                {
                  'globalId': 'g2',
                  'state': 'rejected',
                  'warehouseId': 1,
                  'toWarehouseId': 2,
                  'createdAt': 1,
                  'lines': const [],
                },
              ]),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TransferDocsPanel(warehouseId: 1)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('transfer_state_chip_in_transit')), findsOneWidget);
      expect(find.byKey(const Key('transfer_state_chip_rejected')), findsOneWidget);
      expect(find.textContaining('قيد الطريق'), findsWidgets);
      expect(find.textContaining('لم يتحرّك أي مخزون'), findsOneWidget);
    });
  });
}
