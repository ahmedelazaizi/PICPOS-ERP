// ن1 من الجهاز على رئيسي SQLite. توأمُه على PostgreSQL:
// test/integration_pg/device_discount_return_pg_test.dart.
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fleet_harness.dart';
import '../integration_pg/_support/device_discount_return_cases.dart';

void main() {
  Fleet.bindEnvironment();
  deviceDiscountReturnCases();
}
