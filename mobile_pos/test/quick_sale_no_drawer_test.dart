import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/printing/pos_printing.dart';
import 'package:picpos_pos/printing/print_destination.dart';
import 'package:picpos_pos/screens/quick_sale/sale_quick_actions.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final lang in ['ar', 'en']) {
    testWidgets(
      '$lang has no drawer action, including cash payment and receipt printing',
      (tester) async {
        final desktop = FakeDesktop();
        final printing = PosPrinting(posApi: () => desktop.api());
        await printing.setDestination(const PrintDestination.desktop());
        setSurface(tester, kPhone);
        await pumpSale(
          tester,
          () => SalePage(apiOverride: desktop.api(), printing: printing),
          locale: Locale(lang),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('درج'), findsNothing);
        expect(
          find.textContaining(RegExp('drawer', caseSensitive: false)),
          findsNothing,
        );
        expect(find.byIcon(Icons.point_of_sale), findsNothing);
        expect(find.byIcon(Icons.point_of_sale_outlined), findsNothing);
        final actions = tester
            .widget<SaleQuickActions>(find.byType(SaleQuickActions))
            .actions;
        expect(actions.map((action) => action.id), isNot(contains('drawer')));
        await tester.tap(find.byKey(const ValueKey('product-11')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(lang == 'ar' ? 'معاينة السعر' : 'Preview price'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(lang == 'ar' ? 'الدفع' : 'Pay'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(lang == 'ar' ? 'تأكيد الدفع' : 'Confirm payment'),
        );
        await tester.pumpAndSettle();
        expect(desktop.keys, hasLength(1));
        expect(
          desktop.printCalls,
          isEmpty,
          reason: 'cash payment does not print or kick automatically',
        );
        await tester.tap(find.byKey(const Key('receipt.print')));
        await tester.pumpAndSettle();
        expect(desktop.printCalls, hasLength(1));
        expect(
          desktop.printCalls.single.keys.any(
            (key) => key.toLowerCase().contains('drawer'),
          ),
          isFalse,
        );
        expect(
          desktop.requests.any(
            (request) => request.path.toLowerCase().contains('drawer'),
          ),
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
