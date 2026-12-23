// AR-1 on PostgreSQL; the SQLite twin is
// test/integration/ar1_sales_return_cancel_open_balance_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/ar1_return_cancel_flow.dart';
import '_support/pg_fixture.dart';

void main() {
  returnCancelTests(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    return fx.db;
  });
}
