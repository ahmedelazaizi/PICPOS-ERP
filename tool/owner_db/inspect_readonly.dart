// فحص قراءة فقط لنسخة قاعدة معزولة (لتحليل فرق مُبلَّغ عنه) — لا كتابة ولا طباعة مفتاح.
//
//   $env:QA_SQLCIPHER_KEY = 'raw:<hex>'   (يُضبط في الجلسة فقط)
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 dart run tool/owner_db/inspect_readonly.dart --db <D:\qa\...\picpos_unified.db> --sql-file <q.sql>
//
// ملف الاستعلامات: كل استعلام SELECT/WITH واحد، يفصل بينها سطر فارغ. يُرفض أي شيء آخر. يعمل على نسخة مؤقتة شقيقة
// (مثل measure_baseline). المسؤول عن عدم اختيار أعمدة تحمل بيانات شخصية هو كاتب الاستعلام.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'owner_db_key.dart';

/// يقبل استعلام SELECT/WITH فقط، أو `EXPLAIN QUERY PLAN` يتبعه SELECT/WITH (آمن: لا ينفّذ الاستعلام،
/// والاتصال للقراءة فقط `query_only`). `EXPLAIN` وحده (بايتكود) أو `EXPLAIN QUERY PLAN` على DML مرفوضان.
bool isAllowedInspectQuery(String q) {
  var head = q.replaceAll(RegExp(r'--[^\n]*'), '').trim().toLowerCase();
  final m = RegExp(r'^explain\s+query\s+plan\s+').firstMatch(head);
  if (m != null) head = head.substring(m.end);
  return RegExp(r'^(select|with)\b').hasMatch(head);
}

Future<void> main(List<String> args) async {
  String? opt(String n) {
    final i = args.indexOf(n);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final dbPath = opt('--db');
  final sqlFile = opt('--sql-file');
  if (dbPath == null || sqlFile == null) {
    stderr.writeln('usage: --db <db> --sql-file <file>');
    exitCode = 1;
    return;
  }
  Directory? tmp;
  try {
    final db = File(dbPath);
    requireLabPath(db);
    final candidates = await resolveKeyCandidates(Platform.environment['QA_SQLCIPHER_KEY'], db);
    final queries = File(sqlFile)
        .readAsStringSync()
        .split(RegExp(r'\n\s*\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (final q in queries) {
      if (!isAllowedInspectQuery(q)) {
        throw const OwnerDbException('رُفض استعلام غير SELECT/WITH/EXPLAIN QUERY PLAN', code: 3);
      }
    }
    final parent = db.absolute.parent.parent.path;
    tmp = Directory('$parent${Platform.pathSeparator}.inspect_tmp_${DateTime.now().microsecondsSinceEpoch}')
      ..createSync(recursive: true);
    final copy = File('${tmp.path}${Platform.pathSeparator}${db.uri.pathSegments.last}');
    db.copySync(copy.path);
    for (final s in ['-wal', '-shm']) {
      final f = File('$dbPath$s');
      if (f.existsSync()) f.copySync('${copy.path}$s');
    }
    final opened = await openOwnerDb(copy, candidates);
    try {
      var n = 0;
      for (final q in queries) {
        n++;
        print('--- Q$n: ${q.split('\n').first}');
        try {
          for (final r in await opened.select(q)) {
            print(jsonEncode(r));
          }
        } catch (e) {
          print('ERROR: ${e.toString().split('\n').first}');
        }
      }
    } finally {
      await opened.close();
    }
  } on OwnerDbException catch (e) {
    stderr.writeln('رُفض: ${e.message}');
    exitCode = e.code;
  } finally {
    if (tmp != null) {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}
