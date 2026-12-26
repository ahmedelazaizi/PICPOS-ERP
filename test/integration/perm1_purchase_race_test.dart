// PERM-1 on SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import '_support/perm1_purchase_race.dart';

void main() {
  final opened = <AppDatabase>[];
  tearDown(() async {
    for (final db in opened) {
      await db.close();
    }
    opened.clear();
  });
  purchaseRaceTests(() async {
    final db = AppDatabase.forTesting();
    opened.add(db);
    return db;
  });
}
