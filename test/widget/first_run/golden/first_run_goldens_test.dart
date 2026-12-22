@Tags(['golden'])
library;

// لقطاتٌ ذهبية لمعالج «إعداد البدء» (التصميم الجديد): كلُّ صفحةٍ × مسار (المستقل، مقرّ
// السيرفر الرئيسي، الفرع التابع) بدقتين (1920×1080 و1366×768)، وحالاتُ الخطأ
// (كلمة مرور قصيرة، عملة غير مختارة، فشل PostgreSQL، انقطاع المزامنة)، وفشلُ مرحلة
// الإنهاء، وصفحةُ النجاح، والوضعُ الداكن للمستقل. الخطُّ Cairo الحقيقي، والمسوّدةُ
// ثابتة، والمزيّفاتُ من `FirstRunHarness` (لا PostgreSQL ولا شبكة).
//
// ⚠️ اللقطاتُ خاصّةٌ بويندوز (خطُّ النظام والتنعيم): تُتخطّى هذه الاختباراتُ ما لم تكن
// `Platform.isWindows` ومعها `PICPOS_GOLDENS=1`، فلا تُفشل البوابةَ العاديةَ
// (`flutter test test/widget`) ولا جهازاً آخر.
//
// المقارنة (Windows):
//   $env:PICPOS_GOLDENS='1'
//   flutter test --no-pub --tags golden test/widget/first_run/golden/first_run_goldens_test.dart
// التحديث (بعد تغييرٍ بصريٍّ مقصود، ثم راجع الصور بالعين قبل التسليم):
//   $env:PICPOS_GOLDENS='1'
//   flutter test --update-goldens --tags golden test/widget/first_run/golden/first_run_goldens_test.dart
// الملفاتُ المرجعية: `goldens/`؛ قيدُها: كلُّ لقطة ≤ 160KB والمجموع ≤ 6MB
// (يتحقّق منه `../first_run_goldens_manifest_test.dart`، وهو يضمن ألا تبقى لقطةٌ يتيمة).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/real_cairo_font.dart';
import '../first_run_test_kit.dart';
import 'first_run_goldens_manifest.dart';
import 'first_run_goldens_rig.dart';

void main() {
  final enabled =
      Platform.isWindows && Platform.environment['PICPOS_GOLDENS'] == '1';
  final skip = enabled
      ? null
      : 'لقطات ويندوز فقط: اضبط PICPOS_GOLDENS=1 على ويندوز لتشغيلها';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadRealCairoFont();
    await loadMaterialIconsFont();
    loadEnglishCatalog();
  });
  tearDown(() => useLocale(english: false));

  group('لقطات معالج إعداد البدء', skip: skip, () {
    for (final scene in goldenScenes()) {
      for (final width in scene.widths) {
        testWidgets(scene.fileFor(width), (tester) async {
          await captureGoldenScene(tester, scene, width);
        });
      }
    }
  });
}
