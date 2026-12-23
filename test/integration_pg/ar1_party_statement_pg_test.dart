// AR-1 / A1: getPartyStatement failed on PostgreSQL for every party except the
// cash customer (42804, "argument of OR must be type boolean, not type
// integer"). The same data set runs on both engines and must agree row by row.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '_support/ar1_statement_seed.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  late AppDatabase lite;
  late StatementSeed pgSeed;
  late StatementSeed liteSeed;

  setUpAll(() async {
    fx = await bootPgTestSchema();
    lite = AppDatabase.forTesting();
    pgSeed = await seedPartyStatements(fx.db);
    liteSeed = await seedPartyStatements(lite);
  });

  tearDownAll(() async {
    await lite.close();
    await fx.tearDown();
  });

  for (final MapEntry(key: who, value: closing) in statementClosing.entries) {
    for (final (scope, expected) in [
      ('no branch', closing.all),
      ('branch A', closing.a),
      ('branch B', closing.b),
    ]) {
      test('$who, $scope: PostgreSQL matches SQLite', () async {
        Future<List<PartyStatementEntry>> read(
            AppDatabase db, StatementSeed seed) {
          return db.getPartyStatement(
            seed.parties[who]!,
            fromDate: statementFrom,
            toDate: statementTo,
            branchId: switch (scope) {
              'branch A' => seed.branchA,
              'branch B' => seed.branchB,
              _ => null,
            },
          );
        }

        final sqlite = await read(lite, liteSeed);
        final postgres = await read(fx.db, pgSeed);
        expect(sqlite.last.balance, closeTo(expected, 0.0001));
        expect(statementRows(postgres), statementRows(sqlite));
      });
    }
  }

  test('the ledger fast-sum check never sends its SQLite syntax to PostgreSQL',
      () async {
    // `is_posted IS NOT 0` (accounting_dao_writes.dart) is SQLite-only.
    expect(await fx.db.refreshLedgerFastSumFlag(), isFalse);
    expect(await fx.db.ledgerFastSumUsable(), isFalse);
  });
}
