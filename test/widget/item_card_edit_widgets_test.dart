// بطاقة الصنف القابلة للتعديل — واجهات التبويبات على بياناتٍ وهميّة: الحقول،
// بطاقة مستوى المخزون وشريطها وشارتها، حالات الصلاحية (قراءة فقط/تعديل)، قفل
// الحقول غير المدعومة بالخادم في وضع العميل، وعدم الفيض عند 1024/1366/1920.
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'dart:typed_data';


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
import 'package:picpos_erp/data/repositories/product_locations_repository.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/item_card_data.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_actions.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_providers.dart';
import 'package:picpos_erp/presentation/item_card_picpos/screens/item_card_picpos_screen.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/providers/warehouse_locations_providers.dart';

const _p = ProductEntity(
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
);

ItemCardData _data({double qty1 = 9, double qty2 = 3}) => ItemCardData(
  product: _p,
  unitName: 'قطعة',
  nameEn: 'ThinkPad English',
  brand: 'Lenovo',
  reorderPoint: 8,
  egsCode: 'EG-1',
  warehouses: [
    ItemWarehouseRow(warehouseId: 1, warehouseName: 'الرئيسي', quantity: qty1, warehousePrice: 860),
    ItemWarehouseRow(warehouseId: 2, warehouseName: 'إربد', quantity: qty2),
  ],
  units: const [
    ItemUnitRow(id: 5, name: 'كرتونة', factor: 6, salePrice: 4900),
  ],
  barcodes: const ['X-1'],
  barcodeRows: const [ItemBarcodeRow(id: 9, barcode: 'X-1')],
  locations: const [
    ItemLocationRow(
      warehouseId: 1,
      locationId: 11,
      warehouseName: 'الرئيسي',
      code: 'A-01',
      isPrimary: true,
    ),
  ],
);

class _FakeLocRepo implements ProductLocationsRepository {
  final calls = <(int, int, List<int>)>[];

  @override
  Future<void> replace({
    required int productId,
    required int warehouseId,
    required List<({int locationId, bool isPrimary})> locations,
  }) async => calls.add((productId, warehouseId, [for (final l in locations) l.locationId]));
}

/// Records the save calls the overview tab makes (the real save path is
/// covered against a real database in product_extras_client_mode_test.dart).
class _SpyActions extends ItemCardActions {
  _SpyActions(super.ref);

  final saved = <({bool setExtras, String? nameEn, String? brand, double? reorderPoint})>[];

  @override
  Future<SaveResult> saveCore(
    ProductEntity p, {
    String? name,
    int? categoryId,
    String? barcode,
    double? minStock,
    bool? isActive,
    bool? trackInventory,
    bool? allowNegativeSale,
    bool? trackExpiry,
    Uint8List? imageData,
    bool setExtras = false,
    String? nameEn,
    String? brand,
    double? reorderPoint,
  }) async {
    saved.add((setExtras: setExtras, nameEn: nameEn, brand: brand, reorderPoint: reorderPoint));
    return null;
  }
}

Future<void> _pump(
  WidgetTester t, {
  double width = 1366,
  List<String> perms = const ['inventory_view', 'stock_view'],
  ItemCardData? data,
  bool client = false,
  _FakeLocRepo? locRepo,
  ItemCardActions Function(Ref ref)? actionsFactory,
}) async {
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
        readableStockWarehouseIdsProvider.overrideWith((ref) async => null),
        isClientModeProvider.overrideWithValue(client),
        allProductsProvider.overrideWith((ref) => Stream.value([_p])),
        comboSetupProvider.overrideWith((ref, id) async => const []),
        productRoutingProvider
            .overrideWith((ref, id) async => const ProductRouting()),
        priceListBranchesProvider.overrideWith((ref) async => const {}),
        itemCardDataProvider.overrideWith((ref, id) async => data ?? _data()),
        productMovementsProvider.overrideWith((ref, id) => Stream.value([
          StockMovementData(
            id: 1, productId: 1, warehouseId: 1, movementType: 'bond_in',
            quantity: 9, balanceAfter: 9, warehouseName: 'الرئيسي',
            createdAt: DateTime(2026, 11, 2)),
          StockMovementData(
            id: 2, productId: 1, warehouseId: 2, movementType: 'sale',
            quantity: -1, balanceAfter: 2, warehouseName: 'إربد',
            createdAt: DateTime(2026, 11, 3)),
        ])),
        itemCardWarehousesProvider.overrideWith(
          (ref) async => [(id: 1, name: 'الرئيسي'), (id: 2, name: 'إربد')],
        ),
        itemCardCategoriesProvider.overrideWith(
          (ref) async => [(id: 3, name: 'أجهزة حاسوب'), (id: 4, name: 'ملحقات')],
        ),
        activeLocationChoicesProvider.overrideWith(
          (ref, wh) async => [(id: 11, label: 'A-01'), (id: 12, label: 'A-02')],
        ),
        productLocationsRepositoryProvider.overrideWithValue(locRepo ?? _FakeLocRepo()),
        if (actionsFactory != null)
          itemCardActionsProvider.overrideWith((ref) => actionsFactory(ref)),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: ItemCardPicposScreen(productId: 1)),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await t.pump();
  }
}

/// ينقل الفهرسُ الجانبيُّ إلى القسم.
Future<void> _tab(WidgetTester t, String label) async {
  final f = find.byKey(ValueKey('item-toc-$label'));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

const _editor = [
  'inventory_view', 'stock_view', 'products_edit', 'products_price_view', 'products_cost_view',
  'products_barcode', 'products_units', 'products_expiry', 'inventory_edit',
];

void main() {
  // شاشاتُ «الكاملة»: الافتراضيُّ في الاختبارات «لايت».
  setUpAll(() => EffectiveEdition.debugOverride = 'full');
  tearDownAll(() => EffectiveEdition.debugOverride = null);
  for (final w in [1024.0, 1366.0, 1920.0]) {
    testWidgets('كل التبويبات بلا فيض عند $w', (t) async {
      await _pump(t, width: w, perms: _editor);
      for (final tab in const [
        'نظرة عامة', 'المستودعات', 'التسعير', 'الحركة', 'الإعدادات',
        'الهوية والوحدات والفروع', 'الوجبة', 'الإتاحة والمحطات', 'الملفات والمحاسبة', 'مواقع المخزون',
      ]) {
        await _tab(t, tab);
        expect(t.takeException(), isNull, reason: tab);
      }
    });
  }

  testWidgets('الرأس: الاسمان والعلامة والسعر وشارة المخزون وزرّ التعديل الكامل', (t) async {
    await _pump(t, perms: _editor);
    expect(find.text('ThinkPad English'), findsWidgets);
    expect(find.textContaining('Lenovo'), findsWidgets);
    expect(find.textContaining('850.00'), findsWidgets);
    expect(find.descendant(of: find.byKey(const Key('item_header_status')),
        matching: find.text('مخزون جيد')), findsOneWidget);
    expect(find.byKey(const Key('item_full_edit')), findsOneWidget);
  });

  testWidgets('نظرة عامة: حقول معبّأة، وشريط التقدّم = 12/15، وحد إعادة الطلب', (t) async {
    await _pump(t, perms: _editor);
    expect(find.widgetWithText(TextField, 'Lenovo ThinkPad E14'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'ThinkPad English'), findsOneWidget);
    expect(find.widgetWithText(TextField, '6291041500213'), findsOneWidget);
    final bar = t.widget<LinearProgressIndicator>(find.byKey(const Key('item_stock_progress')));
    expect(bar.value, closeTo(12 / 15, 0.001)); // max(min*3=15, total=12)
    final card = find.byKey(const Key('item_stock_card'));
    expect(find.descendant(of: card, matching: find.text('8.00')), findsOneWidget);
  });

  testWidgets('شارة المخزون: منخفض ونافد', (t) async {
    await _pump(t, data: _data(qty1: 3, qty2: 1)); // 4 ≤ min 5
    expect(find.descendant(of: find.byKey(const Key('item_stock_status')),
        matching: find.text('مخزون منخفض')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('item_header_status')),
        matching: find.text('مخزون منخفض')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await _pump(t, data: _data(qty1: 0, qty2: 0));
    expect(find.text('مخزون نافد'), findsWidgets);
  });

  testWidgets('قراءة فقط: الحقول معطّلة، بلا زر حفظ ولا تعديل كامل', (t) async {
    await _pump(t);
    final f = t.widget<TextField>(find.widgetWithText(TextField, 'Lenovo ThinkPad E14'));
    expect(f.enabled, isFalse);
    expect(find.byKey(const Key('item_overview_save')), findsNothing);
    expect(find.byKey(const Key('item_full_edit')), findsNothing);
    await _tab(t, 'التسعير');
    expect(find.byIcon(Icons.save), findsNothing);
    expect(find.byKey(const ValueKey('wh-price-1')), findsOneWidget);
    await _tab(t, 'الهوية والوحدات والفروع');
    expect(find.byKey(const Key('add_barcode')), findsNothing);
    await _tab(t, 'مواقع المخزون');
    expect(find.byKey(const ValueKey('loc-assign-1')), findsNothing);
    await _tab(t, 'الإعدادات');
    final sw = t.widget<SwitchListTile>(find.byKey(const Key('flag_active')));
    expect(sw.onChanged, isNull);
  });

  testWidgets('بلا صلاحية التكلفة: القيمة مقنّعة في الرأس', (t) async {
    await _pump(t);
    expect(find.textContaining('620.00'), findsNothing);
    expect(find.textContaining('••••'), findsWidgets);
  });

  testWidgets('صلاحية التعديل: زر الحفظ ظاهر والحقول مفعّلة', (t) async {
    await _pump(t, perms: _editor);
    final f = t.widget<TextField>(find.widgetWithText(TextField, 'Lenovo ThinkPad E14'));
    expect(f.enabled, isTrue);
    expect(find.byKey(const Key('item_overview_save')), findsOneWidget);
  });

  testWidgets('وضع العميل: الحقول الثلاثة مفتوحة بلا تنبيه قفل، والحفظ يمرّ على مسار الصنف', (t) async {
    late _SpyActions actions;
    await _pump(t, perms: _editor, client: true, actionsFactory: (ref) => actions = _SpyActions(ref));
    final en = find.widgetWithText(TextField, 'ThinkPad English');
    expect(t.widget<TextField>(en).enabled, isTrue);
    expect(t.widget<TextField>(find.widgetWithText(TextField, 'Lenovo')).enabled, isTrue);
    expect(t.widget<TextField>(find.widgetWithText(TextField, '8.00')).enabled, isTrue);
    expect(find.text('الاسم الإنجليزي والعلامة وحد إعادة الطلب تُعدَّل على الخادم'), findsNothing);

    await t.enterText(en, 'New English');
    await t.enterText(find.widgetWithText(TextField, 'Lenovo'), 'Acme');
    await t.enterText(find.widgetWithText(TextField, '8.00'), '12.5');
    await t.tap(find.byKey(const Key('item_overview_save')));
    await t.pumpAndSettle();
    expect(actions.saved, hasLength(1));
    final call = actions.saved.single;
    expect(call.setExtras, isTrue);
    expect(call.nameEn, 'New English');
    expect(call.brand, 'Acme');
    expect(call.reorderPoint, 12.5);
  });

  testWidgets('قراءة فقط في وضع العميل: الحقول الثلاثة معطّلة بلا صلاحية التعديل', (t) async {
    await _pump(t, client: true);
    expect(t.widget<TextField>(find.widgetWithText(TextField, 'ThinkPad English')).enabled, isFalse);
    expect(t.widget<TextField>(find.widgetWithText(TextField, 'Lenovo')).enabled, isFalse);
    expect(find.byKey(const Key('item_overview_save')), findsNothing);
  });

  testWidgets('شارة المخزون: حد إعادة الطلب يجعل المخزون منخفضاً قبل الحد الأدنى', (t) async {
    // total 12 > min 5, but <= reorder point 15.
    await _pump(t, data: ItemCardData(
      product: _p, reorderPoint: 15,
      warehouses: [ItemWarehouseRow(warehouseId: 1, warehouseName: 'الرئيسي', quantity: 12)],
    ));
    expect(find.descendant(of: find.byKey(const Key('item_stock_status')),
        matching: find.text('مخزون منخفض')), findsOneWidget);
  });

  testWidgets('المستودعات: عمود المواقع من مواقع الصنف', (t) async {
    await _pump(t, perms: _editor);
    await _tab(t, 'المستودعات');
    expect(find.text('A-01'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('item-section-المستودعات')),
        matching: find.text('إربد'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('الحركة: مرشّح المستودع يُخفي حركات المستودع الآخر', (t) async {
    await _pump(t, perms: _editor);
    await _tab(t, 'الحركة');
    expect(find.text('bond_in'), findsOneWidget);
    expect(find.text('sale'), findsOneWidget);
    await t.tap(find.byKey(const Key('movement_warehouse_filter')));
    await t.pumpAndSettle();
    await t.tap(find.text('إربد').last);
    await t.pumpAndSettle();
    expect(find.text('bond_in'), findsNothing);
    expect(find.text('sale'), findsOneWidget);
  });

  testWidgets('الهوية: الباركود الإضافي بزر حذف، والتوفر حسب الفرع «غير معروض»', (t) async {
    await _pump(t, perms: _editor);
    await _tab(t, 'الهوية والوحدات والفروع');
    expect(find.byKey(const ValueKey('barcode-9')), findsOneWidget);
    expect(find.byKey(const Key('add_barcode')), findsOneWidget);
    expect(find.text('غير معروض'), findsOneWidget);
    expect(find.text('كرتونة'), findsOneWidget);
  });

  testWidgets('الملفات: أكواد الفاتورة الإلكترونية والحسابات للقراءة', (t) async {
    await _pump(t, perms: _editor);
    await _tab(t, 'الملفات والمحاسبة');
    expect(find.text('EG-1'), findsOneWidget);
    expect(find.text('من الحسابات الافتراضية للنظام'), findsOneWidget);
  });

  testWidgets('المواقع: التعيين يمرّ على مستودع المواقع بالقائمة الكاملة', (t) async {
    final repo = _FakeLocRepo();
    await _pump(t, perms: _editor, locRepo: repo);
    await _tab(t, 'مواقع المخزون');
    expect(find.byKey(const ValueKey('assigned-11')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('loc-pick-1')));
    await t.pumpAndSettle();
    await t.tap(find.text('A-02').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('loc-assign-1')));
    await t.pumpAndSettle();
    expect(repo.calls.single.$1, 1);
    expect(repo.calls.single.$2, 1);
    expect(repo.calls.single.$3, [11, 12]);
  });

  testWidgets('المواقع: إلغاء التعيين يرسل القائمة بدون الموقع', (t) async {
    final repo = _FakeLocRepo();
    await _pump(t, perms: _editor, locRepo: repo);
    await _tab(t, 'مواقع المخزون');
    final chip = t.widget<Chip>(find.byKey(const ValueKey('assigned-11')));
    chip.onDeleted!();
    await t.pumpAndSettle();
    expect(repo.calls.single.$2, 1);
    expect(repo.calls.single.$3, isEmpty);
  });
}
