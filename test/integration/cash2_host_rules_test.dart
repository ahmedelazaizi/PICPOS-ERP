// CASH-2 on the host's routes — SQLite. Twin: `test/integration_pg/…_pg_test.dart`.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/cash2_host_cases.dart';

void main() {
  late AppDatabase db;
  defineCash2HostCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
