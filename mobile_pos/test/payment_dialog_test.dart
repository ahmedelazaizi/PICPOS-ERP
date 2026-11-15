import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/pos_payment_dialog.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('payment and searchable bank picker fit $locale at $scale', (tester) async {
        setSurface(tester, kPhone);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final bootstrap = M1PosBootstrap.fromJson({
          'paymentMethods': ['cash', 'card', 'click', 'transfer', 'mixed', 'credit'],
          'safes': [
            {'id': 1, 'name': 'Cash', 'safeType': 'cash'},
            {'id': 2, 'name': 'حِساب أمانة ١٢', 'code': 'BN12', 'safeType': 'bank'},
            {'id': 3, 'name': 'Other bank', 'safeType': 'bank'},
          ],
        });
        await tester.pumpWidget(PicPosMaterialApp(
          settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test',
          home: MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(scale), size: kPhone),
            child: Scaffold(body: PosPaymentDialog(bootstrap: bootstrap, total: 10, online: true)))));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Click').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(SearchablePicker<Map<String, Object?>>));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'حساب امانه 12');
        await tester.pumpAndSettle();
        expect(find.text('حِساب أمانة ١٢'), findsOneWidget);
        expect(find.text('Other bank'), findsNothing);
        await tester.tap(find.text('حِساب أمانة ١٢'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
