import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

Future<FakeDesktop> openSale(
  WidgetTester tester, {
  Map<String, Object?> policy = const {},
}) async {
  final desktop = FakeDesktop()..policyExtra = {...policy};
  setSurface(tester, kPhone);
  await pumpSale(tester, () => SalePage(apiOverride: desktop.api()));
  await tester.pumpAndSettle();
  return desktop;
}

/// Tea (100) → preview → Pay → the cash payment dialog.
Future<void> reachPaymentDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('product-11')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Preview price'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pay'));
  await tester.pumpAndSettle();
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  setUpAll(loadTestFonts);

  group('cash received / change calculator', () {
    testWidgets('shows the change in a large font with >=48px targets', (tester) async {
      await openSale(tester);
      await reachPaymentDialog(tester);

      expect(find.byKey(const Key('tender.field')), findsOneWidget);
      expect(textOf(tester, 'tender.due'), '100.00');
      expect(textOf(tester, 'tender.change'), '—', reason: 'nothing typed yet');

      await tester.enterText(find.byKey(const Key('tender.field')), '150');
      await tester.pump();
      expect(textOf(tester, 'tender.change'), '50.00');
      final style = tester.widget<Text>(find.byKey(const Key('tender.change'))).style;
      expect(style?.fontSize, greaterThanOrEqualTo(24));
      final buttons = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(OutlinedButton));
      expect(buttons, findsWidgets);
      for (final button in buttons.evaluate()) {
        expect(tester.getSize(find.byWidget(button.widget)).height, greaterThanOrEqualTo(48));
      }
      expect(tester.getSize(find.byKey(const Key('tender.field'))).height,
          greaterThanOrEqualTo(48));
    });

    testWidgets('the exact button fills the due and leaves no change', (tester) async {
      await openSale(tester);
      await reachPaymentDialog(tester);
      await tester.tap(find.byKey(const Key('tender.exact')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('tender.field'))).controller!.text, '100.00');
      expect(textOf(tester, 'tender.change'), '0.00');
    });

    testWidgets('JOD uses three decimal places', (tester) async {
      await openSale(tester, policy: {'decimals': 3});
      await reachPaymentDialog(tester);
      expect(textOf(tester, 'tender.due'), '100.000');
      await tester.enterText(find.byKey(const Key('tender.field')), '120.5');
      await tester.pump();
      expect(textOf(tester, 'tender.change'), '20.500');
    });

    testWidgets('below the due: shortage shown and the sale is not sent', (tester) async {
      final desktop = await openSale(tester);
      await reachPaymentDialog(tester);
      await tester.enterText(find.byKey(const Key('tender.field')), '90');
      await tester.pump();
      expect(textOf(tester, 'tender.short'), '10.00');
      expect(find.byKey(const Key('tender.change')), findsNothing);
      await tester.tap(find.text('Confirm payment'));
      await tester.pumpAndSettle();
      expect(find.text('The received amount is less than the amount due.'), findsOneWidget);
      expect(desktop.saleBodies, isEmpty);
    });

    testWidgets('sends tendered only, never change or a notes tag; receipt shows the server values', (tester) async {
      final desktop = await openSale(tester);
      await reachPaymentDialog(tester);
      await tester.enterText(find.byKey(const Key('tender.field')), '150');
      await tester.pump();
      await tester.tap(find.text('Confirm payment'));
      await tester.pumpAndSettle();

      final body = desktop.saleBodies.single;
      expect(body['tendered'], 150);
      expect(body['paid'], 100, reason: 'paid stays the amount due');
      expect(body.containsKey('change'), isFalse);
      expect('${body['notes'] ?? ''}', isNot(contains('picpos_cash_tender')));
      expect(find.byKey(const Key('receipt.tendered')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('receipt.tendered')), matching: find.text('150.00')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('receipt.change')), matching: find.text('50.00')),
          findsOneWidget);
    });

    testWidgets('no tender typed: legacy payload and no tendered row', (tester) async {
      final desktop = await openSale(tester);
      await reachPaymentDialog(tester);
      await tester.tap(find.text('Confirm payment'));
      await tester.pumpAndSettle();
      expect(desktop.saleBodies.single.containsKey('tendered'), isFalse);
      expect(find.byKey(const Key('receipt.tendered')), findsNothing);
    });
  });

  group('line price action follows the server policy', () {
    Future<void> openInvoice(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('product-11')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invoice (1)'));
      await tester.pumpAndSettle();
    }

    testWidgets('visible with canEditPrice, hidden without, and discount is never offered', (tester) async {
      await openSale(tester, policy: {'canEditPrice': true, 'canDiscount': true, 'discountCapPercent': 10});
      await openInvoice(tester);
      expect(find.byKey(const Key('line.price')), findsOneWidget);
      expect(tester.getSize(find.byKey(const Key('line.price'))).height, greaterThanOrEqualTo(48));
      // Server gap: M1 create refuses line discounts (see j16 PG test), so no action.
      expect(find.byKey(const Key('line.discount')), findsNothing);
    });

    testWidgets('hidden when the policy denies or omits it', (tester) async {
      await openSale(tester, policy: {'canEditPrice': false, 'canDiscount': false});
      await openInvoice(tester);
      expect(find.byKey(const Key('cart-11')), findsOneWidget);
      expect(find.byKey(const Key('line.price')), findsNothing);
      expect(find.byKey(const Key('line.discount')), findsNothing);
    });

    testWidgets('an edited price reaches the server preview; an invalid one is refused locally', (tester) async {
      final desktop = await openSale(tester, policy: {'canEditPrice': true});
      await openInvoice(tester);
      await tester.tap(find.byKey(const Key('line.price')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('line.price.field')), '0');
      await tester.tap(find.byKey(const Key('line.price.ok')));
      await tester.pump();
      expect(find.text('Enter a price greater than zero.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('line.price.field')), '90');
      await tester.tap(find.byKey(const Key('line.price.ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview price'));
      await tester.pumpAndSettle();
      final preview = desktop.requests.lastWhere(
          (r) => r.body is Map && (r.body as Map)['dryRun'] == true);
      final item = ((preview.body as Map)['items'] as List).single as Map;
      expect(item['unitPrice'], 90);
      expect((preview.body as Map)['total'], 0, reason: 'totals are the server\'s, not repriced locally');
    });
  });
}
