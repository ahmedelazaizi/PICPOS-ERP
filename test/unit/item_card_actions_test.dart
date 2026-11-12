// كتابات بطاقة الصنف على قاعدة Drift في الذاكرة: الحقول الأساسية تمرّ على
// ProductsController.updateProduct (مسار حوار الصنف نفسه) ويظهر التغيّر في
// بيانات البطاقة، وحقول name_en/brand/reorder_point محلية مستقلة فقط، والتسعير
// والباركودات والوحدات والمواقع عبر مستودعاتها.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/product_locations_repository.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_actions.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_providers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  late int pid;
  late int wh;

  ProviderContainer container({bool client = false}) {
    final k = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        isClientModeProvider.overrideWithValue(client),
      ],
    );
    addTearDown(k.dispose);
    return k;
  }

  setUp(() async {
    db = AppDatabase.withExecutor(
      markTestExecutor(
        NativeDatabase.memory(setup: (d) => d.execute('PRAGMA foreign_keys = ON;')),
      ),
    );
    pid = await db.into(db.products).insert(
      ProductsCompanion.insert(code: 'P-1', name: 'صنف أول', salePrice: const Value(10), minStock: const Value(2)),
    );
    await db.into(db.products).insert(
      ProductsCompanion.insert(code: 'P-2', name: 'صنف ثان', barcode: const Value('DUP-1')),
    );
    wh = await db.insertWarehouse(WarehousesCompanion.insert(name: 'مستودع اختبار'));
    c = container();
  });

  tearDown(() => db.close());

  Future<dynamic> card() => c.read(itemCardDataProvider(pid).future);

  test('saveCore: الاسم والحد الأدنى يُحفظان عبر مسار الصنف ويظهران في البطاقة', () async {
    final before = await card();
    final err = await c.read(itemCardActionsProvider).saveCore(
      before.product,
      name: 'اسم جديد',
      minStock: 7,
    );
    expect(err, isNull);
    final after = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(after.product.name, 'اسم جديد');
    expect(after.product.minStock, 7);
    expect(after.product.salePrice, 10, reason: 'ما لم يتغيّر لا يُمسّ');
  });

  test('saveCore: اسم فارغ وباركود مكرّر يُرفضان بلا كتابة', () async {
    final p = (await card()).product;
    final actions = c.read(itemCardActionsProvider);
    expect(await actions.saveCore(p, name: '  '), 'name');
    expect(await actions.saveCore(p, barcode: 'DUP-1'), 'barcode');
    final row = await (db.select(db.products)..where((t) => t.id.equals(pid))).getSingle();
    expect(row.name, 'صنف أول');
    expect(row.barcode, isNull);
  });

  test('saveCore: علَم النشاط يُحفظ', () async {
    final p = (await card()).product;
    expect(await c.read(itemCardActionsProvider).saveCore(p, isActive: false), isNull);
    final row = await (db.select(db.products)..where((t) => t.id.equals(pid))).getSingle();
    expect(row.isActive, isFalse);
  });

  test('saveExtras: name_en/brand/reorder_point في الوضع المستقل', () async {
    final err = await c.read(itemCardActionsProvider).saveExtras(
      pid, nameEn: 'English', brand: 'Acme', reorderPoint: 4);
    expect(err, isNull);
    final d = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(d.nameEn, 'English');
    expect(d.brand, 'Acme');
    expect(d.reorderPoint, 4);
  });

  test('saveExtras: وضع العميل لم يعد مقفلاً — يمرّ على مسار الصنف نفسه (التفاصيل في product_extras_client_mode_test)', () async {
    final k = container(client: true);
    // Standalone network mode here, so the controller writes locally; the
    // client-mode outbox payload is asserted in product_extras_client_mode_test.
    final err = await k.read(itemCardActionsProvider).saveExtras(pid, nameEn: 'X');
    expect(err, isNull);
    final row = await (db.select(db.products)..where((t) => t.id.equals(pid))).getSingle();
    expect(row.nameEn, 'X');
  });

  test('سعر المستودع: يُحفظ ويظهر في البطاقة', () async {
    expect(await c.read(itemCardActionsProvider).saveWarehousePrice(pid, wh, 12.5), isNull);
    await db.into(db.inventoryBalances).insert(
      InventoryBalancesCompanion.insert(productId: pid, warehouseId: wh, quantity: const Value(3)),
    );
    final d = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(d.warehouses.single.warehousePrice, 12.5);
    expect(await c.read(itemCardActionsProvider).saveWarehousePrice(pid, wh, -1), 'price');
  });

  test('الباركود الإضافي: إضافة، رفض المكرّر، حذف', () async {
    final a = c.read(itemCardActionsProvider);
    expect(await a.addBarcode(pid, 'ALT-1'), isNull);
    expect(await a.addBarcode(pid, 'DUP-1'), 'barcode');
    var d = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(d.barcodeRows.map((b) => b.barcode), ['ALT-1']);
    await a.removeBarcode(pid, d.barcodeRows.single.id);
    d = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(d.barcodeRows, isEmpty);
  });

  test('الوحدة: معامل التحويل والسعر يُحفظان، وقيمة غير صالحة تُرفض', () async {
    final uid = await db.into(db.productUnits).insert(
      ProductUnitsCompanion.insert(
        productId: pid, unitName: 'كرتونة',
        quantityInBase: const Value(6), salePrice: const Value(50)),
    );
    final a = c.read(itemCardActionsProvider);
    expect(await a.saveUnit(pid, uid, factor: 12, salePrice: 90), isNull);
    expect(await a.saveUnit(pid, uid, factor: 0, salePrice: 90), 'unit');
    final d = (await c.refresh(itemCardDataProvider(pid).future))!;
    final u = d.units.singleWhere((x) => x.id == uid);
    expect(u.factor, 12);
    expect(u.salePrice, 90);
  });

  test('المواقع: استبدال تعيين الصنف عبر الـDAO ويظهر في البطاقة', () async {
    final l1 = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-1');
    final l2 = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-2');
    final a = c.read(itemCardActionsProvider);
    await a.replaceLocations(pid, wh, [(locationId: l1, isPrimary: true), (locationId: l2, isPrimary: false)]);
    var d = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(d.locations.map((l) => l.code).toSet(), {'A-1', 'A-2'});
    expect(d.locations.firstWhere((l) => l.code == 'A-1').isPrimary, isTrue);
    await a.replaceLocations(pid, wh, [(locationId: l2, isPrimary: true)]);
    d = (await c.refresh(itemCardDataProvider(pid).future))!;
    expect(d.locations.map((l) => l.code), ['A-2']);
    expect(d.locations.single.locationId, l2);
  });

  group('مواقع الصنف في وضع العميل', () {
    test('تمرّ على الخادم (المعترض) ولا تُكتب محلياً عند القبول', () async {
      final l1 = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-1');
      Map<String, dynamic>? sent;
      final repo = ClientProductLocationsRepository(
        DaoProductLocationsRepository(db),
        remote: ({required productId, required warehouseId, required locations}) async {
          sent = {'p': productId, 'w': warehouseId, 'l': locations};
          return true;
        },
      );
      await repo.replace(productId: pid, warehouseId: wh, locations: [(locationId: l1, isPrimary: true)]);
      expect(sent!['l'], [{'locationId': l1, 'isPrimary': true}]);
      expect(await db.productLocations(pid), isEmpty);
    });

    test('غير قابلة للتوجيه ⇒ احتياطٌ محلي', () async {
      final l1 = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-1');
      final repo = ClientProductLocationsRepository(
        DaoProductLocationsRepository(db),
        remote: ({required productId, required warehouseId, required locations}) async => false,
      );
      await repo.replace(productId: pid, warehouseId: wh, locations: [(locationId: l1, isPrimary: true)]);
      expect(await db.productLocations(pid), hasLength(1));
    });
  });
}
