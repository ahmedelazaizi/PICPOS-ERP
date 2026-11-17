import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_cash_tendering_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('حوارُ النقد يعيد المستلَمَ المُدخَل', (tester) async {
    double? result = -1;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () async => result =
              await PosCashTenderingDialog.showTendered(context,
                  totalAmount: 200),
          child: const Text('open'),
        ),
      ),
    ));
    // خطُّ الاختبار (Ahem) أعرضُ من Cairo فيفيض صفٌّ في الحوار — ليس موضوعَ الاختبار.
    void drainOverflow() {
      while (tester.takeException() != null) {}
    }

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    drainOverflow();
    await tester.enterText(find.byType(TextField), '250');
    await tester.pump();
    drainOverflow();
    // زرُّ «تأكيد الدفع» هو آخرُ ElevatedButton (الأولُ زرُّ فتحِ الحوار).
    await tester.tap(find.byType(ElevatedButton).last);
    await tester.pumpAndSettle();
    drainOverflow();
    expect(result, 250);
  });
}
