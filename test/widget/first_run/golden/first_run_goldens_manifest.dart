// قائمةُ لقطات معالج «إعداد البدء» الذهبية — مصدرٌ واحدٌ للأسماء (بيانات خالصة).
//
// يقرأها اختبارُ اللقطات (`first_run_goldens_test.dart`) ليلتقط كلَّ مشهد، ويقرأها
// اختبارُ التطابق (`../first_run_goldens_manifest_test.dart`) ليتأكد أن عدد ملفات PNG
// الموجودة = المتوقَّع (فلا تبقى لقطةٌ يتيمة ولا تنقص لقطة).
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';

/// الدقتان المعتمدتان: العرض ← الارتفاع (بكسل فعلي، `devicePixelRatio = 1`).
const Map<int, int> kGoldenResolutions = {1920: 1080, 1366: 768};

/// حدّا الحجم (بايت): لكل لقطة، وللمجموع.
// WIZ-6: 150→160KB؛ أكبرُ لقطة (hq_4_users_p2_1920) صارت 153KB لأنّ إصلاح الوصف الفارغ
// كشف جزءاً أكبر من المحتوى التالي (لا تُحذف لقطة).
// WIZ-7: 160→176KB؛ اللقطة نفسها صارت 171KB لأنّ عمودَ ملاحظات المقرّ صار يحمل
// تنبيهَ تجزئة كلمات المرور (بعد حذف نسخته من جسم الخطوة).
const int kGoldenMaxFileBytes = 176 * 1024;
const int kGoldenMaxTotalBytes = 6 * 1024 * 1024;

/// مجلد الملفات المرجعية نسبةً إلى جذر المشروع.
const String kGoldenDir = 'test/widget/first_run/golden/goldens';

/// نوعُ المشهد: صفحةٌ عاديةٌ أو حالةٌ خاصة.
enum GoldenKind {
  page,
  pageScrolled,
  errPasswordShort,
  errCurrencyMissing,
  errPostgresFailed,
  errSyncInterrupted,
  finishFailed,
  success,
}

class GoldenScene {
  const GoldenScene(
    this.id,
    this.kind,
    this.path, {
    this.step = 0,
    this.sub = 0,
    this.dark = false,
    this.widths = const [1920, 1366],
  });

  /// جذرُ اسم الملف (بلا الدقة).
  final String id;
  final GoldenKind kind;
  final FirstRunPath path;

  /// فهرسُ الخطوة في `stepsFor(path)` والصفحةُ الفرعية داخلها (لمشاهد `page`).
  final int step;
  final int sub;
  final bool dark;
  final List<int> widths;

  String fileFor(int width) => '${id}_$width.png';
}

typedef _Page = (int step, String name, int sub);

const List<_Page> _standalonePages = [
  (0, '1_mode', 0),
  (1, '2_company_p1', 0),
  (1, '2_company_p2', 1),
  (2, '3_storage', 0),
  (3, '4_users', 0),
  (4, '5_prep', 0),
  (5, '6_review', 0),
];

const List<_Page> _hqPages = [
  (0, '1_mode', 0),
  (1, '2_company_p1', 0),
  (1, '2_company_p2', 1),
  (2, '3_storage', 0),
  (3, '4_users_p1', 0),
  (3, '4_users_p2', 1),
  (4, '5_prep', 0),
  (5, '6_review', 0),
];

const List<_Page> _branchPages = [
  (0, '1_mode', 0),
  (1, '2_link', 0),
  (2, '3_storage', 0),
  (3, '4_sync', 0),
  (4, '5_account', 0),
  (5, '6_review', 0),
];

List<GoldenScene> _pages(
  String prefix,
  FirstRunPath path,
  List<_Page> pages, {
  bool dark = false,
  List<int> widths = const [1920, 1366],
}) => [
  for (final (step, name, sub) in pages)
    GoldenScene(
      '$prefix${path.name}_$name',
      GoldenKind.page,
      path,
      step: step,
      sub: sub,
      dark: dark,
      widths: widths,
    ),
];

/// كلُّ المشاهد بترتيبٍ ثابت.
List<GoldenScene> goldenScenes() => [
  ..._pages('', FirstRunPath.standalone, _standalonePages),
  ..._pages('', FirstRunPath.hq, _hqPages),
  ..._pages('', FirstRunPath.branch, _branchPages),
  const GoldenScene(
    'err_password_short',
    GoldenKind.errPasswordShort,
    FirstRunPath.standalone,
    step: 3,
  ),
  const GoldenScene(
    'err_currency_missing',
    GoldenKind.errCurrencyMissing,
    FirstRunPath.standalone,
    step: 1,
    sub: 1,
  ),
  const GoldenScene(
    'err_postgres_failed',
    GoldenKind.errPostgresFailed,
    FirstRunPath.hq,
    step: 2,
  ),
  const GoldenScene(
    'err_sync_interrupted',
    GoldenKind.errSyncInterrupted,
    FirstRunPath.branch,
    step: 3,
  ),
  const GoldenScene(
    'finish_failed_standalone',
    GoldenKind.finishFailed,
    FirstRunPath.standalone,
    step: 5,
  ),
  const GoldenScene(
    'finish_failed_hq',
    GoldenKind.finishFailed,
    FirstRunPath.hq,
    step: 5,
  ),
  const GoldenScene(
    'success_standalone',
    GoldenKind.success,
    FirstRunPath.standalone,
    step: 5,
  ),
  const GoldenScene('success_hq', GoldenKind.success, FirstRunPath.hq, step: 5),
  const GoldenScene(
    'success_branch',
    GoldenKind.success,
    FirstRunPath.branch,
    step: 5,
  ),
  // جدولُ الفروع في صفحة «المنشأة والفروع» أسفل الطيّة: لقطةٌ بعد التمرير.
  const GoldenScene(
    'hq_2_company_p1_scrolled',
    GoldenKind.pageScrolled,
    FirstRunPath.hq,
    step: 1,
    widths: [1366],
  ),
  // فشلُ الإنهاء في الداكن (بانر مثبَّت + «إعادة المحاولة» بأيقونة تحديث + تباين).
  const GoldenScene(
    'dark_finish_failed_standalone',
    GoldenKind.finishFailed,
    FirstRunPath.standalone,
    step: 5,
    dark: true,
    widths: [1366],
  ),
  // الداكن بدقة 1366 فقط وبلا «حفظ البيانات» و«تجهيز النشاط»: حدُّ المجموع 6MB.
  ..._pages(
    'dark_',
    FirstRunPath.standalone,
    [
      for (final p in _standalonePages)
        if (p.$2 != '3_storage' && p.$2 != '5_prep') p,
    ],
    dark: true,
    widths: const [1366],
  ),
];

/// أسماءُ ملفات PNG المتوقَّعة كلُّها.
List<String> expectedGoldenFiles() => [
  for (final s in goldenScenes())
    for (final w in s.widths) s.fileFor(w),
];
