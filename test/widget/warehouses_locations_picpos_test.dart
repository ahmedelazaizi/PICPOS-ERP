// «إدارة المستودعات والمواقع» و«بطاقة المستودع» (P3 skeletons): قائمةُ المستودعات
// وشجرةُ المواقع تُرسمان من مستودعٍ وهميٍّ في الذاكرة، والكتابةُ تمرّ على الواجهة
// الرفيعة (`WarehouseLocationsRepository`) لا على القاعدة. RTL، وبلا فيضٍ عند
// 1024/1366/1920، وحالةُ رفض الصلاحيّة.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/stock_read_scope_provider.dart';
import 'package:picpos_erp/domain/repositories/warehouse_locations_repository.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/providers/warehouse_locations_providers.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/screens/warehouse_card_picpos_screen.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/screens/warehouses_locations_picpos_screen.dart';

Warehouse _wh(
  int id,
  String name, {
  String? code,
  bool active = true,
  bool isDefault = false,
}) => Warehouse(
  id: id,
  name: name,
  type: 'general',
  isDefault: isDefault,
  isActive: active,
  isSystemDefault: false,
  rowVersion: 0,
  code: code,
  address: id == 1 ? 'عمّان - المنطقة الصناعية' : null,
  notes: id == 1 ? 'مستودع التوزيع' : null,
);

Map<String, dynamic> _loc(
  int id,
  int wh,
  String code, {
  int? parent,
  String? name,
  String? type,
  bool active = true,
  bool def = false,
}) => {
  'id': id,
  'warehouse_id': wh,
  'bin_code': code,
  'name': name,
  'parent_id': parent,
  'location_type': type,
  'is_active': active ? 1 : 0,
  'is_default': def ? 1 : 0,
};

class _FakeRepo implements WarehouseLocationsRepository {
  _FakeRepo() {
    rows = [
      _loc(10, 1, 'DEFAULT', def: true),
      _loc(11, 1, 'A', name: 'الممر الأول', type: 'aisle'),
      _loc(12, 1, 'A-01', parent: 11, name: 'رف لابتوبات', type: 'rack'),
      _loc(20, 2, 'DEFAULT', def: true),
    ];
  }

  final warehousesList = [
    _wh(1, 'المستودع الرئيسي', code: 'WH-1', isDefault: true),
    _wh(2, 'مستودع إربد', code: 'WH-2'),
  ];
  late List<Map<String, dynamic>> rows;
  final savedLocations = <LocationDraft>[];
  final savedWarehouses = <WarehouseDraft>[];
  final toggled = <(int, bool)>[];

  @override
  Future<List<Warehouse>> warehouses() async => warehousesList;

  @override
  Future<Warehouse?> warehouse(int id) async =>
      warehousesList.where((w) => w.id == id).firstOrNull;

  @override
  Future<List<WarehouseLocationNode>> locationTree(
    int warehouseId, {
    bool activeOnly = false,
  }) async {
    final mine = [
      for (final r in rows)
        if (r['warehouse_id'] == warehouseId &&
            (!activeOnly || r['is_active'] == 1))
          r,
    ];
    List<WarehouseLocationNode> build(int? parent, int depth) => [
      for (final r in mine)
        if (r['parent_id'] == parent)
          WarehouseLocationNode(r, depth)
            ..children.addAll(build(r['id'] as int, depth + 1)),
    ];
    return build(null, 1);
  }

  @override
  Future<Map<int, double>> locationQuantities(int warehouseId) async => {
    12: 7.5,
  };

  @override
  Future<WarehouseSummary> summary(int warehouseId) async =>
      const WarehouseSummary(
        itemCount: 3,
        stockValue: 1234.5,
        locationCount: 2,
        emptyLocationCount: 1,
      );

  @override
  Future<int> saveLocation(LocationDraft d) async {
    savedLocations.add(d);
    if (d.id == null) {
      rows.add(
        _loc(
          99,
          d.warehouseId,
          d.code,
          parent: d.parentId,
          name: d.name,
          type: d.type,
        ),
      );
    }
    return d.id ?? 99;
  }

  @override
  Future<void> setLocationActive(int locationId, bool active) async {
    toggled.add((locationId, active));
    rows.firstWhere((r) => r['id'] == locationId)['is_active'] = active ? 1 : 0;
  }

  @override
  Future<int> saveWarehouse(WarehouseDraft d) async {
    savedWarehouses.add(d);
    return d.id ?? 3;
  }

  @override
  Future<void> setWarehouseActive(int warehouseId, bool active) async {}
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  _FakeRepo repo, {
  double width = 1366,
  List<String> perms = const ['warehouses_view', 'warehouses_manage', 'inventory_view'],
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        warehouseLocationsRepositoryProvider.overrideWithValue(repo),
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
        readableStockWarehouseIdsProvider.overrideWith((ref) async => null),
        isClientModeProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: screen),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

void main() {
  for (final width in [1024.0, 1366.0, 1920.0]) {
    testWidgets('الإدارة: القائمةُ والشجرةُ بلا فيض عند $width', (
      tester,
    ) async {
      final repo = _FakeRepo();
      await _pump(
        tester,
        const WarehousesLocationsPicposScreen(),
        repo,
        width: width,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('warehouse-tile-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('warehouse-tile-2')), findsOneWidget);
      // الشجرة: الجذرُ ثم ابنُه، و«بدون موقع» للافتراضيّ، والرصيدُ المجمَّع.
      expect(find.text('بدون موقع'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('A-01'), findsOneWidget);
      expect(find.text('7.50'), findsOneWidget);
      final parentRight = tester.getTopRight(find.text('A')).dx;
      final childRight = tester.getTopRight(find.text('A-01')).dx;
      // RTL: الابنُ مُزاحٌ بمقدار الإزاحة نحو اليسار عن حافّة الجذر اليمنى.
      expect(parentRight - childRight, greaterThanOrEqualTo(15));
    });
  }

  testWidgets('RTL: قائمةُ المستودعات عن اليمين والمواقعُ عن اليسار', (
    tester,
  ) async {
    await _pump(tester, const WarehousesLocationsPicposScreen(), _FakeRepo());
    final listX = tester
        .getCenter(find.byKey(const ValueKey('warehouse-tile-1')))
        .dx;
    final treeX = tester
        .getCenter(find.byKey(const ValueKey('location-row-12')))
        .dx;
    expect(listX, greaterThan(treeX));
  });

  testWidgets('إضافة موقع: الحوارُ يمرّ على الواجهة الرفيعة ويظهر في الشجرة', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await _pump(tester, const WarehousesLocationsPicposScreen(), repo);
    await tester.tap(find.byTooltip('إضافة موقع').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'B-07');
    await tester.enterText(find.byType(TextField).at(1), 'رف الشاشات');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repo.savedLocations, hasLength(1));
    expect(repo.savedLocations.single.code, 'B-07');
    expect(repo.savedLocations.single.name, 'رف الشاشات');
    expect(repo.savedLocations.single.warehouseId, 1);
    expect(find.text('B-07'), findsOneWidget);
  });

  testWidgets('رمزٌ فارغٌ يُرفض في الحوار ولا يصل الواجهة', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const WarehousesLocationsPicposScreen(), repo);
    await tester.tap(find.byTooltip('إضافة موقع').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('رمز الموقع مطلوب'), findsOneWidget);
    expect(repo.savedLocations, isEmpty);
  });

  testWidgets('تعطيل موقع: يُستدعى setLocationActive(false) ويصير «معطل»', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await _pump(tester, const WarehousesLocationsPicposScreen(), repo);
    final row = find.byKey(const ValueKey('location-row-11'));
    await tester.tap(
      find.descendant(of: row, matching: find.byTooltip('تعطيل')),
    );
    await tester.pumpAndSettle();
    expect(repo.toggled, [(11, false)]);
    expect(
      find.descendant(of: row, matching: find.text('معطل')),
      findsOneWidget,
    );
  });

  testWidgets('تعديل موقع: الحوارُ يُملأ بقيمه ويحفظ بمعرّفه', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, const WarehousesLocationsPicposScreen(), repo);
    final row = find.byKey(const ValueKey('location-row-12'));
    await tester.tap(
      find.descendant(of: row, matching: find.byTooltip('تعديل')),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'A-01'), findsOneWidget);
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repo.savedLocations.single.id, 12);
    expect(repo.savedLocations.single.parentId, 11);
    expect(repo.savedLocations.single.type, 'rack');
  });

  testWidgets('عرضٌ فقط: بلا أزرار كتابة', (tester) async {
    await _pump(
      tester,
      const WarehousesLocationsPicposScreen(),
      _FakeRepo(),
      perms: const ['warehouses_view'],
    );
    expect(find.byKey(const ValueKey('location-row-11')), findsOneWidget);
    expect(find.byTooltip('تعطيل'), findsNothing);
    expect(find.byTooltip('إضافة موقع'), findsNothing);
    expect(find.byTooltip('إضافة مستودع'), findsNothing);
  });

  testWidgets('بلا صلاحية العرض: رسالةُ رفضٍ ولا بيانات', (tester) async {
    await _pump(
      tester,
      const WarehousesLocationsPicposScreen(),
      _FakeRepo(),
      perms: const [],
    );
    expect(find.text('لا تملك صلاحية عرض المستودعات'), findsOneWidget);
    expect(find.byKey(const ValueKey('warehouse-tile-1')), findsNothing);
  });

  testWidgets('وضع العميل: الكتابةُ مفتوحةٌ لمن يملك warehouses_manage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          warehouseLocationsRepositoryProvider.overrideWithValue(_FakeRepo()),
          currentUserPermissionsProvider.overrideWith(
            (ref) async => const ['warehouses_view', 'warehouses_manage', 'inventory_view'],
          ),
          readableStockWarehouseIdsProvider.overrideWith((ref) async => null),
          isClientModeProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          home: Scaffold(body: WarehousesLocationsPicposScreen()),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('location-row-11')), findsOneWidget);
    // الكتابة مفتوحة في وضع العميل: المستودع يُركَّب عليه معترضُ الخادم
    // (ClientWarehouseLocationsRepository — راجع اختباره الوحدوي).
    expect(find.byTooltip('تعطيل'), findsWidgets);
  });

  for (final width in [1024.0, 1366.0, 1920.0]) {
    testWidgets('بطاقة المستودع: الحقولُ والأرقامُ والمواقعُ عند $width', (
      tester,
    ) async {
      await _pump(
        tester,
        const WarehouseCardPicposScreen(warehouseId: 1),
        _FakeRepo(),
        width: width,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('المستودع الرئيسي'), findsWidgets);
      expect(find.text('WH-1'), findsOneWidget);
      expect(find.text('عمّان - المنطقة الصناعية'), findsOneWidget);
      expect(find.text('مستودع التوزيع'), findsOneWidget);
      expect(find.text('نشط'), findsWidgets);
      // ملخّصُ المواقع من الواجهة (3 أصناف · 1234.50 · 2 مواقع · 1 فارغ).
      expect(find.text('3'), findsOneWidget);
      expect(find.text('1234.500'), findsOneWidget);
      expect(find.text('A-01'), findsOneWidget);
    });
  }

  testWidgets(
    'بطاقة المستودع: التعديل يحفظ الحقولَ الجديدة (رمز/عنوان/ملاحظات)',
    (tester) async {
      final repo = _FakeRepo();
      await _pump(
        tester,
        const WarehouseCardPicposScreen(warehouseId: 1),
        repo,
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'تعديل'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'WH-1'), 'WH-9');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      final d = repo.savedWarehouses.single;
      expect(d.id, 1);
      expect(d.code, 'WH-9');
      expect(d.address, 'عمّان - المنطقة الصناعية');
      expect(d.notes, 'مستودع التوزيع');
    },
  );

  testWidgets('بطاقة المستودع من القائمة: منتقي مستودع، وبلا صلاحية = رفض', (
    tester,
  ) async {
    await _pump(tester, const WarehouseCardPicposScreen(), _FakeRepo());
    expect(find.text('المستودع'), findsWidgets);
    expect(find.text('WH-1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(
      tester,
      const WarehouseCardPicposScreen(warehouseId: 1),
      _FakeRepo(),
      perms: const [],
    );
    expect(find.text('لا تملك صلاحية عرض المستودعات'), findsOneWidget);
  });
}
