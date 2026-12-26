// DUP-1 على SQLite — السيناريوهاتُ في `_support/sale_replay_scenarios.dart`.
import 'package:picpos_erp/data/database/database.dart';

import '_support/sale_replay_scenarios.dart';

void main() {
  late AppDatabase db;
  saleReplayScenarios(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
