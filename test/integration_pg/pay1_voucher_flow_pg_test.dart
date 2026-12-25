// PAY-1 on PostgreSQL; the SQLite twin is
// test/integration/pay1_voucher_flow_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/pay1_voucher_flow.dart';
import '_support/pg_fixture.dart';

void main() {
  voucherFlowTests(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    return fx.db;
  });
}
