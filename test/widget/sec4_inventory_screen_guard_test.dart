// SEC-4 (العيب 324): شاشةُ «المخزون» على سطح المكتب تُحرَس بالصلاحية ونطاق
// المستودع. «أرصدة المستودع» ← `inventory_view`، و«حركة الأصناف» ← `stock_view`،
// وكلاهما يُقصّ على مستودعات المستخدم. مدير النظام يرى كلَّ شيء.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/providers/financial_figures_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/stock_read_scope_provider.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/presentation/inventory_picpos/screens/inventory_picpos_screen.dart';
import 'package:picpos_erp/presentation/inventory_picpos/widgets/inventory_summary_row_picpos.dart';
import 'package:picpos_erp/presentation/inventory_picpos/widgets/stock_balances_table_picpos.dart';

ProductEntity _p(int id, String name) => ProductEntity(
  id: id,
  code: 'C$id',
  name: name,
  salePrice: 5,
  costPrice: 2,
  currentStock: 12,
  minStock: 1,
);

final _pa = _p(1, 'صنف-أ'); // رصيده في المستودع 1 (فرع أ)
final _pb = _p(2, 'صنف-ب'); // رصيده في المستودع 2 (فرع ب)

// الأرصدة لكل مستودع: صنف ← كمية.
const _stock = <int, Map<int, double>>{
  1: {1: 5},
  2: {2: 7},
};

class _Repo extends Fake implements IProductRepository {
  @override
  Future<List<ProductEntity>> getInventoryProductsPage({
    required int limit,
    required int offset,
    String? search,
    int? categoryId,
    bool lowStockOnly = false,
    Iterable<int>? restrictToIds,
  }) async => [
    for (final p in [_pa, _pb])
      if (restrictToIds == null || restrictToIds.contains(p.id)) p,
  ];

  @override
  Stream<({int activeCount, int lowStockCount, double totalValue})>
  watchInventorySummary() => const Stream.empty();
}

List<StockMovementData> _moves() => [
  StockMovementData(
    id: 1,
    productId: 1,
    warehouseId: 1,
    movementType: 'sale',
    quantity: -1,
    balanceAfter: 4,
    notes: 'حركة-فرع-أ',
    createdAt: DateTime(2026, 11, 2),
  ),
  StockMovementData(
    id: 2,
    productId: 2,
    warehouseId: 2,
    movementType: 'sale',
    quantity: -1,
    balanceAfter: 6,
    notes: 'حركة-فرع-ب',
    createdAt: DateTime(2026, 11, 3),
  ),
];

/// [readable] = مستودعات نطاق المستخدم (`null` = بلا حصر).
Future<void> _pump(
  WidgetTester tester, {
  required List<String> perms,
  Set<int>? readable,
}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
        readableStockWarehouseIdsProvider.overrideWith((ref) async => readable),
        scopedStockMapProvider.overrideWith((ref, wid) async {
          final r = await ref.watch(readableStockWarehouseIdsProvider.future);
          final ids = wid != null
              ? [if (r == null || r.contains(wid)) wid]
              : (r ?? _stock.keys.toSet()).toList();
          if (wid == null && r == null) return null;
          final out = <int, double>{};
          for (final w in ids) {
            _stock[w]?.forEach((k, v) => out[k] = (out[k] ?? 0) + v);
          }
          return out;
        }),
        productRepositoryProvider.overrideWithValue(_Repo()),
        inventorySummaryProvider.overrideWith(
          (ref) => Stream.value((activeCount: 2, lowStockCount: 0, totalValue: 99.0)),
        ),
        inventoryCostVisibilityProvider.overrideWith((ref) async => true),
        visibleCategoriesProvider.overrideWith((ref) => Stream.value(const [])),
        baseUnitNamesProvider.overrideWith((ref) async => const {}),
        allWarehousesProvider.overrideWith((ref) => Stream.value(const [])),
        allProductsProvider.overrideWith((ref) => Stream.value([_pa, _pb])),
        stockMovementsProvider.overrideWith((ref) => Stream.value(_moves())),
      ],
      child: const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar')],
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: InventoryPicposScreen()),
      ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder get _balancesTab => find.widgetWithText(Tab, 'أرصدة المستودع');
Finder get _movementsTab => find.widgetWithText(Tab, 'حركة الأصناف');

Future<void> _openMovements(WidgetTester tester) async {
  await tester.tap(_movementsTab);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('موظف مخزن (inventory_view فقط): يرى الأرصدة ولا يرى تبويب الحركات',
      (tester) async {
    await _pump(tester, perms: const ['inventory_view']);
    expect(tester.takeException(), isNull);
    expect(_balancesTab, findsOneWidget);
    expect(_movementsTab, findsNothing);
    expect(find.text('صنف-أ'), findsOneWidget);
    expect(find.text('صنف-ب'), findsOneWidget);
    expect(find.text('حركة-فرع-أ'), findsNothing);
  });

  testWidgets('مخزني (inventory_view + stock_view): يرى التبويبين', (tester) async {
    await _pump(tester, perms: const ['inventory_view', 'stock_view']);
    expect(_balancesTab, findsOneWidget);
    expect(_movementsTab, findsOneWidget);
    await _openMovements(tester);
    expect(find.text('حركة-فرع-أ'), findsOneWidget);
    expect(find.text('حركة-فرع-ب'), findsOneWidget);
  });

  testWidgets('مخصَّص بـ stock_view فقط: يرى الحركات لا الأرصدة', (tester) async {
    await _pump(tester, perms: const ['stock_view']);
    expect(_movementsTab, findsOneWidget);
    expect(_balancesTab, findsNothing);
    expect(find.text('حركة-فرع-أ'), findsOneWidget);
    expect(find.byType(StockBalancesTablePicpos), findsNothing);
    expect(find.byType(InventorySummaryRowPicpos), findsNothing);
    expect(find.text('أصناف في الصفحة'), findsNothing);
  });

  testWidgets('بلا الرمزين: لا شيء من البيانات، ورسالة عدم الصلاحية', (tester) async {
    await _pump(tester, perms: const ['pos_access']);
    expect(_balancesTab, findsNothing);
    expect(_movementsTab, findsNothing);
    expect(find.text('لا تملك صلاحية عرض المخزون'), findsOneWidget);
    expect(find.text('صنف-أ'), findsNothing);
    expect(find.text('حركة-فرع-أ'), findsNothing);
  });

  testWidgets('مستخدم فرع ب (نطاقه {2}): لا يرى أرصدة ولا حركات مستودع فرع أ',
      (tester) async {
    await _pump(
      tester,
      perms: const ['inventory_view', 'stock_view'],
      readable: {2},
    );
    // الأرصدة: صنف-ب فقط
    expect(find.text('صنف-ب'), findsOneWidget);
    expect(find.text('صنف-أ'), findsNothing);
    await _openMovements(tester);
    expect(find.text('حركة-فرع-ب'), findsOneWidget);
    expect(find.text('حركة-فرع-أ'), findsNothing);
  });

  testWidgets('نطاق فارغ (لا مستودع مسموح): لا أرصدة ولا حركات (فشل مقفول)',
      (tester) async {
    await _pump(
      tester,
      perms: const ['inventory_view', 'stock_view'],
      readable: const <int>{},
    );
    expect(find.text('صنف-أ'), findsNothing);
    expect(find.text('صنف-ب'), findsNothing);
    await _openMovements(tester);
    expect(find.text('حركة-فرع-أ'), findsNothing);
    expect(find.text('حركة-فرع-ب'), findsNothing);
  });

  testWidgets('مدير النظام (system_admin بلا رموز المخزون): يرى الكلّ', (tester) async {
    await _pump(tester, perms: const ['system_admin']);
    expect(_balancesTab, findsOneWidget);
    expect(_movementsTab, findsOneWidget);
    expect(find.text('صنف-أ'), findsOneWidget);
    expect(find.text('صنف-ب'), findsOneWidget);
    await _openMovements(tester);
    expect(find.text('حركة-فرع-أ'), findsOneWidget);
    expect(find.text('حركة-فرع-ب'), findsOneWidget);
  });
}
