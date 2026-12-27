// SAFE-1: one cash drawer per user.
// The PostgreSQL twin is test/integration_pg/safe1_user_drawer_pg_test.dart.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/safe1_user_drawer_cases.dart';

void main() {
  late AppDatabase db;
  defineUserDrawerCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}