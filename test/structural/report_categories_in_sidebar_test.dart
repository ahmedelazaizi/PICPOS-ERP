// حارسُ العقد: أقسامُ التقارير في الشريط — مصدرٌ واحدٌ ومسارُ فتحٍ محروس.
//
// ═══ فئتا العطب ═══
//
// **١ — مصدرٌ ثانٍ للعناوين.** الشريطُ يعرض أقسامَ المركز وتقاريرَها، وأسهلُ
// طريقةٍ لكتابته نسخُ العناوين في قائمةٍ جديدة: تقريرٌ يُضاف في المركز ولا
// يظهر في الشريط. والمصدرُ مسجّلُ التقارير (`ReportRegistry`) مُرشَّحاً
// بصلاحيات المستخدم.
//
// **٢ — تخطّي حارس الصلاحية.** الشريطُ يطلب ولا يفتح: الطلبُ يستهلكه المركزُ
// عبر `ReportsCenterController.open` الذي يفحص الإصدارَ والصلاحية. والشاشةُ
// السابقةُ باقيةٌ للويب، ففحوصُ فتحها باقيةٌ معها.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/library_source.dart';

/// ⚠️ **كان `nav_widgets.dart`.** أُخرِجَت الودجتُ إلى ملفٍّ عامٍّ لتصير
/// قابلةَ اختبارِ الودجت، ومرساةُ «يقرأ الكتالوج» أمسكت النقلَ فوراً —
/// ولولاها لقرأ الحارسُ ملفّاً لا يذكر الكتالوجَ فصار الفحصان الأوّلان
/// يمرّان على نصٍّ غائبٍ إلى الأبد.
const _navPath = 'lib/presentation/shell/report_category_nav.dart';
const _screenPath =
    'lib/presentation/reports_picpos/screens/reports_picpos_screen.dart';
const _centerPath =
    'lib/presentation/reports_center/reports_center_screen.dart';

/// جسمُ الدالّة المسمّاة — بموازنة الأقواس.
///
/// ⚠️ **ولا يكفي «إلى أوّلِ `\n  }`».** توقيعُ `_openReport` متعدّدُ الأسطر
/// ينتهي بـ`\n  }) {`، وهو يطابق النمطَ — فينتهي «الجسمُ» عند قائمة
/// المعاملات بلا سطرِ شيفرةٍ واحد، ويسقط الفحصُ على نصٍّ غائبٍ لا على عطب.
/// وهذا ما حدث في أوّل تشغيل.
String _body(String src, String signature) {
  final at = src.indexOf(signature);
  expect(at, greaterThanOrEqualTo(0), reason: 'لم أجد «$signature»');

  // تجاوزُ قائمة المعاملات كاملةً بموازنة الأقواس الهلاليّة.
  var i = at + signature.length;
  var parens = 0;
  for (; i < src.length; i++) {
    if (src[i] == '(') parens++;
    if (src[i] == ')') {
      parens--;
      if (parens == 0) {
        i++;
        break;
      }
    }
  }

  final open = src.indexOf('{', i);
  expect(open, greaterThanOrEqualTo(0), reason: 'لا جسمَ لـ«$signature»');

  var depth = 0;
  for (var j = open; j < src.length; j++) {
    if (src[j] == '{') depth++;
    if (src[j] == '}') {
      depth--;
      if (depth == 0) return src.substring(open, j + 1);
    }
  }
  fail('جسمُ «$signature» غيرُ مغلق');
}

void main() {
  late String nav;
  late String screen;
  late String center;

  setUpAll(() {
    nav = File(_navPath).readAsStringSync();
    screen = readLibrarySource(_screenPath);
    center = File(_centerPath).readAsStringSync();
  });

  test('الشريطُ يقرأ المسجّلَ المُرشَّحَ ولا ينسخه', () {
    expect(nav.contains('ReportRegistry.standard.available('), isTrue,
        reason: 'الشريطُ لا يقرأ المسجّلَ — عناوينُه منسوخةٌ غالباً');
    expect(nav.contains('buildPicposReportCatalog'), isFalse,
        reason: 'الكتالوجُ السابقُ يعرض ما لا يفتحه المستخدم');
  });

  test('والملاحةُ تفتح المركزَ الجديدَ خلف كلمة مرور التقارير نفسها', () {
    final catalog =
        File('lib/app_main_screen_catalog.dart').readAsStringSync();
    final at = catalog.indexOf('appScreen: AppScreen.reports,');
    final entry = catalog.substring(at, at + 400);
    expect(entry, contains("settingKey: 'reports_access_password'"));
    expect(entry, contains('child: const ReportsCenterScreen()'));
    expect(catalog, isNot(contains('const ReportsPicposScreen()')));
  });

  test('والمركزُ يستهلك الطلبَ وينزع مستمِعَه', () {
    expect(_body(center, 'void _consumePending'),
        contains('pendingPicposReport.take()'));
    expect(center, contains('pendingPicposReport.removeListener'));
  });

  test('والشاشةُ تفتح الطلبَ بعد فحصِ الصلاحية لا قبله', () {
    // ⚠️ **داخل جسم المستهلِك وحدَه.** البحثُ من موضعه إلى آخر المكتبة
    // كان يجد `entry.action()` في دالّةٍ أخرى، فيمرّ ولو سبق الفتحُ الفحصَ.
    final body = _body(screen, 'Future<void> _consumePending');

    final ensureAt = body.indexOf('ensurePermission(');
    final openAt = body.indexOf('entry.open(');
    expect(ensureAt, greaterThan(0),
        reason: 'المستهلِكُ لا يفحص صلاحيةً — تقريرٌ محجوبٌ يُفتح من الشريط');
    expect(openAt, greaterThan(ensureAt),
        reason: 'الفتحُ يسبق الفحص — والفحصُ بعده زينةٌ لا حارس');
    expect(body.contains('.action()'), isFalse,
        reason: 'فتحٌ ثانٍ في المستهلِك خارج المسار المفحوص');
    expect(body.indexOf('entry.open('), body.lastIndexOf('entry.open('),
        reason: 'فتحٌ ثانٍ قد يسبق الفحص');
  });

  test('والبحثُ والمفضّلةُ والأخيرةُ تفحص الصلاحيةَ قبل الفتح', () {
    final body = _body(screen, 'Future<void> _openFlatItem');

    final ensureAt = body.indexOf('ensurePermission(');
    final runAt = body.indexOf('run();');
    expect(ensureAt, greaterThan(0), reason: 'المدخلُ المسطّحُ بلا فحص');
    expect(runAt, greaterThan(ensureAt),
        reason: 'الفتحُ يسبق الفحص — والفحصُ بعده زينةٌ لا حارس');
    expect(body.contains('.action()'), isFalse,
        reason: 'استدعاءٌ مباشرٌ يتخطّى الفحص');
  });

  test('والطلبُ يُستهلَك لا يُقرأ', () {
    final at = screen.indexOf('Future<void> _consumePending()');
    final body = screen.substring(at, at + 1200);
    expect(body.contains('pendingPicposReport.take()'), isTrue,
        reason: 'قراءةٌ بلا استهلاكٍ تُعيد فتحَ التقرير في كلّ إعادة بناء');
  });

  test('والتنقّلُ يسبق تسجيلَ الطلب — وإلّا فُتح التقريرُ ثمّ مُسِح', () {
    // ⚠️ **ومع التابات صارت شاشةُ التقارير قد تكون مبنيّةً في تابٍ خلفيّ.**
    // فتسجيلُ الطلب أوّلاً يُوقظ مستمِعَها فيدفع مسارَ التقرير في الحال،
    // ثمّ يأتي التنقّلُ فيمسحه بـ`popUntil` — تقريرٌ يُفتَح ويُغلَق في
    // إطارٍ واحد، ونقرةٌ عاملةٌ تبدو ميّتة.
    final shell =
        File('lib/presentation/shell/app_shell.dart').readAsStringSync();
    final body = _body(shell, 'void _openReport');

    final navAt = body.indexOf('_onNavItemTap(');
    final reqAt = body.indexOf('pendingPicposReport.request(');
    expect(navAt, greaterThan(0), reason: 'الفتحُ لا ينتقل إلى الشاشة');
    expect(reqAt, greaterThan(0), reason: 'الفتحُ لا يسجّل طلباً');
    expect(navAt, lessThan(reqAt),
        reason: 'الطلبُ سبق التنقّل — والتقريرُ يُمسَح قبل أن يُرى');
  });

  test('والمستمِعُ يُنزَع عند التخلّص', () {
    expect(screen.contains('pendingPicposReport.removeListener'), isTrue,
        reason: 'مستمِعٌ باقٍ على شاشةٍ متخلَّصٍ منها — `setState` بعد الموت');
  });
}
