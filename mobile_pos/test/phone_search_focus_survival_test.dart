// DEFECT-078: the sale search field must survive the soft keyboard opening.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

const _arabic = 'حليب أبيض ١٢٣';

void main() {
  setUpAll(loadTestFonts);

  for (final scale in [0.85, 1.0, 1.3]) {
    for (final locale in [const Locale('ar'), const Locale('en')]) {
      for (final withCart in [false, true]) {
        testWidgets(
            'DEFECT-078 search keeps element/focus/text across IME '
            '$scale ${locale.languageCode} cart=$withCart', (tester) async {
          final desktop = FakeDesktop();
          setSurface(tester, const Size(360, 640));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpSale(tester, () => SalePage(apiOverride: desktop.api()),
              locale: locale);
          await tester.pumpAndSettle();
          if (withCart) {
            await tester.enterText(find.byType(TextField).first, '111');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
          }
          final field = find.byType(TextField).first;
          await tester.tap(field);
          await tester.pumpAndSettle();
          await tester.enterText(field, _arabic);
          await tester.pump();

          final element = tester.element(field);
          final state = tester.state<EditableTextState>(find.byType(EditableText).first);
          final focus = state.widget.focusNode;
          expect(focus.hasFocus, isTrue);

          for (final inset in [60.0, 120.0, 200.0, 260.0, 330.0, 260.0, 0.0]) {
            tester.view.viewInsets = FakeViewPadding(bottom: inset);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull, reason: 'inset=$inset');
            expect(tester.element(find.byType(TextField).first), same(element),
                reason: 'TextField element recreated at inset=$inset');
            expect(tester.state<EditableTextState>(find.byType(EditableText).first),
                same(state));
            expect(focus.hasFocus, isTrue, reason: 'focus lost at inset=$inset');
            expect(tester.testTextInput.hasAnyClients, isTrue,
                reason: 'IME connection closed at inset=$inset');
            expect(state.widget.controller.text, _arabic);
          }
          // Typing continues after the inset change.
          await tester.enterText(field, '$_arabic س');
          await tester.pump();
          expect(state.widget.controller.text, '$_arabic س');
        });
      }
    }
  }
}
