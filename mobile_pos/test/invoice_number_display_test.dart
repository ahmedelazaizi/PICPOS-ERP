import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/invoice_number_text.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _number = 'الف-T1-POS-1';

ReceiptViewData _data() => const ReceiptViewData(
  invoiceNumber: _number,
  lines: [],
  subtotal: '1.00',
  discount: '0.00',
  tax: '0.00',
  total: '1.00',
  paid: '1.00',
  change: '0.00',
  paymentMethod: 'cash',
);

void main() {
  setUpAll(loadTestFonts);

  testWidgets('defect 362 (display): the number is laid out left-to-right under RTL', (tester) async {
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('ar')),
      title: (_) => 'Test',
      home: SaleReceiptPage(data: _data()),
    ));
    await tester.pumpAndSettle();
    final shown = find.byKey(const Key('receipt.number'));
    expect(shown, findsOneWidget);
    // The page itself is RTL...
    expect(Directionality.of(tester.element(find.byType(Scaffold))), TextDirection.rtl);
    // ...and the number's text sits under an LTR directionality, string untouched.
    final text = find.descendant(of: shown, matching: find.byType(Text));
    expect(tester.widget<Text>(text).data, _number);
    expect(Directionality.of(tester.element(text)), TextDirection.ltr);
    // The title isolates the number from the Arabic sentence around it.
    final title = tester.widget<AppBar>(find.byType(AppBar)).title! as Text;
    expect(title.data, contains('\u2066$_number\u2069'));
  });

  testWidgets('copying the invoice number puts the ORIGINAL number on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('ar')),
      title: (_) => 'Test',
      home: SaleReceiptPage(data: _data()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receipt.copy')));
    await tester.pumpAndSettle();
    expect(copied, _number);
    expect(copied, isNot(contains('\u200E')));
    expect(copied, isNot(contains('\u2066')));
    expect(copied, isNot(contains('\u2069')));
  });

  test('isolateInvoiceNumber is display-only and leaves empty alone', () {
    expect(isolateInvoiceNumber(_number), '\u2066$_number\u2069');
    expect(isolateInvoiceNumber(''), '');
    expect(isolateInvoiceNumber('INV-77'), 'INV-77');
  });
}
