# تقرير الموجة ع-1: قلب افتراض العلامة إلى picpos وبوابة واحدة

التاريخ: 2026-12-02. المنفِّذ: Avalon. النطاق: ع-1 فقط (ع-2..ع-6 لم تُفعل عمداً).
خط الأساس (ع-0): بوابة `-Brand picpos` الكاملة على الرأس: 19,132 ناجحاً، 0 فاشل (`D:\qa\logs\full_gate_picpos_20261202_165418.log`).

## 1. ما غُيِّر ملفاً ملفاً

| الملف | التغيير |
|---|---|
| `lib/core/config/brand.dart` | `defaultValue: 'uralcash'` ← `'picpos'`؛ تعليق الافتراض محدَّث؛ تعليق «الملح حرفي» استُبدل بالحقيقة (الثوابت صارت مقنّعة في `legacy_identifiers.dart`، وهي من ع-4)؛ إشارة `brand_isolation_test` في تعليق `defaultProfileCode` صارت `brand_picpos_test`. بقي `isUralCash` و`isPicPos` و`isKnown` و`assertKnownBrand` كما هي. |
| `tool/qa/run_full_gate.ps1` | حُذف معامل `-Brand` وفرعا `picpos`/`default-only`؛ البوابة تشغّل `flutter test <Target>` مرة واحدة **بلا** `--dart-define` (تختبر الافتراض الحقيقي). اسم السجل `full_gate_picpos_<stamp>.log` (+`.exit`) بقي بالبادئة نفسها. لم يُمسّ: قفل Flutter، `with_sqlcipher.ps1`، بيئة `TEST_DB_*`، `-Target`، الكتابة في `D:\qa\logs`. (الملف غير متعقَّب في git فلا يظهر في diff.) |
| `.agents/qa/full_gate_howto.md` | الأمر الجديد، وإلغاء قسم الوسم. |
| `dart_test.yaml` | حُذف وسم `default-brand` وتعليقه. لا `exclude` آخر مرتبط به. |
| `.github/workflows/ci.yml` | خطوة `brand_picpos_test` صارت بلا `--dart-define` (تحرس الافتراض نفسه). لم يُغيَّر أي خط `flutter test` آخر. بقي `--dart-define=APP_BRAND=picpos` في مسار بناء المثبّت (ع-5) وهو ما يتحقق منه `brand_artifact_guard_test`. |
| `scripts/gate.sh` | ملاحظة تحديث تحت تعليق تاريخي يقول إن الافتراض uralcash. لا يوجد في `:492-513` ذكر لـ `-Brand` ولا لـ `default`؛ لا منطق تغيّر. (`:504` يذكر قاعدة `uralcash` على خادم PG: وصف بيانات خادم، ليس البوابة، فلم يُمسّ.) |
| `test/unit/brand_isolation_test.dart` | **حُذف** بعد دمج ما يلزم في `brand_picpos_test.dart` (انظر §2). |
| `test/unit/brand_picpos_test.dart` | رُفع `skip` على مستوى المجموعة؛ أُضيفت مجموعتا «الأسماء الظاهرة» و«عزل ملف الداتابيز» بقيم PicPos؛ تعليقات قديمة («البوابة على uralcash») صُحِّحت. |
| `test/unit/finance_performance_screen_wiring_test.dart` | حالة `default-brand` استُبدلت بنظيرها الإيجابي لـPicPos (انظر §2). |
| `test/unit/accounting_groups_layout_test.dart` | رُفع `skip: !Brand.isPicPos` عن المجموعتين ١ و٢؛ حُذفت المجموعة ١ب (UralCash)؛ حُذف استيراد `brand.dart` غير المستعمل. |
| `test/widget/searchable_dropdown_brand_theme_test.dart` | **حُذف** (اختبار واحد `skip: !Brand.isUralCash`، لا غير). |
| `test/unit/picpos_fixed_assets_reps_groups_test.dart` | رُفع `skip: picposOnly` وحُذف ثابتها. |
| `test/unit/picpos_sales_purchases_menu_test.dart` | كذلك. |
| `test/widget/pos_picpos_dark_contrast_test.dart` | رُفع `skip` عن «شريط الأعلى»؛ حُذف الاستيراد غير المستعمل. |
| `test/widget/screens_contrast_audit_test.dart` | رُفع `skip: s.picposOnly && !Brand.isPicPos`؛ حُذف الاستيراد غير المستعمل. |

## 2. الحالات الثماني عشرة حالةً حالة

مصدر المعالجة: `three_systems_foundation.md` §1-هـ.

### `brand_isolation_test.dart` (17 حالة؛ الملف كله بوسم `default-brand`)

| السطور | الحالة | ما فُعل | النظير / الدليل |
|---|---|---|---|
| 30-35 | الافتراض يقع على uralcash | تُحوَّل: `Brand.id == 'picpos'` | `brand_picpos_test` أول حالة (كانت تتطلب `--dart-define`، تعمل الآن بلا) |
| 37-48 | أسماء وأصول ومسارات UralCash | نظيرها PicPos قائم | `brand_picpos_test`: `Brand.name/nameAr/logoAsset/dbPrefix/dataFolderName/pgIdentifier/backupFolderName/documentCompanyFallback` |
| 50-52 | `assertKnownBrand` | قائم | `brand_picpos_test` أول حالة |
| 54-61 | بروفايل UralCash فارغ | نظيره قائم | `brand_picpos_test` «نطاق المنتج»: `defaultProfileCode == 'lite'` |
| 63-74 | الثيم | نظيره قائم | `brand_picpos_test`: `AppTheme.designLanguage == 'picpos'` |
| 80-117 | الأسماء الظاهرة (3 حالات) | **حُوِّلت** إلى قيم PicPos | مجموعة «الأسماء الظاهرة — انحدار» الجديدة في `brand_picpos_test` |
| 120-154 | أسماء ملفات القواعد السبعة (4 حالات) | **حُوِّلت ولم تُضعَف** إلى `picpos_unified.db` … `picpos_commercial.db` حرفياً | مجموعة «عزل ملف الداتابيز» الجديدة. القائمة السباعية حرفية (`databaseFileNameFor` لكل flavor)، وتغطية كل `AppFlavor.values`، وفرادة الأسماء، والدالة الحية `getDatabaseFileName()`. وأبقيتُ تأكيد `startsWith('picpos_')` و`picpos_unified.db` القديمين. |
| 156-206 | سلوك القائمة القديمة (5 حالات) | **حُذفت** | النظير: `brand_picpos_test`: المداخل المتقاعدة تختفي؛ الأطراف ← عملاء/موردون؛ رأسا المالية وترتيب `accounting`; «التوزيع» القديمة تُخفى و`repDistribution` يظهر. |

### `finance_performance_screen_wiring_test.dart:92-99` (حالة واحدة)

حالة «UralCash لا يُظهر المدخل 88 ولا يضعه في نطاقه» **حُذفت** واستُبدلت بنظيرها: `navItemVisibleForBrand(88)` صحيح و`ScreenRegistry.forProfile(unified)` يحوي `financePerformance`. لم أجد قبلها نظيراً إيجابياً لـPicPos في الاختبارات (بحث `financePerformance` و`withPicposFinancePerformance` أعطى هذا الملف فقط)، فأضفته بدل الاكتفاء بالحذف.

## 3. الحالات المشروطة (UralCash فقط وPicPos فقط)

- `accounting_groups_layout_test.dart`: المجموعة ١ب (`skip: Brand.isPicPos`) حُذفت. المجموعتان ١ و٢ (`skip: !Brand.isPicPos`) رُفع شرطهما.
- `searchable_dropdown_brand_theme_test.dart`: حُذف الملف. **فقدان تغطية معلَن:** لم أجد اختباراً لتباين ألوان `SearchableDropdown` في ثيم PicPos (الاختبار الوحيد الآخر الذي يستعمل `SearchableDropdown` هو `pos_picpos/picpos_ui_fix_dialogs_format_test`، ولم أقرأه لأحكم أنه يقيس الثيم). لم أنشئ بديلاً لأن قيم PicPos المرجعية غير محسومة.
- PicPos فقط (رُفع الشرط، الاختبار بقي): `brand_picpos_test`، `picpos_fixed_assets_reps_groups_test`، `picpos_sales_purchases_menu_test`، `pos_picpos_dark_contrast_test` («شريط الأعلى»)، `screens_contrast_audit_test` (سطحان موسومان `picposOnly`، منهما «الأداء المالي»؛ بقي الحقل في الصنف دون قراءة). بحث `skip:.*isPicPos|isUralCash` بعد التعديل لا يرجع شرطاً مرتبطاً بالعلامة في `test/`.

## 4. ما انكشف من إخفاقات

**لا شيء.** كل ما شُغِّل نجح بعد القلب، ولم يُسجَّل عيب جديد (سجل العيوب `defects_register.md` لم يُمسّ؛ آخر رقم بقي DEFECT-187).

تفسير: بوابة ع-0 (`-Brand picpos -x default-brand`) كانت تشغّل كل شيء ما عدا الحالات الـ18 الموسومة؛ والقلب لا يغيّر قيمة `Brand.id` الفعلية في ذلك التشغيل. فالجديد الوحيد هو (أ) ما كان يُتخطّى بشرط علامة وصار يعمل، (ب) الحالات المحوَّلة. وكلاهما شُغِّل ونجح. **لم أشغّل الجولة الكاملة** (بحسب التعليمات)، فأي إخفاق في ملف لم ألمسه ولم أشغّله غير مقاس هنا؛ منطقياً لا يُتوقع لأن قيمة `Brand.id` لم تتغير عن ع-0، وبوابتك الكاملة هي الحَكَم.

## 5. ما لم يُفعل عمداً

- ع-2: لم تُطوَ فروع `Brand.isPicPos` (72 في الاختبارات، 119 في `lib/`)، ولم يُحذف `isUralCash`/`isPicPos`/`isKnown`/`assertKnownBrand`. تبقى فروع `else` ميتة (مثلاً مجموعة «UralCash: بلا تغيير» في `picpos_fixed_assets_reps_groups_test` و`picpos_sales_purchases_menu_test` تعود مبكراً بـ`if (Brand.isPicPos) return;` فتنجح فارغة).
- ع-3: لا حذف شاشات ولا كود ميت. ع-4: `legacy_identifiers` واختباراه لم يُمسّا. ع-5: المثبّت والأصول وبناء `APP_BRAND=picpos` في CI لم يُمسّا. ع-6: لا حارس.
- تعليقات `lib/` التي تذكر `brand_isolation_test` المحذوف (`app_flavor.dart:32`، `db_paths.dart:17`، `auth_providers.dart:967,1002`) لم تُحدَّث (خارج ع-1؛ تعليقات فقط).
- لا Drift ولا `database.dart` ولا `*.g.dart` ولا ترحيل ولا build_runner. لا commit. لم تُنهَ أي عملية dart.

## 6. التحقق

كل أمر بصيغة `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target <هدف>` (الصيغة الجديدة، بعد تعديل السكربت) من `D:\PICPOS-ERP`:

| الهدف | النتيجة |
|---|---|
| `test/structural` (كامل) | 969 ناجحاً، All tests passed، exit=0 (`full_gate_picpos_20261202_183549.log`) |
| `test/unit/brand_picpos_test.dart` | 20 ناجحاً |
| `test/unit/finance_performance_screen_wiring_test.dart` | 10 ناجحة |
| `test/unit/accounting_groups_layout_test.dart` | 15 ناجحة |
| `test/unit/picpos_fixed_assets_reps_groups_test.dart` (رُفع skip) | 16 ناجحة |
| `test/unit/picpos_sales_purchases_menu_test.dart` (رُفع skip) | 16 ناجحة |
| `test/widget/pos_picpos_dark_contrast_test.dart` (رُفع skip) | 7 ناجحة |
| `test/widget/screens_contrast_audit_test.dart` (رُفع skip) | 36 ناجحة |
| اختبارات مجاورة للتأكد: `test/static/distribution_signing_guard_test.dart` (22)، `picpos_lite_kitchen_policy_test` (5)، `picpos_bookings_retired_surfaces_test` (22)، `pos_layout_policy_test` (9)، `sidebar_owner_layout_test` (16) | كلها ناجحة |
| `dart analyze lib` | 0 أخطاء، 0 تحذيرات (3 info موجودة سلفاً) |
| `dart analyze test` | 0 أخطاء، 0 تحذيرات (336 info؛ لا بند في الملفات التي عدّلتها) |

نهايات الأسطر: كل ملف عدّلته حافظ على نمطه (CRLF في النسخة العاملة حيث كان، LF حيث كان)؛ عدد CR = عدد LF في كل ملف CRLF. الفهرس يحمل LF والنسخة العاملة CRLF لجزء من الملفات (`autocrlf=true`)، فلذلك `git -c core.autocrlf=false diff --numstat` يُظهر ملفات CRLF كلها مختلفة (مثلاً 520/518 لـ`scripts/gate.sh`)؛ وبـ`git diff --numstat` العادي الأرقام الفعلية صغيرة (مثلاً 3/1 لـ`gate.sh`، 0/3 لـ`dart_test.yaml`). لم أستعمل أي كتابة PowerShell على ملف موجود.

لم يتحقق: بوابة كاملة (أنت)، CI (لم يُشغَّل)، `scripts/gate.sh` (لم يُشغَّل)، تأثير `flutter run` بلا معاملات يدوياً، وعدد حالات `skip` المتبقية غير المرتبطة بالعلامة.

ملفات أخرى عدّلتُ تعليقاتها: `test/tool/synthetic_db_dates_test.dart` (سطر التشغيل بلا `-Brand`)، `tool/synthetic_db/sd_world.dart` (تعليق).
