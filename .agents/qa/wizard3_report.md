# WIZ-3 (T3 + T4 + ربط الصفحات الفرعية) — تقرير التسليم

**الشجرة:** `D:\PICPOS-lanes\wizard3` (فرع `lane/wizard3`، من `c167843f`). لا commit ولا push ولا stash/reset/checkout.
**الحالة:** مكتمل ومشغَّل (§4)؛ ما لم يُشغَّل في §5.

## 1. الخماسي

| # | البند | الخلاصة |
|---|---|---|
| 1 | المطلوب | ربط الصفحات الفرعية بإطار «التالي/السابق»؛ الشركة صفحتان؛ المستخدمون (مقرّ) صفحتان؛ تمرير العناوين للشريط الجانبي؛ العقد لا يُلمس. |
| 2 | المنفَّذ | §2. |
| 3 | المشغَّل | §4. |
| 4 | لم يُشغَّل | §5. |
| 5 | الانحرافات/المخاطر | §6. |

## 2. ما نُفّذ

1. **ربط «التالي/السابق»** (`first_run_setup_screen.dart`، الملف المشترك):
   - صفحة فرعية غير أخيرة وصالحة ⇒ الصفحة التالية دون تغيير `draft.step`؛ غير صالحة ⇒ تبقى ويظهر الخطأ بجانب الحقل (سببٌ فرعيٌّ عرضيٌّ في `firstRunSubPageIssueProvider`، لا يمسّ المتحكّم لأنّه عقد)؛ الأخيرة ⇒ `controller.next()`/`finish()` كما كان.
   - «السابق» يرجع لصفحة فرعية سابقة قبل الخطوة السابقة.
   - فشل التحقق الكامل بسبب صفحة سابقة (من «التالي» الأخيرة أو من «إنهاء» في المراجعة) ⇒ القفز إلى الصفحة المالكة ثم تركيز الحقل (مستمع واحد فيضمن أن التصفير عند تبدّل الخطوة يسبق القفز).
   - الفهرس الفرعي لا يُحفظ (مفاتيح المسودة المحفوظة لم تتغيّر، واختبار يثبته). Enter أثناء الكتابة يستعمل تحقق الصفحة الحالية.
   - الخطأ المعروض في التذييل/الحقل يُخفى إن كان لصفحة غير الحالية.
2. **`first_run_view_state.dart`:** `firstRunSubPageTitles` تُرجع العناوين الفعلية: الشركة (مستقل: «المنشأة والباقة»، مقرّ: «المنشأة والفروع» كما في النموذج A) ثم «العملة والضريبة»؛ المستخدمون (مقرّ فقط): «المسؤول وكلمة المطوّر» ثم «مستخدمو الفروع والأوفلاين». الباقي صفحة واحدة. لا نصوص ملاحظات مكرّرة.
3. **`first_run_subchecks.dart` (جديد):** `validateSubPage(step, path, index, draft, secrets)`؛ الأخيرة = `validateStep` الكامل؛ السابقة = `validateStep` على نسخة (الشركة: عملة JOD وسنة 2026 مفترضتان؛ المستخدمون: بلا صفوف ومدة أوفلاين صحيحة). لا منطق domain.
4. **`first_run_issue_fields.dart`:** `kFirstRunIssueSubPage` (كل قيم `FirstRunIssue` الـ35 لها صفحة مالكة) و`firstRunIssueSubPage(issue, step, path)` (مقصوصة لعدد الصفحات).
5. **T3 الشركة:** `step_company.dart` بمعامل `page`: 0 = الباقة + بيانات المنشأة + الفرع/المخزن (+ جدول الفروع للمقر)، 1 = `StepCompanyFinance` (العملة بالبطاقتين، الضريبة، الفوترة، السنة). كل الحقول والمفاتيح كما هي. نص مساعد «رمز مقترح: MAI» (`first_run_branch_code_suggestion`) من `suggestBranchCode` تحت صف اسم الفرع، **على الشاشة فقط** ويختفي إن كتب المستخدم رمزاً، ولا يغيّر `branchCode` ولا يُرسل للمنطق. بطاقتا العملة: حدّ أحمر + سطر الخطأ (`widgets/first_run_inline_error.dart`، جديد صغير).
6. **T4 المستخدمون:** `step_users_hq.dart` بمعامل `page` (0 = `StepUsersLocal`، 1 = مستخدمو الفروع + الأوفلاين). مدة الأوفلاين صارت بطاقات (`first_run_offline_days_<n>`، والغلاف يحمل المفتاح `first_run_offline_days`) مع سطر خطأ؛ قوائم الدور والنطاق تستقبل الخطأ عبر `InputDecoration.errorText` (إطار أحمر + سطر). المستقل صفحة واحدة (`StepUsersLocal` دون تغيير).
7. **الأخطاء بجانب الحقول:** كل `FirstRunField` بمفتاح يستقبل الخطأ عبر `FirstRunFieldErrorScope` (T2)؛ لم يُضف `errorText` صريحاً لأنه لا حقل بلا مفتاح يمكن أن يُنتج خطأً في هاتين الخطوتين (انظر §6.3).
8. **الترجمة:** 5 مفاتيح جديدة في `assets/i18n/en.json` (CRLF محفوظة، بلا BOM).
9. **العقد:** لم يُلمس شيء من `lib/domain/models/first_run/**`، `first_run_controller.dart`، `first_run_draft_store.dart`، `first_run_finish*.dart`، `first_run_ops.dart`، `first_run_providers.dart`، `first_run_facts.dart`، `setup_wizard/**`، `services/setup/**`، `first_run_validation.dart`، ولا ملفات العامل الآخر (`step_storage_*`، `step_prep`، `step_link`، `step_first_sync`، `step_account`، `step_review*`، `first_run_step_notes`). لا مخطط/هجرات/`database.dart`/`*.g.dart`/pubspec.

## 3. جدول الملفات

| الملف | الحالة |
|---|---|
| `lib/presentation/screens/first_run/first_run_setup_screen.dart` | معدَّل |
| `lib/presentation/screens/first_run/first_run_view_state.dart` | معدَّل |
| `lib/presentation/screens/first_run/first_run_issue_fields.dart` | معدَّل |
| `lib/presentation/screens/first_run/steps/step_company.dart` | معدَّل |
| `lib/presentation/screens/first_run/steps/step_company_finance.dart` | معدَّل |
| `lib/presentation/screens/first_run/steps/step_users_hq.dart` | معدَّل |
| `lib/presentation/screens/first_run/first_run_subchecks.dart` | جديد |
| `lib/presentation/screens/first_run/widgets/first_run_inline_error.dart` | جديد |
| `assets/i18n/en.json` | معدَّل (+5 مفاتيح، CRLF) |
| `test/widget/first_run/first_run_subpages_test.dart` | جديد (15 اختباراً) |
| `test/unit/first_run/first_run_subchecks_test.dart` | جديد (13) |
| `test/widget/first_run/first_run_test_kit.dart`، `first_run_server_kit.dart` | معدَّلان (عبور الصفحات الفرعية) |
| `first_run_acceptance_hq_full`، `first_run_acceptance_standalone_restaurant`، `first_run_company_name_roundtrip`، `first_run_currency`، `first_run_frame`، `first_run_standalone_flow`، `first_run_render_sweep` (تحت `test/widget/first_run/`) | معدَّلة |
| `.agents/qa/wizard3_report.md` | جديد |

`step_company_hq_branches.dart` و`step_users_local.dart` بلا تغيير في المحتوى (نُقلت نهاياتهما إلى LF فقط، ولا فرق في الفهرس).
النهايات: كل المعدَّل `i/lf w/lf` عدا `en.json` (`i/crlf w/crlf`)؛ الجديد LF؛ لا BOM ولا أحرف تحكم (فُحصت بالبايتات).

## 4. نتائج التشغيل


- اختباراتي: `first_run_subpages_test` 15/15، `first_run_subchecks_test` (وحدة) 13/13 — تغطي `validateSubPage` وخريطة issue→(حقل، صفحة) لكل قيم `FirstRunIssue` وربط الصفحة المالكة بما تُظهره `validateSubPage`.
- **كل ملف `.dart` تحت `test/` اسمه يحوي `first_run`** (عدا `pg_test`/`_pg_`/`http_e2e`/`integration_pg`/`first_run_server_kit`/`first_run_test_kit`): 31 ملفاً (يشمل `first_run_mirror_steps_render_test` والتكاملات الأربعة) — **31/31 أخضر، 0 فشل** (السجلات `D:\qa\wizard3_run\*.log`، الملخص `summary.txt`). منها `first_run_contract_snapshot_test` 3/3 بمرجعه دون تعديل، و`first_run_render_sweep_test` 66 (أُضيفت 40 حالة صفحات فرعية: مستقل/مقرّ × عربي/إنجليزي × فاتح/داكن × 1366/700)، و`first_run_server_render_sweep_test` 71.
- `dart analyze lib`: **0 أخطاء** (`^\s+error`). وتحليل `test/widget/first_run` و`test/unit/first_run`: info قديمان فقط (`first_run_issue_fields_test.dart:181` و`first_run_test_kit.dart:7`).
- `dart run tool/gen_assistant_kb.dart --check`: خرج 0.
- `D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-lanes\wizard3 -Base c167843f -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` بلا `-Fix`: **FAIL=0 WARN=0**.
- `flutter test --no-pub --timeout=5m test/structural` (مرة واحدة): **أخضر — 1237 ناجح، 7 متجاوَزة** (تغطية الترجمة وسقف الحجم والـi18n).
- **الطفرة:** في `first_run_setup_screen.dart` غُيّر شرط `if (sub < firstRunSubPageCount(d.currentStep, d.path) - 1) {` إلى `if (sub < 0) {` (أي «التالي» في الصفحة الأولى يقفز للخطوة التالية متجاوزاً الصفحة الفرعية). النتيجة: `first_run_subpages_test` فشل 2 اختبار (`+13 -2`: «التالي صالحة تنقل لـ«العملة والضريبة»…» و«العنوانان في الشريط…» للمقر) — **قُتلت**. (التشغيل الأول للطفرة قتل اختباراً واحداً فقط لأن عملة المسودة كانت فارغة فيقفز الإطار إلى صفحة العملة بالخطأ نفسه؛ قُوّي الاختبار بعملة صالحة فصار يقتلها.) التطابق بدالة `FileHash256` (غلاف `Get-FileHash -Algorithm SHA256`): قبل = بعد = `8C02F124F8E37A4A334536A526F1FEB37C23F83E62E2F70946F01E3B96D44C91` (وقت الطفرة `0BB85A1F…7972`).

## 5. ما لم يُشغَّل

- `first_run_hq_pg_test` (`test/integration_pg`) وكل ما اسمه `pg_test`/`_pg_`/`http_e2e` (لا PostgreSQL).
- ملفا المساعدة `first_run_server_kit.dart` و`first_run_test_kit.dart` (لا `main`) — يُشغَّلان ضمنياً عبر الاختبارات.
- التطبيق نفسه لم يُشغَّل؛ **لا فحص بصري ولا لقطات ذهبية** (لم تُطلب في T3/T4). المظهر لم يُقارَن بلقطات `A_*.png` إلا من الكود: التحقق السلوكي والفيض بودجت اختبارات فقط.
- لم أُضف `first_run_inline_error_test` منفصلاً؛ تغطية ظهور الخطأ عند الحقل في اختبارات الصفحات الفرعية و`first_run_frame_test` و`first_run_issue_fields_test`.

## 6. انحرافات ومخاطر وملاحظات

1. **عنوان صفحة الشركة الأولى في المقرّ «المنشأة والفروع»** (كما في النموذج A، لأن جدول الفروع فيها) لا «المنشأة والباقة»؛ المستقل «المنشأة والباقة».
2. **خطأ «التالي» الفرعي لا يمرّ بالمتحكّم** (عقد): الخطأ العرضي في `firstRunSubPageIssueProvider` ويُمسح عند أي تعديل في المسودة أو الأسرار أو تبدّل الصفحة؛ والتحقق الكامل في الصفحة الأخيرة يمرّ بالمتحكّم كما كان.
3. **`errorText` الصريح:** لم يُمرَّر صراحةً لحقول النصّ لأن `FirstRunField` يقرؤه أصلاً من `FirstRunFieldErrorScope` بمفتاحه وكل حقل يمكن أن يُنتج خطأً له مفتاح؛ الحقول بلا مفتاح (الهاتف، العنوان، الاسم الإنجليزي، الرقم الضريبي…) لا يصدر عنها خطأ. العناصر غير النصية: بطاقتا العملة (حدّ + سطر)، مدة الأوفلاين (سطر)، والدور/النطاق (`InputDecoration.errorText`).
4. **تعديل أدوات الاختبار المشتركة:** `first_run_test_kit.dart` (تمرير الصفحة الفرعية في `fillStandaloneUntilReview`، وحصر «سحبة» زر إضافة مستخدم بحالة قربه من حافة العرض لأنها كانت تُضيّع النقرة في الصفحة الأقصر) و`first_run_server_kit.dart` (جدول الفروع قبل العملة؛ «التالي» بين صفحتي المستخدمين).
5. **الاقتراح المرئي لرمز الفرع** يظهر ما دام حقل الرمز فارغاً: لـ«الفرع الرئيسي» العربي الافتراضي يظهر `B1` (قاعدة `BranchesDao`: الأسماء غير اللاتينية ⇒ `B<id>` والمعرّف الحقيقي غير معروف قبل الإدراج).
6. الشريط الجانبي يعرض الصفحات الفرعية لكنها غير قابلة للنقر (التنقل بـ«التالي/السابق» فقط)، والرجوع من الخطوة التالية إلى الشركة/المستخدمين يبدأ من الصفحة الأولى (الفهرس يعود 0 مع الخطوة بحسب المطلوب).
7. مدة الأوفلاين صارت بطاقات؛ المفتاح `first_run_offline_days` انتقل من `DropdownButton` إلى غلاف البطاقات (لا اختبار قائم كان يستعمله غير خريطة المفاتيح).