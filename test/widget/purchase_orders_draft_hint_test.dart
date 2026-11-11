// T1 (owner: "PO created, not visible in the warehouse app"): a DRAFT order
// says so on its card, offers a prominent «إرسال», a sent order does not show
// the hint; the warehouse picker shows the branch whose phones will see it.
//
// Same drift-stream recipe as purchase_orders_back_button_test.dart: no
// pumpAndSettle, no db.close(), tear the tree down inside the test body.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/screens/purchase_orders_screen.dart';
import 'package:picpos_erp/presentation/screens/purchase_orders_widgets.dart';

Widget _app(AppDatabase db, Widget home) => ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    );

Future<void> _teardown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 1));
}

void main() {
  testWidgets('draft order card: hint + prominent send; a sent order has neither', (tester) async {
    final db = AppDatabase.forTesting();
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Real async (drift) must run outside the fake-async zone of testWidgets.
    final draft = (await tester.runAsync(() async {
      final branch = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'Amman'));
      final wh = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'Amman main', branchId: Value(branch)));
      final supplier = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'Supp', isSupplier: const Value(true)));
      final product = await db.insertProduct(ProductsCompanion.insert(code: 'P1', name: 'Item', salePrice: const Value(5.0)));
      final id = await db.createPurchaseOrder(
        supplierId: supplier,
        warehouseId: wh,
        orderDate: DateTime(2026, 9, 1),
        items: [PurchaseOrderItemsCompanion.insert(orderId: 0, productId: product, quantity: 1, unitCost: 2, total: 2)],
      );
      await db.updatePurchaseOrderStatus(id, 'draft');
      return id;
    }))!;
    await tester.pumpWidget(_app(db, const PurchaseOrdersScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('po.draftHint')), findsOneWidget);
    expect(find.text('لن يظهر هذا الأمر في تطبيق المستودع حتى يُرسل'), findsOneWidget);
    expect(find.byKey(const Key('po.send')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'إرسال'), findsOneWidget, reason: '«إرسال» is the prominent (filled) action');

    // Sending moves it to `sent`: the hint and the button go away.
    await tester.tap(find.byKey(const Key('po.send')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(seconds: 1));
    final status = await tester.runAsync(() async => (await (db.select(db.purchaseOrders)..where((p) => p.id.equals(draft))).getSingle()).status);
    expect(status, 'sent');
    expect(find.byKey(const Key('po.draftHint')), findsNothing);
    expect(find.byKey(const Key('po.send')), findsNothing);
    await _teardown(tester);
  });

  testWidgets('warehouse picker hint names the warehouse branch', (tester) async {
    final db = AppDatabase.forTesting();
    final rows = (await tester.runAsync(() async {
      final branch = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'Amman'));
      final wh = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'Amman main', branchId: Value(branch)));
      final noBranch = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'Orphan'));
      return [
        await (db.select(db.warehouses)..where((w) => w.id.equals(wh))).getSingle(),
        await (db.select(db.warehouses)..where((w) => w.id.equals(noBranch))).getSingle(),
      ];
    }))!;
    final withBranch = rows[0], orphan = rows[1];

    Widget host(Warehouse? w) => Consumer(
          builder: (c, ref, _) => Scaffold(body: PoWarehouseBranchHint(branchRepo: ref.watch(branchRepositoryProvider), warehouse: w)),
        );

    await tester.pumpWidget(_app(db, host(withBranch)));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Amman'), findsOneWidget);
    expect(find.byKey(const Key('po.warehouseBranch')), findsOneWidget);

    await tester.pumpWidget(_app(db, host(null)));
    await tester.pump();
    expect(find.byKey(const Key('po.warehouseBranch')), findsNothing);

    await tester.pumpWidget(_app(db, host(orphan)));
    await tester.pump();
    expect(find.textContaining('غير مرتبط بفرع'), findsOneWidget);
    await _teardown(tester);
  });
}
