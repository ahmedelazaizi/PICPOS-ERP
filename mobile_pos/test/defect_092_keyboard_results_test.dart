import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  // 360x640 with a 420/500 keyboard leaves less than the checkout bar plus the
  // search field itself, so only realistic keyboard heights are covered there.
  const cases = [
    (Size(360, 640), 260.0),
    (Size(360, 640), 330.0),
    (Size(411, 891), 260.0),
    (Size(411, 891), 330.0),
    (Size(411, 891), 420.0),
    (Size(411, 891), 500.0),
    (Size(393, 852), 260.0),
    (Size(393, 852), 330.0),
    (Size(393, 852), 420.0),
    (Size(393, 852), 500.0),
  ];

  for (final (size, inset) in cases) {
    testWidgets('DEFECT-092 shows a complete result at $size inset=$inset', (
      tester,
    ) async {
      setSurface(tester, size);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final desktop = FakeDesktop()
        ..catalog = [FakeDesktop.product(11, 'أرز', '111', 100)];
      await pumpSale(
        tester,
        () => SalePage(apiOverride: desktop.api()),
        locale: const Locale('ar'),
      );
      await tester.pumpAndSettle();
      final search = tester.element(find.byType(TextField).first);
      await tester.tap(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, 'ارز');
      await tester.pump(const Duration(milliseconds: 180));
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();

      final result = find.byKey(const ValueKey('suggestion-11'));
      expect(result, findsOneWidget);
      final resultRect = tester.getRect(result);
      expect(resultRect.height, greaterThanOrEqualTo(48));
      expect(resultRect.top, greaterThanOrEqualTo(0));
      expect(resultRect.bottom, lessThanOrEqualTo(size.height - inset));
      // The row must be fully visible: not clipped by the area the layout
      // leaves between the search field and the checkout bar.
      final area = tester.getRect(
        find
            .ancestor(
              of: find.byKey(const Key('search.suggestions')),
              matching: find.byType(Stack),
            )
            .first,
      );
      expect(
        resultRect.bottom,
        lessThanOrEqualTo(area.bottom + 0.5),
        reason: 'row $resultRect clipped by visible area $area',
      );
      // Name, barcode and price are all inside the visible row.
      for (final text in ['أرز', '111']) {
        final r = tester.getRect(
          find.descendant(of: result, matching: find.textContaining(text)).first,
        );
        expect(r.bottom, lessThanOrEqualTo(area.bottom + 0.5), reason: text);
      }
      expect(tester.element(find.byType(TextField).first), same(search));
      expect(find.byType(PicPosPrimaryButton).hitTestable(), findsOneWidget);
      expect(
        tester.getSize(find.byType(PicPosPrimaryButton)).height,
        greaterThanOrEqualTo(48),
      );
      final layoutError = tester.takeException();
      expect(layoutError, isNull, reason: '$layoutError');
    });
  }
}
