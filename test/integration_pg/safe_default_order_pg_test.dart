// الخزنة الافتراضية على PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/safe_default_order_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  safeDefaultOrderCases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
