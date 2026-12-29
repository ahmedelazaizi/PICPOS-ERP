// ن6: أين يُبحث عن أدوات PostgreSQL، ومتى تُوقف، وما يراه المستخدم أثناء نسخة ما
// قبل الترقية وحين لا تُؤخذ.
import 'dart:io';

import 'package:drift/drift.dart' show OpeningDetails;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/presentation/startup_guard/database_open_failure.dart';
import 'package:picpos_erp/presentation/startup_guard/upgrade_backup_app.dart';
import 'package:picpos_erp/services/maintenance/postgres_dump.dart';
import 'package:picpos_erp/services/security_service.dart'
    show DatabaseKeyUnavailableException;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('picpos_pgtools_');
  });
  tearDown(() {
    debugPgToolRunner = null;
    preMigrationBackupOverride = null;
    onUpgradeBackupStarting = null;
    root.deleteSync(recursive: true);
  });

  Directory tools(String folder) {
    final bin = Directory(p.join(root.path, folder))
      ..createSync(recursive: true);
    for (final tool in ['pg_dump.exe', 'pg_restore.exe']) {
      File(p.join(bin.path, tool)).createSync();
    }
    return bin;
  }

  Future<String?> found({String path = '', String registry = ''}) async =>
      (await postgresToolFolders(
              environment: {'ProgramFiles': root.path, 'PATH': path},
              installations: () async => registry))
          .where(hasPostgresTools)
          .firstOrNull
          ?.path;

  String installed(String base, String version) =>
      'HKEY_LOCAL_MACHINE\\SOFTWARE\\PostgreSQL\\Installations\\pg-$version\r\n'
      '    Base Directory    REG_SZ    $base\r\n'
      '    Version    REG_SZ    $version-2\r\n\r\n';

  test('تثبيت على قرص آخر يُعرف من سجل ويندوز، والأحدث أولاً', () async {
    final old = tools(r'D\PG\sixteen\bin'), recent = tools(r'D\PG\x\bin');
    expect(await found(), isNull);
    expect(
        await found(
            registry: installed(old.parent.path, '16.4') +
                installed(recent.parent.path, '18.1')),
        recent.path);
  });

  test('أدوات في PATH وحده', () async {
    final bin = tools('portable');
    expect(await found(path: 'C:\\nowhere;"${bin.path}";'), bin.path);
  });

  test('المجلد الذي اختاره المستخدم يسبق غيره، ولا يُحفظ مجلد بلا أدوات',
      () async {
    tools(r'PostgreSQL\18\bin');
    final chosen = tools(r'mine\bin');
    expect(await choosePostgresToolsFolder(root.path), isFalse);
    expect(await found(), isNot(chosen.path));
    expect(await choosePostgresToolsFolder(chosen.parent.path), isTrue);
    expect(await found(), chosen.path);
  });

  test('أداة لا تتقدم تُوقف، وأداة تعمل تكمل', () async {
    Future<ProcessResult> shell(String script) => runPostgresTool(
        'powershell', ['-NoProfile', '-Command', script], const {},
        quiet: const Duration(seconds: 4));
    final clock = Stopwatch()..start();
    final stuck = await shell('Start-Sleep 60');
    expect(clock.elapsed, lessThan(const Duration(seconds: 30)));
    expect(stuck.exitCode, isNot(0));
    expect(stuck.stderr, contains('لم تتقدم'));

    final busy =
        await shell('1..7 | % { [Console]::WriteLine(\$_); Start-Sleep 1 }');
    expect(busy.exitCode, 0, reason: '${busy.stderr}');
    expect(busy.stdout, contains('7'));
  });

  test('بقايا نسخة قُطعت تُنظَّف قبل التالية، لقاعدتها وحدها', () async {
    final out = Directory(p.join(root.path, 'out'))..createSync();
    File left(String name) => File(p.join(out.path, name))..createSync();
    final mine = left('shop_backup_premigration_2026-01-01T00-00-00.dump.part');
    final other = left('shop2_backup_2026-01-01T00-00-00.dump.part');
    debugPgToolRunner = (tool, args, _) async {
      if (tool == 'pg_dump') {
        File(args[args.indexOf('--file') + 1]).writeAsStringSync('dump');
      }
      return ProcessResult(0, 0, 'TABLE DATA', '');
    };
    await dumpPostgres(const PostgresConfig(database: 'shop'),
        outputFolder: out);
    expect(mine.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });

  test('الإعلان يسبق نسخة الترقية، ولا يظهر حين لا ترقية', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final order = <String>[];
    onUpgradeBackupStarting = () => order.add('notice');
    preMigrationBackupOverride = () async {
      order.add('backup');
      return 'ok';
    };
    await db.requirePgUpgradeBackup(const OpeningDetails(null, 203));
    await db.requirePgUpgradeBackup(const OpeningDetails(203, 203));
    expect(order, isEmpty);
    await db.requirePgUpgradeBackup(const OpeningDetails(202, 203));
    expect(order, ['notice', 'backup']);
  });

  testWidgets('نافذة نسخة ما قبل الترقية', (tester) async {
    await tester.pumpWidget(const UpgradeBackupApp());
    expect(find.text('تؤخذ نسخة احتياطية قبل الترقية'), findsOneWidget);
    expect(find.textContaining('لا تغلق البرنامج'), findsOneWidget);
  });

  group('شاشة القاعدة التي لم تُفتح', () {
    const refused = PreMigrationBackupFailedException(
        from: 202, to: 203, cause: 'لم يُعثر على pg_dump');

    testWidgets('PostgreSQL: السبب، وزر مجلد الأدوات، بلا إعادة إعداد',
        (tester) async {
      await tester.pumpWidget(
          databaseOpenFailureApp(refused, isPostgres: true)!);
      expect(find.text('أُوقفت ترقية قاعدة البيانات'), findsOneWidget);
      expect(find.textContaining('لم يُعثر على pg_dump'), findsWidgets);
      expect(find.byType(PostgresToolsFolderButton), findsOneWidget);
      expect(find.textContaining('إعادة اعداد البدء'), findsNothing);
      expect(find.textContaining('إعادة توفير الجهاز'), findsNothing);
    });

    testWidgets('SQLite بلا زر الأدوات، والمفتاح الغائب بلا إعادة إعداد',
        (tester) async {
      await tester.pumpWidget(
          databaseOpenFailureApp(refused, isPostgres: false)!);
      expect(find.byType(PostgresToolsFolderButton), findsNothing);
      await tester.pumpWidget(databaseOpenFailureApp(
          const DatabaseKeyUnavailableException(),
          isPostgres: false)!);
      expect(find.text('تعذّر فتح قاعدة البيانات'), findsOneWidget);
      expect(find.textContaining('إعادة اعداد البدء'), findsNothing);
      expect(databaseOpenFailureApp(StateError('x'), isPostgres: false),
          isNull);
    });

    testWidgets('الزر يقول إن حُفظ المجلد أو لم تكن فيه الأدوات',
        (tester) async {
      final bin = tools('picked');
      String? answer = root.path;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PostgresToolsFolderButton(pick: () async => answer))));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(find.textContaining('اختر مجلد bin'), findsOneWidget);
      answer = bin.path;
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(find.textContaining('حُفظ المجلد'), findsOneWidget);
      expect((await SharedPreferences.getInstance())
              .getString(kPostgresToolsFolderKey), bin.path);
    });
  });
}