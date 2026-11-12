// «سند إخراج» و«سند إدخال» — شاشةٌ واحدةٌ باتجاهين (`InventoryBondsPicposScreen`).
// يقيس: الاتجاهُ يغيّر العنوانَ والأعمدةَ (لا أسعارَ في الإخراج)، وقائمةُ الموقع
// الاختياريّة تُرسَل مع الحفظ، ومنعُ كميةٍ صفريّة، وأن الحفظ يصل `saveIssueBond`
// لا `saveBond`. وأثرُ المخزون الفعليّ مقيسٌ في
// test/integration/inventory_voucher_controller_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/presentation/inventory_bonds_picpos/screens/inventory_bonds_picpos_screen.dart';
import 'package:picpos_erp/presentation/screens/inventory/providers/inventory_bonds_controller.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/providers/warehouse_locations_providers.dart';

const _p = ProductEntity(
  id: 5,
  code: 'P-5',
  name: 'صنف الاختبار',
  salePrice: 20,
  costPrice: 10,
  currentStock: 10,
  minStock: 0,
);

class _FakeBonds extends InventoryBondsNotifier {
  final issued = <({int wh, int? loc, double qty})>[];
  final added = <({int wh, int? loc})>[];

  @override
  InventoryBondsState build() => const InventoryBondsState();

  @override
  Future<int?> getDefaultWarehouseId() async => 1;

  @override
  Future<BondItemModel?> getProductDetailsForBond(
    ProductEntity product,
  ) async => BondItemModel(
    product: product,
    categoryName: 'عام',
    supplierName: 'مورد',
    costPrice: product.costPrice,
    salePrice: product.salePrice,
  );

  @override
  Future<bool> saveIssueBond({
    required int warehouseId,
    required String notes,
    required List<BondItemModel> items,
    required DateTime date,
    int? locationId,
  }) async {
    issued.add((wh: warehouseId, loc: locationId, qty: items.single.quantity));
    return true;
  }

  @override
  Future<bool> saveBond({
    required String bondType,
    required int warehouseId,
    required String notes,
    required List<BondItemModel> items,
    required DateTime date,
    int? locationId,
  }) async {
    added.add((wh: warehouseId, loc: locationId));
    return true;
  }
}

late _FakeBonds _fake;

Future<void> _pump(WidgetTester tester, {required bool issue}) async {
  tester.view.physicalSize = const Size(1366, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  _fake = _FakeBonds();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryBondsControllerProvider.overrideWith(() => _fake),
        allWarehousesProvider.overrideWith(
          (ref) => Stream.value(const [
            WarehouseData(id: 1, name: 'المستودع الرئيسي', isDefault: true),
          ]),
        ),
        allProductsProvider.overrideWith((ref) => Stream.value([_p])),
        activeLocationChoicesProvider.overrideWith(
          (ref, wh) async => [(id: 11, label: 'A-01 · رف')],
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
        home: Scaffold(body: InventoryBondsPicposScreen(isIssue: issue)),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

Future<void> _addProduct(WidgetTester tester) async {
  await tester.tap(find.text('إضافة صنف'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('صنف الاختبار'));
  await tester.pumpAndSettle();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  testWidgets('سند إخراج: عنوانٌ وأعمدةٌ بلا أسعار ولا نوع سند', (
    tester,
  ) async {
    await _pump(tester, issue: true);
    expect(tester.takeException(), isNull);
    expect(find.text('سند إخراج'), findsWidgets);
    expect(find.text('نوع السند'), findsNothing);
    await _addProduct(tester);
    expect(find.text('الكمية المخرجة'), findsOneWidget);
    expect(find.text('سعر التكلفة'), findsNothing);
    expect(find.text('سعر البيع'), findsNothing);
    await _finish(tester);
  });

  testWidgets('سند إدخال: النوعُ والأسعارُ كما كانت', (tester) async {
    await _pump(tester, issue: false);
    expect(find.text('سند إدخال'), findsWidgets);
    expect(find.text('نوع السند'), findsOneWidget);
    await _addProduct(tester);
    expect(find.text('الكمية المضافة'), findsOneWidget);
    expect(find.text('سعر التكلفة'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('الحفظ: الموقعُ المختار والكميةُ يصلان saveIssueBond', (
    tester,
  ) async {
    await _pump(tester, issue: true);
    await _addProduct(tester);
    await tester.tap(find.byType(DropdownButtonFormField<int?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-01 · رف').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '3');
    await tester.tap(find.byTooltip('حفظ السند'));
    await tester.pumpAndSettle();
    expect(_fake.issued, hasLength(1));
    expect(_fake.issued.single.wh, 1);
    expect(_fake.issued.single.loc, 11);
    expect(_fake.issued.single.qty, 3);
    expect(_fake.added, isEmpty);
    expect(find.text('تم حفظ سند الإخراج وخصم الأرصدة بنجاح'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('كميةٌ صفريّة تُمنع قبل الاتصال بالمتحكّم', (tester) async {
    await _pump(tester, issue: true);
    await _addProduct(tester);
    await tester.tap(find.byTooltip('حفظ السند'));
    await tester.pumpAndSettle();
    expect(_fake.issued, isEmpty);
    expect(find.text('أدخل كمية أكبر من صفر لكل صنف'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('سند إدخال بموقع: saveBond (لا الإخراج) مع الموقع', (
    tester,
  ) async {
    await _pump(tester, issue: false);
    // نوع السند الافتراضيّ «رصيد افتتاحي» يُخفي الموقع؛ نختار «سند إضافة».
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سند إضافة (Add Stock)').last);
    await tester.pumpAndSettle();
    await _addProduct(tester);
    await tester.tap(find.byType(DropdownButtonFormField<int?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-01 · رف').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(3), '4');
    await tester.tap(find.byTooltip('حفظ السند'));
    await tester.pumpAndSettle();
    expect(_fake.added, [(wh: 1, loc: 11)]);
    expect(_fake.issued, isEmpty);
    await _finish(tester);
  });
}
