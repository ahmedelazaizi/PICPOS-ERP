// PERM-1 on PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../integration/_support/perm1_purchase_race.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  tearDown(() => fixture.tearDown());
  purchaseRaceTests(() async {
    fixture = await bootPgTestSchema();
    await fixture.db.customSelect('SELECT 1').get();
    return fixture.db;
  });
}
