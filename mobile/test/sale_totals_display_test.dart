import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/domain/sale_math.dart';
import 'package:picpos_van/screens/common.dart';
import 'package:picpos_van/screens/sale_screen.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('sale totals shown equal sale_math values', (tester) async {
    final (controller, _) = await readyController();
    final lines = [
      CartLine(
        productGlobalId: 'p1',
        name: 'مياه ٦ لتر',
        quantity: 1,
        unitPrice: 2.5,
        taxRate: 16,
      ),
    ];
    final expected = controller.totalsOf(lines);

    await tester.pumpWidget(
      PicposVanApp(controller: controller, initialLocale: const Locale('ar')),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const SaleScreen(customerGlobalId: 'c2'),
          ),
        );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('barcode')), '6251234567890');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final totalRows = find.byType(InfoRow);
    expect(
      find.descendant(
        of: totalRows.at(0),
        matching: find.text(money(expected.net)),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: totalRows.at(1),
        matching: find.text(money(expected.tax)),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: totalRows.at(2),
        matching: find.text(money(expected.total)),
      ),
      findsOneWidget,
    );
  });
}
