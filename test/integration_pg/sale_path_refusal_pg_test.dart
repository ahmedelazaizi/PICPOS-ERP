@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// ن1 ون4 ون5 ون8 على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/sale_path_refusal_cases.dart';

void main() {
  late PgTestFixture fixture;
  defineSalePathRefusalCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
