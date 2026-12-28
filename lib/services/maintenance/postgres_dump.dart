// The mandatory backup of a PostgreSQL database: `pg_dump` from the PostgreSQL
// installation, checked with `pg_restore --list` before it counts as a backup.
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/config/data_dir.dart';
import '../../core/i18n/tr.dart';
import '../../data/database/pg_config.dart';

class BackupUnavailable implements Exception {
  const BackupUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `bin` folders of the installed PostgreSQL versions, newest first.
List<Directory> postgresBinFolders({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final versions = <({double version, Directory bin})>[];
  final roots = {
    ?env['ProgramW6432'],
    ?env['ProgramFiles'],
    ?env['ProgramFiles(x86)'],
  };
  for (final root in roots) {
    final folder = Directory(p.join(root, 'PostgreSQL'));
    if (!folder.existsSync()) continue;
    for (final e in folder.listSync()) {
      if (e is! Directory) continue;
      versions.add((
        version: double.tryParse(p.basename(e.path)) ?? 0,
        bin: Directory(p.join(e.path, 'bin')),
      ));
    }
  }
  versions.sort((a, b) => b.version.compareTo(a.version));
  return [for (final v in versions) v.bin];
}

/// Dumps the configured database and returns the file. Throws
/// [BackupUnavailable] with the reason when there is no usable dump.
Future<String> dumpPostgres(
  PostgresConfig config, {
  List<Directory>? binFolders,
  Directory? outputFolder,
  DateTime? now,
}) async {
  final bin = (binFolders ?? postgresBinFolders()).where((d) =>
      File(p.join(d.path, 'pg_dump.exe')).existsSync() &&
      File(p.join(d.path, 'pg_restore.exe')).existsSync());
  if (bin.isEmpty) {
    throw BackupUnavailable(tr(
        'لم يُعثر على pg_dump في مجلد تثبيت PostgreSQL على هذا الجهاز، ولا تُنفَّذ أي عملية بلا نسخة احتياطية. شغّل الأداة على جهاز الخادم، أو ثبّت أدوات PostgreSQL بإصدار الخادم نفسه أو أحدث.'));
  }
  final folder = outputFolder ??
      Directory(p.join((await DataDir.documents()).path, 'backups', 'postgres'));
  await folder.create(recursive: true);
  final stamp = (now ?? DateTime.now())
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(':', '-');
  final file = File(p.join(folder.path, '${config.database}_prewipe_$stamp.dump'));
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
    final dump = await Process.run(
      p.join(bin.first.path, 'pg_dump.exe'),
      [
        '--host', config.host,
        '--port', '${config.port}',
        '--username', config.username,
        '--format=custom',
        '--no-password',
        '--file', part.path,
        config.database,
      ],
      environment: {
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

  final list = await Process.run(
      p.join(bin.first.path, 'pg_restore.exe'), ['--list', part.path]);
  if (list.exitCode != 0 || !'${list.stdout}'.contains('TABLE DATA')) {
    if (part.existsSync()) await part.delete();
    throw _failed(list.stderr);
  }
  await part.rename(file.path);
  return file.path;
}

String _escapePassField(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll(':', r'\:');

BackupUnavailable _failed(Object? why) => BackupUnavailable(tr(
    'فشلت النسخة الاحتياطية لقاعدة PostgreSQL فأُلغيت العملية: {why}',
    {'why': '${why ?? ''}'.trim().split('\n').first}));
