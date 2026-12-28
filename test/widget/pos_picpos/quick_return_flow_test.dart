// Items 3/8/9 — DRIVE the real PicPosPosScreen: invoice-linked quick return,
// end to end (button → picker → editor → «متابعة الدفع»), then assert the user-visible
// outcome: no error toast, the screen is back in sale mode, stock restored,
// and the return is listed in the returns history.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/pos_return_mode_provider.dart';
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
  Future<void> drive(WidgetTester tester, {required bool shiftClosed}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late ScenarioWorld w;
    late int product;
    late String invoiceNumber;
    await tester.runAsync(() async {
      w = await ScenarioWorld.create();
      await w.grant(PermissionCodes.salesReturnCreate);
      product = await w.addProduct('QRW-1', price: 10, cost: 4, stock: 10);
      final sale = await w.sell([w.line(product, 3, 10)]);
      invoiceNumber =
          (await w.db.getSalesInvoiceById(sale.invoiceId!))!.invoiceNumber;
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
    expect(find.text('مرتجع سريع'), findsWidgets,
        reason: 'the quick-return button must be on the POS screen');

    await tester.tap(find.text('مرتجع سريع').first);
    await beat(30);
    expect(find.text('اختر فاتورةً للمرتجع'), findsOneWidget,
        reason: 'invoice picker (a manager-approval dialog here would be '
            'the owner-visible error)');

    // DEFECT-059: the hash is isolated together with the number
    await tester.tap(find.text('فاتورة \u200E#$invoiceNumber\u200E'));
    await beat(30);
    expect(find.text('تحديد الكلّ (مرتجعٌ كامل)'), findsOneWidget);
    await tester.tap(find.text('تحديد الكلّ (مرتجعٌ كامل)'));
    await beat();
    await tester.tap(find.text('تأكيد المرتجع'));
    await beat(30);

    expect(container.read(posReturnModeProvider), isNotNull,
        reason: 'return mode active after confirming lines');
    if (shiftClosed) {
      // The shift ends while the return is open (the POS demands a shift at
      // entry, so this is the only way a cash refund meets no shift).
      await tester.runAsync(() => (w.db.update(w.db.shifts)).write(
          dbm.ShiftsCompanion(
              endTime: Value(DateTime.now()), status: const Value('closed'))));
    }
    await tester.tap(find.textContaining('استرداد 30'));
    await beat(60);
    if (shiftClosed) {
      // Cash refund with no open shift: the cashier must be OFFERED to open one
      // (never a raw ShiftRequiredException text).
      expect(find.text('افتتاح وردية جديدة'), findsOneWidget);
      await tester.tap(find.text('بدء الوردية'));
      await beat(60);
    }

    // No raw error toast, no stuck dialog.
    expect(find.textContaining('فشل'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('ShiftRequired'), findsNothing);
    // Item 8: back in sale mode automatically.
    expect(container.read(posReturnModeProvider), isNull,
        reason: 'after a completed quick return the POS leaves return mode');
    expect(find.byType(PicPosPosScreen), findsOneWidget);

    await tester.runAsync(() async {
      // stock restored: 10 - 3 + 3
      expect(await w.stock(product), closeTo(10, kEps));
      // Item 9: listed in the returns history.
      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      final hist = await w.db.getSalesReturnHistoryEntries(from, to);
      expect(hist, isNotEmpty, reason: 'return must be in «فواتير المرتجعات»');
      expect(await w.unbalancedEntries(), isEmpty);
    });
    // Unmount and let screen/drift timers drain (see quick_sale_discount_doors
    // _test: never db.close() here).
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
    }
    FlutterError.onError = prev;
    expect(errors, isEmpty, reason: errors.map((e) => e.exception).join('\n'));
  }

  testWidgets('مرتجع سريع مرتبط بفاتورة: بلا خطأ، يعود للبيع، ويظهر في السجل',
      (tester) => drive(tester, shiftClosed: false),
      timeout: const Timeout(Duration(minutes: 3)));
}
