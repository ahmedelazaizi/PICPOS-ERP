import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('mixed payment references wrap on receipt $locale $scale', (tester) async {
        setSurface(tester, kPhone);
        const methods = 'Cash: 3.00 | Click: 7.00 #CLICK-12345678901234567890';
        await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: Locale(locale)),
          title: (_) => 'Test', home: MediaQuery(data: MediaQueryData(size: kPhone, textScaler: TextScaler.linear(scale)),
            child: const SaleReceiptPage(data: ReceiptViewData(invoiceNumber: 'B1-T7-POS-1',
              lines: [ReceiptLine(name: 'حليب', quantity: '1', unitPrice: '10.00', total: '10.00')],
              subtotal: '10.00', discount: '0.00', tax: '0.00', total: '10.00', paid: '10.00',
              change: '0.00', paymentMethod: methods)))));
        await tester.pumpAndSettle();
        expect(find.text(methods), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
