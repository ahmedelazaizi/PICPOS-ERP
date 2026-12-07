// Opt-in device host, not a regression-test pass. Real PG + production TLS API.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import '../../test/http_e2e/pg_fleet.dart' show PgFleet;
import '../../test/pg_e2e/pg_world.dart' show extraPg, safePgConfig, PgWorld,
    ProductsCompanion, PartiesCompanion, InventoryBondItemsCompanion;
import 'package:picpos_permissions/picpos_permissions.dart';

void main() {
  test('phone host serves isolated QA database until stop file', () async {
    if (Platform.environment['PHONE_HOST'] != '1') {
      fail('Opt in with PHONE_HOST=1 and PG_TEST_DSN for picpos_qa_<suite>');
    }
    final config = safePgConfig();
    expect(config.database, startsWith('picpos_qa_'));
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
        ServerSetupUser(name: 'QA Advanced Cashier', username: 'advanced',
          password: 'PhoneAdv#2026', roleName: 'كاشير متقدم', scope: 'B1', forcePasswordChange: false),
        ServerSetupUser(name: 'QA Van Rep', username: 'vanrep',
          password: 'PhoneVan#2026', roleName: 'كاشير', scope: 'B1', forcePasswordChange: false),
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
    // Use only product-seeded role grants; never elevate the basic cashier.
    final grants = await db.customSelect('SELECT u.username, p.code FROM users u '
      'JOIN role_permissions rp ON rp.role_id=u.role_id '
      'JOIN permissions p ON p.id=rp.permission_id').get();
    Set<String> permissions(String user) => grants
      .where((r) => r.data['username'] == user)
      .map((r) => r.data['code'] as String).toSet();
    expect(permissions('cashier'), isNot(contains(Perm.salesReturnCreate)));
    expect(permissions('cashier'), isNot(contains(Perm.posPaymentCredit)));
    expect(permissions('manager'), contains(Perm.posPaymentCredit));
    for (final user in ['cashier', 'advanced', 'manager']) {
      expect(permissions(user), containsAll([Perm.posPaymentTransfer, Perm.posPaymentMultiple]));
    }
    const names = ['Phone QA Milk', 'أرز مصري', 'ارز مصرى', 'إسعاف أولي',
      'مَعكرونة', 'شاي أخضر', 'قهوة عربية', 'قهوه عربيه', 'حلوى', 'حلوي', 'عبوة ١٢٣'];
    final products = <int>[];
    for (var i = 0; i < 260; i++) {
      products.add(await db.insertProduct(ProductsCompanion.insert(
        code: 'PHONE-${i.toString().padLeft(3, '0')}',
        name: i < names.length ? names[i] : 'صنف اختبار ${i.toString().padLeft(3, '0')}',
        barcode: Value(i == 0 ? '6221234567890' : '622${i.toString().padLeft(10, '0')}'),
        salePrice: const Value(10), costPrice: const Value(6),
        isActive: const Value(true), trackInventory: const Value(true))));
    }
    // Round 4: carton=12 pieces product (DEFECT-076 retest).
    final cartonId = await db.insertProduct(ProductsCompanion.insert(
      code: 'PHONE-CARTON', name: 'Carton QA', barcode: const Value('6229999999991'),
      salePrice: const Value(10), costPrice: const Value(6),
      isActive: const Value(true), trackInventory: const Value(true)));
    products.add(cartonId);
    for (final unit in [('piece', 1.0), ('carton', 12.0)]) {
      await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        productId: cartonId, unitName: unit.$1,
        quantityInBase: Value(unit.$2), salePrice: Value(10 * unit.$2),
        isBaseUnit: Value(unit.$2 == 1)));
    }
    final product = products.first;
    final customer = await db.insertParty(PartiesCompanion.insert(
      name: 'عميل آجل Phone Credit', isCustomer: const Value(true), creditLimit: const Value(25)));
    final cashCustomer = await db.insertParty(PartiesCompanion.insert(
      name: 'عميل نقدي Phone Cash', isCustomer: const Value(true)));
    final supplier = await db.insertParty(PartiesCompanion.insert(
      name: 'مورد الهاتف Phone Supplier', isCustomer: const Value(false), isSupplier: const Value(true)));
    final safes = <String, int>{};
    for (final type in ['cash', 'click', 'bank']) {
      safes[type] = await db.createSafeWithLinkedAccount(
        name: 'Phone QA ${type.toUpperCase()}', safeType: type,
        branchId: setup.branchIds['B1']);
    }
    final services = PgWorld.services(db);
    try {
      await services.read(inventoryServiceProvider).createOpeningBalanceBond(
        warehouseId: wh, userId: users['admin']!, items: [
          for (final id in products)
            InventoryBondItemsCompanion.insert(bondId: 0, productId: id,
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
        'van': van, 'product': product, 'products': products, 'customer': customer,
        'cashCustomer': cashCustomer, 'supplier': supplier, 'safes': safes,
        'database': config.database,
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
