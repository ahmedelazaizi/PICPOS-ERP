// «ب0-ب» على PostgreSQL: قاعدة كتبها كود النسخة المنشورة نفسها (3.9.1+276،
// مخطط 195) تُقلع على هذا الإصدار. هذا مسار الرئيسي القائم عند العميل: بلا
// `onUpgrade`، وكل ما بين 195 و203 من المطابقة وخطوات الإقلاع.
//
// أصل الملفات: test/fixtures/published_391/README.md. التوأم على SQLite:
// test/integration/schema_v203_from_published_build_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../helpers/v202_shape_db.dart';
import '_support/pg_fixture.dart';
import '_support/published_391.dart';
import '_support/schema_v203_upgrade.dart';

void main() {
  test('3.9.1 (195) ← 203 على PG: الأرصدة كما قاستها النسخة المنشورة، والبيع '
      '15.110، والإقلاع الثاني بلا DDL', () async {
    await restorePgTestSchema(
        utf8.decode(published391Bytes('v195_pg.sql.gz')));
    final before = published391Books('books_pg.json');
    expectRealBooks(before);

    // النسخة الإلزامية قبل الترقية لها اختبارها: pg_backup_from_program_pg_test.
    preMigrationBackupOverride = () async => 'taken';
    addTearDown(() => preMigrationBackupOverride = null);
    DiagnosticLogger.enableTestMode();
    var db = openExtraPgConnection();
    addTearDown(() => db.close());
    Future<Object?> scalar(String sql) async =>
        (await db.customSelect(sql).getSingle()).data.values.first;
    expect(await scalar('SELECT version FROM __schema'), 203);
    final healed = DiagnosticLogger.testLog
        .where((l) => l.contains('PG-PARITY-HEAL'))
        .toList();
    for (final t in kV203TablesChildFirst) {
      expect(healed.where((l) => l.contains('table=$t action=created')),
          hasLength(1),
          reason: 'مرساة: $t كان غائباً فعلاً قبل الإقلاع');
    }
    for (final e in kV203AddedColumns.entries) {
      for (final ddl in e.value) {
        expect(
            await scalar('SELECT COUNT(*) FROM information_schema.columns '
                "WHERE table_schema = 'public' AND table_name = '${e.key}' "
                "AND column_name = '${columnName(ddl)}'"),
            1,
            reason: '${e.key}.${columnName(ddl)}');
      }
    }
    // باذر PG في 3.9.1 لم يزرع «الصندوق الرئيسي»؛ الإقلاع يضيفه فارغاً، ولا
    // يتغير غيره في الخزائن.
    final central = (await db.getCentralSafe())!;
    final safes = before['safes']! as Map;
    expect((safes['${central.id}'], central.balance), (null, 0));
    safes['${central.id}'] = 0;
    await expectUpgradedAndSelling(db, await published391Seed(db), before);
    expect(await _withoutTrigger(db), isEmpty, reason: 'م1: بعد أول إقلاع');
    await db.close();


    DiagnosticLogger.enableTestMode();
    db = openExtraPgConnection();
    await db.customSelect('SELECT 1').get();
    final log = DiagnosticLogger.testLog;
    expect(log.where((l) => l.contains('PG-PARITY-HEAL')), isEmpty);
    expect(log.where((l) => l.contains('[PG-PARITY-OK] healed=0')), isNotEmpty,
        reason: log.where((l) => l.contains('PG-PARITY')).join('\n'));

    await _newMealReachesTheDevice(db, reopen: () async {
      await db.close();
      db = openExtraPgConnection();
      await db.customSelect('SELECT 1').get();
      return db;
    });
  });
}

const _synced203 = [
  'combo_groups', 'combo_items', 'product_channels', 'product_stations', //
  'table_bookings',
];

/// جداول المزامنة التي لا مشغّل ختم عليها باسمه.
Future<List<String>> _withoutTrigger(AppDatabase db) async {
  final has = {
    for (final r in await db
        .customSelect('SELECT c.relname AS t FROM pg_trigger g '
            'JOIN pg_class c ON c.oid = g.tgrelid '
            "WHERE g.tgname = c.relname || '_bump_version'")
        .get())
      r.data['t'],
  };
  return [
    for (final t in AppDatabase.syncHardenedTablesForTest)
      if (!has.contains(t)) t,
  ];
}

/// م1 ور1 على القاعدة نفسها: جهاز سحب مرة، ثم حالة الرئيسي كما تركها البرنامج
/// قبل الإصلاح (مشغّلات بعدد القائمة، منها 5 لجداول متقاعدة، ولا مشغّل لجداول
/// 203)، ثم وجبة جديدة، ثم إقلاع.
Future<void> _newMealReachesTheDevice(AppDatabase db,
    {required Future<AppDatabase> Function() reopen}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({});
  var host = db;
  final server = await shelf_io.serve(
      (shelf.Request r) => ApiHandler(host)
          .buildRouter()
          .call(r.change(context: {ApiUserCtx.userIdKey: 1})),
      '127.0.0.1',
      0);
  final device = AppDatabase.forTesting();
  addTearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await server.close(force: true);
    await device.close();
  });
  Future<void> pull() async {
    NetworkService.instance
      ..debugSetModeForTests(NetworkMode.client)
      ..setServerAddress('127.0.0.1', port: server.port);
    DeltaPullService.instance.initialize(device);
    await DeltaPullService.instance.pullMultiple(['products', 'combo_groups']);
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
  }

  Future<List<String?>> meals() async => [
        for (final g in await device.select(device.comboGroups).get()) g.globalId,
      ];

  final combo = await host.insertProduct(
      ProductsCompanion.insert(code: 'M1-MEAL', name: 'وجبة'));
  await host.into(host.comboGroups).insert(ComboGroupsCompanion.insert(
      productId: combo, name: 'قديم', globalId: const Value('m1-old')));
  await pull();
  expect(await meals(), ['m1-old']);

  for (final t in _synced203) {
    await host.customStatement('DROP TRIGGER ${t}_bump_version ON $t');
  }
  final left = await host
      .customSelect('SELECT COUNT(*) AS n FROM pg_trigger '
          "WHERE tgname LIKE '%_bump_version' AND NOT tgisinternal")
      .getSingle();
  expect(left.data['n'], 144, reason: 'مرساة: العدد وحده يبدو مكتملاً');
  await host.into(host.comboGroups).insert(ComboGroupsCompanion.insert(
      productId: combo, name: 'جديد', globalId: const Value('m1-new')));

  // ر1: مستودع بلا فرع لا فرع تأخذه فاتورته، فلا تُكتب ولا يُعاد ختمها.
  final user = (await host.select(host.users).get()).first.id;
  final branch = (await host.select(host.branches).get()).first.id;
  Future<int> invoice(String no, int? branchId) async {
    final wh = await host.into(host.warehouses).insert(
        WarehousesCompanion.insert(name: no, branchId: Value(branchId)));
    final id = await host.into(host.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: no,
            invoiceDate: DateTime.now(),
            warehouseId: wh,
            userId: user));
    await host.customStatement(
        'UPDATE sales_invoices SET branch_id = NULL WHERE id = $id');
    return id;
  }

  final homeless = await invoice('R1-NONE', null);
  final housed = await invoice('R1-BRANCH', branch);
  Future<(Object?, Object?)> row(int id) async {
    final r = (await host
            .customSelect('SELECT branch_id, row_version FROM sales_invoices '
                'WHERE id = $id')
            .getSingle())
        .data;
    return (r['branch_id'], r['row_version']);
  }

  final version = (await row(homeless)).$2;
  host = await reopen();
  expect(await _withoutTrigger(host), isEmpty);
  expect(await row(homeless), (null, version));
  expect((await row(housed)).$1, branch);

  await pull();
  expect((await meals()).toSet(), {'m1-old', 'm1-new'});
}
