// SEC-4 (العيب 324): بطاقةُ الصنف وبطاقةُ المستودع وإدارةُ المستودعات على سطح
// المكتب — قسمُ الحركات بـ`stock_view`، والأرصدةُ بـ`inventory_view`، والمستودعاتُ
// والأرصدةُ تُقصّ على نطاق المستخدم (فرع/مستودع).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/stock_read_scope_provider.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/item_card_data.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/warehouse_locations_repository.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_providers.dart';
import 'package:picpos_erp/presentation/item_card_picpos/screens/item_card_picpos_screen.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/providers/warehouse_locations_providers.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/screens/warehouse_card_picpos_screen.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/screens/warehouses_locations_picpos_screen.dart';

const _laptop = ProductEntity(
  id: 1,
  code: '77-1001',
  name: 'Lenovo ThinkPad E14',
  salePrice: 850,
  costPrice: 620,
  currentStock: 12,
  minStock: 5,
);

const _data = ItemCardData(
  product: _laptop,
  unitName: 'قطعة',
  warehouses: [
    ItemWarehouseRow(warehouseId: 1, warehouseName: 'مستودع-فرع-أ', quantity: 9),
    ItemWarehouseRow(warehouseId: 2, warehouseName: 'مستودع-فرع-ب', quantity: 3),
  ],
);

final _movements = [
  StockMovementData(
    id: 1,
    productId: 1,
    warehouseId: 1,
    movementType: 'حركة_أ',
    quantity: 9,
    balanceAfter: 9,
    warehouseName: 'مستودع-فرع-أ',
    createdAt: DateTime(2026, 11, 2),
  ),
  StockMovementData(
    id: 2,
    productId: 1,
    warehouseId: 2,
    movementType: 'حركة_ب',
    quantity: 3,
    balanceAfter: 3,
    warehouseName: 'مستودع-فرع-ب',
    createdAt: DateTime(2026, 11, 3),
  ),
];

Widget _app(Widget home, List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: home),
  ),
);

Future<void> _pumpCard(
  WidgetTester tester, {
  required List<String> perms,
  Set<int>? readable,
}) async {
  tester.view.physicalSize = const Size(1600, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(const ItemCardPicposScreen(productId: 1), [
      currentUserPermissionsProvider.overrideWith((ref) async => perms),
      readableStockWarehouseIdsProvider.overrideWith((ref) async => readable),
      allProductsProvider.overrideWith((ref) => Stream.value([_laptop])),
      itemCardDataProvider.overrideWith((ref, id) async => _data),
      productMovementsProvider.overrideWith((ref, id) => Stream.value(_movements)),
    ]),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder _toc(String label) => find.byKey(ValueKey('item-toc-$label'));

/// ما داخل قسمٍ بعينه: الأقسامُ كلُّها مرسومةٌ معاً في صفحةٍ واحدة.
Finder _in(String section, Finder matching) => find.descendant(
  of: find.byKey(ValueKey('item-section-$section')),
  matching: matching,
);
Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(_toc(label));
  await tester.pumpAndSettle();
}

Warehouse _wh(int id, String name) => Warehouse(
  id: id,
  name: name,
  type: 'general',
  isDefault: id == 1,
  isActive: true,
  isSystemDefault: false,
  rowVersion: 0,
);

class _Repo extends Fake implements WarehouseLocationsRepository {
  final all = [_wh(1, 'مستودع-فرع-أ'), _wh(2, 'مستودع-فرع-ب')];

  @override
  Future<List<Warehouse>> warehouses() async => all;

  @override
  Future<Warehouse?> warehouse(int id) async =>
      all.where((w) => w.id == id).firstOrNull;

  @override
  Future<List<WarehouseLocationNode>> locationTree(
    int warehouseId, {
    bool activeOnly = false,
  }) async => [
    WarehouseLocationNode({
      'id': 100 + warehouseId,
      'warehouse_id': warehouseId,
      'bin_code': 'R-$warehouseId',
      'name': 'رف',
      'parent_id': null,
      'location_type': 'rack',
      'is_active': 1,
      'is_default': 0,
    }, 1),
  ];

  @override
  Future<Map<int, double>> locationQuantities(int warehouseId) async => {
    100 + warehouseId: 7.5,
  };

  @override
  Future<WarehouseSummary> summary(int warehouseId) async =>
      const WarehouseSummary(
        itemCount: 3,
        stockValue: 1234.5,
        locationCount: 2,
        emptyLocationCount: 1,
      );
}

Future<void> _pumpWarehouse(
  WidgetTester tester,
  Widget screen, {
  required List<String> perms,
  Set<int>? readable,
}) async {
  tester.view.physicalSize = const Size(1600, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(screen, [
      warehouseLocationsRepositoryProvider.overrideWithValue(_Repo()),
      currentUserPermissionsProvider.overrideWith((ref) async => perms),
      readableStockWarehouseIdsProvider.overrideWith((ref) async => readable),
      isClientModeProvider.overrideWithValue(false),
    ]),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('بطاقة الصنف', () {
    testWidgets('موظف مخزن (inventory_view): لا تبويب «الحركة» ويبقى ما عداه', (
      tester,
    ) async {
      await _pumpCard(tester, perms: const ['inventory_view']);
      expect(_toc('الحركة'), findsNothing);
      expect(find.byKey(const ValueKey('item-section-الحركة')), findsNothing);
      expect(find.text('حركة_أ'), findsNothing);
      expect(_toc('المستودعات'), findsOneWidget);
      expect(_toc('نظرة عامة'), findsOneWidget);
    });

    testWidgets('مخزني (inventory_view + stock_view): يرى «الحركة» بحركاتها', (
      tester,
    ) async {
      await _pumpCard(tester, perms: const ['inventory_view', 'stock_view']);
      await _openTab(tester, 'الحركة');
      expect(find.text('حركة_أ'), findsOneWidget);
      expect(find.text('حركة_ب'), findsOneWidget);
    });

    testWidgets('مستخدم فرع ب: لا يرى أرصدة ولا حركات مستودع فرع أ، والإجمالي من نطاقه',
        (tester) async {
      await _pumpCard(
        tester,
        perms: const ['inventory_view', 'stock_view'],
        readable: {2},
      );
      expect(find.textContaining('3.00'), findsWidgets); // إجمالي نطاقه
      expect(find.textContaining('12.00'), findsNothing); // لا إجمالي المستودعين
      await _openTab(tester, 'المستودعات');
      expect(_in('المستودعات', find.text('مستودع-فرع-ب')), findsOneWidget);
      expect(_in('المستودعات', find.text('مستودع-فرع-أ')), findsNothing);
      await _openTab(tester, 'الحركة');
      expect(find.text('حركة_ب'), findsOneWidget);
      expect(find.text('حركة_أ'), findsNothing);
    });

    testWidgets('مدير النظام: يرى كلّ المستودعات والحركات', (tester) async {
      await _pumpCard(tester, perms: const ['system_admin']);
      await _openTab(tester, 'المستودعات');
      expect(_in('المستودعات', find.text('مستودع-فرع-أ')), findsOneWidget);
      expect(_in('المستودعات', find.text('مستودع-فرع-ب')), findsOneWidget);
      await _openTab(tester, 'الحركة');
      expect(find.text('حركة_أ'), findsOneWidget);
      expect(find.text('حركة_ب'), findsOneWidget);
    });
  });

  group('المستودعات', () {
    testWidgets('إدارة المستودعات: مستخدم فرع ب لا يرى مستودع فرع أ', (
      tester,
    ) async {
      await _pumpWarehouse(
        tester,
        const WarehousesLocationsPicposScreen(),
        perms: const ['warehouses_view', 'inventory_view'],
        readable: {2},
      );
      expect(find.byKey(const ValueKey('warehouse-tile-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('warehouse-tile-1')), findsNothing);
    });

    testWidgets('إدارة المستودعات: مدير النظام يرى المستودعين', (tester) async {
      await _pumpWarehouse(
        tester,
        const WarehousesLocationsPicposScreen(),
        perms: const ['system_admin'],
      );
      expect(find.byKey(const ValueKey('warehouse-tile-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('warehouse-tile-2')), findsOneWidget);
    });

    testWidgets('بطاقة مستودعٍ خارج النطاق: «المستودع غير موجود» بلا بيانات', (
      tester,
    ) async {
      await _pumpWarehouse(
        tester,
        const WarehouseCardPicposScreen(warehouseId: 1),
        perms: const ['warehouses_view', 'inventory_view'],
        readable: {2},
      );
      expect(find.text('المستودع غير موجود'), findsOneWidget);
      expect(find.text('مستودع-فرع-أ'), findsNothing);
      expect(find.text('1234.500'), findsNothing);
    });

    testWidgets('بطاقة المستودع: القيمةُ وأرصدةُ المواقع بـ inventory_view', (
      tester,
    ) async {
      await _pumpWarehouse(
        tester,
        const WarehouseCardPicposScreen(warehouseId: 1),
        perms: const ['warehouses_view', 'inventory_view'],
      );
      expect(find.text('1234.500'), findsOneWidget);
      expect(find.text('7.50'), findsOneWidget);
    });

    testWidgets('بطاقة المستودع بلا inventory_view: لا قيمةَ مخزون ولا أرصدةَ مواقع', (
      tester,
    ) async {
      await _pumpWarehouse(
        tester,
        const WarehouseCardPicposScreen(warehouseId: 1),
        perms: const ['warehouses_view'],
      );
      expect(find.text('مستودع-فرع-أ'), findsWidgets); // البطاقة نفسها تُعرض
      expect(find.text('1234.500'), findsNothing);
      expect(find.text('7.50'), findsNothing);
    });
  });
}
