// ن1 ون4 ون5 ون8 على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/sale_path_refusal_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineSalePathRefusalCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
