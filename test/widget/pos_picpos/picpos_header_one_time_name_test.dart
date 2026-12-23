// POS-1 (1): خانة «اسم العميل» ظاهرة في ترويسة السلّة للبيع النقدي، وتحفظ
// الاسم في السلّة، ولا تظهر لعميل مسجَّل.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_last_invoice_provider.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_invoice_header.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';

void main() {
  const field = Key('picpos_one_time_customer_field');
  var refocused = 0;

  Future<ProviderContainer> pump(WidgetTester tester) async {
    refocused = 0;
    final container = ProviderContainer(overrides: [
      showLastInvoiceButtonProvider.overrideWith((ref) async => true),
      showAddCustomerInPOSProvider.overrideWith((ref) async => true),
      showAdhocCustomerInPOSProvider.overrideWith((ref) async => true),
      posCashCustomerIdProvider.overrideWith((ref) async => 1),
      picposLastInvoiceProvider.overrideWith((ref) => Stream.value(null)),
      allCustomersProvider.overrideWith((ref) => Stream.value(const [])),
      allWarehousesProvider.overrideWith((ref) => Stream.value(const [])),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: PicPosInvoiceHeader(
            onPickCustomer: () {},
            onShowLastInvoice: () {},
            onOneTimeNameEdited: () => refocused++,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('tapping the field saves the typed name on the cart',
      (tester) async {
    final container = await pump(tester);
    expect(find.text('اسم العميل'), findsOneWidget);
    expect(find.text('اضغط للكتابة'), findsOneWidget);

    await tester.tap(find.byKey(field));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('picpos_pos_one_time_name')), '  سليمان  ');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(container.read(cartControllerProvider).adhocCustomerName, 'سليمان');
    expect(find.text('سليمان'), findsOneWidget);
    expect(refocused, 1);
  });

  testWidgets('a registered customer shows the balance slot instead',
      (tester) async {
    final container = await pump(tester);
    container
        .read(cartControllerProvider.notifier)
        .setCustomer(5, 'شركة النيل');
    await tester.pumpAndSettle();

    expect(find.byKey(field), findsNothing);
    expect(find.text('رصيد العميل'), findsOneWidget);
  });
}
