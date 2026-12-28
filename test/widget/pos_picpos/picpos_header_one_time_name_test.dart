// POS-1 (1): «اسم نصي» ظاهرٌ في العمود الأيسر للبيع النقدي، ويحفظ الاسم في
// السلّة، ويتعطّل لعميل مسجَّل. ولا نسخةَ ثانية منه أو من العميل في ترويسة السلّة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_methods.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_panel.dart';

void main() {
  const button = Key('qs_adhoc_name');
  var refocused = 0;

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool customerButton = true,
  }) async {
    refocused = 0;
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWith((ref) => throw UnimplementedError()),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['system_admin']),
      for (final p in kPosButtonVisibilityProviders.values)
        p.overrideWith((ref) async =>
            p == showAddCustomerInPOSProvider ? customerButton : true),
      showSubtotalInPOSProvider.overrideWith((ref) async => true),
      posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
      posButtonHeightProvider.overrideWith((ref) async => 32.0),
      posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
      heldOrdersProvider.overrideWith((ref) => Stream.value(const [])),
      allCustomersProvider.overrideWith((ref) => Stream.value(const [])),
      branchCashSafesProvider.overrideWith((ref) async => []),
      branchBankSafesProvider.overrideWith((ref) async => []),
      posCashCustomerIdProvider.overrideWith((ref) async => 1),
      posEnabledPaymentMethodsProvider.overrideWith((ref) async => null),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 900,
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
              onDialogClosed: () => refocused++,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('tapping the button saves the typed name on the cart',
      (tester) async {
    final container = await pump(tester);

    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('picpos_pos_one_time_name')), '  سليمان  ');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(container.read(cartControllerProvider).adhocCustomerName, 'سليمان');
    expect(find.text('عميل نقدي: سليمان'), findsOneWidget);
    expect(refocused, 1);
  });

  testWidgets('a registered customer keeps their own name',
      (tester) async {
    final container = await pump(tester);
    container
        .read(cartControllerProvider.notifier)
        .setCustomer(5, 'شركة النيل');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picpos_pos_one_time_name')), findsNothing);
    expect(find.text('شركة النيل'), findsOneWidget);
  });

  testWidgets('customer button hidden: the chosen customer stays readable only',
      (tester) async {
    final container = await pump(tester, customerButton: false);
    const readOnly = Key('qs_customer_readonly');
    expect(find.byKey(readOnly), findsNothing);

    container
        .read(cartControllerProvider.notifier)
        .setCustomer(5, 'شركة النيل');
    await tester.pumpAndSettle();

    expect(find.text('شركة النيل'), findsOneWidget);
    expect(
      tester
          .widget<InkWell>(find.descendant(
              of: find.byKey(readOnly), matching: find.byType(InkWell)))
          .onTap,
      isNull,
    );
    expect(find.byKey(const Key('qs_customer_card')), findsNothing);
  });
}
