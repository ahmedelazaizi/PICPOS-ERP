import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

/// Regression for «إذا زاد العدد لا يتيح لي النزول إلى آخر صنف ومن ثم ابدأ
/// الدفع»: with a long cart the last line must be reachable by scrolling and
/// the hold / pay buttons must stay on screen.
const _lines = 40;
const _smallPhone = Size(360, 640);
const _tablet = Size(1024, 768);

Finder _line(int id) => find.byKey(ValueKey('cart-$id'));

void main() {
  setUpAll(loadTestFonts);

  Future<Size> open(WidgetTester tester, Size size, {Locale locale = const Locale('ar')}) async {
    final d = FakeDesktop()
      ..catalog = [
        for (var i = 1; i <= _lines; i++)
          FakeDesktop.product(i, 'صنف $i', '${9000 + i}', 10),
      ];
    setSurface(tester, size);
    await pumpSale(tester, () => SalePage(apiOverride: d.api()), locale: locale);
    await tester.pumpAndSettle();
    // Scan every item (the same path as a cashier's barcode gun).
    for (var i = 1; i <= _lines; i++) {
      await tester.enterText(find.byType(TextField).first, '${9000 + i}');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    return size;
  }

  /// The scrollable that holds the cart lines.
  Finder cartScrollable() =>
      find.ancestor(of: _line(1), matching: find.byType(Scrollable)).first;

  void expectInside(WidgetTester tester, Finder f, Size screen, {String? why}) {
    final r = tester.getRect(f);
    expect(r.top, greaterThanOrEqualTo(0), reason: why);
    expect(r.bottom, lessThanOrEqualTo(screen.height), reason: why);
  }

  testWidgets('phone 360x640, 40 lines: scroll to the last line; hold and pay stay visible and tappable', (
    tester,
  ) async {
    final screen = await open(tester, _smallPhone);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('cart.summary')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no overflow with 40 lines');

    final hold = find.widgetWithText(OutlinedButton, 'تعليق الطلب');
    final main = find.byType(FilledButton);
    expect(hold.hitTestable(), findsOneWidget, reason: 'hold visible before scrolling');
    expect(main.hitTestable(), findsOneWidget, reason: 'pay/preview visible before scrolling');

    // The last line starts off-screen (clipped by the cart's scroll area).
    final viewport = tester.getRect(find.ancestor(of: _line(1), matching: find.byType(Scrollable)).first);
    expect(tester.getRect(_line(_lines)).top, greaterThan(viewport.bottom - 1));

    await tester.scrollUntilVisible(_line(_lines), 120, scrollable: cartScrollable());
    await tester.pumpAndSettle();
    final last = tester.getRect(_line(_lines));
    expect(last.bottom, lessThanOrEqualTo(viewport.bottom + 0.5), reason: 'last line inside the cart viewport');
    expect(last.top, greaterThanOrEqualTo(viewport.top - 0.5));
    expectInside(tester, hold, screen, why: 'hold on screen at the bottom of the list');
    expectInside(tester, main, screen, why: 'pay on screen at the bottom of the list');
    expect(hold.hitTestable(), findsOneWidget);
    expect(main.hitTestable(), findsOneWidget);

    // Edit the last line: + then remove.
    final inc = find.descendant(of: _line(_lines), matching: find.byTooltip('زيادة الكمية'));
    await tester.tap(inc);
    await tester.pump();
    expect(find.descendant(of: _line(_lines), matching: find.text('2.0 × 10')), findsOneWidget);

    await tester.tap(find.descendant(of: _line(_lines), matching: find.byTooltip('حذف الصنف')));
    await tester.pumpAndSettle();
    expect(_line(_lines), findsNothing);
    expect(find.textContaining('${_lines - 1}'), findsWidgets);

    // Preview, then Pay is the (still visible) main button.
    await tester.tap(main);
    await tester.pumpAndSettle();
    final pay = find.widgetWithText(FilledButton, 'الدفع');
    expect(pay.hitTestable(), findsOneWidget, reason: 'Pay is reachable after the preview');
    expectInside(tester, pay, screen);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: the cart can be collapsed again and pay stays visible', (tester) async {
    final screen = await open(tester, _smallPhone);
    expect(find.byType(FilledButton).hitTestable(), findsOneWidget, reason: 'collapsed cart: footer pinned');
    expectInside(tester, find.byType(FilledButton), screen);
    await tester.tap(find.byKey(const Key('cart.summary')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cart.summary')));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton).hitTestable(), findsOneWidget);
  });

  testWidgets('tablet 1024x768, 40 lines: the side cart scrolls to the last line and pay is reachable', (
    tester,
  ) async {
    final screen = await open(tester, _tablet);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(_line(_lines), 200, scrollable: cartScrollable());
    await tester.pumpAndSettle();
    expectInside(tester, _line(_lines), screen, why: 'last line visible');

    // Edit then remove the last line.
    await tester.tap(find.descendant(of: _line(_lines), matching: find.byTooltip('زيادة الكمية')));
    await tester.pump();
    expect(find.descendant(of: _line(_lines), matching: find.text('2.0 × 10')), findsOneWidget);

    final main = find.byType(FilledButton);
    await tester.scrollUntilVisible(main, 200, scrollable: cartScrollable());
    await tester.pumpAndSettle();
    expect(main.hitTestable(), findsOneWidget, reason: 'preview/pay reachable by scrolling');
    await tester.tap(main);
    await tester.pumpAndSettle();
    final pay = find.widgetWithText(FilledButton, 'الدفع');
    await tester.scrollUntilVisible(pay, 200, scrollable: cartScrollable());
    expect(pay.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
