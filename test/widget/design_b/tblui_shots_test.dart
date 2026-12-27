@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// TBL-UI — لقطاتُ شاشتَي الطاولات من الغلاف الحقيقيّ، فاتحاً وداكناً، عند
// 1366×768 و1920×1080 و1100×700. يُسقط الاختبارَ فيضانٌ، أو زرٌّ تحت زرّ
// المساعد العائم في موضعه الافتراضيّ.
//
//   $env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='tblui'
//   flutter test --no-pub test/widget/design_b/tblui_shots_test.dart
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/config/industry_tables_policy.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/kitchen_repository_impl.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_fab.dart';
import 'package:picpos_erp/presentation/pos/screens/pos_table_service_screen.dart';
import 'package:picpos_erp/presentation/tables_picpos/screens/tables_picpos_screen.dart';
import 'package:picpos_erp/services/table_session_service.dart';

import 'design_b_rig.dart';

const _sizes = [Size(1366, 768), Size(1920, 1080), Size(1100, 700)];

late Map<String, int> _tables;

/// البذرُ والغلافُ مركّب: قراءةُ شاشةٍ تنتظر ساعةَ الاختبار وهي تمسك قفلَ القاعدة،
/// فمعاملةُ البذر بعدها لا تكتمل إلا والنبضُ مستمرّ.
Future<void> _seed(WidgetTester tester, DesignBRig rig) async {
  var done = false;
  Object? failure;
  await tester.runAsync(() async {
    unawaited(_fill(rig.container.read(databaseProvider))
        // «لايت» لا تُظهر الطاولات إلا بنوع نشاطٍ مطعم.
        .then((_) => rig.container
            .read(settingsRepositoryCachedProvider)
            .save(industryModeSettingKey, 'restaurant'))
        .then(
      (_) => done = true,
      onError: (Object e) {
        failure = e;
        done = true;
      },
    ));
  });
  for (var i = 0; !done; i++) {
    if (i == 1500) fail('seeding never ended');
    await rig.beat(1);
  }
  if (failure != null) fail('seeding failed: $failure');
  // ما يفعله `RuntimeConfigSync` في التطبيق، وليس في العدّة.
  rig.container.invalidate(featureFlagsProvider);
  AppConfig.updateFeatures(rig.container.read(featureFlagsProvider));
  rig.container.invalidate(userAllowedScreensProvider);
  await rig.beat(12);
}

Future<void> _fill(AppDatabase db) async {
  final sections = [
    for (final name in ['الصالة', 'التراس'])
      await db.createSection(name),
  ];
  _tables = {
    for (var i = 1; i <= 12; i++)
      'طاولة $i': await db.createTable(
        name: 'طاولة $i',
        sectionId: sections[i <= 8 ? 0 : 1],
        capacity: const [4, 4, 4, 2, 6, 4, 4, 2, 6, 4, 4, 8][i - 1],
      ),
  };

  final groups = <String, List<(String, double, double)>>{
    'وجبات': [
      ('شاورما دجاج', 2.5, 40),
      ('بيتزا خضار', 4.5, 12),
      ('برغر لحم', 3.25, 0),
    ],
    'مشروبات': [
      ('عصير برتقال', 1.5, 30),
      ('قهوة', 1, 90),
      ('شاي', .75, 90),
      ('مياه معدنية', .35, 200),
    ],
    'مقبلات': [
      ('حمص', 1.75, 20),
      ('سلطة', 2, 20),
      ('متبل', 1.75, 20),
      ('خبز عربي كبير', .4, 50),
      ('جبنة بيضاء', 4.8, 9),
    ],
  };
  final stations = {
    for (final (name, code) in [
      ('وجبات ساخنة', 'HOT'),
      ('بار', 'BAR'),
      ('مطبخ بارد', 'COLD'),
    ])
      name: await KitchenRepositoryImpl(db)
          .createStation(name: name, code: code),
  };
  final dishes = <String, int>{};
  for (final (i, e) in groups.entries.indexed) {
    final category = await db.into(db.categories).insert(
        CategoriesCompanion.insert(name: e.key, sortOrder: Value(i)));
    await db.setCategoryStationMapping(
        category, stations.values.elementAt(i));
    for (final (name, price, stock) in e.value) {
      dishes[name] = await db.insertProduct(ProductsCompanion.insert(
        code: 'R-${100 + dishes.length}',
        name: name,
        categoryId: Value(category),
        salePrice: Value(price),
        currentStock: Value(stock),
      ));
    }
  }

  final session = TableSessionService(db);
  Future<int> serve(String table, int guests, int minutes,
      Map<String, (double, double)> lines,
      {double paid = 0, String ticket = 'pending'}) async {
    final id = await session.openTable(
        tableId: _tables[table]!,
        guestCount: guests,
        userId: 1,
        userName: 'أحمد يوسف');
    for (final l in lines.entries) {
      await db.addOrUpdateTableOrderItem(
          orderId: id,
          productId: dishes[l.key]!,
          quantity: l.value.$1,
          unitPrice: l.value.$2);
    }
    await (db.update(db.tableOrders)..where((o) => o.id.equals(id))).write(
        TableOrdersCompanion(
            paidAmount: Value(paid),
            openedAt: Value(
                DateTime.now().subtract(Duration(minutes: minutes)))));
    final work = await db.createWorkOrder(
      orderNumber: await db.generateWorkOrderNumber(),
      tableOrderId: id,
      items: [
        for (final l in lines.entries)
          WorkOrderItemData(
              productId: dishes[l.key]!,
              productName: l.key,
              quantity: l.value.$1),
      ],
    );
    await (db.update(db.workOrders)..where((w) => w.id.equals(work)))
        .write(WorkOrdersCompanion(status: Value(ticket)));
    return id;
  }

  await serve('طاولة 2', 3, 70, {'بيتزا خضار': (3, 4.5), 'عصير برتقال': (2, 1.5), 'سلطة': (1, 2)});
  await serve('طاولة 3', 3, 42, {
    'شاورما دجاج': (3, 2.5),
    'بيتزا خضار': (2, 4.5),
    'عصير برتقال': (4, 1.5),
  }, ticket: 'preparing');
  await serve('طاولة 5', 4, 85, {'بيتزا خضار': (6, 4.5), 'سلطة': (2, 2)},
      paid: 10, ticket: 'ready');
  await serve('طاولة 6', 2, 100, {'شاورما دجاج': (5, 2.5), 'عصير برتقال': (1, 1.5)},
      paid: 14, ticket: 'served');
  await db.updateTableStatus(_tables['طاولة 6']!, 'paid');
  await serve('طاولة 10', 2, 1, {'بيتزا خضار': (1, 4.5), 'سلطة': (2.5, 2)});
  await db.updateTableStatus(_tables['طاولة 8']!, 'out_of_service');
}

/// أزرارٌ ظاهرةٌ يقع عليها زرُّ المساعد العائم.
List<String> _underAssistant(WidgetTester tester) {
  final fab = find.byType(AssistantEntryButton);
  if (fab.evaluate().isEmpty) return const [];
  final area = tester.getRect(fab.first).deflate(4);
  return [
    for (final e in find
        .byWidgetPredicate((w) => w is ButtonStyleButton || w is IconButton)
        .hitTestable()
        .evaluate())
      if (e.findAncestorWidgetOfExactType<AssistantEntryButton>() == null &&
          tester.getRect(find.byWidget(e.widget).first).overlaps(area))
        '${e.widget.key ?? e.widget.runtimeType}',
  ];
}

void main() {
  testWidgets('شاشتا الطاولات بلا فيضان، ولا زرَّ تحت زرّ المساعد',
      skip: designBSkip != null,
      timeout: const Timeout(Duration(minutes: 5)), (tester) async {
    // العدّةُ تستبدل معالجَ الأخطاء، وإخفاقٌ وهو مستبدَلٌ يعلّق المشغّل بلا سبب ظاهر.
    final onError = FlutterError.onError;
    try {
      await _shootAll(tester);
    } catch (_) {
      FlutterError.onError = onError;
      debugDefaultTargetPlatformOverride = null;
      rethrow;
    }
  });
}

Future<void> _shootAll(WidgetTester tester) async {
  final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'tblui';
  final dir = 'build/design_b_shots/$tag';
  final rig = await DesignBRig.boot(tester);
  await _seed(tester, rig);
  final report = <String>[];
  var sawAssistant = false;
  rig.takeOverflows();

  Future<void> shoot(String name) async {
    for (final dark in [false, true]) {
      for (final size in _sizes) {
        await rig.show(size: size, dark: dark);
        final view = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
        await rig.savePng('$dir/${name}_$view.png');
        sawAssistant |=
            find.byType(AssistantEntryButton).evaluate().isNotEmpty;
        report.addAll([
          for (final o in rig.takeOverflows()) '$name $view: $o',
          for (final b in _underAssistant(tester))
            '$name $view: تحت زرّ المساعد: $b',
        ]);
      }
    }
    report.addAll([for (final e in rig.takeErrors()) '$name خطأ: $e']);
    await rig.show(size: _sizes.first, dark: false);
  }

  Finder card(String table) =>
      find.byKey(ValueKey('table_floor_card_${_tables[table]}'));

  await rig.open(ScreenId.tables.navigationIndex);
  await rig.beat(24);
  expect(find.byType(TablesPicposScreen), findsOneWidget);
  await tester.tap(card('طاولة 3'));
  await rig.beat(12);
  await shoot('floor');

  await tester.tap(card('طاولة 1'));
  await rig.beat(12);
  await shoot('floor_free');

  await tester.tap(card('طاولة 3'));
  await rig.beat(12);
  await tester.tap(find.byKey(const Key('table_action_addItems')));
  await rig.beat(30);
  expect(find.byType(TablePosScreen), findsOneWidget);
  await tester.tap(find.text('شاورما دجاج').first);
  await rig.beat(12);
  await shoot('order');

  File('$dir/report.txt')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
        [...report, 'assistant button seen: $sawAssistant'].join('\n'));
  await rig.close();
  expect(report, isEmpty, reason: report.join('\n'));
}
