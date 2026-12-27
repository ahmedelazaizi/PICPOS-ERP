@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// B-W3 — لقطاتُ قوائم الفواتير والمرتجعات ونموذجَيها عند 1366×768 و1100×700
// فاتح وداكن من الغلاف الحقيقيّ، وأيُّ فيضانٍ يُسقط الاختبار.
//
//   $env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='bw3'
//   flutter test --no-pub test/widget/design_b/bw3_shots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';

import 'bw3_seed.dart';
import 'design_b_rig.dart';

void main() {
  testWidgets('قوائمُ الفواتير والمرتجعات بلا فيضان', skip: designBSkip != null, (
    tester,
  ) async {
    final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'bw3';
    final dir = 'build/design_b_shots/$tag';
    final rig = await DesignBRig.boot(tester);
    await seedBw3(tester, rig);
    final report = <String>[];
    rig.takeOverflows();

    Future<void> shoot(String name) async {
      for (final dark in [false, true]) {
        for (final size in designBSizes) {
          await rig.show(size: size, dark: dark);
          final view = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
          await rig.savePng('$dir/${name}_$view.png');
          report.addAll([for (final o in rig.takeOverflows()) '$name $view: $o']);
        }
      }
      report.addAll([for (final e in rig.takeErrors()) '$name خطأ: $e']);
      await rig.show(size: designBSizes.first, dark: false);
    }

    await rig.open(ScreenId.salesInvoices.navigationIndex);
    await shoot('sales_list');
    await tester.tap(find.byType(Checkbox).at(1));
    await rig.beat(8);
    await shoot('sales_list_bulk');
    await rig.open(ScreenId.purchases.navigationIndex);
    await shoot('purchase_list');
    for (final (screen, number, name) in [
      (ScreenId.salesReturns, 'D-1', 'sales_return'),
      (ScreenId.purchaseReturns, 'D-2', 'purchase_return'),
    ]) {
      await rig.open(screen.navigationIndex);
      await tester.tap(find.text(number));
      await rig.beat(12);
      await shoot('${name}_records');
      await tester.tap(find.byKey(const Key('return_records_new')));
      await rig.beat(16);
      await shoot('${name}_form');
      await tester.tap(find.byKey(const Key('picpos_return_back')));
      await rig.beat(12);
    }

    File('$dir/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    expect(report, isEmpty, reason: report.join('\n'));
  });
}
