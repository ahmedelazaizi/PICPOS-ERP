// Channel price lists on the host (design 203: 1-و, 4-أ, §5), through the real
// router: the price a sale is held to, and managing the lists themselves.
// Same cases on SQLite (a new database each) and PostgreSQL (one schema for all:
// every case has its own users and item, and starts without lists or offers).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

typedef _Reply = ({int status, Map<String, dynamic> body});

void definePriceListCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late Handler router;
  late int cashier, editor, manager;
  late int juice, carton, warehouseId, branchId;
  var seq = 0; // never reset: the PostgreSQL cases share one database

  Future<int> userWith(String name, List<String> codes) async {
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: name, isSystemRole: const Value(false)));
    for (final code in codes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    return db.createUser(
        username: name, password: 'pw-$name-1', displayName: name, roleId: roleId);
  }

  setUp(() async {
    db = await open();
    final run = ++seq;
    for (final table in const [
      'price_list_items',
      'price_lists',
      'offer_items',
      'offers',
      'modifier_items',
      'modifier_groups',
      'field_audit_logs',
    ]) {
      await db.customStatement('DELETE FROM $table');
    }
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    await db.setSetting('pos_default_tax_rate', '0');
    cashier =
        await userWith('pl_cashier_$run', const [PermissionCodes.salesCreate]);
    editor = await userWith('pl_editor_$run',
        const [PermissionCodes.salesCreate, PermissionCodes.posPriceEdit]);
    manager = await userWith(
        'pl_manager_$run', const [PermissionCodes.priceListsManage]);
    final warehouse = (await db.getDefaultWarehouse())!;
    warehouseId = warehouse.id;
    branchId = (await db.select(db.branches).get()).first.id;
    juice = await db.insertProduct(ProductsCompanion.insert(
      code: 'JUICE-$run',
      name: 'عصير',
      salePrice: const Value(1.0),
      wholesalePrice: const Value(0.9),
      costPrice: const Value(0.4),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: juice,
        warehouseId: warehouseId,
        quantity: 1000,
        type: 'purchase',
        unitCost: 0.4);
    carton = await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
          productId: juice,
          unitName: 'كرتونة',
          quantityInBase: const Value(12),
          salePrice: const Value(11),
        ));
    router = ApiHandler(db).buildRouter().call;
  });

  tearDown(() => close());

  Future<_Reply> call(String method, String path, int actor,
      [Map<String, dynamic>? body, Map<String, String> headers = const {}]) async {
    final r = await router(Request(method, Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {
          'content-type': 'application/json',
          'x-client-schema': '203', // else 426: a channel list activates 203
          ...headers,
        },
        context: {ApiUserCtx.userIdKey: actor}));
    final text = await r.readAsString();
    return (
      status: r.statusCode,
      body: text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>
    );
  }

  Future<int> seedList({
    String? channel = 'delivery',
    int? branch,
    int priority = 0,
    DateTime? start,
  }) =>
      db.into(db.priceLists).insert(PriceListsCompanion.insert(
            name: 'قائمة $channel',
            code: 'L${++seq}',
            channel: Value(channel),
            branchId: Value(branch),
            priority: Value(priority),
            startDate: Value(start),
          ));

  Future<int> seedPrice(int list, double price,
          {int? unitId, double minQuantity = 1}) =>
      db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
            priceListId: list,
            productId: juice,
            price: price,
            productUnitId: Value(unitId),
            minQuantity: Value(minQuantity),
          ));

  Future<int> seedOffer(double percent, {int priority = 0}) async {
    final id = await db.into(db.offers).insert(OffersCompanion.insert(
          name: 'خصم $percent',
          offerPrice: 0,
          offerType: const Value('percentage'),
          discountValue: Value(percent),
          priority: Value(priority),
        ));
    await db.into(db.offerItems).insert(OfferItemsCompanion.insert(
        offerId: id, productId: juice, quantity: 1));
    return id;
  }

  Future<_Reply> sell(
    int actor,
    double price, {
    String saleType = 'delivery',
    double taxRate = 0,
    double tax = 0,
    Map<String, dynamic> line = const {},
    Map<String, dynamic> sale = const {},
    Map<String, String> headers = const {},
  }) {
    final n = ++seq;
    return call(
        'POST',
        '/api/sales',
        actor,
        {
          'invoiceNumber': 'PL-$n',
          'globalId': 'pl-sale-$n',
          'subtotal': price,
          'discount': 0,
          'tax': tax,
          'total': price + tax,
          'paid': price + tax,
          'paymentMethod': 'cash',
          'saleType': saleType,
          'warehouseId': warehouseId,
          'branchId': branchId,
          'userId': actor,
          'items': [
            {
              'productId': juice,
              'quantity': 1.0,
              'unitPrice': price,
              'discount': 0,
              'total': price + tax,
              'taxRate': taxRate,
              'taxAmount': tax,
              ...line,
            },
          ],
          ...sale,
        },
        headers);
  }

  Future<List<SalesInvoiceItem>> sold() => (db.select(db.salesInvoiceItems)
        ..where((l) => l.productId.equals(juice))
        ..orderBy([(l) => OrderingTerm.asc(l.id)]))
      .get();

  Matcher refusedPrice() => isA<_Reply>()
      .having((r) => r.status, 'status', 403)
      .having((r) => [for (final v in r.body['violations'] as List) v['kind']],
          'kinds', ['priceNotCatalog']);

  Matcher ok() => isA<_Reply>().having((r) => r.status, 'status', 200);

  group('ب2 — the host holds a sale to the channel list', () {
    test('1.000 on a 1.200 channel: refused, unless the seller may edit prices',
        () async {
      await seedPrice(await seedList(), 1.2);

      expect(await sell(cashier, 1.0), refusedPrice());
      expect(await sell(cashier, 0.9), refusedPrice(), reason: 'wholesale level');
      expect(await sold(), isEmpty);

      expect(await sell(cashier, 1.2), ok());
      expect(await sell(editor, 1.0), ok());
      final saved = await sold();
      expect([for (final l in saved) l.unitPrice], [1.2, 1.0]);
      expect(saved.last.priceListId, isNull, reason: 'a manual price has no list');
    });

    test('a channel without a list keeps today\'s prices', () async {
      await seedPrice(await seedList(), 1.2);
      expect(await sell(cashier, 1.0, saleType: 'default'), ok());
      expect(await sell(cashier, 0.9, saleType: 'internal'), ok());
      expect(await sell(cashier, 1.0, saleType: 'talabat'), ok());
    });

    test('a carton is held to its own list price, never to 12 × the piece',
        () async {
      final list = await seedList();
      await seedPrice(list, 1.2);
      const line = {'unitName': 'كرتونة', 'quantityInBase': 12.0};

      expect(await sell(cashier, 11.0, line: line), ok(),
          reason: 'not in the list: its product_units price');
      await seedPrice(list, 13.0, unitId: carton);
      expect(await sell(cashier, 11.0, line: line), refusedPrice());
      expect(await sell(cashier, 11.0, line: {'quantityInBase': 12.0}),
          refusedPrice(),
          reason: 'leaving the unit name out changes nothing');
      expect(await sell(cashier, 13.0, line: line), ok());
    });

    test('one offer on the list price: 1.080 or 1.020, never both (0.918)',
        () async {
      await seedPrice(await seedList(), 1.2);
      final ten = await seedOffer(10);
      final fifteen = await seedOffer(15, priority: 5);

      expect(await sell(cashier, 1.08), refusedPrice(), reason: 'no offer named');
      expect(await sell(cashier, 1.08, line: {'offerId': ten}), ok());
      expect(await sell(cashier, 1.02, line: {'offerId': fifteen}), ok());
      expect(await sell(cashier, 0.918, line: {'offerId': fifteen}), refusedPrice());
      expect(await sell(cashier, 0.9, line: {'offerId': ten}), refusedPrice(),
          reason: '10% off retail is not 10% off the list');
    });

    test('a list below the catalog is sold without a price permission', () async {
      await seedPrice(await seedList(channel: 'talabat'), 0.7);
      expect(await sell(cashier, 0.7), isNot(ok()));
      expect(await sell(cashier, 0.7, saleType: 'talabat'), ok());
    });

    test('named add-ons are priced from the host\'s rows', () async {
      await seedPrice(await seedList(), 1.2);
      final group = await db.createModifierGroup(name: 'إضافات');
      await db.createModifierItem(groupId: group, name: 'جبنة', extraPrice: 0.5);
      final gid = (await db
              .customSelect('SELECT global_id FROM modifier_items')
              .getSingle())
          .data['global_id'];
      Map<String, dynamic> config(double claimed) => {
            'config': jsonEncode({
              'v': 1,
              'mods': [
                {'i': gid, 'n': 'جبنة', 'q': 1, 'p': claimed}
              ]
            })
          };
      expect(await sell(cashier, 1.7, line: config(0.5)), ok());
      expect(await sell(cashier, 1.9, line: config(0.7)), refusedPrice(),
          reason: 'the price the device claims for the add-on is not used');
      expect(await sell(cashier, 1.2, line: config(0)), refusedPrice());
    });

    test('a sale made offline before the list started keeps its price', () async {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await seedPrice(
          await seedList(start: DateTime.now().subtract(const Duration(hours: 2))),
          1.2);
      expect(
          await sell(cashier, 1.0,
              sale: {'invoiceDate': yesterday.toIso8601String()},
              headers: {'x-idempotency-key': 'pl-offline-1'}),
          ok());
      expect(await sell(cashier, 1.0), refusedPrice());
    });

    test('the list and the offer saved are the ones the host finds, not the ones '
        'the device sent', () async {
      final list = await seedList();
      await seedPrice(list, 1.2);
      final ten = await seedOffer(10);
      const lie = {'priceListId': 999, 'offerId': 998};
      expect(await sell(cashier, 1.2, line: lie), ok());
      expect(await sell(cashier, 1.08, line: {...lie, 'offerId': ten}), ok());
      expect(await sell(editor, 1.0, line: {'priceListId': list, 'offerId': ten}),
          ok());
      expect(await sell(cashier, 1.0, saleType: 'default', line: lie), ok());
      expect([for (final l in await sold()) (l.priceListId, l.offerId)],
          [(list, null), (list, ten), (null, null), (null, null)]);
    });

    test('a line that names the channel it was priced on is held to that one',
        () async {
      final list = await seedList();
      await seedPrice(list, 1.2);
      expect(await sell(cashier, 1.0, line: {'priceChannel': 'pos'}), ok());
      expect(await sell(cashier, 0.5, line: {'priceChannel': 'pos'}),
          isNot(ok()));
      await seedPrice(await seedList(channel: 'talabat'), 0.7);
      expect(
          await sell(cashier, 0.7,
              saleType: 'default', line: {'priceChannel': 'talabat'}),
          ok());
      expect(await sell(cashier, 0.7, saleType: 'default'), isNot(ok()));
    });

    test('dine-in 5.000 sold at the delivery price 4.000 is kept and left for '
        'review', () async {
      await seedPrice(await seedList(channel: 'pos'), 5);
      await seedPrice(await seedList(), 4);
      Future<int> reviews() async => (await (db.select(db.syncConflictLog)
                ..where((c) => c.resolution.equals('pending_review')))
              .get())
          .length;
      final before = await reviews();
      expect(await sell(cashier, 5, saleType: 'default'), ok());
      expect(await reviews(), before, reason: 'its own channel');
      expect(
          await sell(cashier, 4,
              saleType: 'default', line: {'priceChannel': 'delivery'}),
          ok());
      expect(await reviews(), before + 1);
    });

    test('an unknown channel name is the invoice\'s channel: not the card '
        'prices, wholesale 0.900 among them', () async {
      await seedPrice(await seedList(channel: 'pos'), 5);
      expect(
          await sell(cashier, 0.9,
              saleType: 'default', line: {'priceChannel': 'no-such-channel'}),
          refusedPrice());
    });

    test('a price raised over the network is remembered: the sale made before '
        'it is kept and reviewed, one made after it is refused', () async {
      final buyer = await userWith(
          'pl_items_${++seq}', const [PermissionCodes.productsEdit]);
      expect(
          (await call('PUT', '/api/products/$juice', buyer,
                  {'salePrice': 1.3, 'wholesalePrice': 1.25}))
              .status,
          200);
      final before = {
        'invoiceDate':
            DateTime.now().subtract(const Duration(hours: 1)).toIso8601String()
      };
      Map<String, String> queued() => {'x-idempotency-key': 'pl-late-${++seq}'};

      expect(await sell(cashier, 1.0, saleType: 'default'), isNot(ok()));
      expect(
          await sell(cashier, 0.8,
              saleType: 'default', sale: before, headers: queued()),
          isNot(ok()),
          reason: 'never its price');
      final kept = await sell(cashier, 1.0,
          saleType: 'default', sale: before, headers: queued());
      expect(kept, ok());
      final review = await (db.select(db.syncConflictLog)
            ..where((r) => r.recordId.equals('${kept.body['serverId']}')))
          .getSingle();
      expect((review.conflictTable, review.resolution),
          ('sales_invoices', 'pending_review'));
      expect((await sold()).map((l) => l.unitPrice), [1.0]);
    });

    test('1.200 with 16% on top: 1.392 in cash, 1.200 sales, 0.192 tax',
        () async {
      await db.setSetting('pos_default_tax_rate', '0.16');
      await seedPrice(await seedList(), 1.2);
      final r = await sell(cashier, 1.2, taxRate: 16, tax: 0.192);
      expect(r, ok(), reason: '${r.body}');
      final lines = await db.customSelect(
        'SELECT a.code, l.debit, l.credit FROM journal_entry_lines l '
        'JOIN accounts a ON a.id = l.account_id '
        'JOIN journal_entries e ON e.id = l.entry_id '
        "WHERE e.reference_type = 'sale' AND e.reference_id = ?",
        variables: [Variable.withInt(r.body['serverId'] as int)],
      ).get();
      final amounts = [
        for (final l in lines)
          ((l.data['debit'] as num) - (l.data['credit'] as num))
              .toStringAsFixed(3)
      ];
      expect(amounts, containsAll(['1.392', '-1.200', '-0.192']),
          reason: '${[for (final l in lines) l.data]}');
    });
  });

  group('ب3 — managing the lists', () {
    Future<int> createList([Map<String, dynamic> extra = const {}]) async {
      final r = await call('POST', '/api/price-lists', manager,
          {'name': 'توصيل', 'channel': 'delivery', ...extra});
      expect(r.status, 200, reason: '${r.body}');
      return r.body['id'] as int;
    }

    Future<_Reply> setPrice(int list, double price,
            [Map<String, dynamic> extra = const {}]) =>
        call('POST', '/api/price-list-items', manager,
            {'priceListId': list, 'productId': juice, 'price': price, ...extra});

    Future<List<PriceListItemData>> live(int list) => (db.select(db.priceListItems)
          ..where((i) => i.priceListId.equals(list) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.price)]))
        .get();

    test('without price_lists_manage every write is 403 and changes nothing',
        () async {
      final list = await seedList();
      final item = await seedPrice(list, 1.2);
      for (final (method, path) in [
        ('GET', '/api/price-lists'),
        ('GET', '/api/price-lists/$list/items'),
        ('POST', '/api/price-lists'),
        ('PUT', '/api/price-lists/$list'),
        ('DELETE', '/api/price-lists/$list'),
        ('POST', '/api/price-list-items'),
        ('DELETE', '/api/price-list-items/$item'),
      ]) {
        final r = await call(method, path, editor, method == 'GET' ? null : {
          'name': 'x', 'priceListId': list, 'productId': juice, 'price': 9.0});
        expect(r.status, 403, reason: '$method $path');
      }
      expect((await db.select(db.priceLists).get()).single.name, 'قائمة delivery');
      expect((await live(list)).single.price, 1.2);
    });

    test('1.200 → 1.300: one audit row with both values, the same row kept',
        () async {
      final list = await createList();
      await setPrice(list, 1.2);
      final before = (await live(list)).single;
      expect((await setPrice(list, 1.3)).status, 200);
      expect((await setPrice(list, 1.3)).status, 200, reason: 'no change, no row');

      final after = (await live(list)).single;
      expect((after.id, after.globalId, after.price),
          (before.id, before.globalId, 1.3));
      final audit = await (db.select(db.fieldAuditLogs)
            ..where((a) =>
                a.entityType.equals('price_list_item') &
                a.fieldKey.equals('price') &
                a.oldValue.isNotNull()))
          .get();
      expect(audit, hasLength(1));
      expect((audit.single.oldValue, audit.single.newValue, audit.single.changedBy),
          ('1.200', '1.300', manager));
    });

    test('changing the piece price keeps the carton and the quantity tier',
        () async {
      final list = await createList();
      await setPrice(list, 1.2);
      await setPrice(list, 13.0, {'productUnitId': carton});
      await setPrice(list, 1.1, {'minQuantity': 10});
      expect((await setPrice(list, 1.3)).status, 200);
      expect(
          [for (final i in await live(list)) (i.price, i.productUnitId, i.minQuantity)],
          [(1.1, null, 10.0), (1.3, null, 1.0), (13.0, carton, 1.0)]);
    });

    test('an item is edited by id, and may not take another tier\'s place',
        () async {
      final list = await createList();
      await setPrice(list, 1.2);
      final id = (await setPrice(list, 1.1, {'minQuantity': 10})).body['id'];
      expect((await setPrice(list, 1.05, {'id': id, 'minQuantity': 20})).status, 200);
      final clash = await setPrice(list, 1.0, {'id': id, 'minQuantity': 1});
      expect((clash.status, clash.body['code']), (409, 'price_tier_exists'));
      expect([for (final i in await live(list)) (i.price, i.minQuantity)],
          [(1.05, 20.0), (1.2, 1.0)]);
    });

    test('deleting gives the price back to the next step, and keeps the rows',
        () async {
      final list = await createList();
      final item = (await setPrice(list, 1.2)).body['id'];
      expect(await sell(cashier, 1.0), refusedPrice());

      expect((await call('DELETE', '/api/price-list-items/$item', manager)).status, 200);
      expect(await sell(cashier, 1.0), ok());

      await setPrice(list, 1.2);
      expect(await sell(cashier, 1.0), refusedPrice());
      expect((await call('DELETE', '/api/price-lists/$list', manager)).status, 200);
      expect(await sell(cashier, 1.0), ok());
      expect(await live(list), isEmpty);
      expect((await db.select(db.priceLists).get()).single.deletedAt, isNotNull,
          reason: 'a soft delete is what a client can pull');
      expect((await call('DELETE', '/api/price-lists/$list', manager)).status, 404);
      expect((await call('GET', '/api/price-lists', manager)).body['lists'], isEmpty);
    });

    test('a list is moved between channels and branches, and can be widened again',
        () async {
      final list = await createList(
          {'branchId': branchId, 'priority': 3, 'endDate': '2099-12-31'});
      final put = await call('PUT', '/api/price-lists/$list', manager,
          {'channel': 'talabat', 'branchId': null, 'endDate': null, 'isActive': false});
      expect(put.status, 200, reason: '${put.body}');
      final row = (await db.select(db.priceLists).get()).single;
      expect((row.name, row.channel, row.branchId, row.priority, row.endDate, row.isActive),
          ('توصيل', 'talabat', null, 3, null, false));
      final audited = await (db.select(db.fieldAuditLogs)
            ..where((a) =>
                a.entityType.equals('price_list') &
                a.fieldKey.equals('created').not()))
          .get();
      expect({for (final a in audited) a.fieldKey},
          {'channel', 'branch_id', 'end_date', 'is_active'});
    });

    test('what cannot be sold at is refused with its reason', () async {
      final list = await createList();
      final other = await db.insertProduct(
          ProductsCompanion.insert(code: 'OTHER-${++seq}', name: 'آخر'));
      Future<void> refused(Future<_Reply> reply, int status, String code) async {
        final r = await reply;
        expect((r.status, r.body['code']), (status, code), reason: '${r.body}');
      }

      await refused(setPrice(list, 0), 422, 'invalid_price');
      await refused(setPrice(list, 0.0004), 422, 'invalid_price');
      await refused(setPrice(list, 1, {'minQuantity': 0}), 422, 'invalid_min_quantity');
      await refused(setPrice(list + 99, 1), 404, 'price_list_not_found');
      await refused(setPrice(list, 1, {'productId': 999999}), 404, 'product_not_found');
      await refused(
          setPrice(list, 1, {'productId': other, 'productUnitId': carton}),
          422, 'invalid_unit');
      await refused(call('POST', '/api/price-lists', manager, {'name': ' '}),
          422, 'name_required');
      await refused(
          call('PUT', '/api/price-lists/$list', manager, {'branchId': 9999}),
          422, 'invalid_branch');
      await refused(
          call('PUT', '/api/price-lists/$list', manager,
              {'startDate': '2027-02-01', 'endDate': '2027-01-01'}),
          422, 'invalid_period');
      expect(await live(list), isEmpty);
    });

    test('reading: each list with its count, each price beside today\'s price',
        () async {
      final list = await createList();
      await setPrice(list, 1.2);
      await setPrice(list, 13.0, {'productUnitId': carton});
      final lists = (await call('GET', '/api/price-lists', manager)).body['lists'] as List;
      expect((lists.single['name'], lists.single['channel'], lists.single['itemCount']),
          ('توصيل', 'delivery', 2));
      final items = (await call('GET', '/api/price-lists/$list/items', manager))
          .body['items'] as List;
      expect([
        for (final i in items)
          (i['productName'], i['unitName'], i['price'], i['currentPrice'])
      ], [
        ('عصير', null, 1.2, 1.0),
        ('عصير', 'كرتونة', 13.0, 11.0)
      ]);
    });
  });
}
