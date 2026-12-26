@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// CASH-1 على مسارات الخادم — PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/cash_customer_server_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineCashCustomerServerCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
