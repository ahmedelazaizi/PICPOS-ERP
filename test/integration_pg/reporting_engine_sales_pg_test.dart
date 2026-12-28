// «ت2» على PostgreSQL: الأرقام نفسها.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/reporting_sales_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  reportingSalesCases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
