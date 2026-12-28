// «البيع السريع» — وسطُ الشاشة والكتالوج: التراجعُ عن حذف سطر، وزرّا + و−،
// وتنبيهُ المخزون، والمستودعُ الفعّال، والمفضّلةُ لكلِّ مستخدم، وسجلُّ خصم
// الفاتورة، وتمييزُ الاسم من الرمز.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/domain/repositories/activity_log_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart'
    show WarehouseData;
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_last_invoice_provider.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_invoice_header.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_items_table.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/qs/qs_product_favorites.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/qs/qs_scan_field.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/qs/qs_stock_alert.dart';
import 'package:picpos_erp/presentation/widgets/manager_approval_dialog.dart'
    show ManagerApprovalDialog;

class _Log implements IActivityLogRepository {
  final actions = <String>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #logActivity) {
      return super.noSuchMethod(invocation);
    }
    actions.add(invocation.namedArguments[#action] as String);
    return Future<int>.value(1);
  }
}

class _Auth extends AuthNotifier {
  _Auth(this.userId);
  final int userId;
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: dbm.UserWithRole(
          user: dbm.User(
            id: userId,
            username: 'u$userId',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'كاشير $userId',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: DateTime(2026, 1, 1),
            rowVersion: 1,
          ),
        ),
      );
}

ProductEntity _product(int id, double price, {bool weight = false}) =>
    ProductEntity(
      id: id,
      name: 'صنف$id',
      code: 'P$id',
      salePrice: price,
      costPrice: 0,
      currentStock: 100,
      minStock: 0,
      trackInventory: false,
      isSoldByWeight: weight,
      taxRate: 0,
    );

/// سلّةُ صورة التصميم: ١٥٫٤٥٠ قبل الخصم، و١٥٫١١٠ بعده.
void _fillDesignCart(CartController cart) {
  cart.addItem(_product(1, 0.950), quantity: 2);
  cart.addItem(_product(2, 0.400), quantity: 3);
  cart.addItem(_product(3, 4.800, weight: true), quantity: 0.750);
  cart.addItem(_product(4, 0.350), quantity: 6);
  cart.addItem(_product(5, 3.250));
  cart.addItem(_product(6, 0.850), quantity: 4);
  cart.setItemDiscount(5, 10);
}

void main() {
  late dbm.AppDatabase db;
  late _Log log;

  setUp(() {
    db = dbm.AppDatabase.forTesting();
    log = _Log();
  });

  List<Override> overrides({
    List<String> perms = const ['system_admin'],
    bool negativeSales = true,
  }) =>
      [
        databaseProvider.overrideWithValue(db),
        activityLogRepositoryProvider.overrideWithValue(log),
        posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
        enableNegativeSalesProvider.overrideWith((ref) async => negativeSales),
        posCartItemScaleProvider.overrideWith((ref) async => 1.0),
        quickSalePolicyProvider
            .overrideWith((ref) async => const QuickSalePolicyValues({})),
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
      ];

  Future<ProviderContainer> pumpTable(
    WidgetTester tester, {
    List<String> perms = const ['system_admin'],
  }) async {
    final container = ProviderContainer(overrides: overrides(perms: perms));
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 760,
            height: 480,
            child: PicPosItemsTable(
                selectedIndex: null, onSelect: (_) {}, onRemove: (_) {}),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('حذفُ السطر ٦ ثم التراجع يعيده بخصمه ومكانه', (tester) async {
    final container = await pumpTable(tester);
    final cart = container.read(cartControllerProvider.notifier);
    _fillDesignCart(cart);
    await tester.pumpAndSettle();
    CartState state() => container.read(cartControllerProvider);
    expect(state().total, closeTo(15.110, 1e-9));

    cart.removeFromCart(5);
    await tester.pumpAndSettle();
    expect(state().total, closeTo(12.050, 1e-9));

    await tester.tap(find.byKey(const Key('qs_undo_remove')));
    await tester.pumpAndSettle();
    expect(state().total, closeTo(15.110, 1e-9));
    expect(state().items[5].productId, 6);
    expect(state().items[5].discountPercent, 10);
    expect(log.actions.last, 'cart_add');

    // بعد مسح السلّة (ومثلُه الحفظُ والتعليق) لا يعود شيء.
    cart.removeFromCart(0);
    cart.clearCart();
    await tester.pumpAndSettle();
    expect(cart.restoreLastRemoved(), isNull);
    expect(state().items, isEmpty);
  });

  testWidgets('+ يزيد الوزنَ بواحد، و− لا ينزل إلى الصفر ولا يحذف',
      (tester) async {
    final container = await pumpTable(tester);
    container
        .read(cartControllerProvider.notifier)
        .addItem(_product(3, 4.800, weight: true), quantity: 0.750);
    await tester.pumpAndSettle();
    CartItemEntity line() =>
        container.read(cartControllerProvider).items.single;

    await tester.tap(find.byKey(const ValueKey('qty-minus-0')));
    await tester.pumpAndSettle();
    expect(line().quantity, closeTo(0.750, 1e-9));

    await tester.tap(find.byKey(const ValueKey('qty-plus-0')));
    await tester.pumpAndSettle();
    expect(line().quantity, closeTo(1.750, 1e-9));
  });

  testWidgets('بلا pos_quantity_edit يطلب + الموافقةَ ولا يغيّر الكمية',
      (tester) async {
    final container = await pumpTable(tester, perms: const ['pos_access']);
    container
        .read(cartControllerProvider.notifier)
        .addItem(_product(1, 0.950), quantity: 2);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('qty-plus-0')));
    await tester.pumpAndSettle();

    expect(find.byType(ManagerApprovalDialog), findsOneWidget);
    expect(
        container.read(cartControllerProvider).items.single.quantity, 2);
  });

  test('خصمُ الفاتورة يُسجَّل مرّةً لكلِّ تغيير', () async {
    final container = ProviderContainer(overrides: overrides());
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(_product(1, 10));

    cart.setDiscount(5);
    cart.setDiscount(5);
    cart.setInvoiceDiscountAmount(1);

    expect(log.actions.where((a) => a == 'pos_discount'), hasLength(2));
  });

  test('المطلوبُ فوق رصيد المستودع الفعّال يظهر تعارضاً بسطره', () async {
    final water = await db.into(db.products).insert(
        dbm.ProductsCompanion.insert(
            code: 'W', name: 'مياه', currentStock: const Value(9)));
    final container = ProviderContainer(overrides: [
      ...overrides(negativeSales: false),
      activeWarehouseIdProvider.overrideWith((ref) async => 2),
      warehouseStockMapProvider
          .overrideWith((ref, id) async => {water: 0, 999: 4}),
    ]);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final cart = container.read(cartControllerProvider.notifier);
    // رقمٌ لا يصادف رقمَ صنفِ القاعدة.
    cart.addItem(_product(500, 1));
    cart.addItem(
        ProductEntity(
            id: water,
            name: 'مياه',
            code: 'W',
            salePrice: 0.350,
            costPrice: 0,
            // إجماليُّ المستودعات يكفي، ورصيدُ الفعّال صفر.
            currentStock: 9,
            minStock: 0),
        quantity: 6);
    final sub = container.listen(qsStockShortagesProvider, (_, _) {});
    for (var i = 0; i < 40 && sub.read().isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final shortage = sub.read().single;
    expect(shortage.productId, water);
    expect(shortage.index, 1);
    expect(shortage.required, 6);
    expect(shortage.available, 0);
    expect(shortage.negativeAllowed, isFalse);
  });

  testWidgets('«مراجعة» تحدّد سطرَ الصنف الناقص', (tester) async {
    int? reviewed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QsStockAlert(
          shortages: const [
            QsShortage(
                productId: 4,
                index: 3,
                name: 'مياه معدنية',
                required: 6,
                available: 0,
                negativeAllowed: false),
          ],
          onReview: (i) => reviewed = i,
        ),
      ),
    ));
    expect(find.textContaining('مياه معدنية'), findsOneWidget);

    await tester.tap(find.byKey(const Key('qs_stock_review')));
    expect(reviewed, 3);
  });

  testWidgets('الترويسةُ تعرض المستودعَ الفعّال لا الأوّل', (tester) async {
    const warehouses = [
      WarehouseData(id: 1, name: 'مستودع أ', isDefault: true),
      WarehouseData(id: 2, name: 'مستودع ب', isDefault: false),
    ];
    final container = ProviderContainer(overrides: [
      ...overrides(),
      activeWarehouseIdProvider.overrideWith((ref) async => 2),
      allWarehousesProvider.overrideWith((ref) => Stream.value(warehouses)),
      allCustomersProvider.overrideWith((ref) => Stream.value(const [])),
      picposLastInvoiceProvider.overrideWith((ref) => Stream.value(null)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: PicPosInvoiceHeader(
              onPickCustomer: () {}, onShowLastInvoice: () {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مستودع ب'), findsOneWidget);
    expect(find.text('مستودع أ'), findsNothing);
    expect(find.text('جديدة'), findsOneWidget);
  });

  testWidgets('مفضّلةُ مستخدمٍ لا تظهر لغيره', (tester) async {
    ProviderContainer userContainer(int id) {
      final container = ProviderContainer(overrides: [
        ...overrides(),
        authProvider.overrideWith(() => _Auth(id)),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    final first = userContainer(1);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: first,
      child: const MaterialApp(
          home: Scaffold(
              body: QsFavoriteStar(productId: 7, favorite: false))),
    ));
    final mine = first.listen(qsFavoritesProvider, (_, _) {});
    // قراءةُ القاعدة وكتابتُها على الساعة الحقيقية، و`pumpAndSettle` لا ينتظرها.
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 500 && !ready(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    await until(() => mine.read().hasValue);
    expect(mine.read().value, isEmpty);
    await tester.tap(find.byKey(const Key('qs_favorite_7')));
    await until(() => mine.read().value?.isNotEmpty ?? false);
    expect(mine.read().value, {7});
    final other = userContainer(2).listen(qsFavoritesProvider, (_, _) {});
    await until(() => other.read().hasValue);
    expect(other.read().value, isEmpty);
  });

  test('الاسمُ يرشّح والرمزُ يُمسح', () {
    for (final name in ['حليب', 'شاي أخضر', 'milk', 'green tea']) {
      expect(qsLooksLikeName(name), isTrue, reason: name);
    }
    for (final code in ['6281000012345', '٦٢٨١٠٠٠', 'QRN-1', 'T1', '']) {
      expect(qsLooksLikeName(code), isFalse, reason: code);
    }
  });
}
