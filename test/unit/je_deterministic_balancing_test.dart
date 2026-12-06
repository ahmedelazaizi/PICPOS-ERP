// ═══════════════════════════════════════════════════════════════════════════
// Spec 139 — Deterministic & Honest Journal-Entry Balancing
// ═══════════════════════════════════════════════════════════════════════════
//
// ح-5 (ج): the JE writer accepts ONLY exactly-balanced entries. Any residual
// — even one minor unit — is rejected with the Arabic unbalanced-entry error
// (the exact substrings the sync dead-letter classifier matches + a diagnostic
// tail: reference type and residual in minor units). Nothing is booked to the
// «فروق تقريب» (4319) account and no business leg is ever absorbed.
//
// Harness mirrors test/unit/cheque_receipt_drift_repair_test.dart (in-memory
// AppDatabase.forTesting + explicit seed of exactly what the writer needs).

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import '../helpers/library_source.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/journal_entry_diagnostics.dart';
import 'package:picpos_erp/services/network_service.dart';

void main() {
  late AppDatabase db;
  late int cashId; // asset, debit side
  late int salesId; // revenue, credit side
  late int roundingId; // 4319 «فروق تقريب»

  setUp(() async {
    db = AppDatabase.forTesting();
    await _clearDatabase(db);
    await _seedFiscalYear(db);
    // Business legs + the rounding-difference account (4319, detail leaf so
    // getLeafAccountByPurpose returns it directly).
    cashId = await _seedAccount(db, '1111', 'الصندوق', 'asset', 'detail', 'debit');
    salesId = await _seedAccount(db, '4111', 'المبيعات', 'revenue', 'detail', 'credit');
    roundingId =
        await _seedAccount(db, '4319', 'فروق تقريب', 'revenue', 'detail', 'credit');
    JournalEntryDiagnostics.lastRoundingAdjustment = 0;
    // Standalone → no client/server sync attempt inside createJournalEntry.
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
  });

  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  // ───────────────────────────────────────────────────────────────────────
  // ح-5 (ج) — لا تسامح: كل باقٍ يُرفض، ولا شيء يُحجز على 4319
  // ───────────────────────────────────────────────────────────────────────
  group('ح-5 (ج) — أي باقٍ ولو وحدة صغرى واحدة يُرفض بلا كتابة', () {
    for (final c in <({String name, double d, double cr})>[
      (name: '+0.001 (مدين زائد)', d: 100.001, cr: 100.000),
      (name: '-0.001 (دائن زائد)', d: 100.000, cr: 100.001),
    ]) {
      test('${c.name} ⇒ رفض + لا سطر 4319 + لا قيد نصف محفوظ', () async {
        final jeBefore = (await db.select(db.journalEntries).get()).length;
        final linesBefore = (await db.select(db.journalEntryLines).get()).length;

        await expectLater(
          _postJE(db, [
            JournalLine(accountId: cashId, debit: c.d),
            JournalLine(accountId: salesId, credit: c.cr),
          ]),
          throwsA(predicate((e) {
            final s = e.toString();
            return s.contains('خطأ في قيد اليومية') &&
                s.contains('لا يساوي الدائن');
          })),
        );

        expect((await db.select(db.journalEntries).get()).length, jeBefore);
        final all = await db.select(db.journalEntryLines).get();
        expect(all.length, linesBefore, reason: 'لا قيد نصف محفوظ');
        expect(all.where((l) => l.accountId == roundingId), isEmpty,
            reason: 'لا شيء يُرحَّل إلى فروق التقريب');
        expect(JournalEntryDiagnostics.lastRoundingAdjustment, 0);
      });
    }

    test('قيد متعدد الأطراف متوازن تماماً يُرحَّل بلا طرف تقريب', () async {
      final id = await _postJE(db, [
        JournalLine(accountId: cashId, debit: 114.000),
        JournalLine(accountId: salesId, credit: 100.000),
        JournalLine(accountId: salesId, credit: 14.000),
      ]);
      final lines = await _linesOf(db, id);
      final d = lines.fold<double>(0, (s, l) => s + l.debit);
      final c = lines.fold<double>(0, (s, l) => s + l.credit);
      expect(FinancialUtils.toMinorUnits(d), FinancialUtils.toMinorUnits(c));
      expect(lines.where((l) => l.accountId == roundingId), isEmpty);
    });

    test('غياب حساب 4319 لا يغيّر شيئاً: الباقي يُرفض بنص الرفض نفسه', () async {
      await (db.delete(db.accounts)..where((a) => a.code.equals('4319'))).go();
      await expectLater(
        _postJE(db, [
          JournalLine(accountId: cashId, debit: 100.001),
          JournalLine(accountId: salesId, credit: 100.000),
        ]),
        throwsA(predicate((e) =>
            e.toString().contains('خطأ في قيد اليومية') &&
            e.toString().contains('لا يساوي الدائن'))),
      );
      expect((await db.select(db.journalEntries).get()), isEmpty);
    });
  });

  group('ح-5 (ج) — حدود الرفض', () {
    test('0.05 يُرفض بالجزأين العربيين', () async {
      await expectLater(
        _postJE(db, [
          JournalLine(accountId: cashId, debit: 100.050),
          JournalLine(accountId: salesId, credit: 100.000),
        ]),
        throwsA(predicate((e) {
          final s = e.toString();
          return s.contains('خطأ في قيد اليومية') && s.contains('لا يساوي الدائن');
        })),
      );
      expect((await db.select(db.journalEntries).get()), isEmpty);
    });

    for (final d in [100.010, 100.011]) {
      test('الباقي ${(d - 100).toStringAsFixed(3)} (كان يُحجز/يُرفض) يُرفض الآن',
          () async {
        await expectLater(
          _postJE(db, [
            JournalLine(accountId: cashId, debit: d),
            JournalLine(accountId: salesId, credit: 100.000),
          ]),
          throwsA(anything),
        );
        expect((await db.select(db.journalEntryLines).get()), isEmpty);
      });
    }
  });

  group('ح-5 (ج) — وضع العميل لا يمتص الباقي في أكبر طرف', () {
    for (final withRounding in [true, false]) {
      test('عميل + حساب 4319 ${withRounding ? "موجود" : "غائب"} ⇒ رفض', () async {
        if (!withRounding) {
          await (db.delete(db.accounts)..where((a) => a.code.equals('4319')))
              .go();
        }
        final prev = SyncInterceptor.instance;
        SyncInterceptor.instance = _ClientModeInterceptor();
        try {
          await expectLater(
            _postJE(db, [
              JournalLine(accountId: cashId, debit: 100.001),
              JournalLine(accountId: salesId, credit: 100.000),
            ]),
            throwsA(predicate((e) => e.toString().contains('لا يساوي الدائن'))),
          );
          expect((await db.select(db.journalEntries).get()), isEmpty);
        } finally {
          SyncInterceptor.instance = prev;
        }
      });
    }
  });

  // ───────────────────────────────────────────────────────────────────────
  // Dead-letter contract — message ↔ offline_sync_worker wiring
  // ───────────────────────────────────────────────────────────────────────
  group('Spec 139 — dead-letter message contract', () {
    test('رسالة الرفض تحمل الجزأين العربيين + نوع المرجع والباقي بالوحدات الصغرى',
        () async {
      Object? caught;
      try {
        await _postJE(db, [
          JournalLine(accountId: cashId, debit: 100.007),
          JournalLine(accountId: salesId, credit: 100.000),
        ]);
      } catch (e) {
        caught = e;
      }
      expect(caught, isNotNull);
      final msg = caught.toString();
      expect(msg.contains('خطأ في قيد اليومية'), isTrue);
      expect(msg.contains('لا يساوي الدائن'), isTrue,
          reason: 'both substrings → offline_sync_worker dead-letters (permanent)');
      expect(msg.contains('test_je'), isTrue, reason: 'نوع المرجع للتشخيص');
      expect(msg.contains('الباقي بالوحدات الصغرى: 7'), isTrue);
    });

    test('offline_sync_worker still keys the permanent classifier on both substrings',
        () {
      final worker =
          readLibrarySource('lib/services/offline_sync_worker.dart');
      expect(worker.contains('خطأ في قيد اليومية'), isTrue);
      expect(worker.contains('لا يساوي الدائن'), isTrue,
          reason: 'the classifier the throw depends on must keep matching these');
    });
  });

  // ───────────────────────────────────────────────────────────────────────
  // US3 — one balance tolerance, one source of truth (static guard)
  // ───────────────────────────────────────────────────────────────────────
  group('ح-5 (ج) — single balance-tolerance source of truth', () {
    test('writer + factory both use the SoT minor-unit cap; no rounding plug',
        () {
      final writer = File('lib/data/database/daos/accounting_dao_writes.dart')
          .readAsStringSync();
      final factory =
          readLibrarySource('lib/services/journal_entry_factory.dart');

      expect(writer.contains('<= 0.10'), isFalse);
      expect(writer.contains('> 0.10'), isFalse);
      expect(writer.contains('balanceToleranceMinorUnits'), isTrue);
      expect(writer.contains("getLeafAccountByPurpose(\n            'rounding_difference'"),
          isFalse);
      expect(writer.contains("'rounding_difference'"), isFalse,
          reason: 'الكاتب لا يكتب على فروق التقريب بعد ح-5 (ج)');
      expect(writer.contains('absorbedRounding'), isFalse);

      expect(factory.contains('0.10'), isFalse);
      expect(factory.contains('balanceToleranceMinorUnits'), isTrue);
    });

    test('FinancialUtils: balanceToleranceMinorUnits ثابت 0 ولا يشتق من العائم',
        () {
      final fu =
          File('lib/core/utils/financial_utils.dart').readAsStringSync();
      expect(fu.contains('static const int balanceToleranceMinorUnits = 0;'),
          isTrue);
      expect(fu.contains('diff > 0.01'), isFalse);
    });
  });
}// ─────────────────────────────────────────────────────────────────────────────
// HELPERS
// ─────────────────────────────────────────────────────────────────────────────

Future<int> _postJE(AppDatabase db, List<JournalLine> lines) {
  return db.createJournalEntry(
    description: 'قيد اختبار Spec 139',
    date: DateTime(2026, 6, 15),
    lines: lines,
    referenceType: 'test_je', // isAutoPosted defaults false → dedup skipped
  );
}

Future<List<JournalEntryLine>> _linesOf(AppDatabase db, int entryId) {
  return (db.select(db.journalEntryLines)
        ..where((l) => l.entryId.equals(entryId)))
      .get();
}

Future<int> _seedAccount(AppDatabase db, String code, String name, String type,
    String nature, String normalBalance) {
  return db.into(db.accounts).insert(
        AccountsCompanion.insert(
          code: code,
          name: name,
          accountType: type,
          accountNature: Value(nature),
          normalBalance: Value(normalBalance),
          balance: const Value(0.0),
        ),
      );
}

Future<void> _clearDatabase(AppDatabase db) async {
  // forTesting() runs the full startup seed; wipe to a known baseline.
  await db.delete(db.journalEntryLines).go();
  await db.delete(db.journalEntries).go();
  await db.delete(db.accountingPeriods).go();
  await db.delete(db.fiscalYears).go();
  await db.delete(db.accountMappings).go();
  // §٣-ب — الخزائنُ صارت مشدودةً إلى الدليل (`safes.linkedAccountId`)، فمسحُ
  // `accounts` بلا فكِّ الشدّ يسقط بـ`FOREIGN KEY constraint failed (787)`.
  // وفكُّ الربط جزءٌ من مسح الدليل لا التفافٌ عليه: لا ربطَ يبقى صحيحاً بعد
  // محو ما يشير إليه. وهذه السويّةُ تقيّد بمعرّفاتٍ صريحةٍ فلا تمسّها خزنة.
  await db
      .update(db.safes)
      .write(const SafesCompanion(linkedAccountId: Value(null)));
  // J3 — والأطرافُ النظاميّة («عميل نقدي»/«مورد نقدي») مشدودةٌ كذلك.
  await db.update(db.parties).write(const PartiesCompanion(accountId: Value(null)));
  await db.delete(db.accounts).go();
  await db.delete(db.settings).go();
}

Future<void> _seedFiscalYear(AppDatabase db) async {
  await db.into(db.fiscalYears).insert(
        FiscalYearsCompanion.insert(
          id: const Value(1),
          name: '2026',
          startDate: DateTime(2026, 1, 1),
          endDate: DateTime(2026, 12, 31),
        ),
      );
  for (int m = 1; m <= 12; m++) {
    await db.into(db.accountingPeriods).insert(
          AccountingPeriodsCompanion.insert(
            fiscalYearId: 1,
            name: 'شهر $m - 2026',
            month: m,
            year: 2026,
            startDate: DateTime(2026, m, 1),
            endDate: DateTime(2026, m + 1, 0, 23, 59, 59),
          ),
        );
  }
}

/// Minimal fake to flip `SyncInterceptor.isClientMode` on for the H1 tests.
/// Only the two mode getters matter; the DAO's post-commit `submitJournalEntry`
/// call is wrapped in try/catch, so noSuchMethod (→ null → awaited harmlessly)
/// covers every other member.
class _ClientModeInterceptor implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
