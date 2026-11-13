import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/manufacturing_picpos/bom_dialog.dart';
import 'package:picpos_erp/presentation/manufacturing_picpos/bom_validation.dart';
import 'package:picpos_erp/presentation/manufacturing_picpos/manufacturing_picpos_screen.dart';
import 'package:picpos_erp/presentation/manufacturing_picpos/mfg_guide.dart';

/// QA #10 — شاشة التصنيع في PicPos: محرر القائمة متعدد المكوّنات، أزرار الأوامر
/// (لا «عكس» للمكتمل، «إلغاء» للمسودة/قيد التنفيذ)، الصلاحيات، شريط «دليل
/// التشغيل»، وعدم الفيضان عند 1024/1366/1920.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late Warehouse warehouse;
  late int r1;
  late int r2;
  late int r3;
  late int fin;
  late int bomId;
  late List<ProductEntity> products;

  const full = {PermissionCodes.manufacturingView, PermissionCodes.manufacturingManage};
  const viewOnly = {PermissionCodes.manufacturingView};

  Future<int> product(String code, {double cost = 0}) => db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: code,
        costPrice: Value(cost),
        trackInventory: const Value(true),
      ));

  ProductEntity entity(int id, String name) => ProductEntity(id: id, code: name, name: name, salePrice: 0, costPrice: 0, currentStock: 0, minStock: 0);

  setUp(() async {
    db = AppDatabase.forTesting();
    final w = (await db.getDefaultWarehouse())!;
    warehouse = Warehouse(id: w.id, name: w.name, type: w.type, isDefault: true, isActive: true, isSystemDefault: true, rowVersion: 0);
    r1 = await product('R1', cost: 10);
    r2 = await product('R2', cost: 4);
    r3 = await product('R3', cost: 1);
    fin = await product('FIN');
    for (final r in [r1, r2, r3]) {
      await db.adjustStock(productId: r, warehouseId: w.id, quantity: 100, type: 'opening', unitCost: 5);
    }
    bomId = await db.createBOM(
      finishedProductId: fin,
      bomCode: 'B-3',
      expectedQuantity: 1,
      notes: 'ملاحظة القائمة',
      overheadPercent: 15,
      profitPercent: 25,
      components: [
        {'rawMaterialId': r1, 'quantity': 2.0, 'quantityInBase': 1.0, 'wastagePercent': 5.0, 'unit': 'قطعة'},
        {'rawMaterialId': r2, 'quantity': 1.0, 'quantityInBase': 1.0, 'wastagePercent': 2.0, 'unit': 'كجم'},
        {'rawMaterialId': r3, 'quantity': 3.0, 'quantityInBase': 0.5, 'wastagePercent': 0.0, 'unit': 'جرام'},
      ],
    );
    await db.updateBOM(
      bomId: bomId,
      finishedProductId: fin,
      bomCode: 'B-3',
      notes: 'ملاحظة القائمة',
      components: [
        {'rawMaterialId': r1, 'quantity': 2.0, 'quantityInBase': 1.0, 'wastagePercent': 5.0, 'unit': 'قطعة'},
        {'rawMaterialId': r2, 'quantity': 1.0, 'quantityInBase': 1.0, 'wastagePercent': 2.0, 'unit': 'كجم'},
        {'rawMaterialId': r3, 'quantity': 3.0, 'quantityInBase': 0.5, 'wastagePercent': 0.0, 'unit': 'جرام'},
      ],
      autoDepleteOnSale: true,
      depletionPolicy: 'always_auto_deplete',
    );
    products = [entity(r1, 'R1'), entity(r2, 'R2'), entity(r3, 'R3'), entity(fin, 'FIN')];
  });
  tearDown(() => db.close());

  Future<R> bg<R>(WidgetTester t, Future<R> Function() f) async => (await t.runAsync(f)) as R;

  List<Override> overrides(Set<String> granted, {List<BillOfMaterialData> boms = const [], List<ManufacturingOrderData> orders = const []}) => [
        databaseProvider.overrideWithValue(db),
        // لقطات لا .watch(): تيارات drift تترك مؤقتات معلّقة في اختبارات الودجت.
        allBomsProvider.overrideWith((ref) => Stream.value(boms)),
        manufacturingOrdersProvider.overrideWith((ref) => Stream.value(orders)),
        allMfgOrderCostsProvider.overrideWith((ref) => Stream.value(const <MfgOrderCostData>[])),
        allProductsProvider.overrideWith((ref) => Stream.value(products)),
        warehouseListProvider.overrideWith((ref) async => [warehouse]),
        currentUserPermissionsProvider.overrideWith((ref) async => granted.toList()),
        hasPermissionProvider.overrideWith((ref, code) async => granted.contains(code)),
      ];

  Widget app(Widget home, Set<String> granted, {List<BillOfMaterialData> boms = const [], List<ManufacturingOrderData> orders = const []}) => ProviderScope(
        overrides: overrides(granted, boms: boms, orders: orders),
        child: MaterialApp(
          builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          home: home,
        ),
      );

  void size(WidgetTester t, double w, double h) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> openBomDialog(WidgetTester t, {int? id}) async {
    size(t, 1366, 900);
    await t.pumpWidget(app(
      Scaffold(body: Builder(builder: (c) => ElevatedButton(onPressed: () => showDialog<void>(context: c, builder: (_) => BomEditorDialog(products: products, bomId: id)), child: const Text('open')))),
      full,
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  Future<void> pumpScreen(WidgetTester t, {Set<String> granted = full, double w = 1366, double h = 800}) async {
    size(t, w, h);
    final boms = await bg(t, () => (db.select(db.billOfMaterials)..where((b) => b.isActive.equals(true))).get());
    final orders = await bg(t, () => (db.select(db.manufacturingOrders)..orderBy([(o) => OrderingTerm.desc(o.id)])).get());
    await t.pumpWidget(app(const ManufacturingPicposScreen(), granted, boms: boms, orders: orders));
    await t.pumpAndSettle();
  }

  Future<int> newOrder() => db.createManufacturingOrder(bomId: bomId, orderedQty: 2, warehouseId: warehouse.id, startDate: DateTime.now());
  Future<int> mkDraft(WidgetTester t) => bg(t, newOrder);
  Future<int> mkRunning(WidgetTester t) => bg(t, () async {
        final id = await newOrder();
        await db.startProduction(id);
        return id;
      });
  Future<int> mkDone(WidgetTester t) => bg(t, () async {
        final id = await newOrder();
        await db.startProduction(id);
        await db.completeProduction(id, actualProducedQty: 2);
        return id;
      });
  Future<String> status(int id) async => (await (db.select(db.manufacturingOrders)..where((o) => o.id.equals(id))).getSingle()).status;

  group('محرر القائمة', () {
    testWidgets('تحرير قائمة بثلاثة مكوّنات يحمّلها ويحفظها كلها مع التحميل والربح والهالك والخصم التلقائي', (t) async {
      await openBomDialog(t, id: bomId);
      expect(find.text('الهالك %'), findsNWidgets(3));
      expect(find.byKey(const ValueKey('bom-auto-deplete')), findsOneWidget);
      expect(find.textContaining('مفعّل على هذه القائمة'), findsOneWidget);
      await t.tap(find.text('حفظ'));
      await t.pumpAndSettle();
      final comps = await bg(t, () => db.getBOMComponents(bomId));
      expect(comps, hasLength(3));
      expect(comps.firstWhere((c) => c.rawMaterialId == r1).wastagePercent, 5.0);
      expect(comps.firstWhere((c) => c.rawMaterialId == r2).unit, 'كجم');
      expect(comps.firstWhere((c) => c.rawMaterialId == r3).quantityInBase, 0.5);
      final h = await bg(t, () => db.customSelect('SELECT overhead_percent, profit_percent FROM bill_of_materials WHERE id = ?', variables: [Variable(bomId)]).getSingle());
      expect((h.data['overhead_percent'] as num).toDouble(), 15);
      expect((h.data['profit_percent'] as num).toDouble(), 25);
      final bom = (await bg(t, () => db.getBOM(bomId)))!;
      expect(bom.autoDepleteOnSale, isTrue);
      expect(bom.notes, 'ملاحظة القائمة');
    });

    testWidgets('كمية صفر ← رسالة ظاهرة وبلا حفظ', (t) async {
      await openBomDialog(t, id: bomId);
      await t.enterText(find.widgetWithText(TextField, 'كمية الخامة').first, '0');
      await t.tap(find.text('حفظ'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('bom-error')), findsOneWidget);
      expect(find.textContaining('الكمية يجب أن تكون أكبر من صفر'), findsOneWidget);
      expect((await bg(t, () => db.getBOMComponents(bomId))).first.quantity, 2.0);
    });

    testWidgets('إضافة سطر فارغ ثم حذفه، وحذف مكوّن يُحفظ كمكوّنين', (t) async {
      await openBomDialog(t, id: bomId);
      await t.tap(find.byKey(const ValueKey('bom-add-component')));
      await t.pumpAndSettle();
      expect(find.text('الهالك %'), findsNWidgets(4));
      await t.tap(find.byTooltip('حذف المكوّن').last); // السطر الفارغ
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('حذف المكوّن').last); // R3
      await t.pumpAndSettle();
      expect(find.text('الهالك %'), findsNWidgets(2));
      await t.tap(find.text('حفظ'));
      await t.pumpAndSettle();
      expect(await bg(t, () => db.getBOMComponents(bomId)), hasLength(2));
    });

    testWidgets('1024: لا فيضان في المحرر', (t) async {
      size(t, 1024, 768);
      await t.pumpWidget(app(
        Scaffold(body: Builder(builder: (c) => ElevatedButton(onPressed: () => showDialog<void>(context: c, builder: (_) => BomEditorDialog(products: products, bomId: bomId)), child: const Text('open')))),
        full,
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    test('التحقق الخالص: تكرار/المنتج نفسه/كمية/هالك/خلو', () {
      BomLineInput l(int? m, {double? q = 1, double? f = 1, double? w = 0}) => BomLineInput(rawMaterialId: m, quantity: q, baseFactor: f, wastagePercent: w);
      String? v(List<BomLineInput> lines, {String code = 'C', int? fin = 9, double? exp = 1}) => validateBomInput(code: code, finishedProductId: fin, expectedQuantity: exp, lines: lines);
      expect(v([l(1), l(2)]), isNull);
      expect(v([l(1), l(1)]), contains('مكرّرة'));
      expect(v([l(9)]), contains('المنتج التام نفسه'));
      expect(v([l(1, q: 0)]), contains('الكمية'));
      expect(v([l(1, w: -1)]), contains('الهالك'));
      expect(v([l(1, f: 0)]), contains('معامل'));
      expect(v([]), contains('مكوّناً'));
      expect(v([l(null)]), contains('الخامة'));
      expect(v([l(1)], code: ' '), contains('كود'));
      expect(v([l(1)], fin: null), contains('المنتج التام'));
      expect(v([l(1)], exp: 0), contains('الناتج'));
    });

    test('كشف الدوران المباشر وغير المباشر', () async {
      // 5 = FIN يتكوّن من 6، و6 يتكوّن من 5 ← دوران
      final graph = {6: [7], 7: [5]};
      Future<List<int>> children(int p) async => graph[p] ?? const [];
      expect(await findBomCycle(finishedProductId: 5, componentIds: [6], childrenOf: children), isNotNull);
      expect(await findBomCycle(finishedProductId: 5, componentIds: [8], childrenOf: children), isNull);
    });
  });

  group('أوامر الإنتاج', () {
    testWidgets('لا زر «عكس» للمكتمل؛ المسودة «إلغاء»؛ قيد التنفيذ «إلغاء وإرجاع الخامات»', (t) async {
      await mkDone(t);
      await mkRunning(t);
      await mkDraft(t);
      await pumpScreen(t);
      await t.tap(find.text('أوامر الإنتاج').first);
      await t.pumpAndSettle();
      expect(find.text('عكس'), findsNothing);
      expect(find.text('عكس الأمر'), findsNothing);
      expect(find.text('إلغاء'), findsOneWidget);
      expect(find.text('إلغاء وإرجاع الخامات'), findsOneWidget);
      expect(find.text('مكتمل — للقراءة فقط'), findsOneWidget);
    });

    testWidgets('إلغاء مسودة من الشاشة يحوّلها إلى ملغى', (t) async {
      final draft = await mkDraft(t);
      await pumpScreen(t);
      await t.tap(find.text('أوامر الإنتاج').first);
      await t.pumpAndSettle();
      await t.tap(find.text('إلغاء'));
      await t.pumpAndSettle();
      await t.tap(find.text('إلغاء الأمر'));
      await t.pumpAndSettle();
      expect(await bg(t, () => status(draft)), 'cancelled');
    });

    testWidgets('إلغاء أمر قيد التنفيذ يعيد الخامات', (t) async {
      final running = await mkRunning(t);
      await pumpScreen(t);
      await t.tap(find.text('أوامر الإنتاج').first);
      await t.pumpAndSettle();
      await t.tap(find.text('إلغاء وإرجاع الخامات'));
      await t.pumpAndSettle();
      await t.tap(find.text('إلغاء الأمر'));
      await t.pumpAndSettle();
      expect(await bg(t, () => status(running)), 'cancelled');
      final q = await bg(t, () => db.customSelect('SELECT quantity FROM inventory_balances WHERE product_id = ?', variables: [Variable(r1)]).getSingle());
      expect((q.data['quantity'] as num).toDouble(), closeTo(100, 1e-9));
    });

    testWidgets('manufacturing_view وحدها: لا أزرار تغيير', (t) async {
      await mkDraft(t);
      await pumpScreen(t, granted: viewOnly);
      await t.tap(find.text('أوامر الإنتاج').first);
      await t.pumpAndSettle();
      expect(find.text('عرض فقط'), findsOneWidget);
      expect(find.text('بدء'), findsNothing);
      expect(find.text('إلغاء'), findsNothing);
      expect(find.text('أمر إنتاج جديد'), findsNothing);
    });

    testWidgets('إنشاء أمر بلا قوائم يعرض رسالة بدل الصمت', (t) async {
      await bg(t, () async {
        await (db.delete(db.bomComponents)..where((c) => c.bomId.equals(bomId))).go();
        await (db.delete(db.billOfMaterials)..where((b) => b.id.equals(bomId))).go();
      });
      await pumpScreen(t);
      await t.tap(find.text('أوامر الإنتاج').first);
      await t.pumpAndSettle();
      await t.tap(find.text('أمر إنتاج جديد'));
      await t.pumpAndSettle();
      expect(find.textContaining('أنشئ قائمة مكوّنات أولاً'), findsWidgets);
    });
  });

  group('دليل التشغيل', () {
    test('الخطوة الحالية من حالة الأمر', () {
      expect(mfgGuideStepFor(hasBom: false), MfgGuideStep.recipe);
      expect(mfgGuideStepFor(hasBom: true), MfgGuideStep.order);
      expect(mfgGuideStepFor(hasBom: true, orderStatus: 'draft'), MfgGuideStep.issue);
      expect(mfgGuideStepFor(hasBom: true, orderStatus: 'in_progress'), MfgGuideStep.output);
      expect(mfgGuideStepFor(hasBom: true, orderStatus: 'completed'), MfgGuideStep.close);
      expect(mfgGuideStepFor(hasBom: true, orderStatus: 'cancelled'), isNull);
    });

    testWidgets('الشريط يعكس حالة الأمر المختار ويربط بالإجراء التالي', (t) async {
      await mkRunning(t);
      await mkDraft(t); // الأحدث مسودة
      await pumpScreen(t);
      expect(find.byKey(const ValueKey('mfg-guide-bar')), findsOneWidget);
      await t.tap(find.text('أوامر الإنتاج').first);
      await t.pumpAndSettle();
      await t.tap(find.text('مسودة'));
      await t.pumpAndSettle();
      expect(find.textContaining('اضغط «بدء» لصرف الخامات'), findsOneWidget);
      await t.tap(find.text('قيد التنفيذ'));
      await t.pumpAndSettle();
      expect(find.textContaining('ثم «إكمال» وسجّل الكمية الفعلية'), findsOneWidget);
      await t.tap(find.text('قوائم المكوّنات').first);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('mfg-guide-next')));
      await t.pumpAndSettle();
      expect(find.text('أمر إنتاج جديد'), findsOneWidget);
    });

    testWidgets('بلا قوائم: الخطوة الأولى «وصفة»', (t) async {
      await bg(t, () async {
        await (db.delete(db.bomComponents)..where((c) => c.bomId.equals(bomId))).go();
        await (db.delete(db.billOfMaterials)..where((b) => b.id.equals(bomId))).go();
      });
      await pumpScreen(t);
      expect(find.textContaining('ابدأ بإنشاء قائمة مكوّنات'), findsOneWidget);
    });
  });

  for (final s in const [Size(1024, 768), Size(1366, 768), Size(1920, 1080)]) {
    testWidgets('بلا فيضان ${s.width.toInt()}: كل التبويبات مع أوامر بكل الحالات', (t) async {
      await mkDone(t);
      await mkRunning(t);
      await mkDraft(t);
      await pumpScreen(t, w: s.width, h: s.height);
      for (final tab in ['قوائم المكوّنات', 'أوامر الإنتاج', 'التشفية', 'التكاليف الإضافية', 'التقارير']) {
        await t.tap(find.text(tab).first);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'تبويب $tab عند ${s.width}');
      }
    });
  }
}
