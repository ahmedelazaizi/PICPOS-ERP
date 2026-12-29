// One device at a table: the production providers over its own database, the
// order screen's cart and what the screen does with it. NOT a test file.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_loader.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';

import 'package:picpos_erp/services/tables_net/table_wire.dart';

import 'table_fleet_money.dart';

class TableDesk {
  TableDesk(this.db)
      : app = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(db),
          posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
          enableNegativeSalesProvider.overrideWith((ref) async => true),
        ]);
  final AppDatabase db;
  final ProviderContainer app;

  CartController get cart => app.read(cartControllerProvider.notifier);
  List<CartItemEntity> get items => app.read(cartControllerProvider).items;
  double get total => app.read(cartControllerProvider).total;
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
            lines: tableOrderLines(items),
            sendToKitchen: send,
            userId: 1,
            userName: 'desk',
          );

  /// `2 x 4.0 (الحجم: كبير) | +جبنة 0.500 JOD`, in the order of the cart.
  List<String> get shown => [
        for (final i in items) '${i.quantity} x ${i.effectivePrice} ${i.note}',
      ];

  /// Collects the saved order of [table] as the checkout does, for [userId].
  /// The invoice's id on this device, or why it was refused.
  Future<({int? invoice, String? refusal})> collect(
      FleetMoney m, int table, int userId) async {
    await fleetIdle(m.t);
    final live = (await db.getActiveOrderForTable(table))!;
    await fillCartFromTableOrder(app.read,
        order: live, rows: await db.getTableOrderItems(live.id));
    final due = total;
    String? refusal;
    final outcome = await app.read(tableCheckoutCoordinatorProvider).settleFull(
          orderId: live.id,
          amount: due,
          userId: userId,
          userName: 'cashier',
          postInvoice: () async {
            await fleetIdle(m.t);
            final result = await app
                .read(salesRepositoryProvider)
                .completeSalesTransaction(SaleRequest(
                  items: items,
                  warehouseId: m.warehouse,
                  branchId: m.t.fleet.branch1,
                  userId: userId,
                  paymentMethod: 'cash',
                  paidAmount: due,
                  cashAmount: due,
                  cashOutsideDrawer: true, // no shift is opened in this fleet
                  // The order's tax, as `fillCartFromTableOrder` put it.
                  taxEnabled: app.read(cartControllerProvider).taxEnabled,
                  taxPercent: app.read(cartControllerProvider).taxRate * 100,
                  saleType: kTableSaleType,
                  globalId: UuidV7.generate(),
                  tablePaymentGids: app
                      .read(tableSessionServiceProvider)
                      .takeHeldPaymentGids(kTableSaleType),
                ));
            refusal = result.errorMessage;
            await fleetIdle(m.t);
            return result.invoiceId;
          },
        );
    await fleetIdle(m.t);
    return outcome.status == TableSettleStatus.success
        ? (invoice: outcome.invoiceId, refusal: null)
        : (invoice: null, refusal: refusal ?? outcome.message ?? 'refused');
  }
}
