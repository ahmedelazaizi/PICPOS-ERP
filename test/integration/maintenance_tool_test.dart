// MTOOL on SQLite; the PostgreSQL twin is
// test/integration_pg/maintenance_tool_pg_test.dart.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/maintenance_tool_cases.dart';

void main() {
  late AppDatabase db;
  defineMaintenanceCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
