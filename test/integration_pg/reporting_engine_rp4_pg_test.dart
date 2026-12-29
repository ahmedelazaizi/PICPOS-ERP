// «ت3-ج» على PostgreSQL: الأرقام نفسها.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/reporting_rp4_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  reportingRp4Cases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
