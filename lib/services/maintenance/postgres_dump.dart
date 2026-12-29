// The backup of a PostgreSQL database: `pg_dump` from the PostgreSQL
// installation, checked with `pg_restore --list` before it counts as a backup.
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/config/data_dir.dart';
import '../../core/i18n/tr.dart';
import '../../data/database/backup_retention.dart' show BackupKind;
import '../../data/database/pg_config.dart';
import 'postgres_tools.dart';

export 'postgres_tools.dart';

class BackupUnavailable implements Exception {
  const BackupUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where the program keeps the dumps it takes.
Future<Directory> postgresBackupFolder() async => Directory(
    p.join((await DataDir.documents()).path, 'backups', 'postgres'));

/// Dumps the configured database and returns the file. Throws
/// [BackupUnavailable] with the reason when there is no usable dump.
Future<String> dumpPostgres(
  PostgresConfig config, {
  BackupKind kind = BackupKind.preWipe,
  List<Directory>? binFolders,
  Directory? outputFolder,
  DateTime? now,
}) async {
  final run = await postgresTools(binFolders: binFolders);
  if (run == null) {
    throw BackupUnavailable(tr(
        'لم يُعثر على pg_dump على هذا الجهاز، لا في تثبيت PostgreSQL ولا في PATH. ثبّت أدوات PostgreSQL بإصدار الخادم نفسه أو أحدث، أو حدّد مجلدها إن كانت مثبتة.'));
  }
  final folder = outputFolder ?? await postgresBackupFolder();
  await folder.create(recursive: true);
  await _dropUnfinished(folder, config.database);
  final stamp = (now ?? DateTime.now())
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(':', '-');
  final name = '${config.database}_backup_${kind.nameTag}$stamp';
  var file = File(p.join(folder.path, '$name.dump'));
  for (var i = 1; file.existsSync(); i++) {
    file = File(p.join(folder.path, '$name-$i.dump'));
  }
  final part = File('${file.path}.part');

  // The password goes through a private file that lives as long as the dump:
  // a command line is visible to every process on the machine.
  final secret = await Directory.systemTemp.createTemp('picpos_dump_');
  try {
    final passFile = File(p.join(secret.path, 'pgpass.conf'));
    await passFile.writeAsString(
        '${[
          config.host,
          '${config.port}',
          config.database,
          config.username,
          config.password,
        ].map(_escapePassField).join(':')}\n',
        flush: true);
    final dump = await run(
      'pg_dump',
      [
        '--host', config.host,
        '--port', '${config.port}',
        '--username', config.username,
        '--format=custom',
        '--no-password',
        // Another session's exclusive lock must not hold the program's start.
        '--lock-wait-timeout=60000',
        '--file', part.path,
        config.database,
      ],
      {
        'PGPASSFILE': passFile.path,
        'PGSSLMODE': config.useSsl ? 'require' : 'prefer',
      },
    );
    if (dump.exitCode != 0) {
      if (part.existsSync()) await part.delete();
      throw _failed(dump.stderr);
    }
  } on ProcessException catch (e) {
    throw _failed(e.message);
  } finally {
    await secret.delete(recursive: true);
  }

  final list = await run('pg_restore', ['--list', part.path], const {});
  if (list.exitCode != 0 || !'${list.stdout}'.contains('TABLE DATA')) {
    if (part.existsSync()) await part.delete();
    throw _failed(list.stderr);
  }
  await part.rename(file.path);
  return file.path;
}

/// A dump cut off with the program leaves its `.part` behind. One that another
/// process is still writing cannot be deleted, and stays.
Future<void> _dropUnfinished(Directory folder, String database) async {
  await for (final e in folder.list()) {
    final name = p.basename(e.path);
    if (e is! File ||
        !name.startsWith('${database}_backup_') ||
        !name.endsWith('.dump.part')) {
      continue;
    }
    try {
      await e.delete();
    } on FileSystemException {
      continue;
    }
  }
}

String _escapePassField(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll(':', r'\:');

BackupUnavailable _failed(Object? why) {
  final text = '${why ?? ''}'.trim();
  if (text.contains('server version mismatch')) {
    return BackupUnavailable(tr(
        'أدوات PostgreSQL على هذا الجهاز أقدم من الخادم، فلا تستطيع نسخ قاعدته. ثبّت أدوات بإصدار الخادم أو أحدث.'));
  }
  return BackupUnavailable(tr(
      'فشلت النسخة الاحتياطية لقاعدة PostgreSQL: {why}',
      {'why': text.split('\n').first.trim()}));
}
