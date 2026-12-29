// What a table line carries besides its product, price and text: its selling
// unit with the factor, its additions by identity, and the price the main
// agreed to when it was ordered. From the order screen to the kitchen, another
// device, the phone, the invoice and the stock; SQLite and PostgreSQL mains.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// Cola is 0.500 a piece and 5.000 a carton of 12. The shawarma is 2.500, large
// is +1.000 and cheese +0.500: a large with cheese is 4.000.
@Timeout(Duration(minutes: 12))
library;

import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_invoice_edit_reconciler.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/services/pos_item_entry.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_kitchen_commands.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_desk.dart';
import '../support/table_fleet_money.dart';

const _large = '(الحجم: كبير)';
const _regular = '(الحجم: عادي)';
const _cheese = '+جبنة 0.500 JOD';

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
    group('table line units and config on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late TableDesk main;
      late TableDesk branch;
      late int cola, dish, tea, largeId, cheeseId;
      late PosEntryUnit carton;
      late SelectedModifier regular, large, cheese;
      final printed = <KitchenTicketPrintJob>[];
      var next = 0;
      late int table;

      Future<int> product(String code, String name, double price) async {
        final id = await t.host.insertProduct(ProductsCompanion.insert(
            code: code,
            name: name,
            categoryId: Value(
                (await t.host.getProductById(t.seed.productIds[0]))!
                    .categoryId),
            salePrice: Value(price),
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

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        final db = t.host;
        cola = await product('COLA', 'كولا', 0.5);
        tea = await product('TEA', 'شاي', 2.5);
        dish = await product('SHAWARMA', 'شاورما', 2.5);
        await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
            productId: cola,
            unitName: 'حبة',
            salePrice: const Value(0.5),
            isBaseUnit: const Value(true),
            globalId: const Value('unit-piece')));
        final unitId = await db.into(db.productUnits).insert(
            ProductUnitsCompanion.insert(
                productId: cola,
                unitName: 'كرتونة',
                quantityInBase: const Value(12),
                salePrice: const Value(5),
                globalId: const Value('unit-carton')));
        carton = PosEntryUnit(
            id: unitId, name: 'كرتونة', quantityInBase: 12, salePrice: 5);

        final size = await db.createModifierGroup(
            name: 'الحجم', type: 'option', minSelect: 1, isRequired: true);
        final extras =
            await db.createModifierGroup(name: 'إضافات', maxSelect: 0);
        final regularId =
            await db.createModifierItem(groupId: size, name: 'عادي');
        largeId = await db.createModifierItem(
            groupId: size, name: 'كبير', extraPrice: 1, sortOrder: 1);
        cheeseId = await db.createModifierItem(
            groupId: extras, name: 'جبنة', extraPrice: 0.5);
        SelectedModifier picked(int id, String name, String group, double extra,
                {bool option = false}) =>
            SelectedModifier(
                itemId: id,
                itemName: name,
                groupName: group,
                extraPrice: extra,
                isOption: option);
        regular = picked(regularId, 'عادي', 'الحجم', 0, option: true);
        large = picked(largeId, 'كبير', 'الحجم', 1, option: true);
        cheese = picked(cheeseId, 'جبنة', 'إضافات', 0.5);
        await db.linkModifierToProduct(productId: dish, modifierGroupId: size);
        await db.linkModifierToProduct(
            productId: dish, modifierGroupId: extras, sortOrder: 1);

        main = TableDesk(db);
        branch = TableDesk(t.fleet.cashier.db);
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

      int tableId() => t.seed.tableIds[table];
      int cashier() => t.fleet.userIds['cashier']!;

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
          'modifier_groups',
          'modifier_items',
          'product_modifier_groups',
        ]);
        await TableReplicaSync(branch.db).refresh();
        await fleetIdle(t);
      }

      Future<void> addCola(TableDesk desk, double quantity,
          {PosEntryUnit? unit}) async {
        final product =
            await desk.app.read(productRepositoryProvider).getProductById(cola);
        final entered = await PosItemEntry(desk.app.read)
            .add(product!, quantity: quantity, unit: unit);
        expect(entered.outcome, PosEntryOutcome.added);
      }

      Future<void> addDish(TableDesk desk, List<SelectedModifier> config,
          {double quantity = 1, String? note}) async {
        final product =
            await desk.app.read(productRepositoryProvider).getProductById(dish);
        desk.cart.addItem(product!,
            quantity: quantity, modifiers: config, itemNote: note);
      }

      /// Two large with cheese and one regular: 10.500.
      Future<void> twoWays(TableDesk desk) async {
        await desk.show(tableId());
        await addDish(desk, [large, cheese], quantity: 2);
        await addDish(desk, [regular]);
        expect(desk.total, 10.5);
      }

      Future<List<TableOrderItem>> rows(int order) =>
          (t.host.select(t.host.tableOrderItems)
                ..where((i) => i.tableOrderId.equals(order))
                ..orderBy([(i) => OrderingTerm.asc(i.id)]))
              .get();

      Future<int> hostOrder() async => (await m.liveOn(table)).single.id;
      Future<String> hostOrderGid() async =>
          (await m.liveOn(table)).single.globalId!;

      Future<double> total() async =>
          TableSessionService(t.host).effectiveTotal(await hostOrder());

      List<String> units(Iterable<TableOrderItem> of) => [
            for (final i in of)
              '${i.quantity} x ${i.unitPrice} ${i.unitName}×${i.quantityInBase}',
          ];

      /// The additions of a stored config: `كبير 1.0 x1`.
      List<String> mods(String? config) => [
            for (final a in (config == null
                ? const <Object?>[]
                : (jsonDecode(config) as Map)['mods'] as List? ?? const []))
              '${(a as Map)['n']} ${a['p']} x${a['q']}',
          ];

      Future<String> gidOf(int modifier) async => (await t.host
              .customSelect(
                  'SELECT global_id FROM modifier_items WHERE id = $modifier')
              .getSingle())
          .read<String>('global_id');

      Future<double> stock(int product) => m.scalar(
          'SELECT quantity FROM inventory_balances WHERE product_id = $product');

      /// The lines of the newest table invoice on the main.
      Future<List<SalesInvoiceItem>> invoiced() async {
        final id = (await m.scalar(
                "SELECT MAX(id) FROM sales_invoices WHERE sale_type = 'table'"))
            .toInt();
        return (t.host.select(t.host.salesInvoiceItems)
              ..where((i) => i.invoiceId.equals(id))
              ..orderBy([(i) => OrderingTerm.asc(i.id)]))
            .get();
      }

      /// The cart prices its offers behind the add; PostgreSQL takes real time.
      Future<void> offersApplied() =>
          Future<void>.delayed(const Duration(milliseconds: 1500));

      List<String> sheets() => [
            for (final job in printed)
              for (final l in job.lines)
                '${job.ticket.isCancel ? 'cancel ' : ''}'
                    '${l.quantity} ${l.note}',
          ];

      test('two cartons on the main: the line keeps the unit and its factor, '
          'another device reads them, 24 pieces leave the stock', () async {
        await main.show(tableId());
        await addCola(main, 2, unit: carton);
        await main.submit();
        expect(units(await rows(main.order)), ['2.0 x 5.0 كرتونة×12.0']);

        await atBranch();
        await branch.show(tableId());
        expect([
          for (final i in branch.items)
            (i.selectedUnitName, i.quantityInBase, i.effectivePrice),
        ], [
          ('كرتونة', 12.0, 5.0),
        ]);

        await runAsMain(t);
        final before = await stock(cola);
        final sold = await main.collect(m, tableId(), cashier());
        expect(sold.refusal, isNull);
        final line = (await invoiced()).single;
        expect((line.quantity, line.unitName, line.quantityInBase, line.total),
            (2.0, 'كرتونة', 12.0, 10.0));
        expect(await stock(cola), before - 24);
      });

      test('twelve cartons sold by a branch: 144 pieces leave the main\'s '
          'stock, and its invoice names the unit', () async {
        await atBranch();
        await branch.show(tableId());
        await addCola(branch, 12, unit: carton);
        await branch.submit();
        await fleetIdle(t);
        expect(units(await rows(await hostOrder())), ['12.0 x 5.0 كرتونة×12.0']);

        final before = await stock(cola);
        final sold = await branch.collect(m, tableId(), cashier());
        expect(sold.refusal, isNull);
        final line = (await invoiced()).single;
        expect((line.quantity, line.unitName, line.quantityInBase, line.total),
            (12.0, 'كرتونة', 12.0, 60.0));
        expect(await stock(cola), before - 144);
      });

      test('a carton and a piece are two lines for the order and for the '
          'kitchen; swapping a sent carton for a piece cancels the carton',
          () async {
        await main.show(tableId());
        await addCola(main, 1, unit: carton);
        await addCola(main, 1);
        await main.submit(send: true);
        expect(await total(), 5.5);
        expect(sheets(), ['1.0 [كرتونة ×12]', '1.0 null']);

        printed.clear();
        await main.show(tableId());
        expect(main.items, hasLength(2));
        main.cart.removeFromCart(0);
        await addCola(main, 1);
        await main.submit(send: true);
        expect(sheets(), [
          '1.0 زيادة',
          'cancel 1.0 إلغاء — [كرتونة ×12]',
        ]);
        expect(await total(), 1);
      });

      test('a branch cashier who may not cancel cannot swap a sent carton for '
          'a piece', () async {
        await main.show(tableId());
        await addCola(main, 1, unit: carton);
        await main.submit(send: true);
        final gid = await hostOrderGid();
        Map<String, Object?> line(double price, [Map<String, Object?>? unit]) =>
            {
              'productId': cola,
              'productGid': 'gid-COLA',
              'productName': 'كولا',
              'quantity': 1,
              'unitPrice': price,
              'taxRate': 0,
              ...?unit,
            };
        final swap = TableCommand.parse(TableOp.cart,
            params: {'orderGid': gid},
            idempotencyKey: newTableCommandKey(),
            body: {
              'base': [
                {'productId': cola, 'quantity': 1},
              ],
              'baseLines': [
                line(5, {'unitName': 'كرتونة', 'quantityInBase': 12}),
              ],
              'lines': [line(0.5)],
              'sendToKitchen': true,
            }) as SubmitTableCartCommand;
        final kitchen = TableKitchenCommands(t.host);
        TableActor waiter({required bool mayCancel}) => TableActor(
            userId: cashier(),
            userName: 'cashier',
            origin: TableOrigin.branch,
            canCancelSent: mayCancel);
        await expectLater(
            kitchen.submitCart(waiter(mayCancel: false), swap),
            throwsA(isA<TableApiException>()
                .having((e) => e.permission, 'permission', 'tables_cancel')));
        expect(await total(), 5);
        await kitchen.submitCart(waiter(mayCancel: true), swap);
        expect(await total(), 0.5);
      });

      test('an edited invoice keeps the unit and the additions of its lines',
          () async {
        await twoWays(main);
        await addCola(main, 1, unit: carton);
        await main.submit();
        expect((await main.collect(m, tableId(), cashier())).refusal, isNull);
        final sold = await invoiced();
        final invoice = await (t.host.select(t.host.salesInvoices)
              ..where((i) => i.id.equals(sold.first.invoiceId)))
            .getSingle();
        await SalesInvoiceEditReconciler(t.host).replaceLines(
            invoice, invoice.id, m.warehouse, [
          for (final l in sold)
            CartItemEntity(
              productId: l.productId,
              productName: '',
              productCode: '',
              quantity: l.quantity + 1,
              unitPrice: l.unitPrice,
              note: l.note,
              selectedUnitName: l.unitName,
              quantityInBase: l.quantityInBase,
            ),
        ]);
        final edited = await invoiced();
        expect([for (final l in edited) (l.quantity, l.unitName)],
            [(3.0, null), (2.0, null), (2.0, 'كرتونة')]);
        expect([for (final l in edited) mods(l.configJson)],
            [for (final l in sold) mods(l.configJson)]);
        expect(mods(edited.first.configJson), ['كبير 1.0 x1', 'جبنة 0.5 x1']);
      });
      test('the additions go by identity to the order and to the invoice, from '
          'the main and from a branch', () async {
        final wanted = [
          ['كبير 1.0 x1', 'جبنة 0.5 x1'],
          ['عادي 0.0 x1'],
        ];
        final identities = [await gidOf(largeId), await gidOf(cheeseId)];
        for (final desk in [main, branch]) {
          if (desk == branch) {
            await m.clear(table);
            await atBranch();
          }
          await twoWays(desk);
          await desk.submit();
          await fleetIdle(t);
          final saved = await rows(await hostOrder());
          expect([for (final r in saved) mods(r.configJson)], wanted);
          expect([
            for (final a in (jsonDecode(saved.first.configJson!) as Map)['mods']
                as List)
              (a as Map)['i'],
          ], identities);

          final before = await stock(dish);
          final sold = await desk.collect(m, tableId(), cashier());
          expect(sold.refusal, isNull);
          final lines = await invoiced();
          expect([for (final l in lines) (l.quantity, l.unitPrice, l.note)], [
            (2.0, 4.0, '$_large | $_cheese'),
            (1.0, 2.5, _regular),
          ]);
          expect([for (final l in lines) mods(l.configJson)], wanted);
          expect(await stock(dish), before - 3);
        }
      });

      test('the dish and the cheese go up and the cheese is switched off '
          'during the meal: a cashier who may not edit prices collects 10.500',
          () async {
        addTearDown(() async {
          await t.host.customStatement(
              'UPDATE products SET sale_price = 2.5 WHERE id = $dish');
          await t.host.updateModifierItem(
              id: cheeseId,
              name: 'جبنة',
              extraPrice: 0.5,
              isDefault: false,
              isActive: true);
        });
        for (final desk in [main, branch]) {
          if (desk == branch) {
            await runAsMain(t);
            await m.clear(table);
            await t.host.customStatement(
                'UPDATE products SET sale_price = 2.5 WHERE id = $dish');
            await t.host.updateModifierItem(
                id: cheeseId,
                name: 'جبنة',
                extraPrice: 0.5,
                isDefault: false,
                isActive: true);
            await atBranch();
          }
          await twoWays(desk);
          await desk.submit();
          await fleetIdle(t);
          await runAsMain(t);
          await t.host.customStatement(
              'UPDATE products SET sale_price = 3, '
              'last_modified_at = ${DateTime.now().millisecondsSinceEpoch ~/ 1000 + 5} '
              'WHERE id = $dish');
          await t.host.updateModifierItem(
              id: cheeseId,
              name: 'جبنة',
              extraPrice: 0.9,
              isDefault: false,
              isActive: false);
          if (desk == branch) await atBranch();

          await desk.show(tableId());
          expect(desk.total, 10.5);
          expect([for (final m in desk.items.first.modifiers) m.itemId],
              [largeId, cheeseId]);
          final sold = await desk.collect(m, tableId(), cashier());
          expect(sold.refusal, isNull);
          expect([for (final l in await invoiced()) l.unitPrice], [4.0, 2.5]);
        }
      });

      test('an offer that ended during the meal is still collected at 2.250',
          () async {
        final offer = await t.host.into(t.host.offers).insert(
            OffersCompanion.insert(
                name: 'شاي اليوم',
                offerPrice: 0,
                offerType: const Value('percentage'),
                discountValue: const Value(10)));
        await t.host.into(t.host.offerItems).insert(
            OfferItemsCompanion.insert(
                offerId: offer, productId: tea, quantity: 1));
        await main.show(tableId());
        final product = await main.app
            .read(productRepositoryProvider)
            .getProductById(tea);
        main.cart.addItem(product!);
        await offersApplied();
        expect(main.items.single.effectivePrice, 2.25);
        await main.submit();
        expect([for (final r in await rows(main.order)) r.offerId], [offer]);

        await (t.host.update(t.host.offers)..where((o) => o.id.equals(offer)))
            .write(const OffersCompanion(isActive: Value(false)));
        // Opened again, and something else is added: the tea keeps its price.
        await main.show(tableId());
        await addCola(main, 1);
        await offersApplied();
        expect(main.total, 2.75);
        await main.submit();
        final sold = await main.collect(m, tableId(), cashier());
        expect(sold.refusal, isNull);
        final lines = await invoiced();
        expect([for (final l in lines) (l.unitPrice, l.offerId)],
            [(2.25, offer), (0.5, null)]);
      });

      test('a price no rule explains is not made good by the order: the sale '
          'still asks for the permission', () async {
        await main.show(tableId());
        await main.submit();
        final device = m.till(t.branchA);
        final gid = await hostOrderGid();
        final answer = await device.run(TableOp.cart, {'orderGid': gid}, body: {
          'base': <Object>[],
          'baseLines': <Object>[],
          'lines': [
            {
              'productId': dish,
              'productGid': 'gid-SHAWARMA',
              'productName': 'شاورما',
              'quantity': 1,
              'unitPrice': 0.6,
              'taxRate': 0,
              'note': '$_large | $_cheese',
              // The device vouches for its own price.
              'config': jsonEncode({
                'v': 1,
                'b': 0.1,
                'mods': [
                  {'g': 'x', 'i': await gidOf(cheeseId), 'n': 'جبنة', 'q': 1, 'p': 0.5},
                ],
              }),
            },
          ],
          'sendToKitchen': false,
        });
        expect(answer.status, 200, reason: '$answer');
        final sold = await main.collect(m, tableId(), cashier());
        expect(sold.refusal, contains('permission_denied:pos_price_edit'));
      });

      test('the phone of the old release adds a piece: the carton stays 5.000 '
          'and the shawarma 4.000', () async {
        await main.show(tableId());
        await addCola(main, 1, unit: carton);
        await addDish(main, [large, cheese]);
        await main.submit(send: true);
        printed.clear();
        final gid = await hostOrderGid();
        final carbon = Dish(cola, 'gid-COLA', 0.01);
        final shawarma = Dish(dish, 'gid-SHAWARMA', 0.01);
        final answer = await m.till(t.phone).cart(
            gid, {carbon: 2, shawarma: 1},
            base: {carbon: 1, shawarma: 1}, kitchen: true);
        expect(answer.status, 200, reason: '$answer');
        expect(units(await rows(await hostOrder())), [
          '1.0 x 5.0 كرتونة×12.0',
          '1.0 x 4.0 null×1.0',
          '1.0 x 0.5 null×1.0',
        ]);
        expect(sheets(), ['1.0 null']);
      });

      test('a phone that knows lines reads unit and additions, sends them '
          'back, and its new carton is priced by the main', () async {
        await main.show(tableId());
        await addDish(main, [large, cheese]);
        await main.submit(send: true);
        printed.clear();
        final phone = m.till(t.phone);
        final gid = await hostOrderGid();
        final live = await phone.run(TableOp.live, const {});
        final order = ((live.json['orders'] as List)
            .singleWhere((o) => (o as Map)['gid'] == gid)) as Map;
        final held = ((order['items'] as List).single as Map)
            .cast<String, Object?>();
        expect(mods(held['config'] as String?), ['كبير 1.0 x1', 'جبنة 0.5 x1']);

        final base = {
          for (final k in const [
            'productId', 'productGid', 'productName', 'quantity', //
            'unitPrice', 'config',
          ])
            k: held[k],
          'note': held['notes'],
        };
        final answer = await phone.run(TableOp.cart, {'orderGid': gid}, body: {
          'base': [
            {'productId': dish, 'quantity': 1},
          ],
          'baseLines': [base],
          'lines': [
            base,
            {
              'productId': cola,
              'productGid': 'gid-COLA',
              'productName': 'كولا',
              'quantity': 1,
              'unitPrice': 0,
              'unitName': 'كرتونة',
              'quantityInBase': 12,
            },
          ],
          'sendToKitchen': true,
        });
        expect(answer.status, 200, reason: '$answer');
        expect(units(await rows(await hostOrder())), [
          '1.0 x 4.0 null×1.0',
          '1.0 x 5.0 كرتونة×12.0',
        ]);
        expect(sheets(), ['1.0 [كرتونة ×12]']);
        expect(await total(), 9);
      });

      test('part of the order moves with its unit and its additions', () async {
        await main.show(tableId());
        await addCola(main, 2, unit: carton);
        await addDish(main, [large, cheese], quantity: 2);
        await main.submit();
        final from = main.order;
        final other = (table + 1) % t.seed.tableIds.length;
        await m.clear(other);
        await TableSessionService(t.host).partialTransferOrder(
          fromTableId: tableId(),
          toTableId: t.seed.tableIds[other],
          itemQuantities: {for (final r in await rows(from)) r.id: 1},
          userId: 1,
          userName: 'u',
        );
        final moved = await rows((await m.liveOn(other)).single.id);
        expect(units(moved), ['1.0 x 5.0 كرتونة×12.0', '1.0 x 4.0 null×1.0']);
        expect(mods(moved.last.configJson), ['كبير 1.0 x1', 'جبنة 0.5 x1']);
        await m.clear(other);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}