// AR-1: one ceiling and one status rule for every way of paying an invoice.
// The PostgreSQL twin is test/integration_pg/ar1_payment_paths_pg_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/ar1_payment_paths.dart';

void main() {
  paymentPathTests(() async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    return db;
  });
}
