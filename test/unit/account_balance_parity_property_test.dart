// اختبار خاصية (بذرة ثابتة، 2000 عملية): بعد كل عملية يتساوى عند 3 خانات لكل حساب:
//  1) accounts.balance المخزَّن  2) إعادة جمع مستقلة كاملة في Dart (وحدات 1/1000)  3) نموذج يحتفظ به الاختبار
//  4) الصيغة القديمة الحرفية  5) الصيغة الجديدة (ledgerBalancesFor).
// العمليات: إنشاء مرحَّل/مسودة، اعتماد، عكس، حذف ناعم، إحياء، حذف فعلي، نقل سطر، إعادة بناء سطور، fixUnpostedAutoEntries.
// المرجع: .agents/qa/balance_accumulation_design.md §3.4-ب.
// ignore_for_file: avoid_print
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/network_service.dart';

import '../helpers/ledger_balance_oracles.dart';

class _E {
  _E(this.id, this.posted, this.deleted, this.lines, this.ref);
  final int id;
  bool posted;
  bool deleted;
  List<(int, int, int)> lines; // (account, debitMilli, creditMilli)
  final String ref;
  bool reversed = false;
}

void main() {
  test('2000 عملية عشوائية (seed=20261122): المخزَّن = المستقل = النموذج = القديمة = الجديدة', () async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    debugForceLegacyLedgerSum = false;
    final db = AppDatabase.forTesting();
    try {
      await db.customSelect('SELECT 1').get();
      try {
        final n = DateTime.now();
        await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
            name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
      } catch (_) {}
      final accounts = [
        for (final a in (await db.select(db.accounts).get()).where((a) => a.accountNature == 'detail').take(8)) a.id
      ];
      expect(accounts.length, 8);
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      final approver = (await db.select(db.users).get()).first.id;
      final rnd = Random(20261122);
      final model = <int, _E>{};
      final date = DateTime(2026, 8, 27);

      List<(int, int, int)> randomLines() {
        final n = 1 + rnd.nextInt(5);
        final ls = <(int, int, int)>[];
        var net = 0;
        for (var i = 0; i < n; i++) {
          final amt = 1 + (rnd.nextInt(10) == 0 ? rnd.nextInt(3) : rnd.nextInt(90000)); // يشمل 0.001..0.003
          final isDebit = rnd.nextBool();
          ls.add((accounts[rnd.nextInt(8)], isDebit ? amt : 0, isDebit ? 0 : amt));
          net += isDebit ? amt : -amt;
        }
        if (net != 0) ls.add((accounts[rnd.nextInt(8)], net < 0 ? -net : 0, net > 0 ? net : 0));
        return ls;
      }

      Future<int> create(List<(int, int, int)> ls, {required bool draft, String ref = 'manual'}) => db.createJournalEntry(
            description: 'p',
            date: date,
            lines: [for (final (a, d, c) in ls) JournalLine(accountId: a, debit: d / 1000, credit: c / 1000)],
            referenceType: ref,
            asDraft: draft,
          );

      T? pick<T>(Iterable<T> it) {
        final l = it.toList();
        return l.isEmpty ? null : l[rnd.nextInt(l.length)];
      }

      Set<int> accsOf(_E e) => {for (final l in e.lines) l.$1};
      final counts = <String, int>{};
      var maxDiff = 0.0;

      for (var step = 0; step < 2000; step++) {
        final op = rnd.nextInt(100);
        var name = 'noop';
        if (op < 22) {
          name = 'create_posted';
          final ls = randomLines();
          final id = await create(ls, draft: false);
          model[id] = _E(id, true, false, ls, 'manual');
        } else if (op < 32) {
          name = 'create_draft';
          final ls = randomLines();
          final id = await create(ls, draft: true);
          model[id] = _E(id, false, false, ls, 'manual');
        } else if (op < 40) {
          name = 'approve';
          final e = pick(model.values.where((e) => !e.posted && !e.deleted && e.ref == 'manual'));
          if (e != null) {
            await db.approveJournalEntry(e.id, approver);
            e.posted = true;
          }
        } else if (op < 48) {
          name = 'reverse';
          final e = pick(model.values.where((e) => e.posted && !e.deleted && !e.reversed && e.ref == 'manual'));
          if (e != null) {
            final id = await db.reverseJournalEntryById(entryId: e.id);
            e.reversed = true;
            if (id > 0) {
              model[id] = _E(id, true, false, [for (final (a, d, c) in e.lines) (a, c, d)], 'manual')..reversed = true;
            }
          }
        } else if (op < 60) {
          name = 'soft_delete';
          final e = pick(model.values.where((e) => !e.deleted));
          if (e != null) {
            await db.customStatement('UPDATE journal_entries SET is_deleted = 1 WHERE id = ?', [e.id]);
            e.deleted = true;
            await db.recomputeAccountBalances(accsOf(e));
          }
        } else if (op < 68) {
          name = 'revive';
          final e = pick(model.values.where((e) => e.deleted));
          if (e != null) {
            await db.customStatement('UPDATE journal_entries SET is_deleted = 0 WHERE id = ?', [e.id]);
            e.deleted = false;
            await db.recomputeAccountBalances(accsOf(e));
          }
        } else if (op < 74) {
          name = 'hard_delete';
          final e = pick(model.values);
          if (e != null) {
            await db.customStatement('DELETE FROM journal_entries WHERE id = ?', [e.id]);
            model.remove(e.id);
            await db.recomputeAccountBalances(accsOf(e));
          }
        } else if (op < 82) {
          name = 'move_line';
          final e = pick(model.values);
          if (e != null) {
            final i = rnd.nextInt(e.lines.length);
            final from = e.lines[i].$1;
            final to = accounts[rnd.nextInt(8)];
            final line = (await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(e.id) & l.accountId.equals(from))).get()).first;
            await db.customStatement('UPDATE journal_entry_lines SET account_id = ? WHERE id = ?', [to, line.id]);
            // النموذج: أول سطر لهذا الحساب بالمبالغ نفسها
            final k = e.lines.indexWhere((l) => l.$1 == from && milli(line.debit) == l.$2 && milli(line.credit) == l.$3);
            e.lines[k] = (to, e.lines[k].$2, e.lines[k].$3);
            await db.recomputeAccountBalances({from, to});
          }
        } else if (op < 90) {
          name = 'rebuild_lines';
          final e = pick(model.values);
          if (e != null) {
            final old = accsOf(e);
            final ls = randomLines();
            await db.customStatement('DELETE FROM journal_entry_lines WHERE entry_id = ?', [e.id]);
            for (final (a, d, c) in ls) {
              await db.customStatement('INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (?, ?, ?, ?)',
                  [e.id, a, d / 1000, c / 1000]);
            }
            e.lines = ls;
            await db.recomputeAccountBalances({...old, ...accsOf(e)});
          }
        } else {
          name = 'fix_unposted_auto';
          final ls = randomLines();
          final id = await create(ls, draft: true, ref: 'sales_invoice');
          model[id] = _E(id, false, false, ls, 'sales_invoice');
          await db.fixUnpostedAutoEntries();
          for (final e in model.values.where((e) => !e.posted && e.ref == 'sales_invoice')) {
            e.posted = true;
          }
        }
        counts[name] = (counts[name] ?? 0) + 1;

        // النموذج بوحدات صغرى
        final expected = <int, int>{};
        for (final e in model.values) {
          if (!e.posted || e.deleted) continue;
          for (final (a, d, c) in e.lines) {
            expected[a] = (expected[a] ?? 0) + d - c;
          }
        }
        final d = await compareAllAccounts(db, ctx: 'step $step ($name)');
        if (d > maxDiff) maxDiff = d;
        final stored = {for (final a in await db.select(db.accounts).get()) a.id: milli(a.balance)};
        for (final a in accounts) {
          expect(stored[a], expected[a] ?? 0, reason: 'step $step ($name) account $a: stored vs model');
        }
      }
      print('[property] ops=$counts maxDiff|legacy-fast|=$maxDiff entries=${model.length}');
      expect(maxDiff, lessThan(1e-6));
      expect(counts['create_posted'], greaterThan(100));
      expect(counts['reverse'], greaterThan(10));
    } finally {
      await db.close();
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
