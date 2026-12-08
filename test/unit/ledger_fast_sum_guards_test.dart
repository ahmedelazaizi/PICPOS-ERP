// (أ٢) تصحيحا مراجعة خارجية (a2_review.md م١/م٢) + إعادة تقييم العلم عند الأحداث:
//  ١) PostgreSQL: الصيغة السريعة (جملتان تحت READ COMMITTED) ممنوعة ⇒ القديمة الحرفية.
//  ٢) SQLite: وجود قيد FK…ON DELETE CASCADE على journal_entry_lines.entry_id لا مجرد PRAGMA foreign_keys.
//  ٣) يتيم يظهر بعد الفحص الأول ⇒ refresh يُسقط العلم؛ وربط refresh بـ delta_pull/wipe/إغلاق الوردية.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/extensions/branch_scope_cleanup_extension.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/network_service.dart';

import '../helpers/ledger_balance_oracles.dart';

void main() {
  late AppDatabase db;
  late List<int> acc;
  final date = DateTime(2026, 8, 27);

  Future<List<int>> detailAccounts(AppDatabase d) async {
    final n = DateTime.now();
    try {
      await d.into(d.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
    } catch (_) {}
    final all = await d.select(d.accounts).get();
    return [for (final a in all.where((a) => a.accountNature == 'detail').take(4)) a.id];
  }

  Future<int> post(AppDatabase d, List<(int, double, double)> ls) => d.createJournalEntry(
        description: 't',
        date: date,
        lines: [for (final (a, dr, cr) in ls) JournalLine(accountId: a, debit: dr, credit: cr)],
        referenceType: 'manual',
      );

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    debugForceLegacyLedgerSum = false;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    acc = await detailAccounts(db);
    expect(acc.length, 4);
  });
  tearDown(() async {
    debugForceLegacyLedgerSum = false;
    await db.close();
  });

  Future<void> insertOrphan(int entryId, double debit) async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
        'INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (?, ?, ?, 0)', [entryId, acc[0], debit]);
    await db.customStatement('PRAGMA foreign_keys = ON');
  }

  group('(١) PostgreSQL: لا صيغة سريعة', () {
    test('قاعدة معلَّمة PG: الفحص false والاستعمال false ويبقى الجمع بالقديمة (اليتيم لا يدخل)', () async {
      final pg = _PgFlagged();
      try {
        await pg.customSelect('SELECT 1').get();
        final ids = await detailAccounts(pg);
        await post(pg, [(ids[0], 100, 0), (ids[1], 0, 100)]);
        await pg.customStatement('PRAGMA foreign_keys = OFF');
        await pg.customStatement(
            'INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (987009, ?, 500, 0)', [ids[0]]);
        await pg.customStatement('PRAGMA foreign_keys = ON');
        pg.pgMode = true;
        expect(pg.isPostgres, isTrue);
        expect(await pg.refreshLedgerFastSumFlag(), isFalse, reason: 'PG: العلم لا يُرفع أبداً');
        expect(await pg.ledgerFastSumUsable(), isFalse);
        final got = await pg.ledgerBalancesFor({ids[0], ids[1]});
        expect(milli(got[ids[0]]!), 100000, reason: 'القديمة (جملة واحدة): اليتيم 500 مستبعد؛ السريعة كانت 600');
        expect(milli(got[ids[1]]!), -100000);
      } finally {
        await pg.close();
      }
    });
  });
  group('(٢) SQLite: قيد FK الفعلي على entry_id', () {
    /// يعيد بناء journal_entry_lines بلا REFERENCES (كقاعدة فشل فيها ترحيل v92).
    Future<void> dropFkFromLines() async {
      final row = await db.customSelect("SELECT sql FROM sqlite_master WHERE type='table' AND name='journal_entry_lines'").getSingle();
      final ddl = row.read<String>('sql');
      final noFk = ddl.replaceAll(
          RegExp(r'\s+REFERENCES\s+"?journal_entries"?\s*\(\s*"?id"?\s*\)\s*ON DELETE CASCADE', caseSensitive: false), '');
      expect(noFk, isNot(ddl), reason: 'يجب أن يوجد القيد أصلاً في المخطط الفعلي كي نزيله');
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('ALTER TABLE journal_entry_lines RENAME TO jel_old');
      await db.customStatement(noFk);
      await db.customStatement('INSERT INTO journal_entry_lines SELECT * FROM jel_old');
      await db.customStatement('DROP TABLE jel_old');
      await db.customStatement('PRAGMA foreign_keys = ON');
      final fk = await db.customSelect("PRAGMA foreign_key_list('journal_entry_lines')").get();
      expect(fk.where((r) => r.read<String>('from') == 'entry_id'), isEmpty);
    }

    test('المخطط الفعلي: FK من entry_id إلى journal_entries ON DELETE CASCADE فيُرفع العلم', () async {
      final fk = await db.customSelect("PRAGMA foreign_key_list('journal_entry_lines')").get();
      final e = fk.singleWhere((r) => r.read<String>('from') == 'entry_id');
      expect(e.read<String>('table'), 'journal_entries');
      expect(e.read<String>('on_delete').toUpperCase(), 'CASCADE');
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
    });

    test('بلا قيد FK على الجدول: العلم false، وحذف رأس لا يجعل سطره اليتيم يغيّر الرصيد المحسوب', () async {
      await dropFkFromLines();
      final e1 = await post(db, [(acc[0], 500, 0), (acc[1], 0, 500)]);
      await post(db, [(acc[0], 100, 0), (acc[1], 0, 100)]);
      expect(await db.refreshLedgerFastSumFlag(), isFalse, reason: 'FK مفعّل لكن القيد غير موجود');
      expect(await db.ledgerFastSumUsable(), isFalse);
      // تنظيف فرع غريب: يحذف الرأس فقط (لا CASCADE) ⇒ السطر 500 يتيم.
      await db.customStatement('DELETE FROM journal_entries WHERE id = ?', [e1]);
      final ids = {acc[0], acc[1]};
      final got = await db.ledgerBalancesFor(ids);
      final old = await legacyLedgerSum(db, ids);
      expect(milli(got[acc[0]]!), milli(old[acc[0]]!));
      expect(milli(got[acc[0]]!), 100000, reason: 'اليتيم 500 لا يدخل الرصيد');
      await db.recomputeAccountBalances(ids);
      final a0 = await (db.select(db.accounts)..where((a) => a.id.equals(acc[0]))).getSingle();
      expect(milli(a0.balance), 100000);
    });
  });

  group('(٣) يتيم بعد الفحص الأول وإعادة التقييم', () {
    test('العلم true ثم يتيم (نافذة FK)، refresh يُسقطه فتتحول الصيغة إلى القديمة بنفس الأرقام المالية', () async {
      await post(db, [(acc[0], 100, 0), (acc[1], 0, 100)]);
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      await insertOrphan(987001, 500);
      expect(await db.ledgerFastSumUsable(), isTrue, reason: 'النافذة النظرية: لا يُكتشف قبل إعادة التقييم');
      expect(await db.refreshLedgerFastSumFlag(), isFalse);
      expect(await db.ledgerFastSumUsable(), isFalse);
      final ids = {acc[0], acc[1]};
      final got = await db.ledgerBalancesFor(ids);
      final old = await legacyLedgerSum(db, ids);
      expect(milli(got[acc[0]]!), milli(old[acc[0]]!));
      expect(milli(got[acc[0]]!), 100000);
    });

    test('wipeForeignBranchData يعيد تقييم العلم بعد الحذف', () async {
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      await insertOrphan(987002, 7);
      expect(await db.ledgerFastSumUsable(), isTrue);
      await db.wipeForeignBranchData({1});
      expect(await db.ledgerFastSumUsable(), isFalse, reason: 'wipe → refresh اكتشف اليتيم');
    });

    test('الربط البنيوي: delta_pull بعد دفعة journal_entries، وإغلاق الوردية والإقلاع عبر الفحوص المالية', () {
      final pull = File('lib/services/delta_pull_service.dart').readAsStringSync();
      expect(RegExp(r"table == 'journal_entries'\)\s*await _db!\.refreshLedgerFastSumFlag\(\)").hasMatch(pull), isTrue);
      final shift = File('lib/data/database/daos/treasury_shift_dao.dart').readAsStringSync();
      expect(shift.contains("await _runFinancialIntegrityChecks(trigger: 'shift-close');"), isTrue);
      final startup = File('lib/data/database/database_startup.dart').readAsStringSync();
      expect(RegExp(r'_runFinancialIntegrityChecks\(\{[^}]*\}\) async \{\s*await refreshLedgerFastSumFlag\(\)').hasMatch(startup), isTrue);
    });
  });
}

/// قاعدة SQLite حقيقية تُعلِن نفسها PostgreSQL فقط عند سؤال الصيغة (لا يُعدَّل التخزين ولا الترحيل).
class _PgFlagged extends AppDatabase {
  _PgFlagged() : super.forTesting();
  bool pgMode = false; // يُفعَّل بعد الفتح والتهيئة فقط (DDL يتأثر بالعلم)
  @override
  bool get isPostgres => pgMode;
}
