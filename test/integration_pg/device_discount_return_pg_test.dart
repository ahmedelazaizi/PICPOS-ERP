// ن1 من الجهاز على رئيسي PostgreSQL
// (الحالات: _support/device_discount_return_cases.dart).
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fleet_harness.dart';
import '_support/device_discount_return_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  Fleet.bindEnvironment();
  late PgTestFixture fx;
  setUp(() async => fx = await bootPgTestSchema());
  tearDown(() => fx.tearDown());

  deviceDiscountReturnCases(mainDb: () => fx.db);
}
