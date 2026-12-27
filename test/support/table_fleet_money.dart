// Money on the tables fleet: a taxed, stocked dish on the main, what a device
// sends to collect it, and the main's books before and after. NOT a test file.
//
// The dish is 86.207 + 16% = 100.000 with 13.793 of VAT and costs 40.000, on a
// main whose prices do NOT include tax: the only setting the table totals follow
// (see `tables_fleet_tax_test.dart`).
import 'dart:io';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart' show ApiResp;
import '../pg_e2e/pg_world.dart' show PgWorld;
import 'fleet_harness.dart';

double _money(num v) => (v * 1000).round() / 1000;

/// Rounds of a race: [full], or FLEET_ROUNDS when a shorter run is wanted.
int fleetRounds(int full) =>
    int.tryParse(Platform.environment['FLEET_ROUNDS'] ?? '') ?? full;

/// One line of an order, as a device sends it.
class Dish {
  const Dish(this.id, this.gid, this.price,
      {this.taxRate = 0, this.taxInside = false});
  final int id;
  final String gid;
  final double price;
  final double taxRate;

  /// [price] already holds the tax (`prices_include_tax`).
  final bool taxInside;

  @override
  bool operator ==(Object other) => other is Dish && other.id == id;
  @override
  int get hashCode => id;

  double lineNet(double quantity) => _money(
      taxInside ? price * quantity / (1 + taxRate / 100) : price * quantity);
  double lineTax(double quantity) => _money(taxInside
      ? price * quantity - lineNet(quantity)
      : lineNet(quantity) * taxRate / 100);
}

typedef Lines = Map<Dish, double>;

/// What the main's books hold; [since] gives what an action added.
class Books {
  const Books(this.values);
  final Map<String, double> values;

  Map<String, double> since(Books before) => {
        for (final e in values.entries)
          e.key: _money(e.value - before.values[e.key]!),
      };

  /// One table invoice of 100.000 for one dish, once in every book.
  static const oneDish = {
    'invoices': 1.0,
    'sales': 100.0,
    'tax': 13.793,
    'entries': 1.0,
    'revenue': 86.207,
    'vat': 13.793,
    'cost': 40.0,
    'stock': -1.0,
    'movements': 1.0,
    'settled': 1.0,
  };
  static final nothing = {for (final k in oneDish.keys) k: 0.0};
}

class FleetMoney {
  FleetMoney._(this.t, this.warehouse, this.dish, this.side);

  final TableFleet t;
  final int warehouse;

  /// 100.000 with its VAT, tracked in stock at a cost of 40.000.
  final Dish dish;

  /// 20.000 with its VAT, not tracked.
  final Dish side;

  /// The exempt dishes of [RestaurantSeed]: 10, 15, 2 and 3.
  Dish plain(int i) => Dish(
      t.seed.productIds[i], t.seed.productGids[i], RestaurantSeed.prices[i]);

  static Future<FleetMoney> seed(TableFleet t,
      {double stock = 5000, bool pricesIncludeTax = false}) async {
    final db = t.host;
    await db.setSetting('prices_include_tax', '$pricesIncludeTax');
    final warehouse = (await (db.select(db.warehouses)
              ..where((w) => w.branchId.equals(t.fleet.branch1)))
            .get())
        .first
        .id;
    final category = (await db.getProductById(t.seed.productIds[0]))!.categoryId;
    Future<Dish> product(String code, double price,
        {required bool stocked}) async {
      final gid = 'fleet-$code';
      final id = await db.insertProduct(ProductsCompanion.insert(
          code: code,
          name: code,
          categoryId: Value(category),
          salePrice: Value(price),
          costPrice: Value(stocked ? 40 : 0),
          taxRate: const Value(16),
          trackInventory: Value(stocked),
          globalId: Value(gid)));
      return Dish(id, gid, price, taxRate: 16, taxInside: pricesIncludeTax);
    }

    final dish =
        await product('taxed-dish', pricesIncludeTax ? 100 : 86.207, stocked: true);
    final side =
        await product('taxed-side', pricesIncludeTax ? 20 : 17.241, stocked: false);
    final services = PgWorld.services(db);
    await services.read(inventoryServiceProvider).createOpeningBalanceBond(
          warehouseId: warehouse,
          userId: t.fleet.userIds['admin'] ?? 1,
          items: [
            InventoryBondItemsCompanion.insert(
                bondId: 0,
                productId: dish.id,
                quantity: stock,
                unitCost: const Value(40)),
          ],
        );
    services.dispose();
    return FleetMoney._(t, warehouse, dish, side);
  }

  Future<double> scalar(String sql) async =>
      ((await t.host.customSelect(sql).getSingle()).data.values.single as num)
          .toDouble();

  /// Read in one statement, so a running sale is either in all or in none.
  Future<Books> books() async {
    const sale = "FROM journal_entry_lines l "
        'JOIN journal_entries e ON e.id = l.entry_id '
        'JOIN accounts a ON a.id = l.account_id '
        "WHERE e.reference_type IN ('sale', 'sales_invoice')";
    const invoices = "FROM sales_invoices WHERE sale_type = 'table'";
    final row = (await t.host.customSelect('SELECT '
            '(SELECT COUNT(*) $invoices) AS invoices, '
            '(SELECT COALESCE(SUM(total), 0) $invoices) AS sales, '
            '(SELECT COALESCE(SUM(tax), 0) $invoices) AS tax, '
            "(SELECT COUNT(*) FROM journal_entries "
            "WHERE reference_type IN ('sale', 'sales_invoice')) "
            'AS entries, '
            "(SELECT COALESCE(SUM(l.credit - l.debit), 0) $sale AND a.account_type = 'revenue') "
            'AS revenue, '
            "(SELECT COALESCE(SUM(l.credit - l.debit), 0) $sale AND a.code LIKE '2121%') "
            'AS vat, '
            "(SELECT COALESCE(SUM(l.debit - l.credit), 0) $sale AND a.account_type = 'expense') "
            'AS cost, '
            '(SELECT COALESCE(SUM(quantity), 0) FROM inventory_balances '
            'WHERE product_id = ${dish.id}) AS stock, '
            '(SELECT COUNT(*) FROM stock_movements WHERE product_id = ${dish.id}) '
            'AS movements, '
            "(SELECT COUNT(*) FROM table_order_payments WHERE status = 'settled') "
            'AS settled')
        .getSingle())
        .data;
    return Books({
      for (final e in row.entries) e.key: (e.value as num).toDouble(),
    });
  }

  Till till(FleetActor device) => Till(this, device);

  Future<TableOrder> order(String gid) => (t.host.select(t.host.tableOrders)
        ..where((o) => o.globalId.equals(gid)))
      .getSingle();

  Future<String> tableStatus(int table) async =>
      (await (t.host.select(t.host.restaurantTables)
                ..where((r) => r.id.equals(t.seed.tableIds[table])))
              .getSingle())
          .status;

  Future<List<TableOrder>> liveOn(int table) => (t.host.select(t.host.tableOrders)
        ..where((o) =>
            o.tableId.equals(t.seed.tableIds[table]) &
            o.status.isIn(const ['open', 'bill_requested'])))
      .get();

  /// Whatever a round left on [table] goes away, so the next one starts clean.
  Future<void> clear(int table) async {
    final session = TableSessionService(t.host);
    for (final o in await liveOn(table)) {
      for (final held in await session.pendingReservations(o.id)) {
        await session.releaseReservation(reservationId: held.id, reason: 'test');
      }
      final paid = (await order(o.globalId!)).paidAmount;
      if (paid > 0 && await session.amountDue(o.id) == 0) {
        await session.closeTable(
            tableId: o.tableId, userId: 1, userName: 'test');
      } else {
        await (t.host.update(t.host.tableOrders)
              ..where((x) => x.id.equals(o.id)))
            .write(const TableOrdersCompanion(status: Value('cancelled')));
      }
    }
    await t.host.updateTableStatus(t.seed.tableIds[table], 'available');
  }
}

/// A cashier device (or the phone) on the wire.
class Till {
  Till(this.m, this.device);
  final FleetMoney m;
  final FleetActor device;

  bool get _phone => identical(device, m.t.phone);

  /// Slowest answer any till got, for the «no command over 5 s» rule.
  static Duration slowest = Duration.zero;

  Future<ApiResp> post(String path, Object body, {String? key}) =>
      _timed(() => device.send('POST', path,
          body: body, idempotencyKey: key ?? newTableCommandKey()));

  Future<ApiResp> _timed(Future<ApiResp> Function() send) async {
    ApiRateLimiter.reset(); // every device here shares one address
    final watch = Stopwatch()..start();
    final answer = await send();
    if (watch.elapsed > slowest) slowest = watch.elapsed;
    return answer;
  }

  Future<ApiResp> run(TableOp op, Map<String, String> params,
          {Object body = const <String, Object>{}, String? key}) =>
      op.method == 'GET'
          ? _timed(() => device.send('GET', op.path(params, forPhone: _phone)))
          : post(op.path(params, forPhone: _phone), body, key: key);

  Future<ApiResp> tryOpen(int table, {String? key}) =>
      run(TableOp.open, {'tableGid': m.t.seed.tableGids[table]},
          body: {'guestCount': 2}, key: key);

  Future<String> open(int table) async {
    final answer = await tryOpen(table);
    expect(answer.status, 200, reason: '$answer');
    return TableCommandResult.fromJson(answer.json).orderGid!;
  }

  Future<ApiResp> cart(String order, Lines lines,
          {Lines base = const {}, bool kitchen = false, String? key}) =>
      run(TableOp.cart, {'orderGid': order},
          key: key,
          body: {
            'base': [
              for (final e in base.entries)
                {'productId': e.key.id, 'quantity': e.value},
            ],
            'lines': [
              for (final e in lines.entries)
                {
                  'productId': e.key.id,
                  'productGid': e.key.gid,
                  'productName': e.key.gid,
                  'quantity': e.value,
                  'unitPrice': e.key.price,
                  'taxRate': e.key.taxRate,
                },
            ],
            'sendToKitchen': kitchen,
          });

  Future<ApiResp> tax(String order, {bool enabled = true, String? key}) =>
      run(TableOp.tax, {'orderGid': order}, body: {'enabled': enabled}, key: key);

  /// A taxed order of [lines] on [table]; returns its gid.
  Future<String> serve(int table, Lines lines, {bool taxed = true}) async {
    final gid = await open(table);
    final cartAnswer = await cart(gid, lines);
    expect(cartAnswer.status, 200, reason: '$cartAnswer');
    if (taxed) {
      final taxAnswer = await tax(gid);
      expect(taxAnswer.status, 200, reason: '$taxAnswer');
    }
    return gid;
  }

  Future<ApiResp> hold(String order, Map<String, double> parts, {String? key}) =>
      run(TableOp.reservePayment, {'orderGid': order},
          key: key,
          body: {
            'parts': [
              for (final e in parts.entries)
                {
                  'paymentGid': e.key,
                  'amount': e.value,
                  if (parts.length > 1) 'splitLabel': e.key,
                },
            ],
          });

  Future<ApiResp> release(String payment) =>
      run(TableOp.releasePayment, {'paymentGid': payment},
          body: {'reason': 'test'});

  Future<TablePaymentState> payment(String gid) async {
    final answer = await run(TableOp.paymentStatus, {'paymentGid': gid});
    expect(answer.status, 200, reason: '$answer');
    return TablePaymentState.fromJson(answer.json);
  }

  /// What this device posts to `/api/sales` for [lines].
  Map<String, Object?> invoice(Lines lines, List<String>? payments,
      {String? globalId,
      double? cash,
      double bank = 0,
      double click = 0,
      String method = 'cash',
      bool taxed = true}) {
    double tax(MapEntry<Dish, double> e) =>
        taxed ? e.key.lineTax(e.value) : 0;
    final net = _money(
        lines.entries.fold<double>(0, (s, e) => s + e.key.lineNet(e.value)));
    final vat = _money(lines.entries.fold<double>(0, (s, e) => s + tax(e)));
    final total = _money(net + vat);
    final gid = globalId ?? UuidV7.generate();
    return {
      'invoiceNumber': 'T-${gid.substring(gid.length - 10)}',
      'globalId': gid,
      'saleType': kTableSaleType,
      kSaleTablePaymentGidsField: ?payments,
      'subtotal': net,
      'discount': 0,
      'tax': vat,
      'total': total,
      'paid': total,
      'paymentMethod': method,
      'cashAmount': cash ?? total - bank - click,
      'bankAmount': bank,
      'clickAmount': click,
      'branchId': m.t.fleet.branch1,
      'warehouseId': m.warehouse,
      'userId': m.t.fleet.userIds[device.username],
      'createdByUsername': device.username,
      'items': [
        for (final e in lines.entries)
          {
            'productId': e.key.id,
            'productGlobalId': e.key.gid,
            'quantity': e.value,
            'unitPrice': e.key.price,
            'taxRate': taxed ? e.key.taxRate : 0,
            'taxAmount': tax(e),
            'total': _money(e.key.lineNet(e.value) + tax(e)),
          },
      ],
    };
  }

  Future<ApiResp> sell(Map<String, Object?> invoice, {String? key}) =>
      post('/api/sales', invoice, key: key);

  /// Hold then invoice, as a cashier device does. `paid`, or the refusal's code.
  Future<String> collect(String order, Lines lines, {bool taxed = true}) async {
    final payment = newPaymentGid();
    final body = invoice(lines, [payment], taxed: taxed);
    final held = await hold(order, {payment: body['total']! as double});
    if (held.status != 200) return held.code ?? '$held';
    final sold = await sell(body);
    if (sold.status == 200) return 'paid';
    await release(payment);
    return sold.code ?? '$sold';
  }
}

/// From here on this process is the main. A device's background pull may still be
/// in flight: the server gives the process back to that device when it answers,
/// so the switch waits for it. Otherwise the main's own services take themselves
/// for a branch and ask themselves over the network.
Future<void> runAsMain(TableFleet t) async {
  await fleetIdle(t);
  await t.fleet.useMain();
}

/// The main's own screen: the production providers over the main's database.
/// Call [runAsMain] first.
class MainTill {
  MainTill(this.m)
      : providers = ProviderContainer(
            overrides: [databaseProvider.overrideWithValue(m.t.host)]);
  final FleetMoney m;
  final ProviderContainer providers;

  TableSessionService get session =>
      providers.read(tableSessionServiceProvider);
  TableCheckoutCoordinator get checkout =>
      providers.read(tableCheckoutCoordinatorProvider);

  /// The refusal of the last [sell].
  String? saleError;

  Future<int?> sell(int orderId,
      {bool taxed = true, bool pricesIncludeTax = false}) async {
    final total = await session.effectiveTotal(orderId);
    final result = await providers
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: [
            for (final i in await m.t.host.getTableOrderItems(orderId))
              CartItemEntity(
                productId: i.productId,
                productName: 'dish',
                productCode: 'dish',
                quantity: i.quantity,
                unitPrice: i.unitPrice,
                taxRate: i.taxRate,
              ),
          ],
          warehouseId: m.warehouse,
          branchId: m.t.fleet.branch1,
          userId: 1,
          paymentMethod: 'cash',
          paidAmount: total,
          cashAmount: total,
          cashOutsideDrawer: true, // no shift is opened in this fleet
          taxEnabled: taxed,
          taxPercent: 16,
          pricesIncludeTax: pricesIncludeTax,
          saleType: kTableSaleType,
          globalId: UuidV7.generate(),
          tablePaymentGids: session.takeHeldPaymentGids(kTableSaleType),
        ));
    saleError = result.errorMessage;
    return result.invoiceId;
  }

  Future<TableSettleOutcome> collect(int orderId,
          {Future<int?> Function()? post}) async =>
      checkout.settleFull(
        orderId: orderId,
        amount: await session.effectiveTotal(orderId),
        userId: 1,
        userName: 'main',
        postInvoice: post ?? () => sell(orderId),
      );
}

/// Until no request is in flight: while the in-process main serves one it is a
/// server for the WHOLE process, so a device's own code must not run beside it.
Future<void> fleetIdle(TableFleet t) async {
  if (!t.fleet.main.isServing) return;
  await t.fleet.settle();
  await Future<void>.delayed(const Duration(milliseconds: 320));
  var quiet = 0;
  while (quiet < 3) {
    final busy = t.faults.log.any((r) =>
        r.status == null &&
        r.fault != FleetFault.dropRequest &&
        !r.path.endsWith('/ws'));
    quiet = busy ? 0 : quiet + 1;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}
