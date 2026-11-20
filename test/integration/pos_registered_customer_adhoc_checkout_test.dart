// S4.4 (م‑5) — البيع السريع: الطلبُ المرسَل (السلّة ← CheckoutController ←
// SaleRequest ← الفاتورة) لا يحمل اسماً حرّاً مع عميلٍ مسجَّل.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;
  late ProductEntity pa;

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final warehouseId = (await db.getDefaultWarehouse())!.id;
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: 'A',
      name: 'صنف A',
      salePrice: const Value(100),
      costPrice: const Value(40),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: id,
      warehouseId: warehouseId,
      quantity: 100,
      type: 'purchase',
      unitCost: 40,
      notes: 'رصيد',
    );
    pa = ProductEntity(
      id: id,
      code: 'A',
      name: 'صنف A',
      salePrice: 100,
      costPrice: 40,
      currentStock: 100,
      minStock: 0,
      trackInventory: true,
    );
    await db.openShift(1, 0);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWith((ref) => db),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
    ]);
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    container.dispose();
    await db.close();
  });

  test('free name typed on the cash path, then a registered customer: the '
      'saved invoice carries no free name/phone', () async {
    final custId = await db.insertParty(
        PartiesCompanion.insert(name: 'شركة النيل', isCustomer: const Value(true)));
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 1);
    cart.toggleTax(false);
    cart.setAdhocCustomer(name: 'سليمان', phone: '0791', note: null);
    cart.setCustomer(custId, 'شركة النيل');
    final due = container.read(cartControllerProvider).total;

    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: due);
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);

    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.customerId, custId);
    expect(inv.adhocCustomerName, isNull);
    expect(inv.adhocCustomerPhone, isNull);
  });
}
