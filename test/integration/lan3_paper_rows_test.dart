// LAN-3: rows of cheques on a network client. A full sync must not take another
// cheque's history line, and saving a voucher again must not stop at the cheque
// that was already saved.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/repositories/commercial_papers_repository_impl.dart';
import 'package:picpos_erp/services/sync/strategies/commercial_paper_sync_strategy.dart';

void main() {
  late AppDatabase db;
  late int party;

  setUp(() async {
    db = AppDatabase.forTesting();
    party = await db.insertParty(PartiesCompanion.insert(name: 'عميل'));
  });
  tearDown(() => db.close());

  Future<int> save(String gid, double amount) =>
      CommercialPapersRepositoryImpl(db).createPaper(
        paperNumber: 'N-$gid',
        type: 'cheque',
        direction: 'issued',
        partyId: party,
        amount: amount,
        issueDate: DateTime(2026),
        dueDate: DateTime(2026, 2),
        globalId: gid,
      );

  test('a new cheque from a full sync leaves another cheque its history',
      () async {
    final own = await save('own', 500);
    await db.delete(db.paperStatusHistory).go();
    final user = (await db.select(db.users).get()).first.id;
    await db.into(db.paperStatusHistory).insert(
        PaperStatusHistoryCompanion.insert(
            id: const Value(57),
            paperId: own,
            fromStatus: 'pending',
            toStatus: 'bounced',
            changedBy: user));

    await CommercialPaperSyncStrategy(db).syncFromJson({
      'commercial_papers': [
        {
          'id': 9001,
          'paperNumber': 'B',
          'type': 'cheque',
          'direction': 'received',
          'partyId': party,
          'amount': 200,
          'issueDate': '2026-01-01T00:00:00.000',
          'dueDate': '2026-02-01T00:00:00.000',
          'status': 'collected',
          'statusHistory': [
            {
              'id': 57,
              'fromStatus': 'pending',
              'toStatus': 'collected',
              'changedAt': '2026-01-05T00:00:00.000',
              'changedBy': user,
            },
          ],
        },
      ],
    });

    final lines = await db.select(db.paperStatusHistory).get();
    expect({for (final l in lines) l.paperId: l.toStatus},
        {own: 'bounced', 9001: 'collected'});
  });

  test('the same cheque saved again is the same row; other data is refused',
      () async {
    final first = await save('again', 300);
    expect(await save('again', 300), first);
    await expectLater(save('again', 400), throwsA(anything));
    expect(await db.select(db.commercialPapers).get(), hasLength(1));
  });
}
