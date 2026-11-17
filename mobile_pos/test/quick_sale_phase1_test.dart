import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('phase 1 uses item tiles and a large sticky checkout', (
    tester,
  ) async {
    setSurface(tester, kPhone);
    await pumpSale(tester, () => SalePage(apiOverride: FakeDesktop().api()));
    await tester.pumpAndSettle();
    expect(find.byType(PicPosItemTile), findsNWidgets(3));
    expect(find.byType(PicPosSegmentedTabs), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('product-11')));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(PicPosPrimaryButton)).height,
      greaterThanOrEqualTo(56),
    );
    expect(
      tester.getSize(find.byKey(const Key('cart.summary'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(360, 640), kPhone]) {
    for (final lang in ['ar', 'en']) {
      for (final scale in [0.85, 1.0, 1.3]) {
        testWidgets(
          'stable search $size $lang scale=$scale across keyboard sizes',
          (tester) async {
            setSurface(tester, size);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await pumpSale(
              tester,
              () => SalePage(apiOverride: FakeDesktop().api()),
              locale: Locale(lang),
            );
            await tester.pumpAndSettle();
            final search = tester.element(find.byType(TextField).first);
            await tester.tap(find.byKey(const ValueKey('product-11')));
            await tester.pumpAndSettle();
            for (final inset in [0.0, 260.0, 330.0, 0.0]) {
              tester.view.viewInsets = FakeViewPadding(bottom: inset);
              await tester.pumpAndSettle();
              expect(
                tester.element(find.byType(TextField).first),
                same(search),
              );
              expect(
                find.byType(PicPosPrimaryButton).hitTestable(),
                findsOneWidget,
              );
              expect(tester.takeException(), isNull);
            }
          },
        );
      }
    }
  }

  test('cashier never connects cash drawer capabilities', () {
    final forbidden = RegExp(r'\b(drawerKick|openDrawer|kickDrawerOnCash)\b');
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      expect(
        forbidden.hasMatch(file.readAsStringSync()),
        isFalse,
        reason: file.path,
      );
    }
  });
}
