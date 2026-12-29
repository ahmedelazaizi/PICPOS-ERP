// Where the PostgreSQL command-line tools are on this machine, and how they run.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n/tr.dart';

/// The tools folder the operator chose. Kept in the preferences, not in the
/// database: it is needed before the database can be opened.
const String kPostgresToolsFolderKey = 'pg_tools_dir';

typedef _Installed = ({double version, Directory bin});

/// `bin` folders under Program Files, newest version first.
List<Directory> postgresBinFolders({Map<String, String>? environment}) =>
    _newestFirst(_inProgramFiles(environment ?? Platform.environment));

List<Directory> _newestFirst(List<_Installed> found) => [
      for (final v in found..sort((a, b) => b.version.compareTo(a.version)))
        v.bin,
    ];

List<_Installed> _inProgramFiles(Map<String, String> env) {
  final found = <_Installed>[];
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
      found.add((
        version: double.tryParse(p.basename(e.path)) ?? 0,
        bin: Directory(p.join(e.path, 'bin')),
      ));
    }
  }
  return found;
}

/// The installer records every installation here, on whichever drive it is.
Future<String> _queryInstallations() async {
  final out = StringBuffer();
  for (final view in const ['/reg:64', '/reg:32']) {
    try {
      final r = await Process.run('reg', [
        'query', r'HKLM\SOFTWARE\PostgreSQL\Installations', '/s', view, //
      ]).timeout(const Duration(seconds: 10));
      if (r.exitCode == 0) out.writeln(r.stdout);
    } catch (_) {
      // Not Windows, or the registry cannot be read: the other places remain.
    }
  }
  return '$out';
}

List<_Installed> _inRegistry(String listing) {
  String? value(String entry, String name) =>
      RegExp('^\\s*$name\\s+REG_SZ\\s+(.+?)\\s*\$', multiLine: true)
          .firstMatch(entry)
          ?.group(1);
  return [
    for (final entry in listing.split(RegExp(r'^HKEY_', multiLine: true)))
      if (value(entry, 'Base Directory') case final base?)
        (
          version: double.tryParse(RegExp(r'^\d+(\.\d+)?')
                      .stringMatch(value(entry, 'Version') ?? '') ??
                  p.basename(base)) ??
              0,
          bin: Directory(p.join(base, 'bin')),
        ),
  ];
}

/// Every folder that may hold the tools, in the order they are tried: the one
/// the operator chose, the installed versions (newest first), then `PATH`.
Future<List<Directory>> postgresToolFolders({
  Map<String, String>? environment,
  Future<String> Function() installations = _queryInstallations,
}) async {
  final env = environment ?? Platform.environment;
  final chosen = (await SharedPreferences.getInstance())
          .getString(kPostgresToolsFolderKey)
          ?.trim() ??
      '';
  return [
    if (chosen.isNotEmpty) ...[
      Directory(chosen),
      Directory(p.join(chosen, 'bin')),
    ],
    ..._newestFirst(
        [..._inProgramFiles(env), ..._inRegistry(await installations())]),
    for (final entry in (env['PATH'] ?? '').split(';'))
      if (entry.replaceAll('"', '').trim() case final folder
          when folder.isNotEmpty)
        Directory(folder),
  ];
}

bool hasPostgresTools(Directory folder) =>
    File(p.join(folder.path, 'pg_dump.exe')).existsSync() &&
    File(p.join(folder.path, 'pg_restore.exe')).existsSync();

/// Remembers [folder] (or its `bin`) as the tools folder. `false` = the tools
/// are not in it, and nothing is saved.
Future<bool> choosePostgresToolsFolder(String folder) async {
  final bin = [Directory(folder), Directory(p.join(folder, 'bin'))]
      .where(hasPostgresTools)
      .firstOrNull;
  if (bin == null) return false;
  return (await SharedPreferences.getInstance())
      .setString(kPostgresToolsFolderKey, bin.path);
}

/// Runs `pg_dump` / `pg_restore` with the given arguments and environment.
typedef PgToolRunner = Future<ProcessResult> Function(
    String tool, List<String> args, Map<String, String> environment);

/// Tests on a machine without PostgreSQL run the tools of a container.
@visibleForTesting
PgToolRunner? debugPgToolRunner;

/// The tools of the first folder that has them, or `null` when none does.
Future<PgToolRunner?> postgresTools({List<Directory>? binFolders}) async {
  final injected = debugPgToolRunner;
  if (injected != null) return injected;
  final bin = (binFolders ?? await postgresToolFolders())
      .where(hasPostgresTools)
      .firstOrNull;
  if (bin == null) return null;
  return (tool, args, environment) =>
      runPostgresTool(p.join(bin.path, '$tool.exe'), args, environment);
}

/// Runs [exe] and stops it once it has shown no progress for [quiet]: no output
/// and no growth of its `--file`. A total limit would cut off the backup of a
/// large database; a server that went away mid-dump never ends by itself.
Future<ProcessResult> runPostgresTool(
  String exe,
  List<String> args,
  Map<String, String> environment, {
  Duration quiet = const Duration(minutes: 10),
}) async {
  final process = await Process.start(exe, args,
      environment: {'PGCONNECT_TIMEOUT': '30', ...environment});
  final at = args.indexOf('--file');
  final target = at < 0 ? null : File(args[at + 1]);
  final silence = Stopwatch()..start();
  var size = 0;
  var stopped = false;
  Future<String> read(Stream<List<int>> from) async {
    final text = StringBuffer();
    await for (final part in from.transform(systemEncoding.decoder)) {
      text.write(part);
      silence.reset();
    }
    return '$text';
  }

  final out = read(process.stdout), err = read(process.stderr);
  final watch = Timer.periodic(quiet ~/ 10, (_) {
    final now = target != null && target.existsSync() ? target.lengthSync() : 0;
    if (now != size) {
      size = now;
      silence.reset();
    } else if (silence.elapsed >= quiet) {
      stopped = true;
      process.kill();
    }
  });
  final int code;
  try {
    code = await process.exitCode;
  } finally {
    watch.cancel();
  }
  final said = await err;
  return stopped
      ? ProcessResult(process.pid, -1, await out,
          tr('لم تتقدم أداة PostgreSQL فأُوقفت. تحقق من الاتصال بخادم القاعدة.'))
      : ProcessResult(process.pid, code, await out, said);
}
