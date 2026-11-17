import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final lang in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets(
        '$lang scale=$scale large total stays readable and targets meet the size floor',
        (tester) async {
          setSurface(tester, const Size(360, 640));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final desktop = FakeDesktop()
            ..catalog[0]['salePrice'] = 9876543210.125;
          await pumpSale(
            tester,
            () => SalePage(apiOverride: desktop.api()),
            locale: Locale(lang),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('product-11')));
          await tester.pumpAndSettle();
          final amount = tester.widget<Text>(
            find.byKey(const Key('quickSale.total')),
          );
          expect(amount.style!.fontSize, greaterThanOrEqualTo(24));
          expect(amount.textDirection, TextDirection.ltr);
          expect(amount.data, '9876543210.13');
          for (final button in find.byType(IconButton).evaluate()) {
            final size = tester.getSize(find.byWidget(button.widget));
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
          }
          for (final action in find.byType(PicPosQuickAction).evaluate()) {
            expect(
              tester.getSize(find.byWidget(action.widget)).height,
              greaterThanOrEqualTo(52),
            );
          }
          expect(
            tester.getSize(find.byType(PicPosPrimaryButton)).height,
            greaterThanOrEqualTo(56),
          );
          final primary = tester.widget<FilledButton>(
            find.byType(FilledButton),
          );
          expect(
            primary.style!.backgroundColor!.resolve({}),
            PicPosTokens.successStrong,
          );
          for (final textElement in find.byType(Text).evaluate()) {
            final text = textElement.widget as Text;
            final fontSize =
                text.style?.fontSize ??
                DefaultTextStyle.of(textElement).style.fontSize!;
            expect(fontSize, greaterThanOrEqualTo(12), reason: text.data);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
