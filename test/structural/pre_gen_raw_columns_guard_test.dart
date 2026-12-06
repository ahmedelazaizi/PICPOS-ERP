// حارس ما قبل توليد 202: عقد الأعمدة والجداول الخام
// (`.agents/qa/schema_202_design_v9.md` §3 و§4، والملف
// `tool/data/raw_columns_expected.txt`).
//
// القاعدة: ما أُضيف خاماً يبقى خاماً. إعلانه لاحقاً في صنف Drift يجعل
// التنصيبة الجديدة تُنشئه من الصنف ثم تفشل خطوة `ADD COLUMN` الخام أو
// تُخفي التكرار، فيتكرر خطأ «عمود مكرر» (v8 §3-د-3).
//
// يقرأ نص المصدر لا قاعدة بيانات: يعمل قبل build_runner وبعده، ولا يحتاج
// `database.g.dart` متزامناً.
//
// تحديث `raw_columns_expected.txt` قرارٌ مراجَع (نافذة التوليد أو موجة
// الفوترة)، لا علاجٌ لاختبار أحمر.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _contractPath = 'tool/data/raw_columns_expected.txt';
const _tablesDir = 'lib/data/database/tables';

const _kinds = {
  'raw',
  'raw-planned',
  'raw-to-drift-202',
  'drift-202',
  'raw-table',
};

class _Entry {
  _Entry(this.kind, this.table, this.column, this.lineNo);
  final String kind;
  final String table;
  final String column;
  final int lineNo;
  String get id => '$table.$column ($kind, line $lineNo)';
}

/// Drift's default SQL name for a Dart identifier (ReCase snake_case).
String _snake(String s) => s
    .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}')
    .replaceAllMapped(
        RegExp(r'([A-Z])([A-Z][a-z])'), (m) => '${m[1]}_${m[2]}')
    .toLowerCase();

String _read(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');

/// SQL table name → declared SQL column names, from every
/// `class X extends Table` under lib/data/database/tables.
Map<String, Set<String>> _driftColumns() {
  final classRe = RegExp(r'class (\w+) extends Table\b');
  final getterRe = RegExp(
      r'\b\w*Column(?:<\w+>)?\s+get\s+(\w+)\s*=>([\s\S]*?)\(\)\s*;');
  final namedRe = RegExp(r"\.named\('(\w+)'\)");
  final out = <String, Set<String>>{};
  final files = Directory(_tablesDir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final f in files) {
    final text = _read(f);
    final classes = classRe.allMatches(text).toList();
    for (var i = 0; i < classes.length; i++) {
      final start = classes[i].start;
      final end = i + 1 < classes.length ? classes[i + 1].start : text.length;
      final body = text.substring(start, end);
      final cols = <String>{};
      for (final g in getterRe.allMatches(body)) {
        final named = namedRe.firstMatch(g[2]!);
        cols.add(named != null ? named[1]! : _snake(g[1]!));
      }
      out[_snake(classes[i][1]!)] = cols;
    }
  }
  return out;
}

/// Every non-generated Dart file under lib/ (text, LF).
Map<String, String> _libSources() {
  final out = <String, String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    final p = f.path.replaceAll('\\', '/');
    if (!p.endsWith('.dart') || p.endsWith('.g.dart')) continue;
    out[p] = _read(f);
  }
  return out;
}

/// Raw DDL for [table].[column] somewhere in lib/: either a literal
/// `ALTER TABLE t ADD COLUMN [IF NOT EXISTS] c` on one line, or a
/// `'c <TYPE>'` column-definition string in a file that names the table
/// (the loop form `ADD COLUMN $column`).
bool _hasRawDdl(Map<String, String> src, String table, String column) {
  final literal = RegExp(
      'ALTER TABLE $table ADD COLUMN (IF NOT EXISTS )?$column\\b',
      caseSensitive: false);
  final defn = RegExp(
      "['\"]$column (INTEGER|TEXT|REAL|BIGINT|NUMERIC|BOOLEAN)\\b");
  for (final text in src.values) {
    if (literal.hasMatch(text)) return true;
    if (text.contains(table) && text.contains('ADD COLUMN') &&
        defn.hasMatch(text)) {
      return true;
    }
  }
  return false;
}

List<_Entry> _contract() {
  final file = File(_contractPath);
  expect(file.existsSync(), isTrue, reason: '$_contractPath is missing');
  final lines = _read(file).split('\n');
  final out = <_Entry>[];
  for (var i = 0; i < lines.length; i++) {
    final t = lines[i].trim();
    if (t.isEmpty || t.startsWith('#')) continue;
    final p = t.split('|');
    expect(p.length, greaterThanOrEqualTo(3),
        reason: '$_contractPath:${i + 1}: expected kind|table|column|source');
    out.add(_Entry(p[0].trim(), p[1].trim(), p[2].trim(), i + 1));
  }
  return out;
}

void main() {
  late List<_Entry> entries;
  late Map<String, Set<String>> drift;
  late Map<String, String> src;
  setUpAll(() {
    entries = _contract();
    drift = _driftColumns();
    src = _libSources();
  });

  test('contract file is well-formed (known kinds, no duplicates)', () {
    final unknown = entries.where((e) => !_kinds.contains(e.kind)).toList();
    expect(unknown.map((e) => e.id), isEmpty);
    final keys = entries.map((e) => '${e.table}.${e.column}').toList();
    expect(keys.toSet().length, keys.length, reason: 'duplicate entry');
    // E-invoicing raw columns: the study's ten + the passport kept internally
    // (accountant reply billing_answers2.txt:9) = 11.
    expect(entries.where((e) => e.kind == 'raw-planned').length, 11,
        reason: 'e-invoicing raw columns: study 10 + passport = 11');
    // v8 §3-ب: 23 raw tables at release 202.
    expect(entries.where((e) => e.kind == 'raw-table').length, 23);
  });

  test('the Drift model was parsed (165 table classes before generation)',
      () {
    // Sanity only; the exact count is pinned by pre_gen_schema_baseline_test.
    expect(drift.length, greaterThanOrEqualTo(165));
    expect(drift['journal_entry_lines'], contains('cost_center_id'));
    expect(drift['products'], contains('weight_unit'));
  });

  test('column entries name an existing Drift table', () {
    final missing = entries
        .where((e) => e.kind != 'raw-table' && !drift.containsKey(e.table))
        .map((e) => e.id)
        .toList();
    expect(missing, isEmpty,
        reason: 'a raw column must sit on a Drift table; fix the contract');
  });

  test('raw / raw-planned columns are NOT declared in any Drift class', () {
    final declared = entries
        .where((e) => e.kind == 'raw' || e.kind == 'raw-planned')
        .where((e) => drift[e.table]?.contains(e.column) ?? false)
        .map((e) => e.id)
        .toList();
    expect(declared, isEmpty,
        reason: 'raw columns stay raw (v9 §3-ج). Declaring one in Drift '
            'needs an owner decision and a schema-version step.');
  });

  test('raw columns that exist today still have their raw DDL in lib/', () {
    final lost = entries
        .where((e) => e.kind == 'raw' || e.kind == 'raw-to-drift-202')
        .where((e) => !_hasRawDdl(src, e.table, e.column))
        .map((e) => e.id)
        .toList();
    expect(lost, isEmpty,
        reason: 'the contract says these exist raw; the DDL is gone or moved');
  });

  test('raw-to-drift-202 columns are not declared before the window', () {
    final early = entries
        .where((e) => e.kind == 'raw-to-drift-202')
        .where((e) => drift[e.table]?.contains(e.column) ?? false)
        .map((e) => e.id)
        .toList();
    expect(early, isEmpty,
        reason: 'declared only inside the generation window (then remove '
            'the line from $_contractPath on purpose)');
  });

  test('drift-202 columns: not declared yet and never added raw', () {
    for (final e in entries.where((e) => e.kind == 'drift-202')) {
      expect(drift[e.table]?.contains(e.column) ?? false, isFalse,
          reason: '${e.id}: belongs to the single generation window');
      final rawAdd = RegExp(
          'ALTER TABLE ${e.table}\\b[^\\n]*ADD COLUMN[^\\n]*\\b${e.column}\\b',
          caseSensitive: false);
      final hits = src.entries
          .where((s) => rawAdd.hasMatch(s.value))
          .map((s) => s.key)
          .toList();
      expect(hits, isEmpty,
          reason: '${e.id}: a raw ADD COLUMN before the window would collide '
              'with the Drift column (duplicate column on upgrade)');
    }
  });

  test('raw tables have no Drift class', () {
    final clash = entries
        .where((e) => e.kind == 'raw-table' && drift.containsKey(e.table))
        .map((e) => e.id)
        .toList();
    expect(clash, isEmpty,
        reason: 'v8 §3-ب: these tables are raw (no build_runner)');
  });
}
