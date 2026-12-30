// ع-1 وع-2 على SQLite — الحالاتُ في الملف المشترك.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/partial_return_settlement_cases.dart';

void main() {
  late AppDatabase db;
  definePartialReturnSettlementCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
