// سطر تحصيل الشيك على PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/reporting_rp4_cheque_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  reportingRp4ChequeCases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );
}
