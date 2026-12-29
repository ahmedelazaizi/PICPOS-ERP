@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// مخزونُ الإضافات المرتبطة على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/addon_stock_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineAddOnStockCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
