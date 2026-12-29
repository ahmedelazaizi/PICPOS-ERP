// على شاشة البيع السريع الحيّة: لمسُ صنف الوجبة يفتح نافذةَ مكوّناتها، والتأكيدُ
// يضيف سطراً واحداً بسعرها ومكوّناتُها تحته. لقطاتٌ: `COMBO_SHOTS=<مجلّد>`.
//
// ⚠️ اختبارُ شاشةٍ كاملةٍ واحدٌ في الملف (ثانيها يتعلّق في هذه البيئة).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_meals.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';

import '../../helpers/pump_live.dart';
import '../../helpers/screenshot_fonts.dart';
import '../../scenarios/scenario_world.dart';

class _Auth extends AuthNotifier {
  _Auth(this.userId);
  final int userId;
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: dbm.UserWithRole(
          user: dbm.User(
            id: userId,
            username: 'scenario_user',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'كاشير',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: DateTime(2026, 1, 1),
            rowVersion: 1,
          ),
        ),
      );
}

void main() {
  setUpAll(DiagnosticLogger.enableTestMode);
  final shots = Platform.environment['COMBO_SHOTS'];
  testWidgets('وجبةٌ من اللمس إلى السلّة', (tester) async {
    if (shots != null) await tester.runAsync(loadScreenshotFonts);
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late ScenarioWorld w;
    late String juice;
    await pumpLive(tester, 'بذر القاعدة', () async {
      w = await ScenarioWorld.create();
      final db = w.db;
      final shawarma =
          await w.addProduct('شاورما', price: 2.5, cost: 1, stock: 50);
      final cola = await w.addProduct('كولا', price: 0.5, cost: 0.2, stock: 50);
      final fresh = await w.addProduct('عصير', price: 0.5, cost: 0.2, stock: 1);
      final meal = await w.addProduct('الوجبة', price: 3.5, cost: 0, stock: 0);
      await db.customStatement(
          'UPDATE products SET track_inventory = 0 WHERE id = $meal');
      await db.addComboItem(
          groupId: await db.saveComboGroup(productId: meal, name: 'الرئيسي'),
          componentProductId: shawarma);
      final drinks = await db.saveComboGroup(
          productId: meal, name: 'المشروب', sortOrder: 1);
      await db.addComboItem(groupId: drinks, componentProductId: cola);
      juice = await db.addComboItem(
          groupId: drinks, componentProductId: fresh, extraPrice: 0.3);
    });
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(w.db),
      accountingServiceProvider
          .overrideWith((ref) => w.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _Auth(w.userId)),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['system_admin']),
    ]);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PicPosTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, page) =>
            RepaintBoundary(key: const Key('shot'), child: page),
        home: const PicPosPosScreen(),
      ),
    ));
    Future<void> beat([int n = 15]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    Future<void> shoot(String name) async {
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

    await beat(40);
    try {
      // بالاسم: نتيجةٌ واحدةٌ تسلك مسارَ اللمس نفسَه.
      final scan = find.descendant(
          of: find.byKey(const Key('qs_scan_field')),
          matching: find.byType(TextField));
      await tester.enterText(scan, 'صنف الوجبة');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await beat(30);
      expect(find.text('اختر مكوّنات الوجبة'), findsOneWidget);
      expect(container.read(cartControllerProvider).items, isEmpty);
      await tester.tap(find.byKey(ValueKey('combo-choice-$juice')));
      await tester.tap(find.byKey(const ValueKey('configurator-plus')));
      await beat();
      await shoot('quick_sale_dialog_1366');
      await tester.tap(find.text('تأكيد الاختيارات'));
      await beat(30);

      final items = container.read(cartControllerProvider).items;
      expect(items.map((i) => i.quantity), [2.0, 2.0, 2.0]);
      expect(items.first.shownPrice, 3.8);
      expect(find.byKey(const ValueKey('qs-meal-part-1')), findsOneWidget);
      // الرصيدُ حبّةُ عصيرٍ واحدة: التنبيهُ على المكوّن.
      expect(find.textContaining('صنف عصير: المطلوب 2'), findsOneWidget);
      await shoot('quick_sale_1366');
      tester.view.physicalSize = const Size(1100, 700);
      await beat(20);
      await shoot('quick_sale_1100');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await beat(30);
      container.dispose();
      await pumpLive(tester, 'إغلاق القاعدة', w.dispose);
      await tester.pump(const Duration(seconds: 30));
    }
  });
}
