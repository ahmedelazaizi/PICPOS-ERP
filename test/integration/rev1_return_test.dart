// م3 وح1 وح2 وح3 على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/rev1_return_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineRev1ReturnCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
