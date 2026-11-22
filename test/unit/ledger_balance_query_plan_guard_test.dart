// حارس خطة استعلام الجمع الجديد (أ٢): يلتقط جمل SELECT التي ينفّذها ledgerBalancesFor (الصيغة السريعة)
// ويشغّل EXPLAIN QUERY PLAN عليها، ويفشل عند أي SCAN على journal_entry_lines أو journal_entries،
// ويشترط COVERING INDEX idx_journal_entry_lines_account_amounts لجزء «كل السطور».
// ويثبت قدرته على الفشل: بعد DROP للفهرس تظهر خطة غير مغطّاة.
// المرجع: .agents/qa/balance_accumulation_design.md §3.4-أ.
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

class _Recorder extends QueryInterceptor {
  final selects = <(String, List<Object?>)>[];
  bool on = false;
  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor e, String statement, List<Object?> args) {
    if (on) selects.add((statement, List<Object?>.of(args)));
    return e.runSelect(statement, args);
  }
}

Future<List<String>> _plan(AppDatabase db, String sql, List<Object?> args) async => [
      for (final r in await db.customSelect('EXPLAIN QUERY PLAN $sql', variables: [for (final a in args) Variable(a)]).get())
        r.data['detail'] as String
    ];

final _scan = RegExp(r'^SCAN (jel|journal_entry_lines|journal_entries|je)\b');

void main() {
  late _Recorder rec;
  late AppDatabase db;
  late List<int> acc;

  setUp(() async {
    debugForceLegacyLedgerSum = false;
    rec = _Recorder();
    db = AppDatabase.withExecutor(NativeDatabase.memory(setup: (d) => d.execute('PRAGMA foreign_keys = ON;')).interceptWith(rec));
    await db.customSelect('SELECT 1').get(); // الإقلاع (يشمل ensureHotPathIndexes)
    acc = [for (final a in (await db.select(db.accounts).get()).take(6)) a.id];
    await db.customStatement(
        'INSERT INTO journal_entries (entry_number, entry_date, global_id, is_posted, is_deleted) '
        'WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM c WHERE i < 4000) '
        "SELECT 'JE-' || i, 1735689600, 'je-' || i, i % 50 <> 0, i % 97 = 0 FROM c");
    for (var k = 0; k < acc.length; k++) {
      await db.customStatement(
          'INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) SELECT id, ?, 1.5, 0 FROM journal_entries WHERE id % 6 = ?',
          [acc[k], k]);
    }
    expect(await db.refreshLedgerFastSumFlag(), isTrue);
  });
  tearDown(() => db.close());

  Future<List<(String, List<Object?>)>> capture() async {
    rec
      ..selects.clear()
      ..on = true;
    await db.ledgerBalancesFor({acc[0], acc[1], acc[2]});
    rec.on = false;
    // الحارس المدمج (الإقلاع المؤجَّل) قد يعمل في الخلفية بقائمة كل الحسابات؛ جمل هذا الاستدعاء بثلاثة معرّفات فقط.
    return rec.selects.where((s) => s.$1.contains('journal_entry_lines') && s.$2.length == 3).toList();
  }

  test('الصيغة السريعة: COVERING INDEX وبلا SCAN على سطور القيود ولا رؤوسها', () async {
    final stmts = await capture();
    expect(stmts.length, 2, reason: 'استعلاما كل السطور وغير المحتسَب: ${stmts.map((s) => s.$1).join('\n')}');
    final allPlan = await _plan(db, stmts[0].$1, stmts[0].$2);
    expect(allPlan.any((d) => d.contains('USING COVERING INDEX idx_journal_entry_lines_account_amounts')), isTrue, reason: allPlan.join('\n'));
    for (final (sql, args) in stmts) {
      final plan = await _plan(db, sql, args);
      final bad = plan.where(_scan.hasMatch).toList();
      expect(bad, isEmpty, reason: 'SCAN في الخطة:\n${plan.join('\n')}\n<= $sql');
    }
  });

  test('الحارس يكشف غياب الفهرس المغطّي (يفشل بدونه)', () async {
    await db.customStatement('DROP INDEX idx_journal_entry_lines_account_amounts');
    final stmts = await capture();
    final allPlan = await _plan(db, stmts[0].$1, stmts[0].$2);
    expect(allPlan.any((d) => d.contains('idx_journal_entry_lines_account_amounts')), isFalse, reason: allPlan.join('\n'));
  });
}
