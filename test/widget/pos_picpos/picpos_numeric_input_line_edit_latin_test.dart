// DEFECT-196 (انحدار) — حوار تعديل السطر (F6): الإدخال اللاتيني ما زال يعمل،
// والفاصلة «,» فاصلةٌ عشرية (قرار BUG-U14)، والقيمةُ العربية «٠٫٢٥٠» ⇒ 0.25.
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/picpos_line_edit_driver.dart';

void main() {
  testWidgets('كمية «3.5» سعر «12,5» خصم «٠٫٢٥٠» ⇒ 3.5 · 12.5 · 0.25',
      (tester) async {
    final item = await driveLineEditDialog(tester,
        qty: '3.5', price: '12,5', disc: '٠٫٢٥٠');
    expect(item.quantity, closeTo(3.5, 1e-9), reason: 'الكمية');
    expect(item.effectivePrice, closeTo(12.5, 1e-9), reason: 'السعر');
    expect(item.discountPercent, closeTo(0.25, 1e-9), reason: 'الخصم');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
