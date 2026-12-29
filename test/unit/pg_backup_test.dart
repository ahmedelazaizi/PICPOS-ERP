// خ-2: نسخ PostgreSQL من البرنامج بلا خادم: الأسماء والتدوير واليومي والرسائل.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/backup_diagnostics.dart';
import 'package:picpos_erp/data/database/backup_retention.dart';
import 'package:picpos_erp/data/database/backup_second_copy.dart';
import 'package:picpos_erp/data/database/database.dart' show AppDatabase;
import 'package:picpos_erp/data/database/pg_backup.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/repositories/settings_repository_impl.dart';
import 'package:picpos_erp/services/maintenance/postgres_dump.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory data;
  late List<String> ran;
  ProcessResult? Function(String tool, List<String> args)? answer;

  Directory folder() => Directory(p.join(data.path, 'backups', 'postgres'));
  List<String> names() => folder().existsSync()
      ? ([for (final f in folder().listSync()) p.basename(f.path)]..sort())
      : [];
  String at(DateTime t) =>
      t.toIso8601String().split('.').first.replaceAll(':', '-');
  void put(String name) => File(p.join(folder().path, name))
    ..createSync(recursive: true)
    ..writeAsStringSync('dump');

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (_) async => null);
    SharedPreferences.setMockInitialValues({});
    data = Directory.systemTemp.createTempSync('picpos_pgb_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': data.path};
    DiagnosticLogger.enableTestMode();
    BackupDiagnostics.alert.value = null;
    BackupDiagnostics.lastFailure = null;
    await const PostgresConfig(database: 'shop').save();
    await PostgresConfig.saveMode(DatabaseMode.postgres);
    ran = [];
    answer = null;
    debugPgToolRunner = (tool, args, env) async {
      ran.add(tool);
      final custom = answer?.call(tool, args);
      if (custom != null) return custom;
      if (tool == 'pg_dump') {
        File(args[args.indexOf('--file') + 1]).writeAsStringSync('dump');
        return ProcessResult(0, 0, '', '');
      }
      return ProcessResult(0, 0, '1; 0 1 TABLE DATA public t', '');
    };
  });
  tearDown(() {
    debugPgToolRunner = null;
    DataDir.debugEnvironment = null;
    data.deleteSync(recursive: true);
  });

  test('الزر على رئيسي PostgreSQL ينسخ ويفحص، ولا يرفض', () async {
    final db =
        AppDatabase.withExecutor(NativeDatabase.memory(), isPostgres: true);
    addTearDown(db.close);
    final path = await SettingsRepositoryImpl(db).createBackup();
    expect(path, isNotNull);
    expect(ran, ['pg_dump', 'pg_restore']);
    expect(names().single, startsWith('shop_backup_'));
    expect(BackupDiagnostics.alert.value, isNull);
  });

  test('نسخة كل يوم والبرنامج مفتوح، لا كل ربع ساعة', () async {
    await autoPostgresBackupIfDue();
    await autoPostgresBackupIfDue();
    expect(names(), hasLength(1));
    final yesterday = DateTime.now().subtract(const Duration(hours: 25));
    File(p.join(folder().path, names().single)).renameSync(
        p.join(folder().path, 'shop_backup_${at(yesterday)}.dump'));
    await autoPostgresBackupIfDue();
    expect(names(), hasLength(2));
  });

  test('جهاز لا يعمل على PostgreSQL لا ينسخ تلقائياً', () async {
    await PostgresConfig.saveMode(DatabaseMode.sqlite);
    await autoPostgresBackupIfDue();
    expect(ran, isEmpty);
  });

  test('التدوير يُبقي أسبوعاً والنسخ المحمية، ولا يلمس نسخ غيره', () async {
    final today = DateTime.now();
    for (var d = 1; d <= 12; d++) {
      put('shop_backup_${at(today.subtract(Duration(days: d)))}.dump');
    }
    final old = at(today.subtract(const Duration(days: 40)));
    final others = [
      'shop_backup_premigration_$old.dump',
      'shop_backup_prewipe_$old.dump',
      'shop_20260101_023000.dump', // السكربت المجدول
      'shop2_backup_$old.dump', // قاعدة أخرى
    ]..forEach(put);
    await createPostgresBackup();
    expect(names(), containsAll(others));
    expect(names().where((n) => !others.contains(n)),
        hasLength(kRetentionDays));
  });

  test('فشل pg_dump: لا ملف، والسبب بالعربية في الرسالة والتنبيه', () async {
    answer = (tool, args) {
      File(args[args.indexOf('--file') + 1]).writeAsStringSync('half');
      return ProcessResult(0, 1, '', 'pg_dump: error: connection refused\nx');
    };
    expect(await createPostgresBackup(), isNull);
    expect(names(), isEmpty);
    expect(
        BackupDiagnostics.lastFailure,
        'فشلت النسخة الاحتياطية لقاعدة PostgreSQL: '
        'pg_dump: error: connection refused');
    expect(BackupDiagnostics.alert.value?.kind, BackupAlertKind.backup);

    answer = (_, _) => ProcessResult(0, 1, '',
        'pg_dump: error: aborting because of server version mismatch');
    expect(await createPostgresBackup(), isNull);
    expect(BackupDiagnostics.lastFailure, contains('أقدم من الخادم'));
  });

  test('ملف لا يقرؤه pg_restore ليس نسخة', () async {
    answer = (tool, _) =>
        tool == 'pg_restore' ? ProcessResult(0, 1, '', 'not an archive') : null;
    expect(await createPostgresBackup(), isNull);
    expect(names(), isEmpty);
  });

  test('النسخة تصل الوجهة الثانية', () async {
    final other = Directory.systemTemp.createTempSync('picpos_pgb2_');
    addTearDown(() => other.deleteSync(recursive: true));
    await SecondBackupCopy.setFolder(other.path);
    await createPostgresBackup();
    expect([for (final f in other.listSync()) p.basename(f.path)], names());
    expect(await copyLatestPostgresToSecondFolder(), isTrue);
  });
}
