// إلغاء المرتجع التالف على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/damaged_return_cancel_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineDamagedReturnCancelCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}