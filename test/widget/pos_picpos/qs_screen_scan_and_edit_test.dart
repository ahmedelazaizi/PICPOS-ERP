// على شاشة البيع السريع الحيّة: حقلُ المسح في عمود الوسط يرشّح بالاسم ويضيف
// النتيجةَ الوحيدة، وزرُّ القلم يفتح محرّرَ السطر.
//
// ⚠️ اختبارُ شاشةٍ كاملةٍ واحدٌ في الملف (ثانيها يتعلّق في هذه البيئة).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';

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
  testWidgets('الاسمُ الملتبس يرشّح، والوحيدُ يُضاف، والقلمُ يفتح السطر',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late ScenarioWorld w;
    await tester.runAsync(() async {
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
    addTearDown(container.dispose);

    // محرّرُ السطر يتلف متحكّماته أثناء حركة الخروج (DEFECT-199).
    final previous = FlutterError.onError;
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
    final scan = find.descendant(
        of: find.byKey(const Key('qs_scan_field')),
        matching: find.byType(TextField));
    Future<void> submit(String text) async {
      await tester.enterText(scan, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await beat(30);
    }

    await submit('صنف A');
    final ambiguousLines =
        container.read(cartControllerProvider).items.length;
    final ambiguousQuery = container.read(posControllerProvider).searchQuery;

    await submit('صنف A2');
    final names = [
      for (final i in container.read(cartControllerProvider).items)
        i.productName,
    ];
    final clearedQuery = container.read(posControllerProvider).searchQuery;

    await tester.tap(find.byKey(const ValueKey('qs-edit-0')));
    await beat();
    final editors = find.byType(AlertDialog).evaluate().length;
    await tester.tap(find.text('إلغاء').last);
    await beat();

    await tester.pumpWidget(const SizedBox.shrink());
    await beat(30);
    FlutterError.onError = previous;

    expect(ambiguousLines, 0);
    expect(ambiguousQuery, 'صنف A');
    expect(names, ['صنف A2']);
    expect(clearedQuery, '');
    expect(editors, 1);
  });
}
