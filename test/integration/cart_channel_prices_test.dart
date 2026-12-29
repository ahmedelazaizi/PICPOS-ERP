// The sale cart prices with the one rule the main holds a sale to (design 203,
// 1-و): channel list, then customer level, then retail; one offer on the result;
// add-ons after it. From the tap to the main's invoice, on a branch device and
// on the main itself; SQLite and PostgreSQL mains.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// Juice is 1.000 (wholesale 0.900), a carton of 12 is 11.000. The delivery list
// says 1.200, and 13.000 a carton. The cashier may not edit prices.
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_scope.dart';
import 'package:picpos_erp/presentation/pos/services/pos_item_entry.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_master_exporter.dart';
import 'package:picpos_erp/services/price_list_admin_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';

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
    group('cart channel prices on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late TableDesk main;
      late TableDesk branch;
      late int juice, tea;
      late PosEntryUnit carton;
      late SelectedModifier cheese;
      late PriceListAdminService lists;
      var run = 0;

      Future<int> product(String code, double price, {double wholesale = 0}) async {
        final id = await t.host.insertProduct(ProductsCompanion.insert(
            code: code,
            name: code,
            salePrice: Value(price),
            wholesalePrice: Value(wholesale),
            costPrice: const Value(0.1),
            trackInventory: const Value(true),
            globalId: Value('gid-$code')));
        await t.host.customStatement(
            'UPDATE products SET tax_exempt = 1 WHERE id = $id');
        await t.host.customStatement(
            'INSERT INTO inventory_balances (product_id, warehouse_id, quantity) '
            'VALUES ($id, ${m.warehouse}, 10000)');
        return id;
      }

      int admin() => t.fleet.userIds['admin'] ?? 1;
      int cashier() => t.fleet.userIds['cashier']!;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        final db = t.host;
        juice = await product('CH-JUICE', 1, wholesale: 0.9);
        tea = await product('CH-TEA', 1);
        final unitId = await db.into(db.productUnits).insert(
            ProductUnitsCompanion.insert(
                productId: juice,
                unitName: 'كرتونة',
                quantityInBase: const Value(12),
                salePrice: const Value(11),
                globalId: const Value('ch-carton')));
        carton = PosEntryUnit(
            id: unitId, name: 'كرتونة', quantityInBase: 12, salePrice: 11);
        final extras =
            await db.createModifierGroup(name: 'إضافات', maxSelect: 0);
        final cheeseId = await db.createModifierItem(
            groupId: extras, name: 'جبنة', extraPrice: 0.5);
        cheese = SelectedModifier(
            itemId: cheeseId,
            itemName: 'جبنة',
            groupName: 'إضافات',
            extraPrice: 0.5);
        await db.linkModifierToProduct(productId: tea, modifierGroupId: extras);
        lists = PriceListAdminService(db);
        main = TableDesk(db);
        branch = TableDesk(t.fleet.cashier.db);
        await main.app.read(enableNegativeSalesProvider.future);
        await branch.app.read(enableNegativeSalesProvider.future);
      });
      tearDownAll(() async {
        await fleetIdle(t);
        main.app.dispose();
        branch.app.dispose();
        await t.dispose();
      });

      setUp(() async {
        run++;
        ApiRateLimiter.reset();
        await runAsMain(t);
        for (final db in [t.host, t.fleet.cashier.db]) {
          for (final table in const [
            'price_list_items',
            'price_lists',
            'offer_items',
            'offers',
          ]) {
            await db.customStatement('DELETE FROM $table');
          }
        }
        main.cart.clearCart();
        branch.cart.clearCart();
        for (final desk in [main, branch]) {
          desk.cart
            ..setPriceLevel('retail')
            ..setOrderType('internal')
            ..toggleTax(false);
        }
      });

      Future<int> list(String channel, Map<int?, double> prices,
          {int? of, double minQuantity = 1, int? into}) async {
        final id = into ??
            (await lists.createList(
                    admin(), {'name': '$channel $run', 'channel': channel}))
                .id;
        for (final MapEntry(key: unit, value: price) in prices.entries) {
          await lists.saveItem(admin(), {
            'priceListId': id,
            'productId': of ?? juice,
            'productUnitId': unit,
            'price': price,
            'minQuantity': minQuantity,
          });
        }
        return id;
      }

      Future<int> percentOff(double value, {int priority = 0, int? of}) async {
        final id = await t.host.into(t.host.offers).insert(
            OffersCompanion.insert(
                name: 'خصم $value',
                offerPrice: 0,
                offerType: const Value('percentage'),
                discountValue: Value(value),
                priority: Value(priority)));
        await t.host.into(t.host.offerItems).insert(OfferItemsCompanion.insert(
            offerId: id, productId: of ?? juice, quantity: 1));
        return id;
      }

      /// The branch, signed in, with the main's catalogue as it is now.
      Future<void> atBranch() async {
        await fleetIdle(t);
        await t.fleet.use(t.fleet.cashier);
        if (!ServerProxy.instance.hasSessionToken(cashier())) {
          await ServerProxy.instance.acquireSession(
              userId: cashier(), username: 'cashier', password: kCashPw);
        }
        SyncInterceptor.currentUserId = cashier();
        await t.fleet.deltaPull(t.fleet.cashier, const [
          'products',
          'product_units',
          'price_lists',
          'price_list_items',
          'modifier_groups',
          'modifier_items',
          'product_modifier_groups',
        ]);
        await t.fleet.syncTables(t.fleet.cashier, const ['offers']);
        await fleetIdle(t);
      }

      /// The cart prices its offers behind the add; PostgreSQL takes real time.
      Future<void> offersApplied() =>
          Future<void>.delayed(const Duration(milliseconds: 1200));

      Future<void> tap(TableDesk desk, int id,
          {double quantity = 1,
          PosEntryUnit? unit,
          List<SelectedModifier> config = const []}) async {
        final product =
            await desk.app.read(productRepositoryProvider).getProductById(id);
        final entered = await PosItemEntry(desk.app.read).add(product!,
            quantity: quantity,
            unit: unit,
            offerOptional: config.isNotEmpty,
            configure: (product, groups,
                    {required unitPrice, required quantity, unitName}) async =>
                ModifierSelectionResult(modifiers: config));
        expect(entered.outcome, PosEntryOutcome.added);
      }

      /// `quantity x price` of every cart line.
      List<String> shown(TableDesk desk) => [
            for (final i in desk.items) '${i.quantity} x ${i.effectivePrice}',
          ];

      Future<String?> sell(TableDesk desk, String saleType, String gid) async {
        final result = await desk.app
            .read(salesRepositoryProvider)
            .completeSalesTransaction(SaleRequest(
              items: desk.items,
              warehouseId: m.warehouse,
              branchId: t.fleet.branch1,
              userId: cashier(),
              paymentMethod: 'cash',
              paidAmount: desk.total,
              cashAmount: desk.total,
              cashOutsideDrawer: true, // no shift is opened in this fleet
              taxEnabled: false,
              saleType: saleType,
              globalId: gid,
            ));
        return result.isSuccess ? null : result.errorMessage ?? 'refused';
      }

      /// The main's lines of sale [gid]: price, list and offer.
      Future<List<(double, int?, int?)>> sold(String gid) async {
        final db = t.host;
        final sale = await (db.select(db.salesInvoices)
              ..where((s) => s.globalId.equals(gid)))
            .getSingleOrNull();
        if (sale == null) return const [];
        final lines = await (db.select(db.salesInvoiceItems)
              ..where((l) => l.invoiceId.equals(sale.id))
              ..orderBy([(l) => OrderingTerm.asc(l.id)]))
            .get();
        return [for (final l in lines) (l.unitPrice, l.priceListId, l.offerId)];
      }

      String gid(String name) => 'ch-${engine.name}-$name';

      test('delivery then inside: 1.200 stays and the new line is 1.000, 2.200 '
          'together, from the branch to the main\'s invoice', () async {
        final delivery = await list('delivery', {null: 1.2});
        await atBranch();
        branch.cart.setOrderType('delivery');
        await tap(branch, juice);
        expect(shown(branch), ['1.0 x 1.2']);
        branch.cart.setOrderType('internal');
        await tap(branch, juice);
        expect(shown(branch), ['1.0 x 1.2', '1.0 x 1.0']);
        expect(branch.total, 2.2);

        expect(await sell(branch, 'internal', gid('out-in')), isNull);
        await fleetIdle(t);
        expect(await sold(gid('out-in')),
            [(1.2, delivery, null), (1.0, null, null)]);
      });

      test('inside then delivery: the main accepts the 1.000 line it was '
          'started with beside the 1.200 one', () async {
        final delivery = await list('delivery', {null: 1.2});
        await atBranch();
        await tap(branch, juice);
        branch.cart.setOrderType('delivery');
        await tap(branch, juice);
        await tap(branch, juice);
        expect(shown(branch), ['1.0 x 1.0', '2.0 x 1.2']);
        expect(await sell(branch, 'delivery', gid('in-out')), isNull);
        await fleetIdle(t);
        expect(await sold(gid('in-out')),
            [(1.0, null, null), (1.2, delivery, null)]);
      });

      test('a wholesale customer does not touch the line of a list; the others '
          'follow the customer', () async {
        await list('delivery', {null: 1.2});
        await runAsMain(t);
        await tap(main, juice);
        main.cart.setOrderType('delivery');
        await tap(main, juice);
        main.cart.setPriceLevel('wholesale');
        await offersApplied();
        expect(shown(main), ['1.0 x 0.9', '1.0 x 1.2']);
        await tap(main, juice);
        expect(shown(main), ['1.0 x 0.9', '2.0 x 1.2'],
            reason: 'the channel list comes before the customer');
      });

      test('a carton takes its own list price, else its card price; 12 pieces '
          'leave the stock', () async {
        final delivery = await list('delivery', {null: 1.2});
        await atBranch();
        branch.cart.setOrderType('delivery');
        await tap(branch, juice, unit: carton);
        expect(shown(branch), ['1.0 x 11.0'], reason: 'never 14.400');

        await runAsMain(t);
        await list('delivery', {carton.id: 13}, into: delivery);
        await atBranch();
        branch.cart.clearCart();
        branch.cart.setOrderType('delivery');
        await tap(branch, juice, unit: carton);
        expect(shown(branch), ['1.0 x 13.0']);
        final before = await m.scalar('SELECT quantity FROM inventory_balances '
            'WHERE product_id = $juice');
        expect(await sell(branch, 'delivery', gid('carton')), isNull);
        await fleetIdle(t);
        expect(await sold(gid('carton')), [(13.0, delivery, null)]);
        expect(
            await m.scalar('SELECT quantity FROM inventory_balances '
                'WHERE product_id = $juice'),
            before - 12);
      });

      test('two offers on a list price: the one of the higher priority alone, '
          '1.020, and the add-on after it, 1.520', () async {
        final delivery = await list('delivery', {null: 1.2});
        await list('delivery', {null: 1.2}, of: tea, into: delivery);
        await percentOff(10);
        final fifteen = await percentOff(15, priority: 5);
        await t.host.into(t.host.offerItems).insert(OfferItemsCompanion.insert(
            offerId: fifteen, productId: tea, quantity: 1));
        await atBranch();
        branch.cart.setOrderType('delivery');
        await tap(branch, juice);
        await tap(branch, tea, config: [cheese]);
        await offersApplied();
        expect(shown(branch), ['1.0 x 1.02', '1.0 x 1.52']);

        expect(await sell(branch, 'delivery', gid('offers')), isNull);
        await fleetIdle(t);
        expect(await sold(gid('offers')),
            [(1.02, delivery, fifteen), (1.52, delivery, fifteen)]);
        expect((await t.host.getOfferById(fifteen))!.currentUses, 1);
      });

      test('a bundle on list prices: 1.500 for the two, sold as an offer and not '
          'as a list; a list cheaper than the bundle keeps its price', () async {
        final delivery = await list('delivery', {null: 1.2});
        await list('delivery', {null: 1.2}, of: tea, into: delivery);
        final offer = await t.host.into(t.host.offers).insert(
            OffersCompanion.insert(
                name: 'طقم', offerPrice: 1.5, offerType: const Value('bundle')));
        for (final id in [juice, tea]) {
          await t.host.into(t.host.offerItems).insert(OfferItemsCompanion.insert(
              offerId: offer, productId: id, quantity: 1));
        }
        await atBranch();
        branch.cart.setOrderType('delivery');
        await tap(branch, juice, quantity: 2);
        await tap(branch, tea);
        await offersApplied();
        expect(shown(branch), ['1.0 x 0.75', '1.0 x 1.2', '1.0 x 0.75']);
        expect(await sell(branch, 'delivery', gid('bundle')), isNull);
        await fleetIdle(t);
        expect(await sold(gid('bundle')),
            [(0.75, null, offer), (1.2, delivery, null), (0.75, null, offer)]);

        await runAsMain(t);
        await list('delivery', {null: 0.6}, into: delivery);
        await list('delivery', {null: 0.6}, of: tea, into: delivery);
        main.cart.setOrderType('delivery');
        await tap(main, juice);
        await tap(main, tea);
        await offersApplied();
        expect(shown(main), ['1.0 x 0.6', '1.0 x 0.6']);
      });

      test('ten take the price of ten and nine go back: 11.000 then 10.800',
          () async {
        final delivery = await list('delivery', {null: 1.2});
        await list('delivery', {null: 1.1}, minQuantity: 10, into: delivery);
        await runAsMain(t);
        main.cart.setOrderType('delivery');
        await tap(main, juice, quantity: 9);
        expect(main.total, 10.8);
        await tap(main, juice);
        expect(shown(main), ['10.0 x 1.1']);
        expect(main.total, 11);
        main.cart.updateQuantity(0, 9);
        expect(shown(main), ['9.0 x 1.2']);
      });

      test('on the main itself: the list price needs no permission, and 1.000 '
          'on that channel needs one', () async {
        final delivery = await list('delivery', {null: 1.2});
        await runAsMain(t);
        main.cart.setOrderType('delivery');
        await tap(main, juice);
        expect(await sell(main, 'delivery', gid('host-list')), isNull);
        expect(await sold(gid('host-list')), [(1.2, delivery, null)]);

        main.cart.updatePrice(0, 1);
        expect(main.items.single.priceListId, isNull);
        expect(await sell(main, 'delivery', gid('host-low')),
            contains('pos_price_edit'));
        expect(await sold(gid('host-low')), isEmpty);

        // Naming a list and a live offer does not open the gate by itself.
        await t.host.customStatement('DELETE FROM price_list_items');
        await t.host.customStatement('DELETE FROM price_lists');
        final offer = await percentOff(10);
        final denied = await SalePermissionGate(t.host).check(SaleRequest(
          items: [
            main.items.single.copyWith(
                customPrice: 0.5, priceListId: delivery, offerId: offer),
          ],
          warehouseId: m.warehouse,
          userId: cashier(),
          paymentMethod: 'cash',
          paidAmount: 0.5,
          saleType: 'delivery',
        ));
        expect(denied?.message, contains('pos_price_edit'));
      });

      test('a held order comes back at its list price, and stays apart from a '
          'new line inside', () async {
        final delivery = await list('delivery', {null: 1.2});
        await runAsMain(t);
        main.cart.setOrderType('delivery');
        await tap(main, juice, quantity: 2);
        expect(await main.cart.holdOrder(), isNotNull);
        final held = (await t.host.watchHeldOrders().first).single;
        await main.cart.retrieveHeldOrder(held.id);
        await offersApplied();
        main.cart.setOrderType('internal');
        await tap(main, juice);
        expect(shown(main), ['2.0 x 1.2', '1.0 x 1.0']);
        expect(main.items.first.priceListId, delivery);
        expect(await sell(main, 'internal', gid('held')), isNull);
        expect(await sold(gid('held')),
            [(1.2, delivery, null), (1.0, null, null)]);
      });

      test('the order screen prices with the tables list, and the main collects '
          'it', () async {
        final tables = await list('tables', {null: 1.3});
        await runAsMain(t);
        await m.clear(0);
        final scope = main.app.read(tableCartScopeProvider.notifier)
          ..enter()
          ..startEmpty();
        await main.show(t.seed.tableIds[0]);
        await tap(main, juice, quantity: 2);
        expect(shown(main), ['2.0 x 1.3']);
        await main.submit();
        final paid = await main.collect(m, t.seed.tableIds[0], cashier());
        expect(paid.refusal, isNull);
        final line = (await (t.host.select(t.host.salesInvoiceItems)
                  ..where((l) => l.invoiceId.equals(paid.invoice!)))
                .get())
            .single;
        expect((line.unitPrice, line.priceListId), (1.3, tables));
        scope.leave();
        await tap(main, juice);
        expect(shown(main).last, '1.0 x 1.0', reason: 'back at the till');
      });

      group('a sale made while the main was down', () {
        Future<void> branchWholesale(double price) async {
          final db = t.fleet.cashier.db;
          await db.updateProduct((await db.getProductById(juice))!
              .copyWith(wholesalePrice: price));
        }

        /// Sells one juice at the branch with the main unreachable, runs
        /// [meanwhile] on the main, then lets the branch deliver.
        Future<void> offline(String saleType, String name,
            {required Future<void> Function() meanwhile, double? price}) async {
          await atBranch();
          await t.fleet.startWorker(t.fleet.cashier);
          await t.fleet.mainDown();
          if (saleType == 'delivery') branch.cart.setOrderType('delivery');
          await tap(branch, juice);
          if (price != null) {
            // A device whose own check was passed by another way.
            branch.cart.updatePrice(0, price);
            await branchWholesale(price);
          }
          expect(await sell(branch, saleType, gid(name)), isNull);
          await Future<void>.delayed(const Duration(milliseconds: 2100));
          await t.fleet.useMain();
          SyncInterceptor.currentUserId = admin();
          await meanwhile();
          await t.fleet.mainUp();
          await atBranch();
          await t.fleet.drain(t.fleet.cashier);
          await fleetIdle(t);
        }

        Future<List<SyncConflictLogItem>> reviews() async =>
            [
              for (final r in await t.host.select(t.host.syncConflictLog).get())
                if (r.resolution == 'pending_review') r,
            ];

        Future<void> juicePrice(double price) async {
          final row = (await t.host.getProductById(juice))!;
          await t.host.updateProductFromEntity(
              row.toEntity().copyWith(salePrice: price, wholesalePrice: price));
        }

        // Earlier tests leave reviews of their own sales behind.
        setUp(() => t.host.customStatement('DELETE FROM sync_conflict_log'));

        tearDown(() async {
          await runAsMain(t);
          final row = (await t.host.getProductById(juice))!;
          await t.host.updateProductFromEntity(
              row.toEntity().copyWith(salePrice: 1, wholesalePrice: 0.9));
          await branchWholesale(0.9);
          await t.host.customStatement('DELETE FROM sync_conflict_log');
          await t.fleet.cashier.db.customStatement('DELETE FROM sync_outbox');
        });

        test('at 1.000, raised to 1.300 before it arrived: kept at 1.000 and '
            'left for review', () async {
          await offline('internal', 'late-card',
              meanwhile: () => juicePrice(1.3));
          expect(await sold(gid('late-card')), [(1.0, null, null)]);
          final review = (await reviews()).single;
          expect(review.conflictTable, 'sales_invoices');
          expect(review.reason, allOf(contains('1.000'), contains('1.300')));
        });

        test('at a list price of 1.200, raised to 1.500: kept with its list and '
            'left for review', () async {
          final delivery = await list('delivery', {null: 1.2});
          await offline('delivery', 'late-list',
              meanwhile: () => list('delivery', {null: 1.5}, into: delivery));
          expect(await sold(gid('late-list')), [(1.2, delivery, null)]);
          expect(await reviews(), hasLength(1));
        });

        test('at 0.500, a price the item never had: refused as before',
            () async {
          await offline('internal', 'never',
              price: 0.5, meanwhile: () => juicePrice(1.3));
          expect(await sold(gid('never')), isEmpty);
          expect(await reviews(), isEmpty);
          final queued = await t.fleet.cashier.db
              .select(t.fleet.cashier.db.syncOutbox)
              .get();
          expect(queued.where((o) => o.targetTable == 'sales'),
              isNotEmpty,
              reason: 'the device still shows it');
        });

        test('no price changed: nothing to review', () async {
          await offline('internal', 'same', meanwhile: () async {});
          expect(await sold(gid('same')), [(1.0, null, null)]);
          expect(await reviews(), isEmpty);
        });
      });

      test('the reps\' app is sent neither a channel list nor a carton price',
          () async {
        final delivery = await list('delivery', {null: 1.2});
        final reps = await list('', {null: 0.95, carton.id: 10});
        final sent = (await CloudMasterExporter(t.host).build())['priceLists']
            as List<Map<String, Object?>>;
        final names = {
          for (final l in await t.host.select(t.host.priceLists).get())
            l.globalId: l.id,
        };
        final byId = {for (final l in sent) names[l['globalId']]: l};
        expect(byId[delivery]!['isActive'], isFalse);
        expect(byId[delivery]!['items'], isEmpty);
        expect(byId[reps]!['isActive'], isTrue);
        expect([
          for (final i in byId[reps]!['items'] as List) (i as Map)['price'],
        ], [
          0.95
        ]);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
