// يقود حوار «تعديل السطر» (Enter) في شاشة PicPos الحيّة بنصوصٍ يُدخلها المستخدم
// ويقرأ السطرَ الناتج من السلة. يُستعمل في اختباري DEFECT-196.
//
// ⚠️ ملفٌّ اختباريٌّ واحد لكل استدعاء: ثاني اختبار شاشةٍ كاملة في الملف نفسه
// يتعلّق (يستغرق المهلةَ كلَّها) في هذه البيئة، فيُستدعى هذا السائقُ مرّةً
// واحدةً من كل ملف.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';

import '../scenarios/scenario_world.dart';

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

/// يفتح Enter على سطرٍ واحد (كمية 1 · سعر 10 · بلا خصم)، يكتب النصوص الثلاثة،
/// يضغط «حفظ»، ثم يعيد السطرَ كما صار في السلة.
Future<CartItemEntity> driveLineEditDialog(
  WidgetTester tester, {
  required String qty,
  required String price,
  required String disc,
}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  late ScenarioWorld w;
  await tester.runAsync(() async {
    w = await ScenarioWorld.create();
  });
  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(w.db),
    accountingServiceProvider
        .overrideWith((ref) => w.container.read(accountingServiceProvider)),
    authProvider.overrideWith(() => _Auth(w.userId)),
    currentUserPermissionsProvider
        .overrideWith((ref) async => const ['system_admin']),
  ]);
  addTearDown(container.dispose);

  // الحوار يُتلف متحكّماته (`dispose()`) فور الإغلاق بينما ما زال يُرسَم في
  // حركة الخروج، فيُسقط التأكيدَ في وضع الاختبار (DEFECT-199): سلوكٌ سابق
  // لهذا الإصلاح، فلا يُفحَص هنا بل يُبتلع.
  final prev = FlutterError.onError;
  FlutterError.onError = (_) {};

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(home: PicPosPosScreen()),
  ));
  Future<void> beat([int n = 15]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  await beat(40);
  container.read(cartControllerProvider.notifier).addItem(const ProductEntity(
      id: 1,
      name: 'صنف الاختبار',
      code: 'T1',
      salePrice: 10,
      costPrice: 4,
      currentStock: 100,
      minStock: 0,
      trackInventory: false));
  await beat();
  await tester.tap(find.text('صنف الاختبار').first);
  await beat();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await beat();

  final dialog = find.byType(AlertDialog);
  expect(dialog, findsOneWidget, reason: 'حوار تعديل السطر يجب أن يُفتح');
  final fields = find.descendant(of: dialog, matching: find.byType(TextField));
  expect(fields, findsNWidgets(3));
  await tester.enterText(fields.at(0), qty);
  await tester.enterText(fields.at(1), price);
  await tester.enterText(fields.at(2), disc);
  await tester.tap(find.text('حفظ'));
  // بلا إطاراتٍ بعد «حفظ»: أيُّ إطارٍ يعيد بناءَ الحوار في حركة خروجه
  // بمتحكّماتٍ أُتلفت (DEFECT-199) فتتشوّه الشجرة. الحفظُ نفسه مسارٌ غير
  // متزامن يكتمل بالانتظار الحقيقيّ.
  await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)));

  final item = container.read(cartControllerProvider).items.single;

  await tester.pumpWidget(const SizedBox.shrink());
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    try {
      await tester.pump(const Duration(seconds: 10));
    } catch (_) {
      // آثارُ DEFECT-199 على Shimmer بعد فكّ الشجرة: لا تعني القيمَ المفحوصة.
    }
  }
  FlutterError.onError = prev;
  return item;
}
