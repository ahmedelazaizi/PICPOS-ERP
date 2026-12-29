// إتمام الوجبات على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/meal_completion_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineMealCompletionCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
