// حالةُ النجاح والفشل في ملفّين: تشغيلُهما في ملفٍّ واحدٍ يعلّق الثانيةَ حتى المهلة.
// «تعليق» في البيع السريع: النجاح يُعلَن نجاحاً والفشل فشلاً والسلة باقية.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/usecases/sales/hold_order_usecase.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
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

const _held = 'تم تعليق الفاتورة';
const _failed = 'تعذّر تعليق الفاتورة — بقيت السلة كما هي';

/// حفظٌ فشل: `executeHold` يعيد null.
class _FailingHold implements HoldOrderUseCase {
  @override
  Future<String?> executeHold(HoldOrderRequest request) async => null;

  @override
  Future<RetrieveHeldOrderResponse?> executeRetrieve(int id) async => null;

  @override
  Future<void> executeDelete(int id) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> drive(WidgetTester tester, {required bool fails}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late ScenarioWorld w;
    late int product;
    await tester.runAsync(() async {
      w = await ScenarioWorld.create();
      product = await w.addProduct('HOLD-1', price: 10, cost: 4, stock: 10);
    });
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) previous?.call(d);
    };
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(w.db),
      if (fails) holdOrderUseCaseProvider.overrideWithValue(_FailingHold()),
      authProvider.overrideWith(() => _Auth(w.userId)),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['system_admin']),
    ]);
    addTearDown(container.dispose);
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
    final cart = container.read(cartControllerProvider.notifier);
    cart.state = cart.state.copyWith(items: [w.line(product, 1, 10)]);
    await beat();
    await tester.tap(find.text('تعليق الفاتورة'));
    await beat(30);

    // تُلتقط النتائج الآن وتُفحص بعد إعادة `FlutterError.onError`: فشلُ `expect`
    // والمعالج مُبدَّل يعلّق الاختبار حتى المهلة ويخفي سببه.
    final held = find.text(_held).evaluate().length;
    final failed = find.text(_failed).evaluate().length;
    final number = find.textContaining(RegExp(r'^H\d')).evaluate().length;
    final left = container.read(cartControllerProvider).items.length;

    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
    }
    FlutterError.onError = previous;

    expect(held, fails ? 0 : 1, reason: _held);
    expect(failed, fails ? 1 : 0, reason: _failed);
    expect(number, 0, reason: 'رقم التعليق لا يظهر رسالةَ خطأ');
    expect(left, fails ? 1 : 0, reason: 'أسطر السلة بعد «تعليق»');
  }

  testWidgets('a failed hold is announced as failed and keeps the cart',
      (tester) => drive(tester, fails: true),
      timeout: const Timeout(Duration(minutes: 3)));
}
