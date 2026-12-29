@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// م3 وح1 وح2 وح3 على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/rev1_return_cases.dart';

void main() {
  late PgTestFixture fixture;
  defineRev1ReturnCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
