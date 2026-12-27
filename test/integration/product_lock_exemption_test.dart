// SETUP-1 (2): «استثناء من قفل التصنيف» must be stored, not only announced:
// locally, through the client outbox, and by the host route (`products_lock`).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/presentation/products/providers/products_controller.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';

void main() {
  late AppDatabase db;
  late int pid;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    pid = await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'L-1', name: 'صنف', globalId: const Value('gid-l1')));
  });

  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    await db.close();
  });

  Future<Product> row() =>
      (db.select(db.products)..where((p) => p.id.equals(pid))).getSingle();

  /// What the detail panel does: the whole product with the flag flipped.
  Future<void> toggle(ProviderContainer c) async {
    final p = (await DriftProductRepository(db).getProductById(pid))!;
    final ok = await c
        .read(productsControllerProvider.notifier)
        .updateProduct(p.copyWith(isLocked: !p.isLocked));
    expect(ok, isTrue);
  }

  ProviderContainer controller({bool client = false}) {
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      isClientModeProvider.overrideWithValue(client),
    ]);
    addTearDown(c.dispose);
    addTearDown(c.listen(productsControllerProvider, (_, _) {}).close);
    return c;
  }

  test('the toggle is stored and can be removed again', () async {
    final c = controller();

    await toggle(c);
    expect((await row()).isLocked, isTrue);

    await toggle(c);
    expect((await row()).isLocked, isFalse);
  });

  test('client mode queues the changed flag and only the changed flag',
      () async {
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    // Closed port: the server call fails at once -> the write is queued.
    NetworkService.instance.setServerAddress('127.0.0.1', port: 1);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    final c = controller(client: true);
    Future<Map<String, dynamic>> lastPayload() async => jsonDecode(
            (await db.select(db.syncOutbox).get()).last.payload)
        as Map<String, dynamic>;

    await toggle(c);
    expect((await lastPayload())['isLocked'], isTrue);
    expect((await row()).isLocked, isTrue);

    // A save that leaves the flag alone must not overwrite the host's value.
    final p = (await DriftProductRepository(db).getProductById(pid))!;
    await c
        .read(productsControllerProvider.notifier)
        .updateProduct(p.copyWith(name: 'اسم'));
    expect((await lastPayload()).containsKey('isLocked'), isFalse);
  });

  group('host route PUT /api/products', () {
    Future<int> userWith(String name, List<String> codes) async {
      final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
          name: name, isSystemRole: const Value(false)));
      for (final code in codes) {
        final p = await (db.select(db.permissions)
              ..where((x) => x.code.equals(code))
              ..limit(1))
            .getSingle();
        await db.addPermissionToRole(roleId, p.id);
      }
      return db.createUser(
          username: name,
          password: 'pw-$name-1',
          displayName: name,
          roleId: roleId);
    }

    Future<int> put(int userId, Map<String, dynamic> body) async {
      final router = ApiHandler(db).buildRouter().call;
      final r = await router(shelf.Request(
        'PUT',
        Uri.parse('http://localhost/api/products/$pid'),
        context: {ApiUserCtx.userIdKey: userId},
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
      ));
      return r.statusCode;
    }

    test('with products_lock the flag is stored; an absent key keeps it',
        () async {
      final u = await userWith(
          'lock', [PermissionCodes.productsEdit, PermissionCodes.productsLock]);

      expect(await put(u, {'isLocked': true}), 200);
      expect((await row()).isLocked, isTrue);

      expect(await put(u, {'name': 'اسم'}), 200);
      expect((await row()).isLocked, isTrue);
    });

    test('without products_lock a change is refused and nothing is written',
        () async {
      final u = await userWith('edit', [PermissionCodes.productsEdit]);

      expect(await put(u, {'isLocked': true, 'name': 'اسم'}), 403);
      expect(((await row()).isLocked, (await row()).name), (false, 'صنف'));

      // Re-sending the stored value is not a change.
      expect(await put(u, {'isLocked': false, 'name': 'اسم'}), 200);
      expect((await row()).name, 'اسم');
    });
  });
}
