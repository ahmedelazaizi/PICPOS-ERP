// MTOOL on PostgreSQL; the SQLite twin is
// test/integration/maintenance_tool_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/maintenance_tool_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  defineMaintenanceCases(
    open: () async => (fx = await bootPgTestSchema()).db,
    close: () => fx.tearDown(),
  );
}
