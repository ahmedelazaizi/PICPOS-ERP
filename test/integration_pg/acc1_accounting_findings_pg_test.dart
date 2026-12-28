@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// ACC-1 — PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/acc1_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineAcc1Cases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
