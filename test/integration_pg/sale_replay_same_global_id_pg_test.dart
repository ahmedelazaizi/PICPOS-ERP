// DUP-1 على PostgreSQL — السيناريوهاتُ نفسُها وزيادةُ اتصالين مستقلّين.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../integration/_support/sale_replay_scenarios.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  saleReplayScenarios(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
    second: openExtraPgConnection,
  );
}
