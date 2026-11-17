import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  // Phone round 10: returning from Shift left the checkout warning stale.
  for (final initiallyOpen in [false, true]) {
    testWidgets('returning to sale refreshes a shift changed from '
        '${initiallyOpen ? 'open to closed' : 'closed to open'}', (
      tester,
    ) async {
      setSurface(tester, kTablet);
      final desktop = FakeDesktop()..hasOpenShift = initiallyOpen;
      final api = desktop.api();
      var visible = true;
      late StateSetter updateVisibility;
      await pumpSale(
        tester,
        () => StatefulBuilder(
          builder: (context, setState) {
            updateVisibility = setState;
            return SalePage(apiOverride: api, isVisible: visible);
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tea'));
      await tester.pumpAndSettle();
      final warning = find.text(
        'A confirmed open shift is required before checkout. Open the Shift tab.',
      );
      expect(warning, initiallyOpen ? findsNothing : findsOneWidget);

      updateVisibility(() => visible = false);
      await tester.pump();
      desktop.hasOpenShift = !initiallyOpen;
      updateVisibility(() => visible = true);
      await tester.pumpAndSettle();

      expect(warning, initiallyOpen ? findsOneWidget : findsNothing);
      expect(find.text('Tea'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
