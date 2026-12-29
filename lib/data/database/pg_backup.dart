// نسخ PostgreSQL من البرنامج (خ-2): الزر، والتلقائي كل يوم، وما قبل ترقية
// المخطط. السياسة سياسة نسخ SQLite نفسها (`backup_retention.dart`)، والملف من
// `pg_dump` بعد فحصه (`postgres_dump.dart`).
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/logging/diagnostic_logger.dart';
import '../../services/maintenance/postgres_dump.dart';
import 'backup_diagnostics.dart';
import 'backup_manager.dart' show serializedBackup;
import 'backup_retention.dart';
import 'backup_second_copy.dart';
import 'pg_config.dart';

export '../../services/maintenance/postgres_dump.dart' show postgresBackupFolder;

const _dump = '.dump';

/// نسخة [path] إن كان اسمها مما يكتبه البرنامج لقاعدة [database]. نسخ السكربت
/// المجدول (`<db>_yyyyMMdd_HHmmss.dump`) لها تدويرها، فلا تُعدّ هنا.
BackupCandidate? _candidateOf(String path, String database) {
  final name = p.basename(path);
  final prefix = '${database}_backup_';
  if (!name.startsWith(prefix) || !name.endsWith(_dump)) return null;
  return parseBackupName(
    '${name.substring(0, name.length - _dump.length)}.db',
    prefix,
    path: path,
    fileModified: FileStat.statSync(path).modified,
  );
}

Future<List<BackupCandidate>> _candidates(
    String folder, String database) async {
  final dir = Directory(folder);
  if (!await dir.exists()) return const [];
  final all = <BackupCandidate>[];
  await for (final f in dir.list()) {
    final c = f is File ? _candidateOf(f.path, database) : null;
    if (c != null) all.add(c);
  }
  return all..sort(compareNewestFirst);
}

/// نسخ القاعدة المضبوطة، الأحدث أولاً.
Future<List<BackupCandidate>> listPostgresBackups() async => _candidates(
    (await postgresBackupFolder()).path, (await PostgresConfig.load()).database);

Future<void> _rotate(String folder, String database) async {
  try {
    final doomed = selectBackupsToDelete(await _candidates(folder, database));
    for (final path in doomed) {
      await File(path).delete();
    }
  } catch (e) {
    await DiagnosticLogger.log('BACKUP', 'pg retention in $folder: $e');
  }
}

/// نسخة مفحوصة من قاعدة الرئيسي. `null` = لم تؤخذ، والسبب في
/// [BackupDiagnostics.lastFailure] وفي شريط التنبيه.
Future<String?> createPostgresBackup({BackupKind kind = BackupKind.regular}) =>
    serializedBackup(() async {
      final config = await PostgresConfig.load();
      try {
        final folder = await postgresBackupFolder();
        final path =
            await dumpPostgres(config, kind: kind, outputFolder: folder);
        BackupDiagnostics.lastFailure = null;
        BackupDiagnostics.clearAlert(BackupAlertKind.backup);
        await _rotate(folder.path, config.database);
        await SecondBackupCopy.copy(File(path),
            rotate: (f) => _rotate(f, config.database));
        return path;
      } catch (e) {
        final why = e is BackupUnavailable ? e.message : '$e'.split('\n').first;
        BackupDiagnostics.lastFailure = why;
        BackupDiagnostics.raiseAlert(BackupAlert(BackupAlertKind.backup, why));
        await DiagnosticLogger.log('BACKUP', 'pg_dump: $why');
        return null;
      }
    });

/// نسخة إن مضى على آخرها يوم (الإقلاع، ثم كل ربع ساعة والبرنامج مفتوح).
Future<void> autoPostgresBackupIfDue() async {
  try {
    if (await PostgresConfig.loadMode() != DatabaseMode.postgres) return;
    final newest = (await listPostgresBackups()).firstOrNull;
    if (newest != null) {
      final since = DateTime.now().difference(newest.storedAt);
      // وقت في المستقبل (ساعة رُجّعت) لا يعني نسخة حديثة.
      if (!since.isNegative && since < const Duration(hours: 24)) return;
    }
    // حاسوب آخر يعمل على قاعدة الخادم مباشرة وبلا أدواته: نسختها على الخادم.
    if (await postgresTools() == null &&
        !const {'localhost', '127.0.0.1', '::1'}
            .contains((await PostgresConfig.load()).host.trim())) {
      return;
    }
    await createPostgresBackup();
  } catch (e, st) {
    await DiagnosticLogger.logError('BACKUP', 'automatic pg_dump', e, st);
  }
}

/// آخر نسخة إلى الوجهة الثانية إن لم تصلها. `true` = وصلت، أو لا نسخة ولا وجهة.
Future<bool> copyLatestPostgresToSecondFolder() => serializedBackup(() async {
      final newest = (await listPostgresBackups()).firstOrNull;
      if (newest == null) return true;
      final database = (await PostgresConfig.load()).database;
      return SecondBackupCopy.copy(File(newest.path),
          rotate: (f) => _rotate(f, database));
    });

Future<bool> exportLatestPostgresBackup(String destinationFolder) async {
  try {
    final newest = (await listPostgresBackups()).firstOrNull;
    if (newest == null) return false;
    await File(newest.path)
        .copy(p.join(destinationFolder, p.basename(newest.path)));
    return true;
  } catch (e) {
    await DiagnosticLogger.log('BACKUP', 'pg export: $e');
    return false;
  }
}

/// بشكل `getBackupStats`.
Future<Map<String, dynamic>> postgresBackupStats() async {
  final all = await listPostgresBackups();
  return {
    'count': all.length,
    'totalSize':
        all.fold<int>(0, (n, c) => n + FileStat.statSync(c.path).size),
    'lastBackup': all.firstOrNull?.storedAt,
    'protectedCount': all.where((c) => c.kind.isProtected).length,
    'spaceWarning': null,
  };
}
