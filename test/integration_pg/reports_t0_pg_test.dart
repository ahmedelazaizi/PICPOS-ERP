// «ت0» على PostgreSQL: نفسُ أرقام «ن»، ويومُ 01:30 (كان يُقرأ بـUTC).
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/reports_t0_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  reportsT0Cases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
