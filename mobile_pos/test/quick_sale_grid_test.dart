import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final scale in [1.0, 1.3]) {
    for (final lang in ['ar', 'en']) {
      testWidgets(
        '$lang scale=$scale grid columns, selection, focus and mirrored checkout',
        (tester) async {
          setSurface(tester, kPhone);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final desktop = FakeDesktop()
            ..catalog[0]['name'] =
                'حليب كامل الدسم مع اسم عربي طويل جداً لا يتسع في سطر واحد';
          await pumpSale(
            tester,
            () => SalePage(apiOverride: desktop.api()),
            locale: Locale(lang),
          );
          await tester.pumpAndSettle();
          final first = find.byKey(const ValueKey('product-11'));
          final third = find.byKey(const ValueKey('product-13'));
          final firstY = tester.getTopLeft(first).dy;
          expect(
            tester.getTopLeft(third).dy,
            scale == 1 ? firstY : greaterThan(firstY),
          );
          final search = tester.element(find.byType(TextField).first);
          await tester.tap(first);
          await tester.pumpAndSettle();
          expect(tester.widget<PicPosItemTile>(first).quantity, '1');
          expect(tester.widget<PicPosItemTile>(first).selected, isTrue);
          final cameraX = tester
              .getCenter(find.byKey(const Key('sale.scanCamera')))
              .dx;
          final searchX = tester.getCenter(find.byType(TextField).first).dx;
          expect(lang == 'ar' ? cameraX > searchX : cameraX < searchX, isTrue);
          final summaryX = tester
              .getCenter(find.byKey(const Key('cart.summary')))
              .dx;
          final payX = tester.getCenter(find.byType(PicPosPrimaryButton)).dx;
          expect(lang == 'ar' ? summaryX > payX : summaryX < payX, isTrue);
          await tester.tap(find.byKey(const Key('cart.summary')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('cart-11')), findsOneWidget);
          expect(tester.element(find.byType(TextField).first), same(search));
          for (final label
              in lang == 'ar'
                  ? ['زيادة الكمية', 'إنقاص الكمية', 'حذف الصنف']
                  : ['Increase quantity', 'Decrease quantity', 'Remove item']) {
            final target = find.byTooltip(label);
            expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
            expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
