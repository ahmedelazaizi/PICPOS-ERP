@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// إلغاء المرتجعات على PostgreSQL حقيقي: الخزنة والأستاذ والتقارير بالفلس.
import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/return_cancel_money_cases.dart';

void main() {
  late PgTestFixture fixture;
  defineReturnCancelMoneyCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}