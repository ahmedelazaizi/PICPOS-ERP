import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/presentation/screens/loyalty_help_panel.dart';

LoyaltyProgram _p(double ppu) => LoyaltyProgram(
      id: 1,
      name: 'برنامج الاختبار',
      pointsPerUnit: ppu,
      redemptionRate: 0.05,
      pointsPerCurrency: 1.0,
      minRedeemPoints: 100,
      isActive: true,
      createdAt: DateTime(2026),
      rowVersion: 0,
    );

void main() {
  test('أمثلة الشرح تُولَّد من معدّل البرنامج الحالي (0.1 ⇒ 10 و25)', () {
    final text = loyaltyHelpLines(_p(0.1)).join('\n');
    expect(text, contains('0.1 نقطة لكل 1 عملة'));
    expect(text, contains('فاتورة 100 ⇒ 10 نقطة'));
    expect(text, contains('فاتورة 250 ⇒ 25 نقطة'));
    // مرتجع 40% من فاتورة 100 (10 نقاط) ⇒ 4.
    expect(text, contains('خصم 4 نقطة'));
    expect(text, contains('مفعّل: انتهاء'));
  });

  test('بلا برنامج نشط: يُقال صراحةً إنه لا كسب', () {
    final text = loyaltyHelpLines(null).join('\n');
    expect(text, contains('لا يوجد برنامج ولاء نشط'));
    expect(text, contains('مفعّل: انتهاء'));
  });

  test('الصفوف القديمة: خصمٌ يدويّ «redeem» موجب بلا فاتورة يظهر سالباً', () {
    expect(loyaltySignedPoints('redeem', 50, null), -50);
    expect(loyaltySignedPoints('redeem', -50, 7), -50);
    expect(loyaltySignedPoints('earn', 10, 3), 10);
    expect(loyaltySignedPoints('reverse', -4, 3), -4);
    expect(loyaltySignedPoints('adjust', -20, null), -20);
  });

  testWidgets('نافذة «كيف تعمل نقاط الولاء؟» تعرض الشرح', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () =>
              showLoyaltyHelpDialog(ctx, Stream.value([_p(1)])),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('فاتورة 100 ⇒ 100 نقطة'), findsOneWidget);
    expect(find.textContaining('مفعّل: انتهاء'), findsWidgets);
  });
}
