// QS-د١ — العمودُ الأيسر: أرقامُ سلّة الصورة، تثبيتُ الإجمالي والدفع، والطرقُ
// المختصرة؛ وتوزيعُ الأعمدة وحالاتُ شريط الأجهزة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_methods.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_panel.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/qs/qs_columns.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/qs/qs_status_bar.dart';
import 'package:picpos_erp/services/cfd/cfd_transport.dart'
    show CfdConnectionType;

import '../../helpers/real_cairo_font.dart';
import '../../support/contrast_audit.dart';

/// سلّةُ الصورة المعتمدة.
final _basket = <CartItemEntity>[
  for (final (i, (name, qty, price, disc)) in const [
    ('حليب طازج', 2.0, 0.950, 0.0),
    ('خبز عربي', 3.0, 0.400, 0.0),
    ('جبنة بيضاء', 0.750, 4.800, 0.0),
    ('مياه معدنية', 6.0, 0.350, 0.0),
    ('بيض', 1.0, 3.250, 0.0),
    ('شوكولاتة بالحليب', 4.0, 0.850, 10.0),
  ].indexed)
    CartItemEntity(
      productId: i + 1,
      productName: name,
      productCode: 'P${i + 1}',
      quantity: qty,
      unitPrice: price,
      discountPercent: disc,
    ),
];

class _Cart extends CartController {
  _Cart(this.initial);
  final CartState initial;
  @override
  CartState build() => initial;
}

List<Override> _overrides(
  CartState cart, {
  List<String> permissions = const ['system_admin'],
  Set<String>? methods,
  double buttonHeight = 32,
}) => [
  cartControllerProvider.overrideWith(() => _Cart(cart)),
  databaseProvider.overrideWith((ref) => throw UnimplementedError()),
  currentUserPermissionsProvider.overrideWith((ref) async => permissions),
  for (final p in kPosButtonVisibilityProviders.values)
    p.overrideWith((ref) async => true),
  showSubtotalInPOSProvider.overrideWith((ref) async => true),
  posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
  posButtonHeightProvider.overrideWith((ref) async => buttonHeight),
  posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
  heldOrdersProvider.overrideWith((ref) => Stream.value(const [])),
  allCustomersProvider.overrideWith((ref) => Stream.value(const [])),
  branchCashSafesProvider.overrideWith((ref) async => []),
  branchBankSafesProvider.overrideWith((ref) async => []),
  posCashCustomerIdProvider.overrideWith((ref) async => 1),
  posEnabledPaymentMethodsProvider.overrideWith((ref) async => methods),
];

void main() {
  setUpAll(loadRealCairoFont);

  /// يضخّ العمودَ ويعيد (الطرقَ التي ضُغطت، بلاغاتِ الفيضان).
  Future<({List<String> paid, List<String> overflows})> pump(
    WidgetTester tester,
    List<Override> overrides, {
    Size size = const Size(300, 600),
    Brightness brightness = Brightness.light,
  }) async {
    final paid = <String>[];
    final overflows = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) {
        overflows.add(d.toString().split('\n').take(8).join('\n'));
      } else {
        previous?.call(d);
      }
    };
    await tester.pumpWidget(
      auditApp(
        brightness: brightness,
        overrides: overrides,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: size,
              child: PicPosPaymentPanel(
                onCheckout: () => paid.add('checkout'),
                onSave: () => paid.add('save'),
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
                onPayWith: paid.add,
                onNewCustomer: () {},
                onCustomerVoucher: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    FlutterError.onError = previous;
    return (paid: paid, overflows: overflows);
  }

  String total(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('picpos_payment_panel_total')))
      .data!;

  /// قيمةُ سطرٍ في الملخص (النصُّ الأخير في صفِّه).
  String line(WidgetTester tester, String key) => tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(ValueKey('qs_summary_$key')),
          matching: find.byType(Text),
        ),
      )
      .last
      .data!;

  group('سلّةُ الصورة', () {
    testWidgets('بلا ضريبة: 15.450 − 0.340 = 15.110', (tester) async {
      await pump(tester, _overrides(CartState(items: _basket)));
      expect(line(tester, 'subtotal'), '15.450');
      expect(line(tester, 'line_discount'), '−0.340');
      expect(find.byKey(const ValueKey('qs_summary_invoice_discount')),
          findsNothing);
      expect(total(tester), '15.110');
    });

    testWidgets('الضريبةُ مشمولة: الإجمالي يبقى 15.110 وتُسمّى «مشمولة»', (
      tester,
    ) async {
      final cart = CartState(
        items: _basket,
        taxEnabled: true,
        taxRate: 0.16,
        pricesIncludeTax: true,
      );
      await pump(tester, _overrides(cart));
      expect(line(tester, 'subtotal'), '15.450');
      expect(line(tester, 'line_discount'), '−0.340');
      expect(find.text('الضريبة (مشمولة في الأسعار)'), findsOneWidget);
      expect(line(tester, 'tax'), cart.totals.taxAmount.toStringAsFixed(3));
      expect(total(tester), '15.110');
      expect(cart.totals.total, closeTo(15.110, 1e-9));
    });

    testWidgets('الضريبةُ مضافة: تُجمع فوق 15.110 وتساوي محرّكَ الحساب', (
      tester,
    ) async {
      final cart = CartState(items: _basket, taxEnabled: true, taxRate: 0.16);
      await pump(tester, _overrides(cart));
      expect(line(tester, 'subtotal'), '15.450');
      expect(find.text('الضريبة المضافة'), findsOneWidget);
      expect(line(tester, 'tax'), cart.totals.taxAmount.toStringAsFixed(3));
      expect(total(tester), cart.totals.total.toStringAsFixed(3));
      expect(
        cart.totals.total,
        closeTo(15.110 + cart.totals.taxAmount, 1e-9),
      );
    });

    testWidgets('خصمُ الفاتورة سطرٌ مستقلٌّ عن خصم السطور', (tester) async {
      await pump(
        tester,
        _overrides(CartState(items: _basket, invoiceDiscountAmount: 1.110)),
      );
      expect(line(tester, 'line_discount'), '−0.340');
      expect(line(tester, 'invoice_discount'), '−1.110');
      expect(total(tester), '14.000');
    });
  });

  group('الإجمالي والدفع ظاهران دون تمرير وبلا فيضان', () {
    // ارتفاعُ العمود داخل الشلّ: 1100×700 و1366×768 و1600×900 و1920×1080.
    for (final size in const [
      Size(244, 520),
      Size(256, 585),
      Size(310, 720),
      Size(400, 900),
    ]) {
      for (final b in Brightness.values) {
        testWidgets('${size.width.toInt()}×${size.height.toInt()} ${b.name}', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(1000, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final r = await pump(
            tester,
            _overrides(
              CartState(
                items: _basket,
                invoiceDiscountAmount: 1,
                taxEnabled: true,
                deliveryFee: 1,
              ),
            ),
            size: size,
            brightness: b,
          );
          expect(r.overflows, isEmpty, reason: r.overflows.join('\n---\n'));
          final area = Offset.zero & size;
          for (final f in [
            find.byKey(const ValueKey('picpos_payment_panel_total')),
            find.byKey(const Key('qs_pay')),
            find.byKey(const Key('qs_pay_cash')),
          ]) {
            final rect = tester.getRect(f);
            expect(area.expandToInclude(rect), area, reason: '$f @ $rect');
          }
          // المثبَّتُ يُضغَط فعلاً: لا شيءَ فوقه.
          await tester.tap(find.byKey(const Key('qs_pay')));
          expect(r.paid, ['checkout']);
        });
      }
    }
  });

  group('عملياتُ الفاتورة ظاهرةٌ دون تمرير', () {
    // ارتفاعُ العمود المقيس داخل الغلاف عند 1100×700 و1366×768 و1600×900.
    for (final size in const [
      Size(244, 502),
      Size(252, 570),
      Size(304, 702),
    ]) {
      testWidgets('${size.width.toInt()}×${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1000, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await pump(
          tester,
          _overrides(
            CartState(items: _basket, taxEnabled: true),
            buttonHeight: 40, // الافتراضيُّ في لقطات الغلاف
          ),
          size: size,
        );
        expect(r.overflows, isEmpty, reason: r.overflows.join('\n---\n'));
        final fold = tester.getRect(find.byKey(const Key('qs_side_scroll')));
        for (final label in [
          'حفظ الفاتورة',
          'الفاتورة السابقة',
          'تعليق الفاتورة',
          'المعلقة (0)',
          // عند 1100×700 ينزل آخرُ صفٍّ وحدَه تحت الطيّة.
          if (size.height > 502) 'فتح الدرج',
        ]) {
          final rect = tester.getRect(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(InkWell),
            ),
          );
          expect(rect.bottom, lessThanOrEqualTo(fold.bottom), reason: label);
          expect(rect.height, greaterThanOrEqualTo(26), reason: label);
        }
      });
    }
  });

  testWidgets('«سند مالي» لمن يملك القبضَ أو الصرف، لا لغيرهما', (tester) async {
    for (final (code, shown) in const [
      ('customer_refund', true),
      ('pos_customer_receipt', true),
      ('pos_access', false),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(
        tester,
        _overrides(CartState(items: _basket), permissions: [code]),
      );
      expect(
        find.byKey(const Key('qs_customer_voucher')),
        shown ? findsOneWidget : findsNothing,
        reason: code,
      );
    }
  });

  group('الطرقُ المختصرة', () {
    testWidgets('كلُّ زرٍّ يطلب طريقتَه؛ والمختلطُ «multiple»', (tester) async {
      final r = await pump(
        tester,
        _overrides(
          CartState(
            items: _basket,
            selectedCustomerId: 7,
            selectedCustomerName: 'شركة النيل',
          ),
        ),
      );
      for (final id in ['cash', 'card', 'multiple', 'credit']) {
        await tester.tap(find.byKey(Key('qs_pay_$id')));
      }
      expect(r.paid, ['cash', 'card', 'multiple', 'credit']);
    });

    for (final (name, id) in const [('بلا عميل', null), ('عميل نقدي', 1)]) {
      testWidgets('«على الحساب» معطّلٌ: $name', (tester) async {
        final r = await pump(
          tester,
          _overrides(CartState(items: _basket, selectedCustomerId: id)),
        );
        await tester.tap(find.byKey(const Key('qs_pay_credit')));
        expect(r.paid, isEmpty);
        expect(
          find.byTooltip('اختر عميلاً مسجلاً للبيع على الحساب'),
          findsOneWidget,
        );
      });
    }

    testWidgets('ما لا يملكه الكاشيرُ أو أطفأه الإعدادُ لا يظهر', (
      tester,
    ) async {
      await pump(
        tester,
        _overrides(
          CartState(items: _basket),
          permissions: const [
            'pos_payment_cash',
            'pos_payment_card',
            'pos_payment_multiple',
          ],
          methods: const {'cash', 'card', 'credit'},
        ),
      );
      expect(find.byKey(const Key('qs_pay_cash')), findsOneWidget);
      expect(find.byKey(const Key('qs_pay_card')), findsOneWidget);
      expect(find.byKey(const Key('qs_pay_multiple')), findsNothing);
      expect(find.byKey(const Key('qs_pay_credit')), findsNothing);
    });

    testWidgets('السلّةُ الفارغة تعطّل الدفعَ والطرقَ والحفظ', (tester) async {
      final r = await pump(tester, _overrides(const CartState()));
      await tester.tap(find.byKey(const Key('qs_pay')));
      await tester.tap(find.byKey(const Key('qs_pay_cash')));
      await tester.ensureVisible(find.text('حفظ الفاتورة'));
      await tester.tap(find.text('حفظ الفاتورة'));
      expect(r.paid, isEmpty);
    });
  });

  group('الأعمدة 26/52/22', () {
    test('على عرضٍ واسع تطابق نسبَ الوثيقة', () {
      final c = QsColumns.of(
        1600,
        centerShare: QsColumns.defaultCenterShare,
      );
      expect(c.side / 1600, closeTo(0.22, 0.005));
      expect(c.center / 1600, closeTo(0.52, 0.005));
      expect(c.catalog / 1600, closeTo(0.26, 0.015));
    });

    test('المجموعُ مع المقبض والفاصل = العرضُ كلُّه في كلّ مقاس ونصيب', () {
      for (final w in [600.0, 888.0, 1088.0, 1354.0, 1908.0]) {
        for (final share in [0.1, 0.4, 0.52, 0.6, 0.9]) {
          final c = QsColumns.of(w, centerShare: share);
          expect(
            c.catalog + c.center + c.side + QsColumns.handle + QsColumns.gap,
            closeTo(w, 1e-6),
          );
          expect(c.catalog, greaterThan(0), reason: '$w/$share');
        }
      }
    });

    test('بطاقاتُ الكتالوج لا تضيق عن 80 بكسل مهما كان الإعداد', () {
      for (final w in [900.0, 1088.0, 1354.0, 1588.0, 1908.0]) {
        final c = QsColumns.of(w, centerShare: QsColumns.defaultCenterShare);
        final n = c.gridColumns(8);
        expect((c.catalog - 24 - 8 * (n - 1)) / n, greaterThan(80),
            reason: '$w ⇒ $n');
      }
      final wide = QsColumns.of(1588, centerShare: 0.52);
      expect(wide.gridColumns(8), 4, reason: 'كما في الصورة');
      expect(wide.gridColumns(3), 3, reason: 'إعدادٌ أقلّ يُحترم');
    });

    test('النافذةُ الضيّقة تحفظ حدّاً أدنى للكتالوج والأيسر', () {
      final c = QsColumns.of(1088, centerShare: QsColumns.maxCenterShare);
      expect(c.catalog, greaterThanOrEqualTo(250));
      expect(c.side, greaterThanOrEqualTo(244 - 6));
    });
  });

  group('شريط الحالة: «متصل» من فحصٍ حقيقيٍّ فقط', () {
    test('الخادم', () {
      expect(qsServerState(isClient: true, live: true), QsLinkState.connected);
      expect(
        qsServerState(isClient: true, live: false),
        QsLinkState.disconnected,
      );
      expect(qsServerState(isClient: false, live: false), QsLinkState.local);
    });

    test('الميزان وشاشة العميل', () {
      expect(qsScaleState(portOpen: false), QsLinkState.unverified);
      // النقلُ الشبكيُّ يرفع رايتَه بلا أيّ شاشةٍ متّصلة.
      expect(
        qsCustomerDisplayState(
          type: CfdConnectionType.network,
          transportConnected: true,
          networkClients: 0,
        ),
        QsLinkState.unverified,
      );
      expect(
        qsCustomerDisplayState(
          type: CfdConnectionType.network,
          transportConnected: true,
          networkClients: 1,
        ),
        QsLinkState.connected,
      );
    });

    testWidgets('الطابعةُ وجهازُ الدفع «غير متحقق»', (tester) async {
      await tester.pumpWidget(
        auditApp(
          brightness: Brightness.light,
          home: const Scaffold(body: QsStatusBar()),
        ),
      );
      expect(find.text('الطابعة: غير متحقق'), findsOneWidget);
      expect(find.text('جهاز الدفع: غير متحقق'), findsOneWidget);
      expect(find.textContaining(': متصل'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
