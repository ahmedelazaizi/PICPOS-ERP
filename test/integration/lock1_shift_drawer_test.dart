// LOCK-1: no shift without the user's drawer.
// The PostgreSQL twin is test/integration_pg/lock1_shift_drawer_pg_test.dart.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/lock1_shift_drawer_cases.dart';

void main() {
  late AppDatabase db;
  defineShiftDrawerCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
