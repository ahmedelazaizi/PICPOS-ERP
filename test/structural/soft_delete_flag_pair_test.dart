// DEFECT-104: الجداول التي فيها is_deleted بجوار deleted_at لا يُكتب فيها deleted_at وحده في lib/**.
// أرصدة الحسابات والتقارير تقرأ is_deleted (القيد المحتسَب = is_posted AND NOT is_deleted)؛ كتابة deleted_at وحدها تبقي
// القيد/الفاتورة محتسَبة. الفحص نصّي على:
//   (أ) جمل `UPDATE <جدول> SET … deleted_at = <غير NULL> …` (اسم حرفي من الجداول المعنية، أو متغيّر `$t` فيُطلب أن تمرّ بـ
//       softDeleteSetClause أو تذكر is_deleted)،
//   (ب) استدعاءات `XxxCompanion(…deletedAt: Value(<غير null>)…)` لأصناف الجداول المعنية بلا `isDeleted:`.
// الجداول المعنية تُشتقّ من lib/data/database/tables (لا قائمة مكتوبة يدوياً) ويُقارَن بها kIsDeletedTables.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/soft_delete_flag.dart';

/// استثناءات (ملف → سبب). الجدول فيها متغيّر لكن قيمه جداول لا يوجد فيها is_deleted أصلاً.
const _dynamicTableAllow = <String, String>{
  'lib/data/database/daos/hr_employee_file_dao.dart':
      r'UPDATE $table: جداول ملف الموظف (hr_*) — ليس فيها عمود is_deleted',
  'lib/data/database/daos/hr_payroll_dao.dart': r'UPDATE $table: جداول رواتب hr_* — ليس فيها عمود is_deleted',
};

String _snake(String s) => s.replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '_${m[1]}').toLowerCase();

/// (اسم الجدول، اسم صنف الـCompanion) لكل جدول Drift فيه `isDeleted`.
List<(String, String)> _schemaIsDeletedTables() {
  final out = <(String, String)>[];
  for (final f in Directory('lib/data/database/tables').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    final src = f.readAsStringSync();
    final starts = RegExp(r'class\s+(\w+)\s+extends\s+Table\b').allMatches(src).toList();
    for (var i = 0; i < starts.length; i++) {
      final end = i + 1 < starts.length ? starts[i + 1].start : src.length;
      final body = src.substring(starts[i].start, end);
      if (!RegExp(r'BoolColumn\s+get\s+isDeleted\b').hasMatch(body)) continue;
      final cls = starts[i].group(1)!;
      final named = RegExp(r"tableName\s*=>\s*'(\w+)'").firstMatch(body)?.group(1);
      out.add((named ?? _snake(cls), '${cls}Companion'));
    }
  }
  return out;
}

Iterable<File> _libDart() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'));

String _rel(File f) => f.path.replaceAll('\\', '/');

int _lineOf(String src, int offset) => '\n'.allMatches(src.substring(0, offset)).length + 1;

/// نص الاستدعاء من «(» عند [open] حتى «)» المطابقة (يتجاهل ما داخل النصوص).
String _balanced(String src, int open) {
  var depth = 0;
  String? quote;
  for (var i = open; i < src.length; i++) {
    final c = src[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
      if (depth == 0) return src.substring(open, i + 1);
    }
  }
  return src.substring(open);
}

void main() {
  final tables = _schemaIsDeletedTables();
  final names = {for (final t in tables) t.$1};

  test('الجداول ذات is_deleted في المخطط = kIsDeletedTables (المستعملة في المعالجات)', () {
    expect(names, kIsDeletedTables, reason: 'جدول جديد فيه is_deleted يجب أن يُضاف إلى kIsDeletedTables (soft_delete_flag.dart)');
    expect(names, containsAll(['journal_entries', 'sales_invoices', 'purchase_invoices', 'payments', 'purchase_returns']));
  });

  test('لا UPDATE خام يكتب deleted_at دون is_deleted على جدول فيه is_deleted', () {
    final bad = <String>[];
    final re = RegExp(r'UPDATE\s+(\$\{?\w+\}?|\w+)\s+SET\b', caseSensitive: false);
    for (final f in _libDart()) {
      final src = f.readAsStringSync();
      final rel = _rel(f);
      for (final m in re.allMatches(src)) {
        final tbl = m.group(1)!;
        final tail = src.substring(m.end, (m.end + 700).clamp(0, src.length));
        final w = RegExp(r'\bWHERE\b', caseSensitive: false).firstMatch(tail);
        final clause = w == null ? tail : tail.substring(0, w.start);
        if (!RegExp(r'\bdeleted_at\s*=\s*(?!NULL\b)', caseSensitive: false).hasMatch(clause)) continue;
        final dynamicTable = tbl.startsWith(r'$');
        if (!dynamicTable && !names.contains(tbl)) continue;
        if (clause.contains('is_deleted') || clause.contains('softDeleteSetClause')) continue;
        if (dynamicTable && _dynamicTableAllow.containsKey(rel)) continue;
        bad.add('$rel:${_lineOf(src, m.start)} UPDATE $tbl SET … deleted_at بلا is_deleted');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('لا Companion لجدول فيه is_deleted يضبط deletedAt بقيمة دون isDeleted', () {
    final bad = <String>[];
    final re = RegExp('(${tables.map((t) => t.$2).join('|')})\\s*\\(');
    for (final f in _libDart()) {
      final src = f.readAsStringSync();
      final rel = _rel(f);
      for (final m in re.allMatches(src)) {
        final call = _balanced(src, m.end - 1);
        if (!RegExp(r'\bdeletedAt\s*:\s*(?:const\s+)?Value\((?!null\))').hasMatch(call)) continue;
        if (RegExp(r'\bisDeleted\s*:').hasMatch(call)) continue;
        bad.add('$rel:${_lineOf(src, m.start)} ${m.group(1)}(deletedAt: …) بلا isDeleted');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('القدرة على الفشل: الماسحان يلتقطان نصاً مخالفاً', () {
    const sql = "UPDATE journal_entries SET deleted_at = ? WHERE id = ?";
    final re = RegExp(r'UPDATE\s+(\$\{?\w+\}?|\w+)\s+SET\b', caseSensitive: false);
    final m = re.firstMatch(sql)!;
    expect(names.contains(m.group(1)), isTrue);
    expect(RegExp(r'\bdeleted_at\s*=\s*(?!NULL\b)').hasMatch(sql.substring(m.end)), isTrue);
    const call = 'JournalEntriesCompanion(deletedAt: Value(now))';
    expect(RegExp(r'\bdeletedAt\s*:\s*(?:const\s+)?Value\((?!null\))').hasMatch(_balanced(call, call.indexOf('('))), isTrue);
    expect(RegExp(r'\bisDeleted\s*:').hasMatch(_balanced(call, call.indexOf('('))), isFalse);
  });
}
