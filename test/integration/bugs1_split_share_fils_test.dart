// BUGS-1 (م-4): a dish split between guests must not strand the table by one
// fils after the first of them has paid. The real cart, loader, coordinator and
// sale; the port stands for the dialog without its payment sheet.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/domain/models/table_charge_check.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_loader.dart';
import 'package:picpos_erp/services/split_settlement_runner.dart';
import 'package:picpos_erp/services/table_bill_split_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer app;
  late int seq;

  setUp(() async {
    SyncInterceptor.instance = null;
    DiagnosticLogger.enableTestMode();
    seq = 0;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    await db.ensureSystemCashParties();
    await db.openShift(1, 0);
    app = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
    ]);
  });
  tearDown(() async {
    app.dispose();
    await db.close();
  });

  /// A table with [quantity] of one dish at [price].
  Future<({int table, int order, int item})> serve(double quantity, double price,
      {double discount = 0, bool tax = false}) async {
    final n = ++seq;
    final dish = await db.insertProduct(ProductsCompanion.insert(
        code: 'SPL-$n',
        name: 'dish $n',
        salePrice: Value(price),
        taxRate: const Value(16),
        trackInventory: const Value(false)));
    final session = app.read(tableSessionServiceProvider);
    final table = await db.createTable(name: 'S$n');
    final order = await session.openTable(
        tableId: table, guestCount: 2, userId: 1, userName: 'u', taxRate: 0.16);
    await db.addOrUpdateTableOrderItem(
        orderId: order,
        productId: dish,
        quantity: quantity,
        unitPrice: price,
        taxRate: 16);
    if (tax) {
      await session.setOrderTax(
          orderId: order, enabled: true, userId: 1, userName: 'u');
    }
    if (discount > 0) {
      await session.setOrderDiscount(
          orderId: order,
          type: 'percent',
          value: discount,
          userId: 1,
          userName: 'u');
    }
    return (
      table: table,
      order: order,
      item: (await db.getTableOrderItems(order)).single.id
    );
  }

  Future<SplitPlan> plan(({int table, int order, int item}) t,
      List<double> quantities) async {
    final session = app.read(tableSessionServiceProvider);
    final shares = await session.lineShares(t.order);
    return TableBillSplitService.toPlan(TableBillSplitService.compute(
      personCount: quantities.length,
      assignments: {
        t.item: {for (final (i, q) in quantities.indexed) i: q},
      },
      lines: TableBillSplitService.buildLines(
        items: [
          for (final r in await db.getTableOrderItems(t.order))
            (
              itemId: r.id,
              name: 'dish',
              quantity: r.quantity,
              unitPrice: r.unitPrice
            ),
        ],
        lineTotals: shares.totals,
        includedTaxes: shares.includedTaxes,
        discountTotal: (await session.totalsFor(t.order)).discount,
      ),
    ));
  }

  Future<List<SalesInvoiceData>> invoices() =>
      (db.select(db.salesInvoices)..orderBy([(s) => OrderingTerm.asc(s.id)]))
          .get();

  test('2 × 1.350 less 5% between two: 1.282 and 1.283, both paid', () async {
    final t = await serve(2, 1.350, discount: 5);
    final split = await plan(t, [1, 1]);
    expect([for (final p in split.parts) p.amount], [1.282, 1.283]);

    final result = await SplitSettlementRunner(_Port(app, t.table, t.order, split))
        .run(previewSum: 2.565);
    expect(result.status, SplitRunStatus.success, reason: result.message);
    expect([for (final i in await invoices()) (i.total, i.paid)],
        [(1.282, 1.282), (1.283, 1.283)]);
    expect(await app.read(tableSessionServiceProvider).amountDue(t.order), 0);
  });

  test('whatever the price and the discount: every guest pays, or nobody has',
      () async {
    var paid = 0, refused = 0;
    for (final tax in [false, true]) {
      for (final discount in [0.0, 5.0, 12.5]) {
        for (final (quantity, shares) in [
          (2.0, [1.0, 1.0]),
          (1.0, [0.333, 0.333, 0.334]),
          (3.0, [1.0, 1.0, 1.0]),
        ]) {
          for (final price in [1.350, 0.505, 2.015]) {
            final what = '$quantity × $price −$discount% tax=$tax';
            final before = (await invoices()).length;
            final t = await serve(quantity, price, discount: discount, tax: tax);
            final split = await plan(t, shares);
            final sum = split.parts.fold<double>(0, (s, p) => s + p.amount);
            final result =
                await SplitSettlementRunner(_Port(app, t.table, t.order, split))
                    .run(previewSum: sum);
            final issued = (await invoices()).skip(before).toList();
            if (result.status == SplitRunStatus.success) {
              paid++;
              expect([for (final i in issued) i.total],
                  [for (final p in split.parts) p.amount],
                  reason: what);
              expect(
                  tableMoneyUnits(await app
                      .read(tableSessionServiceProvider)
                      .amountDue(t.order)),
                  0,
                  reason: what);
            } else {
              refused++;
              expect(result.status, SplitRunStatus.aborted, reason: what);
              expect(issued, isEmpty,
                  reason: '$what: a guest has paid and the table is stuck');
              expect(result.message, contains('حصّةُ'), reason: what);
            }
          }
        }
      }
    }
    // The refusals are orders without a discount to carry the fils.
    expect(paid, greaterThan(refused * 2), reason: 'paid=$paid of ${paid + refused}');
  }, timeout: const Timeout(Duration(minutes: 6)));
}

class _Port implements SplitSettlementPort, SplitShareAligner {
  _Port(this.app, this.table, this.order, this.plan);
  final ProviderContainer app;
  final int table, order;
  final SplitPlan plan;

  @override
  Future<SplitPlan> buildPlan() async => plan;
  @override
  Future<List<SplitPart>> unsettledParts(SplitPlan plan) => app
      .read(tableCheckoutCoordinatorProvider)
      .unsettledParts(orderId: order, plan: plan);
  @override
  Future<int?> settledInvoiceId() =>
      app.read(tableCheckoutCoordinatorProvider).settledInvoiceId(order);
  @override
  Future<int> reservePart(SplitPart part) => app
      .read(tableCheckoutCoordinatorProvider)
      .reservePart(orderId: order, part: part);
  @override
  Future<List<int>> reserveParts(List<SplitPart> parts) => app
      .read(tableCheckoutCoordinatorProvider)
      .reserveParts(orderId: order, parts: parts);
  @override
  Future<void> confirmPart(int reservationId, int invoiceId) => app
      .read(tableCheckoutCoordinatorProvider)
      .confirmPart(reservationId: reservationId, invoiceId: invoiceId);
  @override
  Future<void> releaseReservations(List<int> ids) =>
      app.read(tableCheckoutCoordinatorProvider).releaseReservations(ids);

  @override
  Future<double> fillCart(Map<int, double>? itemQuantities) async {
    final db = app.read(databaseProvider);
    await fillCartFromTableOrder(app.read,
        order: await db.getActiveOrderForTable(table),
        rows: await db.getTableOrderItems(order),
        quantities: itemQuantities);
    return app.read(cartControllerProvider).total;
  }

  @override
  double alignCart(double share) => alignCartToShare(app.read, share);

  @override
  Future<SplitCharge?> choosePayment(double total) async => () async {
        final ok = await app
            .read(checkoutControllerProvider.notifier)
            .processPayment(method: 'cash', total: total, saleType: 'table');
        final state = app.read(checkoutControllerProvider);
        if (!ok) throw SplitSaleRejected(state.error ?? '');
        return state.lastInvoiceId!;
      };

  @override
  void onPartSettled(SplitPart part) {}
}