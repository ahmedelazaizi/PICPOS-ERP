// FIX-40: editing or voiding an invoice settled by a voucher or a cheque.
// The PostgreSQL twin is test/integration_pg/fix40_settled_invoice_pg_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/fix40_settled_invoice.dart';

void main() {
  settledInvoiceTests(() async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    return db;
  });
}