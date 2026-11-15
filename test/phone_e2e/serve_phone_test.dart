// Opt-in device host, not a regression-test pass. Real PG + production TLS API.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import '../http_e2e/pg_fleet.dart' show PgFleet;
import '../pg_e2e/pg_world.dart' show extraPg, safePgConfig, PgWorld,
    ProductsCompanion, PartiesCompanion, InventoryBondItemsCompanion;

void main() {
  test('phone host serves isolated QA database until stop file', () async {
    if (Platform.environment['PHONE_HOST'] != '1') {
      fail('Opt in with PHONE_HOST=1 and PG_TEST_DSN for picpos_qa_phone');
    }
    final config = safePgConfig();
    expect(config.database, 'picpos_qa_phone');
    final dir = Directory(Platform.environment['PICPOS_DATA_DIR'] ?? '');
    expect(dir.absolute.path.startsWith(r'D:\qa\phone-tmp\'), isTrue);
    dir.createSync(recursive: true);
    PgFleet.bindEnvironment();
    HttpOverrides.global = null;
    DiagnosticLogger.enableTestMode();
    final db = extraPg();
    addTearDown(db.close);
    // Never reset an existing schema: use a freshly created suite database.
    expect(await db.getSettingValue('phone_qa_seeded'), isNull,
        reason: 'Existing phone QA data must not be silently overwritten');
    final setup = await ServerSetupWriter().apply(db, ServerSetupInput(
      companyName: 'Phone QA Only', currency: 'JOD', businessProfile: 'retail',
      businessType: 'retail', vatEnabled: false, vatRate: 0,
      fiscalYear: DateTime.now().year, branchName: 'Phone QA Branch',
      branchCode: 'B1', warehouseName: 'Phone QA Warehouse', branches: const [],
      adminPassword: 'PhoneAdmin#2026', developerPassword: 'PhoneDev#2026xx',
      offlineDays: 7,
      users: const [
        ServerSetupUser(name: 'QA Cashier', username: 'cashier',
          password: 'PhoneCash#2026', roleName: 'كاشير', scope: 'B1', forcePasswordChange: false),
        ServerSetupUser(name: 'QA Manager', username: 'manager',
          password: 'PhoneMgr#2026', roleName: 'مدير فرع', scope: 'B1', forcePasswordChange: false),
        ServerSetupUser(name: 'QA Warehouse', username: 'warehouse',
          password: 'PhoneWh#2026xx', roleName: 'مدير مخزون', scope: 'B1', forcePasswordChange: false),
      ],
    ));
    final users = {for (final u in await db.select(db.users).get()) u.username: u.id};
    final wh = (await db.getDefaultWarehouse())!.id;
    final wh2 = await db.createWarehouseForBranch(name: 'Phone QA Destination',
        branchId: setup.branchIds['B1']!);
    final van = await db.createWarehouseForBranch(name: 'Phone QA Van',
        branchId: setup.branchIds['B1']!);
    final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'PHONE-A', name: 'Phone QA Milk', barcode: const Value('6221234567890'),
      salePrice: const Value(10), costPrice: const Value(6), trackInventory: const Value(true)));
    final customer = await db.insertParty(PartiesCompanion.insert(
      name: 'Phone QA Customer', isCustomer: const Value(true), creditLimit: const Value(10000)));
    final services = PgWorld.services(db);
    try {
      await services.read(inventoryServiceProvider).createOpeningBalanceBond(
        warehouseId: wh, userId: users['admin']!, items: [
          InventoryBondItemsCompanion.insert(bondId: 0, productId: product,
            quantity: 100, unitCost: const Value(6)),
        ]);
    } finally {
      services.dispose();
    }
    await db.setUserWarehouseAccess(users['warehouse']!, [wh, wh2, van]);
    await db.setSetting('phone_qa_seeded', DateTime.now().toIso8601String());
    final network = NetworkService.instance;
    network.debugSetModeForTests(NetworkMode.server);
    expect(await network.startServer(db, port: 18443), isTrue);
    addTearDown(network.stopServer);
    final out = File('${dir.path}/host.json');
    Future<void> offers() async {
      final codes = <String, String>{};
      final kindFile = File('${dir.path}/kind');
      final kindNow = kindFile.existsSync() ? kindFile.readAsStringSync().trim()
          : (Platform.environment['PHONE_KIND'] ?? 'warehouse');
      for (final kind in [kindNow]) {
        final offer = await network.issueLanPairingCode(actorUserId: users['admin'],
            deviceKind: kind, branchId: setup.branchIds['B1']);
        expect(offer, isNotNull);
        codes[kind] = offer!.code;
      }
      out.writeAsStringSync(jsonEncode({
        'url': 'https://127.0.0.1:18443', 'fingerprint': network.serverCertFingerprint,
        'codes': codes, 'users': users, 'warehouse': wh, 'destination': wh2,
        'van': van, 'product': product, 'customer': customer,
      }));
      // ignore: avoid_print
      print('PHONE_READY ${out.path}');
    }
    await offers();
    final stop = File('${dir.path}/stop');
    final issue = File('${dir.path}/issue');
    final deadline = DateTime.now().add(const Duration(minutes: 95));
    while (!stop.existsSync() && DateTime.now().isBefore(deadline)) {
      if (issue.existsSync()) {
        issue.deleteSync();
        await offers();
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }, timeout: Timeout.none,
      skip: Platform.environment['PHONE_HOST'] != '1' ? 'PHONE_HOST!=1' : false);
}
