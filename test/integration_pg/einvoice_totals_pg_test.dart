@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

// الفاتورة الإلكترونية تساوي الفاتورة بالفلس، على PostgreSQL حقيقي.
import 'package:flutter_test/flutter_test.dart';

import '_support/einvoice_totals_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  defineEInvoiceTotalsCases(
    open: () async {
      fixture = await bootPgTestSchema();
      await fixture.db.customSelect('SELECT 1').get();
      return fixture.db;
    },
    close: () => fixture.tearDown(),
  );
}
