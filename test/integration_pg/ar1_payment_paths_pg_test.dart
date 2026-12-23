// AR-1 on PostgreSQL; the SQLite twin is
// test/integration/ar1_payment_paths_single_rule_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/ar1_payment_paths.dart';
import '_support/pg_fixture.dart';

void main() {
  paymentPathTests(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    return fx.db;
  });
}
