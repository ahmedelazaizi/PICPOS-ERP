@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// B-W3 (مسار bw4) — لقطاتُ الشاشات المعاد ترتيبُها عند 1366×768 و1100×700
// فاتح وداكن من الغلاف الحقيقيّ، وأيُّ فيضانٍ يُسقط الاختبار.
//
//   $env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='bw4'
//   flutter test --no-pub test/widget/design_b/bw4_shots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';

import 'bw3_seed.dart';
import 'design_b_rig.dart';

void main() {
  testWidgets('شاشاتُ bw4 بلا فيضان', skip: designBSkip != null, (tester) async {
    final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'bw4';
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

    for (final (screen, name) in [
      (ScreenId.dashboard, 'dashboard'),
      (ScreenId.inventory, 'inventory'),
      (ScreenId.treasury, 'treasury'),
      (ScreenId.shiftClose, 'shift_close'),
      (ScreenId.activityLog, 'activity_log'),
      (ScreenId.inventoryBonds, 'bond_in'),
      (ScreenId.inventoryIssueBond, 'bond_out'),
      (ScreenId.purchases, 'purchase_list'),
    ]) {
      await rig.open(screen.navigationIndex);
      await rig.beat(20);
      await shoot(name);
    }
    await rig.open(ScreenId.salesReturns.navigationIndex);
    await tester.tap(find.byKey(const Key('return_records_new')));
    await rig.beat(16);
    await shoot('sales_return_form');

    File('$dir/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    expect(report, isEmpty, reason: report.join('\n'));
  });
}
