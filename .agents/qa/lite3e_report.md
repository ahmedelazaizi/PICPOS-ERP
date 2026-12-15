# LITE-3e: وعي تطبيقات الهاتف بالإصدار (ف-12) — الدفعات ه-1..ه-4

**المنفِّذ:** فريق المطورين (Avalon). **الشجرة:** `D:\PICPOS-lanes\lite3e` (فرع `lane/lite3e`، من `016efea8`). لا commit ولا push.
**النطاق المأذون:** `packages/picpos_api_client` و`mobile_admin` و`mobile_pos` و`mobile_warehouse` والملف الواحد في `mobile`. لم يُلمس `lib/` ولا `server/` ولا `pubspec.*` ولا Drift/`*.g.dart`، ولا رموز صلاحية جديدة.

## 1) السلوك بعد التغيير (ما يراه المستخدم)

- **الحزمة المشتركة:** `EditionInfo` (`edition`, `blockedModules`). غياب الحقل أو أي نوع خاطئ أو قيمة غير `lite` ⇒ `full` ولا شيء يُخفى. عناصر القائمة غير النصية تُتجاهل. `ApiError.module` و`isEditionNotEnabled` (403 بالرمز `edition_not_enabled`؛ الجسم كما يبنيه `edition_route_gate.dart`: `{"error","code","module","edition"}`). `DeviceLanClient.login` يحفظ `edition`. `WhSessionInfo.edition` و`AdminDevicesSnapshot.edition` (اختياري). `CommandRejectCodes.editionNotEnabled`.
- **تطبيق الإدارة (`mobile_admin`):** إذا كان المضيف «لايت» وقائمته تحوي `hr` تختفي فئتا الإجازات والرواتب، وإن حوت `accounting` تختفي فئة القيود. عند 403 `edition_not_enabled` أو رفض أمر بالسبب `edition_not_enabled` يظهر «هذه الميزة ليست ضمن باقتك الحالية» (لا الرمز الخام ولا «لا تملك صلاحية الاعتماد»). مصدر الإصدار: حقل `edition` الاختياري في لقطة `admin.devices` الموقَّعة (يضيفه المضيف في دفعة أخرى؛ إلى ذلك الحين = `full`).
- **الكاشير والمستودع:** رفض الإصدار يحمل رمزه الخاص (لا `permission_denied`) ويُعرض بالنص نفسه عبر `S.errorText`/`userFacingError`.
- **المندوب (`mobile`):** شريط المزامنة لا يعرض الرمز الخام أبداً؛ أي فشل غير مُعرَّف يعرض «تعذّرت المزامنة — خطأ من الخادم» فقط (`rate_limited` وتحديث التطبيق والجلسة كما كانت).

## 2) الصلاحيات والقيود

لا رموز صلاحية جديدة. الهاتف يخفي فقط؛ المنع الفعلي عند المضيف. لا تغيير في مخطط أو توقيع أو `pubspec`.
**خروج صغير عن قائمة الخطة (للعلم):** أُضيف مفتاح نص واحد `err_edition_not_enabled` في `mobile_pos/lib/l10n/strings.dart`، لأن شاشات الكاشير تعرض الأخطاء عبر `S.errorText` وبدونه يظهر «حدث خطأ غير متوقع». وعليه لم يتغيّر `mobile_pos/lib/l10n/user_facing_error.dart` (يلتقط المفتاح تلقائياً). كذلك لم يلزم تغيير `mobile_admin/lib/l10n/strings.dart` (النص في `command_strings.dart` عبر `cmd_edition_not_enabled`). وعُدّل اختبار قائم واحد: `packages/picpos_api_client/test/command_envelope_test.dart` (مجموعة رموز الرفض الموثَّقة صارت تضم `edition_not_enabled`).

## 3) الحالات

- مضيف قديم بلا الحقل: `full` في الحزمة وكل التطبيقات، تظهر الفئات الخمس كما كانت (مغطى باختبار).
- لايت بقائمة: تُخفى الفئات بحسب الوحدة؛ لايت بلا قائمة/بقائمة غير صالحة: لا إخفاء (والمضيف يرفض على أي حال).
- قيم غريبة (نص/رقم/null/قائمة بدل خريطة، قائمة بعناصر غير نصية): لا استثناء ولا سقوط.
- 403 عادي (`permission_denied`) يبقى «لا صلاحية».
- لم يُمرَّر الإصدار من `policy` في `pos/bootstrap` للكاشير (خارج قائمة ملفات الخطة؛ لا شاشة محجوبة عنده اليوم).

## 4) نتائج الاختبار الفعلية

| المجلد | الأمر | النتيجة |
|---|---|---|
| `packages/picpos_api_client` | `dart test` | 287 نجح، 1 متخطى، 0 فشل (يشمل `edition_info_test.dart` الجديد) |
| `mobile_admin` | `flutter test --no-pub` | 347 نجح، 0 فشل (يشمل `approvals_page_lite_test.dart`: 16) |
| `mobile_pos` | `flutter test --no-pub` | 430 نجح، 3 متخطى، 0 فشل (يشمل `edition_error_test.dart`: 4) |
| `mobile_warehouse` | `flutter test --no-pub` | 1 فشل **قائم قبل عملي**: `domain_errors_test.dart` يجد الرمز `cost_required` في `lib/services/api/m1_wh/wh_voucher_service.dart:101` (HEAD) بلا نص في التطبيق؛ لا علاقة له بعملي ولم يُصلح (خارج الملفات المأذونة وخارج المهمة). بعد إصلاح غير مرتبط يُتوقع نجاحه. اختباري الجديد `edition_error_test.dart` (4) نجح |
| `mobile` | `flutter test --no-pub` | 249 نجح، 1 متخطى، 0 فشل (يشمل `sync_screen_error_text_test.dart`: 9) |
| الجذر | `flutter test --no-pub test/structural` | 1222 نجح، 7 متخطى، 0 فشل |

- `dart analyze`: الحزمة و`mobile_admin` و`mobile_pos` و`mobile_warehouse` و`mobile` كلها «No issues found» (ظهر تنبيه info واحد في اختباري الجديد للمستودع فصحّحته). لم أقِس خط الأساس قبل العمل بتشغيل منفصل؛ لا مخالفات في أي ملف لم ألمسه.
- **الطفرات (SHA-256 قبل/بعد مطابق في كل مرة، الملف أُعيد كما كان):** (1) جعل الغياب ⇒ `lite` في `edition_info.dart`: اختبارات الحزمة فشلت. (2) عرض `error.code` بدل النص في `approvals_page.dart`: فشل اختبار الإدارة. (3) حذف شرط الإخفاء: فشل. (4) إعادة `($error)` في `sync_screen.dart`: فشل اختبار `mobile`. (5) حذف الرمز من قائمة `posErrorCode`: فشل. (6) حذفه من `kDomainCodes`: فشل. (الاختبارات كُتبت بعد الكود؛ الفشل أُثبت بالطفرات لا بتشغيل قبل الكود.)
- `verify_delivery.ps1` (بلا `-Fix`): `FAIL=0 WARN=1` (تحذير عمليات dart/flutter قائمة تخص غيري). في أول تشغيل سجّل 15 `FAIL` لانقلاب EOL لأن الشجرة بـCRLF (autocrlf) بينما blobs المستودع LF؛ حوّلتُ ملفاتي الخمسة عشر المعدَّلة إلى LF فصار `15 files changed, 96 insertions(+), 5 deletions(-)` ويطابق `git diff --ignore-cr-at-eol --numstat`. لم يُبلّغ عن مجلدات `mobile*/` أو `packages/` كخارج نطاق. (جرت الاختبارات قبل تحويل EOL وهو لا يغيّر السلوك؛ لم أُعد تشغيلها كلها بعده.)

## 5) الأثر على بقية النظام وما لم يتحقق

- إضافات فقط؛ مضيف أقدم أو أحدث يعمل. `CommandRejectCodes.all` صار 15 رمزاً (تُغطّيه حلقة الاختبار القائمة بنص مهذب).
- **المعتمد على دفعات المضيف الأخرى:** إخفاء فئات الإدارة لا يعمل فعلياً حتى يُضيف المضيف `edition` إلى لقطة `admin.devices` (دفعة د-… لدى lite3d)؛ بنية الحقل المتوقعة هي نفسها `{edition_effective, edition_blocked_modules}`.
- لم أختبر على هاتف حقيقي ولا مع مضيف حقيقي؛ كله بنُسخ وهمية. لا اختبار بصري/لقطات.
- تجهيز بيئي: نسخت `.dart_tool` لقراءةٍ فقط من `D:\PICPOS-ERP` (الحزمة والتطبيقات الأربعة والجذر)، وأضفت يدوياً مدخل `picpos_permissions` إلى `mobile/.dart_tool/package_config.json` المحلي المتجاهَل في git لأن ذلك الملف قديم (بدونه لا يُترجم `mobile`) ولم أستعمل `pub get`. لا `pubspec.lock` غير متعقَّب. لم أنسخ `sqlite3.dll`.

## الملفات

معدَّلة: الحزمة (`picpos_api_client.dart`, `api_error.dart`, `contracts.dart`, `device_lan_client.dart`, `wh_contracts.dart`, `admin_devices_snapshot.dart`)، `mobile_admin` (`admin_session.dart`, `approvals_page.dart`, `command_strings.dart`)، `mobile_pos` (`pos_session.dart`, `strings.dart`)، `mobile_warehouse` (`wh_session.dart`, `strings_errors.dart`)، `mobile/lib/screens/sync_screen.dart`، واختبار `command_envelope_test.dart`.
جديدة: `edition_info.dart`، `edition_info_test.dart`، `approvals_page_lite_test.dart`، `mobile_pos/test/edition_error_test.dart`، `mobile_warehouse/test/edition_error_test.dart`، `mobile/test/sync_screen_error_text_test.dart`.
