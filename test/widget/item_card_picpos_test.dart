// «بطاقة الصنف» (P3 skeleton): منتقي صنفٍ بالاسم/الباركود، ورأسٌ للقراءة فقط،
// وثمانيةُ تبويباتٍ تُرسَم كلُّها من بياناتٍ موجودة. RTL، بلا فيض عند
// 1024/1366/1920، وحالةُ رفض الصلاحيّة.
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/providers/combo_providers.dart';
import 'package:picpos_erp/data/providers/price_list_providers.dart'
    show priceListBranchesProvider;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/product_routing_repository.dart'
    show ProductRouting;
import 'package:picpos_erp/data/providers/stock_read_scope_provider.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/item_card_data.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_providers.dart';
import 'package:picpos_erp/presentation/item_card_picpos/screens/item_card_picpos_screen.dart';

const _laptop = ProductEntity(
  id: 1,
  code: '77-1001',
  name: 'Lenovo ThinkPad E14',
  categoryId: 3,
  categoryName: 'أجهزة حاسوب',
  salePrice: 850,
  costPrice: 620,
  currentStock: 12,
  minStock: 5,
  barcode: '6291041500213',
  wholesalePrice: 800,
  taxRate: 16,
  description: 'لابتوب أعمال',
);

const _mouse = ProductEntity(
  id: 2,
  code: 'M-2',
  name: 'ماوس لاسلكي',
  salePrice: 12,
  costPrice: 7,
  currentStock: 40,
  minStock: 10,
  barcode: '111222333',
);

const _data = ItemCardData(
  product: _laptop,
  unitName: 'قطعة',
  warehouses: [
    ItemWarehouseRow(
      warehouseId: 1,
      warehouseName: 'المستودع الرئيسي',
      quantity: 9,
      reserved: 1,
      averageCost: 615,
      warehousePrice: 860,
    ),
    ItemWarehouseRow(
      warehouseId: 2,
      warehouseName: 'مستودع إربد',
      quantity: 3,
      averageCost: 630,
    ),
  ],
  units: [
    ItemUnitRow(name: 'قطعة', factor: 1, salePrice: 850, isBase: true),
    ItemUnitRow(name: 'كرتونة', barcode: 'CT-1', factor: 6, salePrice: 4900),
  ],
  barcodes: ['EXTRA-BC-1'],
  locations: [
    ItemLocationRow(
      warehouseId: 1,
      locationId: 11,
      warehouseName: 'المستودع الرئيسي',
      code: 'A-01-04',
      locationName: 'رف لابتوبات',
      isPrimary: true,
    ),
  ],
);

final _movements = [
  StockMovementData(
    id: 1,
    productId: 1,
    warehouseId: 1,
    movementType: 'bond_in',
    quantity: 9,
    balanceAfter: 9,
    warehouseName: 'المستودع الرئيسي',
    createdAt: DateTime(2026, 11, 2),
  ),
];

Future<void> _pump(
  WidgetTester tester, {
  double width = 1366,
  List<String> perms = const ['inventory_view', 'stock_view'],
  int? productId,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
        readableStockWarehouseIdsProvider.overrideWith((ref) async => null),
        allProductsProvider.overrideWith(
          (ref) => Stream.value([_laptop, _mouse]),
        ),
        comboSetupProvider.overrideWith((ref, id) async => const []),
        productRoutingProvider
            .overrideWith((ref, id) async => const ProductRouting()),
        priceListBranchesProvider.overrideWith((ref) async => const {}),
        itemCardDataProvider.overrideWith(
          (ref, id) async => id == 1 ? _data : null,
        ),
        productMovementsProvider.overrideWith(
          (ref, id) => Stream.value(_movements),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: ItemCardPicposScreen(productId: productId)),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump();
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

void main() {
  // شاشاتُ «الكاملة»: الافتراضيُّ في الاختبارات «لايت».
  setUpAll(() => EffectiveEdition.debugOverride = 'full');
  tearDownAll(() => EffectiveEdition.debugOverride = null);
  for (final width in [1024.0, 1366.0, 1920.0]) {
    testWidgets('الرأسُ والتبويباتُ الثمانية بلا فيض عند $width', (
      tester,
    ) async {
      await _pump(tester, width: width, productId: 1);
      expect(tester.takeException(), isNull);
      expect(find.text('Lenovo ThinkPad E14'), findsWidgets);
      expect(find.textContaining('77-1001'), findsWidgets);
      expect(find.textContaining('أجهزة حاسوب'), findsWidgets);
      expect(find.textContaining('6291041500213'), findsWidgets);
      expect(find.textContaining('850.00'), findsWidgets);
      expect(find.textContaining('12.00'), findsWidgets); // 9 + 3 من المستودعات
      for (final tab in const [
        'نظرة عامة',
        'المستودعات',
        'التسعير',
        'الحركة',
        'الإعدادات',
        'الهوية والوحدات والفروع',
        'الملفات والمحاسبة',
        'مواقع المخزون',
      ]) {
        expect(_toc(tab), findsOneWidget, reason: tab);
        expect(_in(tab, find.text(tab)), findsOneWidget, reason: tab);
      }
    });
  }

  testWidgets('المنتقي يبحث بالباركود ثم بالاسم ويفتح البطاقة', (tester) async {
    await _pump(tester);
    expect(find.text('اختر صنفاً لعرض بطاقته'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '111222');
    await tester.pump();
    expect(find.byKey(const ValueKey('item-pick-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('item-pick-1')), findsNothing);
    await tester.enterText(find.byType(TextField), 'thinkpad');
    await tester.pump();
    expect(find.byKey(const ValueKey('item-pick-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('item-pick-1')));
    await tester.pumpAndSettle();
    expect(_toc('نظرة عامة'), findsOneWidget);
  });

  testWidgets('المستودعات والتسعير: أرقامٌ من الأرصدة وأسعار المستودعات', (
    tester,
  ) async {
    await _pump(tester, productId: 1);
    await _openTab(tester, 'المستودعات');
    expect(_in('المستودعات', find.text('مستودع إربد')), findsOneWidget);
    expect(_in('المستودعات', find.text('615.000')), findsOneWidget);
    expect(_in('المستودعات', find.text('860.000')), findsOneWidget);
    await _openTab(tester, 'التسعير');
    expect(_in('التسعير', find.text('800.000')), findsOneWidget); // الجملة
    expect(_in('التسعير', find.text('860.000')), findsOneWidget); // سعر مستودع
  });

  testWidgets('الحركة والوحدات والإعدادات والمواقع من بياناتٍ حقيقيّة', (
    tester,
  ) async {
    await _pump(tester, productId: 1);
    await _openTab(tester, 'الحركة');
    expect(find.text('bond_in'), findsOneWidget);
    expect(find.text('2026-11-02'), findsOneWidget);
    await _openTab(tester, 'الهوية والوحدات والفروع');
    expect(find.text('كرتونة'), findsOneWidget);
    expect(find.text('CT-1'), findsOneWidget);
    expect(find.textContaining('EXTRA-BC-1'), findsOneWidget);
    await _openTab(tester, 'الإعدادات');
    expect(_in('الإعدادات', find.text('نسبة الضريبة')), findsOneWidget);
    expect(_in('الإعدادات', find.text('16.00')), findsOneWidget);
    await _openTab(tester, 'الملفات والمحاسبة');
    expect(find.text('لابتوب أعمال'), findsOneWidget);
    expect(find.text('لا توجد صورة'), findsOneWidget);
    await _openTab(tester, 'مواقع المخزون');
    expect(_in('مواقع المخزون', find.textContaining('A-01-04')), findsOneWidget);
    expect(find.textContaining('رف لابتوبات'), findsOneWidget);
  });

  testWidgets('RTL: الفهرسُ على اليمين والملخّصُ على اليسار', (tester) async {
    await _pump(tester, productId: 1);
    final section = tester.getCenter(find.byKey(const ValueKey('item-section-نظرة عامة'))).dx;
    expect(tester.getCenter(_toc('نظرة عامة')).dx, greaterThan(section));
    expect(tester.getCenter(find.byKey(const Key('item_stock_card'))).dx, lessThan(section));
  });

  testWidgets('الفهرسُ ينقل إلى القسم ولا يُخفي غيرَه', (tester) async {
    await _pump(tester, productId: 1);
    final files = find.byKey(const ValueKey('item-section-الملفات والمحاسبة'));
    final before = tester.getTopLeft(files).dy;
    await _openTab(tester, 'الملفات والمحاسبة');
    expect(tester.getTopLeft(files).dy, lessThan(before));
    expect(find.byKey(const ValueKey('item-section-نظرة عامة')), findsOneWidget);
  });

  testWidgets('صنفٌ غير موجود: رسالة، وبلا صلاحية العرض: رفض', (tester) async {
    await _pump(tester, productId: 99);
    expect(find.text('الصنف غير موجود'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, perms: const [], productId: 1);
    expect(find.text('لا تملك صلاحية عرض المخزون'), findsOneWidget);
    expect(_toc('نظرة عامة'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });
}
