// TABLES FLEET: the in-process main (SQLite or PostgreSQL), two branch devices
// installed by the production flow, and a fake phone paired as `pos`, plus
// on-demand loss of a request or of its reply. NOT a test file.
//
// Built ON test/helpers/fleet_harness.dart: `tables.fleet` is the ordinary
// [Fleet], so `use`, `login`, `deltaPull`, `mainDown` / `mainUp` all apply.
//
// Usage:
//   setUpAll(bindTableFleetEnvironment);
//   final t = await TableFleet.start(engine: FleetEngine.sqlite);
//   addTearDown(t.dispose);
//   t.faults.dropResponse('POST', '/api/sales',
//       deviceId: t.branchA.device.id);
//   ...
//   expect(await t.invariantViolations(), isEmpty);
//
// PostgreSQL needs PG_TEST_DSN=postgres://..@127.0.0.1:55432/picpos_qa_<suite>
// (its `public` schema is dropped by every [TableFleet.start]).
//
// Devices share process globals: call `fleet.use(device)` before running that
// device's production code. [FleetActor.send] is plain HTTP and needs no `use`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/repositories/kitchen_repository_impl.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../helpers/fleet_harness.dart';
import '../helpers/lan_host_harness.dart';
import '../helpers/pg_lan_host_harness.dart';
import '../pg_e2e/pg_world.dart' show extraPg, rawPg;

enum FleetEngine { sqlite, postgres }

/// Why the PostgreSQL half is skipped, or `false` when it can run.
Object get pgFleetSkip => (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
    ? 'PG_TEST_DSN not set'
    : false;

void bindTableFleetEnvironment() {
  Fleet.bindEnvironment();
  HttpOverrides.global = null; // the test binding blocks real sockets
}

enum FleetFault {
  /// The request never reaches the router: nothing happens on the main.
  dropRequest,

  /// The router runs (and commits); the reply is lost.
  dropResponse,
}

/// One request as it arrived at the main.
class RecordedRequest {
  RecordedRequest(this.method, this.path, this.headers, this.body);
  final String method;
  final String path;
  final Map<String, String> headers;
  final String body;

  /// Status the router answered; `null` when the request was dropped.
  int? status;
  FleetFault? fault;
  String? get deviceId => headers['x-device-id'];
  Map<String, dynamic> get json => jsonDecode(body) as Map<String, dynamic>;
}

class _Rule {
  _Rule(this.fault, this.method, this.path, this.deviceId, this.times);
  final FleetFault fault;
  final String method;
  final Pattern path;
  final String? deviceId;
  int times;

  bool matches(RecordedRequest r) =>
      times > 0 &&
      r.method == method &&
      (deviceId == null || r.deviceId == deviceId) &&
      (path is String ? r.path == path : path.allMatches(r.path).isNotEmpty);
}

class FaultInjector {
  final List<RecordedRequest> log = [];
  final List<_Rule> _rules = [];

  /// How long a request travels before the main sees it. A device's live channel
  /// starts six pulls within a few ms; on a wire without delay the main is
  /// already serving the first, and this process is then a server, so the device
  /// takes itself for signed out and skips the rest.
  Duration latency = Duration.zero;

  /// Armed faults that have not fired yet (assert 0 after the action).
  int get armed => _rules.fold(0, (n, r) => n + r.times);

  /// [path] is the full path (`/api/sales`) or a RegExp over it.
  void dropRequest(String method, Pattern path,
          {String? deviceId, int times = 1}) =>
      _rules.add(
          _Rule(FleetFault.dropRequest, method, path, deviceId, times));

  void dropResponse(String method, Pattern path,
          {String? deviceId, int times = 1}) =>
      _rules.add(
          _Rule(FleetFault.dropResponse, method, path, deviceId, times));

  List<RecordedRequest> requests(String method, String path) =>
      [for (final r in log) if (r.method == method && r.path == path) r];

  shelf.Middleware get middleware => (inner) => (request) async {
        final bytes = await request.read().expand((chunk) => chunk).toList();
        final record = RecordedRequest(
          request.method,
          request.requestedUri.path,
          request.headers,
          utf8.decode(bytes, allowMalformed: true),
        );
        log.add(record);
        if (latency > Duration.zero) await Future<void>.delayed(latency);
        final rule = _rules.where((r) => r.matches(record)).firstOrNull;
        if (rule != null) {
          rule.times--;
          record.fault = rule.fault;
        }
        if (rule?.fault == FleetFault.dropRequest) _sever(request);
        final response = await inner(request.change(body: bytes));
        record.status = response.statusCode;
        if (rule?.fault == FleetFault.dropResponse) _sever(request);
        return response;
      };

  /// Closes the connection without a status line, as a cut network does.
  Never _sever(shelf.Request request) {
    if (!request.canHijack) throw const SocketException('dropped by fleet');
    request.hijack((channel) => channel.sink.close());
  }
}

/// A device seen from the wire: device token + session over a real socket.
class FleetActor {
  FleetActor(this.device, this.base, this.username);
  final LanDevice device;
  final String base;
  final String username;

  /// Throws [http.ClientException] / [SocketException] / [TimeoutException]
  /// when the request or its reply is lost.
  Future<ApiResp> send(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
    Map<String, String> headers = const {},
  }) async {
    final request = http.Request(method, Uri.parse('$base$path'))
      ..headers.addAll({
        ...device.headers(),
        'X-Idempotency-Key': ?idempotencyKey,
        ...headers,
      });
    if (body != null) request.body = jsonEncode(body);
    final client = http.Client();
    try {
      final response = await http.Response.fromStream(
              await client.send(request))
          .timeout(const Duration(seconds: 30));
      return ApiResp(response.statusCode, response.body);
    } finally {
      client.close();
    }
  }

  Future<ApiResp> health() => send('GET', '/api/health');
}

/// The restaurant seeded on the main BEFORE the devices are installed. Every
/// row carries an explicit `global_id` (nothing in the product stamps one yet).
class RestaurantSeed {
  static const sectionGid = 'fleet-section-1';
  static const stations = ['fleet-grill', 'fleet-bar'];
  static const prices = [10.0, 15.0, 2.0, 3.0];

  /// `T1..T6`, ids in the same order.
  final List<int> tableIds = [];
  final List<String> tableGids = [];

  /// Two products per category; categories map to the two kitchen [stations].
  /// All are tax exempt (the main's VAT is 16%), so a total is just prices.
  final List<int> productIds = [];
  final List<String> productGids = [];

  static Future<RestaurantSeed> apply(AppDatabase db) async {
    final seed = RestaurantSeed();
    final section = await db.into(db.tableSections).insert(
        TableSectionsCompanion.insert(
            name: 'الصالة', globalId: const Value(sectionGid)));
    for (var i = 1; i <= 6; i++) {
      final gid = 'fleet-table-$i';
      seed.tableGids.add(gid);
      seed.tableIds.add(await db.into(db.restaurantTables).insert(
          RestaurantTablesCompanion.insert(
              name: 'T$i', sectionId: Value(section), globalId: Value(gid))));
    }
    final kitchen = KitchenRepositoryImpl(db);
    for (var c = 0; c < stations.length; c++) {
      final category = await db.into(db.categories).insert(
          CategoriesCompanion.insert(
              name: 'Fleet category $c',
              globalId: Value('fleet-category-$c')));
      final station =
          await kitchen.createStation(name: stations[c], code: stations[c]);
      await kitchen.setCategoryStationMapping(category, station);
      for (var p = 0; p < 2; p++) {
        final index = c * 2 + p;
        final gid = 'fleet-product-$index';
        seed.productGids.add(gid);
        seed.productIds.add(await db.insertProduct(ProductsCompanion.insert(
            code: 'FLEET-DISH-$index',
            name: 'Fleet dish $index',
            categoryId: Value(category),
            salePrice: Value(prices[index]),
            trackInventory: const Value(false),
            globalId: Value(gid))));
        await db.customStatement('UPDATE products SET tax_exempt = 1 '
            'WHERE id = ${seed.productIds.last}');
      }
    }
    return seed;
  }
}

/// Codes the two branch users and the phone user hold on the main.
const kFleetTablePermissions = <String>[
  PermissionCodes.tablesView,
  PermissionCodes.tablesManage,
  PermissionCodes.tablesPosAccess,
  PermissionCodes.tablesAddItems,
  PermissionCodes.tablesCheckout,
  PermissionCodes.tablesTransfer,
  PermissionCodes.tablesCancel,
  PermissionCodes.tablesPrintBill,
  PermissionCodes.tablesDiscount,
  PermissionCodes.tablesMerge,
  PermissionCodes.tablesSplitBill,
  PermissionCodes.kitchenView,
  PermissionCodes.kitchenManage,
];

class TableFleet {
  TableFleet._(this.fleet, this.faults, this.seed);

  final Fleet fleet;
  final FaultInjector faults;
  final RestaurantSeed seed;

  /// ف1 (user `cashier`, device `fleet.cashier`).
  late final FleetActor branchA;

  /// ف2 (user `accountant`, device `fleet.accountant`).
  late final FleetActor branchB;

  /// هـ: paired as `pos` on branch B1, signed in as `cashier`.
  late final FleetActor phone;

  AppDatabase get host => fleet.main.db;

  static Future<TableFleet> start({
    FleetEngine engine = FleetEngine.sqlite,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final faults = FaultInjector();
    final fleet = await Fleet.startMain(
      mainDb: engine == FleetEngine.postgres ? await _freshPgSchema() : null,
      outerShim: faults.middleware,
    );
    try {
      for (final role in ['كاشير', 'محاسب']) {
        await Fleet.grantPermissions(fleet.main.db, role, [
          ...kFleetTablePermissions,
          'pos_access',
          'pos_payment_credit',
          // Both branch users can finish a collection, by any tender: without
          // these the second one never wins a race, whoever is first.
          'sales_create',
          'pos_payment_cash',
          'pos_payment_card',
          'pos_payment_transfer',
        ]);
      }
      final seed = await RestaurantSeed.apply(fleet.main.db);
      final tables = TableFleet._(fleet, faults, seed);
      tables.branchA =
          await tables._installBranch(fleet.cashier, 'cashier', kCashPw);
      tables.branchB =
          await tables._installBranch(fleet.accountant, 'accountant', kAcctPw);
      tables.phone = await tables._pairPhone('cashier', kCashPw);
      return tables;
    } catch (_) {
      await fleet.dispose();
      rethrow;
    }
  }

  static Future<AppDatabase> _freshPgSchema() async {
    final admin = await rawPg();
    try {
      await admin.execute('DROP SCHEMA public CASCADE');
      await admin.execute('CREATE SCHEMA public');
    } finally {
      await admin.close();
    }
    final db = extraPg(); // closed by the host
    await db.customSelect('SELECT 1').get();
    expect(db.isPostgres, isTrue);
    return db;
  }

  Future<FleetActor> _installBranch(
      FleetDevice device, String user, String password) async {
    final report = await fleet.installClient(device, user, password);
    expect(report.ok, isTrue, reason: '$report');
    // Installation does not bring the floor; the delta pull does.
    await fleet
        .deltaPull(device, const ['table_sections', 'restaurant_tables']);
    final peer = await fleet.peer(device);
    final session = await peer.login(user, password);
    expect(session.status, 200, reason: '$session');
    await fleet.settle(); // the sign-in's background pull
    return FleetActor(peer, fleet.base, user);
  }

  Future<FleetActor> _pairPhone(String user, String password) async {
    final phone = LanDevice(fleet.main.overHttp(fleet.base), 'fleet-phone-1',
        name: 'PHONE');
    final offer =
        await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    final paired =
        await phone.pair(offer.code, kind: 'pos', branchId: fleet.branch1);
    expect(paired.status, 200, reason: '$paired');
    final session = await phone.login(user, password);
    expect(session.status, 200, reason: '$session');
    return FleetActor(phone, fleet.base, user);
  }

  Future<void> dispose() async {
    await fleet.settle();
    await fleet.dispose();
  }

  /// The main's process dies and starts again on the same address: a new
  /// connection and a new router over the same PostgreSQL database. Whatever was
  /// only in the old process is gone; the devices keep their tokens.
  Future<void> restartMain() async {
    final dead = fleet.main;
    expect(dead.db.isPostgres, isTrue, reason: 'SQLite here lives in memory');
    await dead.stopServing();
    try {
      await dead.db.close().timeout(const Duration(seconds: 5));
    } catch (_) {} // its connection may already be cut
    final db = extraPg(); // closed by the host
    await db.customSelect('SELECT 1').get();
    fleet.main = await PgLanHost.start(
      db: db,
      legacyToken: true,
      now: () => fleet.now,
      innerShim: (inner) =>
          hostIsolation()(fleetDefectShim(() => fleet.shimOn)(inner)),
      outerShim: faults.middleware,
    );
    await fleet.main.serve(port: fleet.port);
  }

  /// §5 invariants on the main; empty when all hold. An equal / by-amount split
  /// is ONE invoice with several payments, so (1) compares links and sums, not
  /// counts. (Invariant 4, branch writes, is [branchTableRows].)
  Future<List<String>> invariantViolations({bool allowPending = false}) async {
    int units(num v) => (v * 1000).round();
    final broken = <String>[];
    final invoices = {
      for (final i in await host.select(host.salesInvoices).get()) i.id: i,
    };
    final payments = await host.select(host.tableOrderPayments).get();
    final settled = payments.where((p) => p.status == 'settled').toList();
    for (final i in invoices.values.where((i) => i.saleType == 'table')) {
      final sum = settled
          .where((p) => p.invoiceId == i.id)
          .fold<int>(0, (s, p) => s + units(p.amount));
      if (sum != units(i.total)) {
        broken.add('table invoice ${i.invoiceNumber} total ${i.total} '
            'has settled payments ${sum / 1000}');
      }
    }
    for (final p in settled) {
      if (invoices[p.invoiceId]?.saleType != 'table') {
        broken.add('settled payment ${p.id} without a table invoice');
      }
    }
    if (!allowPending && payments.any((p) => p.status == 'pending')) {
      broken.add('pending payment left behind');
    }
    final live = <int>{};
    final session = TableSessionService(host);
    for (final o in await host.select(host.tableOrders).get()) {
      if (o.status == 'open' || o.status == 'bill_requested') {
        if (!live.add(o.tableId)) broken.add('table ${o.tableId}: two orders');
      }
      final total = (await session.totalsFor(o.id)).total;
      if (o.status != 'cancelled' && units(o.paidAmount) > units(total)) {
        broken.add('order ${o.id} paid ${o.paidAmount} over total $total');
      }
    }
    return broken;
  }

  /// `table -> id:row_version` of the six tables (and the outbox size) on [db]:
  /// compare before / after to prove a branch wrote nothing itself.
  static Future<Map<String, List<String>>> branchTableRows(
      AppDatabase db) async {
    final out = <String, List<String>>{};
    for (final table in const [
      'restaurant_tables',
      'table_orders',
      'table_order_items',
      'table_order_payments',
      'work_orders',
      'work_order_items',
    ]) {
      final rows = await db
          .customSelect('SELECT id, row_version FROM $table ORDER BY id')
          .get();
      out[table] = [
        for (final r in rows) '${r.data['id']}:${r.data['row_version']}',
      ];
    }
    final outbox =
        await db
            .customSelect('SELECT COUNT(*) AS n FROM sync_outbox '
                "WHERE status <> 'synced'")
            .get();
    out['sync_outbox'] = ['${outbox.single.data['n']}'];
    return out;
  }
}
