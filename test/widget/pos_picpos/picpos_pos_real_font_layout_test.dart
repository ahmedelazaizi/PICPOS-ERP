// DEFECT-047/048/050 — POS layout measured with the REAL app theme + Cairo font
// (the default Ahem test font hides the 1-22px overflows the visual E2E found).
//
//   * product loading cards (047), the payment-panel mini action row (048);
//   * the English (LTR) POS at 1366x768 (050): invoice header labels, cart
//     table header column ORDER follows the ambient direction and labels are
//     never broken mid-word, «المستودع» is translated through the i18n catalog.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/product_card_shimmer.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_last_invoice_provider.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_invoice_header.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_items_table.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_methods.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_panel.dart';

import '../../helpers/real_cairo_font.dart';
import '../../support/contrast_audit.dart';

class _FakeCart extends CartController {
  @override
  CartState build() => CartState(items: [
        CartItemEntity(
          productId: 1,
          productName: 'قهوة',
          productCode: 'P1',
          quantity: 1,
          unitPrice: 3.5,
        ),
        CartItemEntity(
          productId: 2,
          productName: 'ماء',
          productCode: 'P2',
          quantity: 2,
          unitPrice: 0.5,
        ),
      ]);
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

final _overrides = <Override>[
  cartControllerProvider.overrideWith(_FakeCart.new),
  authProvider.overrideWith(_Auth.new),
  heldOrdersProvider.overrideWith((ref) => Stream.value(const [])),
  currentUserPermissionsProvider
      .overrideWith((ref) async => const ['system_admin']),
  showAddCustomerInPOSProvider.overrideWith((ref) async => true),
  showOrderTypeInPOSProvider.overrideWith((ref) async => true),
  showLastInvoiceButtonProvider.overrideWith((ref) async => true),
  posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
  posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
  posCartItemScaleProvider.overrideWith((ref) async => 1.0),
  posButtonHeightProvider.overrideWith((ref) async => 32.0),
  posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
  showSubtotalInPOSProvider.overrideWith((ref) async => true),
  showTaxButtonInPOSProvider.overrideWith((ref) async => true),
  showDiscountButtonInPOSProvider.overrideWith((ref) async => true),
  showDrawerButtonInPOSProvider.overrideWith((ref) async => true),
  showExpenseButtonInPOSProvider.overrideWith((ref) async => true),
  showSaveOnlyInPOSProvider.overrideWith((ref) async => true),
  showHoldButtonInPOSProvider.overrideWith((ref) async => true),
  showReturnButtonInPOSProvider.overrideWith((ref) async => true),
  showExchangeButtonInPOSProvider.overrideWith((ref) async => true),
  branchCashSafesProvider.overrideWith((ref) async => []),
  branchBankSafesProvider.overrideWith((ref) async => []),
  posCashCustomerIdProvider.overrideWith((ref) async => null),
  posEnabledPaymentMethodsProvider.overrideWith((ref) async => null),
  picposLastInvoiceProvider.overrideWith((ref) => Stream.value(null)),
  allWarehousesProvider.overrideWith((ref) => Stream.value(const [])),
  allCustomersProvider.overrideWith((ref) => Stream.value(const [])),
];

Widget _panel() => PicPosPaymentPanel(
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
      onPayWith: (_) {},
      onNewCustomer: () {},
      onCustomerVoucher: () {},
    );

/// Pumps [child] under the real PicPos theme and returns the overflow reports.
Future<List<String>> _pump(
  WidgetTester tester,
  Widget child, {
  required Brightness brightness,
  required TextDirection dir,
  required Size size,
  double? width,
  double? height,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overflows = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    final s = d.toString();
    if (s.contains('overflowed')) {
      overflows.add(s
          .split('\n')
          .where((l) => l.contains('overflowed by') || l.contains('.dart:'))
          .take(3)
          .join(' | '));
    } else {
      previous?.call(d);
    }
  };
  addTearDown(() => FlutterError.onError = previous);
  await tester.pumpWidget(auditApp(
    brightness: brightness,
    direction: dir,
    overrides: _overrides,
    home: Scaffold(
      body: Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(width: width, height: height, child: child),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
  return overflows;
}

Future<void> _dispose(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

void main() {
  setUpAll(loadRealCairoFont);

  group('DEFECT-047 — product loading cards never overflow', () {
    for (final w in [88.0, 110.0, 140.0, 190.0]) {
      for (final dir in TextDirection.values) {
        for (final b in Brightness.values) {
          testWidgets('card width $w ${dir.name} ${b.name}', (tester) async {
            final o = await _pump(
              tester,
              const ProductCardShimmer(),
              brightness: b,
              dir: dir,
              size: const Size(1366, 768),
              width: w,
              height: 170,
            );
            expect(o, isEmpty, reason: o.join('\n'));
          });
        }
      }
    }
  });

  group('DEFECT-048 — payment panel mini actions + bottom buttons fit', () {
    // The side column is 22%: 244px (its floor) at 1100, ~400px at 1920.
    for (final size in const [Size(1366, 768), Size(1920, 1080)]) {
      final w = size.width < 1500 ? 244.0 : 400.0;
      for (final dir in TextDirection.values) {
        for (final b in Brightness.values) {
          testWidgets('${size.width.toInt()}x${size.height.toInt()} '
              '${dir.name} ${b.name}', (tester) async {
            final o = await _pump(tester, _panel(),
                brightness: b, dir: dir, size: size, width: w);
            await _dispose(tester);
            expect(o, isEmpty, reason: o.join('\n'));
          });
        }
      }
    }
  });

  group('DEFECT-050 — English LTR POS at 1366x768', () {
    setUp(() async {
      await I18nCatalog.load();
      I18nCatalog.setLocale(const Locale('en'));
    });
    tearDown(() => I18nCatalog.setLocale(const Locale('ar', 'EG')));

    testWidgets('warehouse label follows a LIVE ar -> en switch (not a stale const)',
        (tester) async {
      I18nCatalog.setLocale(const Locale('ar', 'EG'));
      final o = await _pump(
        tester,
        ValueListenableBuilder<Locale>(
          valueListenable: I18nCatalog.localeNotifier,
          builder: (_, __, ___) =>
              PicPosInvoiceHeader(onShowLastInvoice: () {}),
        ),
        brightness: Brightness.dark,
        dir: TextDirection.ltr,
        size: const Size(1366, 768),
        width: 456,
      );
      expect(o, isEmpty, reason: o.join('\n'));
      expect(find.text('المستودع'), findsOneWidget);
      I18nCatalog.setLocale(const Locale('en'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Warehouse'), findsOneWidget);
      expect(find.text('المستودع'), findsNothing);
      await _dispose(tester);
    });
    for (final b in Brightness.values) {
      testWidgets('invoice header: no overflow, warehouse translated (${b.name})',
          (tester) async {
        final o = await _pump(
          tester,
          PicPosInvoiceHeader(onShowLastInvoice: () {}),
          brightness: b,
          dir: TextDirection.ltr,
          size: const Size(1366, 768),
          width: 456,
        );
        expect(o, isEmpty, reason: o.join('\n'));
        expect(find.text('Warehouse'), findsOneWidget);
        expect(find.text('المستودع'), findsNothing);
        await _dispose(tester);
      });

      testWidgets('cart table: LTR column order + whole-word headers (${b.name})',
          (tester) async {
        final o = await _pump(
          tester,
          PicPosItemsTable(selectedIndex: 0, onSelect: (_) {}, onRemove: (_) {}),
          brightness: b,
          dir: TextDirection.ltr,
          size: const Size(1366, 768),
          width: 456,
          height: 260,
        );
        expect(o, isEmpty, reason: o.join('\n'));
        double x(String label) => tester.getCenter(find.text(label)).dx;
        // In LTR the first logical column (material) sits left of the total.
        expect(x('Material'), lessThan(x('Quantity')));
        expect(x('Quantity'), lessThan(x('Price')));
        expect(x('Price'), lessThan(x('Total')));
        // Every header label is laid out on ONE line (no «Discou/nt»).
        for (final label in ['Quantity', 'Price', 'Total']) {
          expect(tester.getSize(find.text(label)).height, lessThan(24),
              reason: '$label wrapped');
        }
        await _dispose(tester);
      });

      testWidgets('payment panel buttons: no overflow, not ellipsized at start '
          '(${b.name})', (tester) async {
        final o = await _pump(tester, _panel(),
            brightness: b,
            dir: TextDirection.ltr,
            size: const Size(1366, 768),
            width: 244);
        expect(o, isEmpty, reason: o.join('\n'));
        // The labels are scaled to fit, never cut with a leading «…».
        for (final label in ['Exchange', 'Quick Return']) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        await _dispose(tester);
      });
    }
  });

  // عمودُ الوسط داخل الغلاف عند 1100×700 عرضُه 376: السعرُ كان يظهر «0.95».
  testWidgets('narrow cart: every number is shown whole', (tester) async {
    final o = await _pump(
      tester,
      PicPosItemsTable(
          selectedIndex: 0,
          onSelect: (_) {},
          onRemove: (_) {},
          onEdit: (_) {}),
      brightness: Brightness.light,
      dir: TextDirection.rtl,
      size: const Size(1100, 700),
      width: 376,
      height: 260,
    );
    expect(o, isEmpty, reason: o.join('\n'));
    final fields = tester.allRenderObjects.whereType<RenderEditable>().toList();
    expect(fields, hasLength(6), reason: 'كميةٌ وسعرٌ وخصمٌ لسطرين');
    for (final f in fields) {
      final text = f.text!.toPlainText();
      expect(f.maxScrollExtent, 0, reason: '«$text» مقصوص');
      expect(f.text!.style!.fontSize, greaterThanOrEqualTo(10), reason: text);
    }
    await _dispose(tester);
  });

  group('DEFECT-053 — unit price uses the same 3 decimals as the totals', () {
    testWidgets('price cell shows 3.500 / 0.500, quantity stays «1»',
        (tester) async {
      final o = await _pump(
        tester,
        PicPosItemsTable(selectedIndex: 0, onSelect: (_) {}, onRemove: (_) {}),
        brightness: Brightness.light,
        dir: TextDirection.rtl,
        size: const Size(1366, 768),
        width: 456,
        height: 260,
      );
      expect(o, isEmpty, reason: o.join('\n'));
      expect(find.text('3.500'), findsNWidgets(2),
          reason: 'خانةُ السعر ومجموعُ السطر بلا رمز عملة');
      expect(find.text('0.500'), findsOneWidget);
      expect(find.text('3.5'), findsNothing);
      expect(find.text('1'), findsWidgets);
      await _dispose(tester);
    });
  });
}
