@Tags(['golden'])
@Timeout(Duration(minutes: 30))
library;

// جولةُ الفيضان على شاشات «لايت» كلِّها: كلُّ شاشةٍ في القائمة الفعليّة × مقاسين
// × وضعين، من الغلاف الحقيقيّ. أيُّ فيضانٍ يُسقط الاختبار بموضعه ومقداره.
//
// الصورُ للمراجعة بالعين لا للمقارنة بالبكسل (شاشاتٌ كثيرةٌ ترسم يومَ التشغيل
// وحالةَ الجهاز)، وتُكتب في `build/design_b_shots/<PICPOS_SHOTS_TAG>/`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';

import 'design_b_rig.dart';

/// فيضاناتٌ سابقةٌ للأساس B (مقيسةٌ على `fa5bb78de`)، تُزال من هنا حين تُعاد
/// كتابةُ شاشتها. والبيعُ السريعُ بلا أيّ تعديلٍ (ملاحظة الشركة ١) فيبقى فيضانُه
/// عند 1100×700 كما كان.
const _knownBeforeB = {
  'lib/presentation/pos_picpos/screens/picpos_pos_screen.dart',
  'lib/presentation/pos_picpos/widgets/picpos_return_line_style.dart',
  'lib/presentation/sales_invoices_picpos/screens/sales_filter_bar.dart',
  'lib/presentation/scale_plu_picpos/screens/scale_panels_picpos.dart',
  'lib/presentation/treasury_picpos/widgets/treasury_tab_bar_picpos.dart',
  'lib/presentation/warehouses_picpos/widgets/locations_tree_view.dart',
};

void main() {
  testWidgets('شاشات لايت بلا فيضان', skip: designBSkip != null, (
    tester,
  ) async {
    final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'current';
    final dir = 'build/design_b_shots/$tag';
    final rig = await DesignBRig.boot(tester);
    final report = <String>[];
    final screens = {
      for (final s in ScreenRegistry.forProfile(BusinessProfile.lite))
        s.navigationIndex: s.name,
    };

    for (final MapEntry(key: index, value: name) in screens.entries) {
      // الودجتُ يُبلغ فيضانَه مرّةً واحدةً في عمره: يُفرَّغ السجلُّ قبل فتح
      // الشاشة لا بعده، وإلّا ضاع فيضانُ المقاس الأوّل.
      await rig.show(size: designBSizes.first, dark: false);
      rig.takeOverflows();
      await rig.open(index);
      for (final dark in [false, true]) {
        for (final size in designBSizes) {
          // إعادةُ البناء بالمقاس الجديد هي ما يُبلغ الفيضانَ من جديد.
          await rig.show(size: size, dark: dark);
          final view = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
          await rig.savePng('$dir/${name}_$view.png');
          report.addAll([
            for (final o in rig.takeOverflows()) '$name $view: $o',
          ]);
        }
      }
      report.addAll([for (final e in rig.takeErrors()) '$name خطأ: $e']);
    }
    File('$dir/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    final fresh = [
      for (final line in report)
        if (!_knownBeforeB.any(line.contains)) line,
    ];
    expect(fresh, isEmpty, reason: fresh.join('\n'));
  });
}
