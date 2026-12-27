@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// B-W1ج — لقطاتُ العملاء والموردين والأصناف وبطاقة الصنف عند 1366×768 و1100×700
// فاتح وداكن من الغلاف الحقيقيّ، وأيُّ فيضانٍ يُسقط الاختبار.
//
//   $env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='bw2'
//   flutter test --no-pub test/widget/design_b/bw2_shots_test.dart
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/item_card_picpos/screens/item_card_picpos_screen.dart';

import 'design_b_rig.dart';

void main() {
  testWidgets('الأطرافُ والأصنافُ وبطاقةُ الصنف بلا فيضان', skip: designBSkip != null, (
    tester,
  ) async {
    final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'bw2';
    final dir = 'build/design_b_shots/$tag';
    final rig = await DesignBRig.boot(tester);
    final db = rig.container.read(databaseProvider);
    await tester.runAsync(() async {
      await (db.update(db.parties)
            ..where((p) => p.name.equals('مطعم الديوان')))
          .write(
            const PartiesCompanion(
              balance: Value(1240),
              creditLimit: Value(1000),
              phone: Value('0790000101'),
              address: Value('عمّان — شارع المدينة المنوّرة'),
            ),
          );
      await (db.update(db.parties)
            ..where((p) => p.name.equals('شركة الأفق للتوريدات')))
          .write(const PartiesCompanion(balance: Value(-35)));
    });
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

    await rig.open(ScreenId.customers.navigationIndex);
    await shoot('customers');
    await rig.open(ScreenId.suppliers.navigationIndex);
    await shoot('suppliers');
    await rig.open(ScreenId.products.navigationIndex);
    await shoot('products');
    await rig.open(ScreenId.itemCard.navigationIndex);
    await shoot('item_card_empty');
    await tester.enterText(
      find.descendant(
        of: find.byType(ItemCardPicposScreen),
        matching: find.byType(TextField),
      ),
      'P-1002',
    );
    await rig.beat(8);
    await tester.tap(find.byType(ListTile).first);
    await rig.beat(16);
    await shoot('item_card');

    File('$dir/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    expect(report, isEmpty, reason: report.join('\n'));
  });
}
