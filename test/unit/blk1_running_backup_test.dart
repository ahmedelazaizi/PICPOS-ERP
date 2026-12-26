// BLK-1 (م-6, BKP-08) and (م-3): backups while the program stays open, a second
// place chosen by the user, a warning when either fails, and no "success" for a
// main whose data is in PostgreSQL.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/backup_diagnostics.dart';
import 'package:picpos_erp/data/database/backup_second_copy.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/database.dart' show AppDatabase;
import 'package:picpos_erp/data/repositories/settings_repository_impl.dart';
import 'package:picpos_erp/services/backup/running_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  late Directory data;
  late Directory other;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    data = Directory.systemTemp.createTempSync('blk1_data_');
    other = Directory.systemTemp.createTempSync('blk1_other_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': data.path};
    DiagnosticLogger.enableTestMode();
    BackupDiagnostics.alert.value = null;
    final live = NativeDatabase(File(await getDatabasePath()));
    await live.ensureOpen(_User());
    await live.runCustom('CREATE TABLE t (x INTEGER)', const []);
    await live.close();
  });
  tearDown(() {
    DataDir.debugEnvironment = null;
    for (final d in [data, other]) {
      if (d.existsSync()) d.deleteSync(recursive: true);
    }
  });

  List<String> dbs(Directory d) => [
        for (final f in d.listSync())
          if (f.path.endsWith('.db')) p.basename(f.path),
      ]..sort();
  Directory backups() => Directory(p.join(data.path, 'backups'));

  /// Makes the newest backup look [age] old: its name holds its time.
  void agedBy(Duration age) {
    final f = File(p.join(backups().path, dbs(backups()).last));
    final stamp = DateTime.now()
        .subtract(age)
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final db = p.basename(f.path).split('_backup_').first;
    f.renameSync(p.join(backups().path, '${db}_backup_$stamp.db'));
  }

  RunningBackup running() => RunningBackup(
      backupIfDue: () async => autoBackupOnStartup(),
      secondCopy: copyLatestToSecondFolder);

  test('three days without closing the program: a backup every day', () async {
    final clock = running();
    await clock.tick();
    expect(dbs(backups()), hasLength(1));
    await clock.tick();
    expect(dbs(backups()), hasLength(1), reason: 'not due yet');
    for (var day = 2; day <= 3; day++) {
      agedBy(Duration(hours: 24 * (4 - day) + 1));
      await clock.tick();
      expect(dbs(backups()), hasLength(day));
    }
  });

  testWidgets('the timer asks again and again', (tester) async {
    var asked = 0;
    final clock = RunningBackup(
        backupIfDue: () async => asked++, secondCopy: () async {})
      ..start();
    for (var hour = 0; hour < 72; hour++) {
      await tester.pump(const Duration(hours: 1));
    }
    expect(asked, greaterThanOrEqualTo(72));
    clock.stop();
  });

  test('every backup is also written to the second folder, whole', () async {
    await SecondBackupCopy.setFolder(other.path);
    final path = await createDatabaseBackup();
    expect(dbs(other), [p.basename(path!)]);
    expect(File(p.join(other.path, p.basename(path))).readAsBytesSync(),
        File(path).readAsBytesSync());
    expect(BackupDiagnostics.alert.value, isNull);
  });

  test('the second disk is unplugged: the first backup stands, a warning '
      'shows, and the copy is made when it is back', () async {
    await SecondBackupCopy.setFolder(other.path);
    other.deleteSync();
    final path = await createDatabaseBackup();
    expect(path, isNotNull);
    expect(BackupDiagnostics.alert.value?.kind, BackupAlertKind.secondCopy);
    expect(BackupDiagnostics.alert.value?.detail, other.path);

    other.createSync();
    await running().tick();
    expect(dbs(other), [p.basename(path!)]);
    expect(BackupDiagnostics.alert.value, isNull);
  });

  group('whatever happens to the second place, the first backup stands', () {
    Future<String> backedUp() async {
      final path = await createDatabaseBackup();
      expect(path, isNotNull, reason: '${BackupDiagnostics.lastFailure}');
      expect(File(path!).existsSync(), isTrue);
      expect(BackupDiagnostics.lastFailure, isNull);
      return path;
    }

    void expectWarning() => expect(
        BackupDiagnostics.alert.value?.kind, BackupAlertKind.secondCopy);

    for (final (name, error) in <(String, Object)>[
      ('an exception', Exception('MissingPluginException')),
      ('an error', StateError('Binding has not yet been initialized')),
    ]) {
      test('its setting cannot be read: $name', () async {
        SharedPreferences.resetStatic();
        SharedPreferencesStorePlatform.instance = _BrokenPrefs(error);
        await backedUp();
        expectWarning();
        expect(await copyLatestToSecondFolder(), isFalse);

        SharedPreferences.setMockInitialValues({});
        expect(await copyLatestToSecondFolder(), isTrue);
        expect(BackupDiagnostics.alert.value, isNull,
            reason: 'readable again, and no second place was chosen');
      });
    }

    test('it refuses the copy', () async {
      await SecondBackupCopy.setFolder(other.path);
      final deny = Process.runSync(
          'icacls', [other.path, '/deny', '*S-1-1-0:(OI)(CI)(W)']);
      expect(deny.exitCode, 0, reason: '${deny.stderr}');
      void allow() =>
          Process.runSync('icacls', [other.path, '/remove:d', '*S-1-1-0']);
      addTearDown(allow);
      await backedUp();
      expectWarning();
      allow(); // the folder cannot even be listed before this
      expect(dbs(other), isEmpty);
      expect(await copyLatestToSecondFolder(), isTrue);
      expect(dbs(other), hasLength(1));
      expect(BackupDiagnostics.alert.value, isNull);
    }, testOn: 'windows');

    test('it never answers', () async {
      await SecondBackupCopy.setFolder(other.path);
      SecondBackupCopy.reachLimit = const Duration(milliseconds: 200);
      addTearDown(
          () => SecondBackupCopy.reachLimit = const Duration(seconds: 10));
      await IOOverrides.runZoned(() async {
        await backedUp().timeout(const Duration(seconds: 30));
        expectWarning();
      },
          createDirectory: (path) => path == other.path
              ? _SilentFolder()
              : Zone.root.run(() => Directory(path)));
    });
  });

  test('a failed backup warns, and a good one clears it', () async {
    expect(await createDatabaseBackup(verify: (_) async => 'تالفة'), isNull);
    expect(BackupDiagnostics.alert.value?.kind, BackupAlertKind.backup);
    expect(BackupDiagnostics.alert.value?.detail, contains('تالفة'));
    expect(await createDatabaseBackup(), isNotNull);
    expect(BackupDiagnostics.alert.value, isNull);
  });

  test('the same disk is recognised', () {
    expect(SecondBackupCopy.sameDisk(r'D:\backup', r'd:\PicPos\x.db'), isTrue);
    expect(SecondBackupCopy.sameDisk(r'E:\backup', r'D:\PicPos\x.db'), isFalse);
  }, testOn: 'windows');

  test('م-3: a main on PostgreSQL gets a refusal with its reason, not a copy of '
      'the local file', () async {
    final db = AppDatabase.withExecutor(
        NativeDatabase.memory(), isPostgres: true);
    addTearDown(db.close);
    expect(await SettingsRepositoryImpl(db).createBackup(), isNull);
    expect(BackupDiagnostics.lastFailure, contains('PostgreSQL'));
    expect(backups().existsSync() ? dbs(backups()) : const <String>[], isEmpty);
  });
}

class _User extends QueryExecutorUser {
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
  @override
  int get schemaVersion => 1;
}

class _BrokenPrefs extends SharedPreferencesStorePlatform {
  _BrokenPrefs(this.error);
  final Object error;
  @override
  Future<Map<String, Object>> getAll() async => throw error;
  @override
  Future<bool> clear() async => throw error;
  @override
  Future<bool> remove(String key) async => throw error;
  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      throw error;
}

/// A network folder whose computer went away: the question gets no answer.
class _SilentFolder extends Fake implements Directory {
  @override
  Future<bool> exists() => Completer<bool>().future;
}
