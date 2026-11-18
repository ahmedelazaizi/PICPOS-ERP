// WH-2: the numeric keypad keeps a MINIMUM key height (not a fixed one), stays
// LTR in Arabic, and works at 1.3 text scale and a short screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/widgets/wh_widgets.dart';

import 'layout_checks.dart';
import 'support.dart';

Future<void> _pump(WidgetTester tester, {required String locale, required double scale, Size size = const Size(360, 640)}) async {
  setSurface(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(PicPosMaterialApp(
    settings: PicPosAppSettings(locale: Locale(locale)),
    title: (_) => 'Test',
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(onPressed: () => askQuantity(context, title: 'Milk'), child: const Text('open')),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('keypad $locale x$scale: 12 keys >= 56 tall, fully visible, no overflow, fonts >= 12', (tester) async {
        await _pump(tester, locale: locale, scale: scale);
        expect(tester.takeException(), isNull);
        for (final k in ['7', '8', '9', '4', '5', '6', '1', '2', '3', '.', '0', '<']) {
          final size = tester.getSize(find.byKey(Key('qty.key.$k')));
          expect(size.height, greaterThanOrEqualTo(PicPosTargets.primary), reason: 'key $k');
          expect(size.width, greaterThanOrEqualTo(PicPosTargets.min), reason: 'key $k');
        }
        final screen = tester.view.physicalSize;
        expect(tester.getBottomLeft(find.byKey(const Key('qty.confirm'))).dy, lessThanOrEqualTo(screen.height));
        expectMinFont(tester);
      });
    }
  }

  testWidgets('keypad key height is a minimum, not a fixed box (it can grow with its label)', (tester) async {
    await _pump(tester, locale: 'en', scale: 1.0);
    final key = find.byKey(const Key('qty.key.5'));
    final fixed = find.ancestor(of: key, matching: find.byWidgetPredicate((w) => w is SizedBox && w.height == PicPosTargets.primary));
    expect(fixed, findsNothing, reason: 'no fixed 56 dp box around the key');
    expect(tester.widget<FilledButton>(key).style?.minimumSize?.resolve({})?.height, PicPosTargets.primary);
  });
  testWidgets('keypad on a short screen (landscape handheld) scrolls instead of overflowing', (tester) async {
    await _pump(tester, locale: 'en', scale: 1.3, size: const Size(640, 360));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('qty.confirm')));
    expect(find.byKey(const Key('qty.confirm')).hitTestable(), findsOneWidget);
  });

  testWidgets('keypad digits stay left-to-right in Arabic (7 8 9 / 4 5 6 / 1 2 3)', (tester) async {
    await _pump(tester, locale: 'ar', scale: 1.0);
    double x(String k) => tester.getCenter(find.byKey(Key('qty.key.$k'))).dx;
    expect(x('7'), lessThan(x('8')));
    expect(x('8'), lessThan(x('9')));
    expect(tester.getCenter(find.byKey(const Key('qty.key.7'))).dy, lessThan(tester.getCenter(find.byKey(const Key('qty.key.1'))).dy));
  });

  testWidgets('keypad: typing, decimal point and backspace behave as before', (tester) async {
    await _pump(tester, locale: 'en', scale: 1.0);
    for (final k in ['1', '2', '.', '5', '<']) {
      await tester.tap(find.byKey(Key('qty.key.$k')));
      await tester.pump();
    }
    expect(tester.widget<Text>(find.byKey(const Key('qty.display'))).data, '12.');
    expect(tester.widget<FilledButton>(find.byKey(const Key('qty.confirm'))).style?.backgroundColor?.resolve({}), PicPosTokens.successStrong);
  });
}
