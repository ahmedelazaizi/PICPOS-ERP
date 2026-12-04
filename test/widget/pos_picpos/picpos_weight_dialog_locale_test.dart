// DEFECT-196/200 — حوار الوزن الحيّ (`PosDialogs.showWeightInput`، المستعمل من
// `picpos_pos_product_entry.dart`) يقرأ الوزن المكتوب بأرقام عربية-هندية
// وبفاصلة عشرية كما كانت تقرؤه النسخة القديمة (BUG-U14).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_dialogs.dart';

typedef _Case = (String input, double? expected);

const _cases = <_Case>[
  ('0.5', 0.5),
  ('2', 2),
  ('0.750', 0.75),
  ('٠٫٧٥٠', 0.75),
  ('١٫٢٥', 1.25),
  ('1,25', 1.25),
  ('٢', 2),
  // غير رقم ⇒ 0 ⇒ لا يُغلق الحوار (كالسابق).
  ('abc', null),
];

void main() {
  for (final (input, expected) in _cases) {
    testWidgets('الوزن «$input» ⇒ ${expected ?? 'لا إضافة'}', (tester) async {
      double? result;
      var closed = false;
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await PosDialogs.showWeightInput(
                    ctx,
                    ref,
                    const ProductEntity(
                      id: 1,
                      name: 'جبنة',
                      code: 'C1',
                      salePrice: 10,
                      costPrice: 6,
                      currentStock: 100,
                      minStock: 0,
                      trackInventory: false,
                    ),
                  );
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), input);
      await tester.tap(find.text('إضافة'));
      await tester.pumpAndSettle();
      if (expected == null) {
        expect(closed, isFalse, reason: 'الوزن غير الصالح لا يُضيف');
        expect(find.byType(AlertDialog), findsOneWidget);
      } else {
        expect(closed, isTrue);
        expect(result, closeTo(expected, 1e-9));
      }
    });
  }
}
