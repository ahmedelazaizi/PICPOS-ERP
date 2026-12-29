// الكومبو على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/combo_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineComboCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
