@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// QS-د١ — البيعُ السريع من الغلاف الحقيقيّ: أربعةُ مقاساتٍ × وضعين بسلّة الصورة.
// أيُّ فيضانٍ يُسقط الاختبار، والإجماليُّ وزرُّ الدفع داخل النافذة دون تمرير.
//
// الصورُ للمراجعة بالعين لا للمقارنة بالبكسل: `build/qd1_shots/`.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';

import 'design_b_rig.dart';

const _sizes = [
  Size(1100, 700),
  Size(1366, 768),
  Size(1600, 900),
  Size(1920, 1080),
];

void main() {
  testWidgets('البيع السريع بلا فيضان والدفع ظاهر', skip: designBSkip != null, (
    tester,
  ) async {
    final rig = await DesignBRig.boot(tester);
    final report = <String>[];
    await rig.show(size: _sizes.last, dark: false);
    rig.takeOverflows();
    await rig.open(AppScreen.pos.value);
    while (find.byType(Dialog).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(Dialog).last)).pop();
      await rig.beat();
    }
    final cart = rig.container.read(cartControllerProvider.notifier);

    Future<void> shoot(String scene) async {
      for (final dark in [false, true]) {
        for (final size in _sizes) {
          await rig.show(size: size, dark: dark);
          final view =
              '${scene}_${size.width.toInt()}_${dark ? 'dark' : 'light'}';
          await rig.savePng('build/qd1_shots/$view.png');
          report.addAll([for (final o in rig.takeOverflows()) '$view: $o']);
          final window = Offset.zero & size;
          for (final f in [
            find.byKey(const ValueKey('picpos_payment_panel_total')),
            find.byKey(const Key('qs_pay')),
          ]) {
            final r = tester.getRect(f);
            if (window.expandToInclude(r) != window) {
              report.add('$view: خارج النافذة $r');
            }
          }
        }
      }
      report.addAll([for (final e in rig.takeErrors()) '$scene خطأ: $e']);
    }

    await shoot('empty');
    cart.state = cart.state.copyWith(
      items: [
        for (final (i, (name, qty, price, disc)) in const [
          ('حليب طازج', 2.0, 0.950, 0.0),
          ('خبز عربي', 3.0, 0.400, 0.0),
          ('جبنة بيضاء', 0.750, 4.800, 0.0),
          ('مياه معدنية', 6.0, 0.350, 0.0),
          ('بيض', 1.0, 3.250, 0.0),
          ('شوكولاتة بالحليب', 4.0, 0.850, 10.0),
        ].indexed)
          CartItemEntity(
            productId: i + 1,
            productName: name,
            productCode: 'P${i + 1}',
            quantity: qty,
            unitPrice: price,
            discountPercent: disc,
          ),
      ],
    );
    await rig.beat();
    await shoot('cart');

    File('build/qd1_shots/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    expect(report, isEmpty, reason: report.join('\n'));
  });
}
