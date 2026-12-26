@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// CASH-2 on the host's routes — real PostgreSQL.
import 'package:flutter_test/flutter_test.dart';

import '_support/cash2_host_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineCash2HostCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
