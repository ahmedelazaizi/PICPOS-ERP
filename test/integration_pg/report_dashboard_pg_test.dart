// «ت13» على PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/report_dashboard_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PgTestFixture fx;
  reportDashboardCases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
