import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  testWidgets(
    'returns delegates to shell; last receipt appears only after a successful sale',
    (tester) async {
      final desktop = FakeDesktop();
      var returnsOpened = 0;
      setSurface(tester, kPhone);
      await pumpSale(
        tester,
        () => SalePage(
          apiOverride: desktop.api(),
          onOpenReturns: () => returnsOpened++,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sale.lastReceipt')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('sale.returns')));
      await tester.tap(find.byKey(const Key('sale.returns')));
      await tester.pumpAndSettle();
      expect(returnsOpened, 1);
      await tester.tap(find.byKey(const ValueKey('product-11')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview price'));
      await tester.pumpAndSettle();
      await payCash(tester);
      expect(find.byType(SaleReceiptPage), findsOneWidget);
      await tester.tap(find.byKey(const Key('receipt.newSale')));
      await tester.pumpAndSettle();
      final lastReceipt = find.byKey(const Key('sale.lastReceipt'));
      expect(lastReceipt, findsOneWidget);
      await tester.ensureVisible(lastReceipt);
      await tester.tap(lastReceipt);
      await tester.pumpAndSettle();
      expect(find.text('Receipt INV-77'), findsOneWidget);
      expect(
        desktop.keys,
        hasLength(1),
        reason: 'reopening is display-only, not another sale',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
