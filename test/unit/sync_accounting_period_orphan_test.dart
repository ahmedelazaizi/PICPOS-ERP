// DEFECT-100: an accounting period whose fiscal year is not present locally is
// skipped (warning) instead of failing the whole table with FK 787, and no
// orphan row is ever written.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/sync/strategies/accounting_period_sync_strategy.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('period of a missing fiscal year is skipped; valid one is written',
      () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final years = await db.select(db.fiscalYears).get();
    expect(years, isNotEmpty, reason: 'test db seeds a fiscal year');
    final okYear = years.first.id;
    const missingYear = 987654;
    Map<String, dynamic> p(int id, int year, int month) => {
          'id': id,
          'fiscalYearId': year,
          'name': 'P$id',
          'month': month,
          'year': 2099,
          'startDate': '2099-0$month-01T00:00:00.000',
          'endDate': '2099-0$month-28T00:00:00.000',
          'isClosed': false,
          'globalId': 'orphan-test-$id',
        };
    await AccountingPeriodSyncStrategy(db).syncFromJson({
      'accounting_periods': [p(900001, missingYear, 1), p(900002, okYear, 2)],
    });
    final rows = await db.select(db.accountingPeriods).get();
    expect(rows.where((r) => r.id == 900001), isEmpty, reason: 'no orphan');
    expect(rows.where((r) => r.id == 900002), hasLength(1));
  });
}
