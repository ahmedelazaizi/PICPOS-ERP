// name_en / brand / reorder_point travel with the product end-to-end:
//   • entity copyWith (keep vs clear) and Drift row <-> entity round trip,
//   • repository write/read (updateProductFromEntity -> getProductById),
//   • client mode: ProductsController.updateProduct queues the three fields in
//     the outbox payload and writes the local row (no pull overwrite later),
//   • low-stock rule: stock <= reorder_point (> 0) is «منخفض» too.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/stock_level.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_actions.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_providers.dart';
import 'package:picpos_erp/presentation/products/providers/products_controller.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';

void main() {
  const base = ProductEntity(
    id: 1,
    code: 'X-1',
    name: 'صنف',
    salePrice: 10,
    costPrice: 5,
    currentStock: 20,
    minStock: 2,
    nameEn: 'Item',
    brand: 'Acme',
    reorderPoint: 6,
  );

  group('ProductEntity', () {
    test('copyWith keeps the three fields when not passed', () {
      final c = base.copyWith(name: 'جديد');
      expect(c.nameEn, 'Item');
      expect(c.brand, 'Acme');
      expect(c.reorderPoint, 6);
    });

    test('copyWith(null) clears them, a value replaces them', () {
      final cleared = base.copyWith(nameEn: null, brand: null, reorderPoint: null);
      expect(cleared.nameEn, isNull);
      expect(cleared.brand, isNull);
      expect(cleared.reorderPoint, isNull);
      final set = base.copyWith(nameEn: 'B', brand: 'C', reorderPoint: 1.5);
      expect((set.nameEn, set.brand, set.reorderPoint), ('B', 'C', 1.5));
    });
  });

  group('low stock rule', () {
    test('reorder point (> 0) makes stock low in addition to min stock', () {
      expect(isLowStockLevel(12, 5), isFalse);
      expect(isLowStockLevel(12, 5, reorderPoint: 15), isTrue);
      expect(isLowStockLevel(15, 5, reorderPoint: 15), isTrue, reason: '<=');
      expect(isLowStockLevel(16, 5, reorderPoint: 15), isFalse);
      expect(isLowStockLevel(4, 5), isTrue, reason: 'min-stock rule unchanged');
    });

    test('null or 0 reorder point is ignored', () {
      expect(isLowByReorderPoint(0, null), isFalse);
      expect(isLowByReorderPoint(0, 0), isFalse);
      expect(isLowByReorderPoint(1, 1), isTrue);
    });
  });

  group('database', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    Future<int> insert() => db.into(db.products).insert(
          ProductsCompanion.insert(
            code: 'P-1',
            name: 'صنف',
            nameEn: const Value('English'),
            brand: const Value('Acme'),
            reorderPoint: const Value(9),
          ),
        );

    test('Drift row -> entity -> Drift row keeps the fields', () async {
      final id = await insert();
      final row = await (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
      final e = row.toEntity();
      expect((e.nameEn, e.brand, e.reorderPoint), ('English', 'Acme', 9.0));
      final back = e.toDrift();
      expect((back.nameEn, back.brand, back.reorderPoint), ('English', 'Acme', 9.0));
    });

    test('repository: read maps the columns; write persists and clears', () async {
      final id = await insert();
      final repo = DriftProductRepository(db);
      final read = (await repo.getProductById(id))!;
      expect((read.nameEn, read.brand, read.reorderPoint), ('English', 'Acme', 9.0));

      await repo.updateProductFromEntity(
        read.copyWith(nameEn: 'Changed', brand: null, reorderPoint: 3),
      );
      final after = (await repo.getProductById(id))!;
      expect(after.nameEn, 'Changed');
      expect(after.brand, isNull, reason: 'null clears');
      expect(after.reorderPoint, 3);
      expect(after.name, 'صنف', reason: 'other columns untouched');
    });
  });

  group('client mode save path', () {
    late AppDatabase db;
    late ProviderContainer c;
    late int pid;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(db);
      // Closed port: the server call fails at once -> the write is queued.
      NetworkService.instance.setServerAddress('127.0.0.1', port: 1);
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      pid = await db.into(db.products).insert(
            ProductsCompanion.insert(
              code: 'P-1',
              name: 'صنف',
              globalId: const Value('gid-p1'),
            ),
          );
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        isClientModeProvider.overrideWithValue(true),
      ]);
      addTearDown(c.dispose);
    });

    tearDown(() async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      await db.close();
    });

    test('item-card save queues nameEn/brand/reorderPoint and writes locally', () async {
      expect(SyncInterceptor.isClientMode, isTrue);
      final p = (await c.read(itemCardDataProvider(pid).future))!.product;
      final err = await c.read(itemCardActionsProvider).saveCore(
            p,
            setExtras: true,
            nameEn: ' Wireless ',
            brand: 'Acme',
            reorderPoint: 7.5,
          );
      expect(err, isNull);

      final queued = (await db.select(db.syncOutbox).get())
          .where((r) => r.targetTable == 'products' && r.operation == 'update')
          .toList();
      expect(queued, hasLength(1));
      final payload = jsonDecode(queued.single.payload) as Map<String, dynamic>;
      expect(payload['nameEn'], 'Wireless');
      expect(payload['brand'], 'Acme');
      expect(payload['reorderPoint'], 7.5);

      final row = await (db.select(db.products)..where((t) => t.id.equals(pid))).getSingle();
      expect((row.nameEn, row.brand, row.reorderPoint), ('Wireless', 'Acme', 7.5));
    });

    test('clearing sends explicit nulls (server clears), validation blocks save', () async {
      final repo = DriftProductRepository(db);
      await repo.updateProductFromEntity(
        (await repo.getProductById(pid))!.copyWith(nameEn: 'E', brand: 'B', reorderPoint: 2),
      );
      final p = (await repo.getProductById(pid))!;
      final actions = c.read(itemCardActionsProvider);

      expect(await actions.saveCore(p, setExtras: true, brand: 'x' * 101), 'brand');
      expect(await actions.saveCore(p, setExtras: true, reorderPoint: -1), 'reorder');
      expect(await db.select(db.syncOutbox).get(), isEmpty, reason: 'nothing queued');

      expect(await actions.saveCore(p, setExtras: true), isNull);
      final payload = jsonDecode((await db.select(db.syncOutbox).get()).single.payload)
          as Map<String, dynamic>;
      expect(payload.containsKey('nameEn'), isTrue);
      expect(payload['nameEn'], isNull);
      expect(payload['brand'], isNull);
      expect(payload['reorderPoint'], isNull);
      expect((await repo.getProductById(pid))!.brand, isNull);
    });

    test('controller updateProduct with an untouched entity re-sends stored values', () async {
      final repo = DriftProductRepository(db);
      await repo.updateProductFromEntity(
        (await repo.getProductById(pid))!.copyWith(nameEn: 'Keep', reorderPoint: 4),
      );
      final hold = c.listen(productsControllerProvider, (_, _) {});
      addTearDown(hold.close);
      final ok = await c
          .read(productsControllerProvider.notifier)
          .updateProduct((await repo.getProductById(pid))!.copyWith(name: 'اسم'));
      expect(ok, isTrue);
      final payload = jsonDecode(
        (await db.select(db.syncOutbox).get()).last.payload,
      ) as Map<String, dynamic>;
      expect(payload['nameEn'], 'Keep');
      expect(payload['reorderPoint'], 4);
    });
  });
}
