// أ4/أ5/أ6 على SQLite؛ توأمه على PostgreSQL في test/integration_pg.
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/rev3_treasury_cases.dart';

void main() {
  late AppDatabase db;
  defineRev3TreasuryCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
