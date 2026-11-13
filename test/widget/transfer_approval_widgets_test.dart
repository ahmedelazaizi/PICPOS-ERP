// Q10 / P8 widgets: status bar, endpoint panels (warehouse + location), goods
// table and the permission gating of the document actions. RTL; 1024/1366/1920.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/desk_transfer_provider.dart';
import 'package:picpos_erp/services/inventory/desk_transfer_gateway.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_actions.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_endpoint_panel.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_goods_table.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_status_bar.dart';

Widget _app(Widget child, {List<Override> overrides = const []}) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('ar'),
        home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: child))),
      ),
    );

Future<void> _size(WidgetTester t, double w) async {
  t.view.physicalSize = Size(w, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Map<String, Object?> _doc(String state, {int createdBy = 1}) => {
      'globalId': 'g-1',
      'state': state,
      'version': 1,
      'createdBy': createdBy,
      'lines': [
        {'productId': 7, 'productName': 'Rice', 'quantity': '10', 'received': '6', 'short': '4', 'lots': ['B1']},
      ],
    };

void main() {
  group('status bar', () {
    test('state -> step mapping', () {
      expect(transferStepOf('draft'), -1);
      expect(transferStepOf('requested'), 0);
      expect(transferStepOf('approved'), 1);
      expect(transferStepOf('in_transit'), 2);
      expect(transferStepOf('received_short'), 3);
      expect(transferStepOf('closed'), 4);
      expect(transferStepOf('rejected'), 0);
    });

    for (final w in [1024.0, 1366.0, 1920.0]) {
      testWidgets('five steps in order, no overflow at ${w.toInt()}', (t) async {
        await _size(t, w);
        await t.pumpWidget(_app(const TransferStatusBar(state: 'in_transit')));
        for (final s in ['طلب تحويل', 'اعتماد', 'قيد الطريق', 'استلام', 'إغلاق']) {
          expect(find.text(s), findsOneWidget);
        }
        // RTL: the first step sits to the RIGHT of the last one
        expect(t.getCenter(find.text('طلب تحويل')).dx, greaterThan(t.getCenter(find.text('إغلاق')).dx));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('a rejected document shows its reason instead of the first step', (t) async {
      await _size(t, 1024);
      await t.pumpWidget(_app(const TransferStatusBar(state: 'rejected')));
      expect(find.text('مرفوض'), findsOneWidget);
      expect(find.text('طلب تحويل'), findsNothing);
    });
  });

  group('endpoint panels', () {
    final gateway = _FakeGateway();
    for (final w in [1024.0, 1366.0, 1920.0]) {
      testWidgets('source and destination panels fit at ${w.toInt()}', (t) async {
        await _size(t, w);
        int? loc;
        await t.pumpWidget(_app(
          StatefulBuilder(
            builder: (context, set) => Row(children: [
              Expanded(
                child: TransferEndpointPanel(
                  isSource: true,
                  warehouses: const AsyncData([(id: 1, name: 'Main'), (id: 2, name: 'Second')]),
                  warehouseId: 1,
                  locationId: loc,
                  onWarehouse: (_) {},
                  onLocation: (v) => set(() => loc = v),
                ),
              ),
              Expanded(
                child: TransferEndpointPanel(
                  isSource: false,
                  warehouses: const AsyncData([(id: 1, name: 'Main'), (id: 2, name: 'Second')]),
                  warehouseId: 2,
                  locationId: null,
                  onWarehouse: (_) {},
                  onLocation: (_) {},
                ),
              ),
            ]),
          ),
          overrides: [deskTransferGatewayProvider.overrideWithValue(gateway)],
        ));
        await t.pumpAndSettle();
        expect(find.text('موقع الإرسال'), findsOneWidget);
        expect(find.text('موقع الاستلام'), findsOneWidget);
        expect(find.text('بدون موقع'), findsNWidgets(2), reason: 'default = no location on both sides');
        expect(t.takeException(), isNull);
      });
    }

    testWidgets("the location list is the chosen warehouse's tree and selecting stores it", (t) async {
      await _size(t, 1366);
      int? picked;
      await t.pumpWidget(_app(
        StatefulBuilder(
          builder: (context, set) => TransferEndpointPanel(
            isSource: true,
            warehouses: const AsyncData([(id: 1, name: 'Main')]),
            warehouseId: 1,
            locationId: picked,
            onWarehouse: (_) {},
            onLocation: (v) => set(() => picked = v),
          ),
        ),
        overrides: [deskTransferGatewayProvider.overrideWithValue(gateway)],
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('src-loc-1-null')));
      await t.pumpAndSettle();
      expect(find.text('A-01').last, findsOneWidget);
      expect(find.textContaining('A-01-1 — shelf').last, findsOneWidget);
      await t.tap(find.text('A-01').last);
      await t.pumpAndSettle();
      expect(picked, 10);
    });
  });

  group('goods table', () {
    testWidgets('shows the owner image columns and flags quantity above available', (t) async {
      await _size(t, 1024);
      final rows = [TransferGoodsRow(productId: 7, name: 'Rice', quantity: 12, available: 10, lot: 'B1', inTransit: 3, received: 2)];
      await t.pumpWidget(_app(SizedBox(height: 400, child: TransferGoodsTable(rows: rows, editable: true))));
      for (final c in ['الصنف', 'الدفعة / التشغيلة', 'المتاح بالمصدر', 'الكمية المحولة', 'قيد الطريق', 'المستلم']) {
        expect(find.text(c), findsOneWidget);
      }
      expect(find.text('أكبر من المتاح'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('editing the quantity reports the index and value', (t) async {
      await _size(t, 1366);
      final rows = [TransferGoodsRow(productId: 7, name: 'Rice', quantity: 1, available: 10)];
      (int, double)? got;
      await t.pumpWidget(_app(SizedBox(
        height: 300,
        child: TransferGoodsTable(rows: rows, editable: true, onQty: (i, q) => got = (i, q)),
      )));
      await t.enterText(find.byType(TextFormField), '4');
      expect(got, (0, 4.0));
    });
  });

  group('action gating by permission and state', () {
    List<String> of(String state, {bool transfer = true, bool approve = false, bool admin = false, int me = 1, int maker = 1}) => [
          for (final a in transferActionsFor(_doc(state, createdBy: maker),
              canTransfer: transfer, canApprove: approve, isAdmin: admin, userId: me))
            a.action,
        ];

    test('nothing without inventory_transfer', () {
      for (final s in ['requested', 'approved', 'in_transit', 'received', 'received_short']) {
        expect(of(s, transfer: false, approve: true), isEmpty);
      }
    });
    test('requested: approver sees approve/reject, the maker only cancel', () {
      // `approve_dispatch` = «اعتماد وإرسال فوراً»: لمن يملك قرارَ الاعتماد نفسَه.
      expect(of('requested', approve: true, me: 2), ['approve_dispatch', 'approve', 'reject', 'cancel']);
      expect(of('requested', approve: true, me: 1, maker: 1), ['cancel'], reason: 'maker cannot approve his own');
      expect(of('requested', approve: true, admin: true, me: 1, maker: 1),
          ['approve_dispatch', 'approve', 'reject', 'cancel']);
      expect(of('requested', me: 2, maker: 1), isEmpty, reason: 'a non-approver cannot touch someone elses request');
    });
    test('later states', () {
      expect(of('approved', me: 1, maker: 1), ['dispatch', 'cancel']);
      expect(of('in_transit'), ['receive']);
      expect(of('received'), ['close']);
      expect(of('received_short'), isEmpty);
      expect(of('received_short', approve: true), ['resolve']);
      expect(of('closed', approve: true), isEmpty);
      expect(of('cancelled', approve: true), isEmpty);
    });
    test('document rows carry in-transit and received', () {
      final r = transferRowsOf(_doc('received_short')).single;
      expect((r.quantity, r.inTransit, r.received, r.lot), (10.0, 4.0, 6.0, 'B1'));
      expect(transferRowsOf(_doc('in_transit')).single.inTransit, 10);
    });
  });
}

class _FakeGateway implements DeskTransferGateway {
  @override
  Future<List<TransferLocationOption>> locations(int warehouseId) async =>
      const [TransferLocationOption(10, 'A-01', 1), TransferLocationOption(11, 'A-01-1 — shelf', 2)];
  @override
  Future<bool> approvalEnabled() async => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
