// مواصفة الانتقالات: pending→preparing→ready→served؛ ويُسمح بـcancelled من pending/preparing/ready فقط. الجاهز يظل في طابور KDS حتى served، والإلغاء يغيّر work_orders.status وحده ولا يمس فاتورة POS أو مخزونها أو قيودها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/kitchen/screens/kitchen_display_screen.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/kitchen_repository_impl.dart';

void main() {
  late AppDatabase db;
  late KitchenRepositoryImpl kitchen;
  late int productId;

  setUp(() async {
    db = AppDatabase.forTesting();
    kitchen = KitchenRepositoryImpl(db);
    productId = await db.insertProduct(
      ProductsCompanion.insert(code: 'KDS-T7', name: 'عنصر اختبار'),
    );
  });

  tearDown(() => db.close());

  Future<int> createOrder(String number, {int? invoiceId}) =>
      kitchen.createWorkOrder(
        orderNumber: number,
        invoiceId: invoiceId,
        items: [
          WorkOrderItemData(
            productId: productId,
            productName: 'عنصر اختبار',
            quantity: 1,
          ),
        ],
      );

  test(
    'ready remains visible until explicitly served; transitions are audited',
    () async {
      final id = await createOrder('T7-1');
      await kitchen.updateWorkOrderStatus(id, 'preparing');
      await kitchen.updateWorkOrderStatus(id, 'ready');
      expect((await kitchen.watchPendingOrders().first).single.status, 'ready');
      await kitchen.updateWorkOrderStatus(id, 'served');
      expect(await kitchen.watchPendingOrders().first, isEmpty);
      final logs = await (db.select(
        db.activityLogs,
      )..where((log) => log.entityId.equals(id))).get();
      expect(logs.map((log) => log.newValue), ['preparing', 'ready', 'served']);
    },
  );

  test(
    'cancellation changes only kitchen state, not linked invoice or ledgers',
    () async {
      final warehouse = (await db.getDefaultWarehouse())!;
      final user = (await db.select(db.users).get()).first;
      final invoiceId = await db
          .into(db.salesInvoices)
          .insert(
            SalesInvoicesCompanion.insert(
              invoiceNumber: 'T7-INVOICE',
              warehouseId: warehouse.id,
              userId: user.id,
              invoiceDate: DateTime.now(),
            ),
          );
      final orderId = await createOrder('T7-2', invoiceId: invoiceId);
      final invoiceBefore = await (db.select(
        db.salesInvoices,
      )..where((invoice) => invoice.id.equals(invoiceId))).getSingle();
      final movementsBefore = await db.select(db.stockMovements).get();
      final entriesBefore = await db.select(db.journalEntries).get();
      final linesBefore = await db.select(db.journalEntryLines).get();

      await kitchen.updateWorkOrderStatus(orderId, 'cancelled');

      expect((await db.select(db.workOrders).getSingle()).status, 'cancelled');
      expect(
        await (db.select(
          db.salesInvoices,
        )..where((invoice) => invoice.id.equals(invoiceId))).getSingle(),
        invoiceBefore,
      );
      expect(await db.select(db.stockMovements).get(), movementsBefore);
      expect(await db.select(db.journalEntries).get(), entriesBefore);
      expect(await db.select(db.journalEntryLines).get(), linesBefore);
    },
  );

  testWidgets('ready column and explicit served action are visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final id = await createOrder('T7-WIDGET');
    await kitchen.updateWorkOrderStatus(id, 'preparing');
    await kitchen.updateWorkOrderStatus(id, 'ready');
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            currentUserPermissionsProvider.overrideWith(
              (ref) async => [PermissionCodes.kitchenManage],
            ),
          ],
          child: const MaterialApp(home: KitchenDisplayScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('جاهز'), findsWidgets);
      expect(find.text('قُدِّم'), findsOneWidget);
    } finally {
      // Disposing StreamBuilders schedules a zero-delay Drift timer. Flush it
      // inside testWidgets' FakeAsync zone before the framework checks timers.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    }
  });

  test(
    'invalid transitions fail with the source and destination states',
    () async {
      final id = await createOrder('T7-3');
      await kitchen.updateWorkOrderStatus(id, 'preparing');
      await kitchen.updateWorkOrderStatus(id, 'ready');
      await kitchen.updateWorkOrderStatus(id, 'served');
      await expectLater(
        kitchen.updateWorkOrderStatus(id, 'preparing'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('served → preparing'),
          ),
        ),
      );
    },
  );
}
