// AR-1 / D1-D3 on PostgreSQL; the SQLite twin is
// test/integration/ar1_open_balance_single_definition_test.dart.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/ar1_open_balance_scenarios.dart';
import '_support/pg_fixture.dart';

void main() {
  test('every reader shows the same open balance on PostgreSQL', () async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    await expectOneOpenBalance(
        fx.db, await seedOpenBalanceScenarios(fx.db));
  });
}
