// FIX-40 on PostgreSQL; the SQLite twin is
// test/integration/fix40_settled_invoice_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/fix40_settled_invoice.dart';
import '_support/pg_fixture.dart';

void main() {
  settledInvoiceTests(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    return fx.db;
  });
}