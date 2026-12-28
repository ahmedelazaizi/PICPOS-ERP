// S4.4 — البيع السريع: اسمُ العميل النقديّ الحرّ يظهر نصّاً واضحاً في سطر
// العميل (لا أيقونةُ قلمٍ وحدها)، وتلميحُ البحث بالاسم أو الهاتف قائم.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_panel.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester tester, {int? cashId = 1}) async {
    final container = ProviderContainer(overrides: [
      showAddCustomerInPOSProvider.overrideWith((ref) async => true),
      showOrderTypeInPOSProvider.overrideWith((ref) async => true),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
      posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
      posButtonHeightProvider.overrideWith((ref) async => 32.0),
      posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
      showSubtotalInPOSProvider.overrideWith((ref) async => true),
      showTaxButtonInPOSProvider.overrideWith((ref) async => true),
      showDiscountButtonInPOSProvider.overrideWith((ref) async => true),
      showDrawerButtonInPOSProvider.overrideWith((ref) async => true),
      showExpenseButtonInPOSProvider.overrideWith((ref) async => true),
      showSaveOnlyInPOSProvider.overrideWith((ref) async => true),
      showHoldButtonInPOSProvider.overrideWith((ref) async => true),
      // العميلُ المسجَّل يقرأ رصيدَه ونقاطَه؛ لا قاعدةَ هنا.
      databaseProvider.overrideWith((ref) => throw UnimplementedError()),
      allCustomersProvider.overrideWith((ref) => Stream.value([])),
      heldOrdersProvider.overrideWith((ref) => Stream.value([])),
      branchCashSafesProvider.overrideWith((ref) async => []),
      branchBankSafesProvider.overrideWith((ref) async => []),
      posCashCustomerIdProvider.overrideWith((ref) async => cashId),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 662,
              child: PicPosPaymentPanel(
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
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
    return container;
  }

  testWidgets('a typed one-time name is shown as text on the customer row',
      (tester) async {
    final c = await pump(tester);
    expect(find.text('نقدي افتراضي · بلا حساب'), findsOneWidget);
    c
        .read(cartControllerProvider.notifier)
        .setAdhocCustomer(name: 'سليمان', phone: null, note: null);
    await tester.pump();
    expect(find.text('عميل نقدي: سليمان'), findsOneWidget);
    expect(find.text('نقدي افتراضي · بلا حساب'), findsNothing);
    expect(find.byTooltip('ابحث عن عميل بالاسم أو الهاتف · F5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a registered customer with a stale free name shows the registered '
      'name (the row never prints the free name)', (tester) async {
    final c = await pump(tester);
    final cart = c.read(cartControllerProvider.notifier);
    // حالةٌ عالقةٌ يجب ألّا تُنتَج عبر setCustomer؛ تُحقَن مباشرةً لاختبار العرض.
    cart.state = c.read(cartControllerProvider).copyWith(
          selectedCustomerId: 5,
          selectedCustomerName: 'شركة النيل',
          adhocCustomerName: 'سليمان',
        );
    await tester.pump();
    expect(find.text('شركة النيل'), findsOneWidget);
    expect(find.textContaining('سليمان'), findsNothing);
  });
}
