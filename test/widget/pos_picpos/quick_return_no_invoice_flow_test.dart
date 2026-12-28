// Items 3/8/9 — drive the real PicPosPosScreen for the NO-INVOICE quick return
// (return-entry toggle → tap product → «متابعة الدفع» → confirm): no error, back to
// sale mode, item restocked, listed in the returns history.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/branch_scope_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/pos_return_entry_provider.dart';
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
  testWidgets('مرتجع سريع بلا فاتورة: يُعاد للمخزون ويعود البيع ويظهر في السجل',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late ScenarioWorld w;
    late int product;
    await tester.runAsync(() async {
      w = await ScenarioWorld.create();
      await w.grant(PermissionCodes.salesReturnCreate);
      product = await w.addProduct('QRN-1', price: 10, cost: 4, stock: 10);
      await w.sell([w.line(product, 3, 10)]); // satisfies the sold-qty cap
    });

    final errors = <FlutterErrorDetails>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      errors.add(d);
      // ignore: avoid_print
      print('FLUTTER-ERROR: ${d.exceptionAsString()}');
    };
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(w.db),
      accountingServiceProvider
          .overrideWith((ref) => w.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _Auth(w.userId)),
      // The scenario user has no branch assignment; checkout refuses an empty
      // scope for every sale/return (owner decision 2026-08-23).
      branchScopeProvider.overrideWith((ref) async => const BranchScope.fullAccess()),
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
    await tester.tap(find.byKey(const ValueKey('return-entry-toggle')));
    await beat(30);
    expect(container.read(posReturnEntryModeProvider), isTrue);

    await tester.tap(find.text('صنف QRN-1').first);
    await beat(30);
    final lines = container.read(cartControllerProvider).items;
    expect(lines.where((i) => i.itemType == CartItemType.returned), hasLength(1));

    await tester.tap(find.text('متابعة الدفع'));
    await beat(30);
    // Cash-refund confirmation dialog.
    await tester.tap(find.text('تأكيد'));
    await beat(300);

    expect(find.textContaining('فشل'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(container.read(posReturnEntryModeProvider), isFalse,
        reason: 'back to normal sale entry after a completed return');
    expect(container.read(cartControllerProvider).items, isEmpty);

    await tester.runAsync(() async {
      expect(await w.stock(product), closeTo(8, kEps)); // 10 - 3 + 1
      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      final list = await w.db.getSalesReturns(from, to);
      expect(list.where((i) => i.saleType == 'return'), hasLength(1));
      expect(list.first.invoiceNumber, startsWith('SRET-'));
      expect(await w.unbalancedEntries(), isEmpty);
    });

    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
    }
    FlutterError.onError = prev;
    expect(errors, isEmpty, reason: errors.map((e) => e.exception).join('\n'));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
