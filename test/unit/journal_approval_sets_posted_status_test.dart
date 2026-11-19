// DEFECT-091: اعتماد قيد مسودّة (journal.approve من الهاتف أو الاعتماد اليدوي)
// كان يضبط is_posted=1 ويترك status='draft'، بينما القيد المُرحَّل يدوياً
// 'posted' والمرفوض 'rejected'. الاعتماد يجب أن يضبط status='posted' في
// المعاملة نفسها، وأن يظهر القيد في الأستاذ وميزان المراجعة، ويُصحَّح ما اعتُمد
// سابقاً بالإقلاع (repairApprovedDraftJournalStatus).
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';

void main() {
  late AppDatabase db;
  late DriftAccountingRepository repo;
  late Account cash;
  late Account sales;
  final day = DateTime(2026, 8, 27);

  setUp(() async {
    db = AppDatabase.forTesting();
    repo = DriftAccountingRepository(db);
    final all = await repo.getAllAccounts();
    cash = all.firstWhere((a) => a.code == '1111' && a.accountNature == 'detail');
    sales = all.firstWhere((a) => a.code.startsWith('41') && a.accountNature == 'detail');
  });
  tearDown(() => db.close());

  Future<int> makeDraft() => db.createDraftJournalEntry(
        description: 'مسودة من الهاتف',
        date: day,
        lines: [
          JournalLine(accountId: cash.id, debit: 500, credit: 0),
          JournalLine(accountId: sales.id, debit: 0, credit: 500),
        ],
      );

  Future<int> approver() async => (await db.select(db.users).get()).first.id;

  Future<Map<String, Object?>> raw(int id) async => (await db
          .customSelect('SELECT status, is_posted, needs_approval FROM journal_entries WHERE id = ?',
              variables: [Variable.withInt(id)])
          .getSingle())
      .data;

  test('المسودّة قبل الاعتماد: status=draft وغير مرحَّلة', () async {
    final id = await makeDraft();
    final r = await raw(id);
    expect(r['status'], 'draft');
    expect(r['is_posted'], anyOf(0, false));
  });

  test('الاعتماد يضبط status=posted مع is_posted ويظهر في الأستاذ والميزان', () async {
    final id = await makeDraft();
    await db.approveJournalEntry(id, await approver());

    final r = await raw(id);
    expect(r['status'], 'posted');
    expect(r['is_posted'], anyOf(1, true));
    expect(r['needs_approval'], anyOf(0, false));

    final ledger = await db.getAccountLedger(cash.id, DateTime(2026, 1, 1), DateTime(2026, 12, 31));
    expect(ledger.any((l) => l['entry_id'] == id), isTrue);

    final tb = await db.getTrialBalance(DateTime(2026, 1, 1), DateTime(2026, 12, 31));
    final total = tb.firstWhere((r) => r['id'] == -1);
    expect(total['movementDebit'], 500);
    expect(total['movementCredit'], 500);
  });

  test('الرفض يبقى rejected ولا يتأثر', () async {
    final id = await makeDraft();
    await db.rejectJournalEntry(id, await approver(), reason: 'خطأ');
    expect((await raw(id))['status'], 'rejected');
  });

  test('إصلاح الإقلاع: draft+is_posted يصير posted، والمسودّة والمرفوض والمرحَّل لا يُمسّون', () async {
    final stale = await makeDraft();
    await db.customStatement("UPDATE journal_entries SET is_posted = 1 WHERE id = ?", [stale]);
    final pending = await makeDraft();
    final rejected = await makeDraft();
    await db.rejectJournalEntry(rejected, await approver(), reason: 'x');

    expect(await db.repairApprovedDraftJournalStatus(), 1);
    expect((await raw(stale))['status'], 'posted');
    expect((await raw(pending))['status'], 'draft');
    expect((await raw(rejected))['status'], 'rejected');

    expect(await db.repairApprovedDraftJournalStatus(), 0, reason: 'متعادل');
  });
}
