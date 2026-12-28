// على شاشة البيع السريع الحيّة: حقلُ المسح في عمود الوسط يرشّح بالاسم ويضيف
// النتيجةَ الوحيدة، وزرُّ القلم يفتح محرّرَ السطر.
//
// ⚠️ اختبارُ شاشةٍ كاملةٍ واحدٌ في الملف (ثانيها يتعلّق في هذه البيئة).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';

import '../../helpers/pump_live.dart';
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
  testWidgets('الاسمُ الملتبس يرشّح، والوحيدُ يُضاف، والقلمُ يفتح السطر',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late ScenarioWorld w;
    await pumpLive(tester, 'بذر القاعدة', () async {
      w = await ScenarioWorld.create();
      // `addProduct` يسمّي الصنف «صنف <الرمز>».
      await w.addProduct('A1', price: 10, cost: 4, stock: 50);
      await w.addProduct('A2', price: 8, cost: 3, stock: 50);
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
    final scan = find.descendant(
        of: find.byKey(const Key('qs_scan_field')),
        matching: find.byType(TextField));
    Future<void> submit(String text) async {
      await tester.enterText(scan, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await beat(30);
    }

    // `finally`: إخفاقٌ بلا إغلاق القاعدة كان يعلّق الاختبار ويخفي سببه.
    try {
      await submit('صنف A');
      expect(container.read(cartControllerProvider).items, isEmpty);
      expect(container.read(posControllerProvider).searchQuery, 'صنف A');

      await submit('صنف A2');
      expect([
        for (final i in container.read(cartControllerProvider).items)
          i.productName,
      ], ['صنف A2']);
      expect(container.read(posControllerProvider).searchQuery, '');

      await tester.tap(find.byKey(const ValueKey('qs-edit-0')));
      await beat();
      expect(find.byType(AlertDialog), findsOneWidget);
    } finally {
      // والمحرّرُ مفتوح: إغلاقُه يتلف متحكّماته أثناء حركة الخروج (DEFECT-199).
      await tester.pumpWidget(const SizedBox.shrink());
      await beat(30);
      container.dispose();
      await pumpLive(tester, 'إغلاق القاعدة', w.dispose);
      await tester.pump(const Duration(seconds: 30));
    }
  });
}
