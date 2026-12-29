// خ-2: نسخ قاعدة PostgreSQL من البرنامج: الزر، وما قبل ترقية المخطط؛ والاستعادة
// تعيد الأرصدة وتبدل هوية البيانات (خ-1).
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/backup_diagnostics.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/settings_repository_impl.dart';
import 'package:picpos_erp/services/maintenance/postgres_dump.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/host_data_epoch.dart';
import 'package:picpos_erp/services/sync/host_epoch_wire.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/v202_shape_db.dart';
import '../pg_e2e/pg_world.dart' show rawPg, safePgConfig;
import '../support/container_pg_tools.dart';
import '_support/pg_fixture.dart';
import '_support/schema_v203_upgrade.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory data;

  setUp(() async {
    final secure = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
      final a = call.arguments as Map;
      if (call.method == 'write') secure['${a['key']}'] = '${a['value']}';
      return call.method == 'read' ? secure['${a['key']}'] : null;
    });
    SharedPreferences.setMockInitialValues({});
    data = Directory.systemTemp.createTempSync('picpos_pg_backup_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': data.path};
    DiagnosticLogger.enableTestMode();
    BackupDiagnostics.alert.value = null;
    BackupDiagnostics.lastFailure = null;
    debugPgToolRunner = containerPgTool;
    await safePgConfig().save();
  });
  tearDown(() {
    debugPgToolRunner = null;
    DataDir.debugEnvironment = null;
    data.deleteSync(recursive: true);
  });

  List<String> dumps() {
    final d = Directory(p.join(data.path, 'backups', 'postgres'));
    return d.existsSync()
        ? ([for (final f in d.listSync()) p.basename(f.path)]..sort())
        : const [];
  }

  Future<void> restore(String dump) async {
    final admin = await rawPg();
    await admin.execute('DROP SCHEMA public CASCADE');
    await admin.execute('CREATE SCHEMA public');
    await admin.close();
    final c = safePgConfig();
    final r = await containerPgTool('pg_restore', [
      '--username', c.username, //
      '--dbname', c.database,
      '--no-owner', '--exit-on-error', dump,
    ], const {});
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  Future<int> newestInvoice(AppDatabase db) async => (await db
          .customSelect('SELECT max(id) AS m FROM sales_invoices')
          .getSingle())
      .read<int>('m');

  test('زر النسخ يكتب نسخة تُستعاد منها الأرصدة نفسها، وهوية البيانات تتبدل '
      'وأرقام الصفوف لا تُعاد', () async {
    final fx = await bootPgTestSchema();
    var db = fx.db;
    final seed = await seedBusiness(db);
    final epoch = await HostDataEpoch.current(db);
    final books = await booksInFils(db);
    expectRealBooks(books);

    final repo = SettingsRepositoryImpl(db);
    final path = await repo.createBackup();
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
    expect(await repo.getAvailableBackups(), [path]);
    expect((await repo.getBackupStats())['count'], 1);
    await expectLater(
        repo.restoreBackup(path!),
        throwsA(isA<BackupUnavailable>()
            .having((e) => e.message, 'message', contains('لم يتغير شيء'))));

    await sellPicture(db, seed);
    final lastBeforeRestore = await newestInvoice(db);
    // إقلاع بلا استعادة لا يبدل الهوية.
    await db.close();
    db = openExtraPgConnection();
    expect((await HostDataEpoch.current(db)).id, epoch.id);
    await db.close();

    await restore(path);
    db = openExtraPgConnection();
    addTearDown(() => db.close());
    expect(await booksInFils(db), books);
    final now = await HostDataEpoch.current(db);
    expect(now.id, isNot(epoch.id));
    expect(now.dataPoint, greaterThan(0));
    await sellPicture(db, seed);
    expect(await newestInvoice(db), greaterThan(lastBeforeRestore));
    // والإقلاع التالي يبقي الهوية الجديدة.
    HostDataEpoch.debugForget(db);
    expect((await HostDataEpoch.current(db)).id, now.id);
  });

  test('ن7: نسخة أخذها إصدار بلا هوية تُعرف بعد استعادتها، ولا يُعاد رقم صف '
      'أُعطي بعدها', () async {
    final fx = await bootPgTestSchema();
    var db = fx.db;
    // قاعدة جديدة بلا مستندات: لا نقطة نسخة ولا تخطٍّ.
    expect((await HostDataEpoch.current(db)).dataPoint, isNull);
    expect(await db.insertParty(PartiesCompanion.insert(name: 'أول')),
        lessThan(HostDataEpoch.idGap));

    final seed = await seedBusiness(db);
    // كما يتركها إصدار لا يكتب الهوية.
    await db.customStatement(
        "DELETE FROM settings WHERE \"key\" = '$kHostDataEpochSettingKey'");
    HostDataEpoch.debugForget(db);
    final path = await SettingsRepositoryImpl(db).createBackup();
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);

    // أول إقلاع بعد الترقية، ثم يوم عمل ضاع.
    final upgraded = await HostDataEpoch.current(db);
    await sellPicture(db, seed);
    final lost = await newestInvoice(db);
    await db.close();

    await restore(path!);
    db = openExtraPgConnection();
    addTearDown(() => db.close());
    final now = await HostDataEpoch.current(db);
    expect(now.id, isNot(upgraded.id));
    expect(now.dataPoint, greaterThan(0));
    await sellPicture(db, seed);
    expect(await newestInvoice(db), greaterThan(lost));
    // ولا تخطٍّ ثانٍ في إقلاع عادي.
    final last = await newestInvoice(db);
    HostDataEpoch.debugForget(db);
    expect((await HostDataEpoch.current(db)).id, now.id);
    await sellPicture(db, seed);
    expect(await newestInvoice(db), last + 1);
  });

  test('FIXH-3: استعادة النسخة نفسها (ولها هوية) مرتين لا تعيد رقم صف أُعطي '
      'بينهما', () async {
    final fx = await bootPgTestSchema();
    var db = fx.db;
    final seed = await seedBusiness(db);
    final epoch = await HostDataEpoch.current(db);
    final path = await SettingsRepositoryImpl(db).createBackup();
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
    await db.close();

    await restore(path!);
    db = openExtraPgConnection();
    final first = await HostDataEpoch.current(db);
    expect(first.id, isNot(epoch.id));
    await sellPicture(db, seed);
    final used = await newestInvoice(db);
    await db.close();

    await restore(path);
    db = openExtraPgConnection();
    addTearDown(() => db.close());
    final second = await HostDataEpoch.current(db);
    expect(second.id, isNot(first.id));
    await sellPicture(db, seed);
    final again = await newestInvoice(db);
    // ignore: avoid_print
    print('FIXH twice: after first restore id=$used, after second id=$again');
    expect(again, greaterThan(used));
  });

  test('أدوات PostgreSQL المثبتة على هذا الجهاز تنسخ وتفحص', () async {
    if (postgresBinFolders().isEmpty) {
      markTestSkipped('لا تثبيت لـPostgreSQL على هذا الجهاز');
      return;
    }
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    await fx.db.customSelect('SELECT 1').get();
    debugPgToolRunner = null;
    final path = await SettingsRepositoryImpl(fx.db).createBackup();
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
    expect(File(path!).lengthSync(), greaterThan(100000));
    expect(dumps(), [p.basename(path)]);
  });

  test('ترقية المخطط: النسخة أولاً، وفشلها لا يغير شيئاً ولا يختم الإصدار',
      () async {
    final fx = await bootPgTestSchema();
    await fx.db.customSelect('SELECT 1').get();
    await stripToV202(fx.db);
    await fx.tearDown();
    Future<List<Object?>> shape() async {
      final c = await rawPg();
      try {
        final v = await c.execute('SELECT version FROM __schema');
        final t = await c.execute('SELECT count(*) FROM '
            "information_schema.tables WHERE table_schema = 'public'");
        return [v.single.single, t.single.single];
      } finally {
        await c.close();
      }
    }

    final before = await shape();
    expect(before.first, 202);

    debugPgToolRunner =
        (_, _, _) async => ProcessResult(0, 1, '', 'No space left on device');
    var db = openExtraPgConnection();
    await expectLater(
        db.customSelect('SELECT 1').get(),
        throwsA(isA<PreMigrationBackupFailedException>().having((e) => '$e',
            'text', allOf(contains('v202'), contains('No space left')))));
    // ن2: ومن المسار الذي يسلكه الإقلاع، بالسبب نفسه.
    await expectLater(
        NetworkService.instance.reconcileWithDb(db),
        throwsA(isA<PreMigrationBackupFailedException>()
            .having((e) => '$e', 'text', contains('No space left'))));
    await db.close();
    expect(await shape(), before);

    debugPgToolRunner = containerPgTool;
    db = openExtraPgConnection();
    await db.customSelect('SELECT 1').get();
    await db.close();
    expect((await shape()).first, 203);
    expect(dumps().single, contains('_backup_premigration_'));

    // ما في النسخة هو 202 قبل أول تغيير.
    await restore(p.join(data.path, 'backups', 'postgres', dumps().single));
    expect(await shape(), before);
  });
}
