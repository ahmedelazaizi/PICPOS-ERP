// «سند إخراج» من واجهة السند: `InventoryBondsNotifier.saveIssueBond` ينقص رصيد
// المستودع فعلاً (على قاعدةٍ في الذاكرة)، ويُرفض الإخراجُ الزائد بلا أثر، ويمرّر
// موقعَ رأس «سند إدخال» إلى `createAddingBond`.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/screens/inventory/providers/inventory_bonds_controller.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int wh;
  late int productId;
  late ProductEntity product;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    wh = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'V-1',
        name: 'Voucher item',
        costPrice: const Value(0),
        trackInventory: const Value(true),
      ),
    );
    product = ProductEntity(
      id: productId,
      code: 'V-1',
      name: 'Voucher item',
      salePrice: 20,
      costPrice: 10,
      currentStock: 0,
      minStock: 0,
    );
    // رصيدٌ ابتدائيّ 10 بسند إدخال عبر المتحكّم نفسه.
    final ok = await container
        .read(inventoryBondsControllerProvider.notifier)
        .saveBond(
          bondType: 'in',
          warehouseId: wh,
          notes: 'seed',
          items: [_item(product, 10, cost: 10)],
          date: DateTime.now(),
        );
    expect(ok, isTrue);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<double> stock() async =>
      (await (db.select(db.inventoryBalances)..where(
                (b) => b.productId.equals(productId) & b.warehouseId.equals(wh),
              ))
              .getSingleOrNull())
          ?.quantity ??
      0;

  test('سند إخراج: الرصيد ينقص بالكمية، والسند من نوع out', () async {
    expect(await stock(), 10);
    final ok = await container
        .read(inventoryBondsControllerProvider.notifier)
        .saveIssueBond(
          warehouseId: wh,
          notes: 'تالف',
          items: [_item(product, 4)],
          date: DateTime.now(),
        );
    expect(ok, isTrue);
    expect(await stock(), 6);
    final out = await (db.select(
      db.inventoryBonds,
    )..where((b) => b.type.equals('out'))).getSingle();
    expect(out.warehouseId, wh);
    expect(container.read(inventoryBondsControllerProvider).error, isNull);
  });

  test(
    'إخراجٌ أكبر من الرصيد يُرفض: false ورسالة خطأ والرصيد كما هو',
    () async {
      final ok = await container
          .read(inventoryBondsControllerProvider.notifier)
          .saveIssueBond(
            warehouseId: wh,
            notes: '',
            items: [_item(product, 11)],
            date: DateTime.now(),
          );
      expect(ok, isFalse);
      expect(container.read(inventoryBondsControllerProvider).error, isNotNull);
      expect(await stock(), 10);
      expect(
        await (db.select(
          db.inventoryBonds,
        )..where((b) => b.type.equals('out'))).get(),
        isEmpty,
      );
    },
  );

  test('إخراجٌ من موقعٍ: يُخزَّن fromLocationId على السند', () async {
    final loc = await db.saveWarehouseLocation(
      warehouseId: wh,
      binCode: 'A-01',
    );
    final ok = await container
        .read(inventoryBondsControllerProvider.notifier)
        .saveIssueBond(
          warehouseId: wh,
          notes: 'x',
          items: [_item(product, 2)],
          date: DateTime.now(),
          locationId: loc,
        );
    expect(ok, isTrue);
    final out = await (db.select(
      db.inventoryBonds,
    )..where((b) => b.type.equals('out'))).getSingle();
    expect(out.fromLocationId, loc);
    expect(await stock(), 8);
  });

  test('سند إدخال بموقع الرأس: toLocationId على السند والرصيد يزيد', () async {
    final loc = await db.saveWarehouseLocation(
      warehouseId: wh,
      binCode: 'B-02',
    );
    final ok = await container
        .read(inventoryBondsControllerProvider.notifier)
        .saveBond(
          bondType: 'in',
          warehouseId: wh,
          notes: 'in',
          items: [_item(product, 5, cost: 10)],
          date: DateTime.now(),
          locationId: loc,
        );
    expect(ok, isTrue);
    expect(await stock(), 15);
    final bonds = await (db.select(
      db.inventoryBonds,
    )..where((b) => b.toLocationId.equals(loc))).get();
    expect(bonds, hasLength(1));
  });
}

BondItemModel _item(ProductEntity p, double qty, {double cost = 10}) =>
    BondItemModel(
      product: p,
      categoryName: '-',
      supplierName: '-',
      quantity: qty,
      costPrice: cost,
      salePrice: 20,
    );
