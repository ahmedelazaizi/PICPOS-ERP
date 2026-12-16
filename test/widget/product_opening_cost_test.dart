import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/add_product_dialog.dart';

import 'product_tax_test_support.dart';

void main() {
  testWidgets('351: opening stock requires a cost before saving', (tester) async {
    useLargeTestView(tester);
    tolerateDialogOverflow();
    final db = await bootTaxTestDb(tester);
    await tester.pumpWidget(taxTestHost(const AddProductDialog(), db: db));
    await tester.pump(const Duration(milliseconds: 250));

    final opening = find.widgetWithText(TextField, 'الرصيد الافتتاحى');
    final cost = find.widgetWithText(TextField, 'سعر التكلفة');
    const message = 'أدخل تكلفة الصنف لتسجيل الرصيد الافتتاحي';
    await tester.enterText(opening, '2');
    await tester.pump();
    expect(find.text(message), findsOneWidget);
    await tester.enterText(cost, '3');
    await tester.pump();
    expect(find.text(message), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
