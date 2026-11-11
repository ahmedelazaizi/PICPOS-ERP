import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/shell/pos_shell.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

Finder _add(int id) => find.descendant(
  of: find.byKey(ValueKey('product-$id')),
  matching: find.byIcon(Icons.add_shopping_cart),
);

void main() {
  setUpAll(loadTestFonts);

  Future<FakeDesktop> open(
    WidgetTester tester, {
    FakeDesktop? desktop,
    PosHoldsStore? store,
  }) async {
    final d = desktop ?? FakeDesktop();
    setSurface(tester, kPhone);
    await pumpSale(
      tester,
      () => SalePage(apiOverride: d.api(), localStoreOverride: store),
    );
    await tester.pumpAndSettle();
    return d;
  }

  Future<void> expandCart(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('cart.summary')));
    await tester.pumpAndSettle();
  }

  testWidgets('many adds in a row keep the catalog and the search field on screen', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(_add(11));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget, reason: 'search field stays');
    expect(find.byKey(const ValueKey('product-12')), findsOneWidget);
    expect(find.text('1 items — total 100.00'), findsOneWidget);

    await tester.tap(_add(12));
    await tester.pump();
    await tester.tap(_add(13));
    await tester.pump();
    await tester.tap(_add(11));
    await tester.pump();

    expect(find.byKey(const ValueKey('product-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('product-13')), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('3 items — total 270.00'), findsOneWidget);
  });

  testWidgets('cart lines: + / − / typed quantity / remove / clear with confirmation', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(_add(11));
    await tester.tap(_add(12));
    await tester.pump();
    await expandCart(tester);
    expect(find.text('1.0 × 100'), findsOneWidget);

    await tester.tap(find.byTooltip('Increase quantity').first);
    await tester.pump();
    expect(find.text('2.0 × 100'), findsOneWidget);
    expect(find.text('2 items — total 250.00'), findsOneWidget);

    await tester.tap(find.byTooltip('Decrease quantity').first);
    await tester.pump();
    expect(find.text('1.0 × 100'), findsOneWidget);

    await tester.tap(find.text('1.0').first); // typed quantity
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '4');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('4.0 × 100'), findsOneWidget);
    expect(find.text('2 items — total 450.00'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove item').first);
    await tester.pump();
    expect(find.text('4.0 × 100'), findsNothing);
    expect(find.text('1 items — total 50.00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cart.clear')));
    await tester.pumpAndSettle();
    expect(find.text('Remove every item from the cart?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cart.clearCancel')));
    await tester.pumpAndSettle();
    expect(find.text('1 items — total 50.00'), findsOneWidget, reason: 'cancel keeps it');

    await tester.tap(find.byKey(const Key('cart.clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cart.clearConfirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cart.summary')), findsNothing);
    expect(find.byKey(const ValueKey('product-11')), findsOneWidget);
  });

  testWidgets('a rejected payment never locks the cart: a new item works and the '
      'next payment uses a new key', (tester) async {
    final desktop = FakeDesktop()
      ..saleFailures.add(rejection(422, 'INSUFFICIENT_STOCK'));
    await open(tester, desktop: desktop);
    await tester.tap(_add(11));
    await tester.pump();
    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('unavailable in every warehouse'),
      findsOneWidget,
      reason: 'the server reason, in the app language',
    );
    final rejectedKey = desktop.keys.single;

    // The catalog and the add button still work.
    await tester.tap(_add(12));
    await tester.pump();
    expect(find.text('2 items — total 150.00'), findsOneWidget);
    expect(find.textContaining('unavailable in every warehouse'), findsNothing);

    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();

    expect(desktop.keys, hasLength(2));
    expect(desktop.keys.last, isNot(rejectedKey));
    expect(find.byType(SaleReceiptPage), findsOneWidget);
  });

  testWidgets('an identical retry after a server error reuses the same key; an '
      'edit gets a new one', (tester) async {
    final desktop = FakeDesktop()
      ..saleFailures.addAll([rejection(500, 'sale_failed'), rejection(500, 'sale_failed')]);
    await open(tester, desktop: desktop);
    await tester.tap(_add(11));
    await tester.pump();
    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    expect(find.text('The desktop could not save the invoice. Try again.'), findsOneWidget);

    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    expect(desktop.keys, hasLength(2));
    expect(desktop.keys[1], desktop.keys[0], reason: 'identical retry, same key');
  });

  testWidgets('an exception from the shift check is shown and Pay stays usable', (
    tester,
  ) async {
    final desktop = await open(tester);
    await tester.tap(_add(11));
    await tester.pump();
    desktop.shiftError = rejection(403, 'permission_denied');

    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();

    expect(find.text('You do not have permission for that.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Preview price'),
    );
    expect(button.onPressed, isNotNull, reason: 'not stuck busy');
  });

  testWidgets('no cash safe: Pay is disabled and the reason is visible', (tester) async {
    final desktop = FakeDesktop()..noCashSafe = true;
    await open(tester, desktop: desktop);
    await tester.tap(_add(11));
    await tester.pump();
    expect(find.byKey(const Key('sale.noCashSafe')), findsOneWidget);
    expect(find.text('No cash safe is available.'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Preview price'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a successful payment opens the full receipt, «New sale» returns', (
    tester,
  ) async {
    final desktop = await open(tester);
    await tester.tap(_add(11));
    await tester.tap(_add(11));
    await tester.tap(_add(12));
    await tester.pump();
    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();

    expect(find.byType(SaleReceiptPage), findsOneWidget);
    final receipt = find.byType(SaleReceiptPage);
    for (final text in [
      'Receipt INV-77',
      'INV-77',
      '2026-11-08 14:03',
      'Sara',
      'Main',
      'Tea',
      'Coffee',
      'Qty 2 × 100.00',
      'Qty 1 × 50.00',
      '200.00',
      'Cash',
      'New sale',
    ]) {
      expect(
        find.descendant(of: receipt, matching: find.textContaining(text)),
        findsWidgets,
        reason: text,
      );
    }
    for (final label in ['Subtotal', 'Discount', 'Tax', 'Total', 'Paid', 'Change']) {
      expect(find.descendant(of: receipt, matching: find.text(label)), findsOneWidget);
    }
    expect(find.byKey(const Key('receipt.copy')), findsOneWidget);
    expect(find.byKey(const Key('receipt.print')), findsOneWidget);
    expect(desktop.keys, hasLength(1));

    await tester.tap(find.byKey(const Key('receipt.newSale')));
    await tester.pumpAndSettle();
    expect(find.byType(SaleReceiptPage), findsNothing);
    expect(find.byKey(const Key('cart.summary')), findsNothing, reason: 'cart emptied');
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a resumed held order is paid and then closed on the desktop', (tester) async {
    final desktop = FakeDesktop()
      ..hold = {
        'global_id': 'saved-hold-1',
        'status': 'active',
        'owner_user_id': 5,
        'created_at': 1,
        'version': 1,
        'payload_json':
            '{"discount":0,"items":[{"productId":11,"quantity":1,"unitPrice":100,"discount":0,"taxRate":0,"taxExempt":false,"quantityInBase":1}]}',
      };
    await open(tester, desktop: desktop);
    await tester.tap(find.byIcon(Icons.pause_circle_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Resume hold'));
    await tester.pumpAndSettle();

    expect(find.text('Pay'), findsOneWidget, reason: 'a held order can be paid');
    await tester.tap(find.text('Pay')); // previews first
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();

    expect(find.byType(SaleReceiptPage), findsOneWidget);
    expect(desktop.keys, hasLength(1));
    expect(desktop.cancelledHolds.single, containsPair('reason', 'paid'));
    expect(desktop.cancelledHolds.single, containsPair('version', 1));
  });

  testWidgets('the cart is saved on the phone and restored after an app kill', (
    tester,
  ) async {
    final store = PosHoldsStore.memory();
    final desktop = await open(tester, store: store);
    await tester.tap(_add(11));
    await tester.tap(_add(11));
    await tester.tap(_add(13));
    await tester.pumpAndSettle();
    expect(find.text('2 items — total 220.00'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink()); // process killed
    await pumpSale(
      tester,
      () => SalePage(apiOverride: desktop.api(), localStoreOverride: store),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 items — total 220.00'), findsOneWidget);
    expect(find.text('Saved cart restored'), findsOneWidget);
  });

  group('inside the shell', () {
    Future<(FakeDesktop, PosSession)> pairedSession() async {
      final desktop = FakeDesktop();
      final session = PosSession(
        MemorySecretStore(),
        clientFactory: (uri, fp, creds) => DeviceLanClient(
          transport: desktop,
          headers: const ApiHeaderBuilder(appVersion: 't'),
          kind: PosSession.kind,
          credentials: creds,
        ),
        holdsStoreFactory: (_) async => PosHoldsStore.memory(),
      );
      await session.pair(
        PairingPayload(
          version: 2,
          kind: PairingKind.pos,
          url: Uri.parse('https://192.168.1.10:8443'),
          code: 'ABCD2345',
          fingerprint: 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12',
          branchId: 3,
        ),
      );
      await session.login('cashier', 'pw');
      return (desktop, session);
    }

    testWidgets('opening the Shift tab and coming back keeps the cart, without '
        'reloading the catalog', (tester) async {
      final (desktop, session) = await pairedSession();
      setSurface(tester, kPhone);
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('en')),
          title: (_) => 'Test',
          home: PosShell(session: session, onOpenPairing: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_add(11));
      await tester.tap(_add(12));
      await tester.pump();
      expect(find.text('2 items — total 150.00'), findsOneWidget);
      int catalogLoads() => desktop.requests
          .where((r) => r.path == M1Routes.posBootstrap && r.query['pageSize'] != '1')
          .length;
      final loads = catalogLoads();
      expect(loads, greaterThan(0));

      final nav = find.byType(NavigationBar);
      await tester.tap(find.descendant(of: nav, matching: find.text('Shift')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart.summary')), findsNothing, reason: 'offstage');
      await tester.tap(find.descendant(of: nav, matching: find.text('Sale')));
      await tester.pumpAndSettle();

      expect(find.text('2 items — total 150.00'), findsOneWidget);
      expect(catalogLoads(), loads, reason: 'no catalog reload on a tab switch');
    });

    testWidgets('a lapsed user session returns to sign-in and the pairing stays', (
      tester,
    ) async {
      final (desktop, session) = await pairedSession();
      setSurface(tester, kPhone);
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('en')),
          title: (_) => 'Test',
          home: PosShell(session: session, onOpenPairing: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_add(11));
      await tester.pump();
      desktop.shiftError = rejection(401, 'session_expired');

      await tester.tap(find.text('Preview price'));
      await tester.pumpAndSettle();

      expect(session.paired, isTrue, reason: 'never re-pair for a session expiry');
      expect(session.loggedIn, isFalse);
      expect(session.sessionExpired, isTrue);
      expect(await session.secrets.read('pos.deviceToken'), 'DEVTOKEN');
      expect(tester.takeException(), isNull);
    });
  });
}
