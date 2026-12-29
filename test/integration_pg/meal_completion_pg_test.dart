@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// إتمام الوجبات على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/meal_completion_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineMealCompletionCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
