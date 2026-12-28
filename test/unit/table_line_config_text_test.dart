// The text of a table line is its identity: what the order stores must come back
// as the same additions, and what the kitchen ticket stores as the same line.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/line_config.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_loader.dart';
import 'package:picpos_erp/presentation/pos/services/pos_item_entry.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';

void main() {
  late AppDatabase db;
  late int dish;
  late List<ModifierGroupWithItems> groups;

  setUp(() async {
    db = AppDatabase.forTesting();
    dish = await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'S', name: 'S', salePrice: const Value(2.5)));
    Future<void> group(String name, String type, Map<String, double> items) async {
      final id = await db.createModifierGroup(name: name, type: type);
      for (final e in items.entries) {
        await db.createModifierItem(
            groupId: id, name: e.key, extraPrice: e.value);
      }
      await db.linkModifierToProduct(productId: dish, modifierGroupId: id);
    }

    await group('الحجم', 'option', {'عادي': 0, 'كبير': 1});
    await group('إضافات', 'addition', {'جبنة': 0.5, 'صوص': 0});
    await group('إزالة', 'removal', {'بصل': 0.25});
    groups = await db.getProductModifiers(dish);
  });
  tearDown(() => db.close());

  Iterable<List<SelectedModifier>> choices() sync* {
    final all = [for (final g in groups) ...modifiersOf(g)];
    yield const [];
    for (final a in all) {
      yield [a];
      for (final b in all) {
        if (a.itemId != b.itemId) yield [a, b];
      }
    }
  }

  test('every choice, with and without a note, comes back as it was', () {
    for (final note in [null, 'بلا بصل', 'حار | جداً', '+جبنة 0.500 JOD']) {
      for (final chosen in choices()) {
        final text = composeCartItemNote(chosen, note);
        if (text == null) continue;
        final back = restoreLineConfig(text, groups);
        expect(
            [for (final m in back.modifiers) (m.itemId, m.extraPrice)],
            [for (final m in chosen) (m.itemId, m.extraPrice)],
            reason: text);
        expect(back.itemNote, note, reason: text);
      }
    }
  });

  test('a text that matches no addition of today adds no surcharge, and is '
      'not lost when the note is edited', () {
    for (final text in [
      '+جبنة 0.750 JOD', // the price changed since the order
      '+فطر 0.500 JOD',
      'بلا بصل', // typed on a phone
      '+جبنة 0.500 JOD | +جبنة 0.500 JOD',
    ]) {
      final back = restoreLineConfig(text, groups);
      expect(back.modifiers, isEmpty, reason: text);
      expect(back.itemNote, text);
    }
  });

  test('the ticket mark and the offer name are not part of the line', () {
    for (final (stored, line) in [
      ('زيادة', ''),
      ('إلغاء — +جبنة', '+جبنة'),
      ('Increase — +جبنة', '+جبنة'),
      ('عرض: الفطور x2 | +جبنة', '+جبنة'),
      ('عرض: الفطور x2', ''),
      ('زيادة سكر', 'زيادة سكر'),
      (null, ''),
    ]) {
      expect(kitchenNote(stored), line, reason: '$stored');
    }
  });

  test('the marks a device may read are those both languages write', () {
    final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync())
        as Map<String, dynamic>;
    expect(kKitchenLineMarks,
        {'زيادة', 'إلغاء', en['زيادة'], en['إلغاء']});
  });

  test('a note on the new part of a line that was partly sent leaves the sent '
      'part as the kitchen has it', () {
    final app = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
    ]);
    addTearDown(app.dispose);
    final cart = app.read(cartControllerProvider.notifier);
    cart.state = app.read(cartControllerProvider).copyWith(items: [
      CartItemEntity(
          productId: dish,
          productName: 'S',
          productCode: 'S',
          quantity: 3,
          unitPrice: 2.5),
    ]);
    noteUnsentPart(cart, 0, 2, 'بلا بصل');
    expect([
      for (final i in app.read(cartControllerProvider).items)
        (i.quantity, i.note),
    ], [
      (2.0, null),
      (1.0, '📝 بلا بصل'),
    ]);
  });

  test('offers on a reopened order: the discount is not taken twice, and the '
      'free item stays one', () async {
    final app = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
      enableNegativeSalesProvider.overrideWith((ref) async => true),
    ]);
    addTearDown(app.dispose);
    await app.read(enableNegativeSalesProvider.future);
    final other = await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'P', name: 'P', salePrice: const Value(10)));
    Future<void> offer(String type, int product,
        {double? discount, int? buy, int? get}) async {
      final id = await db.into(db.offers).insert(OffersCompanion.insert(
          name: type,
          offerPrice: 0,
          offerType: Value(type),
          discountValue: Value(discount),
          buyQuantity: Value(buy),
          getQuantity: Value(get)));
      await db.into(db.offerItems).insert(OfferItemsCompanion.insert(
          offerId: id, productId: product, quantity: 1));
    }

    await offer('percentage', other, discount: 10);
    await offer('buy_x_get_y', dish, buy: 2, get: 1);
    final cart = app.read(cartControllerProvider.notifier);
    Future<void> tap(int product, double quantity) async {
      cart.addItem(
          (await app.read(productRepositoryProvider).getProductById(product))!,
          quantity: quantity);
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    Set<(int, double, double)> lines() => {
          for (final i in app.read(cartControllerProvider).items)
            (i.productId, i.quantity, i.effectivePrice),
        };
    final table = await db.createTable(name: 'T');
    final order = await TableSessionService(db).openTable(
        tableId: table, guestCount: 1, userId: null, userName: 'u');
    final dispatch = TableKitchenDispatch(db);
    Future<void> saveAndReopen() async {
      await dispatch.syncOrderToCart(order, [
        for (final i in app.read(cartControllerProvider).items)
          KitchenCartLine(
              productId: i.productId,
              productName: i.productName,
              quantity: i.quantity,
              unitPrice: i.effectivePrice,
              note: tableLineNote(i)),
      ]);
      await fillCartFromTableOrder(app.read,
          order: await db.getActiveOrderForTable(table),
          rows: await db.getTableOrderItems(order));
    }

    await tap(other, 1);
    await tap(dish, 2);
    final expected = {(dish, 1.0, 0.0), (dish, 2.0, 2.5), (other, 1.0, 9.0)};
    expect(lines(), expected);
    await saveAndReopen();
    expect(lines(), expected);
    await tap(other, 1); // every offer is worked out again
    await saveAndReopen();
    expect(await TableSessionService(db).effectiveTotal(order), 23);
    expect(lines(), {(dish, 1.0, 0.0), (dish, 2.0, 2.5), (other, 2.0, 9.0)});
  });

  group('an order opened before the upgrade', () {
    late int order;
    late TableKitchenDispatch dispatch;

    /// The old release: no text on the order row, one on the ticket.
    setUp(() async {
      dispatch = TableKitchenDispatch(db);
      final table = await db.createTable(name: 'T');
      order = await TableSessionService(db).openTable(
          tableId: table, guestCount: 1, userId: null, userName: 'u');
      await db.into(db.tableOrderItems).insert(TableOrderItemsCompanion.insert(
          tableOrderId: order,
          productId: dish,
          quantity: 3,
          unitPrice: 4,
          total: 12));
      Future<void> ticket(String number, double quantity, String? note) =>
          db.createWorkOrder(orderNumber: number, tableOrderId: order, items: [
            WorkOrderItemData(
                productId: dish,
                productName: 'S',
                quantity: quantity,
                notes: note),
          ]);
      await ticket('W1', 2, '+جبنة 0.500 JOD');
      await ticket('W2', 2, 'زيادة — +صوص | 📝 حار');
      await ticket('${kKitchenCancelPrefix}W3', 1, 'إلغاء');
    });

    test('nothing of it is cancelled or sent again', () async {
      final saved = await dispatch.savedLines(order);
      expect((await dispatch.plan(order, saved)).isEmpty, isTrue);
      expect(await dispatch.sentQuantities(order), {dish: 3.0});
    });

    test('one more is one more', () async {
      await dispatch.syncOrderToCart(order, [
        ...await dispatch.savedLines(order),
        KitchenCartLine(
            productId: dish,
            productName: 'S',
            quantity: 1,
            unitPrice: 2.5,
            note: '📝 بلا ملح'),
      ]);
      final plan =
          await dispatch.plan(order, await dispatch.savedLines(order));
      expect(plan.toCancel, isEmpty);
      expect((plan.toSend.single.quantity, plan.toSend.single.note),
          (1.0, '📝 بلا ملح'));
      expect(await TableSessionService(db).effectiveTotal(order), 14.5);
    });
  });
}
