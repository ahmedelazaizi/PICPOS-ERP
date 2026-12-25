// RET-1 on PostgreSQL; the SQLite twin is
// test/integration/ret1_returned_invoice_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/ret1_returned_invoice.dart';
import '_support/pg_fixture.dart';

void main() {
  returnedInvoiceTests(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    return fx.db;
  });
}