// DEFECT-078: the scanner's manual barcode field must keep the IME open while
// the page beneath (the sale page) relayouts for the keyboard.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'product_scanner_test.dart' show FakeScanFeed;
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final scale in [0.85, 1.0, 1.3]) {
    for (final locale in [const Locale('ar'), const Locale('en')]) {
      for (final withCart in [false, true]) {
        testWidgets('DEFECT-078 scanner manual field survives IME $scale '
            '${locale.languageCode} cart=$withCart', (tester) async {
          setSurface(tester, const Size(360, 800));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final desktop = FakeDesktop();
          await pumpSale(
              tester,
              () => SalePage(
                  apiOverride: desktop.api(), scanFeedFactory: FakeScanFeed.new),
              locale: locale);
          await tester.pumpAndSettle();
          if (withCart) {
            await tester.enterText(find.byType(TextField).first, '111');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byKey(const Key('sale.scanCamera')));
          await tester.pumpAndSettle();
          final field = find.byKey(const Key('scan.manual'));
          await tester.tap(field);
          await tester.pumpAndSettle();
          await tester.enterText(field, '6251234567890');
          await tester.pump();
          final element = tester.element(field);
          final state = tester.state<EditableTextState>(
              find.descendant(of: field, matching: find.byType(EditableText)));
          for (final inset in [60.0, 150.0, 260.0, 330.0, 260.0]) {
            tester.view.viewInsets = FakeViewPadding(bottom: inset);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull, reason: 'inset=$inset');
            expect(tester.element(field), same(element), reason: 'inset=$inset');
            expect(state.widget.focusNode.hasFocus, isTrue, reason: 'inset=$inset');
            expect(tester.testTextInput.hasAnyClients, isTrue, reason: 'inset=$inset');
            expect(state.widget.controller.text, '6251234567890');
          }
        });
      }
    }
  }
}
