// Barcode scan lookup against a large catalog (1500+ products).
//
// Field report: after registering many products, scanning a barcode in the POS
// answers "item not found" although the product is in the products list.
// These tests drive the SAME code the cashier hits — `searchBarcode` of both
// the classic and the PicPos POS controllers, which go through
// `productRepositoryProvider` → `DriftProductRepository` → the barcode DAO.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_search_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_search_controller.dart';

const _total = 1500;

Future<void> _settle() async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void _silencePlugins(TestWidgetsFlutterBinding binding) {
  for (final ch in const [
    'xyz.luan/audioplayers.global',
    'xyz.luan/audioplayers',
    'plugins.flutter.io/path_provider',
  ]) {
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
  }
}

/// Ids of the hand-made products every scenario below looks for.
class _Seed {
  late int late1400; // plain product far past any 50/100/200 page
  late int leadingZeros; // barcode '0001234567890'
  late int strippedTwin; // barcode '1234567890' (what zero-stripping would hit)
  late int alternate; // alternate barcode 'ALT-1300'
  late int unit; // carton barcode 'CARTON-1200'
  late int activeDup; // active product sharing an alternate with an inactive one
  late int inactiveDup;
  late int deleted; // soft-deleted product, barcode 'GONE-1'
  late int barcodeOwner; // barcode '777000'
  late int codeOwner; // CODE '777000' (a different product)
}

Future<_Seed> _seedCatalog(AppDatabase db) async {
  await db.batch((b) {
    b.insertAll(db.products, [
      for (var i = 1; i <= _total; i++)
        ProductsCompanion.insert(
          code: 'P$i',
          name: 'Product $i',
          barcode: Value('${100000 + i}'),
          salePrice: const Value(10),
          currentStock: const Value(100),
        ),
    ]);
  });
  Future<int> idOf(String code) async => (await (db.select(db.products)
            ..where((p) => p.code.equals(code)))
          .getSingle())
      .id;
  Future<void> setBarcode(int id, String barcode) =>
      (db.update(db.products)..where((p) => p.id.equals(id)))
          .write(ProductsCompanion(barcode: Value(barcode)));

  final s = _Seed();
  s.late1400 = await idOf('P1400');
  s.leadingZeros = await idOf('P10');
  await setBarcode(s.leadingZeros, '0001234567890');
  s.strippedTwin = await idOf('P11');
  await setBarcode(s.strippedTwin, '1234567890');

  s.alternate = await idOf('P1300');
  await db.insertProductBarcode(s.alternate, 'ALT-1300');

  s.unit = await idOf('P1200');
  await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        productId: s.unit,
        unitName: 'carton',
        barcode: const Value('CARTON-1200'),
        quantityInBase: const Value(12),
        salePrice: const Value(100),
      ));

  // The inactive product has the LOWER id, so a "pick one barcode row, then
  // filter active" lookup lands on it and misses the real product.
  s.inactiveDup = await idOf('P20');
  s.activeDup = await idOf('P1450');
  await db.insertProductBarcode(s.inactiveDup, 'SHARED-ALT');
  await db.insertProductBarcode(s.activeDup, 'SHARED-ALT');
  await (db.update(db.products)..where((p) => p.id.equals(s.inactiveDup)))
      .write(const ProductsCompanion(isActive: Value(false)));

  s.deleted = await idOf('P30');
  await setBarcode(s.deleted, 'GONE-1');
  // Only an item without stock can be deleted.
  await (db.update(db.products)..where((p) => p.id.equals(s.deleted)))
      .write(const ProductsCompanion(currentStock: Value(0)));
  await db.deleteProduct(s.deleted);

  s.barcodeOwner = await idOf('P40');
  await setBarcode(s.barcodeOwner, '777000');
  s.codeOwner = await idOf('P41');
  await (db.update(db.products)..where((p) => p.id.equals(s.codeOwner)))
      .write(const ProductsCompanion(code: Value('777000')));
  return s;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => _silencePlugins(binding));

  late AppDatabase db;
  late ProviderContainer container;
  late _Seed seed;

  setUp(() async {
    db = AppDatabase.forTesting();
    seed = await _seedCatalog(db);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
      enableNegativeSalesProvider.overrideWith((ref) async => false),
      preventItemStackingProvider.overrideWith((ref) async => false),
    ]);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
  });

  final scanners = <String, ({
    Future<void> Function(ProviderContainer, String) scan,
    String? Function(ProviderContainer) kind,
  })>{
    'classic POS': (
      scan: (c, code) =>
          c.read(posSearchControllerProvider.notifier).searchBarcode(code),
      kind: (c) => c.read(posSearchControllerProvider).errorKind?.name,
    ),
    'PicPos POS': (
      scan: (c, code) =>
          c.read(picposSearchControllerProvider.notifier).searchBarcode(code),
      kind: (c) => c.read(picposSearchControllerProvider).errorKind?.name,
    ),
  };

  scanners.forEach((label, pos) {
    final scanWith = pos.scan;
    group('$label scan', () {
      Future<List<int>> scan(String code) async {
        await scanWith(container, code);
        await _settle();
        return container
            .read(cartControllerProvider)
            .items
            .map((i) => i.productId)
            .toList();
      }

      test('finds a product registered after the first 1400 by exact barcode',
          () async {
        expect(await scan('${100000 + 1400}'), [seed.late1400]);
      });

      test('removes scanner CR/LF/Tab suffix and spaces', () async {
        expect(await scan(' ${100000 + 1400}\r\n'), [seed.late1400]);
        // Same product again merges into the one line (quantity 2).
        expect(await scan('${100000 + 1400}\t'), [seed.late1400]);
        expect(container.read(cartControllerProvider).items.single.quantity, 2);
      });

      test('converts Arabic-Indic digits typed by an Arabic keyboard layout',
          () async {
        // ١٠١٤٠٠ = 101400
        expect(await scan('١٠١٤٠٠'), [seed.late1400]);
      });

      test('leading zeros: exact barcode beats the zero-stripped twin',
          () async {
        expect(await scan('0001234567890'), [seed.leadingZeros]);
      });

      test('finds the product by an alternate barcode', () async {
        expect(await scan('ALT-1300'), [seed.alternate]);
      });

      test('finds the product by a unit (carton) barcode', () async {
        expect(await scan('CARTON-1200'), [seed.unit]);
        expect(container.read(cartControllerProvider).items.single.quantityInBase,
            12);
      });

      test('an inactive product sharing the barcode does not hide the active one',
          () async {
        expect(await scan('SHARED-ALT'), [seed.activeDup]);
      });

      test('an exact barcode wins over another product whose code is equal',
          () async {
        expect(await scan('777000'), [seed.barcodeOwner]);
      });

      test('a deleted product is not sold and reports inactive, not missing',
          () async {
        expect(await scan('GONE-1'), isEmpty);
        expect(pos.kind(container), 'inactive');
      });

      test('an unknown barcode reports notFound and adds nothing', () async {
        expect(await scan('999999999'), isEmpty);
        expect(pos.kind(container), 'notFound');
      });
    });
  });
}
