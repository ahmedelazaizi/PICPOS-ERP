// CASH-1 على مسارات الخادم — SQLite. توأمُه: `test/integration_pg/…_pg_test.dart`.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/cash_customer_server_cases.dart';

void main() {
  late AppDatabase db;
  defineCashCustomerServerCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
