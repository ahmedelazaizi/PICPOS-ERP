import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/balance_sheet_closed_year_cases.dart';

void main() {
  balanceSheetClosedYearCases(() async => AppDatabase.forTesting(),
      release: (db) => db.close());
}
