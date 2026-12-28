// DEL-1 on SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '_support/product_deletion_cases.dart';

void main() {
  late AppDatabase db;
  tearDown(() => db.close());
  productDeletionTests(() async => db = AppDatabase.forTesting());
}
