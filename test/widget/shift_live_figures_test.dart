// العيب 376 (الدفعة C): «تفاصيل الوردية» لوردية غير مغلقة تعرض الرصيد الافتتاحي
// والمقبوضات والمدفوعات والمتوقع الحيّ بوسم «أرقام حية غير نهائية»، وتحذيراً
// ملوّناً عند المتوقع السالب. الأرقام من نفس مصدر التسوية (computeShiftDrawerScope).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/presentation/widgets/shift_live_figures_section.dart';

const _warning =
    'المتوقع سالب: مرتجعات نقدية فاقت المقبوض في هذه الوردية؛ راجع قبل العدّ';

Future<void> _pump(WidgetTester tester, ShiftRecoveryFigures figures) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        shiftRecoveryFiguresProvider.overrideWith((ref, id) async => figures),
      ],
      child: const MaterialApp(
        home: Scaffold(body: ShiftLiveFiguresSection(shiftId: 7)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  testWidgets('an open shift shows the four figures and the live badge', (
    tester,
  ) async {
    await _pump(
      tester,
      const ShiftRecoveryFigures(
        opening: 5,
        receipts: 20,
        payments: 8,
        expected: 17,
      ),
    );
    expect(
      find.text('الوردية ما زالت مفتوحة — أرقام حية غير نهائية'),
      findsOneWidget,
    );
    expect(find.text('الرصيد الافتتاحي'), findsOneWidget);
    expect(find.text('المقبوضات'), findsOneWidget);
    expect(find.text('المدفوعات'), findsOneWidget);
    expect(find.text('المتوقع'), findsOneWidget);
    expect(_text(tester, 'recovery_opening'), contains('5.0'));
    expect(_text(tester, 'recovery_receipts'), contains('20.0'));
    expect(_text(tester, 'recovery_payments'), contains('8.0'));
    expect(_text(tester, 'recovery_expected'), contains('17.0'));
    expect(find.text(_warning), findsNothing);
  });

  testWidgets('a negative live expected shows the coloured warning', (
    tester,
  ) async {
    await _pump(
      tester,
      const ShiftRecoveryFigures(
        opening: 0,
        receipts: 0,
        payments: 10,
        expected: -10,
      ),
    );
    expect(find.byKey(const Key('shift_live_figures_badge')), findsOneWidget);
    expect(_text(tester, 'recovery_expected'), contains('-10.0'));
    expect(find.text(_warning), findsOneWidget);
    expect(find.byKey(const Key('recovery_negative_warning')), findsOneWidget);
  });
}
