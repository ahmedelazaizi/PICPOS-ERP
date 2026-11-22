// سدّ فجوات رصيد الحساب (balance_accumulation_design.md الخطوة 2) + الحارس المدمج (الخطوة 3).
// كل سيناريو ينتهي برصيد مخزَّن **خاطئ** قبل الإصلاح و**صحيح** بعده، بأرقام ثلاث خانات (milli = 1/1000).
//   G1  delta_pull: إعادة بناء السطور (نقل سطر من حساب لآخر) + قلب is_posted (المسار العادي) + التحديث في المكان.
//   G2  الأوراق التجارية: إحياء قيد محذوف ناعماً.
//   G5  كتّاب النسخ الخاصة: journal_sync_strategy، verifyAccountBalancesIntegrity (تعريف موحَّد وصارم).
//   الحارس: يُبلغ ولا يصحح افتراضياً، يصحح بإعداد صريح، لا يكتب على PG.
// (G3 التفريغ في test/integration/ledger_balance_wipe_gap_test.dart لأنه يحتاج PathProvider وهمياً.)
// ignore_for_file: avoid_print
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/balance_reconciliation_service.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/strategies/journal_sync_strategy.dart';

import '../helpers/ledger_balance_oracles.dart';

void main() {
  late AppDatabase db;
  late List<int> acc;
  final date = DateTime(2026, 8, 27);

  Future<int> storedMilli(int id) async =>
      milli((await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle()).balance);

  Future<int> post(List<(int, double, double)> ls, {String ref = 'manual', String? gid}) => db.createJournalEntry(
        description: 't',
        date: date,
        lines: [for (final (a, dr, cr) in ls) JournalLine(accountId: a, debit: dr, credit: cr)],
        referenceType: ref,
        globalId: gid,
      );

  Future<Map<String, dynamic>> header(int entryId) async {
    final e = await (db.select(db.journalEntries)..where((x) => x.id.equals(entryId))).getSingle();
    return {
      'id': entryId,
      'entry_number': e.entryNumber,
      'entry_date': date.millisecondsSinceEpoch ~/ 1000,
      'is_posted': 1,
      'is_deleted': 0,
      'global_id': e.globalId,
    };
  }

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    final n = DateTime.now();
    try {
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
    } catch (_) {}
    acc = [for (final a in (await db.select(db.accounts).get()).where((a) => a.accountNature == 'detail').take(4)) a.id];
    expect(acc.length, 4);
    DeltaPullService.instance.initialize(db);
  });
  tearDown(() => db.close());

  group('G1 — delta_pull يغيّر السطور/الحالة فيُعاد حساب الأرصدة', () {
    test('إعادة بناء السطور تنقل 1234.567 من الحساب A إلى C', () async {
      final id = await post([(acc[0], 1234.567, 0), (acc[1], 0, 1234.567)]);
      expect(await storedMilli(acc[0]), 1234567);
      expect(await storedMilli(acc[2]), 0);
      await DeltaPullService.instance.upsertRowForTest('journal_entries', {
        ...await header(id),
        'lines': [
          {'id': 880001, 'entry_id': id, 'account_id': acc[2], 'debit': 1234.567, 'credit': 0.0},
          {'id': 880002, 'entry_id': id, 'account_id': acc[1], 'debit': 0.0, 'credit': 1234.567},
        ],
      });
      expect(await storedMilli(acc[0]), 0, reason: 'A فقد السطر: كان يبقى 1234.567');
      expect(await storedMilli(acc[2]), 1234567, reason: 'C اكتسب السطر: كان يبقى 0');
      expect(await storedMilli(acc[1]), -1234567);
      expect(await compareAllAccounts(db, ctx: 'G1 rebuild'), lessThan(1e-6));
    });

    test('المسار العادي: قيد مرحَّل يصله من الخادم is_posted=0 (مسودة) فيُستبعد 77.777', () async {
      final id = await post([(acc[0], 77.777, 0), (acc[1], 0, 77.777)]);
      expect(await storedMilli(acc[0]), 77777);
      await DeltaPullService.instance.upsertRowForTest('journal_entries', {...await header(id), 'is_posted': 0});
      expect(await storedMilli(acc[0]), 0, reason: 'المسودة لا تُحتسَب: كان يبقى 77.777');
      expect(await storedMilli(acc[1]), 0);
      await compareAllAccounts(db, ctx: 'G1 flag');
    });

    test('المسار العادي: is_deleted=1 بلا deleted_at يستبعد القيد 0.001 (أصغر وحدة)', () async {
      final id = await post([(acc[0], 0.001, 0), (acc[1], 0, 0.001)]);
      expect(await storedMilli(acc[0]), 1);
      await DeltaPullService.instance.upsertRowForTest('journal_entries', {...await header(id), 'is_deleted': 1});
      expect(await storedMilli(acc[0]), 0);
      await compareAllAccounts(db, ctx: 'G1 deleted flag');
    });

    test('التحديث في المكان (localId ≠ serverId): is_deleted=1 يُعيد حساب 500.125', () async {
      final gid = 'je-gap-inplace-1';
      final id = await post([(acc[0], 500.125, 0), (acc[3], 0, 500.125)], gid: gid);
      expect(await storedMilli(acc[0]), 500125);
      await DeltaPullService.instance.upsertRowForTest('journal_entries', {
        'id': id + 700000,
        'global_id': gid,
        'is_deleted': 1,
      });
      final e = await (db.select(db.journalEntries)..where((x) => x.id.equals(id))).getSingle();
      expect(e.isDeleted, isTrue, reason: 'المسار في المكان طُبِّق على القيد المحلي');
      expect(await storedMilli(acc[0]), 0, reason: 'كان يبقى 500.125');
      expect(await storedMilli(acc[3]), 0);
      await compareAllAccounts(db, ctx: 'G1 in-place');
    });

    test('قيد جديد بمبلغ ضخم وسالب يصل بالسحب: الرصيد = المستقل عند 3 خانات', () async {
      await DeltaPullService.instance.upsertRowForTest('journal_entries', {
        'id': 990001,
        'entry_number': 'GAP-BIG-1',
        'entry_date': date.millisecondsSinceEpoch ~/ 1000,
        'is_posted': 1,
        'is_deleted': 0,
        'global_id': 'je-gap-big-1',
        'lines': [
          {'id': 990101, 'entry_id': 990001, 'account_id': acc[0], 'debit': 9876543210.125, 'credit': 0.0},
          {'id': 990102, 'entry_id': 990001, 'account_id': acc[1], 'debit': 0.0, 'credit': 9876543210.125},
          {'id': 990103, 'entry_id': 990001, 'account_id': acc[2], 'debit': -0.5, 'credit': 0.0}, // سطر سالب
        ],
      });
      expect(await storedMilli(acc[0]), 9876543210125);
      expect(await storedMilli(acc[1]), -9876543210125);
      expect(await storedMilli(acc[2]), -500);
      await compareAllAccounts(db, ctx: 'G1 huge');
    });
  });

  group('G2 — الأوراق التجارية: إحياء قيد محذوف ناعماً يعيد رصيده', () {
    test('قيد الورقة محذوف ناعماً ثم يُعاد إحياؤه: الرصيد يعود', () async {
      final userId = (await db.select(db.users).get()).first.id;
      final partyId = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'عميل ورقة', isCustomer: const Value(true)));
      final paperId = await db.createCommercialPaper(
        paperNumber: 'GAP-CHQ-1',
        type: 'cheque',
        direction: 'received',
        partyId: partyId,
        amount: 4321.987,
        issueDate: date,
        dueDate: date.add(const Duration(days: 30)),
      );
      await db.changePaperStatus(paperId: paperId, newStatus: 'collected', changedBy: userId);
      final entries = await (db.select(db.journalEntries)
            ..where((e) => e.referenceType.equals('commercial_paper') & e.referenceId.equals(paperId)))
          .get();
      final posting = [
        for (final e in entries)
          if ((await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(e.id))).get()).isNotEmpty) e
      ];
      expect(posting, isNotEmpty, reason: 'التحصيل يرحّل قيداً بسطور');
      final victim = posting.last;
      final lines = await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(victim.id))).get();
      final touched = {for (final l in lines) l.accountId};
      Future<Map<int, int>> snap() async => {for (final a in touched) a: await storedMilli(a)};
      final before = await snap();
      expect(before.values.any((v) => v != 0), isTrue, reason: 'القيد يحرّك رصيداً');

      // حذف ناعم مسحوب (يعيد حساب الرصيد اليوم) ثم إعادة إحياء عبر إعادة تطبيق الحالة نفسها.
      await DeltaPullService.instance
          .upsertRowForTest('journal_entries', {'id': victim.id, 'deleted_at': DateTime.now().millisecondsSinceEpoch});
      final dropped = await snap();
      expect(dropped, isNot(equals(before)), reason: 'الحذف الناعم أنقص الأرصدة');
      await db.changePaperStatus(paperId: paperId, newStatus: 'collected', changedBy: userId);
      final revived = await (db.select(db.journalEntries)..where((e) => e.id.equals(victim.id))).getSingle();
      expect(revived.isDeleted, isFalse, reason: 'الإحياء تمّ (نفس global_id)');
      expect(await snap(), equals(before), reason: 'كان يبقى ناقصاً بعد الإحياء');
      await compareAllAccounts(db, ctx: 'G2 revive');
    });
  });

  group('G5 — الكتّاب ذوو النسخ الخاصة يمرّون بالدالة المشتركة (تعريف موحَّد)', () {
    test('JournalSyncStrategy.recalculateBalancesForAccounts يستبعد المحذوف والمسودة ويعطي الإشارة الصحيحة', () async {
      final live = await post([(acc[0], 100.001, 0), (acc[1], 0, 100.001)]);
      final deleted = await post([(acc[0], 40.002, 0), (acc[1], 0, 40.002)]);
      await db.customStatement('UPDATE journal_entries SET is_deleted = 1 WHERE id = ?', [deleted]);
      final draft = await db.createJournalEntry(
          description: 'd', date: date, lines: [JournalLine(accountId: acc[0], debit: 9.009), JournalLine(accountId: acc[1], credit: 9.009)], asDraft: true);
      expect(live, isPositive);
      expect(draft, isPositive);
      await db.customStatement('UPDATE accounts SET balance = 12345.678 WHERE id IN (?, ?)', [acc[0], acc[1]]);
      await JournalSyncStrategy(db).recalculateBalancesForAccounts([acc[0], acc[1]]);
      expect(await storedMilli(acc[0]), 100001);
      expect(await storedMilli(acc[1]), -100001);
    });

    test('verifyAccountBalancesIntegrity: لا يُهمل is_deleted ويكتشف 0.005 والإشارة المعكوسة', () async {
      final live = await post([(acc[0], 100.0, 0), (acc[1], 0, 100.0)]);
      final dead = await post([(acc[2], 77.777, 0), (acc[3], 0, 77.777)]);
      expect(live, isPositive);
      // (1) محذوف ناعم والرصيد المخزَّن ما زال يحتسبه (التعريف القديم المهمِل لـis_deleted كان يعدّه «سليماً»).
      await db.customStatement('UPDATE journal_entries SET is_deleted = 1 WHERE id = ?', [dead]);
      var drift = await db.verifyAccountBalancesIntegrity();
      expect({for (final d in drift) d['accountId'] as int}, {acc[2], acc[3]});
      expect(milli(drift.firstWhere((d) => d['accountId'] == acc[2])['actualBalance'] as double), 0);
      await db.recomputeAccountBalances({acc[2], acc[3]});
      expect(await db.verifyAccountBalancesIntegrity(), isEmpty);
      // (2) فرق 0.005 (كانت السماحية 0.01 تخفيه).
      await db.customStatement('UPDATE accounts SET balance = 100.005 WHERE id = ?', [acc[0]]);
      drift = await db.verifyAccountBalancesIntegrity();
      expect(drift.map((d) => d['accountId']), [acc[0]]);
      // (3) إشارة معكوسة (رصيد -100.000 بدل 100.000): كان الثابت القديم يقبل أي إشارة.
      await db.customStatement('UPDATE accounts SET balance = -100.0 WHERE id = ?', [acc[0]]);
      drift = await db.verifyAccountBalancesIntegrity();
      expect(drift.map((d) => d['accountId']), [acc[0]]);
      expect(milli(drift.single['drift'] as double), 200000);
      // (4) مطابقة عند 3 خانات تمرّ (0.0004 < نصف الألف).
      await db.customStatement('UPDATE accounts SET balance = 100.0004 WHERE id = ?', [acc[0]]);
      expect(await db.verifyAccountBalancesIntegrity(), isEmpty);
    });

    test('ledgerBalancesDiffer: التعريف الوحيد (3 خانات وبالإشارة)', () {
      expect(ledgerBalancesDiffer(100.0004, 100.0), isFalse);
      expect(ledgerBalancesDiffer(100.0006, 100.0), isTrue);
      expect(ledgerBalancesDiffer(-100.0, 100.0), isTrue);
      expect(ledgerBalancesDiffer(0.0, -0.0), isFalse);
      expect(ledgerBalancesDiffer(-1234.567, -1234.567), isFalse);
    });
  });

  group('الحارس المدمج — إبلاغ بلا تصحيح تلقائي', () {
    Future<int> activityWarnings() async =>
        (await (db.select(db.activityLogs)..where((l) => l.action.equals('accounting_warning'))).get()).length;

    test('انحراف 250.500: يُبلَّغ (SYNC-WARN + سجل نشاط) ولا يُصحَّح افتراضياً', () async {
      await post([(acc[0], 250.5, 0), (acc[1], 0, 250.5)]);
      await db.customStatement('UPDATE accounts SET balance = 999.999 WHERE id = ?', [acc[0]]);
      final r = await runBalanceReconciliationGuard(db, trigger: 'unit');
      expect(r, isNotNull);
      expect(r!.errors.map((e) => e.entityId), [acc[0]]);
      expect(r.accountsCorrected, 0);
      expect(await storedMilli(acc[0]), 999999, reason: 'لا تصحيح تلقائي افتراضياً');
      expect(DiagnosticLogger.testLog.where((l) => l.contains('[SYNC-WARN]') && l.contains('ACCOUNT-BALANCE-DRIFT trigger=unit')), isNotEmpty);
      expect(await activityWarnings(), 1);
    });

    test('بإعداد balance_guard_autocorrect=true يصحّح بالدالة المشتركة؛ والتصحيح اليدوي يعمل بدونه', () async {
      await post([(acc[0], 250.5, 0), (acc[1], 0, 250.5)]);
      await db.customStatement('UPDATE accounts SET balance = 999.999 WHERE id = ?', [acc[0]]);
      await db.setSetting(kBalanceGuardAutoCorrectKey, 'true');
      final r = await runBalanceReconciliationGuard(db, trigger: 'unit-auto');
      expect(r!.accountsCorrected, 1);
      expect(await storedMilli(acc[0]), 250500);
      // يدوي: بدون الإعداد
      await db.setSetting(kBalanceGuardAutoCorrectKey, 'false');
      await db.customStatement('UPDATE accounts SET balance = -1.001 WHERE id = ?', [acc[1]]);
      expect(await BalanceReconciliationService(db).correctDrift(), 1);
      expect(await storedMilli(acc[1]), -250500);
    });

    test('نظيف: لا إبلاغ ولا سجل نشاط', () async {
      await post([(acc[0], 250.5, 0), (acc[1], 0, 250.5)]);
      final r = await runBalanceReconciliationGuard(db, trigger: 'unit-clean');
      expect(r!.isClean, isTrue);
      expect(await activityWarnings(), 0);
    });

    test('minInterval يتخطّى التشغيل المتكرر لنفس trigger (ولا يمنع trigger آخر)', () async {
      expect(await runBalanceReconciliationGuard(db, trigger: 'a', minInterval: const Duration(minutes: 5)), isNotNull);
      expect(await runBalanceReconciliationGuard(db, trigger: 'a', minInterval: const Duration(minutes: 5)), isNull);
      expect(await runBalanceReconciliationGuard(db, trigger: 'other', minInterval: const Duration(minutes: 5)), isNotNull);
    });

    test('على PG: يُبلغ فقط (لا كتابة) حتى مع إعداد التصحيح مفعّلاً', () async {
      final pg = _PgFlagged();
      try {
        await pg.customSelect('SELECT 1').get();
        final ids = [for (final a in (await pg.select(pg.accounts).get()).where((a) => a.accountNature == 'detail').take(2)) a.id];
        await pg.createJournalEntry(
            description: 'p', date: date, lines: [JournalLine(accountId: ids[0], debit: 10.25), JournalLine(accountId: ids[1], credit: 10.25)]);
        await pg.customStatement('UPDATE accounts SET balance = 5.0 WHERE id = ?', [ids[0]]);
        await pg.setSetting(kBalanceGuardAutoCorrectKey, 'true');
        pg.pgMode = true;
        final r = await runBalanceReconciliationGuard(pg, trigger: 'pg');
        expect(r!.errors.length, 1);
        expect(r.accountsCorrected, 0, reason: 'PG: لا تصحيح من الحارس');
        final a = await (pg.select(pg.accounts)..where((x) => x.id.equals(ids[0]))).getSingle();
        expect(milli(a.balance), 5000);
      } finally {
        await pg.close();
      }
    });
  });
}

class _PgFlagged extends AppDatabase {
  _PgFlagged() : super.forTesting();
  bool pgMode = false;
  @override
  bool get isPostgres => pgMode;
}
