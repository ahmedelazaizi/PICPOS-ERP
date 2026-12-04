// DEFECT-196 — حوار تعديل السطر (F6): كمية وسعر وخصم بأرقام عربية-هندية
// وفاصلة عشرية عربية تُقرأ كما تُقرأ في الشاشة القديمة (BUG-U14).
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/picpos_line_edit_driver.dart';

void main() {
  testWidgets('كمية «٣٫٥» سعر «١٢٣٫٤٥» خصم «٢» ⇒ 3.5 · 123.45 · 2',
      (tester) async {
    final item = await driveLineEditDialog(tester,
        qty: '٣٫٥', price: '١٢٣٫٤٥', disc: '٢');
    expect(item.quantity, closeTo(3.5, 1e-9), reason: 'الكمية');
    expect(item.effectivePrice, closeTo(123.45, 1e-9), reason: 'السعر');
    expect(item.discountPercent, closeTo(2, 1e-9), reason: 'الخصم');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
