// FIX-A (ث-1) على SQLite — الحالاتُ في `_support/fixa_return_cases.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/fixa_return_cases.dart';

void main() {
  late AppDatabase db;
  defineRoundedWalkInReturnCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
