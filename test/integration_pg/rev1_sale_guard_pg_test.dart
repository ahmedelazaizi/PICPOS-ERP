@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// أ1 وأ2 وأ3 وأ11 على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/rev1_sale_guard_cases.dart';

void main() {
  late PgTestFixture fixture;
  defineRev1SaleGuardCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
