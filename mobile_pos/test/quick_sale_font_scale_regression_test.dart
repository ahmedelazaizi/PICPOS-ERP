import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  for (final size in [const Size(360, 640), kPhone]) {
    for (final inset in [0.0, 260.0, 330.0]) {
      testWidgets('DEFECT-087 Arabic checkout label fits at $size inset=$inset', (
        tester,
      ) async {
        setSurface(tester, size);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await pumpSale(
          tester,
          () => SalePage(apiOverride: FakeDesktop().api()),
          locale: const Locale('ar'),
        );
        await tester.pumpAndSettle();

        final checkout = find.byType(PicPosPrimaryButton);
        final buttonText = find.descendant(
          of: checkout,
          matching: find.text(size.width <= 380 ? 'معاينة' : 'معاينة السعر'),
        );
        expect(buttonText, findsOneWidget);
        final textRect = tester.getRect(buttonText);
        final paragraph = tester.renderObject<RenderParagraph>(buttonText);
        expect(
          paragraph.textSize.height,
          lessThanOrEqualTo(paragraph.size.height),
        );
        final buttonRect = tester.getRect(checkout);
        expect(textRect.left, greaterThanOrEqualTo(buttonRect.left));
        expect(textRect.right, lessThanOrEqualTo(buttonRect.right));
        expect(textRect.top, greaterThanOrEqualTo(buttonRect.top));
        expect(textRect.bottom, lessThanOrEqualTo(buttonRect.bottom));
        expect(tester.takeException(), isNull);

        if (inset == 0) {
          final firstRow = tester.getRect(
            find.byKey(const ValueKey('product-11')),
          );
          final secondRow = tester.getRect(
            find.byKey(const ValueKey('product-13')),
          );
          expect(firstRow.top, greaterThanOrEqualTo(0));
          expect(firstRow.bottom, lessThanOrEqualTo(secondRow.top));
          expect(firstRow.height, greaterThan(0));
          expect(
            find.byKey(const ValueKey('product-11')).hitTestable(),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('product-13')).hitTestable(),
            findsOneWidget,
          );
          expect(secondRow.bottom, lessThanOrEqualTo(buttonRect.top));
          expect(secondRow.height, greaterThanOrEqualTo(firstRow.height));
        }
      });
    }
  }
}
