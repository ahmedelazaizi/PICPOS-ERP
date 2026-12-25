// LAN-1 on SQLite; the PostgreSQL twin is
// test/integration_pg/lan1_host_allocation_pg_test.dart.
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/lan1_host_allocation.dart';

void main() {
  hostAllocationTests(() async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    return db;
  });
}
