// S01 / خ-1 على PostgreSQL: رئيسي يُستعاد من نسخة أخذها البرنامج نفسه، خلف
// جهازين أرسلا مبيعاتهما بنقطة البيع الحقيقية.
//
// 3 فواتير (الخطة: 20؛ كل بيع هنا يتبعه سحب كامل)، نسخة، ثم ف1 يبيع 3 × 5.800
// وف2 يبيع 2 × 11.600، ثم pg_restore.
@Tags(['needs_postgres'])
@Timeout(Duration(minutes: 20))
library;

import 'dart:io' show Directory, HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/settings_repository_impl.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';
import 'package:picpos_erp/services/maintenance/postgres_dump.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/sync/host_data_epoch.dart';
import 'package:picpos_erp/services/sync/host_epoch_follow.dart';

import '../helpers/fleet_harness.dart' show fleetDefectShim, hostIsolation;
import '../helpers/pg_lan_host_harness.dart';
import '../pg_e2e/pg_world.dart' show PgWorld, extraPg, rawPg, safePgConfig;
import '../support/container_pg_tools.dart';
import 'http_dsl.dart';
import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Directory data;
  late PgFleet f;
  setUp(() async {
    data = Directory.systemTemp.createTempSync('picpos_s01_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': data.path};
    debugPgToolRunner = containerPgTool;
    f = await PgFleet.build();
    for (final d in f.devices) {
      await IdNamespaceService.instance.ensureClientFloor(d.db);
    }
  });
  tearDown(() async {
    debugPgToolRunner = null;
    await f.dispose();
    DataDir.debugEnvironment = null;
    data.deleteSync(recursive: true);
  });

  /// زر النسخ على الرئيسي.
  Future<String> backupMain() async {
    await f.quiesce();
    await f.useMain();
    await safePgConfig().save();
    await PostgresConfig.saveMode(DatabaseMode.postgres);
    final path = await SettingsRepositoryImpl(f.serverDb).createBackup();
    expect(path, isNotNull);
    return path!;
  }

  /// خطوات دليل الاستعادة: البرنامج مغلق، ثم pg_restore، ثم فتحه.
  Future<void> restoreMain(String dump) async {
    await f.quiesce();
    await f.mainDown();
    await f.serverDb.close();
    final admin = await rawPg();
    await admin.execute('DROP SCHEMA public CASCADE');
    await admin.execute('CREATE SCHEMA public');
    await admin.close();
    final c = safePgConfig();
    final done = await containerPgTool('pg_restore', [
      '--username', c.username, //
      '--dbname', c.database,
      '--no-owner', '--exit-on-error', dump,
    ], const {});
    expect(done.exitCode, 0, reason: '${done.stderr}');
    f.serverDb = extraPg();
    await HostDataEpoch.resolveAtStart(f.serverDb); // autoStartNetworkServer
    f.main = await PgLanHost.start(
      db: f.serverDb,
      legacyToken: true,
      now: () => f.now,
      innerShim: (inner) {
        final host = hostIsolation()(fleetDefectShim(() => f.shimOn)(inner));
        return (r) async {
          f.inflight++;
          try {
            return await host(r);
          } finally {
            f.inflight--;
          }
        };
      },
    );
    await f.main.serve(port: f.port);
    f.forgetActive();
  }

  test('S01: النسخة خلف الأجهزة: لا فاتورة تضيع بعد الموافقة، بزيادة 40.600، '
      'ولا رقم صف لفاتورتين', () async {
    final a = DevicePos(f, f.cashier, 'cashier');
    final b = DevicePos(f, f.manager, 'manager');
    Future<int> priced(String code, double price) =>
        f.serverDb.insertProduct(ProductsCompanion.insert(
            code: code,
            name: code,
            salePrice: Value(price),
            costPrice: const Value(1),
            trackInventory: const Value(false)));
    final p58 = await priced('S01-A', 5.8);
    final p116 = await priced('S01-B', 11.6);
    // التبديل أثناء طلب جارٍ يحفظ للجهاز وضع الرئيسي (http_dsl.dart)، فيبيع
    // «محلياً» بلا إرسال: يُعاد وضعه قبل كل تبديل.
    Future<void> at(DevicePos pos) async {
      await f.quiesce();
      pos.d.mode = NetworkMode.client;
      await pos.on();
      await f.quiesce();
    }

    for (final pos in [a, b]) {
      await at(pos);
      await f.deltaPull(pos.d, const ['products']);
      await at(pos);
      await pos.openShift();
    }

    Future<void> sell(DevicePos pos, int product, String code, double price,
        {int times = 1}) async {
      for (var i = 0; i < times; i++) {
        await at(pos);
        final r =
            await pos.sell(items: [pos.line(product, code, code, price)]);
        expect(r.isSuccess, isTrue, reason: failureOf(r));
      }
      await f.quiesce();
    }

    await sell(a, p58, 'S01-A', 5.8, times: 3);
    expect(await f.count('sales_invoices'), 3);
    final before = await f.num1('SELECT sum(total) FROM sales_invoices');
    final dump = await backupMain();

    await sell(a, p58, 'S01-A', 5.8, times: 3);
    await sell(b, p116, 'S01-B', 11.6, times: 2);
    expect(await f.count('sales_invoices'), 8);
    final lost = {
      for (final r in await f.rows('SELECT id, global_id FROM sales_invoices'))
        r['id']: r['global_id'],
    };

    await restoreMain(dump);
    expect(await f.count('sales_invoices'), 3);

    // بيع من الرئيسي نفسه قبل عودة الأجهزة: كان يأخذ رقم فاتورة ضائعة.
    await f.useMain();
    final world = PgWorld.services(f.serverDb);
    addTearDown(world.dispose);
    final own = await SalesTransactionOrchestrator(
            f.serverDb, world.read(accountingServiceProvider))
        .completeSalesTransaction(SaleRequest(
      items: [b.line(p58, 'S01-A', 'S01-A', 5.8)],
      warehouseId: f.warehouseId,
      userId: f.userIds['manager']!,
      branchId: f.branch1,
      customerId: f.customerId,
      paymentMethod: 'credit',
      paidAmount: 0,
      taxEnabled: false,
      permissionsPreVerified: true,
    ));
    expect(own.isSuccess, isTrue, reason: own.errorMessage);

    for (final (pos, device, missing) in [
      (a, f.cashier, 3),
      (b, f.manager, 2),
    ]) {
      await at(pos);
      await f.startWorker(device);
      await f.deltaPull(device, const ['products']);
      expect(HostEpochFollow.instance.pending.value, isNotNull,
          reason: '${device.label} لم يكتشف الاستعادة');
      final stopped = await f.count('sales_invoices');
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      expect(await f.count('sales_invoices'), stopped);

      final report = await HostEpochFollow.instance.recover();
      expect((report.resent >= missing, report.toReview), (true, 0));
      await f.drain(device);
      await f.quiesce();
    }

    expect(await f.count('sales_invoices'), 9, reason: '8 وبيع الرئيسي');
    expect(await f.num1('SELECT sum(total) FROM sales_invoices') - before,
        closeTo(40.6 + 5.8, 0.0005));
    expect(
        await f.rows('SELECT global_id FROM sales_invoices '
            'GROUP BY global_id HAVING count(*) > 1'),
        isEmpty);
    for (final r in await f.rows('SELECT id, global_id FROM sales_invoices')) {
      expect(lost[r['id']], anyOf(isNull, r['global_id']),
          reason: 'رقم الصف ${r['id']} لفاتورتين');
    }
    await f.checkInvariants(ctx: 'S01');

    // الجهاز: قيد واحد لكل فاتورة، لا قيد الخط الزمني الضائع معه.
    for (final d in f.devices) {
      final twice = await d.db
          .customSelect('SELECT reference_id FROM journal_entries '
              'WHERE is_deleted = 0 '
              "AND reference_type IN ('sale', 'sales_invoice') "
              'GROUP BY reference_id HAVING COUNT(*) > 1')
          .get();
      expect(twice, isEmpty, reason: d.label);
    }
  });
}
