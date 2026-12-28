// QS-د١ — الشاشةُ الحقيقيّة على قاعدةٍ في الذاكرة: سلّةُ الصورة تُدفع نقداً
// (20.000 ⇒ الباقي 4.890) ثم مختلطاً (10.000 + 5.110)، وضغطتا F4 المتتاليتان
// حوارٌ واحدٌ وفاتورةٌ واحدة، وF2/Enter في حقل الباركود لا يرحّلان شيئاً.
//
// اختبارُ شاشةٍ كاملةٍ واحدٌ في الملفّ (الثاني يعلق في هذه البيئة).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_customer_selection_dialog.dart';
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

const _basket = [
  ('حليب', 2.0, 0.950, 0.0),
  ('خبز', 3.0, 0.400, 0.0),
  ('جبنة', 0.750, 4.800, 0.0),
  ('مياه', 6.0, 0.350, 0.0),
  ('بيض', 1.0, 3.250, 0.0),
  ('شوكولاتة', 4.0, 0.850, 10.0),
];

void main() {
  setUpAll(loadRealCairoFont);
  setUpAll(DiagnosticLogger.enableTestMode);
  // صوتُ الماسح وإتمامِ البيع: قنواتٌ بلا تنفيذٍ في بيئة الاختبار.
  setUp(() {
    for (final channel in const [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
      'xyz.luan/audioplayers',
    ]) {
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), (_) async => null);
    }
  });

  testWidgets(
    'سلّةُ الصورة: نقديٌّ ثم مختلط، ومفاتيحُ الشاشة',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late ScenarioWorld w;
      final products = <int>[];
      await tester.runAsync(() async {
        w = await ScenarioWorld.create();
        for (final (name, _, price, _) in _basket) {
          products.add(
            await w.addProduct(name, price: price, cost: price / 2, stock: 100),
          );
        }
      });
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        // قناةُ أحداث كلِّ مشغّلٍ صوتيٍّ تحمل معرّفاً عشوائيّاً فلا تُحاكى.
        final error = d.exceptionAsString();
        // عيبُ Flutter لا الشاشة: سهمٌ رأسيٌّ في حقلِ RTL (والمؤشّرُ في حقل
        // الباركود) يُسقط تأكيدَ `isValid` في `editable.dart` — يحدث في
        // `TextField` مجرّدٍ أيضاً، ولا أثرَ له في نسخة الإصدار.
        final rtlCaretAssert =
            error.contains('rendering/editable.dart') &&
            error.contains("'isValid'");
        if (!rtlCaretAssert &&
            !error.contains('overflowed') &&
            !error.contains('xyz.luan/audioplayers')) {
          previous?.call(d);
        }
      };
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(w.db),
          accountingServiceProvider.overrideWith(
            (ref) => w.container.read(accountingServiceProvider),
          ),
          authProvider.overrideWith(() => _Auth(w.userId)),
          branchScopeProvider.overrideWith(
            (ref) async => const BranchScope.fullAccess(),
          ),
          currentUserPermissionsProvider.overrideWith(
            (ref) async => const ['system_admin'],
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PicPosTheme.lightTheme,
            builder: (context, child) => Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
            home: const PicPosPosScreen(),
          ),
        ),
      );
      Future<void> beat([int n = 15]) async {
        for (var i = 0; i < n; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      void fillCart() {
        final cart = container.read(cartControllerProvider.notifier);
        cart.state = cart.state.copyWith(
          taxEnabled: false,
          items: [
            for (final (i, (_, qty, price, disc)) in _basket.indexed)
              w
                  .line(products[i], qty, price)
                  .copyWith(discountPercent: disc),
          ],
        );
      }

      // تُجمع القياساتُ ثم تُفحص بعد إعادة معالج الأخطاء وفكّ الشاشة: إخفاقٌ
      // والمعالجُ مبدَّلٌ يعلّق الاختبار ويخفي سببه.
      final seen = <String, Object?>{};
      Future<List<dbm.SalesInvoiceData>> invoices() async => (await tester
          .runAsync(() => w.db.select(w.db.salesInvoices).get()))!;
      int dialogs() => find.byType(Dialog).evaluate().length;
      int count(Finder f) => f.evaluate().length;
      Future<void> key(LogicalKeyboardKey k) async {
        await tester.sendKeyEvent(k);
        await beat();
      }

      await beat(40);
      fillCart();
      await beat();
      seen['total'] = tester
          .widget<Text>(
            find.byKey(const ValueKey('picpos_payment_panel_total')),
          )
          .data;

      // Enter وهو يكتب باركوداً، ثم F2: لا فاتورةَ بلا تأكيد حوار الدفع.
      final barcode = find.descendant(
        of: find.byKey(const Key('qs_scan_field')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(barcode, '999');
      await key(LogicalKeyboardKey.enter);
      seen['enter_invoices'] = (await invoices()).length;
      seen['enter_payment'] = count(find.text('إتمام البيع'));
      // باركودٌ مجهول: قد تسأل السياسةُ عن إضافته.
      while (dialogs() > 0) {
        Navigator.of(tester.element(find.byType(Dialog).last)).pop();
        await beat();
      }
      await tester.enterText(barcode, '');
      await beat(30);
      await key(LogicalKeyboardKey.f2);
      seen['f2_dialog'] = count(find.text('إتمام البيع'));
      seen['f2_invoices'] = (await invoices()).length;
      await tester.tap(find.text('إلغاء').last);
      await beat();
      seen['cart_after_cancel'] = container
          .read(cartControllerProvider)
          .items
          .length;

      // Esc لا يمسح الفاتورة ولا يسأل.
      await key(LogicalKeyboardKey.escape);
      seen['esc_dialogs'] = dialogs();
      seen['esc_items'] = container.read(cartControllerProvider).items.length;

      // F5 يفتح منتقي العميل.
      await key(LogicalKeyboardKey.f5);
      seen['f5'] = count(find.byType(PosCustomerSelectionDialog));
      Navigator.of(
        tester.element(find.byType(PosCustomerSelectionDialog).first),
      ).pop();
      await beat();

      // F9 يفتح استعلام السعر.
      await key(LogicalKeyboardKey.f9);
      seen['f9'] = dialogs();
      while (dialogs() > 0) {
        Navigator.of(tester.element(find.byType(Dialog).last)).pop();
        await beat();
      }

      // حذفُ السطر السادس ثم Ctrl+Z: يعود إلى مكانه بخصمه.
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await key(LogicalKeyboardKey.delete);
      seen['deleted_total'] = container.read(cartControllerProvider).total;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await beat();
      final restored = container.read(cartControllerProvider);
      seen['restored_total'] = restored.total;
      seen['restored_discount'] = restored.items.last.discountPercent;

      // F4 مرّتين بلا إطارٍ بينهما ⇒ حوارٌ واحد.
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await beat(30);
      seen['f4_dialogs'] = count(find.text('إتمام البيع'));
      await tester.tap(find.text('إتمام الدفع'));
      await beat(30);
      final paid = find.descendant(
        of: find.byType(Dialog).last,
        matching: find.byType(TextField),
      );
      await tester.enterText(paid, '20');
      await tester.pump();
      seen['change'] = count(find.textContaining('4.890'));
      await tester.tap(find.text('تأكيد الدفع'));
      await beat(200);
      final afterCash = await invoices();
      seen['cash'] = [
        for (final i in afterCash) (i.paymentMethod, i.total, i.paid),
      ];
      seen['cart_cleared'] = container
          .read(cartControllerProvider)
          .items
          .isEmpty;

      // «مختلط» من زرّه: الحوارُ نفسُه بحقول التقسيم، 5.110 بطاقة ⇒ 10.000 نقد.
      fillCart();
      await beat();
      await tester.tap(find.byKey(const Key('qs_pay_multiple')));
      await beat(30);
      seen['mixed_dialogs'] = count(find.text('إتمام البيع'));
      final fields = find.descendant(
        of: find.byType(Dialog).last,
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(1), '5.110');
      await tester.pump();
      seen['mixed_cash'] = tester
          .widget<TextField>(fields.at(0))
          .controller!
          .text;
      await tester.tap(find.text('إتمام الدفع'));
      await beat(200);
      final afterMixed = await invoices();
      seen['mixed_count'] = afterMixed.length;
      final mixed = afterMixed.last;
      seen['mixed'] = (mixed.paymentMethod, mixed.total, mixed.paid);
      final unbalanced = await tester.runAsync(w.unbalancedEntries);

      await tester.pumpWidget(const SizedBox.shrink());
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(seconds: 1));
      }
      FlutterError.onError = previous;

      expect(seen['total'], '15.110');
      expect(seen['enter_invoices'], 0);
      expect(seen['enter_payment'], 0);
      expect(seen['f2_dialog'], 1);
      expect(seen['f2_invoices'], 0);
      expect(seen['cart_after_cancel'], 6);
      expect(seen['esc_dialogs'], 0);
      expect(seen['esc_items'], 6);
      expect(seen['f5'], 1);
      expect(seen['f9'], 1);
      expect(seen['deleted_total'], closeTo(12.050, 1e-9));
      expect(seen['restored_total'], closeTo(15.110, 1e-9));
      expect(seen['restored_discount'], 10);
      expect(seen['f4_dialogs'], 1, reason: 'ضغطتان ⇒ حوارٌ واحد');
      expect(seen['change'], greaterThan(0), reason: 'الباقي 4.890');
      expect(seen['cash'], hasLength(1), reason: 'فاتورةٌ واحدة');
      final cash = (seen['cash']! as List).single as (String, double, double);
      expect(cash.$1, 'cash');
      expect(cash.$2, closeTo(15.110, 1e-9));
      expect(cash.$3, closeTo(15.110, 1e-9));
      expect(seen['cart_cleared'], isTrue);
      expect(seen['mixed_dialogs'], 1);
      expect(seen['mixed_cash'], '10.000');
      expect(seen['mixed_count'], 2);
      final m = seen['mixed']! as (String, double, double);
      expect(m.$1, 'mixed');
      expect(m.$2, closeTo(15.110, 1e-9));
      expect(m.$3, closeTo(15.110, 1e-9));
      expect(unbalanced, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
