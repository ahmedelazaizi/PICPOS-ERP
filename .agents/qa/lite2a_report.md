# LITE-2a — تقرير (نطاق معدَّل بقرار المالك)

قرار المالك: «التصنيع هنحتاجه في المطاعم، والعروض هنحتاجها في السوبر ماركت، يعني هنحتاج في اللايت دول برضو».

## ما غُيّر
- `lib/core/navigation/screen_registry.dart`: أُضيفت `ScreenId.rolesAndPermissions` إلى `lite` (لم تكن في `HEAD`)؛ `liteExcluded = {financePerformance}` يُرشَّح بعد التحويلات في `forProfile` لـ`BusinessProfile.lite` فقط؛ `manufacturing` باقية في `lite` كما في `HEAD`؛ لا ترشيح لـ`quotations`.
- `lib/services/api/edition_route_gate.dart`: رُفع حجب التصنيع (ثابت `EditionModule.manufacturing`، قاعدة `/api/manufacturing`، جداول `manufacturing_orders`/`mfg_order_costs`/`butchery_*` من `kLiteBlockedSyncTables`). بقيت الحسابات والأصول الثابتة والموارد البشرية والفوترة الإلكترونية. لا حجب لعروض الأسعار.
- `test/unit/edition_route_gate_test.dart` و`test/widget/lite_edition_screen_entries_test.dart`: موسَّعان (لا ملف جديد).

## ما أُلغي من عمل العامل السابق
- أُعيد `sales_invoice_dialogs.dart` و`sales_invoices_picpos_screen.dart` إلى `HEAD` (`git checkout HEAD --`).
- أُعيد `screen_registry.dart` و`edition_route_gate.dart` والاختبار إلى `HEAD` ثم أُعيد تطبيق المطلوب فقط (سقط `liteExcluded` بثلاثة عناصر، وحجب العروض، وتكرار `rolesAndPermissions`).
- حُذف `sqlite3.dll` الشاذ في جذر الشجرة.

## الاختبارات (نُفِّذت فعلاً عبر `flutter_serial.ps1`)
- `edition_route_gate_test` (يثبت: `/api/manufacturing` و`/api/quotations` لا يُحجبان في lite، وجداول التصنيع/butchery والعروض تصل للمعالج في `sync/pull`؛ الحسابات والأصول والموارد البشرية والفوترة ما زالت 403/فارغة): نجح.
- `lite_edition_screen_entries_test` (موسَّع): «الأداء المالي» غائب عن القائمة الجانبية وفهارس الشاشات المسموحة (مصدر البحث والرئيسية) في lite، التصنيع والعروض حاضران، والكاملة فيها الثلاثة؛ الأدوار في نطاق lite، و`canOpenScreen` يسمح لحامل `roles_manage` ويمنع غيره؛ حارس مصدر لبلاطة الإعدادات (`rolesManage`): نجح.
- المرتبطة (`quotations_screen_wiring`, `finance_performance_screen_wiring`, `picpos_restaurant_mode_screens`, `picpos_sales_purchases_menu`, `picpos_fixed_assets_reps_groups`, `brand_picpos`, `picpos_scale_plu`): 93 نجاح.
- `test/structural` كاملاً في تشغيلة واحدة: +1200 ~7 نجح.
- `dart analyze lib`: 4 info (قديمة)، 0 أخطاء. `dart analyze test`: 351 info، 0 error و0 warning (ملفاتي الأربعة بلا ملاحظات).
- المساعد: `dart run tool/gen_assistant_kb.dart` ثم `--check` ⇒ exit 0، ولم يتغير أي ملف مُتتبَّع (لا `signoffs.json` ولا بطاقة).
- الطفرات (استُعيد الملف وتطابق SHA-256): (أ) إعادة حجب `/api/manufacturing` ⇒ فشل اختباران في `edition_route_gate_test`؛ (ب) تفريغ `liteExcluded` ⇒ فشل اختباران في `lite_edition_screen_entries_test`.
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (بعد تحويل الملفات الأربعة إلى LF، إذ أعاد `git checkout` نهايات CRLF)؛ تحذير: عمليات dart/flutter أخرى كانت تعمل.

## تسرب «الأداء المالي»
لا مدخل متسرب في lite: القائمة والبحث والصفحة الرئيسية (`HomeFinanceLink` و`home_quick_actions`) كلها تمر عبر `AppConfig.allowedScreenIds` ← `ScreenRegistry.forProfile`. لم أشغّل واجهة فعلية.

## ما لم يتحقق / ملاحظات
- **لا مدخل تنقّل لشاشة الأدوار في أي نطاق**: لا `NavItemDef` ولا `AppScreen`/كتالوج بالفهرس 49؛ فإدخالها في سجل lite يجعلها جزءاً من النطاق (المساعد وفحوص النطاق) لكنها لا تظهر في القائمة الجانبية. المسار الفعلي للمستخدم: الإعدادات ← «مصفوفة الأدوار والصلاحيات» (محروسة بـ`rolesManage`، غير مقيَّدة بالإصدار). إضافة مدخل قائمة تحتاج `AppScreen` وكتالوج ومدخل `auth_providers.dart` (على سقف الحجم) — خارج التعليمات؛ بانتظار قرار.
- لم أختبر `test/widget` كاملاً (المرتبط فقط)، ولا خادماً فعلياً (اختبار البوابة وحدةً).
- بوابة تقييم المساعد والمراسي: داخل `test/structural` ونجحت؛ لم أشغّل حزمة `packages/picpos_assistant` منفصلة.
- توثيق: لا ملف `docs` يذكر حجب التصنيع (بحثت في `lib`/`test` فقط)؛ حُدّثت تعليقات `edition_route_gate.dart`.