// (أ٢) تكافؤ صيغة جمع رصيد الحساب: «كل السطور − سطور القيود غير المحتسَبة» (ledgerBalancesFor، الفهرس المغطّي)
// مقابل الصيغة القديمة الحرفية (ربط داخلي)، على كل حساب وعند 3 خانات عشرية؛ ويفشل عند أي فرق.
// ثم حالات السطور اليتيمة وأعلام غير 0/1 وFK المعطَّل: يجب أن يُستعمل المسار القديم.
// المرجع: .agents/qa/balance_accumulation_design.md §2.3 و§3.4.
// ignore_for_file: avoid_print
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/network_service.dart';

import '../helpers/ledger_balance_oracles.dart';

void main() {
  late AppDatabase db;
  late List<int> acc;

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    debugForceLegacyLedgerSum = false;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    try {
      final n = DateTime.now();
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
    } catch (_) {}
    final all = await db.select(db.accounts).get();
    acc = [for (final a in all.where((a) => a.accountNature == 'detail').take(9)) a.id];
    expect(acc.length, 9);
  });
  tearDown(() async {
    debugForceLegacyLedgerSum = false;
    await db.close();
  });

  final date = DateTime(2026, 8, 27);
  Future<int> post(List<(int, double, double)> ls, {bool draft = false}) => db.createJournalEntry(
        description: 't',
        date: date,
        lines: [for (final (a, d, c) in ls) JournalLine(accountId: a, debit: d, credit: c)],
        referenceType: 'manual',
        asDraft: draft,
      );
  Future<Set<int>> accountsOf(int entryId) async => (await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(entryId))).get())
      .map((l) => l.accountId)
      .toSet();

  test('الشرط: لا يتامى → الصيغة السريعة فعّالة بعد الفحص (والإقلاع المؤجَّل يجريه)', () async {
    expect(await db.refreshLedgerFastSumFlag(), isTrue);
    expect(await db.ledgerFastSumUsable(), isTrue);
  });

  test('سيناريو حتمي متنوع: مسودة/محذوف ناعم/معكوس/خصم وضريبة/إحياء/حذف فعلي/نقل سطر/قيم 0.001', () async {
    expect(await db.refreshLedgerFastSumFlag(), isTrue);
    var maxDiff = 0.0;
    Future<void> check(String ctx) async {
      final d = await compareAllAccounts(db, ctx: ctx);
      if (d > maxDiff) maxDiff = d;
    }

    await check('empty');
    // بيع بخصم وضريبة: نقد 104.7 = مبيعات 100 + ضريبة 5 − خصم 0.3
    final e1 = await post([(acc[0], 104.7, 0), (acc[1], 0.3, 0), (acc[2], 0, 100), (acc[3], 0, 5)]);
    await check('sale+tax+discount');
    // قيم صغيرة 0.001
    final e2 = await post([(acc[0], 0.001, 0), (acc[4], 0, 0.001)]);
    final e3 = await post([(acc[4], 0.002, 0), (acc[0], 0, 0.002)]);
    await check('0.001 values');
    // مسودة لا تُحتسَب، ثم اعتماد
    final d1 = await post([(acc[5], 250.5, 0), (acc[6], 0, 250.5)], draft: true);
    await check('draft not counted');
    final approver = (await db.select(db.users).get()).first.id;
    await db.approveJournalEntry(d1, approver);
    await check('draft approved');
    // حذف ناعم ثم إعادة حساب (W13) ثم إحياء ثم إعادة حساب (W17)
    for (final id in [e1, e2]) {
      final s = await accountsOf(id);
      await db.customStatement('UPDATE journal_entries SET is_deleted = 1 WHERE id = ?', [id]);
      await db.recomputeAccountBalances(s);
      await check('soft delete #$id');
    }
    final s1 = await accountsOf(e1);
    await db.customStatement('UPDATE journal_entries SET is_deleted = 0 WHERE id = ?', [e1]);
    await db.recomputeAccountBalances(s1);
    await check('revive #$e1');
    // قيد مسودة ومحذوف معاً (لا يُطرح مرتين)
    final d2 = await post([(acc[7], 10.001, 0), (acc[8], 0, 10.001)], draft: true);
    await db.customStatement('UPDATE journal_entries SET is_deleted = 1 WHERE id = ?', [d2]);
    await check('draft+deleted');
    // قيد مرحَّل ثم محذوف ثم يُرجَع مسودة (is_posted=0 و is_deleted=1 معاً)
    final e4 = await post([(acc[2], 33.333, 0), (acc[3], 0, 33.333)]);
    await db.customStatement('UPDATE journal_entries SET is_deleted = 1, is_posted = 0 WHERE id = ?', [e4]);
    await db.recomputeAccountBalances({acc[2], acc[3]});
    await check('posted→draft+deleted');
    // عكس
    final rev = await db.reverseJournalEntryById(entryId: e3);
    expect(rev, greaterThan(0));
    await check('reversal');
    // نقل سطر بين حسابين (W9)
    await db.customStatement(
        'UPDATE journal_entry_lines SET account_id = ? WHERE entry_id = ? AND account_id = ?', [acc[8], e3, acc[4]]);
    await db.recomputeAccountBalances({acc[4], acc[8]});
    await check('line moved');
    // حذف فعلي لقيد (W8: cascade)
    final e5 = await post([(acc[1], 7.007, 0), (acc[5], 0, 7.007)]);
    final s5 = await accountsOf(e5);
    await db.customStatement('DELETE FROM journal_entries WHERE id = ?', [e5]);
    await db.recomputeAccountBalances(s5);
    await check('hard delete');
    print('[equiv] deterministic max |legacy-fast| = $maxDiff');
    expect(maxDiff, lessThan(1e-6));
  });

  test('الاعتماد على الدالة المشتركة: createJournalEntry يكتب الرصيد نفسه بالمساران (سريع / قديم)', () async {
    Future<List<double>> run(bool legacy) async {
      final d = AppDatabase.forTesting();
      try {
        await d.customSelect('SELECT 1').get();
        debugForceLegacyLedgerSum = legacy;
        if (!legacy) expect(await d.refreshLedgerFastSumFlag(), isTrue);
        final ids = [for (final a in (await d.select(d.accounts).get()).where((a) => a.accountNature == 'detail').take(4)) a.id];
        for (var i = 0; i < 25; i++) {
          await d.createJournalEntry(
            description: 'x',
            date: date,
            lines: [
              JournalLine(accountId: ids[i % 4], debit: 10.125 + i, credit: 0),
              JournalLine(accountId: ids[(i + 1) % 4], debit: 0, credit: 10.125 + i),
            ],
            referenceType: 'manual',
          );
        }
        final all = await d.select(d.accounts).get();
        return [for (final a in all) a.balance];
      } finally {
        debugForceLegacyLedgerSum = false;
        await d.close();
      }
    }

    final a = await run(true);
    final b = await run(false);
    expect(a.length, b.length);
    for (var i = 0; i < a.length; i++) {
      expect(milli(a[i]), milli(b[i]));
    }
  });

  group('السطور اليتيمة وأحوال الشرط: يُستعمل المسار القديم', () {
    Future<int> orphan() async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
          'INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (987654, ?, 500, 0)', [acc[0]]);
      await db.customStatement('PRAGMA foreign_keys = ON');
      return 987654;
    }

    test('سطر يتيم موجود: refresh يرفض العلم ويبقى المسار القديم (يستبعد اليتيم) = التعريف الحالي', () async {
      await post([(acc[0], 100, 0), (acc[1], 0, 100)]);
      await orphan();
      expect(await db.refreshLedgerFastSumFlag(), isFalse);
      expect(await db.ledgerFastSumUsable(), isFalse);
      final ids = {acc[0], acc[1]};
      final got = await db.ledgerBalancesFor(ids);
      final old = await legacyLedgerSum(db, ids);
      expect(milli(got[acc[0]]!), milli(old[acc[0]]!));
      expect(milli(got[acc[0]]!), 100000, reason: 'اليتيم (500) لا يدخل الرصيد كما هو اليوم');
      // الصيغة الجديدة لو فُعِّلت قسراً كانت ستحتسب اليتيم: الفرق الذي يحميه الشرط.
      final raw = await db.customSelect('SELECT SUM(debit) AS d FROM journal_entry_lines WHERE account_id = ?',
          variables: [Variable.withInt(acc[0])]).getSingle();
      expect((raw.data['d'] as num).toDouble(), 600);
    });

    test('يتيم يظهر بعد ثبوت العلم (FK مُعطَّل لحظة): يسقط العلم عند أول استعمال ويبقى القديم بعد إعادة FK', () async {
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      await db.customStatement('PRAGMA foreign_keys = OFF');
      expect(await db.ledgerFastSumUsable(), isFalse, reason: 'FK معطَّل => القديم');
      await db.customStatement(
          'INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (987655, ?, 9, 0)', [acc[0]]);
      await db.customStatement('PRAGMA foreign_keys = ON');
      expect(await db.ledgerFastSumUsable(), isFalse, reason: 'العلم سقط ولا يعود إلا بإعادة الفحص');
      expect(await db.refreshLedgerFastSumFlag(), isFalse);
      await db.customStatement('DELETE FROM journal_entry_lines WHERE entry_id = 987655');
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      expect(await db.ledgerFastSumUsable(), isTrue);
    });

    test('debugForceLegacyLedgerSum يفرض القديمة', () async {
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      debugForceLegacyLedgerSum = true;
      expect(await db.ledgerFastSumUsable(), isFalse);
    });
  });
}
