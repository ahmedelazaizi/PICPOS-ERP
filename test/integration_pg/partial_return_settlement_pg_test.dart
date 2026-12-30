@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// ع-1 وع-2 على PostgreSQL حقيقي — الحالاتُ في الملف المشترك.
import 'package:flutter_test/flutter_test.dart';

import '_support/partial_return_settlement_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  definePartialReturnSettlementCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
