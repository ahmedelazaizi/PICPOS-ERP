import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final invoice in [false, true]) {
    testWidgets('approved phone composition, invoice=$invoice', (tester) async {
      final desktop = FakeDesktop()
        ..catalog = [
          for (var id = 1; id <= 18; id++)
            FakeDesktop.product(
              id,
              [
                'حليب كامل الدسم 1 لتر',
                'خبز عربي كيس',
                'مياه معدنية 1.5 لتر',
              ][(id - 1) % 3],
              '$id',
              id * .25,
            ),
        ];
      setSurface(tester, kPhone);
      await pumpSale(
        tester,
        () => RepaintBoundary(
          key: const Key('capture'),
          child: SalePage(apiOverride: desktop.api()),
        ),
        locale: const Locale('ar'),
      );
      await tester.pumpAndSettle();
      for (final id in [1, 2, 3]) {
        await tester.tap(find.byKey(ValueKey('product-$id')));
        await tester.pumpAndSettle();
      }
      if (invoice) {
        await tester.tap(find.byKey(const Key('cart.summary')));
        await tester.pumpAndSettle();
      }
      expect(find.byType(PicPosPrimaryButton).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      const output = String.fromEnvironment('QUICK_SALE_CAPTURE_DIR');
      if (output.isNotEmpty) {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('capture')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(output).create(recursive: true);
          await File(
            '$output/${invoice ? 'invoice' : 'items'}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
