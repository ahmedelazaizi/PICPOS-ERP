// Channel price lists on the host — SQLite. Twin: `test/integration_pg/…_pg_test.dart`.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/price_list_cases.dart';

void main() {
  late AppDatabase db;
  definePriceListCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
