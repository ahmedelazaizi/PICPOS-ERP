// DEFECT-224: حوارُ «تسوية المخزون مع الأستاذ العام» يعرض حقول دفتر الحركات
// (ب-4) ويشرح «يوجد فرق» حين يكون صفُّ «الفرق» القديم صفراً.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/inventory_gl_movement_section.dart';

Future<void> _pump(WidgetTester tester, InventoryGlMovementSection section) =>
    tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: SizedBox(width: 480, child: section)),
      ),
    ));

void main() {
  testWidgets(
      'delta = 0 وأنواعٌ غير قابلة للقياس ⇒ الحقول ظاهرة والشرح ظاهر',
      (tester) async {
    await _pump(
      tester,
      const InventoryGlMovementSection(
        movementBookValue: 70,
        movementVsGlDeltaMinor: 0,
        unmeasurableMovementTypes: ['legacy_sale', 'sale_finished_refund'],
        ledgerVsValuationDeltaMinor: 0,
        isBalanced: false,
      ),
    );

    expect(find.text('قيمة دفتر الحركات (الكمية × تكلفة الحركة)'), findsOneWidget);
    expect(find.text('70.000'), findsOneWidget);
    expect(find.text('فرق دفتر الحركات عن الأستاذ'), findsOneWidget);
    expect(find.text('0.000'), findsOneWidget);
    expect(
        find.text('أنواع حركات غير قابلة للقياس: legacy_sale، sale_finished_refund'),
        findsOneWidget);
    // 🔴 لبُّ العيب: «يوجد فرق» والفرق المعروض صفر — يجب أن يُشرح السبب.
    expect(find.byKey(InventoryGlMovementSection.explanationKey), findsOneWidget);
    expect(find.text('الفرق المعروض أعلاه صفر، ومع ذلك فالمطابقة غير متزنة:'),
        findsOneWidget);
    expect(find.textContaining('لا يُعرف قيدها المحاسبي'), findsOneWidget);
    // لا فجوة قيمة في دفتر الحركات ⇒ لا سطرَ عنها.
    expect(find.textContaining('دفتر الحركات لا يساوي رصيد الأستاذ'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delta = 0 وفجوةُ دفتر حركات ⇒ الشرح يذكر الفجوة بقيمتها',
      (tester) async {
    await _pump(
      tester,
      const InventoryGlMovementSection(
        movementBookValue: 150,
        movementVsGlDeltaMinor: 50000,
        unmeasurableMovementTypes: [],
        ledgerVsValuationDeltaMinor: 0,
        isBalanced: false,
      ),
    );

    expect(find.byKey(InventoryGlMovementSection.explanationKey), findsOneWidget);
    expect(find.text('دفتر الحركات لا يساوي رصيد الأستاذ (الفرق 50.000).'),
        findsOneWidget);
    expect(find.textContaining('غير قابلة للقياس'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delta ≠ 0 ⇒ الحقول ظاهرة بلا شرح «الصفر» (الفرق ظاهرٌ أصلاً)',
      (tester) async {
    await _pump(
      tester,
      const InventoryGlMovementSection(
        movementBookValue: 100,
        movementVsGlDeltaMinor: -9,
        unmeasurableMovementTypes: [],
        ledgerVsValuationDeltaMinor: -9,
        isBalanced: false,
      ),
    );

    expect(find.text('100.000'), findsOneWidget);
    expect(find.text('-0.009'), findsOneWidget);
    expect(find.byKey(InventoryGlMovementSection.explanationKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('الحوارُ الحيُّ يبني القسمَ من حقول الصنف نفسها', () {
    // الحوار داخل `part` لشاشة التقارير ويقرأ مزوّداً حيّاً؛ فيُقاس الوصلُ
    // من المصدر: أيُّ حقلٍ يسقط من النداء يُعيد العيبَ صامتاً.
    final src = File(
            'lib/presentation/reports_picpos/screens/reports_picpos_support.dart')
        .readAsStringSync()
        .replaceAll('\r', '');
    final at = src.indexOf('Future<void> _showInventoryGlReconciliation(');
    expect(at, greaterThan(0), reason: 'حوارُ تسوية المخزون اختفى');
    final fn = src.substring(at, src.indexOf('Widget _reconcRow(', at));
    for (final wiring in [
      'InventoryGlMovementSection(',
      'movementBookValue: result.movementBookValue',
      'movementVsGlDeltaMinor: result.movementVsGlDeltaMinor',
      'unmeasurableMovementTypes: result.unmeasurableMovementTypes',
      'ledgerVsValuationDeltaMinor: result.ledgerVsValuationDeltaMinor',
      'isBalanced: result.isBalanced',
    ]) {
      expect(fn.contains(wiring), isTrue, reason: 'الوصلُ ناقص: $wiring');
    }
  });

  testWidgets('متزنة ⇒ لا شرح ولا أنواع', (tester) async {
    await _pump(
      tester,
      const InventoryGlMovementSection(
        movementBookValue: 70,
        movementVsGlDeltaMinor: 0,
        unmeasurableMovementTypes: [],
        ledgerVsValuationDeltaMinor: 0,
        isBalanced: true,
      ),
    );

    expect(find.text('70.000'), findsOneWidget);
    expect(find.byKey(InventoryGlMovementSection.explanationKey), findsNothing);
    expect(find.textContaining('غير قابلة للقياس'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
