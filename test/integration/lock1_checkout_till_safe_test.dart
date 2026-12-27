// The device's cash safe setting (`pos_cash_safe_id`) may name a safe that has
// since become a colleague's drawer. Whose shift expects the money of a sale?
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Nobody is signed in on the container: the controller sells as user 1.
  const seller = 1;
  late AppDatabase db;
  late ProviderContainer container;
  late ProductEntity product;
  late int cashier, drawer, shared;

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    shared = (await db.getDefaultSafeByType('cash'))!.id;
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'till-cashier', isSystemRole: const Value(false)));
    final open = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.posShiftOpen))
          ..limit(1))
        .getSingle();
    await db.addPermissionToRole(role, open.id);
    cashier = await db.createUser(
        username: 'till-cashier',
        password: 'pw-till-1',
        displayName: 'till-cashier',
        roleId: role);
    drawer = await db.createUserCashDrawer(userId: cashier, actorUserId: seller);
    await db.setSetting('pos_cash_safe_id', '$drawer');
    await db.openShift(cashier, 0);
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'T',
        name: 'T',
        salePrice: const Value(100),
        costPrice: const Value(40),
        trackInventory: const Value(false)));
    product = ProductEntity(
        id: id,
        code: 'T',
        name: 'T',
        salePrice: 100,
        costPrice: 40,
        currentStock: 0,
        minStock: 0,
        trackInventory: false);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWith((ref) => db),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
    ]);
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    container.dispose();
    await db.close();
  });

  Future<void> sell() async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(product, quantity: 1);
    cart.toggleTax(false);
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: 100);
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);
  }

  Future<double> balance(int safe) async => (await db.getSafeById(safe))!.balance;

  Future<double> expectedOf(int user) async => (await db.computeShiftDrawerScope(
          (await db.getCurrentOpenShift(user))!, DateTime.now()))
      .expectedCash;

  test("a seller with his own shift keeps his cash out of a colleague's drawer",
      () async {
    await db.openShift(seller, 0);
    await sell();
    expect((drawer: await balance(drawer), shared: await balance(shared)),
        (drawer: 0.0, shared: 100.0));
    expect(
        (cashier: await expectedOf(cashier), seller: await expectedOf(seller)),
        (cashier: 0.0, seller: 100.0));
  });

  test("a seller without a shift sells on the owner's: the drawer expects it",
      () async {
    await sell();
    expect((drawer: await balance(drawer), shared: await balance(shared)),
        (drawer: 100.0, shared: 0.0));
    expect(await expectedOf(cashier), 100);
  });
}
