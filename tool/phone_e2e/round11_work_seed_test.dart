// Opt-in data preparation, not a regression-test or device-test pass.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import '../../test/pg_e2e/pg_world.dart';

void main() {
  test(
    'prepare one real receipt and count task for phone round 11',
    () async {
      final config = safePgConfig();
      expect(config.database, 'picpos_qa_phone11');
      final db = extraPg();
      addTearDown(db.close);
      final result = await db.transaction(() async {
        expect(
          await db.getSettingValue('phone11_wh_work_seeded'),
          isNull,
          reason: 'Never duplicate or overwrite this round work',
        );
        final plan = await db.createCycleCountPlan(
          name: 'Phone round11 count',
          warehouseId: 1,
          frequency: 'weekly',
          productsPerTask: 1,
        );
        final task = await db.generateCycleCountTask(
          planId: plan,
          warehouseId: 1,
          productsPerTask: 1,
          assignedTo: 6,
        );
        expect(task, greaterThan(0));
        final items = await db.getCycleCountItems(task);
        expect(items, hasLength(1));
        final order = await db.createPurchaseOrder(
          supplierId: 8,
          warehouseId: 1,
          orderDate: DateTime.now(),
          items: [
            PurchaseOrderItemsCompanion(
              productId: const Value(1),
              quantity: const Value(1),
              unitCost: const Value(6),
              total: const Value(6),
            ),
          ],
        );
        await db.updatePurchaseOrderStatus(order, 'confirmed');
        await db.setSetting(
          'phone11_wh_work_seeded',
          DateTime.now().toIso8601String(),
        );
        return {
          'task': task,
          'order': order,
          'product': items.single.productId,
        };
      });
      await File(
        r'D:\qa\phone_round11\warehouse-work-seed.json',
      ).writeAsString(jsonEncode(result));
      // ignore: avoid_print
      print('PHONE11_REAL_WORK ${jsonEncode(result)}');
    },
    skip: Platform.environment['PHONE11_SEED_WORK'] != '1',
  );
}
