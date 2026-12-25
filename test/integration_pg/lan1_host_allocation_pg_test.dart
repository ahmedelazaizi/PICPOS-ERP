// LAN-1 with a PostgreSQL host; the SQLite twin is
// test/integration/lan1_host_allocation_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';

import '_support/lan1_host_allocation.dart';
import '_support/pg_fixture.dart';

void main() {
  hostAllocationTests(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    return fx.db;
  });
}
