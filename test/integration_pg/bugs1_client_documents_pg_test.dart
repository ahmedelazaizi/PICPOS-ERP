// BUGS-1 on a PostgreSQL main (cases: _support/bugs1_client_document_cases.dart).
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fleet_harness.dart';
import '_support/bugs1_client_document_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  Fleet.bindEnvironment();
  late PgTestFixture fx;
  setUp(() async => fx = await bootPgTestSchema());
  tearDown(() => fx.tearDown());

  bugs1ClientDocumentCases(mainDb: () => fx.db);
}