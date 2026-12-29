// مستودعُ قوائم الأسعار: محلّياً على الرئيسي بصلاحيته، وعلى الفرعي عبر HTTP
// الحقيقيّ إلى الرئيسي بلا كتابةٍ محلّيةٍ ولا صندوقٍ صادر.
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/price_lists_repository_impl.dart';
import 'package:picpos_erp/domain/models/price_list_admin.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  late AppDatabase host;
  late int juice, carton;

  final draft = (
    name: 'توصيل',
    channel: 'delivery',
    branchId: null,
    priority: 2,
    isActive: true,
    startDate: DateTime(2026, 12, 1),
    endDate: DateTime(2099, 12, 31),
  );

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    host = AppDatabase.forTesting();
    juice = await host.insertProduct(ProductsCompanion.insert(
        code: 'J', name: 'عصير', salePrice: const Value(1.0)));
    carton = await host.into(host.productUnits).insert(
        ProductUnitsCompanion.insert(
            productId: juice,
            unitName: 'كرتونة',
            quantityInBase: const Value(12),
            salePrice: const Value(11)));
  });
  tearDown(() => host.close());

  Matcher failure(String code) =>
      throwsA(isA<PriceListFailure>().having((e) => e.code, 'code', code));

  /// ينشئ قائمةً وسعرَين، يعدّل أحدَهما ويحذفه، ثم يحذف القائمة.
  Future<void> lifecycle(PriceListsRepositoryImpl repo) async {
    final id = await repo.saveList(draft);
    await repo.saveItem(listId: id, productId: juice, price: 1.2);
    await repo.saveItem(
        listId: id, productId: juice, price: 13, productUnitId: carton);
    final list = (await repo.lists()).single;
    expect((list.name, list.channel, list.priority, list.itemCount),
        ('توصيل', 'delivery', 2, 2));
    expect((list.startDate, list.endDate),
        (DateTime(2026, 12, 1), DateTime(2099, 12, 31)));

    final piece = (await repo.items(id)).first;
    await repo.saveItem(
        listId: id, productId: juice, price: 1.3, id: piece.id);
    expect([for (final i in await repo.items(id)) (i.unitName, i.price, i.currentPrice)],
        [(null, 1.3, 1.0), ('كرتونة', 13.0, 11.0)]);
    await expectLater(repo.saveItem(listId: id, productId: juice, price: 0),
        failure('invalid_price'));

    await repo.deleteItem(piece.id);
    expect((await repo.items(id)).single.unitName, 'كرتونة');
    await repo.saveList(
        (
          name: 'توصيل',
          channel: null,
          branchId: null,
          priority: 0,
          isActive: false,
          startDate: null,
          endDate: null,
        ),
        id: id);
    final stopped = (await repo.lists()).single;
    expect((stopped.channel, stopped.isActive, stopped.endDate), (null, false, null));
    await repo.deleteList(id);
    expect(await repo.lists(), isEmpty);
    await expectLater(repo.items(id), failure('price_list_not_found'));
  }

  test('على الرئيسي: الدورةُ كاملة، وبلا الصلاحية يُرفض كلُّ شيء', () async {
    await lifecycle(PriceListsRepositoryImpl(host, actorId: 1, viaHost: false));

    final roleId = await host.into(host.roles).insert(
        RolesCompanion.insert(name: 'بلا صلاحية', isSystemRole: const Value(false)));
    final other = await host.createUser(
        username: 'pl_none', password: 'pw-none-1', displayName: 'n', roleId: roleId);
    final denied = PriceListsRepositoryImpl(host, actorId: other, viaHost: false);
    await expectLater(denied.lists(), failure('permission_denied'));
    await expectLater(denied.saveList(draft), failure('permission_denied'));
  });

  group('على الفرعي', () {
    late AppDatabase branch;
    HttpServer? server;

    Future<void> serve(Handler handler) async {
      server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, 0);
      NetworkService.instance.setServerAddress('127.0.0.1', port: server!.port);
    }

    setUp(() => branch = AppDatabase.forTesting());
    tearDown(() async {
      await server?.close(force: true);
      server = null;
      await branch.close();
    });

    test('الدورةُ كاملةً على الرئيسي، ولا صفَّ على الفرعي', () async {
      final router = ApiHandler(host).buildRouter();
      await serve((r) => router.call(r.change(context: {ApiUserCtx.userIdKey: 1})));
      await lifecycle(PriceListsRepositoryImpl(branch, actorId: 1, viaHost: true));
      expect(await host.select(host.priceLists).get(), hasLength(1));
      expect(await branch.select(branch.priceLists).get(), isEmpty);
      expect(await branch.select(branch.priceListItems).get(), isEmpty);
      expect(await branch.select(branch.syncOutbox).get(), isEmpty);
    });

    test('رئيسيٌّ أقدم يُطلب ترقيته، والمنقطعُ يُقال إنه منقطع', () async {
      final repo = PriceListsRepositoryImpl(branch, actorId: 1, viaHost: true);
      await serve((_) => Response.notFound('{"error":"Not found"}',
          headers: {'content-type': 'application/json'}));
      await expectLater(repo.lists(), failure('host_too_old'));
      NetworkService.instance.setServerAddress('127.0.0.1', port: 1);
      await expectLater(repo.saveList(draft), failure('network'));
      expect(await branch.select(branch.priceLists).get(), isEmpty);
    });
  });
}
