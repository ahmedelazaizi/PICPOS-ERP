// PAY-1: a voucher settles the party's open invoices.
// The PostgreSQL twin is test/integration_pg/pay1_voucher_flow_pg_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/pay1_voucher_flow.dart';

void main() {
  voucherFlowTests(() async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    return db;
  });
}
