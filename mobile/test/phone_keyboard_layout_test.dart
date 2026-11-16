// DEFECT-077 follow-up: checkout must remain reachable with the soft keyboard.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/screens/sale_screen.dart';

import 'support/fakes.dart';

void main() {
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('van checkout $locale scale=$scale keyboard has no overflow', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final (controller, _) = await readyController();
        await tester.pumpWidget(PicposVanApp(controller: controller, initialLocale: Locale(locale)));
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute<void>(
          builder: (_) => const SaleScreen(customerGlobalId: 'c2')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('barcode')), '6251234567890');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final save = find.byKey(const Key('saveSale'));
        await tester.ensureVisible(save);
        expect(save.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
