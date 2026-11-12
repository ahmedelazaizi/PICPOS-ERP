// v200 — commercial_papers.branch_id: new papers store the creating branch
// (explicit, else the safe's branch); old papers are backfilled best-effort
// from the safe's branch and never overwritten. Posting is untouched.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int partyId;
  late int branchA;
  late int branchB;
  late int safeA; // belongs to branch A
  late int safeNoBranch;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    partyId = await db.into(db.parties)
        .insert(PartiesCompanion.insert(name: 'Cheque party'));
    branchA = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'A'));
    branchB = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'B'));
    safeA = await db.into(db.safes).insert(
        SafesCompanion.insert(name: 'Safe A', branchId: Value(branchA)));
    safeNoBranch =
        await db.into(db.safes).insert(SafesCompanion.insert(name: 'Safe none'));
  });
  tearDown(() => db.close());

  Future<int?> branchOf(int paperId) async => (await db.getCommercialPaper(paperId))!.branchId;

  Future<int> create(String number, {int? safeId, int? branchId}) =>
      db.createCommercialPaper(
        paperNumber: number, type: 'cheque', direction: 'received',
        partyId: partyId, amount: 100, issueDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 30)),
        safeId: safeId, branchId: branchId,
      );

  Future<int> legacyPaper(String number, {int? safeId}) =>
      db.into(db.commercialPapers).insert(CommercialPapersCompanion.insert(
        paperNumber: number, type: 'cheque', direction: 'received',
        partyId: partyId, amount: 50, issueDate: DateTime.now(),
        dueDate: DateTime.now(), safeId: Value(safeId),
      ));

  group('new papers', () {
    test('an explicit creating branch is stored', () async {
      expect(await branchOf(await create('N-1', branchId: branchB)), branchB);
    });

    test('the explicit branch wins over the safe\'s branch', () async {
      expect(await branchOf(await create('N-2', safeId: safeA, branchId: branchB)),
          branchB);
    });

    test('without an explicit branch the safe\'s branch is used', () async {
      expect(await branchOf(await create('N-3', safeId: safeA)), branchA);
    });

    test('no branch is derivable: NULL (not an error)', () async {
      expect(await branchOf(await create('N-4')), isNull);
      expect(await branchOf(await create('N-5', safeId: safeNoBranch)), isNull);
    });

    test('creation still posts its journal entry as before', () async {
      final id = await create('N-6', safeId: safeA, branchId: branchA);
      final entries = await (db.select(db.journalEntries)
            ..where((e) => e.referenceId.equals(id) &
                e.referenceType.like('%paper%')))
          .get();
      expect(entries, isNotEmpty);
    });
  });

  group('backfill of existing papers', () {
    test('fills papers from their safe\'s branch, leaves the rest NULL',
        () async {
      final fromSafe = await legacyPaper('L-1', safeId: safeA);
      final noSafe = await legacyPaper('L-2');
      final safeWithoutBranch = await legacyPaper('L-3', safeId: safeNoBranch);
      expect(await branchOf(fromSafe), isNull, reason: 'precondition');

      await db.backfillCommercialPaperBranches();

      expect(await branchOf(fromSafe), branchA);
      expect(await branchOf(noSafe), isNull);
      expect(await branchOf(safeWithoutBranch), isNull);
    });

    test('never overwrites a branch that is already set; re-run is idempotent',
        () async {
      final kept = await legacyPaper('L-4', safeId: safeA);
      await (db.update(db.commercialPapers)..where((p) => p.id.equals(kept)))
          .write(CommercialPapersCompanion(branchId: Value(branchB)));

      await db.backfillCommercialPaperBranches();
      await db.backfillCommercialPaperBranches();

      expect(await branchOf(kept), branchB);
    });

    test('the v200 ensure step performs the backfill', () async {
      final id = await legacyPaper('L-5', safeId: safeA);
      await db.ensureInventoryLocationsV200();
      expect(await branchOf(id), branchA);
    });
  });
}
