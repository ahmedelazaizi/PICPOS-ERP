// حارس بنيوي: أي كاتب جديد على سطور القيود (journal_entry_lines) أو على حالة القيد (is_posted/is_deleted
// في journal_entries) أو يحذف القيود، **يجب** أن تستدعي دالتُه إعادةَ حساب أرصدة الحسابات
// (recomputeAccountBalances / recalculateBalancesForAccounts / _markLedgerDirty + _flushLedgerDirty)
// أو يُدرَج صراحةً في قائمة الاستثناءات أدناه **بسبب مكتوب**.
//
// لماذا: accounts.balance قيمة مخزَّنة؛ كاتب ينسى إعادة الحساب يتركها خاطئة إلى الأبد (G1 delta_pull،
// G2 إحياء الورقة التجارية، G3 التفريغ — .agents/qa/balance_accumulation_design.md). وبدون هذا الحارس
// يتحوّل أي انحراف صامت إلى انحراف دائم لو اعتُمد التراكمي لاحقاً (الخطوة ب).
//
// الطريقة (نمط journal_balance_single_rule_test): بحث نصي في lib/** بلا أسطر التعليق، والمنطقة المفحوصة هي
// «العضو المحيط» (من سطر تصريحه بإزاحة 0/2 إلى سطر الإغلاق بالإزاحة نفسها). مرساة مزروعة تثبت أن الحارس يفشل.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// أنماط الكتابة (بعد حذف أسطر التعليق).
final List<RegExp> _writerPatterns = [
  // SQL خام على سطور القيود: أي كتابة.
  RegExp(r'''(insert\s+(or\s+\w+\s+)?into|delete\s+from|update)\s+"?journal_entry_lines\b''', caseSensitive: false),
  // Drift على سطور القيود.
  RegExp(r'\b(into|update|delete|insert|insertAll|insertOnConflictUpdate|replace|write)\(\s*(\w+\.)?journalEntryLines\b'),
  // حذف/إدراج رؤوس القيود (حذف الرأس يُسقط سطوره بالـFK؛ والإدراج بـREPLACE يستبدل).
  RegExp(r'''(insert\s+or\s+replace\s+into|delete\s+from)\s+"?journal_entries\b''', caseSensitive: false),
  RegExp(r'\bdelete\(\s*(\w+\.)?journalEntries\b'),
  // تغيير حالة القيد: SQL خام (is_posted / is_deleted داخل SET) أو Companion فيه isPosted/isDeleted.
  RegExp(r'''update\s+"?journal_entries\s+set\b(?:(?!\bwhere\b)[\s\S]){0,400}?\b(is_posted|is_deleted)\s*=''', caseSensitive: false),
  RegExp(r'\bupdate\(\s*(\w+\.)?journalEntries\b[\s\S]{0,500}?\b(isPosted|isDeleted)\s*:'),
  RegExp(r'\bupdate\(\s*(\w+\.)?journalEntries\b[\s\S]{0,500}?\bwrite\(\s*(const\s+)?JournalEntriesCompanion\([\s\S]{0,200}?\b(isPosted|isDeleted)\b'),
  // إدراج/استبدال رأس بأعلام (insertOnConflictUpdate يحدّث الحالة لقيد موجود).
  RegExp(r'\binto\(\s*(\w+\.)?journalEntries\s*\)\s*\.insertOnConflictUpdate'),
];

/// علامات استدعاء إعادة الحساب المقبولة داخل العضو نفسه.
const List<String> _recomputeMarkers = [
  'recomputeAccountBalances(',
  'recalculateBalancesForAccounts(',
  '_markLedgerDirty(',
  '_flushLedgerDirty(',
];

/// «ملف#عضو» ← السبب المكتوب لعدم استدعاء إعادة الحساب في العضو نفسه.
/// كل إدخال هنا دَين: لا تُضف إلا بسبب، ولا تُضعف ما فيها.
const Map<String, String> _exceptions = {
  'lib/data/database/daos/accounting_cost_center_repair_dao.dart#remediateHistoricalCostCenters':
      'يكتب cost_center_id وحده على السطور؛ لا يغيّر الحساب ولا مبلغاً ولا حالة القيد فلا يتغيّر أي رصيد.',
  'lib/data/database/daos/accounting_cost_center_repair_dao.dart#repairBranchCostCenterAttribution':
      'يكتب cost_center_id/branch_id وحدهما؛ لا أثر على أرصدة الحسابات.',
  'lib/data/database/daos/accounting_dao_writes.dart#createDraftJournalEntry':
      'يكتب is_posted=false على مسودة أنشأها createJournalEntry(asDraft: true) وهي لم تُحتسَب قط؛ لا أثر على الأرصدة.',
  'lib/data/database/migrations/epoch_3_v081_v093.dart#_migrateEpoch3V081ToV093':
      'ترحيل إعادة بناء جدول (نسخ الصفوف كما هي بين جدولين) داخل الترقية؛ لا يغيّر ما يُحتسَب. مغطّى باختبارات migration_*.',
  'lib/services/delta_pull_journal_soft_delete.dart#_markJournalEntrySoftDeleted':
      'مساعد وحيد المستدعي _applyJournalEntrySoftDelete الذي يعيد الحساب بـJournalSyncStrategy.recalculateBalancesForAccounts '
          'مباشرةً بعده (اختبار G1 في ledger_balance_gaps_test وfs10_journal_soft_delete_sync_test).',
  'lib/services/sync/strategies/journal_sync_strategy.dart#_syncSingleEntry':
      'يُرجع الحسابات الممسوسة إلى syncFromJson الذي يستدعي recalculateBalancesForAccounts عليها جميعاً بعد الدفعة.',
};

String _code(String path) => [
      for (final line in File(path).readAsStringSync().split('\n'))
        if (!line.trimLeft().startsWith('//')) line.replaceAll('\r', ''),
    ].join('\n');

int _indent(String l) => l.length - l.trimLeft().length;

/// يعيد (اسم العضو، نصّ منطقته) المحيط بالموضع [at] من [src].
(String, String) _enclosing(String src, int at) {
  final lines = src.split('\n');
  var pos = 0;
  var lineNo = 0;
  for (; lineNo < lines.length; lineNo++) {
    if (pos + lines[lineNo].length >= at) break;
    pos += lines[lineNo].length + 1;
  }
  bool isDeclStart(String l) {
    final t = l.trim();
    return t.isNotEmpty && !t.startsWith('}') && !t.startsWith(')') && !t.startsWith('@') && !t.startsWith('///') && !t.startsWith('//');
  }

  // أقرب تصريح بإزاحة 0؛ إن كان class/extension/mixin فالعضو هو أقرب تصريح بإزاحة 2.
  var top = lineNo;
  while (top > 0 && !(isDeclStart(lines[top]) && _indent(lines[top]) == 0)) {
    top--;
  }
  var start = top;
  final topText = lines[top].trimLeft();
  if (RegExp(r'^(abstract\s+)?(class|extension|mixin|enum)\b').hasMatch(topText)) {
    start = lineNo;
    while (start > top && !(isDeclStart(lines[start]) && _indent(lines[start]) == 2)) {
      start--;
    }
  }
  final ind = _indent(lines[start]);
  var end = start + 1;
  // سطر مثل }) async { أو ) { بإزاحة العضو يُغلق قائمة وسائطه لا جسمه.
  bool continuesDecl(String l) => RegExp(r'^\s*(\}\s*\)|\))').hasMatch(l);
  while (end < lines.length && (lines[end].trim().isEmpty || _indent(lines[end]) > ind || continuesDecl(lines[end]))) {
    end++;
  }
  if (end < lines.length && lines[end].trimLeft().startsWith('}')) end++;
  final name = RegExp(r'\b(\w+)\s*(<[^>]*>)?\s*\(').firstMatch(lines[start])?.group(1) ?? lines[start].trim();
  return (name, lines.sublist(start, end.clamp(start + 1, lines.length)).join('\n'));
}

/// المخالفون: «ملف#عضو» لكل كاتب لا يستدعي إعادة الحساب في عضوه.
Set<String> offendersIn(String path, String src) {
  final out = <String>{};
  for (final p in _writerPatterns) {
    for (final m in p.allMatches(src)) {
      final (name, region) = _enclosing(src, m.start);
      if (_recomputeMarkers.any(region.contains)) continue;
      out.add('$path#$name');
    }
  }
  return out;
}

void main() {
  test('مرساة — الحارس قادر على الفشل: كاتب مزروع بلا إعادة حساب يُلتقط، ومعه الاستدعاء يمرّ', () {
    const bad = '''
extension Foo on AppDatabase {
  Future<void> sneaky(int id) async {
    await customStatement('DELETE FROM journal_entry_lines WHERE entry_id = ?', [id]);
  }

  Future<void> sneaky2(int id) async {
    await (update(journalEntries)..where((e) => e.id.equals(id)))
        .write(const JournalEntriesCompanion(isDeleted: Value(false)));
  }

  Future<void> sneaky3(int id) async {
    await customStatement('UPDATE journal_entries SET is_posted = 1 WHERE id = ?', [id]);
  }

  Future<void> ok(int id) async {
    await customStatement('DELETE FROM journal_entry_lines WHERE entry_id = ?', [id]);
    await recomputeAccountBalances({1});
  }
}
''';
    expect(offendersIn('x.dart', bad), {'x.dart#sneaky', 'x.dart#sneaky2', 'x.dart#sneaky3'});
    for (final p in _writerPatterns.take(1)) {
      expect(p.hasMatch("'insert or replace into journal_entry_lines (a) values (?)'"), isTrue);
    }
  });

  test('كل كتّاب سطور القيود/حالتها في lib يعيدون حساب الأرصدة أو لهم استثناء مكتوب بسبب', () {
    final found = <String>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      found.addAll(offendersIn(path, _code(f.path)));
    }
    final unexplained = found.difference(_exceptions.keys.toSet());
    expect(unexplained, isEmpty,
        reason: 'كاتب جديد على journal_entry_lines/is_posted/is_deleted بلا recomputeAccountBalances: $unexplained. '
            'استدعِ recomputeAccountBalances للحسابات الممسوسة (قديمها وجديدها) أو أضف استثناءً مكتوباً بسبب في _exceptions.');
    final stale = _exceptions.keys.toSet().difference(found);
    expect(stale, isEmpty, reason: 'استثناءات لم يعد لها كاتب (احذفها): $stale');
    for (final e in _exceptions.entries) {
      expect(e.value.trim().length, greaterThan(20), reason: 'استثناء ${e.key} بلا سبب مكتوب');
    }
  });
}
