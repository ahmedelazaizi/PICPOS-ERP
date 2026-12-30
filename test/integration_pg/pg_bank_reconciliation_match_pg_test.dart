// المطابقةُ البنكيّةُ على PostgreSQL تمرُّ بدالتَي الـDAO نفسيهما.
//
// `isNotValue(x)` يبثّه Drift ‏`IS NOT $n`، وهو خطأُ صياغةٍ على PostgreSQL
// (‏42601) — فكانت `manualMatchStatement` تسقط على الرئيسي قبل أن تفحص شيئاً.

@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

import '_support/pg_fixture.dart';

void main() {
  late AppDatabase db;
  late int bankId;
  late int journalLineId;

  final opDate = DateTime(2026, 5, 10);

  Future<int> account(String code, String name) async =>
      (await db.getAccountByCode(code))?.id ??
      await db.createAccount(code: code, name: name, accountType: 'asset');

  Future<void> statement(String? reference) => db.importBankStatementLines(
        bankAccountId: bankId,
        batchId: 'B-PG',
        lines: [
          {
            'date': opDate,
            'reference': reference,
            'description': 'DEP-1',
            'debit': 0.0,
            'credit': 500.0,
            'balance': 500.0,
          },
        ],
      );

  setUp(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    db = fx.db;
    final cashId = await account('1110', 'النقدية');
    bankId = await account('1120', 'البنك الأهلي');
    await db.createJournalEntry(
      description: 'DEP-1',
      date: opDate,
      lines: [
        JournalLine(accountId: bankId, debit: 500),
        JournalLine(accountId: cashId, credit: 500),
      ],
    );
    journalLineId = (await (db.select(db.journalEntryLines)
              ..where((l) => l.accountId.equals(bankId)))
            .getSingle())
        .id;
  });

  test('المطابقةُ اليدويّة: تقع، وتقبل إعادةَ السطرِ نفسِه، وترفض غيرَه',
      () async {
    await statement('DEP-1');
    await statement('DEP-1');
    final lines = await db.getUnmatchedStatementLines(bankId);
    Future<void> match(int statementLineId) => db.manualMatchStatement(
        statementLineId: statementLineId, journalLineId: journalLineId);

    await match(lines[0].id);
    await match(lines[0].id);
    await expectLater(match(lines[1].id), throwsStateError);

    final open = await db.getUnmatchedStatementLines(bankId);
    expect(open.map((l) => l.id), [lines[1].id]);
  });

  for (final reference in ['DEP-1', null]) {
    test('المطابقةُ الآليّة بمرجع $reference تقع', () async {
      await statement(reference);

      expect(await db.autoMatchStatementLines(bankId), 1);
    });
  }
}
