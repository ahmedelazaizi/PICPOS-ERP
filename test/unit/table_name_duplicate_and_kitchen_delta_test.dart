import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/daos/tables_checked_ext.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/line_config.dart';
import 'package:picpos_erp/domain/models/table_name_rules.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';

void main() {
  group('table names', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    test('normalisation: spaces, case, Arabic forms and digits', () {
      expect(normalizeTableName('  طاولة   ١ '), normalizeTableName('طاوله 1'));
      expect(normalizeTableName('أحمد'), normalizeTableName('احمد'));
      expect(normalizeTableName('VIP a'), normalizeTableName('vip  A'));
      expect(normalizeTableName('طاولة 1'), isNot(normalizeTableName('طاولة 2')));
    });

    test('create rejects duplicates across sections', () async {
      final s1 = await db.createSection('صالة');
      final s2 = await db.createSection('تراس');
      await db.createTableChecked(name: 'طاولة 1', sectionId: s1);
      await expectLater(db.createTableChecked(name: ' طاولة ١', sectionId: s2),
          throwsA(isA<TableNameDuplicateException>()));
      expect(await db.createTableChecked(name: 'طاولة 2', sectionId: s2), isPositive);
    });

    test('rename rejects duplicates; legacy duplicates stay editable', () async {
      final a = await db.createTableChecked(name: 'A');
      final b = await db.createTableChecked(name: 'B');
      await expectLater(db.updateTableInfoChecked(b, name: 'a'),
          throwsA(isA<TableNameDuplicateException>()));
      await db.updateTableInfoChecked(b, name: 'B2'); // fine
      // legacy duplicate created behind the guard's back:
      await db.customStatement(
          "UPDATE restaurant_tables SET name = 'A' WHERE id = $b");
      await db.updateTableInfoChecked(b, capacity: 9); // not blocked
      await db.updateTableInfoChecked(b, name: 'A', capacity: 8); // unchanged name ok
      expect(a, isNot(b));
    });

    test('inactive tables do not reserve their name', () async {
      final a = await db.createTableChecked(name: 'X');
      await db.deleteTable(a);
      expect(await db.createTableChecked(name: 'X'), isPositive);
    });
  });

  group('kitchen delta', () {
    KitchenCartLine l(int p, double q) => KitchenCartLine(
        productId: p, productName: 'p$p', quantity: q, unitPrice: 10);

    test('only new items and increases; cancellations separate', () {
      final plan = KitchenPlan.compute(
        cart: [l(1, 2), l(2, 3), l(3, 1)],
        sent: {kitchenLineKey(1): 2, kitchenLineKey(2): 1, kitchenLineKey(4): 2},
      );
      expect({for (final d in plan.toSend) d.productId: d.quantity},
          {2: 2.0, 3: 1.0});
      expect(plan.toSend.firstWhere((d) => d.productId == 2).isIncrease, isTrue);
      expect(plan.toSend.firstWhere((d) => d.productId == 3).isIncrease, isFalse);
      expect({for (final d in plan.toCancel) d.productId: d.quantity}, {4: 2.0});
    });

    test('nothing new ⇒ empty plan (no reprint)', () {
      expect(KitchenPlan.compute(cart: [l(1, 2)], sent: {kitchenLineKey(1): 2}).isEmpty, isTrue);
    });

    test('after merge + add: only the new item prints; no doubling on sync',
        () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final session = TableSessionService(db);
      final dispatch = TableKitchenDispatch(db);
      final p1 = await db
          .into(db.products)
          .insert(ProductsCompanion.insert(code: 'a', name: 'a'));
      final p2 = await db
          .into(db.products)
          .insert(ProductsCompanion.insert(code: 'b', name: 'b'));
      Future<int> open(String n, Map<int, double> lines) async {
        final t = await db.createTable(name: n);
        final o = await session.openTable(
            tableId: t, guestCount: 1, userId: null, userName: 'u');
        for (final e in lines.entries) {
          await db.addOrUpdateTableOrderItem(
              orderId: o, productId: e.key, quantity: e.value, unitPrice: 10);
          await db.createWorkOrder(
              orderNumber: 'WO-$n-${e.key}',
              items: [
                WorkOrderItemData(
                    productId: e.key, productName: 'x', quantity: e.value)
              ],
              tableOrderId: o);
        }
        return t;
      }

      final a = await open('A', {p1: 2});
      final b = await open('B', {p1: 1, p2: 1});
      await session.mergeOrders(
          sourceTableId: a, targetTableId: b, userId: null, userName: 'u');
      final order = (await db.getActiveOrderForTable(b))!;

      // Cart as loaded from the order (all 4 units) + one new p2.
      final cart = [l(p1, 3), l(p2, 2)];
      final plan = await dispatch.plan(order.id, cart);
      expect({for (final d in plan.toSend) d.productId: d.quantity}, {p2: 1.0});
      expect(plan.toCancel, isEmpty);

      await dispatch.syncOrderToCart(order.id, cart);
      final rows = await db.getTableOrderItems(order.id);
      expect(rows.fold<double>(0, (s, r) => s + r.quantity), 5,
          reason: '3 + 2, not doubled');
      expect((await db.getActiveOrderForTable(b))!.total, 50);

      // Removing a sent unit ⇒ cancellation, order shrinks.
      final plan2 = await dispatch.plan(order.id, [l(p1, 2), l(p2, 1)]);
      expect({for (final d in plan2.toCancel) d.productId: d.quantity},
          {p1: 1.0});
    });
  });
}
