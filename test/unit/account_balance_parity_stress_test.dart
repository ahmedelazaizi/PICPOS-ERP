// اختبار خاصية موسَّع (seed ثابت، 3000 عملية) عبر **المسارات الإنتاجية** لا عبر الدالة المشتركة مباشرة:
//   إنشاء مرحَّل/مسودة، اعتماد، عكس، قيد جديد بالسحب (delta pull)، إعادة بناء سطور مسحوبة (تعديل)، قلب is_posted/is_deleted
//   مسحوب (حذف/إحياء)، حذف ناعم مسحوب، مزامنة JournalSyncStrategy، ورقة تجارية (ترحيل/حذف ناعم/إحياء)، إصلاح المسودات الآلية،
//   وتفريغ كامل (DataWipeService).
// بعد كل عملية، لكل حساب وعند 3 خانات: accounts.balance المخزَّن = الجمع المستقل في Dart = القديمة الحرفية = الجديدة،
// ولأول 8 حسابات = نموذج يحتفظ به الاختبار بوحدات صغرى صحيحة. يشمل مبالغ ضخمة (حتى 9,000,000,000.000) وسطوراً سالبة وأرصدة سالبة.
// يُكمّل account_balance_parity_property_test.dart (الذي يمرّ بالدالة المشتركة مباشرة) ويغلق فجوات G1/G2/G3.
// المرجع: .agents/qa/balance_accumulation_design.md §3.4-ب.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pending_restore.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin/data_wipe_service.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/strategies/journal_sync_strategy.dart';

import '../helpers/ledger_balance_oracles.dart';
import '../helpers/wipe_test_harness.dart';

class _E {
  _E(this.id, this.posted, this.deleted, this.lines, this.ref, {this.draftOrigin = false});
  final int id;
  bool posted;
  bool deleted;
  List<(int, int, int)> lines; // (account, debitMilli, creditMilli) — قد تكون سالبة
  final String ref;
  final bool draftOrigin;
  bool reversed = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('3000 عملية عشوائية (seed=20261123) عبر المسارات الإنتاجية: المخزَّن = المستقل = النموذج = القديمة = الجديدة', () async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    debugForceLegacyLedgerSum = false;
    DiagnosticLogger.enableTestMode();
    final docsDir = Directory.systemTemp.createTempSync('picpos_stress_');
    PathProviderPlatform.instance = FakePathProvider(docsDir.path);
    await plantDatabaseFile(docsDir);
    PendingRestore.openerOverride = (f) async => f.existsSync();
    final db = AppDatabase.forTesting();
    try {
      await db.customSelect('SELECT 1').get();
      await db.customStatement('PRAGMA foreign_keys = ON');
      final n = DateTime.now();
      try {
        await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
            name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
      } catch (_) {}
      DeltaPullService.instance.initialize(db);
      final accounts = [
        for (final a in (await db.select(db.accounts).get()).where((a) => a.accountNature == 'detail').take(8)) a.id
      ];
      expect(accounts.length, 8);
      expect(await db.refreshLedgerFastSumFlag(), isTrue);
      final userId = (await db.select(db.users).get()).first.id;
      Future<int> newParty() => db.into(db.parties).insert(PartiesCompanion.insert(name: 'طرف ورقة', isCustomer: const Value(true)));
      var partyId = await newParty();
      final wipe = DataWipeService(db);
      final rnd = Random(20261123);
      final model = <int, _E>{};
      final papers = <int>[];
      var paperSeq = 0;
      var extId = 0;
      var lineId = 0;
      // معرّفات «الخادم» لا بدّ أن تتخطّى أكبر معرّف محلي (AUTOINCREMENT يتبع الأكبر) وإلا اصطدمت بقيد محلي لاحق.
      Future<int> nextEntryId() async {
        final m = (await db.customSelect('SELECT COALESCE(MAX(id), 0) m FROM journal_entries').getSingle()).data['m'] as int;
        return extId = (m < 2000000 ? 2000000 : m) + 1;
      }

      Future<void> reserveLineIds() async {
        final m = (await db.customSelect('SELECT COALESCE(MAX(id), 0) m FROM journal_entry_lines').getSingle()).data['m'] as int;
        lineId = (m < 5000000 ? 5000000 : m);
      }
      final date = DateTime(2026, 8, 27);
      final dateSec = date.millisecondsSinceEpoch ~/ 1000;
      final counts = <String, int>{};
      final trace = <String>[];
      var maxDiff = 0.0;

      int amount() => rnd.nextInt(100) < 3
          ? 1000000 + rnd.nextInt(9000) * 1000000000 + rnd.nextInt(1000000000) // حتى ~9,000,000,000.000
          : (rnd.nextInt(10) == 0 ? 1 + rnd.nextInt(3) : 1 + rnd.nextInt(90000));

      List<(int, int, int)> balancedLines() {
        final k = 1 + rnd.nextInt(5);
        final ls = <(int, int, int)>[];
        var net = 0;
        for (var i = 0; i < k; i++) {
          final a = amount();
          final isDebit = rnd.nextBool();
          ls.add((accounts[rnd.nextInt(8)], isDebit ? a : 0, isDebit ? 0 : a));
          net += isDebit ? a : -a;
        }
        if (net != 0) ls.add((accounts[rnd.nextInt(8)], net < 0 ? -net : 0, net > 0 ? net : 0));
        return ls;
      }

      /// سطور تأتي من الخادم: قد تكون غير متوازنة وبسطر سالب (تُجرَّب الأرصدة السالبة والتعديل).
      List<(int, int, int)> pulledLines() {
        final ls = balancedLines();
        if (rnd.nextInt(4) == 0) ls.add((accounts[rnd.nextInt(8)], -(1 + rnd.nextInt(5000)), 0));
        return ls;
      }

      Map<String, dynamic> lineJson(int entryId, (int, int, int) l) => {
            'id': ++lineId,
            'entry_id': entryId,
            'account_id': l.$1,
            'debit': l.$2 / 1000,
            'credit': l.$3 / 1000,
          };

      Future<int> create(List<(int, int, int)> ls, {required bool draft, String ref = 'manual'}) => db.createJournalEntry(
            description: 'st',
            date: date,
            lines: [for (final (a, d, c) in ls) JournalLine(accountId: a, debit: d / 1000, credit: c / 1000)],
            referenceType: ref,
            asDraft: draft,
          );

      /// رأس صفّ مسحوب لقيد موجود: يحمل global_id الحقيقي (بدونه يرى حارس التصادم أن المعرّف محجوز لقيد آخر ويعيد ترقيمه).
      Future<Map<String, dynamic>> existingHeader(int id) async {
        final e = await (db.select(db.journalEntries)..where((x) => x.id.equals(id))).getSingle();
        return {'id': id, 'entry_number': e.entryNumber, 'entry_date': dateSec, 'global_id': e.globalId};
      }

      T? pick<T>(Iterable<T> it) {
        final l = it.toList();
        return l.isEmpty ? null : l[rnd.nextInt(l.length)];
      }

      /// يعكس حالة الورقة التجارية من القاعدة إلى النموذج (سطور القيود تُقرأ كما هي؛ المجاميع مستقلة).
      Future<void> syncPaper(int paperId) async {
        final es = await (db.select(db.journalEntries)
              ..where((e) => e.referenceType.equals('commercial_paper') & e.referenceId.equals(paperId)))
            .get();
        for (final e in es) {
          final ls = await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(e.id))).get();
          final m = model[e.id] ?? _E(e.id, e.isPosted, e.isDeleted, [], 'paper:$paperId');
          m.posted = e.isPosted;
          m.deleted = e.isDeleted;
          m.lines = [for (final l in ls) (l.accountId, milli(l.debit), milli(l.credit))];
          model[e.id] = m;
        }
      }

      for (var step = 0; step < 3000; step++) {
        final op = rnd.nextInt(1000);
        var name = 'noop';
        if (op < 3) {
          name = 'wipe';
          final res = await wipe.runMaintenance(MaintenanceOperation.zeroData);
          expect(res.ok, isTrue, reason: res.error);
          model.clear();
          papers.clear();
          partyId = await newParty();
        } else if (op < 170) {
          name = 'create_posted';
          final ls = balancedLines();
          final id = await create(ls, draft: false);
          model[id] = _E(id, true, false, ls, 'manual');
        } else if (op < 250) {
          name = 'create_draft';
          final ls = balancedLines();
          final id = await create(ls, draft: true);
          model[id] = _E(id, false, false, ls, 'manual', draftOrigin: true);
        } else if (op < 320) {
          name = 'approve';
          final e = pick(model.values.where((e) => e.draftOrigin && !e.posted && !e.deleted && e.lines.fold<int>(0, (s, l) => s + l.$2 - l.$3) == 0));
          if (e != null) {
            final approver = (await db.select(db.users).get()).first.id;
            await db.approveJournalEntry(e.id, approver);
            e.posted = true;
          }
        } else if (op < 380) {
          name = 'reverse';
          final e = pick(model.values.where((e) => e.posted && !e.deleted && !e.reversed && e.ref == 'manual' && e.lines.fold<int>(0, (s, l) => s + l.$2 - l.$3) == 0));
          if (e != null) {
            final id = await db.reverseJournalEntryById(entryId: e.id);
            e.reversed = true;
            if (id > 0) model[id] = _E(id, true, false, [for (final (a, d, c) in e.lines) (a, c, d)], 'manual')..reversed = true;
          }
        } else if (op < 470) {
          name = 'pull_new';
          final id = await nextEntryId();
          await reserveLineIds();
          final ls = pulledLines();
          final posted = rnd.nextInt(5) != 0;
          await DeltaPullService.instance.upsertRowForTest('journal_entries', {
            'id': id,
            'entry_number': 'ST-$id',
            'entry_date': dateSec,
            'is_posted': posted ? 1 : 0,
            'is_deleted': 0,
            'global_id': 'st-gid-$id',
            'lines': [for (final l in ls) lineJson(id, l)],
          });
          model[id] = _E(id, posted, false, ls, 'pulled');
        } else if (op < 590) {
          name = 'pull_rebuild';
          final e = pick(model.values.where((e) => !e.ref.startsWith('paper')));
          if (e != null) {
            await reserveLineIds();
            final ls = pulledLines();
            await DeltaPullService.instance.upsertRowForTest('journal_entries', {
              ...await existingHeader(e.id),
              'is_posted': e.posted ? 1 : 0,
              'is_deleted': e.deleted ? 1 : 0,
              'lines': [for (final l in ls) lineJson(e.id, l)],
            });
            e.lines = ls;
          }
        } else if (op < 690) {
          name = 'pull_flag';
          final e = pick(model.values);
          if (e != null) {
            final posted = rnd.nextBool();
            final deleted = rnd.nextInt(3) == 0;
            await DeltaPullService.instance.upsertRowForTest('journal_entries', {
              ...await existingHeader(e.id),
              'is_posted': posted ? 1 : 0,
              'is_deleted': deleted ? 1 : 0,
            });
            e.posted = posted;
            e.deleted = deleted;
          }
        } else if (op < 750) {
          name = 'pull_soft_delete';
          final e = pick(model.values.where((e) => !e.deleted));
          if (e != null) {
            await DeltaPullService.instance
                .upsertRowForTest('journal_entries', {...await existingHeader(e.id), 'deleted_at': DateTime.now().millisecondsSinceEpoch});
            e.deleted = true;
          }
        } else if (op < 810) {
          name = 'sync_json';
          final id = await nextEntryId();
          await reserveLineIds();
          final ls = balancedLines();
          await JournalSyncStrategy(db).syncFromJson({
            'journals': [
              {
                'id': id,
                'entryNumber': 'SJ-$id',
                'entryDate': date.toIso8601String(),
                'globalId': 'sj-gid-$id',
                'lines': [
                  for (final l in ls) {'id': ++lineId, 'accountId': l.$1, 'debit': l.$2 / 1000, 'credit': l.$3 / 1000},
                ],
              },
            ],
          });
          model[id] = _E(id, true, false, ls, 'sync');
        } else if (op < 850) {
          name = 'paper_post';
          final pid = await db.createCommercialPaper(
            paperNumber: 'ST-CHQ-${++paperSeq}',
            type: 'cheque',
            direction: 'received',
            partyId: partyId,
            amount: (1 + rnd.nextInt(900000)) / 1000,
            issueDate: date,
            dueDate: date.add(const Duration(days: 30)),
          );
          await db.changePaperStatus(paperId: pid, newStatus: 'collected', changedBy: userId);
          papers.add(pid);
          await syncPaper(pid);
        } else if (op < 900) {
          name = 'paper_soft_delete';
          final pid = pick(papers);
          if (pid != null) {
            final e = pick(model.values.where((e) => e.ref == 'paper:$pid' && !e.deleted && e.lines.isNotEmpty));
            if (e != null) {
              await DeltaPullService.instance
                  .upsertRowForTest('journal_entries', {...await existingHeader(e.id), 'deleted_at': DateTime.now().millisecondsSinceEpoch});
              e.deleted = true;
            }
          }
        } else if (op < 960) {
          name = 'paper_revive';
          final pid = pick(papers);
          if (pid != null) {
            await db.changePaperStatus(paperId: pid, newStatus: 'collected', changedBy: userId);
            await syncPaper(pid);
          }
        } else if (op < 997) {
          name = 'fix_unposted_auto';
          final ls = balancedLines();
          final id = await create(ls, draft: true, ref: 'sales_invoice');
          model[id] = _E(id, false, false, ls, 'sales_invoice');
          await db.fixUnpostedAutoEntries();
          for (final e in model.values.where((e) => !e.posted && e.ref == 'sales_invoice')) {
            e.posted = true;
          }
        }
        counts[name] = (counts[name] ?? 0) + 1;
        trace.add('$step:$name extId=$extId');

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
          if (stored[a] != (expected[a] ?? 0)) {
            final dbRows = await db.customSelect(
                'SELECT e.id, e.is_posted p, e.is_deleted x, e.status s, l.debit d, l.credit c FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id WHERE l.account_id = ?',
                variables: [Variable.withInt(a)]).get();
            final mine = [for (final e in model.values) if (e.lines.any((l) => l.$1 == a)) '${e.id}:${e.ref} p=${e.posted} x=${e.deleted}'];
            fail('step $step ($name) account $a: stored=${stored[a]} model=${expected[a] ?? 0}\nmodel: $mine\ndb: ${[for (final r in dbRows) '${r.data}']}\ntrace: ${trace.reversed.take(8).toList()}');
          }
        }
      }
      print('[stress] ops=$counts maxDiff|legacy-fast|=$maxDiff entries=${model.length} papers=${papers.length}');
      // مع مبالغ حتى 9e9 يفترق ترتيب الجمع العائم بين الصيغتين بأجزاء من المليون (a2_review م٣)؛ المعيار 3 خانات: أقل من نصف الألف.
      expect(maxDiff, lessThan(0.0005));
      for (final k in ['create_posted', 'pull_new', 'pull_rebuild', 'pull_flag', 'pull_soft_delete', 'sync_json', 'paper_post', 'paper_revive', 'wipe', 'reverse', 'approve']) {
        expect(counts[k] ?? 0, greaterThan(0), reason: 'العملية $k لم تُنفَّذ قط (ضعف تغطية)');
      }
      expect(counts['create_posted'], greaterThan(300));
    } finally {
      await db.close();
      PendingRestore.openerOverride = null;
      SyncInterceptor.instance = null;
      for (var i = 0; docsDir.existsSync(); i++) {
        try {
          docsDir.deleteSync(recursive: true);
        } on FileSystemException {
          if (i >= 50) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 25)));
}
