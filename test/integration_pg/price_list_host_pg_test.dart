@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// Channel price lists on the host — real PostgreSQL.
import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/price_list_cases.dart';

void main() {
  late PgTestFixture fixture;
  setUpAll(() async {
    fixture = await bootPgTestSchema();
    await fixture.db.customSelect('SELECT 1').get();
  });
  tearDownAll(() => fixture.tearDown());
  definePriceListCases(open: () async => fixture.db, close: () async {});
}
