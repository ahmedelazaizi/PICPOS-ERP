// WHDEF — أيُّ مخزنٍ يُعبّأ للصنف الجديد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/default_item_warehouse_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late Warehouse main_;
  late int shop;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    main_ = (await db.getDefaultWarehouse())!;
    // Sorts before the seeded main warehouse by name: «first» is not «main».
    shop = await db.insertWarehouse(WarehousesCompanion.insert(name: 'AAA'));
  });
  tearDown(() => db.close());

  Future<int?> resolve({
    Map<String, String> settings = const {},
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db), ...overrides]);
    addTearDown(container.dispose);
    for (final e in settings.entries) {
      await container
          .read(settingsRepositoryProvider)
          .saveSetting(e.key, e.value);
    }
    return (await container.read(defaultItemWarehouseProvider)()).warehouseId;
  }

  test('nothing configured: the main warehouse', () async {
    expect(await resolve(), main_.id);
  });

  test('the store setting wins', () async {
    expect(await resolve(settings: {'pos_default_warehouse_id': '$shop'}), shop);
  });

  test('the branch setting wins over the store setting', () async {
    expect(
      await resolve(
        settings: {
          'pos_default_warehouse_id': '${main_.id}',
          'pos_default_warehouse_branch_7': '$shop',
        },
        overrides: [activeBranchIdProvider.overrideWith((ref) async => 7)],
      ),
      shop,
    );
  });

  test('a deactivated configured warehouse is ignored', () async {
    await (db.update(db.warehouses)..where((w) => w.id.equals(shop)))
        .write(const WarehousesCompanion(isActive: Value(false)));
    expect(await resolve(settings: {'pos_default_warehouse_id': '$shop'}),
        main_.id);
  });

  test('a warehouse outside the allowed list is ignored', () async {
    final only = await (db.select(db.warehouses)
          ..where((w) => w.id.equals(shop)))
        .get();
    expect(
      await resolve(
        settings: {'pos_default_warehouse_id': '${main_.id}'},
        overrides: [
          assignableWarehousesProvider(null).overrideWith((ref) async => only),
        ],
      ),
      shop,
      reason: 'the single allowed warehouse',
    );
  });

  test('no allowed warehouse: nothing is pre-filled', () async {
    expect(
      await resolve(overrides: [
        assignableWarehousesProvider(null)
            .overrideWith((ref) async => <Warehouse>[]),
      ]),
      isNull,
    );
  });
}
