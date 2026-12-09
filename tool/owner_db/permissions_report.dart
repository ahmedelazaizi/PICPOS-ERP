// تقرير صلاحيات للقراءة فقط (أساس تقرير قبل/بعد): من يملك منحاً مشروطاً `cond:` وما صلاحيات المستخدمين والمندوبين.
//
//   $env:QA_SQLCIPHER_KEY = 'recovery:<رمز الاسترداد>'   # أو raw:<64 hex> أو pass:<عبارة> — لا يُطبع ولا يُكتب
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\permissions_report.ps1 `
//        -DbFile D:\qa\owner_db_copy\<stamp>\work\picpos_unified.db [-OutDir D:\qa\owner_reports\<تاريخ>]
//
// نفس مسار tool/owner_db/measure_baseline.dart حرفياً: requireLabPath (تحت D:\qa\ وليس original\ ولا Documents)،
// SHA-256 للملف (و-wal) قبل وبعد، نسخة مؤقتة شقيقة لمجلد work تُفتح بـquery_only=ON ثم تُحذف. الاستعلامات من
// tool/owner_db/queries/permissions_baseline.sql وكلها SELECT/WITH (isAllowedInspectQuery) وتُرفض كلها قبل فتح القاعدة
// إن وُجد فيها غيرها. لا يُكتب شيء إلا ملفا التقرير (.md و.csv) في مجلد المخرجات، وهو لا يكون داخل مجلد القاعدة.
// لا يُطبع اسم مستخدم في الطرفية: السطر الأخير أعداد فقط.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'inspect_readonly.dart' show isAllowedInspectQuery;
import 'owner_db_key.dart';

typedef RowSelect = Future<List<Map<String, Object?>>> Function(String sql);

const _toolVersion = 1;

/// أسماء أعمدة سرية أو شخصية لا تخرج في التقرير حتى لو اختارها استعلام بالخطأ.
final RegExp _forbiddenColumn = RegExp(
  r'password|passwd|salt|(^|_)pin(_|$)|token|secret|(^|_)key(_|$)|card_code|phone|email|display_name|(^|_)hash(_|$)|credential',
  caseSensitive: false,
);

bool isForbiddenReportColumn(String name) => _forbiddenColumn.hasMatch(name);

/// استعلام واحد من الملف: [id] مثل `Q1`، [name] مثل `cond_grants_detail`، [title] السطر الأول كاملاً.
class ReportQuery {
  ReportQuery(this.id, this.name, this.title, this.sql);
  final String id;
  final String name;
  final String title;
  final String sql;
}

/// يقسّم ملف الاستعلامات بسطر فارغ (كما في inspect_readonly) ويقرأ عنوان `-- Q<n> <name>: ...` من أول سطر.
List<ReportQuery> parseReportQueries(String text) {
  final blocks = text
      .replaceAll('\r\n', '\n')
      .split(RegExp(r'\n\s*\n'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final out = <ReportQuery>[];
  for (var i = 0; i < blocks.length; i++) {
    final first = blocks[i].split('\n').first;
    final m = RegExp(r'^--\s*(Q\d+)\s+([a-z0-9_]+)\s*:?\s*(.*)$').firstMatch(first);
    out.add(ReportQuery(m?.group(1) ?? 'Q${i + 1}', m?.group(2) ?? 'query_${i + 1}', first.replaceFirst(RegExp(r'^--\s*'), ''), blocks[i]));
  }
  return out;
}

/// نتيجة استعلام: أعمدة (بعد حذف الممنوع) وصفوف، أو [error] (جدول/عمود غائب في قاعدة أقدم).
class SectionResult {
  SectionResult(this.query, this.columns, this.rows, {this.error, this.droppedColumns = const []});
  final ReportQuery query;
  final List<String> columns;
  final List<Map<String, Object?>> rows;
  final String? error;
  final List<String> droppedColumns;
  bool get available => error == null;
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// يشغّل كل الاستعلامات عبر [select] (قراءة فقط)، ويحذف أي عمود ممنوع، ويلتقط خطأ كل استعلام على حدة.
Future<List<SectionResult>> collectPermissionsReport(RowSelect select, List<ReportQuery> queries) async {
  for (final q in queries) {
    if (!isAllowedInspectQuery(q.sql)) {
      throw OwnerDbException('رُفض استعلام غير SELECT/WITH في ${q.id}', code: 3);
    }
  }
  final out = <SectionResult>[];
  for (final q in queries) {
    try {
      final rows = await select(q.sql);
      final cols = rows.isEmpty ? <String>[] : rows.first.keys.toList();
      final dropped = [for (final c in cols) if (isForbiddenReportColumn(c)) c];
      final kept = [for (final c in cols) if (!dropped.contains(c)) c];
      out.add(SectionResult(
        q,
        kept,
        [for (final r in rows) {for (final c in kept) c: r[c]}],
        droppedColumns: dropped,
      ));
    } catch (e) {
      out.add(SectionResult(q, const [], const [], error: e.toString().split('\n').first));
    }
  }
  return out;
}

/// أعداد الملخص (بلا أي اسم) — هي ما يُطبع في الطرفية ويُرسَل للشركة إن شاء المالك.
Map<String, int> summarizeCounts(List<SectionResult> sections) {
  SectionResult? by(String name) {
    for (final s in sections) {
      if (s.query.name == name) return s;
    }
    return null;
  }

  int rows(String name) => by(name)?.rows.length ?? 0;
  final q1 = by('cond_grants_detail');
  final q2 = by('cond_grants_summary');
  final q3 = by('individual_grants_vs_role');
  final q7 = by('critical_financial_holders');
  final condUsers = <int>{
    for (final r in q1?.rows ?? const <Map<String, Object?>>[])
      if (r['effective_state'] == 'conditional') _int(r['user_id']),
  };
  final condActive = <int>{
    for (final r in q1?.rows ?? const <Map<String, Object?>>[])
      if (r['effective_state'] == 'conditional' && _int(r['user_active']) == 1) _int(r['user_id']),
  };
  final deviating = (q3?.rows ?? const <Map<String, Object?>>[])
      .where((r) => !'${r['deviation']}'.endsWith('_redundant'))
      .length;
  final criticalHolders = <int>{
    for (final r in q7?.rows ?? const <Map<String, Object?>>[])
      if (_int(r['denied']) == 0 && _int(r['user_active']) == 1) _int(r['user_id']),
  };
  return {
    'cond_grant_rows': q1?.rows.length ?? 0,
    'cond_effective_rows': (q1?.rows ?? const <Map<String, Object?>>[]).where((r) => r['effective_state'] == 'conditional').length,
    'cond_users': condUsers.length,
    'cond_users_active': condActive.length,
    'cond_codes': q2?.rows.length ?? 0,
    'cond_critical_codes': (q2?.rows ?? const <Map<String, Object?>>[]).where((r) => _int(r['is_critical_financial']) == 1).length,
    'individual_grants': rows('individual_grants_vs_role'),
    'individual_deviations': deviating,
    'active_users': rows('active_users_effective'),
    'reps': rows('reps_resources'),
    'rep_doc_groups_90d': rows('reps_cloud_docs_90d'),
    'critical_holder_rows': q7?.rows.length ?? 0,
    'critical_holder_users': criticalHolders.length,
    'unavailable_sections': sections.where((s) => !s.available).length,
  };
}

String _cell(Object? v) {
  if (v == null) return '';
  return '$v'.replaceAll('\r', ' ').replaceAll('\n', ' ');
}

String _mdCell(Object? v) => _cell(v).replaceAll('|', r'\|');

String _csvCell(Object? v) {
  final s = _cell(v);
  return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// CSV بصيغة طويلة (يفتحه Excel كجدول محوري): section,row,field,value. صفوف الأقسام غير المتاحة: row=0 field=error.
String renderCsv(List<SectionResult> sections, Map<String, int> counts) {
  final b = StringBuffer('section,row,field,value\n');
  for (final e in counts.entries) {
    b.writeln('summary,0,${_csvCell(e.key)},${e.value}');
  }
  for (final s in sections) {
    if (!s.available) {
      b.writeln('${_csvCell(s.query.name)},0,error,${_csvCell(s.error)}');
      continue;
    }
    for (var i = 0; i < s.rows.length; i++) {
      for (final c in s.columns) {
        b.writeln('${_csvCell(s.query.name)},${i + 1},${_csvCell(c)},${_csvCell(s.rows[i][c])}');
      }
    }
  }
  return b.toString();
}

String renderMarkdown(List<SectionResult> sections, Map<String, int> counts, {required Map<String, Object?> meta}) {
  final b = StringBuffer()
    ..writeln('# تقرير صلاحيات PicPos (قراءة فقط)')
    ..writeln()
    ..writeln('أساس تقرير «قبل/بعد» لإصلاح المنح المشروط. لم يُكتب شيء في قاعدتك؛ هذا الملف نسخة قراءة فقط.')
    ..writeln()
    ..writeln('- أُنشئ (UTC): ${meta['generatedAtUtc']}')
    ..writeln('- ملف القاعدة: `${meta['dbFile']}`  | user_version=${meta['userVersion']}')
    ..writeln('- ملف القاعدة لم يتغيّر أثناء القراءة (SHA-256 قبل = بعد): ${meta['sourceUnchanged'] == true ? 'نعم' : 'لا'}')
    ..writeln()
    ..writeln('## الأعداد (يمكن إرسالها للشركة دون أسماء)')
    ..writeln()
    ..writeln('| البند | العدد |')
    ..writeln('|---|---|');
  for (final e in counts.entries) {
    b.writeln('| `${e.key}` | ${e.value} |');
  }
  b
    ..writeln()
    ..writeln('> الأقسام التالية تحوي معرّفات دخول المستخدمين (`username`) ومعرّفات المندوبين. لا تُرسلها خارج الشركة دون موافقتك.');
  for (final s in sections) {
    b
      ..writeln()
      ..writeln('## ${s.query.id}: ${s.query.name}')
      ..writeln()
      ..writeln(s.query.title.replaceFirst(RegExp(r'^Q\d+\s+[a-z0-9_]+\s*:?\s*'), ''))
      ..writeln();
    if (!s.available) {
      b.writeln('**غير متاح في هذه القاعدة:** ${_mdCell(s.error)}');
      continue;
    }
    if (s.droppedColumns.isNotEmpty) {
      b.writeln('حُذفت أعمدة حساسة من المخرجات: ${s.droppedColumns.map((c) => '`$c`').join('، ')}');
      b.writeln();
    }
    if (s.rows.isEmpty) {
      b.writeln('لا صفوف.');
      continue;
    }
    b
      ..writeln('| ${s.columns.join(' | ')} |')
      ..writeln('|${List.filled(s.columns.length, '---').join('|')}|');
    for (final r in s.rows) {
      b.writeln('| ${[for (final c in s.columns) _mdCell(r[c])].join(' | ')} |');
    }
  }
  return b.toString();
}

String _fileSha(File f) => sha256.convert(f.readAsBytesSync()).toString();

bool _isInside(String child, String parent) {
  final c = child.replaceAll('/', r'\').toLowerCase();
  var p = parent.replaceAll('/', r'\').toLowerCase();
  if (!p.endsWith(r'\')) p = '$p\\';
  return c == p.substring(0, p.length - 1) || c.startsWith(p);
}

String _defaultOutDir(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'D:\\qa\\owner_reports\\${now.year}-${two(now.month)}-${two(now.day)}';
}

String _defaultSqlFile() {
  final script = File.fromUri(Platform.script);
  return '${script.parent.path}${Platform.pathSeparator}queries${Platform.pathSeparator}permissions_baseline.sql';
}

/// `--db <ملف> [--out-dir <مجلد>] [--sql-file <ملف>] [--force]`. المفتاح من QA_SQLCIPHER_KEY.
/// رموز الخروج: 0 نجاح، 1 استعمال، 2 مفتاح/محرّك، 3 ملف/مسار، 4 تغيّر الملف الأصل أثناء القراءة.
Future<int> runPermissionsReport(List<String> args, Map<String, String> env, {DateTime? now, void Function(String)? log}) async {
  void say(String s) => (log ?? print)(s);
  // يقبل `--db <v>` و`--db=<v>`: المشغّل PowerShell يلتهم `--db` المنفردة كاختصار -Debug، فيمرّر `--db=<v>`.
  String? opt(String n) {
    for (final a in args) {
      if (a.startsWith('$n=')) return a.substring(n.length + 1);
    }
    final i = args.indexOf(n);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final dbPath = opt('--db');
  if (dbPath == null) {
    stderr.writeln('usage: --db <work\\picpos_unified.db> [--out-dir <dir>] [--sql-file <file>] [--force]  (QA_SQLCIPHER_KEY مطلوب)');
    return 1;
  }
  Directory? tmp;
  try {
    final clock = now ?? DateTime.now();
    final db = File(dbPath);
    requireLabPath(db);
    if (!db.existsSync()) throw OwnerDbException('ملف القاعدة غير موجود: $dbPath', code: 3);

    final outDir = Directory(opt('--out-dir') ?? _defaultOutDir(clock));
    final outAbs = outDir.absolute.path;
    final dbDir = db.absolute.parent.path;
    // لا كتابة داخل مجلد البيانات (مجلد القاعدة) ولا داخل original\ ولا في موضع القاعدة نفسه.
    if (_isInside(outAbs, dbDir) || _isInside(dbDir, outAbs) || outAbs.toLowerCase().contains(r'\original')) {
      throw OwnerDbException('رُفض مجلد المخرجات: لا كتابة داخل مجلد القاعدة أو original: $outAbs', code: 3);
    }
    final md = File('$outAbs${Platform.pathSeparator}permissions_report.md');
    final csv = File('$outAbs${Platform.pathSeparator}permissions_report.csv');
    if ((md.existsSync() || csv.existsSync()) && !args.contains('--force')) {
      throw OwnerDbException('ملفات التقرير موجودة (لا كتابة فوقها دون --force): $outAbs', code: 3);
    }

    final sqlFile = File(opt('--sql-file') ?? _defaultSqlFile());
    if (!sqlFile.existsSync()) throw OwnerDbException('ملف الاستعلامات غير موجود: ${sqlFile.path}', code: 3);
    final queries = parseReportQueries(sqlFile.readAsStringSync());
    for (final q in queries) {
      if (!isAllowedInspectQuery(q.sql)) {
        throw OwnerDbException('رُفض استعلام غير SELECT/WITH في ${q.id}', code: 3);
      }
    }
    final candidates = await resolveKeyCandidates(env['QA_SQLCIPHER_KEY'], db);

    final wal = File('$dbPath-wal');
    final shm = File('$dbPath-shm');
    final shaBefore = {'db': _fileSha(db), if (wal.existsSync()) 'wal': _fileSha(wal)};
    // نسخة مؤقتة شقيقة لمجلد work (لا داخله): فتح WAL ثم الإغلاق يدمجه في النسخة فلا نلمس work.
    final parent = db.absolute.parent.parent.path;
    tmp = Directory('$parent${Platform.pathSeparator}.permreport_tmp_${DateTime.now().microsecondsSinceEpoch}')
      ..createSync(recursive: true);
    final copy = File('${tmp.path}${Platform.pathSeparator}${db.uri.pathSegments.last}');
    db.copySync(copy.path);
    if (wal.existsSync()) wal.copySync('${copy.path}-wal');
    if (shm.existsSync()) shm.copySync('${copy.path}-shm');

    final opened = await openOwnerDb(copy, candidates);
    final List<SectionResult> sections;
    final int userVersion;
    try {
      sections = await collectPermissionsReport(opened.select, queries);
      userVersion = opened.userVersion;
    } finally {
      await opened.close();
    }
    final shaAfter = {'db': _fileSha(db), if (wal.existsSync()) 'wal': _fileSha(wal)};
    final unchanged = shaBefore.length == shaAfter.length && shaBefore.entries.every((e) => shaAfter[e.key] == e.value);
    final counts = summarizeCounts(sections);
    final meta = {
      'tool': 'tool/owner_db/permissions_report.dart',
      'toolVersion': _toolVersion,
      'generatedAtUtc': clock.toUtc().toIso8601String(),
      'dbFile': db.uri.pathSegments.last,
      'userVersion': userVersion,
      'sourceUnchanged': unchanged,
    };
    outDir.createSync(recursive: true);
    md.writeAsStringSync(renderMarkdown(sections, counts, meta: meta), encoding: utf8);
    csv.writeAsStringSync(renderCsv(sections, counts), encoding: utf8);
    say('PERMISSIONS REPORT OK: ${counts.entries.map((e) => '${e.key}=${e.value}').join(' ')} out=$outAbs');
    if (!unchanged) {
      stderr.writeln('الملف الأصل تغيّر أثناء القراءة (SHA-256 قبل != بعد).');
      return 4;
    }
    return 0;
  } on OwnerDbException catch (e) {
    stderr.writeln('رُفض التشغيل: ${e.message}');
    return e.code;
  } on FileSystemException catch (e) {
    stderr.writeln('ملف: ${e.message} ${e.path ?? ''}');
    return 3;
  } finally {
    if (tmp != null) {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}

Future<void> main(List<String> args) async {
  exitCode = await runPermissionsReport(args, Platform.environment);
}
