// DEL-1 from the screen's side: the items controller on the main (single and
// bulk) and on a client device over a real host router, and how a delete made on
// the main reaches the other devices.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/presentation/products/providers/products_controller.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/strategies/product_sync_strategy.dart';
import 'package:picpos_erp/services/sync_service.dart';
import 'package:picpos_erp/services/tls_trust.dart';
import 'package:picpos_erp/services/websocket_sync_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

import '_support/product_deletion_cases.dart';

class _SignedOut extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late AppDatabase db;
  late DeletionWorld w;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    w = await DeletionWorld.create(db);
  });
  tearDown(() => db.close());

  /// The items screen's controller over [on], with its first page loaded.
  Future<ProductsController> screen(AppDatabase on) async {
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(on),
      authProvider.overrideWith(_SignedOut.new),
    ]);
    addTearDown(c.dispose);
    addTearDown(c.listen(productsControllerProvider, (_, _) {}).close);
    final notifier = c.read(productsControllerProvider.notifier);
    for (var i = 0; i < 200 && notifier.state.isLoading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return notifier;
  }

  Set<int> shown(ProductsController c) => {for (final p in c.state.items) p.id};

  group('main', () {
    test('a refused delete keeps the item and shows the reason', () async {
      final id = await w.product();
      await w.quotation('Q-UI', id);
      final c = await screen(db);

      expect(await c.deleteProduct(id), isFalse);
      expect(c.state.error, contains('عرض سعر رقم Q-UI'));
      expect(c.state.isLoading, isFalse);
      expect(shown(c), contains(id));
    });

    test('bulk: the blocked item does not stop the rest; both are counted',
        () async {
      final blockedFirst = await w.product();
      final free1 = await w.product();
      final blockedLast = await w.product();
      final free2 = await w.product();
      await w.quotation('Q-B1', blockedFirst);
      await w.movement(blockedLast, 'opening_stock');
      final c = await screen(db);
      for (final id in [blockedFirst, free1, free2, blockedLast]) {
        c.toggleSelection(id);
      }

      final result = await c.bulkDeleteSelected();

      expect(result.deleted, {free1, free2});
      expect({for (final f in result.failures) f.id: f.reason}, {
        blockedFirst: contains('عرض سعر رقم Q-B1'),
        blockedLast: contains('رصيد افتتاحي'),
      });
      expect(result.failures.first.name, (await w.row(blockedFirst)).name);
      expect(c.state.selectedIds, isEmpty);
      expect(shown(c), containsAll([blockedFirst, blockedLast]));
      expect(shown(c).intersection({free1, free2}), isEmpty);
    });

    test('after a delete the next page skips no item', () async {
      final ids = [for (var i = 0; i < 25; i++) await w.product()];
      final c = await screen(db);
      final first = shown(c).first;
      expect(await c.deleteProduct(first), isTrue);
      while (c.state.hasMore) {
        await c.loadNextPage();
      }
      expect(shown(c), containsAll(ids.toSet()..remove(first)));
      expect(shown(c), isNot(contains(first)));
    });
  });

  group('client device', () {
    late AppDatabase device;
    late DeletionWorld dw;
    late HttpServer server;
    late int id;

    setUp(() async {
      device = AppDatabase.forTesting();
      dw = await DeletionWorld.create(device);
      id = await w.product();
      // The same item, under the main's id.
      await device.into(device.products).insert(await w.row(id));
      final router = ApiHandler(db).buildRouter();
      server = await shelf_io.serve(
          (shelf.Request r) =>
              router.call(r.change(context: {ApiUserCtx.userIdKey: 1})),
          InternetAddress.loopbackIPv4,
          0);
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(device);
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      NetworkService.instance
          .setServerAddress('http://127.0.0.1:${server.port}');
    });
    tearDown(() async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      TlsTrust.resetSharedClientForTest();
      await server.close(force: true);
      await device.close();
    });

    test('the main refuses: its reason is shown, nothing changes here',
        () async {
      await w.quotation('Q-MAIN', id);
      final c = await screen(device);

      expect(await c.deleteProduct(id), isFalse);

      expect(c.state.error, contains('عرض سعر رقم Q-MAIN'));
      expect(c.state.error, isNot(contains('{')));
      expect((await dw.row(id)).deletedAt, isNull);
      expect((await w.row(id)).deletedAt, isNull);
    });

    test('the main agrees: gone on both', () async {
      final c = await screen(device);

      expect(await c.deleteProduct(id), isTrue, reason: '${c.state.error}');

      expect((await w.row(id)).deletedAt, isNotNull);
      final here = await dw.row(id);
      expect((here.isActive, here.deletedAt == null), (false, false));
    });

    test('unreachable: kept, nothing queued', () async {
      await server.close(force: true);
      final c = await screen(device);

      expect(await c.deleteProduct(id), isFalse);

      expect(c.state.error, contains('لم يؤكّد الجهاز الرئيسي'));
      expect((await dw.row(id)).deletedAt, isNull);
      expect(await device.select(device.syncOutbox).get(), isEmpty);
    });

    test('bulk: the main judges each item; one refusal does not stop the rest',
        () async {
      final free = await w.product();
      await device.into(device.products).insert(await w.row(free));
      await w.quotation('Q-BULK', id);
      final c = await screen(device);
      c
        ..toggleSelection(id)
        ..toggleSelection(free);

      final result = await c.bulkDeleteSelected();

      expect(result.deleted, {free});
      expect(result.failures.single.id, id);
      expect(result.failures.single.reason, contains('Q-BULK'));
      expect((await dw.row(free)).deletedAt, isNotNull);
      expect((await dw.row(id)).deletedAt, isNull);
    });

    test("this device's own document blocks before the main is asked",
        () async {
      await dw.quotation('Q-HERE', id);
      final c = await screen(device);

      expect(await c.deleteProduct(id), isFalse);

      expect(c.state.error, contains('Q-HERE'));
      expect((await w.row(id)).deletedAt, isNull);
    });
  });

  group('a delete on the main reaches another device', () {
    late AppDatabase device;
    late DeletionWorld dw;

    setUp(() async {
      device = AppDatabase.forTesting();
      dw = await DeletionWorld.create(device);
    });
    tearDown(() => device.close());

    Future<Map<String, dynamic>> wire(int id) async => Map.of((await db
            .customSelect('SELECT * FROM products WHERE id = ?',
                variables: [Variable.withInt(id)])
            .getSingle())
        .data);

    Future<void> expectGone(int id) async {
      final row = await dw.row(id);
      expect((row.isActive, row.deletedAt == null), (false, false),
          reason: 'sales and pickers filter on is_active alone');
      expect((await device.getAllProducts(limit: 5000)).map((p) => p.id),
          isNot(contains(id)));
      expect((await device.getProductById(id))!.isActive, isFalse,
          reason: 'the cached row is dropped too');
    }

    test('through the delta pull; a new item then reuses its code', () async {
      final pull = DeltaPullService.instance..initialize(device);
      final id = await w.product(code: 'WIRE', barcode: 'WIRE-BC');
      await pull.upsertRowForTest('products', await wire(id));
      expect((await device.getProductById(id))!.isActive, isTrue);

      await db.deleteProduct(id);
      await pull.upsertRowForTest('products', await wire(id));
      await expectGone(id);

      final again = await w.product(code: 'WIRE', barcode: 'WIRE-BC');
      await pull.upsertRowForTest('products', await wire(again));
      expect((await device.getProductByCode('WIRE'))!.id, again);
      expect((await dw.row(id)).deletedAt, isNotNull);

      // The old row arrives once more: the new item is not touched.
      await pull.upsertRowForTest('products', await wire(id));
      expect((await dw.row(again)).deletedAt, isNull);
    });

    test('through the live «record deleted» event', () async {
      final id = await w.product();
      await device.into(device.products).insert(await w.row(id));
      await device.getProductById(id);
      SyncService(serverUrl: 'http://fake-server', localDb: device);

      await WebSocketSyncClient.instance
          .handleRecordDeletedForTest('products', id);

      await expectGone(id);
    });

    test('through the full sync of a new device', () async {
      final id = await w.product(code: 'FULL');
      await db.deleteProduct(id);
      final again = await w.product(code: 'FULL');
      final response = await ApiHandler(db).buildRouter().call(shelf.Request(
          'GET', Uri.parse('http://localhost/api/products'),
          context: {ApiUserCtx.userIdKey: 1}));
      final json = jsonDecode(await response.readAsString());

      for (var round = 0; round < 2; round++) {
        await ProductSyncStrategy(device)
            .syncFromJson(json as Map<String, dynamic>);
        final listed = (await DriftProductRepository(device)
                .getProducts(limit: 5000))
            .map((p) => p.id);
        expect(listed, contains(again), reason: 'round $round');
        expect(listed, isNot(contains(id)), reason: 'round $round');
      }
    });
  });
}
