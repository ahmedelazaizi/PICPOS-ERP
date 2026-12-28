// أزرارُ نقطة البيع تتبع إعداداتِ الإظهار في **الواجهتين**.
//
// لكلِّ زرٍّ: ظاهرٌ حين الإعداد مفعَّل، ومخفيٌّ حين يُطفأ، والأزرارُ الحرجة
// (دفع، حفظ وطباعة) ظاهرةٌ حتى لو أُطفئ كلُّ شيء. والاختصارُ المرتبط بزرٍّ
// مخفيٍّ معطَّل.
//
// المزوّداتُ تُستبدَل بقيمٍ تُحَلُّ فوراً (راجع تعليقَ `guest_services_settings_test`
// عن `FakeAsync`) — المقيسُ هنا هو **ربطُ الودجت بالمزوّد** لا قراءةُ القاعدة؛
// قراءةُ القاعدة مقيسةٌ في `test/unit/pos_button_visibility_test.dart`.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/time_display.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/cashier_open_shift_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/pos_button_visibility.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos/services/pos_shortcut_visibility.dart';
import 'package:picpos_erp/presentation/pos/widgets/cart/cart_totals_panel.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart'
    show PicPosClearCartButton, PicPosReturnEntryToggle;
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_last_invoice_provider.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_invoice_header.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_panel.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_pos_shortcuts.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_top_bar.dart';
import 'package:picpos_erp/presentation/widgets/notifications/providers/notification_provider.dart';
import 'package:picpos_erp/presentation/widgets/settings/pos_buttons_visibility_section.dart';

import '../support/contrast_audit.dart';

// ── Fakes ────────────────────────────────────────────────────────────────

class _FakeCart extends CartController {
  @override
  CartState build() => const CartState(
    items: [
      CartItemEntity(
        productId: 1,
        productName: 'صنف',
        productCode: 'P1',
        quantity: 2,
        unitPrice: 20,
        itemType: CartItemType.normal,
      ),
    ],
  );
}

class _FakePos extends PosController {
  @override
  PosState build() => const PosState();
}

class _FakePosMode extends PosController {
  _FakePosMode(this.mode);
  final db.IndustryMode mode;
  @override
  PosState build() => PosState(industryMode: mode);
}

class _Auth extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    isAuthenticated: true,
    userWithRole: db.UserWithRole(
      user: db.User(
        id: 1,
        username: 'tester',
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

class _FakeSettings implements ISettingsRepository {
  _FakeSettings([Map<String, String>? values]) : values = values ?? {};
  final Map<String, String> values;

  @override
  Future<String?> getSetting(String key) async => values[key];

  @override
  Future<void> saveSetting(String key, String value) async =>
      values[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// كلُّ الأزرار ظاهرة إلا ما في [hidden] (أو الكلّ إن `hideAll`).
List<Override> _overrides({
  Set<PosButton> hidden = const {},
  bool hideAll = false,
  db.IndustryMode? mode,
}) => [
  for (final e in kPosButtonVisibilityProviders.entries)
    e.value.overrideWith((ref) async => !(hideAll || hidden.contains(e.key))),
  cartControllerProvider.overrideWith(_FakeCart.new),
  posControllerProvider.overrideWith(
    mode == null ? _FakePos.new : () => _FakePosMode(mode),
  ),
  authProvider.overrideWith(_Auth.new),
  heldOrdersProvider.overrideWith((ref) => Stream.value(const [])),
  currentUserPermissionsProvider.overrideWith(
    (ref) async => const ['system_admin'],
  ),
  posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
  posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
  posButtonHeightProvider.overrideWith((ref) async => 32.0),
  posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
  showSubtotalInPOSProvider.overrideWith((ref) async => true),
  branchCashSafesProvider.overrideWith((ref) async => []),
  branchBankSafesProvider.overrideWith((ref) async => []),
  posCashCustomerIdProvider.overrideWith((ref) async => null),
  // الشريطُ العلويّ يقرأ القاعدةَ لهذه الأربعة؛ لا قاعدةَ هنا.
  qsBranchNameProvider.overrideWith((ref) async => 'الفرع الرئيسي'),
  cashierHasOpenShiftProvider.overrideWith((ref) => Stream.value(true)),
  unreadNotificationsCountProvider.overrideWith((ref) => Stream.value(0)),
  userAllowedScreensProvider.overrideWith((ref) async => const <int>[]),
];

Future<void> _pump(
  WidgetTester tester,
  Widget child,
  List<Override> overrides, {
  double width = 700,
  double height = 700,
}) async {
  // خطُّ الاختبار الاحتياطيّ أعرضُ من خطّ المنتج فيُبلَّغ overflow بكسلاً —
  // مسألةُ تخطيطٍ تغطّيها `picpos_payment_panel_layout_test`، لا هذا الاختبار.
  final prev = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('overflowed')) return;
    prev?.call(d);
  };
  addTearDown(() => FlutterError.onError = prev);

  await tester.pumpWidget(
    auditApp(
      brightness: Brightness.light,
      overrides: overrides,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// يفكّك الشجر (مؤقّتُ ساعة الشريط) قبل نهاية الاختبار.
Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // مؤقّتاتٌ صفريّة المدّة (مؤشّرات الحالة…) تُفرَّغ بإطارٍ إضافيّ.
  await tester.pump(const Duration(milliseconds: 100));
}

// ── PicPos ───────────────────────────────────────────────────────────────

Widget _picposPanel() => PicPosPaymentPanel(
  onCheckout: () {},
  onSave: () {},
  onLastInvoice: () {},
  onEditDiscount: () {},
  onPickCustomer: () {},
  onPreviousInvoices: () {},
  onOpenDrawer: () {},
  onExpense: () {},
  onHold: () {},
  onHeldOrders: () {},
  onQuickReturn: () {},
  onExchange: () {},
);

/// الزرُّ → كيف نجده في لوحة PicPos. (الاستبدال والتوصيل… كلُّها هنا.)
final _picposPanelFinders = <PosButton, List<Finder>>{
  PosButton.saveOnly: [find.text('حفظ الفاتورة')],
  PosButton.lastInvoice: [find.text('الفاتورة السابقة')],
  PosButton.previousInvoices: [find.text('الفواتير')],
  PosButton.quickReturn: [find.text('مرتجع سريع')],
  PosButton.exchange: [find.text('استبدال')],
  PosButton.hold: [
    find.text('تعليق الفاتورة'),
    find.text('المعلقة (0)'),
  ],
  PosButton.drawer: [find.text('فتح الدرج')],
  PosButton.expense: [find.text('مصاريف')],
  PosButton.tax: [find.text('الضريبة %')],
  PosButton.discount: [find.text('الخصم')],
  PosButton.customer: [find.byKey(const Key('qs_customer_card'))],
  PosButton.adhocCustomer: [find.byKey(const Key('qs_adhoc_name'))],
  PosButton.orderType: [find.text('داخلي'), find.text('توصيل')],
  PosButton.delivery: [find.text('توصيل')],
};

void main() {
  group('PicPos · لوحة الدفع', () {
    for (final entry in _picposPanelFinders.entries) {
      testWidgets('${entry.key.name}: ظاهرٌ بالإعداد ومخفيٌّ عند إطفائه', (
        tester,
      ) async {
        await _pump(tester, _picposPanel(), _overrides());
        for (final f in entry.value) {
          expect(f, findsWidgets, reason: '${entry.key.name} يجب أن يظهر');
        }
        await _dispose(tester);

        await _pump(tester, _picposPanel(), _overrides(hidden: {entry.key}));
        for (final f in entry.value) {
          // «توصيل» يبقى للتوصيل وحده حين يُخفى نوعُ الطلب كلُّه.
          if (entry.key == PosButton.orderType) {
            expect(f, findsNothing, reason: 'نوع الطلب مخفيّ كلُّه');
          } else {
            expect(f, findsNothing, reason: '${entry.key.name} يجب أن يختفي');
          }
        }
        await _dispose(tester);
      });
    }

    testWidgets('إخفاءُ التوصيل وحدَه يُبقي «داخلي» ظاهراً', (tester) async {
      await _pump(
        tester,
        _picposPanel(),
        _overrides(hidden: {PosButton.delivery}),
      );
      expect(find.text('داخلي'), findsOneWidget);
      expect(find.text('توصيل'), findsNothing);
      await _dispose(tester);
    });

    testWidgets('الأزرارُ الحرجة تبقى ولو أُخفي كلُّ شيء: «متابعة الدفع»', (
      tester,
    ) async {
      await _pump(tester, _picposPanel(), _overrides(hideAll: true));
      expect(find.text('متابعة الدفع'), findsOneWidget);
      // ولا يبقى شيءٌ آخر من الأزرار المسجَّلة.
      for (final e in _picposPanelFinders.entries) {
        for (final f in e.value) {
          expect(f, findsNothing, reason: '${e.key.name} يجب أن يختفي');
        }
      }
      await _dispose(tester);
    });
  });

  group('PicPos · رأس الفاتورة (مدخلان ثانويّان)', () {
    Widget header({
      required VoidCallback onLast,
      required VoidCallback onPick,
    }) =>
        PicPosInvoiceHeader(onPickCustomer: onPick, onShowLastInvoice: onLast);

    testWidgets('الحقلان يفتحان حواريهما حين الأزرار ظاهرة', (tester) async {
      var last = 0, pick = 0;
      await _pump(
        tester,
        header(onLast: () => last++, onPick: () => pick++),
        [..._overrides(), _lastInvoiceOverride],
        width: 1100,
        height: 120,
      );
      await tester.tap(find.text('العميل'));
      await tester.tap(find.text('INV-1'));
      expect((last, pick), (1, 1));
      await _dispose(tester);
    });

    testWidgets('إخفاءُ الزرّين يُعطّل الحقلين (لا بابَ خلفيّ)', (
      tester,
    ) async {
      var last = 0, pick = 0;
      await _pump(
        tester,
        header(onLast: () => last++, onPick: () => pick++),
        [
          ..._overrides(hidden: {PosButton.lastInvoice, PosButton.customer}),
          _lastInvoiceOverride,
        ],
        width: 1100,
        height: 120,
      );
      expect(find.text('INV-1'), findsOneWidget, reason: 'العرضُ يبقى');
      await tester.tap(find.text('العميل'));
      await tester.tap(find.text('INV-1'));
      expect((last, pick), (0, 0));
      await _dispose(tester);
    });
  });

  group('PicPos · الشريط العلوي', () {
    Widget bar() => PicPosTopBar(
      onHeldOrders: () {},
      onBack: () {},
      onCloseShift: () {},
      onSwitchUser: () {},
    );

    testWidgets('ساعةُ الشريط تتبع «الوقت القصير» في ويندوز', (tester) async {
      addTearDown(() => debugShortTimePattern = null);
      debugShortTimePattern = 'h:mm tt';
      await _pump(tester, bar(), _overrides(), width: 1200, height: 94);
      expect(
          find.textContaining(RegExp(r'^\d{1,2}:\d\d:\d\d [صم]$')),
          findsOneWidget);
      // تغيّرُ الإعداد يظهر في النبضة التالية بلا إعادة فتح الشاشة.
      debugShortTimePattern = 'HH:mm';
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining(RegExp(r'^\d\d:\d\d:\d\d$')), findsOneWidget);
      await _dispose(tester);
    });

    testWidgets('«فواتير معلقة» تتبع أزرار التعليق', (tester) async {
      await _pump(tester, bar(), _overrides(), width: 1200, height: 94);
      expect(find.textContaining('فواتير معلقة'), findsOneWidget);
      await _dispose(tester);

      await _pump(
        tester,
        bar(),
        _overrides(hidden: {PosButton.hold}),
        width: 1200,
        height: 94,
      );
      expect(find.textContaining('فواتير معلقة'), findsNothing);
      await _dispose(tester);
    });

    testWidgets('إغلاق الوردية حرجٌ: يبقى ولو أُخفي كلُّ شيء', (tester) async {
      await _pump(
        tester,
        bar(),
        _overrides(hideAll: true),
        width: 1200,
        height: 94,
      );
      expect(find.text('إغلاق الوردية'), findsOneWidget);
      await _dispose(tester);
    });
  });

  group('PicPos · أزرار شريط السلّة', () {
    testWidgets('«مرتجع بدون فاتورة» يتبع إعداده', (tester) async {
      await _pump(
        tester,
        PicPosReturnEntryToggle(onToggle: () {}),
        _overrides(),
      );
      expect(find.byKey(const ValueKey('return-entry-toggle')), findsOneWidget);
      await _dispose(tester);

      await _pump(
        tester,
        PicPosReturnEntryToggle(onToggle: () {}),
        _overrides(hidden: {PosButton.noInvoiceReturn}),
      );
      expect(find.byKey(const ValueKey('return-entry-toggle')), findsNothing);
      await _dispose(tester);
    });

    testWidgets('«مسح الكل» يتبع إعداده', (tester) async {
      await _pump(tester, PicPosClearCartButton(onClear: () {}), _overrides());
      expect(find.text('مسح الكل'), findsOneWidget);
      await _dispose(tester);

      await _pump(
        tester,
        PicPosClearCartButton(onClear: () {}),
        _overrides(hidden: {PosButton.clearCart}),
      );
      expect(find.text('مسح الكل'), findsNothing);
      await _dispose(tester);
    });
  });

  // ── الكلاسيكيّة ──────────────────────────────────────────────────────────

  // ع-3/B2: حُذف شريط الكلاسيكيّة `PosHeader` (ملف ميت لا يبلغه المستخدم) ومعه
  // مجموعته. ما كانت تحرسه من سلوك: التعليق والمرتجع السريع والتوصيل
  // وإغلاق الوردية الحرج لها نظائر في مجموعات PicPos أعلاه (`_picposPanelFinders`
  // للتعليق والمرتجع السريع والتوصيل، ومجموعة «الشريط العلوي» لـ`PicPosTopBar`
  // للتعليق وإغلاق الوردية).
  // وزرّا «العروض» و«لوحة المفاتيح» كانا في الشريط القديم وحده ولا مقابل لهما في
  // PicPos (قرار تصميم موثَّق في `picpos_pos_operations.dart:13-15`).
  group('PicPos · لا زرَّ «حجز مسبق»', () {
    // الحجوزات أُلغيت نهائياً (قرار المالك 2026-11-22): كان الاختبار يقيس
    // الشريط القديم في وضعَي المطعم/الكافيه؛ يُقاس الآن الشريطُ العلويُّ ولوحةُ
    // الدفع الحيّان في الوضعين نفسيهما.
    for (final mode in [db.IndustryMode.restaurant, db.IndustryMode.cafe]) {
      testWidgets('لا زرَّ «حجز مسبق» في PicPos (${mode.name})', (
        tester,
      ) async {
        await _pump(
          tester,
          PicPosTopBar(
            onHeldOrders: () {},
            onBack: () {},
            onCloseShift: () {},
            onSwitchUser: () {},
          ),
          _overrides(mode: mode),
          width: 1200,
          height: 94,
        );
        expect(find.text('حجز مسبق'), findsNothing);
        expect(find.text('إلغاء الحجز'), findsNothing);
        expect(find.text('وضعية الحجز نشطة'), findsNothing);
        await _dispose(tester);

        await _pump(tester, _picposPanel(), _overrides(mode: mode));
        expect(find.text('حجز مسبق'), findsNothing);
        expect(find.text('إلغاء الحجز'), findsNothing);
        expect(find.text('وضعية الحجز نشطة'), findsNothing);
        await _dispose(tester);
      });
    }
  });

  group('الكلاسيكيّة · لوحة الإجماليّات', () {
    Widget totals() => Consumer(
      builder: (context, ref, _) => CartTotalsPanel(
        posState: ref.watch(posControllerProvider),
        posController: ref.read(posControllerProvider.notifier),
        scaleFactor: 1,
        onOpenDrawer: () {},
        onPreviousInvoices: () {},
        onExpense: () {},
        onSave: () {},
        onCheckout: () {},
        onSaveAndPrint: () {},
        buildTaxToggle: (c, k, s) => const SizedBox.shrink(),
        buildDiscountButton: (r, c, k, s, b) => const SizedBox.shrink(),
      ),
    );

    final cases = <PosButton, String>{
      PosButton.previousInvoices: 'فواتير',
      PosButton.drawer: 'الدرج',
      PosButton.expense: 'مصاريف',
      PosButton.saveOnly: 'حفظ وفتح الدرج',
    };
    for (final e in cases.entries) {
      testWidgets('${e.key.name}: ظاهرٌ بالإعداد ومخفيٌّ عند إطفائه', (
        tester,
      ) async {
        await _pump(tester, totals(), _overrides(), width: 900, height: 900);
        expect(find.text(e.value), findsOneWidget);
        await _dispose(tester);

        await _pump(
          tester,
          totals(),
          _overrides(hidden: {e.key}),
          width: 900,
          height: 900,
        );
        expect(find.text(e.value), findsNothing);
        await _dispose(tester);
      });
    }

    testWidgets('«حفظ وطباعة» حرجٌ: يبقى ولو أُخفي كلُّ شيء', (tester) async {
      await _pump(
        tester,
        totals(),
        _overrides(hideAll: true),
        width: 900,
        height: 900,
      );
      expect(find.text('حفظ وطباعة'), findsWidgets);
      await _dispose(tester);
    });
  });

  // ── الاختصارات ───────────────────────────────────────────────────────────

  group('الاختصار المرتبط بزرٍّ مخفيٍّ معطَّل', () {
    final maps = <String, Map<LogicalKeyboardKey, PosButton>>{
      'PicPos': picposShortcutButtons,
      'الكلاسيكيّة': classicShortcutButtons,
    };
    for (final m in maps.entries) {
      for (final e in m.value.entries) {
        test('${m.key} · ${e.key.debugName} ↔ ${e.value.name}', () {
          bool only(PosButton shown) => e.value == shown;
          // الزرُّ مخفيّ (والباقي ظاهر) ⇒ معطَّل.
          expect(
            isShortcutEnabled(m.value, e.key, (b) => b != e.value),
            isFalse,
          );
          // الزرُّ ظاهر ⇒ يعمل، حتى لو كلُّ الباقي مخفيّ.
          expect(isShortcutEnabled(m.value, e.key, only), isTrue);
        });
      }
    }

    test('مفاتيح الأزرار الحرجة وغير المرتبطة لا تتعطّل أبداً', () {
      // F4 (دفع في PicPos)، F1 (بحث)، Enter/Delete (تحرير/حذف سطر)، Esc، أسهم، وفي الكلاسيكيّة
      // F12 (حفظ وطباعة) وF10 (إغلاق الوردية) وF8.
      for (final k in [
        LogicalKeyboardKey.f1,
        LogicalKeyboardKey.f4,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.delete,
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.arrowDown,
      ]) {
        expect(
          isShortcutEnabled(picposShortcutButtons, k, (_) => false),
          isTrue,
        );
      }
      for (final k in [
        LogicalKeyboardKey.f12,
        LogicalKeyboardKey.f10,
        LogicalKeyboardKey.f8,
        LogicalKeyboardKey.f1,
        LogicalKeyboardKey.escape,
      ]) {
        expect(
          isShortcutEnabled(classicShortcutButtons, k, (_) => false),
          isTrue,
          reason: k.debugName,
        );
      }
    });
  });

  // ── شاشة الإعدادات ───────────────────────────────────────────────────────

  group('شاشة «أزرار نقطة البيع»', () {
    Future<void> pumpSection(
      WidgetTester tester,
      _FakeSettings repo,
      PosLayout layout,
    ) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // يُفكَّك ما سبق: نفسُ موضع الشجرة كان سيُبقي `State` القديم ويتجاهل
      // المستودع الجديد.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            posButtonDeliveryDefaultProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PosButtonsVisibilitySection(layout: layout),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    CheckboxListTile row(WidgetTester tester, PosButton b) => tester
        .widget<CheckboxListTile>(find.byKey(ValueKey('pos_button_${b.name}')));

    for (final layout in PosLayout.values) {
      testWidgets('${layout.name}: صفٌّ لكلِّ زرٍّ في السجلّ لهذه الواجهة', (
        tester,
      ) async {
        await pumpSection(tester, _FakeSettings(), layout);
        final expected = posButtonsFor(layout).map((s) => s.id).toSet();
        for (final b in PosButton.values) {
          expect(
            find.byKey(ValueKey('pos_button_${b.name}')),
            expected.contains(b) ? findsOneWidget : findsNothing,
            reason: b.name,
          );
        }
      });
    }

    testWidgets('الأزرار الحرجة: مفعَّلةٌ ومعطَّلةٌ بملاحظة «لا يمكن إخفاؤه»', (
      tester,
    ) async {
      await pumpSection(tester, _FakeSettings(), PosLayout.picpos);
      for (final b in [PosButton.pay, PosButton.shiftClose]) {
        final r = row(tester, b);
        expect(r.value, isTrue, reason: b.name);
        expect(r.onChanged, isNull, reason: b.name);
      }
      expect(find.text('لا يمكن إخفاؤه'), findsNWidgets(2));
      await pumpSection(tester, _FakeSettings(), PosLayout.classic);
      expect(row(tester, PosButton.saveAndPrint).onChanged, isNull);
    });

    testWidgets('كلُّ زرٍّ غيرِ مقفول: النقر يكتب مفتاحَه false ثم true', (
      tester,
    ) async {
      for (final layout in PosLayout.values) {
        for (final spec in posButtonsFor(layout).where((s) => !s.locked)) {
          final repo = _FakeSettings({spec.settingKey!: 'true'});
          await pumpSection(tester, repo, layout);
          final finder = find.byKey(ValueKey('pos_button_${spec.id.name}'));
          expect(row(tester, spec.id).value, isTrue, reason: spec.settingKey);

          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
          expect(
            repo.values[spec.settingKey],
            'false',
            reason: spec.settingKey,
          );
          expect(row(tester, spec.id).value, isFalse);

          await tester.tap(finder);
          await tester.pumpAndSettle();
          expect(repo.values[spec.settingKey], 'true', reason: spec.settingKey);
        }
      }
    });

    testWidgets('القيمة المخزَّنة false تظهر غيرَ مفعَّلة عند الفتح', (
      tester,
    ) async {
      final repo = _FakeSettings({
        'pos_show_previous_invoices_button': 'false',
        'show_hold_button_pos': 'false',
      });
      await pumpSection(tester, repo, PosLayout.picpos);
      expect(row(tester, PosButton.previousInvoices).value, isFalse);
      expect(row(tester, PosButton.hold).value, isFalse);
      expect(row(tester, PosButton.lastInvoice).value, isTrue);
    });

    testWidgets('«استعادة الافتراضي» تكتب الافتراضيَّ لكلِّ زرٍّ غير مقفول', (
      tester,
    ) async {
      final repo = _FakeSettings({
        for (final s in posButtonsFor(PosLayout.picpos).where((s) => !s.locked))
          s.settingKey!: 'false',
      });
      await pumpSection(tester, repo, PosLayout.picpos);
      final restore = find.byKey(
        const ValueKey('pos_buttons_restore_defaults'),
      );
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      for (final s in posButtonsFor(PosLayout.picpos).where((s) => !s.locked)) {
        // التوصيل يتبع الميزة (مطفأة هنا)؛ الباقي ظاهر.
        final expected = s.id == PosButton.delivery ? 'false' : 'true';
        expect(repo.values[s.settingKey], expected, reason: s.settingKey);
      }
    });
  });
}

/// آخر فاتورة لحقل الرأس — الحقل الوحيد المقروء منها رقمها.
class _FakeInvoice implements db.SalesInvoiceData {
  @override
  String get invoiceNumber => 'INV-1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _lastInvoiceOverride = picposLastInvoiceProvider.overrideWith(
  (ref) => Stream<db.SalesInvoiceData?>.value(_FakeInvoice()),
);
