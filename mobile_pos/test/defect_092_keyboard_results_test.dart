import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  const cases = [
    (Size(360, 640), 260.0),
    (Size(411, 891), 330.0),
    (Size(393, 852), 420.0),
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
