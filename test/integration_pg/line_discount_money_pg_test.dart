@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// خصمُ سطر البيع مالٌ واحدٌ عند كلِّ قارئ، على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/line_discount_money_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineLineDiscountMoneyCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
