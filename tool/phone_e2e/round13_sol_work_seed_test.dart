// Opt-in round-13 data preparation only; not a phone regression-test pass.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import '../../test/pg_e2e/pg_world.dart';

void main() {
  test('prepare one receipt and blind count task without replacing round13 data', () async {
    expect(safePgConfig().database, 'picpos_qa_phone13');
    final db = extraPg();
    addTearDown(db.close);
    final result = await db.transaction(() async {
      expect(await db.getSettingValue('phone13_sol_wh_work_seeded'), isNull,
          reason: 'Refuse duplicate seed; preserve the existing round');
      final plan = await db.createCycleCountPlan(
        name: 'Phone round13 Sol count', warehouseId: 1,
        frequency: 'weekly', productsPerTask: 1,
      );
      final task = await db.generateCycleCountTask(
        planId: plan, warehouseId: 1, productsPerTask: 1, assignedTo: 6,
      );
      expect(task, greaterThan(0));
      final items = await db.getCycleCountItems(task);
      expect(items, hasLength(1));
      final order = await db.createPurchaseOrder(
        supplierId: 8, warehouseId: 1, orderDate: DateTime.now(),
        items: [PurchaseOrderItemsCompanion(
          productId: const Value(1), quantity: const Value(1),
          unitCost: const Value(6), total: const Value(6),
        )],
      );
      await db.updatePurchaseOrderStatus(order, 'confirmed');
      await db.setSetting('phone13_sol_wh_work_seeded', DateTime.now().toIso8601String());
      return {'task': task, 'order': order, 'product': items.single.productId};
    });
    await File(r'D:\qa\phone_round13\warehouse-work-seed-sol.json')
        .writeAsString(jsonEncode(result));
    // ignore: avoid_print
    print('PHONE13_REAL_WORK ${jsonEncode(result)}');
  }, skip: Platform.environment['PHONE13_SOL_SEED_WORK'] != '1');
}
