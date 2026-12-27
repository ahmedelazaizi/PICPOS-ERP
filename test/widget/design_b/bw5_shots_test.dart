@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// B-W4 (مسار bw5) — لقطاتُ الشاشات المعاد ترتيبُها عند 1366×768 و1100×700
// فاتح وداكن من الغلاف الحقيقيّ، وأيُّ فيضانٍ يُسقط الاختبار.
//
//   $env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='bw5'
//   flutter test --no-pub test/widget/design_b/bw5_shots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart';
import 'package:picpos_erp/presentation/users_picpos/screens/users_management_picpos_screen.dart';

import 'bw5_seed.dart';
import 'design_b_rig.dart';

void main() {
  testWidgets('شاشاتُ bw5 بلا فيضان', skip: designBSkip != null, (tester) async {
    final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'bw5';
    final dir = 'build/design_b_shots/$tag';
    final rig = await DesignBRig.boot(tester);
    await seedBw5(tester, rig);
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
      (ScreenId.categories, 'categories'),
      (ScreenId.stockTransfer, 'transfer'),
      (ScreenId.warehousesLocations, 'warehouses'),
      (ScreenId.warehouseCard, 'warehouse_card'),
      (ScreenId.settings, 'settings'),
      (ScreenId.quotations, 'quotations'),
      (ScreenId.offers, 'offers'),
    ]) {
      await rig.open(screen.navigationIndex);
      await rig.beat(20);
      await shoot(name);
    }

    // سندُ التحويل وفيه صنف: أعرضُ حالاته.
    await rig.open(ScreenId.stockTransfer.navigationIndex);
    await rig.beat(16);
    await tester.tap(find.text('إضافة صنف للتحويل'));
    await rig.beat(12);
    await tester.tap(find.text('قهوة تركية وسط').last);
    await rig.beat(16);
    await shoot('transfer_lines');

    final context = tester.element(find.byType(Scaffold).first);
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const UsersManagementPicposScreen()));
    await rig.beat(24);
    await shoot('users');
    Navigator.of(context).pop();
    await rig.beat(12);

    showPermissionsMatrixPicpos(context);
    await rig.beat(30);
    await shoot('roles_matrix');

    File('$dir/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    expect(report, isEmpty, reason: report.join('\n'));
  });
}
