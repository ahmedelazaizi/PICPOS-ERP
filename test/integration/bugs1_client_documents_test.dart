// BUGS-1: the purchase date and the damaged mark of a client device, SQLite
// main. The PostgreSQL twin is test/integration_pg/bugs1_client_documents_pg_test.dart.
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fleet_harness.dart';
import '../integration_pg/_support/bugs1_client_document_cases.dart';

void main() {
  Fleet.bindEnvironment();
  bugs1ClientDocumentCases();
}