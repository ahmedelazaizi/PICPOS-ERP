// ب1 (`D:\qa\schema203\design.md` §2-هـ و§3): مزامنة مخطط 203 بأسطول رئيسي/فرعي
// حقيقي على HTTP. NOT a test file: يشغّله على SQLite
// `test/integration/schema_v203_sync_test.dart` وعلى PostgreSQL
// `test/integration_pg/pg_schema_v203_sync_pg_test.dart`.
//
// أسماء الجداول والمفاتيح مكتوبة نصاً عمداً: تُقارن بالتصميم لا بثوابت المنتج.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/api/client_schema_gate.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/host_schema_feature_guard.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/sync/strategies/sales_sync_strategy.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../../helpers/fleet_harness.dart';
import '../../helpers/lan_host_harness.dart';

const _newTables = [
  'combo_groups',
  'combo_items',
  'product_channels',
  'product_stations',
  'table_bookings',
];

/// كل ما يحمل حقول 203 ويُسحب من بيانات الرئيسي الأساسية، مع آبائه.
const _pulled = [
  'categories',
  'products',
  'product_units',
  'price_lists',
  'price_list_items',
  'modifier_groups',
  'modifier_items',
  'kitchen_stations',
  'table_sections',
  'restaurant_tables',
  ..._newTables,
];

/// ما يُقارن عموداً بعمود: الجداول الجديدة وما أُضيفت إليه أعمدة.
const _compared = [
  'price_lists',
  'price_list_items',
  'modifier_items',
  ..._newTables,
];

const _upgradeAr = 'حدّث هذا الجهاز: ميزات الإصدار 203 مفعّلة على الرئيسي';

class _Host {
  /// ما يعلنه الرئيسي في `/api/health`؛ `null` = مخططه الحقيقي.
  int? announcedSchema;

  /// جداول `/api/sync/pull` التي طُلبت منه.
  final pulls = <String>[];

  shelf.Middleware get shim => (inner) => (request) async {
        final path = request.requestedUri.path;
        if (path == '/api/sync/pull') {
          pulls.add(request.requestedUri.queryParameters['table']!);
        }
        final response = await inner(request);
        if (path != '/api/health' || announcedSchema == null) return response;
        final body = jsonDecode(await response.readAsString()) as Map;
        return shelf.Response.ok(
          jsonEncode({...body, 'schemaVersion': announcedSchema}),
          headers: const {'content-type': 'application/json'},
        );
      };
}

/// صفوف [table] بقيم قابلة للمقارنة بين المحركين.
Future<List<Map<String, Object?>>> _rows(AppDatabase db, String table,
    {String where = '1 = 1'}) async {
  Object? plain(Object? v) => switch (v) {
        bool b => b ? 1 : 0,
        DateTime d => d.millisecondsSinceEpoch ~/ 1000,
        num n => n.toDouble(),
        _ => v,
      };
  final rows = await db
      .customSelect('SELECT * FROM $table WHERE $where ORDER BY id')
      .get();
  return [
    for (final r in rows)
      {for (final e in r.data.entries) e.key: plain(e.value)},
  ];
}

class _Seed {
  late int combo, juice, unit, station, table;

  Future<void> apply(AppDatabase db) async {
    Future<int> product(String code, double price) =>
        db.insertProduct(ProductsCompanion.insert(
            code: code,
            name: code,
            salePrice: Value(price),
            trackInventory: const Value(false)));
    combo = await product('V203-COMBO', 3.5);
    juice = await product('V203-JUICE', 1);
    unit = await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        productId: juice,
        unitName: 'كرتونة',
        quantityInBase: const Value(12),
        salePrice: const Value(11),
        globalId: const Value('v203-unit')));
    station = await db.into(db.kitchenStations).insert(
        KitchenStationsCompanion.insert(
            name: 'مشروبات',
            code: 'V203',
            globalId: const Value('v203-station')));
    table = await db.into(db.restaurantTables).insert(
        RestaurantTablesCompanion.insert(
            name: 'V203-T', globalId: const Value('v203-table')));

    final group = await db.into(db.comboGroups).insert(
        ComboGroupsCompanion.insert(
            productId: combo,
            name: 'المشروب',
            globalId: const Value('v203-group')));
    await db.into(db.comboItems).insert(ComboItemsCompanion.insert(
        groupId: group,
        componentProductId: juice,
        extraPrice: const Value(0.3),
        isDefault: const Value(true),
        globalId: const Value('v203-item')));
    await db.into(db.productChannels).insert(ProductChannelsCompanion.insert(
        productId: juice,
        channel: const Value('delivery'),
        isAvailable: const Value(false),
        globalId: const Value('v203-channel')));
    await db.into(db.productStations).insert(ProductStationsCompanion.insert(
        productId: juice,
        stationId: station,
        globalId: const Value('v203-pstation')));
    await db.into(db.tableBookings).insert(TableBookingsCompanion.insert(
        tableId: table,
        guestName: 'ضيف',
        phone: const Value('0790000000'),
        startsAt: DateTime(2026, 12, 30, 19),
        globalId: const Value('v203-booking')));

    final list = await addChannelList(db);
    await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
        priceListId: list,
        productId: juice,
        price: 13,
        productUnitId: Value(unit),
        globalId: const Value('v203-list-item')));
    final addon =
        await db.createModifierGroup(name: 'إضافات', type: 'addon');
    final cheese =
        await db.createModifierItem(groupId: addon, name: 'جبنة');
    await db.customStatement(
        'UPDATE modifier_items SET max_quantity = 2, linked_product_id = $juice, '
        'stock_quantity = 0.03 WHERE id = $cheese');
  }

  static Future<int> addChannelList(AppDatabase db,
          [String gid = 'v203-list']) =>
      db.into(db.priceLists).insert(PriceListsCompanion.insert(
          name: 'توصيل',
          code: gid,
          channel: const Value('delivery'),
          branchId: const Value(1),
          priority: const Value(5),
          globalId: Value(gid)));

  /// الرئيسي قبل تفعيل أي ميزة من 203.
  static Future<void> deactivate(AppDatabase db) async {
    const gone = 'SET deleted_at = 1766966400';
    await db.customStatement('UPDATE price_lists $gone');
    await db.customStatement('UPDATE combo_groups $gone');
    await db.customStatement('UPDATE modifier_items $gone');
  }
}

void schemaV203SyncCases({
  required Future<AppDatabase?> Function() mainDb,
  Object skip = false,
}) {
  late Fleet fleet;
  late _Host host;
  final seed = _Seed();
  final guard = HostSchemaFeatureGuard.instance;

  AppDatabase main() => fleet.main.db;
  AppDatabase branch() => fleet.cashier.db;

  /// بعد أن يهدأ سحب الخلفية: الرئيسي في العملية نفسها، والسحب المتزامن معه يحسب
  /// الجهاز بلا جلسة فيتخطى الجداول المحمية.
  Future<void> pull(List<String> tables) async {
    await fleet.settle();
    await fleet.deltaPull(fleet.cashier, tables);
  }

  Map<String, dynamic> sale(String gid, List<Map<String, dynamic>> lines) {
    final total = lines.fold<double>(0, (s, l) => s + (l['total'] as double));
    return {
      'invoiceNumber': 'V203-$gid',
      'globalId': gid,
      'subtotal': total,
      'total': total,
      'paid': total,
      'paymentMethod': 'cash',
      'warehouseId': 1,
      'branchId': fleet.branch1,
      'userId': fleet.userIds['cashier'],
      'createdByUsername': 'cashier',
      'items': lines,
    };
  }

  Map<String, dynamic> line(double quantity, [Map<String, dynamic>? extra]) => {
        'productId': fleet.saleProductId,
        'productGlobalId': fleet.saleProductGid,
        'quantity': quantity,
        'unitPrice': 1.0,
        'total': quantity,
        ...?extra,
      };

  /// خصم 10% على صنف البيع.
  Future<int> lineOffer() async {
    final id = await main().into(main().offers).insert(OffersCompanion.insert(
        name: 'خصم السطر',
        offerPrice: 0,
        offerType: const Value('percentage'),
        discountValue: const Value(10)));
    await main().into(main().offerItems).insert(OfferItemsCompanion.insert(
        offerId: id, productId: fleet.saleProductId, quantity: 1));
    return id;
  }

  Future<ApiResp> post(LanDevice device, String path, Object body,
          {int? schema}) =>
      device.transport('POST', path, {
        ...device.headers(),
        'x-client-schema': ?(schema == null ? null : '$schema'),
      }, jsonEncode(body));

  Future<LanDevice> signedIn() async {
    final device = await fleet.peer(fleet.cashier);
    expect((await device.login('cashier', kCashPw)).status, 200);
    return device;
  }

  setUpAll(() async {
    Fleet.bindEnvironment();
    HttpOverrides.global = null; // ربط الاختبار يمنع المقابس الحقيقية
    host = _Host();
    guard.resetForTest();
    fleet = await Fleet.startMain(mainDb: await mainDb(), outerShim: host.shim);
    await Fleet.grantPermissions(main(), 'كاشير', [
      'sales_create',
      'pos_payment_cash',
      'tables_view',
      'tables_pos_access',
    ]);
    await seed.apply(main());
    // ضريبة الرئيسي 16%؛ الأصناف معفاة كي يبقى إجمالي السطر = سعره × كميته.
    await main().customStatement('UPDATE products SET tax_exempt = 1');
    final report = await fleet.installClient(fleet.cashier, 'cashier', kCashPw);
    expect(report.ok, isTrue, reason: '$report');
    expect(await fleet.login(fleet.cashier, 'cashier', kCashPw), isNotNull);
  });

  tearDownAll(() async {
    guard.resetForTest();
    await fleet.settle();
    await fleet.dispose();
  });

  test('جداول وأعمدة 203 تصل الفرع كما هي، والسحب الثاني لا يكررها', () async {
    await pull(_pulled);
    await pull(_pulled);
    for (final table in _compared) {
      final sent = await _rows(main(), table);
      expect(sent, isNotEmpty, reason: table);
      final received = {
        for (final r in await _rows(branch(), table)) r['global_id']: r,
      };
      for (final row in sent) {
        final copy = received[row['global_id']];
        expect(copy, isNotNull, reason: '$table ${row['global_id']}');
        for (final column in row.keys) {
          if (column == 'id' || column == 'row_version') continue; // محليان
          expect(copy![column], row[column], reason: '$table.$column');
        }
      }
      if (_newTables.contains(table)) {
        expect(await _rows(branch(), table), hasLength(sent.length),
            reason: table);
      }
    }
  }, skip: skip);

  test('التعديل والحذف والإعادة على الرئيسي تصل الصف نفسه', () async {
    await pull(_pulled);
    await main().customStatement(
        'UPDATE product_channels SET is_available = ${main().isPostgres ? 'TRUE' : '1'}, '
        'last_modified_at = ${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
    await pull(['product_channels']);
    expect((await _rows(branch(), 'product_channels')).single['is_available'], 1);

    // صف أُعيد إنشاؤه بهوية جديدة للمفتاح الطبيعي نفسه.
    await main().customStatement('DELETE FROM product_channels');
    await main().into(main().productChannels).insert(
        ProductChannelsCompanion.insert(
            productId: seed.juice,
            channel: const Value('delivery'),
            isAvailable: const Value(false),
            lastModifiedAt: Value(DateTime.now()),
            globalId: const Value('v203-channel-2')));
    await pull(['product_channels']);
    final row = (await _rows(branch(), 'product_channels')).single;
    expect(row['global_id'], 'v203-channel-2');
    expect(row['is_available'], 0);

    await main().customStatement(
        "UPDATE combo_items SET deleted_at = 1766966400, last_modified_at = "
        "${DateTime.now().millisecondsSinceEpoch ~/ 1000} "
        "WHERE global_id = 'v203-item'");
    await pull(['combo_items']);
    expect((await _rows(branch(), 'combo_items')).single['deleted_at'], isNotNull);
  }, skip: skip);

  test('عميل 202 يسحب price_lists بلا أعمدة 203 وبلا خطأ', () async {
    final device = await signedIn();
    final r = await device.transport('GET', '/api/sync/pull?table=price_lists',
        {...device.headers(), 'x-client-schema': '202'}, null);
    expect(r.status, 200, reason: '$r');
    final rows = (r.json['rows'] as List).cast<Map<String, dynamic>>();
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(row.keys, isNot(contains('channel')));
      expect(row.keys, isNot(contains('branch_id')));
      expect(row.keys, isNot(contains('priority')));
      expect(row['name'], isNotNull);
    }
  }, skip: skip);

  test('جهاز سحب وهو على 202 تصله أعمدة 203 بعد ترقيته', () async {
    await pull(_pulled);
    // ما يبقى في قاعدة جهاز 202: الصف بلا الأعمدة، والعلامة بعده.
    await branch().customStatement(
        "UPDATE price_lists SET channel = NULL, branch_id = NULL, priority = 0 "
        "WHERE global_id = 'v203-list'");
    await branch().setSetting('_watermark__schema', '202');
    await branch().setSetting('_watermark__price_lists',
        '${DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60}');

    await pull(['price_lists']);

    final row =
        (await _rows(branch(), 'price_lists', where: "global_id = 'v203-list'"))
            .single;
    expect((row['channel'], row['branch_id'], row['priority']),
        ('delivery', 1.0, 5.0));
  }, skip: skip);

  test('رئيسي 202: صفر طلبات للجداول الخمسة، ثم تُسحب حين يُرقّى', () async {
    await fleet.use(fleet.cashier);
    guard.resetForTest();
    host
      ..announcedSchema = 202
      ..pulls.clear();
    await branch().customStatement('DELETE FROM product_stations');
    await branch().setSetting('_watermark__product_stations', '');

    await pull(['price_lists', ..._newTables]);

    expect(host.pulls, ['price_lists']);
    expect(await _rows(branch(), 'product_stations'), isEmpty);
    expect(guard.observedHostSchema, 202);

    host.announcedSchema = null;
    guard.observeHostJson((await (await fleet.peer(fleet.cashier))
            .get('/api/health'))
        .json);
    await pull(_newTables);
    expect(host.pulls.toSet(), {'price_lists', ..._newTables});
    expect(await _rows(branch(), 'product_stations'), hasLength(1));
  }, skip: skip);

  test('حقول سطر البيع تُدفع ثم تُسحب، والسطر واحد على الطرفين', () async {
    await fleet.use(fleet.cashier);
    const gid = 'v203-sale-1';
    final combo = await main().insertProduct(ProductsCompanion.insert(
        code: 'V203-SALE-COMBO', name: 'وجبة البيع',
        salePrice: const Value(1), trackInventory: const Value(false)));
    await main().customStatement('UPDATE products SET tax_exempt = 1 WHERE id = $combo');
    final group = await main().saveComboGroup(productId: combo, name: 'مكوّن البيع');
    final choice = await main().addComboItem(
        groupId: group, componentProductId: fleet.saleProductId);
    final config = jsonEncode({'v': 1, 'mods': [], 'combo': [{'i': choice}]});
    final comboGid = (await main().getProductById(combo))!.globalId;
    await pull(['products']);
    // المعرّفان المحفوظان ما وجده الرئيسي وراء السعر، لا ما أرسله الجهاز (7).
    final list = await main().into(main().priceLists).insert(
        PriceListsCompanion.insert(
            name: 'قناة', code: 'v203-sold', channel: const Value('delivery')));
    await main().into(main().priceListItems).insert(
        PriceListItemsCompanion.insert(
            priceListId: list, productId: fleet.saleProductId, price: 1));
    await main().into(main().priceListItems).insert(
        PriceListItemsCompanion.insert(
            priceListId: list, productId: combo, price: 1));
    final offer = await lineOffer();
    final payload = {
      ...sale(gid, [
        line(2, {
          'productId': combo,
          'productGlobalId': comboGid,
          'unitPrice': 0.0,
          'total': 0.0,
          'priceListId': 7,
          'config': config,
        }),
        line(2, {'parentLineGlobalId': '$gid:0', 'originalLineGlobalId': 'old:3'}),
        line(2, {
          'unitPrice': 0.9,
          'total': 1.8,
          'priceListId': 7,
          'offerId': offer,
        }),
      ]),
      'saleType': 'delivery',
    };
    expect(await ClientWriteInterceptor.submitSale({...payload}), isNotNull);
    // نسخة الجهاز نفسه، كما يحفظها مسار البيع.
    await branch().insertSalesInvoiceWithoutStock(
      invoice: SalesInvoicesCompanion.insert(
          invoiceNumber: 'V203-$gid',
          warehouseId: 1,
          userId: SyncInterceptor.currentUserId ?? 1,
          invoiceDate: DateTime.now(),
          subtotal: const Value(3.8),
          total: const Value(3.8),
          globalId: const Value(gid)),
      items: [
        for (var i = 0; i < 3; i++)
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: (await branch().getProductByCode(
                  i == 0 ? 'V203-SALE-COMBO' : 'FLEET-LINE'))!.id,
              quantity: 2,
              unitPrice: i == 0 ? 0 : (i == 1 ? 1 : 0.9),
              total: i == 0 ? 0 : (i == 1 ? 2 : 1.8)),
      ],
    );
    // إعادة الإرسال بمفتاح آخر.
    await ClientWriteInterceptor.submitSale({...payload});

    void check(List<Map<String, Object?>> rows, String side) {
      expect([for (final r in rows) r['global_id']], ['$gid:0', '$gid:1', '$gid:2'],
          reason: side);
      expect([for (final r in rows) r['config_json']], [config, null, null],
          reason: side);
      expect([for (final r in rows) r['price_list_id']],
          [list.toDouble(), null, list.toDouble()], reason: side);
      expect([for (final r in rows) r['offer_id']], [null, null, offer.toDouble()],
          reason: side);
      expect([for (final r in rows) r['parent_line_global_id']],
          [null, '$gid:0', null], reason: side);
      expect([for (final r in rows) r['original_line_global_id']],
          [null, 'old:3', null], reason: side);
    }

    const mine = "global_id LIKE 'v203-sale-1%'";
    check(await _rows(main(), 'sales_invoice_items', where: mine), 'الرئيسي');
    await pull(['sales_invoices', 'sales_invoice_items']);
    check(await _rows(branch(), 'sales_invoice_items', where: mine), 'الفرع');
    final local = (await _rows(branch(), 'sales_invoices',
            where: "global_id = '$gid'"))
        .single;
    expect(
        await _rows(branch(), 'sales_invoice_items',
            where: 'invoice_id = ${(local['id'] as double).toInt()}'),
        hasLength(3),
        reason: 'لا سطر مكرر');
  }, skip: skip);

  test('سطر يشير إلى أب خارج فاتورته أو بتكوين تالف يُرفض ولا يُحفظ', () async {
    final device = await signedIn();
    for (final (n, bad) in [
      {'parentLineGlobalId': 'other:0'},
      {'config': 'ليس json'},
      {'config': jsonEncode({'v': 1, 'n': 'x' * 9000})},
    ].indexed) {
      final r = await post(
          device, '/api/sales', sale('v203-bad-$n', [line(1), line(1, bad)]),
          schema: 203);
      expect(r.status, 422, reason: '$bad $r');
    }
    expect(
        await _rows(main(), 'sales_invoices',
            where: "global_id LIKE 'v203-bad-%'"),
        isEmpty);
  }, skip: skip);

  test('التكلفة محجوبة عن المرآة، وحقول 203 تصلها', () async {
    final device = await signedIn();
    const gid = 'v203-cost';
    expect(
        (await post(device, '/api/sales',
                sale(gid, [line(1, {'config': '{"v":1}'})]), schema: 203))
            .status,
        200);
    await fleet.useMain();
    final offer = await fleet.main.issue(kind: 'mirror');
    final mirror =
        LanDevice(fleet.main.overHttp(fleet.base), 'v203-mirror', name: 'MIRROR');
    expect((await mirror.pair(offer.code, kind: 'mirror')).status, 200);
    expect((await mirror.login('manager', kManagerFleetPw)).status, 200);
    Future<Map<String, dynamic>> lineSeenBy(LanDevice d) async {
      final r = await d.transport('GET', '/api/sync/pull?table=sales_invoice_items',
          {...d.headers(), 'x-client-schema': '203'}, null);
      return (r.json['rows'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((l) => l['global_id'] == '$gid:0');
    }

    final seen = await lineSeenBy(mirror);
    expect(seen.keys, isNot(contains('cost_price')));
    expect(seen['config_json'], '{"v":1}');
    expect((await lineSeenBy(device)).keys, contains('cost_price'));
  }, skip: skip);

  test('السحب الكامل: سطران للصنف نفسه، وأولوية العرض، وحقلا الطرف', () async {
    final device = await signedIn();
    final offer = await lineOffer();
    final r = await post(device, '/api/sales',
        sale('v203-full', [line(1, {'offerId': offer}), line(5)]), schema: 203);
    expect(r.status, 200, reason: '$r');
    await main().into(main().offers).insert(OffersCompanion.insert(
        name: 'عرض 203', offerPrice: 1, priority: const Value(5)));
    final party = await main().insertParty(PartiesCompanion.insert(
        name: 'طرف 203',
        email: const Value('a@b.jo'),
        customerKind: const Value('company'),
        globalId: const Value('v203-party')));
    expect(party, greaterThan(0));

    await fleet.syncTables(fleet.cashier, ['offers', 'parties']);
    final sales = await device.get('/api/sales');
    expect(sales.status, 200, reason: '$sales');
    await SalesSyncStrategy(branch()).syncFromJson(sales.json);

    final lines = await _rows(branch(), 'sales_invoice_items',
        where: "global_id LIKE 'v203-full:%'");
    expect([for (final l in lines) l['quantity']], [1.0, 5.0]);
    expect([for (final l in lines) l['offer_id']],
        [offer.toDouble(), null]);
    expect(
        (await _rows(branch(), 'offers', where: "name = 'عرض 203'"))
            .single['priority'],
        5.0);
    final copy = (await _rows(branch(), 'parties',
            where: "global_id = 'v203-party'"))
        .single;
    expect((copy['email'], copy['customer_kind']), ('a@b.jo', 'company'));
  }, skip: skip);

  // آخر الحالات: تعطّل ميزات البذرة ثم تفعّلها.
  test('426 لكتابة عميل 202 بعد التفعيل وحده، وصندوقه الصادر لا يضيع',
      () async {
    await _Seed.deactivate(main());
    final device = await signedIn();
    expect(
        (await post(device, '/api/sales', sale('v203-before', [line(1)]),
                schema: 202))
            .status,
        200);

    await _Seed.addChannelList(main(), 'v203-activating');
    for (final (gid, path) in [
      ('v203-gate', '/api/sales'),
      ('v203-gate', '/api/sales/return'),
      ('v203-gate', '/api/sales/held'),
      ('v203-gate', '/api/tables/v203-table/open'),
    ]) {
      final r = await post(device, path, sale(gid, [line(1)]), schema: 202);
      expect((r.status, r.code), (426, 'client_upgrade_required'),
          reason: '$path $r');
      expect(r.json['error'], _upgradeAr);
      expect(r.json['minClientSchema'], 203);
    }
    // نسخة سبقت الإعلان عن المخطط: بلا ترويسة.
    expect(
        (await post(device, '/api/sales', sale('v203-gate', [line(1)]))).status,
        426);
    expect(
        await _rows(main(), 'sales_invoices', where: "global_id = 'v203-gate'"),
        isEmpty);
    // القراءة لا تُمنع، وجهاز 203 يبيع.
    expect(
        (await device.transport('GET', '/api/tables/live',
                {...device.headers(), 'x-client-schema': '202'}, null))
            .status,
        200);
    expect(
        (await post(device, '/api/sales', sale('v203-current', [line(1)]),
                schema: 203))
            .status,
        200);

    // بيع مؤجل من جهاز لم يُرقَّ: ينتظر الترقية، لا يموت ولا يُحسب نجاحاً.
    await fleet.startWorker(fleet.cashier);
    await fleet.mainDown();
    await ClientWriteInterceptor.submitSale(sale('v203-queued', [line(1)]));
    ClientSchemaGate.clientSchemaVersion = 202;
    await fleet.mainUp();
    Future<SyncOutboxItem> queued() async =>
        (await branch().select(branch().syncOutbox).get())
            .singleWhere((i) => i.payload.contains('v203-queued'));
    // العامل يبدأ دورته بنفسه؛ ننتظر جواب الرئيسي عن الصف، بحد.
    for (var i = 0; i < 100 && (await queued()).lastError == null; i++) {
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final row = await queued();
    expect(row.status, 'pending', reason: '${row.lastError}');
    expect(row.lastError, contains('client_upgrade_required'));
    expect(
        await _rows(main(), 'sales_invoices',
            where: "global_id = 'v203-queued'"),
        isEmpty);

    DeltaPullService.instance.initialize(branch()); // الجهاز بعد ترقيته
    expect(await fleet.login(fleet.cashier, 'cashier', kCashPw), isNotNull);
    await fleet.drain(fleet.cashier);
    expect(
        await _rows(main(), 'sales_invoices',
            where: "global_id = 'v203-queued'"),
        hasLength(1));
  }, skip: skip);
}
