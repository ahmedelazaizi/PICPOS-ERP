// LOCK-1 on PostgreSQL; the SQLite twin is
// test/integration/lock1_shift_drawer_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/lock1_shift_drawer_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  defineShiftDrawerCases(
    open: () async => (fx = await bootPgTestSchema()).db,
    close: () => fx.tearDown(),
  );
}
