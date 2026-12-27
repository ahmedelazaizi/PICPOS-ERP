// SAFE-1 on PostgreSQL; the SQLite twin is
// test/integration/safe1_user_drawer_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/safe1_user_drawer_cases.dart';

void main() {
  late PgTestFixture fx;
  defineUserDrawerCases(
    open: () async => (fx = await bootPgTestSchema()).db,
    close: () => fx.tearDown(),
  );
}