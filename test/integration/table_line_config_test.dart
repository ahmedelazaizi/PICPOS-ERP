// One dish ordered two ways on one table: each line keeps its size, additions,
// note and price from the order screen to the kitchen, to another device, to the
// invoice and to the stock. On a main with SQLite and with PostgreSQL.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// The dish is a shawarma of 2.500 whose mandatory size is regular (+0) or large
// (+1.000), and cheese is +0.500: a large with cheese is 4.000.
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_loader.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_search_controller.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

const _large = '(الحجم: كبير)';
const _regular = '(الحجم: عادي)';
const _cheese = '+جبنة 0.500 JOD';

/// The production providers of one device over its own database.
class _Desk {
  _Desk(this.db)
      : app = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(db),
          posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
          enableNegativeSalesProvider.overrideWith((ref) async => true),
        ]);
  final AppDatabase db;
  final ProviderContainer app;

  CartController get cart => app.read(cartControllerProvider.notifier);
  List<CartItemEntity> get items => app.read(cartControllerProvider).items;
  int get order => app.read(posControllerProvider).orderId!;

  Future<void> show(int table) async {
    await app.read(enableNegativeSalesProvider.future);
    cart.clearCart();
    expect(
        await app
            .read(posControllerProvider.notifier)
            .initTableOrder(table, 'T'),
        isNull);
    expect(app.read(posControllerProvider).error, isNull);
  }

  /// What the order screen sends for the cart it shows.
  Future<TableCartResult> submit({bool send = false}) =>
      app.read(tableKitchenDispatchProvider).submitCart(
            orderId: order,
            lines: [
              for (final i in items)
                KitchenCartLine(
                  productId: i.productId,
                  productName: i.productName,
                  quantity: i.quantity,
                  unitPrice: i.effectivePrice,
                  taxRate: i.taxRate,
                  note: i.note,
                ),
            ],
            sendToKitchen: send,
            userId: 1,
            userName: 'desk',
          );

  /// `2 x 4.0 (الحجم: كبير) | +جبنة 0.500 JOD`, in the order of the cart.
  List<String> get shown => [
        for (final i in items) '${i.quantity} x ${i.effectivePrice} ${i.note}',
      ];
}

void main() {
  setUpAll(() {
    bindTableFleetEnvironment();
    for (final name in const [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });

  for (final engine in FleetEngine.values) {
    group('a configured line on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late _Desk main;
      late _Desk branch;
      late int dish;
      late SelectedModifier regular, large, cheese;
      final printed = <KitchenTicketPrintJob>[];
      var next = 0;
      late int table;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        final db = t.host;
        final category =
            (await db.getProductById(t.seed.productIds[0]))!.categoryId;
        dish = await db.insertProduct(ProductsCompanion.insert(
            code: 'SHAWARMA',
            name: 'شاورما',
            categoryId: Value(category),
            salePrice: const Value(2.5),
            costPrice: const Value(1),
            trackInventory: const Value(true),
            globalId: const Value('shawarma')));
        await db.customStatement(
            'UPDATE products SET tax_exempt = 1 WHERE id = $dish');
        final size = await db.createModifierGroup(
            name: 'الحجم', type: 'option', minSelect: 1, isRequired: true);
        final extras = await db.createModifierGroup(name: 'إضافات', maxSelect: 0);
        SelectedModifier picked(int id, String name, String group, double extra,
                {bool option = false}) =>
            SelectedModifier(
                itemId: id,
                itemName: name,
                groupName: group,
                extraPrice: extra,
                isOption: option);
        regular = picked(
            await db.createModifierItem(groupId: size, name: 'عادي'),
            'عادي', 'الحجم', 0, option: true);
        large = picked(
            await db.createModifierItem(
                groupId: size, name: 'كبير', extraPrice: 1, sortOrder: 1),
            'كبير', 'الحجم', 1, option: true);
        cheese = picked(
            await db.createModifierItem(
                groupId: extras, name: 'جبنة', extraPrice: 0.5),
            'جبنة', 'إضافات', 0.5);
        await db.linkModifierToProduct(productId: dish, modifierGroupId: size);
        await db.linkModifierToProduct(
            productId: dish, modifierGroupId: extras, sortOrder: 1);
        await db.customStatement(
            'INSERT INTO inventory_balances (product_id, warehouse_id, quantity) '
            'VALUES ($dish, ${m.warehouse}, 1000)');

        main = _Desk(db);
        branch = _Desk(t.fleet.cashier.db);
        debugKitchenTicketPrinter = (job) async => printed.add(job);
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await fleetIdle(t);
        main.app.dispose();
        branch.app.dispose();
        await t.dispose();
      });

      setUp(() async {
        ApiRateLimiter.reset();
        printed.clear();
        await runAsMain(t);
        table = next++ % t.seed.tableIds.length;
        await m.clear(table);
      });

      Future<void> atBranch() async {
        await fleetIdle(t);
        await t.fleet.use(t.fleet.cashier);
        final id = t.fleet.userIds['cashier']!;
        if (!ServerProxy.instance.hasSessionToken(id)) {
          await ServerProxy.instance.acquireSession(
              userId: id, username: 'cashier', password: kCashPw);
        }
        SyncInterceptor.currentUserId = id;
        await t.fleet.deltaPull(t.fleet.cashier, const [
          'products',
          'modifier_groups',
          'modifier_items',
          'product_modifier_groups',
        ]);
        await TableReplicaSync(branch.db).refresh();
        await fleetIdle(t);
      }

      Future<void> add(_Desk desk, List<SelectedModifier> config,
          {double quantity = 1, String? note}) async {
        final product =
            await desk.app.read(productRepositoryProvider).getProductById(dish);
        desk.cart.addItem(product!,
            quantity: quantity, modifiers: config, itemNote: note);
      }

      /// Two large with cheese, then one regular: 10.500 on the screen.
      Future<void> twoWays(_Desk desk) async {
        await desk.show(t.seed.tableIds[table]);
        await add(desk, [large, cheese], quantity: 2);
        await add(desk, [regular]);
        expect(desk.app.read(cartControllerProvider).total, 10.5);
      }

      Future<List<String>> saved(int order) async => [
            for (final i in await (t.host.select(t.host.tableOrderItems)
                  ..where((i) => i.tableOrderId.equals(order))
                  ..orderBy([(i) => OrderingTerm.asc(i.id)]))
                .get())
              '${i.quantity} x ${i.unitPrice} ${i.notes}',
          ];

      Future<double> total(int order) =>
          TableSessionService(t.host).effectiveTotal(order);

      List<String> sheets() => [
            for (final job in printed)
              for (final l in job.lines)
                '${job.ticket.isCancel ? 'cancel ' : ''}'
                    '${l.quantity} ${l.note}',
          ];

      test('saved without sending, opened on another device: two lines with '
          'their text, 10.500', () async {
        await twoWays(main);
        await main.submit();
        final order = main.order;
        expect(await total(order), 10.5);
        expect(await saved(order), [
          '2.0 x 4.0 $_large | $_cheese',
          '1.0 x 2.5 $_regular',
        ]);

        await atBranch();
        await branch.show(t.seed.tableIds[table]);
        expect(branch.shown, [
          '2.0 x 4.0 $_large | $_cheese',
          '1.0 x 2.5 $_regular',
        ]);
        expect(
            branch.items.map((i) => i.modifiers.map((m) => m.itemId).toList()),
            [
              [large.itemId, cheese.itemId],
              [regular.itemId],
            ]);
      });

      test('the branch saves the same two lines on the main', () async {
        await atBranch();
        await twoWays(branch);
        await branch.submit();
        await fleetIdle(t);
        final gid = (await (branch.db.select(branch.db.tableOrders)
                  ..where((o) => o.id.equals(branch.order)))
                .getSingle())
            .globalId!;
        final order = (await m.order(gid)).id;
        expect(await total(order), 10.5);
        expect(await saved(order), hasLength(2));
      });

      test('the kitchen gets each way apart, and only what is new; a removed '
          'one is cancelled alone', () async {
        await twoWays(main);
        await main.submit(send: true);
        final order = main.order;
        expect(sheets(), ['2.0 $_large | $_cheese', '1.0 $_regular']);

        printed.clear();
        await main.show(t.seed.tableIds[table]);
        await add(main, [large, cheese]);
        expect(main.items, hasLength(2));
        await main.submit(send: true);
        expect(sheets(), ['1.0 زيادة — $_large | $_cheese']);
        expect(await total(order), 14.5);

        printed.clear();
        await main.show(t.seed.tableIds[table]);
        main.cart.removeFromCart(1);
        await main.submit(send: true);
        expect(sheets(), ['cancel 1.0 إلغاء — $_regular']);
        expect(await total(order), 12);
      });

      test('a cashier who may not edit prices collects 10.500: one invoice, '
          'the additions on its lines, three pieces out of stock', () async {
        await twoWays(main);
        await main.submit();
        final order = main.order;
        final cashier = t.fleet.userIds['cashier']!;
        final role = (await t.host.getAllRoles())
            .firstWhere((r) => r.name == 'كاشير')
            .id;
        expect([for (final p in await t.host.getPermissionsForRole(role)) p.code],
            isNot(contains('pos_price_edit')));
        Future<double> stock() => m.scalar(
            'SELECT quantity FROM inventory_balances WHERE product_id = $dish');
        final before = await stock();

        await main.show(t.seed.tableIds[table]);
        final session = main.app.read(tableSessionServiceProvider);
        final held = await session.reservePayment(
            orderId: order, amount: 10.5, userId: cashier, userName: 'c');
        final result = await main.app
            .read(salesRepositoryProvider)
            .completeSalesTransaction(SaleRequest(
              items: main.items,
              warehouseId: m.warehouse,
              branchId: t.fleet.branch1,
              userId: cashier,
              paymentMethod: 'cash',
              paidAmount: 10.5,
              cashAmount: 10.5,
              cashOutsideDrawer: true,
              taxEnabled: false,
              saleType: kTableSaleType,
              globalId: UuidV7.generate(),
              tablePaymentGids: session.takeHeldPaymentGids(kTableSaleType),
            ));
        expect(result.errorMessage, isNull);
        expect(held, isPositive);
        final invoice = result.invoiceId!;
        final lines = await (t.host.select(t.host.salesInvoiceItems)
              ..where((i) => i.invoiceId.equals(invoice))
              ..orderBy([(i) => OrderingTerm.asc(i.id)]))
            .get();
        expect([for (final l in lines) (l.quantity, l.unitPrice, l.note)], [
          (2.0, 4.0, '$_large | $_cheese'),
          (1.0, 2.5, _regular),
        ]);
        expect(await stock(), before - 3);
        expect(await m.tableStatus(table), 'paid');
      });

      test('split by items: 8.000 + 2.500, each share with its own additions',
          () async {
        await twoWays(main);
        await main.submit();
        final order = main.order;
        final rows = await t.host.getTableOrderItems(order)
          ..sort((a, b) => a.id.compareTo(b.id));
        final plan = await main.app
            .read(tableCheckoutCoordinatorProvider)
            .buildSplitPlan(
                orderId: order,
                mode: SplitMode.byItems,
                ways: 2,
                assignment: {rows[0].id: 0, rows[1].id: 1});
        expect([for (final p in plan.parts) p.amount], [8.0, 2.5]);

        final live =
            await t.host.getActiveOrderForTable(t.seed.tableIds[table]);
        final shares = <(double, List<int>)>[];
        for (final part in plan.parts) {
          await fillCartFromTableOrder(main.app.read,
              order: live, rows: rows, quantities: part.itemQuantities);
          shares.add((
            main.app.read(cartControllerProvider).total,
            [for (final m in main.items.single.modifiers) m.itemId],
          ));
        }
        expect(shares.map((s) => s.$1), [8.0, 2.5]);
        expect(shares.map((s) => s.$2), [
          [large.itemId, cheese.itemId],
          [regular.itemId],
        ]);
      });

      test('another device changed the size and not the count: a cart loaded '
          'before it is refused, not saved over it', () async {
        await twoWays(main);
        await main.submit();
        final order = main.order;
        await main.show(t.seed.tableIds[table]);
        final other = _Desk(t.host);
        addTearDown(other.app.dispose);
        await other.show(t.seed.tableIds[table]);
        other.cart.removeFromCart(1);
        await add(other, [large]);
        await other.submit();
        expect(await total(order), 11.5);

        await add(main, [regular]);
        await expectLater(
            main.submit(),
            throwsA(isA<TableApiException>()
                .having((e) => e.code, 'code', TableErrorCode.orderChanged)));
        expect(await total(order), 11.5);
      });

      test('31.000 with 10.000 paid leaves 21.000; one more dish leaves '
          '23.500', () async {
        await main.show(t.seed.tableIds[table]);
        await add(main, [large, cheese], quantity: 6);
        await add(main, [regular], quantity: 2);
        final product = await main.app
            .read(productRepositoryProvider)
            .getProductById(t.seed.productIds[2]);
        main.cart.addItem(product!);
        await main.submit();
        final order = main.order;
        expect(await total(order), 31);
        await (t.host.update(t.host.tableOrders)
              ..where((o) => o.id.equals(order)))
            .write(const TableOrdersCompanion(paidAmount: Value(10)));
        final session = TableSessionService(t.host);
        expect(await session.amountDue(order), 21);

        await main.show(t.seed.tableIds[table]);
        await add(main, [regular]);
        await main.submit();
        expect(await session.amountDue(order), 23.5);
        // Its payment is this test's own write: no invoice stands behind it.
        await (t.host.update(t.host.tableOrders)
              ..where((o) => o.id.equals(order)))
            .write(const TableOrdersCompanion(paidAmount: Value(0)));
      });

      test('a device of the old release sends the cart without texts: no line '
          'changes its price', () async {
        await twoWays(main);
        await main.submit(send: true);
        final order = main.order;
        printed.clear();
        final gid = (await (t.host.select(t.host.tableOrders)
                  ..where((o) => o.id.equals(order)))
                .getSingle())
            .globalId!;

        final phone = m.till(t.phone);
        final shawarma = Dish(dish, 'shawarma', 0.01);
        final side = m.plain(2);
        final answer = await phone.cart(gid, {shawarma: 3, side: 1},
            base: {shawarma: 3}, kitchen: true);

        expect(answer.status, 200, reason: '$answer');
        expect(await saved(order), [
          '2.0 x 4.0 $_large | $_cheese',
          '1.0 x 2.5 $_regular',
          startsWith('1.0 x 2.0'),
        ]);
        expect(await total(order), 12.5);
        expect(sheets(), ['1.0 null']);
      });

      test('part of an order moves to another table with its text, and joins '
          'only the same way', () async {
        await twoWays(main);
        await main.submit();
        final from = main.order;
        final other = (table + 1) % t.seed.tableIds.length;
        await m.clear(other);
        await main.show(t.seed.tableIds[other]);
        // The same price as the regular one, another text.
        await add(main, [regular], note: 'بلا بصل');
        await main.submit();
        final to = main.order;
        final rows = await t.host.getTableOrderItems(from);
        await TableSessionService(t.host).partialTransferOrder(
          fromTableId: t.seed.tableIds[table],
          toTableId: t.seed.tableIds[other],
          itemQuantities: {
            for (final r in rows) r.id: 1,
          },
          userId: 1,
          userName: 'u',
        );
        expect(await saved(from), ['1.0 x 4.0 $_large | $_cheese']);
        expect(
            await saved(to),
            unorderedEquals([
              '1.0 x 2.5 $_regular | 📝 بلا بصل',
              '1.0 x 4.0 $_large | $_cheese',
              '1.0 x 2.5 $_regular',
            ]));
        await m.clear(other);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
