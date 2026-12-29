// واجهةُ الكومبو: نافذةُ الاختيار، وسطرُ الوجبة في جدول السلّة، وسلّةُ الطاولة،
// وتبويبا «الوجبة» و«الإتاحة والمحطات» في بطاقة الصنف، بلا فيضٍ على 1366×768
// و1100×700. لقطاتٌ للمراجعة: `COMBO_SHOTS=<مجلّد>`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/combo_providers.dart';
import 'package:picpos_erp/data/providers/price_list_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/data/repositories/combo_repository.dart';
import 'package:picpos_erp/data/repositories/product_routing_repository.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/combo_menu.dart';
import 'package:picpos_erp/domain/models/order_cart_rows.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/presentation/item_card_picpos/providers/item_card_actions.dart';
import 'package:picpos_erp/presentation/item_card_picpos/widgets/item_combo_tab.dart';
import 'package:picpos_erp/presentation/item_card_picpos/widgets/item_routing_tab.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/configurator/combo_choice_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/table_pos/table_pos_cart_panel.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_items_table.dart';

import '../helpers/pump_live.dart';
import '../helpers/screenshot_fonts.dart';

const _menu = ComboMenu([
  ComboMenuGroup(
      name: 'الرئيسي', choices: [ComboChoice(gid: 's', name: 'شاورما دجاج')]),
  ComboMenuGroup(name: 'الطبق الجانبي', choices: [
    ComboChoice(gid: 'f', name: 'بطاطا', isDefault: true),
    ComboChoice(gid: 'o', name: 'حلقات بصل', extraPrice: 0.25),
  ]),
  ComboMenuGroup(name: 'المشروب', choices: [
    ComboChoice(gid: 'c', name: 'مشروب غازي'),
    ComboChoice(gid: 'j', name: 'عصير', extraPrice: 0.3),
  ]),
  ComboMenuGroup(name: 'الصوصات', minSelect: 0, maxSelect: 3, choices: [
    ComboChoice(gid: 'g', name: 'ثومية'),
    ComboChoice(gid: 't', name: 'حار', quantity: 2),
  ]),
]);

const _meal = ProductEntity(
    id: 1,
    code: 'M1',
    name: 'وجبة شاورما',
    salePrice: 3.5,
    costPrice: 0,
    currentStock: 0,
    minStock: 0,
    trackInventory: false);

void main() {
  final shots = Platform.environment['COMBO_SHOTS'];

  Future<void> pump(WidgetTester tester, Widget child, Size size,
      {ProviderContainer? container}) async {
    if (shots != null) await tester.runAsync(loadScreenshotFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container ?? ProviderContainer(),
      child: MaterialApp(
        theme: PicPosTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, page) =>
            RepaintBoundary(key: const Key('shot'), child: page),
        home: Scaffold(body: child),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    if (shots == null) return;
    final boundary = tester
        .renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  const wide = Size(1366, 768);
  const narrow = Size(1100, 700);
  for (final size in const [wide, narrow]) {
    final tag = '${size.width.toInt()}';

    testWidgets('نافذةُ الوجبة $tag: لا تأكيد قبل المشروب، والإجماليُّ حيّ',
        (tester) async {
      ComboChoiceResult? result;
      await pump(
          tester,
          Builder(
              builder: (context) => TextButton(
                  onPressed: () async => result = await ComboChoiceDialog.show(
                      context,
                      productName: 'وجبة شاورما',
                      menu: _menu,
                      unitPrice: 3.5,
                      quantity: 1),
                  child: const Text('open'))),
          size);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      FilledButton confirm() => tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'تأكيد الاختيارات'));
      expect(confirm().onPressed, isNull);
      expect(find.text('تشمل الوجبة: شاورما دجاج'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('combo-choice-j')));
      await tester.tap(find.byKey(const ValueKey('combo-choice-g')));
      await tester.tap(find.byKey(const ValueKey('combo-choice-g')));
      await tester.tap(find.byKey(const ValueKey('combo-choice-t')));
      // الرابعُ فوق الحدّ.
      await tester.tap(find.byKey(const ValueKey('combo-choice-t')));
      await tester.tap(find.byKey(const ValueKey('configurator-plus')));
      await tester.pumpAndSettle();
      expect(find.textContaining('7.600'), findsOneWidget);
      await shoot(tester, 'dialog_$tag');
      await tester.tap(find.byKey(const ValueKey('combo-less-g')));
      await tester.pumpAndSettle();
      confirm().onPressed!();
      await tester.pumpAndSettle();
      expect(result!.choices, ['s', 'f', 'j', 'g', 't']);
      expect(result!.quantity, 2);
    });

  }

  // اختبارُ قاعدةٍ حيّةٍ لكلّ شاشة، والمقاسان فيه: إغلاقُ القاعدة ينتظر ساعةَ الاختبار.
  {
    const size = wide;
    testWidgets('السلّتان: الوجبةُ سطرٌ بسعرها ومكوّناتُها تحته بلا أسعار',
        (tester) async {
      final db = AppDatabase.forTesting();
      Future<int> product(String name, double price, bool stock) =>
          db.insertProduct(ProductsCompanion.insert(
              code: name,
              name: name,
              salePrice: Value(price),
              trackInventory: Value(stock)));
      late List<CartItemEntity> lines;
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        posCartItemScaleProvider.overrideWith((ref) async => 1.0),
        quickSalePolicyProvider
            .overrideWith((ref) async => const QuickSalePolicyValues({})),
        currentUserPermissionsProvider
            .overrideWith((ref) async => const ['system_admin']),
      ]);
      await tester.runAsync(() async {
        final meal = await product('وجبة شاورما', 3.5, false);
        final gids = <String>[];
        for (final (i, (name, price, extra)) in const [
          ('شاورما دجاج', 2.5, 0.0),
          ('بطاطا', 1.0, 0.0),
          ('عصير', 0.5, 0.3),
        ].indexed) {
          gids.add(await db.addComboItem(
              groupId: await db.saveComboGroup(
                  productId: meal, name: name, sortOrder: i),
              componentProductId: await product(name, price, true),
              extraPrice: extra));
        }
        final cart = container.read(cartControllerProvider.notifier);
        await cart.addMeal(
            (await container.read(productRepositoryProvider).getProductById(meal))!,
            gids,
            quantity: 2,
            price: 3.5);
        cart.addItem(const ProductEntity(
            id: 900,
            code: 'W',
            name: 'ماء',
            salePrice: 0.35,
            costPrice: 0,
            currentStock: 9,
            minStock: 0,
            trackInventory: false));
        lines = container.read(cartControllerProvider).items;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await pump(
          tester,
          Row(children: [
            SizedBox(
              width: 600,
              child: PicPosItemsTable(
                  selectedIndex: 0,
                  onSelect: (_) {},
                  onRemove: (_) {},
                  onEdit: (_) {}),
            ),
            Expanded(
              child: TablePosCartPanel(
                rows: orderCartRows(items: lines, sent: const {}),
                stateKnown: true,
                onUpdateQuantity: (_, _) {},
                onRemove: (_) {},
                onAddNote: (_) {},
                onCorrectSent: (_) {},
                onClearFresh: () {},
                onClearTable: () {},
              ),
            ),
          ]),
          size,
          container: container);
      final table = find.byType(PicPosItemsTable);
      Finder inTable(String text) =>
          find.descendant(of: table, matching: find.text(text));
      expect(inTable('7.600'), findsOneWidget);
      expect(inTable('3.800'), findsOneWidget);
      expect(inTable('0.000'), findsNothing);
      expect(inTable('• 2 × عصير'), findsOneWidget);
      expect(inTable('2 سطور'), findsOneWidget);
      expect(find.byKey(const ValueKey('qs-meal-part-2')), findsOneWidget);
      expect(find.byKey(const Key('cart_rows')), findsOneWidget);
      expect(find.textContaining('- عصير'), findsOneWidget);
      expect(find.text('2 سطور · 2 غير مرسلة'), findsOneWidget);
      await shoot(tester, 'carts_1366');
      tester.view.physicalSize = narrow;
      await tester.pumpAndSettle();
      await shoot(tester, 'carts_1100');
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await pumpLive(tester, 'إغلاق القاعدة', db.close);
    });

    testWidgets('بطاقةُ الصنف: تعريفُ وجبةٍ وإطفاءُ قناةٍ ومحطّةٌ خاصّة',
        (tester) async {
      final db = AppDatabase.forTesting();
      late int bar;
      await tester.runAsync(() async {
        await db.insertProduct(ProductsCompanion.insert(
            code: 'M1',
            name: 'وجبة شاورما',
            salePrice: const Value(3.5),
            trackInventory: const Value(false)));
        await db.insertProduct(ProductsCompanion.insert(
            code: 'J1', name: 'عصير', salePrice: const Value(0.5)));
        bar = await db.into(db.kitchenStations).insert(
            KitchenStationsCompanion.insert(name: 'البار', code: 'BAR'));
      });
      final meal = (await tester.runAsync(() async =>
          (await db.select(db.products).get())
              .firstWhere((p) => p.code == 'M1')))!;
      final juice = (await tester.runAsync(() async =>
          (await db.select(db.products).get())
              .firstWhere((p) => p.code == 'J1')))!;
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        comboRepositoryProvider
            .overrideWithValue(ComboRepository(db, actorId: 1)),
        productRoutingRepositoryProvider
            .overrideWithValue(ProductRoutingRepository(db, actorId: 1)),
        itemCardPermsProvider
            .overrideWith((ref) async => const ItemCardPerms(edit: true)),
        priceListBranchesProvider
            .overrideWith((ref) async => {2: 'فرع عمّان'}),
        allProductsProvider.overrideWith((ref) => Stream.value([
              _meal,
              ProductEntity(
                  id: juice.id,
                  code: 'J1',
                  name: 'عصير',
                  salePrice: 0.5,
                  costPrice: 0,
                  currentStock: 0,
                  minStock: 0),
            ])),
      ]);
      Future<void> beat() async {
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      tester.view.physicalSize = size;
      await pump(
          tester,
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              ItemComboTab(product: _meal.copyWith(id: meal.id)),
              const Divider(height: 40),
              ItemRoutingTab(productId: meal.id),
            ]),
          ),
          size,
          container: container);
      await beat();
      await tester.tap(find.byKey(const Key('combo_add_group')));
      await beat();
      await tester.enterText(
          find.byKey(const Key('combo_group_name')), 'المشروب');
      await tester.enterText(find.byKey(const Key('combo_group_max')), '0');
      await tester.tap(find.byKey(const Key('combo_group_save')));
      await beat();
      expect(find.byKey(const Key('combo_group_name')), findsOneWidget,
          reason: 'أكثر ما يُختار صفر: يبقى النموذج');
      await tester.enterText(find.byKey(const Key('combo_group_max')), '1');
      await tester.tap(find.byKey(const Key('combo_group_save')));
      await beat();
      expect(find.textContaining('لا مكوّن فيها بعد'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextField, 'أضف مكوّناً بالاسم أو الرقم'), 'عصير');
      await beat();
      await tester.tap(find.byKey(ValueKey('combo-pick-${juice.id}')));
      await beat();
      await tester.tap(find.text('إضافة'));
      await beat();
      expect(find.text('عصير'), findsOneWidget);

      await tester.ensureVisible(
          find.byKey(const ValueKey('routing-channel-delivery')));
      await tester.tap(find.byKey(const ValueKey('routing-channel-delivery')));
      await beat();
      expect(
          tester
              .widget<FilterChip>(
                  find.byKey(const ValueKey('routing-channel-delivery')))
              .selected,
          isFalse);
      await tester.ensureVisible(find.byKey(const Key('routing_station')));
      await tester.tap(find.byKey(const Key('routing_station')));
      await beat();
      await tester.tap(find.text('البار').last);
      await beat();
      ScaffoldMessenger.of(tester.element(find.byType(ItemComboTab)))
          .clearSnackBars();
      await beat();
      await tester.pumpAndSettle();
      await shoot(tester, 'item_card_1366');
      tester.view.physicalSize = narrow;
      await tester.pumpAndSettle();
      await shoot(tester, 'item_card_1100');

      final saved = await tester.runAsync(() async => (
            hidden: await db.unavailableProductIds(
                branchId: 2, channel: 'delivery'),
            station: (await db.ownStationsOf([meal.id]))[meal.id]?.id,
            menu: await db.comboMenuOf(meal.id),
          ));
      expect(saved!.hidden, {meal.id});
      expect(saved.station, bar);
      expect(saved.menu!.groups.single.choices.single.name, 'عصير');
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await pumpLive(tester, 'إغلاق القاعدة', db.close);
    });
  }
}
