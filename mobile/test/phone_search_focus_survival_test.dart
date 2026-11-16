// DEFECT-078: the van sale search field must survive the soft keyboard opening.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/screens/sale_screen.dart';

import 'support/fakes.dart';

const _arabic = 'حليب أبيض ١٢٣';

void main() {
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      for (final withCart in [false, true]) {
       for (final height in [640.0, 850.0]) {
        testWidgets('DEFECT-078 van search survives IME $locale $scale cart=$withCart h=$height',
            (tester) async {
          tester.view.physicalSize = Size(360, height);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final (controller, _) = await readyController();
          await tester.pumpWidget(
              PicposVanApp(controller: controller, initialLocale: Locale(locale)));
          await tester.pumpAndSettle();
          tester.state<NavigatorState>(find.byType(Navigator)).push(
              MaterialPageRoute<void>(
                  builder: (_) => const SaleScreen(customerGlobalId: 'c2')));
          await tester.pumpAndSettle();
          final field = find.byKey(const Key('barcode'));
          if (withCart) {
            await tester.enterText(field, '6251234567890');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
          }
          await tester.tap(field);
          await tester.pumpAndSettle();
          await tester.enterText(field, _arabic);
          await tester.pump();
          final element = tester.element(field);
          final state = tester.state<EditableTextState>(
              find.descendant(of: field, matching: find.byType(EditableText)));
          final focus = state.widget.focusNode;
          expect(focus.hasFocus, isTrue);
          for (final inset in [60.0, 120.0, 200.0, 260.0, 330.0, 260.0, 0.0]) {
            tester.view.viewInsets = FakeViewPadding(bottom: inset);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull, reason: 'inset=$inset');
            expect(tester.element(field), same(element),
                reason: 'TextField element recreated at inset=$inset');
            expect(
                tester.state<EditableTextState>(
                    find.descendant(of: field, matching: find.byType(EditableText))),
                same(state));
            expect(focus.hasFocus, isTrue, reason: 'focus lost at inset=$inset');
            expect(tester.testTextInput.hasAnyClients, isTrue,
                reason: 'IME connection closed at inset=$inset');
            expect(state.widget.controller.text, _arabic);
          }
          await tester.enterText(field, '$_arabic س');
          await tester.pump();
          expect(state.widget.controller.text, '$_arabic س');
        });
      }
      }
      }
    }
}
