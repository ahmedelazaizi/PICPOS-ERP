import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_panel.dart';

void main() {
  for (final showReturn in [true, false]) {
    for (final showExchange in [true, false]) {
      testWidgets(
        'return button $showReturn / exchange button $showExchange follow settings',
        (tester) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                // CON-U (2026-12-16): the quick-return and exchange buttons also need
                // the user's grant, so this test gives it: it checks that the SETTING
                // decides, not the grant (the grant has its own tests).
                currentUserPermissionsProvider.overrideWith(
                    (ref) async => const ['pos_return', 'pos_exchange']),
                showAddCustomerInPOSProvider.overrideWith((ref) async => true),
                showOrderTypeInPOSProvider.overrideWith((ref) async => true),
                posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
                posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
                posButtonHeightProvider.overrideWith((ref) async => 32.0),
                posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
                showSubtotalInPOSProvider.overrideWith((ref) async => true),
                showTaxButtonInPOSProvider.overrideWith((ref) async => true),
                showDiscountButtonInPOSProvider
                    .overrideWith((ref) async => true),
                showDrawerButtonInPOSProvider.overrideWith((ref) async => true),
                showExpenseButtonInPOSProvider
                    .overrideWith((ref) async => true),
                showSaveOnlyInPOSProvider.overrideWith((ref) async => true),
                showHoldButtonInPOSProvider.overrideWith((ref) async => true),
                showReturnButtonInPOSProvider
                    .overrideWith((ref) async => showReturn),
                showExchangeButtonInPOSProvider
                    .overrideWith((ref) async => showExchange),
                heldOrdersProvider.overrideWith((ref) => Stream.value([])),
                branchCashSafesProvider.overrideWith((ref) async => []),
                branchBankSafesProvider.overrideWith((ref) async => []),
                posCashCustomerIdProvider.overrideWith((ref) async => null),
              ],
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
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(find.text('مرتجع سريع'),
              showReturn ? findsOneWidget : findsNothing);
          expect(find.text('استبدال'),
              showExchange ? findsOneWidget : findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final showCustomer in [true, false]) {
    for (final showOrderType in [true, false]) {
      testWidgets(
        'quick-sale panel lays out at 662px with customer $showCustomer and order type $showOrderType',
        (tester) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                showAddCustomerInPOSProvider.overrideWith(
                  (ref) async => showCustomer,
                ),
                showOrderTypeInPOSProvider.overrideWith(
                  (ref) async => showOrderType,
                ),
                posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
                posBottomPanelScaleProvider.overrideWith((ref) async => 1.0),
                posButtonHeightProvider.overrideWith((ref) async => 32.0),
                posButtonFontSizeProvider.overrideWith((ref) async => 12.0),
                showSubtotalInPOSProvider.overrideWith((ref) async => true),
                showTaxButtonInPOSProvider.overrideWith((ref) async => true),
                showDiscountButtonInPOSProvider.overrideWith(
                  (ref) async => true,
                ),
                showDrawerButtonInPOSProvider.overrideWith((ref) async => true),
                showExpenseButtonInPOSProvider.overrideWith(
                  (ref) async => true,
                ),
                showSaveOnlyInPOSProvider.overrideWith((ref) async => true),
                showHoldButtonInPOSProvider.overrideWith((ref) async => true),
                heldOrdersProvider.overrideWith((ref) => Stream.value([])),
                branchCashSafesProvider.overrideWith((ref) async => []),
                branchBankSafesProvider.overrideWith((ref) async => []),
                posCashCustomerIdProvider.overrideWith((ref) async => null),
              ],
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
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(
            find.byKey(const Key('qs_adhoc_name')),
            showCustomer ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('داخلي'),
            showOrderType ? findsOneWidget : findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
