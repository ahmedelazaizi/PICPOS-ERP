// «ت12-ب» على PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lan_host_harness.dart';
import '../helpers/pg_lan_host_harness.dart';
import '../helpers/report_share_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  late LanHost host;
  reportShareCases(
    boot: () async {
      fx = await bootPgTestSchema();
      return host = await PgLanHost.start(db: fx.db);
    },
    dispose: () async {
      await host.close();
      await fx.tearDown();
    },
  );
}
