// An addition linked to an item, ordered at a table: the collection takes that
// item out of the main's stock and the return puts it back. SQLite and
// PostgreSQL mains, collected on the main and on a branch.
// And a combo meal at a table: one order line at the meal price, its components
// on the invoice and out of the stock.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// A large shawarma with cheese uses 0.030 kg of «جبنة» (4.000 a kilo).
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/combo_cart_lines.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/entities/selected_modifier.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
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
    group('table addition stock on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late TableDesk main;
      late TableDesk branch;
      late int dish, cheeseItem, meal;
      late int order;
      late SelectedModifier large, cheese;
      late List<int> parts;
      late List<String> choices;

      Future<int> product(String code, double price, double cost,
          {bool stocked = true}) async {
        final id = await t.host.insertProduct(ProductsCompanion.insert(
            code: code,
            name: code,
            categoryId: Value(
                (await t.host.getProductById(t.seed.productIds[0]))!.categoryId),
            salePrice: Value(price),
            costPrice: Value(cost),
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
        dish = await product('SHAWARMA', 2.5, 1);
        cheeseItem = await product('CHEESE', 6, 4);
        final size = await db.createModifierGroup(
            name: 'الحجم', type: 'option', minSelect: 1, isRequired: true);
        final extras =
            await db.createModifierGroup(name: 'إضافات', maxSelect: 0);
        final largeId = await db.createModifierItem(
            groupId: size, name: 'كبير', extraPrice: 1);
        final cheeseId = await db.createModifierItem(
            groupId: extras, name: 'جبنة', extraPrice: 0.5);
        await db.setModifierItemStockLink(cheeseId,
            linkedProductId: cheeseItem, stockQuantity: 0.030);
        large = SelectedModifier(
            itemId: largeId,
            itemName: 'كبير',
            groupName: 'الحجم',
            extraPrice: 1,
            isOption: true);
        cheese = SelectedModifier(
            itemId: cheeseId,
            itemName: 'جبنة',
            groupName: 'إضافات',
            extraPrice: 0.5);
        await db.linkModifierToProduct(productId: dish, modifierGroupId: size);
        await db.linkModifierToProduct(
            productId: dish, modifierGroupId: extras, sortOrder: 1);

        // Meal 3.500: 2.500 + 1.000 + 0.500 at 16%, the drink exempt.
        meal = await product('MEAL', 3.5, 0, stocked: false);
        parts = [];
        choices = [];
        for (final (i, (code, price)) in const [
          ('MAIN', 2.5),
          ('FRIES', 1.0),
          ('DRINK', 0.5),
        ].indexed) {
          final id = await product(code, price, price / 2);
          if (code != 'DRINK') {
            await db.customStatement('UPDATE products SET tax_rate = 16, '
                'tax_exempt = 0 WHERE id = $id');
          }
          parts.add(id);
          final group = await db.saveComboGroup(
              productId: meal, name: code, sortOrder: i);
          choices.add(await db.addComboItem(
              groupId: group, componentProductId: id));
        }
        main = TableDesk(db);
        branch = TableDesk(t.fleet.cashier.db);
        // Both devices add the tax on top, as FleetMoney.seed set the main.
        await t.fleet.cashier.db.setSetting('prices_include_tax', 'false');
        // A cash refund needs an open shift; LOCK-1 lets a treasury manager
        // open one without a drawer of his own; the main also asks the return
        // permission of the cashier.
        for (final device in [db, t.fleet.cashier.db]) {
          final role =
              (await device.getUserById(t.fleet.userIds['cashier']!))!.user.roleId!;
          for (final p in await device.select(device.permissions).get()) {
            if (p.code == PermissionCodes.treasuryManage ||
                p.code == 'sales_return_create') {
              await device.addPermissionToRole(role, p.id);
            }
          }
        }
      });
      tearDownAll(() async {
        await fleetIdle(t);
        main.app.dispose();
        branch.app.dispose();
        await t.dispose();
      });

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
          'modifier_groups',
          'modifier_items',
          'product_modifier_groups',
          'combo_groups',
          'combo_items',
        ]);
        await TableReplicaSync(branch.db).refresh();
        await fleetIdle(t);
      }

      /// Grams of cheese that left the main's shelf since the seed.
      Future<int> grams() async => ((100 -
                  await m.scalar('SELECT quantity FROM inventory_balances '
                      'WHERE product_id = $cheeseItem')) *
              1000)
          .round();

      /// Two large with cheese and one large without, at [table] on [desk].
      Future<int> sellAtTable(TableDesk desk, int table) async {
        await desk.show(t.seed.tableIds[table]);
        final shawarma =
            await desk.app.read(productRepositoryProvider).getProductById(dish);
        desk.cart
            .addItem(shawarma!, quantity: 2, modifiers: [large, cheese]);
        desk.cart.addItem(shawarma, modifiers: [large]);
        await desk.submit(send: true);
        await fleetIdle(t);
        final sold = await desk.collect(m, t.seed.tableIds[table], cashier());
        expect(sold.refusal, isNull);
        return sold.invoice!;
      }

      /// One of the two cheese shawarmas back, then the other.
      Future<void> returnOne(TableDesk desk, int invoiceId) async {
        ApiRateLimiter.reset();
        final db = desk.db;
        final invoice = (await db.getSalesInvoiceById(invoiceId))!;
        final line = (await db.getSalesInvoiceItems(invoiceId))
            .firstWhere((l) => l.configJson!.contains('جبنة'));
        final p = (await db.getProductById(line.productId))!;
        if (await db.resolveOpenShiftForDrawer(cashier()) == null) {
          await db.openShift(cashier(), 50);
        }
        expect(
            await desk.app.read(returnsRepositoryProvider).processSalesReturn(
                  invoice: invoice,
                  returnQuantities: {line.id: 1},
                  productCache: {
                    p.id: ProductEntity(
                        id: p.id,
                        name: p.name,
                        code: p.code,
                        salePrice: p.salePrice,
                        costPrice: p.costPrice,
                        currentStock: p.currentStock,
                        minStock: p.minStock,
                        productType: p.productType,
                        trackInventory: p.trackInventory),
                  },
                  reason: 'test',
                  userId: cashier(),
                  userName: 'cashier',
                  permissionsPreVerified: true,
                ),
            isTrue);
        await fleetIdle(t);
      }

      test('on the main: 0.060 kg leave on collection, 0.030 come back with '
          'each returned dish', () async {
        ApiRateLimiter.reset();
        await runAsMain(t);
        await m.clear(0);
        final before = await grams();
        final sale = await sellAtTable(main, 0);
        expect(await grams() - before, 60);
        expect(
            await m.scalar('SELECT COUNT(*) FROM stock_movements WHERE '
                'product_id = $cheeseItem AND '
                'source_line_global_id IS NOT NULL'),
            1);
        await returnOne(main, sale);
        expect(await grams() - before, 30);
        await returnOne(main, sale);
        expect(await grams() - before, 0);
      });

      test('on a branch: the main\'s stock moves the same way', () async {
        ApiRateLimiter.reset();
        await runAsMain(t);
        await m.clear(1);
        await atBranch();
        final before = await grams();
        final sale = await sellAtTable(branch, 1);
        expect(await grams() - before, 60);
        await returnOne(branch, sale);
        await runAsMain(t);
        expect(await grams() - before, 30);
      });

      Future<List<double>> shelves() async => [
            for (final p in parts)
              await m.scalar('SELECT quantity FROM inventory_balances '
                  'WHERE product_id = $p'),
          ];

      test('a meal is one order line, and its components on the invoice: 3.990 '
          'with the drink exempt, from the main and from a branch', () async {
        ApiRateLimiter.reset();
        for (final (table, desk) in [(0, main), (1, branch)]) {
          await runAsMain(t);
          await m.clear(table);
          if (desk == branch) await atBranch();
          final tableId = t.seed.tableIds[table];
          await desk.show(tableId);
          // The desk opens untaxed orders: this one is taxed at 16% added.
          order = (await m.liveOn(table)).single.id;
          await (t.host.update(t.host.tableOrders)
                ..where((o) => o.id.equals(order)))
              .write(const TableOrdersCompanion(
                  taxEnabled: Value(true), taxRate: Value(0.16)));
          if (desk == branch) await atBranch();
          await desk.show(tableId);
          desk.cart.state = desk.cart.state.copyWith(
              items: await desk.db.comboCartLines(
                  CartItemEntity(
                      productId: meal,
                      productName: 'MEAL',
                      productCode: 'MEAL',
                      quantity: 1,
                      unitPrice: 3.5,
                      note: 'MAIN, FRIES, DRINK'),
                  choices,
                  newChoice: true));
          await desk.submit(send: true);
          await fleetIdle(t);

          Future<List<(double, double)>> rows() async => [
                for (final r in await (t.host.select(t.host.tableOrderItems)
                      ..where((i) => i.tableOrderId.equals(order))
                      ..orderBy([(i) => OrderingTerm.asc(i.id)]))
                    .get())
                  (r.quantity, r.unitPrice),
              ];
          expect(await rows(), [(1.0, 3.5)]);
          expect(await TableSessionService(t.host).effectiveTotal(order), 3.99);

          // Read back and sent again, it is still that one line.
          await desk.show(tableId);
          expect(desk.items.map((i) => i.productId), [meal, ...parts]);
          await desk.submit();
          await fleetIdle(t);
          expect(await rows(), [(1.0, 3.5)]);

          final before = await shelves();
          final sold = await desk.collect(m, tableId, cashier());
          expect(sold.refusal, isNull);
          await runAsMain(t);
          final invoice = (await m.scalar(
                  "SELECT MAX(id) FROM sales_invoices WHERE sale_type = 'table'"))
              .toInt();
          expect((await t.host.getSalesInvoiceById(invoice))!.total, 3.99);
          expect([
            for (final l in await t.host.getSalesInvoiceItems(invoice))
              l.productId,
          ]..sort(), [meal, ...parts]..sort());
          final after = await shelves();
          expect([for (var i = 0; i < 3; i++) before[i] - after[i]], [1, 1, 1]);
        }
      });

      test('a phone that knows no combo cannot order the meal', () async {
        await runAsMain(t);
        await m.clear(0);
        await main.show(t.seed.tableIds[0]);
        main.cart.addItem(
            (await main.app.read(productRepositoryProvider).getProductById(dish))!,
            modifiers: [large]);
        await main.submit();
        final gid = (await m.liveOn(0)).single.globalId!;
        final command = TableCommand.parse(TableOp.cart,
            params: {'orderGid': gid},
            idempotencyKey: newTableCommandKey(),
            body: {
              'base': [
                {'productId': dish, 'quantity': 1},
              ],
              'lines': [
                {
                  'productId': meal,
                  'productGid': 'gid-MEAL',
                  'productName': 'MEAL',
                  'quantity': 1,
                  'unitPrice': 3.5,
                  'taxRate': 0,
                },
              ],
              'sendToKitchen': false,
            }) as SubmitTableCartCommand;
        await expectLater(
            TableKitchenCommands(t.host).submitCart(
                TableActor(
                    userId: cashier(),
                    userName: 'cashier',
                    origin: TableOrigin.phone,
                    canCancelSent: true),
                command),
            throwsA(isA<TableApiException>().having((e) => e.serverMessage,
                'message', contains('تحديث التطبيق'))));
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
