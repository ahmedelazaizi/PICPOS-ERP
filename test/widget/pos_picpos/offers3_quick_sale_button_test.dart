// OFFERS-3 — زرُّ «العروض» في شاشة البيع السريع الحقيقيّة: الحوارُ، ضغطتان =
// طقمان، اسمُ العرض وعددُه في جدول السلّة، وإعدادُ الإخفاء ووضعُ المرتجع.
import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/pos_return_entry_provider.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';

import '../../helpers/real_cairo_font.dart';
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

const _button = Key('picpos_offers_button');

void main() {
  setUpAll(loadRealCairoFont);
  // كتابةُ ملفّ السجلّ سلسلةٌ ساكنة: تعلق في ساعة اختبارٍ سابقٍ فلا يُفتح التالي.
  setUpAll(DiagnosticLogger.enableTestMode);

  late ScenarioWorld w;
  late ProviderContainer container;
  late int offerId;

  Future<void> beat(WidgetTester tester, [int n = 15]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// يفتح شاشةَ البيع على مقاس الكاشير الأصغر، ويعيد ما فاض من التخطيط.
  Future<List<String>> open(WidgetTester tester,
      {bool shown = true, List<String> extraPermissions = const []}) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      w = await ScenarioWorld.create();
      final tea = await w.addProduct('شاي', price: 10, cost: 4, stock: 50);
      final sugar = await w.addProduct('سكر', price: 5, cost: 2, stock: 50);
      offerId = await w.db.into(w.db.offers).insert(
          OffersCompanion.insert(name: 'عرض الفطور', offerPrice: 12));
      for (final p in [tea, sugar]) {
        await w.db.into(w.db.offerItems).insert(OfferItemsCompanion.insert(
            offerId: offerId, productId: p, quantity: 1));
      }
      await w.db.into(w.db.offers).insert(OffersCompanion.insert(
          name: 'عرض موقوف', offerPrice: 9, isActive: const Value(false)));
    });
    final overflows = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) {
        overflows.add(d.toString().split('\n').take(12).join('\n'));
      } else {
        previous?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = previous);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(w.db),
      accountingServiceProvider
          .overrideWith((ref) => w.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _Auth(w.userId)),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      // كاشيرٌ: لا pos_price_edit ولا صلاحياتُ إدارة العروض.
      currentUserPermissionsProvider.overrideWith(
          (ref) async => ['pos_access', 'sales_create', ...extraPermissions]),
      showOffersButtonProvider.overrideWith((ref) async => shown),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PicPosTheme.lightTheme,
        builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl, child: child!),
        home: const PicPosPosScreen(),
      ),
    ));
    await beat(tester, 40);
    // نستعيد المعالجَ قبل أن يفحصه إطارُ الاختبار.
    FlutterError.onError = previous;
    return overflows;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(seconds: 1));
    }
    // القاعدةُ لا تُغلَق هنا: إغلاقُها داخل ساعة الاختبار الوهميّة ينتظر أبداً.
    addTearDown(container.dispose);
  }

  testWidgets('الزرُّ يفتح الحوار؛ ضغطتان على البطاقة = طقمان ظاهران في السلّة',
      (tester) async {
    final overflows = await open(tester);
    expect(
        overflows.where((o) =>
            o.contains('picpos_pos_screen.dart') ||
            o.contains('qs_center_panel.dart')),
        isEmpty,
        reason: overflows.join('\n---\n'));
    expect(find.byKey(_button), findsOneWidget);

    await tester.tap(find.byKey(_button));
    await beat(tester);
    final card = find.byKey(ValueKey('pos_offer_card_$offerId'));
    expect(card, findsOneWidget);
    expect(find.text('عرض موقوف'), findsNothing);
    expect(find.textContaining('صنف شاي × 1'), findsWidgets);

    await tester.tap(card);
    await beat(tester);
    expect(find.text('في السلة × 1'), findsOneWidget);
    await tester.tap(card);
    await beat(tester);
    expect(find.text('في السلة × 2'), findsOneWidget);

    await tester.tap(find.text('إغلاق').last);
    await beat(tester);
    expect(card, findsNothing);
    final items = container.read(cartControllerProvider).items;
    expect(items.fold<double>(0, (s, i) => s + i.quantity * i.effectivePrice),
        closeTo(24, 1e-9));
    expect(find.text('عرض: عرض الفطور x2'), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('إعدادُ «زر العروض» مطفأً يخفي الزرَّ', (tester) async {
    await open(tester, shown: false);
    expect(find.byKey(_button), findsNothing);
    await close(tester);
  });

  testWidgets('وضعُ المرتجع بلا فاتورة يخفي الزرَّ', (tester) async {
    // بلا صلاحيتَي المرتجع لا يشتعل الوضعُ أصلاً (تُطلب موافقةُ مسؤول).
    await open(tester, extraPermissions: const [
      PermissionCodes.posReturn,
      PermissionCodes.salesReturnCreate,
    ]);
    expect(find.byKey(_button), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('return-entry-toggle')));
    await beat(tester, 30);
    expect(container.read(posReturnEntryModeProvider), isTrue);
    expect(find.byKey(_button), findsNothing);
    await close(tester);
  });
}
