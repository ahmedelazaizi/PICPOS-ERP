// «ت2» — مطابقة الأستاذ على PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/reporting_sales_ledger_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PgTestFixture fx;
  reportingSalesLedgerCases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
