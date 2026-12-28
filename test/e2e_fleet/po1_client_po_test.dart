// PO-1: client device -> SQLite main. Scenario: ../helpers/po1_client_cycle.dart
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fleet_harness.dart';
import '../helpers/po1_client_cycle.dart';

void main() {
  Fleet.bindEnvironment();
  po1ClientCycle();
}
