// QA fixture adjustment only, not a product fix or phone-test pass.
// Record DEFECT-094 before using this: M1 picks the first unordered warehouse.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import '../../test/pg_e2e/pg_world.dart';

void main() {
  test('scope round13 advanced QA user to the seeded selling warehouse', () async {
    expect(safePgConfig().database, 'picpos_qa_phone13');
    final db = extraPg();
    addTearDown(db.close);
    final user = await (db.select(db.users)..where((u) => u.username.equals('advanced'))).getSingle();
    expect(user.id, 3);
    final warehouse = await (db.select(db.warehouses)..where((w) => w.id.equals(1))).getSingle();
    expect(warehouse.branchId, 1);
    final existing = await (db.select(db.userWarehouseAccess)..where((a) => a.userId.equals(user.id))).get();
    expect(existing, isEmpty, reason: 'Do not replace an existing QA access configuration');
    await db.setUserWarehouseAccess(user.id, [warehouse.id]);
    final saved = await (db.select(db.userWarehouseAccess)..where((a) => a.userId.equals(user.id))).get();
    expect(saved.map((a) => a.warehouseId), [1]);
    // ignore: avoid_print
    print('ROUND13_ADVANCED_SCOPE warehouse=1; role and discount permissions unchanged');
  }, skip: Platform.environment['PHONE13_SOL_SCOPE'] != '1');
}
