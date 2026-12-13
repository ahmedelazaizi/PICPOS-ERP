# تقرير LITE-1 — فرض الإصدار «لايت»

الشجرة: `D:\PICPOS-lanes\lite1` (فرع `lane/lite1`، من `a940f975`). بلا commit. `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (تحذير وحيد: عمليات flutter لعمّال آخرين). التغيير الفعلي: 16 ملفاً معدَّلاً (+86/−13) و9 ملفات جديدة.

## 1. التصميم المختصر

«الإصدار الفعلي» (`lib/core/edition/effective_edition.dart`) يُشتق عند القراءة، بالأولوية:
1. بناء داخلي كامل صريح (`FULL_BUILD` ⇒ `EntitlementSource.fullBuild`) ⇒ full.
2. ادّعاء ترخيص موقَّع متحقَّق منه ⇒ قيمة الادّعاء (`full` أو `lite`).
3. وإلا علامة البناء `Brand.defaultProfileCode` (PicPos = `lite`) ⇒ lite (تجربة/بلا ترخيص).

اختيار معالج التشغيل الأول لا يدخل في الاشتقاق. مفتاح الإعداد `edition_effective` (`lib/core/config/edition_effective_gate.dart`) مرآة يكتبها المضيف محلياً عند `startServer` (تهبط بالمزامنة)؛ **القرار لا يُقرأ منها** كي لا يفتح تعديلُ صفٍّ في القاعدة شيئاً. المفتاح ضمن `isEditionConfigSettingKey` ⇒ مرفوض في `POST /api/settings` (ومدقَّق كحرج)، وهو المسار الوحيد الصاعد للإعدادات من عميل.

## 2. بنود النطاق

### (أ) ف-1: الباقة قيد — يؤكد التعريف
- وجدتُ: `step_company.dart:22` يتيح «النظام الكامل»؛ `license_claims.dart:16` `kSupportedEditionsRc1 = {full}` (التعريف يذكر `lib/core/edition/license_claims.dart` وهو الصحيح؛ طلب المهمة ذكر `lib/core/licensing/` وهو غير موجود).
- غُيّر: الترخيص يقبل `lite` الآن (`license_claims.dart` سطر واحد، و`license_issue_args` يرث القائمة فيصدر مفتاح lite). `BusinessProfileNotifier` (`business_profile_provider.dart`) يثبّت الملف على `lite` في القراءة وفي `applyFromService` حين الإصدار الفعلي lite، فاختيار المعالج (`unified` أو غيره) لا يوسّع النطاق.
- **ملف مجمَّد غير معدَّل:** `lib/presentation/screens/first_run/steps/step_company.dart` ما زال يعرض «النظام الكامل». أثره الآن: يُخزَّن `business_profile=unified` لكن يُقرأ lite في بناء PicPos. المطلوب لاحقاً (بقرار): إخفاء الخيار في بناء lite أو حذفه من `first_run_packs.dart`.
- قبل/بعد: قبل، `business_profile=unified` يفتح كل الشاشات؛ بعد، يُقرأ lite.
- اختبارات: `test/security/edition_effective_setting_not_writable_test.dart` (القراءة الافتراضية، أولوية الترخيص/البناء، رفض POST /api/settings، المزامنة الهابطة، تدقيق الرفض، تجاهل اختيار المعالج). عُدّل `license_claims_test` (T3: `lite` لم يعد مرفوضاً + T3b) واختباران قديمان (`spec_b3_setup_wizard_cache_hardening_test`، `first_run_profile_roundtrip_test`) يثبّتان الإصدار full لأن موضوعهما مسار الكاملة.
- حدّ معروف: شاشة أدوات المطوّر (`developer_tools_screen.dart:57,498`) قد تبدّل الملف المخزَّن، لكنه يُثبَّت lite عند القراءة؛ والمنع على مستوى الخادم لا يتأثر.

### (ب) ف-5: حجب الخادم المضمَّن — يؤكد (لا شرط إصدار في المسارات)
- `lib/services/api/edition_route_gate.dart`: وسيط shelf واحد يُضاف إلى `Pipeline` في `network_service.dart` بعد المصادقة وقبل المسارات. في lite: `403` بجسم `{"error":"edition_not_enabled","code":"edition_not_enabled","module":<اسم>,"edition":"lite"}` **قبل فحص الصلاحية**، فمدير النظام أيضاً يُحجب؛ في full يمرّ كل شيء.
- المحجوب (وحدة ← مسارات): المحاسبة ← `POST/PUT/DELETE` على `/api/accounts` و`/api/cost_centers` و`/api/account-mappings` و`/api/commercial-papers`، وكل طرق `/api/accounting/*` و`/api/vouchers/*`؛ الأصول الثابتة ← `/api/fixed-assets*` و`/api/op-expenses`؛ التصنيع ← `/api/manufacturing*`؛ الموارد البشرية ← `/api/hr` `/api/employees` `/api/payroll` `/api/attendance` `/api/leaves` (وقائية: لا مسار مسجَّل حالياً)؛ الفوترة الإلكترونية ← `/api/einvoice` `/api/e-invoice(s)` (وقائية كذلك). وفي المعالج `postJournalEntry`: القيد اليدوي (`isAutoPosted=false`) يُرفض بـ`edition_not_enabled` في lite.
- **مفتوح عمداً (سباكة القيود التلقائية والمزامنة):** قراءة `/api/accounts` `/api/fiscal-years` `/api/accounting-periods` `/api/account-mappings` `/api/journals` `/api/commercial-papers` (يطلبها `SyncService`)، و`POST /api/journals` للقيد التلقائي الصاعد من جهاز عميل (`server_proxy_cash.submitJournalEntry`)، و`/api/expenses` و`/api/receipts`. المخاطرة المتبقية: عميل يدّعي `isAutoPosted=true` لقيد يدوي؛ التوصية: التحقق من `referenceType` مقابل قائمة مصادر تلقائية معروفة.
- `sync/pull`: في lite يُجاب الجدول المحجوب بـ`200` وقائمة فارغة وحقل `edition_not_enabled` (لا 403 كي لا تدخل حلقات إعادة محاولة العملاء، كنمط `kRetiredSyncTables`). الجداول: كل `hr_*` ومرفقاتها، `manufacturing_orders` `mfg_order_costs` `butchery_*`، الأصول والمصروفات التشغيلية، `e_invoice_*`، `bank_*`، `commercial_papers` `cheque_books`، `sod_*` `compliance_checks`.
- **متروكة عمداً (تكسر العميل لو حُجبت):** `employees` (مفتاح أجنبي لـ`table_orders` وتحمل `salary`)، `journal_entries` (إصلاح القيود المفقودة على العميل يولّد قيوداً مكرَّرة إن لم يسحبها)، `accounts` `fiscal_years` `accounting_periods` `cost_centers`، و`bill_of_materials`/`bom_components`. توصية: سحب `employees` مع حذف عمود الراتب عند الإرسال (يحتاج تغييراً في خادم/مخطط خارج الدفعة).
- **تعارض مع التعريف يلزم قرار (ف-10):** التعريف §2-أ يُبقي «التصنيع» في قائمة lite، وطلب المهمة يحجب `/api/manufacturing`. نفّذتُ الحجب؛ فشاشة التصنيع تبقى ظاهرة في واجهة lite وترفض الخادم (جهاز عميل). لم أمسّ `screen_registry`.
- الاختبارات: `test/unit/edition_route_gate_test.dart` (وحدة⇒403 باسمها، البيع/المشتريات/المخزون/الخزينة/الوردية/التقارير تمرّ، full يمرّ، تسريب الجداول، مطابقة البادئة).
- لم يُمسّ `server/` ولا `mobile*/` (ف-12 أدناه).

### (ج) ف-3: تسريبات الشاشات — يؤكد الأسطر المذكورة
- مزوّد واحد: `lib/core/edition/edition_features.dart` (`isLiteEdition()` و`editionAllows(EditionFeature)` و`isLiteEditionProvider`).
- (1) ربط الحسابات: `settings_picpos_sections_security.dart` (كتلة «ربط الحسابات» تُخفى).
- (2) تقرير القوائم المالية وتسوية ض.ق.م: لأن `reports_picpos_catalog_sales_inventory.dart` عند 30699 بايت (سقف 30720) لم أعدّله؛ أضفتُ مرشِّحاً في ملف جديد `reports_picpos_edition_filter.dart` (part) يُطبَّق على الكتالوج في `reports_picpos_screen.dart`.
- (3) بوّابة السنة المالية عند الإقلاع: `app_main_screen_lifecycle.dart` `checkFiscalYear` يعود مبكراً في lite.
- لم تُعدَّل أي ملفات مجمَّدة. مداخل أخرى غير مطلوبة وجدتُها وتبقى خارج النطاق: `lib/web/web_screen_registry.dart:127-132` (سجل شاشات الويب) يعرض شاشات محاسبية؛ لا أعرف إن كان مرشَّحاً بالإصدار.
- اختبارات: `test/widget/lite_edition_screen_entries_test.dart` (مرشّح التقارير في lite/full، المزوّد، وحارس مصدر للمدخلين الآخرين — **ليس** اختبار عرض ودجت كامل للإعدادات/الإقلاع).

### (د) ف-4: رسالة السنة المالية — يؤكد
- وجدتُ: `accounting_dao_reads.dart:108-117` يحجب البيع. وجدتُ أيضاً أن `database_startup.dart:992-1026` ينشئ السنة الحالية عند كل إقلاع (في كل الإصدارات) لكن لا شيء ينشئ السنة الجديدة لتطبيق يبقى مفتوحاً عبر رأس السنة.
- غُيّر: في lite يُنشئ `validateFinancialPeriod` سنة تاريخ العملية (1/1–31/12 مع فتراتها) تلقائياً إن لم توجد وكان التاريخ ضمن ±سنة من اليوم، وإلا يرفض برسالة «يرجى التواصل مع الدعم أو مسؤول النظام» بلا إحالة لشاشة. في full الرسالة والسلوك كما كانا. السنة المغلقة تبقى مرفوضة.
- لم أتحقق من «ربط الحسابات الافتراضي دائماً»: لم أتتبّع بذرة الربط بالتفصيل؛ اختبار البيع يمرّ بقيد متوازن على قاعدة اختبار جديدة فهو مؤشّر لا إثبات للتهيئة الأولى الحقيقية. **رسائل أخرى تحيل لشاشات مخفية لم تُصحَّح (خارج السطور المطلوبة):** `account_config_guard.dart:26`، `inventory_account_resolver.dart:96`، `purchase_dao.dart:486,696`، `treasury_shift_dao.dart:59`، `treasury_voucher_dao.dart:648`، `journal_entry_factory.dart:41`، `error_handler.dart:182`، `purchases_repository_impl.dart:606,1136`، `api_purchase_handler.dart:724`. توصية: أن تمرّ كلها عبر دالة رسالة واحدة تعرف الإصدار.
- اختبارات: `test/integration/lite_fiscal_year_autocreate_test.dart` — بيع في 1 يناير من السنة القادمة ينجح وتُنشأ السنة والفترات، قيد البيع تلقائي ومتوازن، تاريخ بعيد (2001) يُرفض برسالة الدعم، full يرفض بالرسالة القديمة ولا تنشأ سنة.

## 3. الطفرات (SHA-256 قبل/بعد مطابق بعد الاسترجاع في كل حالة)
| الطفرة | الملف | النتيجة |
|---|---|---|
| القراءة الافتراضية ⇒ full | `effective_edition.dart` | فشل 2 اختبار |
| إلغاء حجب المسار | `edition_route_gate.dart` | فشل |
| إلغاء حجب جداول sync | `edition_route_gate.dart` | فشل |
| تجاهل اختيار المعالج (إلغاء التثبيت) | `business_profile_provider.dart` | فشل |
| عدم إنشاء السنة | `accounting_dao_reads.dart` | فشل 2 |

## 4. التحقق المُشغَّل
- الاختبارات الجديدة + `license_claims_test`: 38 ناجحاً.
- `dart analyze lib`: 0 أخطاء (4 info سابقة، ليست من تغييري). `dart analyze test`: 0 أخطاء (349 info سابقة؛ ملفاتي الأربعة بلا ملاحظات).
- 276 ملف اختبار قائم يمسّ المنطقة (بحث بالمفاتيح المذكورة) في 4 دفعات: كلها ناجحة بعد إصلاح اختبارين سبّبتُ كسرهما (أعلاه) باستثناء: `test/unit/conditional_grant_gate_structure_test.dart` — يفشل بسبب `lib/services/api/server_delivery_guard.dart` (نداء `userHasPermission` غير مصنَّف) وهو ملف لم ألمسه، فالعطل سابق على عملي (لم أشغّله على الشجرة الرئيسية للمقارنة). وفشلا مهلة 30ث (`online_login_lifecycle_test`, `inventory_locations_v200_test`) في دفعة محمَّلة نجحا منفردين.
- `test/structural` كاملاً (3 دفعات): ناجح.
- لم أشغّل `build_runner` ولا `pubspec`. `flutter pub get` أنشأ `.dart_tool` فقط. لم تتغير `pubspec.lock` (غير ظاهرة في `git status`).

## 5. ما لم يُنفَّذ (قرار المالك لاحقاً) وتوصيتي
- ف-6 طباعة مطبخ البيع السريع (`picpos_pos_invoice_actions.dart:284-285`): توصية: تفعيلها لمطاعم الخدمة السريعة عند `industry_mode` مطعم/كافيه.
- ف-7 التوصيل مطفأ في ملف lite: توصية: إشعاله مع `industry_mode` مطعم.
- ف-8 الجرد الميداني (`fieldAudit`) متقاعد: قرار: إعادة إدراجه في lite أو الاعتماد على «تسوية الجرد» في الأرصدة.
- ف-9 شاشة الأدوار خارج lite: توصية: إدراج «الأدوار والصلاحيات» (وهي في `FROZEN_KEEP`: `enhanced_role_management_screen.dart`، يلزم قرار تعديل).
- ف-10 التصنيع/«الأداء المالي»/عروض الأسعار: ما زالت في نطاق lite (انظر تعارض التصنيع أعلاه)؛ توصية: إخراج الثلاثة من `lite` في `screen_registry` مع حجب عروض الأسعار في الخادم.
- ف-11 النادل يُختار من موظفي الموارد البشرية (`table_order_dialogs.dart:68,137`): توصية: مصدر نُدُل من جدول المستخدمين في lite.
- ف-12 تطبيقات الهاتف لا تعرف الإصدار (`mobile*/`، `server/` لم تُمسّ): توصية: تمرير `edition_effective` في استجابة `auth/session` وإخفاء اعتماد الرواتب/الإجازات في تطبيق الإدارة.
- ملفات مجمَّدة لم تُعدَّل: `step_company.dart` (خيار «النظام الكامل»)، وأي مدخل تحت `lib/presentation/screens/**`.
- المثبّت والتوقيع والتحديث التلقائي: خارج الدفعة؛ توصية: لا نشر قبل اعتماد مستقل (قرار الشركة).
- الفوترة الإلكترونية: وحدة اختيارية لكل عميل (قرار المالك)؛ لم تُلمس أكثر من حجب مسارات وقائية بالاسم.

## 6. ما لم يتحقق
- لم أشغّل تطبيقاً فعلياً ولا خادماً حياً بـ`startServer` (الوسيط مُختبَر عبر `Pipeline` منفصل، وسطر الربط في `network_service.dart` مُراجَع بالقراءة وكل اختبارات `network_service*` الموجودة نجحت).
- لم أتحقق بعد من أن نهاية بناء PicPos بلا `FULL_BUILD` تعمل lite فعلياً في بناء حقيقي (الاختبارات تضبط `debugOverride` أو تعتمد القيمة الافتراضية للتجربة).
- تغيير الترخيص إلى lite غير مجرَّب مع خدمة التفعيل `license_service` الحقيقية (فحصتُ التحليل وحدة فقط).
- كل اختباري الإعدادات/الإقلاع للودجت: حارس مصدر لا عرض فعلي.
