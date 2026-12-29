// A combo meal from the tap to paper (design 203, 4-ج): chosen in one window at
// the till and at a table, one line for whoever edits it, its components under it
// on the invoice, in the kitchen and on the printout. SQLite and PostgreSQL mains.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// Meal 3.500: SHAWARMA (2.500), FRIES (1.000), and COLA (0.500) or JUICE (+0.300).
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/combo_repository.dart';
import 'package:picpos_erp/domain/entities/cart_meals.dart';
import 'package:picpos_erp/domain/models/order_cart_rows.dart';
import 'package:picpos_erp/domain/pricing/line_price_resolver.dart'
    show PriceChannel;
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_scope.dart';
import 'package:picpos_erp/presentation/pos/services/pos_item_entry.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_desk.dart';
import '../support/table_fleet_money.dart';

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
    group('combo on the sale screens on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late TableDesk main;
      late TableDesk branch;
      late int meal, plate, shawarma, cola, juice;
      final gids = <String, String>{};

      int cashier() => t.fleet.userIds['cashier']!;

      Future<int> product(String code, double price,
          {bool stocked = true, double wholesale = 0}) async {
        final id = await t.host.insertProduct(ProductsCompanion.insert(
            code: code,
            name: code,
            categoryId: Value((await t.host.getProductById(
                    t.seed.productIds[0]))!
                .categoryId),
            salePrice: Value(price),
            wholesalePrice: Value(wholesale),
            costPrice: Value(price / 2),
            trackInventory: Value(stocked),
            globalId: Value('gid-$code')));
        await t.host.customStatement(
            'UPDATE products SET tax_exempt = 1 WHERE id = $id');
        await t.host.customStatement(
            'INSERT INTO inventory_balances (product_id, warehouse_id, quantity) '
            'VALUES ($id, ${m.warehouse}, 100)');
        return id;
      }

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        final db = t.host;
        shawarma = await product('SHAWARMA', 2.5);
        final fries = await product('FRIES', 1);
        cola = await product('COLA', 0.5);
        juice = await product('JUICE', 0.5);
        meal = await product('MEAL', 3.5, stocked: false, wholesale: 3);
        plate = await product('PLATE', 2.5, stocked: false);
        Future<void> group(int of, String name, int order,
            Map<int, double> choices) async {
          final id = await db.saveComboGroup(
              productId: of, name: name, sortOrder: order);
          for (final (i, e) in choices.entries.indexed) {
            gids['$of/${e.key}'] = await db.addComboItem(
                groupId: id,
                componentProductId: e.key,
                extraPrice: e.value,
                sortOrder: i);
          }
        }

        await group(meal, 'main', 0, {shawarma: 0});
        await group(meal, 'side', 1, {fries: 0});
        await group(meal, 'drink', 2, {cola: 0, juice: 0.3});
        await group(plate, 'main', 0, {shawarma: 0});
        main = TableDesk(db);
        branch = TableDesk(t.fleet.cashier.db);
        await t.fleet.cashier.db.setSetting('prices_include_tax', 'false');
      });
      tearDownAll(() async {
        await fleetIdle(t);
        main.app.dispose();
        branch.app.dispose();
        await t.dispose();
      });
      setUp(() async {
        ApiRateLimiter.reset();
        await runAsMain(t);
        for (final desk in [main, branch]) {
          desk.cart
            ..clearCart()
            ..setPriceLevel('retail')
            ..toggleTax(false);
        }
      });

      Future<void> atBranch() async {
        await fleetIdle(t);
        await t.fleet.use(t.fleet.cashier);
        if (!ServerProxy.instance.hasSessionToken(cashier())) {
          await ServerProxy.instance.acquireSession(
              userId: cashier(), username: 'cashier', password: kCashPw);
        }
        SyncInterceptor.currentUserId = cashier();
        await t.fleet.deltaPull(t.fleet.cashier,
            const ['products', 'combo_groups', 'combo_items']);
        await TableReplicaSync(branch.db).refresh();
        await fleetIdle(t);
      }

      Future<PosEntryResult> tap(TableDesk desk, int id,
          {int? drink, double quantity = 1, bool window = true}) async {
        final item =
            await desk.app.read(productRepositoryProvider).getProductById(id);
        return PosItemEntry(desk.app.read).add(
          item!,
          chooseCombo: !window
              ? null
              : (product, menu,
                      {required unitPrice, required quantity}) async =>
                  drink == null
                      ? null
                      : ComboChoiceResult(choices: [
                          ...menu.initial.take(2).expand((g) => g),
                          gids['$id/$drink']!,
                        ], quantity: quantity),
          quantity: quantity,
        );
      }

      /// `quantity x price note` of every line the cashier sees.
      List<String> shown(TableDesk desk) => [
            for (final i in cartLinesShown(desk.items))
              '${i.quantity} x ${i.shownPrice} ${i.note ?? ''}'.trim(),
          ];
      const withCola = '- SHAWARMA | - FRIES | - COLA';
      const withJuice = '- SHAWARMA | - FRIES | - JUICE';

      Future<int> sell(TableDesk desk) async {
        final result = await desk.app
            .read(salesRepositoryProvider)
            .completeSalesTransaction(SaleRequest(
              items: desk.items,
              warehouseId: m.warehouse,
              branchId: t.fleet.branch1,
              userId: t.fleet.userIds['admin'] ?? 1,
              paymentMethod: 'cash',
              paidAmount: desk.total,
              cashAmount: desk.total,
              cashOutsideDrawer: true,
              taxEnabled: false,
              saleType: 'internal',
            ));
        expect(result.errorMessage, isNull);
        return result.invoiceId!;
      }

      Future<List<double>> shelves() async => [
            for (final p in [shawarma, cola, juice])
              await m.scalar('SELECT quantity FROM inventory_balances '
                  'WHERE product_id = $p'),
          ];

      test('the same choices join one line, others make their own; the sale '
          'takes each component', () async {
        await tap(main, meal, drink: cola);
        final second = await tap(main, meal, drink: juice);
        final third = await tap(main, meal, drink: cola);
        expect((second.index, third.index), (4, 0));
        expect(shown(main),
            ['2.0 x 3.5 $withCola', '1.0 x 3.8 $withJuice']);
        expect(main.total, 10.8);

        final before = await shelves();
        await sell(main);
        final after = await shelves();
        expect([for (var i = 0; i < 3; i++) before[i] - after[i]], [3, 2, 1]);
      });

      test('cancelling the window adds nothing; a device that cannot ask says '
          'so; a meal with no alternatives needs no window', () async {
        expect((await tap(main, meal)).outcome, PosEntryOutcome.cancelled);
        final refused = await tap(main, meal, window: false);
        expect(refused.outcome, PosEntryOutcome.needsConfiguration);
        expect(refused.message, contains('MEAL'));
        expect(main.items, isEmpty);
        await tap(main, plate, window: false);
        expect(shown(main), ['1.0 x 2.5 - SHAWARMA']);
        // The component sold alone at the same price is another line.
        await tap(main, shawarma);
        expect(shown(main), ['1.0 x 2.5 - SHAWARMA', '1.0 x 2.5']);
        expect(main.items, hasLength(3));
      });

      test('quantity, price, discount, note, delete and undo act on the whole '
          'meal, and it still sells', () async {
        await tap(main, meal, drink: juice);
        main.cart.updateQuantity(0, 3);
        main.cart.updatePrice(0, 4.3);
        main.cart.setItemDiscount(0, 10);
        main.cart.updateItemNote(0, 'no onion');
        expect(shown(main), ['3.0 x 4.3 $withJuice | 📝 no onion']);
        expect(main.items.map((i) => i.quantity).toSet(), {3.0});
        expect(main.items.first.shownNet, main.total);
        expect(main.total, closeTo(11.61, 0.0021)); // 4.300 x 3 less 10%
        final before = main.items;
        main.cart.removeFromCart(0);
        expect(main.items, isEmpty);
        expect(main.cart.restoreLastRemoved(), 0);
        expect(main.items, before);
        await sell(main);
      });

      test('a wholesale customer moves the meal and its shares, not a price '
          'typed by hand', () async {
        await tap(main, meal, drink: cola);
        main.cart.setPriceLevel('wholesale');
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(shown(main), ['1.0 x 3.0 $withCola']);
        expect(main.total, 3);
        main.cart.updatePrice(0, 2.75);
        main.cart.setPriceLevel('retail');
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(shown(main), ['1.0 x 2.75 $withCola']);
      });

      test('a held order brings the meal back with its choices', () async {
        await tap(main, meal, drink: juice, quantity: 2);
        expect(await main.cart.holdOrder(), isNotNull);
        final held = (await t.host.watchHeldOrders().first).single;
        expect((await t.host.getHeldOrderItems(held.id)), hasLength(1));
        await main.cart.retrieveHeldOrder(held.id);
        expect(shown(main), ['2.0 x 3.8 $withJuice']);
        expect(main.total, 7.6);
        await sell(main);
      });

      test('on paper: one line at the price of the meal, the components under '
          'it without prices', () async {
        await tap(main, meal, drink: juice, quantity: 2);
        await tap(main, shawarma);
        final sale = await sell(main);
        final data =
            (await main.app.read(salesRepositoryProvider).getSalesPrintData(sale))!;
        expect([
          for (final i in data.items) (i.name, i.quantity, i.price, i.total),
        ], [
          ('MEAL', 2.0, 3.8, 7.6),
          ('SHAWARMA', 1.0, 2.5, 2.5),
        ]);
        expect(data.items.first.note, withJuice);
        expect(data.items.first.nameWithParts,
            'MEAL\n- SHAWARMA\n- FRIES\n- JUICE');
        expect(data.items.fold<double>(0, (s, i) => s + i.total), data.total);
      });

      test('at a table: two drinks are two lines, in the kitchen too, and the '
          'collection takes each', () async {
        for (final (table, desk) in [(0, main), (1, branch)]) {
          await runAsMain(t);
          await m.clear(table);
          if (desk == branch) await atBranch();
          final tableId = t.seed.tableIds[table];
          final scope = desk.app.read(tableCartScopeProvider.notifier)..enter();
          await desk.show(tableId);
          await tap(desk, meal, drink: cola);
          // The same price by hand: only the drink tells them apart.
          await tap(desk, meal, drink: juice);
          final second = desk.items.lastIndexWhere((i) => i.combo != null);
          desk.cart.updatePrice(second, 3.5);
          expect(orderCartRows(items: desk.items, sent: const {}), hasLength(2));
          await desk.submit(send: true);
          await fleetIdle(t);

          final order = (await m.liveOn(table)).single.id;
          final rows = await (t.host.select(t.host.tableOrderItems)
                ..where((i) => i.tableOrderId.equals(order))
                ..orderBy([(i) => OrderingTerm.asc(i.id)]))
              .get();
          expect([for (final r in rows) (r.quantity, r.unitPrice, r.notes)],
              [(1.0, 3.5, withCola), (1.0, 3.5, withJuice)]);
          final tickets = await t.host.customSelect(
              'SELECT i.notes FROM work_order_items i JOIN work_orders w '
              'ON w.id = i.work_order_id WHERE w.table_order_id = $order '
              'ORDER BY i.id').get();
          expect([for (final r in tickets) r.data['notes']],
              [withCola, withJuice]);

          await desk.show(tableId);
          expect(shown(desk), ['1.0 x 3.5 $withCola', '1.0 x 3.5 $withJuice']);
          expect(desk.items.where((i) => i.itemNote != null), isEmpty);

          final before = await shelves();
          // The second price is below its alternative's: a manager collects.
          final sold = await desk.collect(
              m, tableId, desk == main ? t.fleet.userIds['admin'] ?? 1 : cashier());
          scope.leave();
          if (desk == branch) {
            // The cashier may not collect a meal under its price.
            expect(sold.refusal, contains('pos_price_edit'));
            continue;
          }
          expect(sold.refusal, isNull);
          final after = await shelves();
          expect([for (var i = 0; i < 3; i++) before[i] - after[i]], [2, 1, 1]);
        }
      });

      test('an item with no rows sells everywhere; one closed to delivery is '
          'refused there alone; a branch may differ from the rest', () async {
        final db = t.host;
        final here = t.fleet.branch1;
        Future<bool> hidden(String channel, int? branch) async =>
            (await db.unavailableProductIds(branchId: branch, channel: channel))
                .contains(cola);
        for (final channel in PriceChannel.all) {
          expect(await hidden(channel, here), isFalse);
        }
        await db.setAvailability(cola,
            branchId: 0, channel: 'delivery', available: false);
        expect(await hidden('delivery', here), isTrue);
        expect(await hidden('pos', here), isFalse);

        main.cart.setOrderType('delivery');
        final refused = await tap(main, cola);
        expect(refused.outcome, PosEntryOutcome.unavailable);
        expect(refused.message, contains('COLA'));
        expect(main.items, isEmpty);
        main.cart.setOrderType('internal');
        expect((await tap(main, cola)).outcome, PosEntryOutcome.added);

        await db.setAvailability(cola,
            branchId: here, channel: 'delivery', available: true);
        expect(await hidden('delivery', here), isFalse);
        expect(await hidden('delivery', null), isTrue);
        // Removed, then set again: one row, revived.
        for (final value in [null, false, null]) {
          await db.setAvailability(cola,
              branchId: here, channel: 'delivery', available: value);
        }
        await db.setAvailability(cola,
            branchId: 0, channel: 'delivery', available: null);
        expect(await hidden('delivery', here), isFalse);
        expect(await m.scalar('SELECT COUNT(*) FROM product_channels '
            'WHERE product_id = $cola'), 2);
      });

      test('an item with its own station is ticketed there, not at the station '
          'of its category; one closed to the tables is not ordered', () async {
        final db = t.host;
        await m.clear(0);
        Future<int> station(String code) => db.into(db.kitchenStations).insert(
            KitchenStationsCompanion.insert(name: code, code: code));
        final grill = await station('GRILL');
        final bar = await station('BAR');
        await db.setCategoryStationMapping(
            (await db.getProductById(cola))!.categoryId!, grill);
        await db.setProductStation(cola, bar);
        final scope = main.app.read(tableCartScopeProvider.notifier)..enter();
        addTearDown(scope.leave);
        await main.show(t.seed.tableIds[0]);
        await tap(main, cola);
        await tap(main, shawarma);
        await main.submit(send: true);
        final order = (await m.liveOn(0)).single.id;
        final tickets = await db.customSelect(
            'SELECT w.station, i.product_id FROM work_orders w '
            'JOIN work_order_items i ON i.work_order_id = w.id '
            'WHERE w.table_order_id = $order').get();
        expect({
          for (final r in tickets) r.data['product_id']: r.data['station'],
        }, {cola: 'BAR', shawarma: 'GRILL'});

        // Back to its category, then to the bar again: the same row.
        await db.setProductStation(cola, null);
        expect(await db.ownStationsOf([cola]), isEmpty);
        await db.setProductStation(cola, bar);
        expect((await db.ownStationsOf([cola]))[cola]!.code, 'BAR');
        expect(await m.scalar('SELECT COUNT(*) FROM product_stations '
            'WHERE product_id = $cola'), 1);

        // What was ordered before stays; a new item is refused by the main.
        await db.setAvailability(cola,
            branchId: 0, channel: 'tables', available: false);
        await db.setAvailability(juice,
            branchId: 0, channel: 'tables', available: false);
        addTearDown(() async {
          for (final id in [cola, juice]) {
            await db.setAvailability(id,
                branchId: 0, channel: 'tables', available: null);
          }
        });
        await main.show(t.seed.tableIds[0]);
        await main.submit();
        final item =
            await main.app.read(productRepositoryProvider).getProductById(juice);
        main.cart.addItem(item!);
        await expectLater(main.submit(), throwsA(anything));
      });

      test('defining a meal: products_edit, on the main only, and no stock on '
          'the meal itself', () async {
        final db = t.host;
        final admin = ComboRepository(db, actorId: t.fleet.userIds['admin'] ?? 1);
        Matcher refuses(String text) => throwsA(isA<ProductSetupFailure>()
            .having((e) => e.message, 'message', contains(text)));
        Future<void> addTo(ComboRepository repo, int id) =>
            repo.addGroup(id, name: 'x', minSelect: 1, maxSelect: 1);
        final fresh = await product('BOX', 5, stocked: false);
        await expectLater(
            addTo(ComboRepository(db, actorId: cashier()), fresh),
            refuses('صلاحية'));
        await expectLater(
            addTo(ComboRepository(db, actorId: admin.actorId, viaHost: true),
                fresh),
            refuses('الرئيسي'));
        await expectLater(addTo(admin, cola), refuses('مخزون'));
        await expectLater(
            admin.addGroup(fresh, name: 'x', minSelect: 2, maxSelect: 1),
            refuses('أكثره'));

        await admin.addGroup(fresh, name: 'drink', minSelect: 1, maxSelect: 2);
        var setup = (await admin.setupOf(fresh)).single;
        await expectLater(
            admin.addItem(setup.id, productId: meal), refuses('مكوّن'));
        await admin.addItem(setup.id, productId: cola);
        await admin.addItem(setup.id, productId: juice, extraPrice: 0.3);
        setup = (await admin.setupOf(fresh)).single;
        await admin.updateItem(setup.items.first.id,
            quantity: 2, isDefault: true);
        await admin.deleteItem(setup.items.last.id);
        await admin.updateGroup(setup.id,
            name: 'drinks', minSelect: 0, maxSelect: 1);
        final menu = (await admin.menuOf(fresh))!.groups.single;
        expect((menu.name, menu.minSelect, menu.maxSelect), ('drinks', 0, 1));
        expect([for (final c in menu.choices) (c.name, c.quantity, c.isDefault)],
            [('COLA', 2.0, true)]);
        await admin.deleteGroup(setup.id);
        expect(await admin.menuOf(fresh), isNull);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
