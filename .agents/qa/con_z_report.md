# CON-Z: حجب «لايت» داخل الشاشات + شاشة ربط الأجهزة

## 1. ما تغيّر
**الجزء 1 (الدفعة 3):**
- `reports_picpos_edition_filter.dart`: يُحجب في «لايت» الآن `inv_gl_reconciliation` و`cust_reconciliation` و`tx_einvoice` (إضافةً إلى `an_financial` و`tx_vat_recon`)، و`br_performance` حين `FeatureKey.enterpriseBranches` مطفأة (`AppConfig.features.flag(...)`). «الكاملة» تعيد القائمة نفسها (`identical`). كذلك لُفَّ الكتالوج في الشريط الجانبي (`report_category_nav.dart`) وفي بحث التنقل (`app_shell.dart`) بالمرشِّح نفسه، وإلا ظهرت المداخل المحجوبة هناك.
- `settings_picpos_sections_security.dart` و`settings_picpos_screen.dart`: في «لايت» عنوان القسم «التكلفة والائتمان» (ووصفه وكلماته) بدل «المالية والمحاسبة»، وكتلة «الفوترة الإلكترونية» محجوبة، وقسم «شؤون الموظفين» لا يدخل القائمة. استُعمل `isLiteEdition()` القائم.
- `permission_code_list.dart` و`permissions_matrix_picpos.dart`: فهرس الصلاحيات ومصفوفة الأدوار يستثنيان في «لايت» رموز `accounting_` و`fixed_assets_` و`assets_` و`hr_` و`einvoice_` عبر ملف جديد `user_branch_permissions/widgets/lite_permission_filter.dart` (البادئات مشتقة من `kLiteBlockedModules` في بوابة الإصدار + `assets_` لأن رموز الأصول الثابتة الفعلية تبدأ به). لا رموز جديدة.
- `permissions_matrix_picpos.dart` تخطّى سقف `file_size_ratchet_test` بـ136 بايت، فنُقلت دالتا `permissionCategoryIcon/Tint` (خالصتان) إلى ملف جديد `permissions_matrix_style.dart` (123 سطراً) بلا تغيير سلوك.

**الجزء 2 (الدفعة 4):**
- `linked_devices_section.dart`: (أ) `generalPairedDevices` تستثني `pos` و`warehouse` من القائمة العامة؛ (ب) «إقران كاشير» يستدعي `LanPairingDialog.showServer(context, presetKind: 'pos', branchPrompt: …)` ولم يعد يصدر الرمز بنفسه؛ (د) `_appCard(body)` إلزامي وحُذف فرع `Text(tr('قريباً'))`.
- `lan_pairing_dialog.dart` + `lan_pairing_kind_dialog.dart`: معاملان اختياريان `presetKind` و`branchPrompt`؛ مع النوع المضبوط لا تظهر قائمة الأنواع، ويظهر عنوان «إقران كاشير» وسؤال الفرع؛ المتابعة (المحطة ثم الرمز) هي نفسها للمسار العام. `mirror_pairing_dialog.dart` لم يُلمس.
- (ج) ملف جديد `settings_picpos/widgets/linked_device_state.dart` (شارة «ملغى» وزر «إلغاء الربط» الموحَّدان) تستعمله الصفوف العامة وبطاقة الكاشير وبطاقة المخازن (`warehouse_devices_body.dart`): اختفى «مُلغى» وزر الأيقونة في المخازن.
- `assets/i18n/en.json`: 3 مفاتيح جديدة (عنوان/وصف/كلمات قسم «التكلفة والائتمان»).

**اختبارات (جديدة):** `test/widget/reports_lite_catalog_test.dart`، `test/unit/lite_permission_catalog_test.dart`، `test/widget/settings_picpos/lite_settings_sections_test.dart`، `test/widget/settings_picpos/linked_devices_single_owner_test.dart`، `test/structural/no_placeholder_text_in_presentation_test.dart`، `test/structural/con_z_mutation_test.dart`. **معدَّل:** `test/widget/i18n_all_screens_english_sweep_test.dart` (كان يشترط ظهور «المالية والمحاسبة» وتسوية المخزون في «لايت»: صار يطلب «التكلفة والائتمان»، ويفحص تسوية المخزون تحت «الكاملة»).

## 2. كيف
- الإصدار من الآلية القائمة فقط (`EffectiveEdition`/`isLiteEdition`/`editionAllows`، `FeatureKey.enterpriseBranches`)؛ لم أضف عنصراً إلى `EditionFeature` لأنه في `lib/core` خارج نطاقي.
- حارس «قريباً/قيد الإنشاء»: يمسح `tr('…')` في `lib/presentation/**`. وجد تشغيله الأول حالتين: `linked_devices_section.dart` (حُذفت) و`ef_documents_tab.dart` «ينتهي قريباً» (وصف حالة مستند لا وعد بميزة): استُثنيت بسبب مكتوب وبالنص الحرفي، والاستثناء الذي لا يطابق شيئاً يفشل.
- الطفرات (SHA-256 لنص الحراسة، والكاشف يفشل على الطفرة، ولا كتابة على القرص): `3891415459ba…7285` (مجموعة الحجب بدون `tx_einvoice` ⇒ يفشل)، `9a76f8e5bc9c…2bf` (إظهار pos في القائمة العامة ⇒ يفشل)، `4373ccf83b00…3c4d` (إزالة `pos` من أنواع البطاقات المستقلة ⇒ يفشل).
- ثبّتُّ مرساتي بطاقتَي المساعد دون لمس البطاقات: بقي «اقتران جهاز جديد» نصاً للزر (لم أغيّره إلى «إقران»)، وأعدتُ نص «اختر فرع الكاشير» ظاهراً في الحوار عبر `branchPrompt` من القسم نفسه.

## 3. التحقق (ما شُغّل فعلاً)
- **فشل أولاً:** استبدلتُ ملفات `lib`/`assets` المعدَّلة بنسخ `HEAD` مؤقتاً (نُسخت احتياطياً وأُعيدت بتطابق Hash ثم حُذف النسخ) وشغّلتُ الاختبارات الجديدة الست: فشلت 11 حالة + فشل تحميل `linked_devices_single_owner_test` (الدالة `generalPairedDevices` ومعامل `presetKind` غير موجودين). بعد التعديل: كلها تمر.
- نتيجة التشغيل الأخير الشامل (حجرة واحدة: اختباراتي + `test/widget/settings_picpos` + اختبارات التقارير/الصلاحيات/الربط ذات الصلة + `i18n_all_screens_english_sweep_test` + `test/structural` + `test/security`): **1921 نجاحاً، 7 متخطّاة، 0 فشل** (All tests passed). وبعد تحويل نهايات أسطر ملفاتي إلى LF أعدتُ تشغيل 110 اختباراً مفتاحياً (الجديدة + settings_picpos + المرساة + سقف الحجم + تغطية i18n): كلها نجحت.
- `dart analyze lib`: 6 ملاحظات (info) كلها في ملفات ليست لي، 0 أخطاء (`^\s+error` = 0).
- `dart run tool/gen_assistant_kb.dart --check`: خرج 0 (لم أمسّ `signoffs.json` ولا البطاقات).
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: يطابق ما سبق (14 ملفاً معدَّلاً + 10 جديدة بنهايات LF بلا CR ولا أحرف تحكم؛ كلها ≤ 250 سطراً؛ لا `dart format` على ملف قديم). `git -C D:\PICPOS-ERP status` لا يظهر شيئاً لي (فيه تعديلات أصحابها).
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conZ -Base 22370a26 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt`: FAIL=0 WARN=1 (التحذير: عمليات dart/flutter ليست لي). قبل تحويل النهايات كان FAIL=14 (ملفات العمل CRLF من الاستخراج مقابل LF في الفهرس)؛ حوّلتُ ملفاتي المعدَّلة الـ14 فقط إلى LF يدوياً دون -Fix.

## 4. ما لم يتحقق / ملاحظات
- لا هاتف حقيقي ولا فحص بصري؛ الحوار الموحَّد اختُبر حتى خطوة اختيار الفرع (زر `cd_pair` يلزمه سيرفر شبكة يعمل فلا يُضغط في الاختبار؛ اختُبر `showServer(presetKind: 'pos')` مباشرة، وحارس مصدر يثبت أن البطاقة تستدعيه ولا تُصدر رمزاً بنفسها). خطوة مشغِّل المحطة ثم إصدار الرمز لم تُجرَّب لأنها تحتاج `NetworkService` يعمل.
- الفشل المسبق (ليس مني): `test/unit/presentation_db_import_guard_test.dart` يشكو من `lib/presentation/shift_close_picpos/widgets/shift_recovery_dialog.dart` (يستورد قاعدة البيانات مباشرة) ولا أملك ذلك الملف؛ ظهر في تشغيلي الأول فقط (ليس ضمن ما طُلب تشغيله).
- قسم «تفعيل الفوترة الإلكترونية» لمدير النظام (`_buildEInvoiceActivationSection`) ما زال يظهر في «لايت»: لم يُذكر في المهمة وقراره موثَّق في الشيفرة (يبقى ظاهراً كي يمكن التفعيل). يحتاج قرار المالك.
- شاشات أخرى قد تعرض صلاحيات المحاسبة في «لايت» ولم تُلمس لأنها خارج الملفات المسماة أو مجمَّدة: `role_management_screen.dart` و`enhanced_role_management_screen.dart` و`role_list_panel.dart` (مجمَّدة في `FROZEN_KEEP.txt`). ما كان سيلزم فيها: تمرير رموز الصلاحيات على `isHiddenFromEdition(code)` قبل عرض القائمة.
- المنع في الواجهة فقط؛ الخادم يرفض أصلاً مسارات الوحدات في «لايت» (`EditionRouteGate`).
- `edition_features.dart` (lib/core) يتجاهل معاملَه (`editionAllows` تعيد `!isLite` لكل ميزة): استعملتُ `isLiteEdition()` حيث لا قيمة في تمييز ميزةٍ.

## 5. التسليم
- الفرع `lane/conZ` من `22370a26` بلا commit. التقرير: `.agents/qa/con_z_report.md`.
