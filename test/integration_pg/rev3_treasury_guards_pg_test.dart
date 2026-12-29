// أ4/أ5/أ6 على PostgreSQL؛ توأمه test/integration/rev3_treasury_guards_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/pg_fixture.dart';
import '_support/rev3_treasury_cases.dart';

void main() {
  late PgTestFixture fx;
  defineRev3TreasuryCases(
    open: () async => (fx = await bootPgTestSchema()).db,
    close: () => fx.tearDown(),
  );
}
