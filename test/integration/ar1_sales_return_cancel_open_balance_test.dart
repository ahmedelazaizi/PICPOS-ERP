// AR-1: cancelling a sales return gives the invoice its whole debt back. The
// PostgreSQL twin is test/integration_pg/ar1_sales_return_cancel_pg_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/ar1_return_cancel_flow.dart';

void main() {
  returnCancelTests(() async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    return db;
  });
}
