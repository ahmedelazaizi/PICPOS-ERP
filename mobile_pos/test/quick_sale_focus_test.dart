import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  testWidgets(
    'DEFECT-078 focused search preserves composition and input connection across IME and view changes',
    (tester) async {
      setSurface(tester, const Size(360, 640));
      await pumpSale(tester, () => SalePage(apiOverride: FakeDesktop().api()));
      await tester.pumpAndSettle();
      final finder = find.byType(TextField).first;
      await tester.showKeyboard(finder);
      const editing = TextEditingValue(
        text: 'Milk',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4),
      );
      tester.testTextInput.updateEditingValue(editing);
      await tester.pump(const Duration(milliseconds: 350));
      final element = tester.element(finder);
      for (final inset in [260.0, 330.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pumpAndSettle();
        for (final tab in ['Invoice (0)', 'Items']) {
          await tester.ensureVisible(find.text(tab));
          await tester.tap(find.text(tab));
          await tester.pumpAndSettle();
          final field = tester.widget<TextField>(finder);
          expect(tester.element(finder), same(element));
          expect(field.controller!.value, editing);
          expect(field.focusNode!.hasFocus, isTrue);
          expect(tester.testTextInput.hasAnyClients, isTrue);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
