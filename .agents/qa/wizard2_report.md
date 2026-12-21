# WIZ-2 (T2) — إطار المعالج: تقرير التسليم

**الشجرة:** `D:\PICPOS-lanes\wizard2` (فرع `lane/wizard2`، من `5f3e8d57`). لا commit ولا push ولا stash/reset/checkout.
**الحالة:** مكتمل ومشغَّل (انظر §4 للأرقام، و§5 لما لم يُشغَّل).

## 1. الخماسي

| # | البند | الخلاصة |
|---|---|---|
| 1 | المطلوب | إعادة بناء **إطار** المعالج بالنموذج A الهجين فوق العقد دون لمسه: ترويسة بالشعار، شريط جانبي 288 بالخطوات و«قراراتك حتى الآن»، عمود ملاحظات ≥ 1440، «التالي» مفعَّل دائماً مع الخطأ عند الحقل. |
| 2 | المنفَّذ | كل البنود 1–8 (§2). العقد لم يُلمس؛ لقطة العقد خضراء بلا تعديل مرجعها. |
| 3 | المشغَّل | 28 ملف اختبار `first_run*` كلها خضراء؛ `dart analyze lib` = 0 أخطاء؛ `gen_assistant_kb --check` خرج 0؛ `verify_delivery` FAIL=0؛ `test/structural` كله أخضر (1236 ناجح، 7 متجاوَزة)؛ الطفرة قُتلت. |
| 4 | لم يُشغَّل | §5. |
| 5 | الانحرافات/المخاطر | §6 (أهمها: رمز الفرع 3 أحرف لا 10، وتعديل صغير في `first_run_field.dart`، وتكرار مؤقت للملاحظات، وحذف سطر التفعيل من الخطوة 1 مؤجَّل). |

## 2. ما نُفّذ (بحسب بنود المهمة)

1. **ترويسة + شريط تقدّم:** `widgets/first_run_header.dart` — الشعار عبر `Brand.logoAsset` (`assets/brand/picpos/logo.png`، نفس ما يستعمله `login_screen`/`app_shell`)، «إعداد النسخة»، عنوان المسار، العدّاد (`first_run_step_counter` بصيغة `{p0} من {p1}` كما كان)، زر الدليل، وشريط تقدّم 2.5px (`first_run_progress`) ملتصق بالخط الشعري.
2. **الشريط الجانبي 288:** `widgets/first_run_rail.dart` (+ `first_run_stepper.dart` معاد بناؤه). الخطوات بمفاتيحها `first_run_step_<i>` كما هي (الخطوات بعد `maxStep` معطّلة). تحت كل خطوة قائمة صفحاتها الفرعية بمفاتيح `first_run_step_<i>_sub_<j>` (تُعرض فقط حين يزيد العدد على 1؛ الآن فارغة). بطاقة «قراراتك حتى الآن» (`first_run_decisions`: الطريقة/الباقة/العملة «لم تختر بعد» بلون التنبيه/المسؤول `admin`) تُقرأ من `FirstRunDraft` للقراءة فقط وتظهر الباقة والعملة حيث توجد خطوة الشركة والمسؤول حيث توجد خطوة المستخدمين؛ وسطر «يُحفظ تقدّمك تلقائيًا (بدون كلمات المرور)». الذيل يُخفى إن كان ارتفاع الشريط < 520 (125%/150% DPI).
   - `first_run_view_state.dart`: `firstRunSubPageProvider` (فهرس عرض فقط، لا يُحفظ، يعود إلى 0 مع كل خطوة) و`firstRunSubPageTitles/Count` (قائمة فارغة الآن؛ T3/T4 تملؤها).
3. **عمود الملاحظات:** `widgets/first_run_notes_column.dart` + `first_run_step_notes.dart` (`firstRunStepNotes(step, path)`). بجانب النموذج عند العرض ≥ 1440 (300 عرضاً، بمحاذاة العنوان) وتحته دون ذلك داخل نفس التمرير. كل النصوص من نصوص الكود والدليل الحالية (لا نص جديد).
4. **«التالي» مفعَّل دائماً:** `onPressed` لا يكون `null` إلا أثناء التنفيذ (`busy`). النقر على خطوة غير صالحة يستدعي `controller.next()`/`finish()` اللذين يعيدان `blocked` أصلاً (لم يُغيَّر المتحكّم). الخطأ يُربط بالحقل عبر:
   - `first_run_issue_fields.dart`: `kFirstRunIssueFieldKeys` (22 سبباً لحقل/عنصر ثابت) + `kFirstRunRowIssues` (9 أسباب تتبع صف فرع/مستخدم وتُحسب بـ`firstRunIssueFieldKey(issue, draft, secrets)` بإعادة تمرير حلقة التحقق) + `kFirstRunIssueNoField` (3 أسباب موثّقة بلا حقل: `currencyUnsupported`، `branchNotSelected`، `mirrorAdminRequired`).
   - `FirstRunFieldErrorScope` (InheritedWidget) يمرّر رسالة الخطأ بمفتاح الحقل، و`FirstRunField` يقرؤها حين لا يُمرَّر له `errorText` صريح — فتظهر **في كل الخطوات الحالية دون تعديل ملفاتها** (T3–T6 تستطيع تمرير `errorText` صريحاً متى شاءت).
   - التركيز: بعد رسم الإطار يُمرَّر إلى الحقل ويُركَّز (`focusFirstRunField`)؛ العناصر غير النصية (أزرار/بطاقات) تُمرَّر إليها الرؤية فقط.
   - `first_run_error` بقي يعرض النص العام لكنه الآن **في التذييل** فوق الأزرار؛ و`first_run_blocked_hint` بقي نص حالة في التذييل. `first_run_validation.dart` لم يُلمس.
   - Enter أثناء الكتابة ما زال لا يتقدّم والخطوة غير صالحة (لا يُظهر أخطاء قبل نقر «التالي»).
5. **المفاتيح:** كل المفاتيح الحالية محفوظة (`first_run_next/back/finish/step_counter/step_title/error/resume_banner/blocked_hint/progress/guide` وكل `first_run_*` في الخطوات). أُضيف: `first_run_logo`، `first_run_header_path`، `first_run_decisions`، `first_run_autosave_note`، `first_run_notes`، `first_run_step_<i>_sub_<j>`، `first_run_success_license_note`.
6. **سطر التفعيل:** أُضيف كبطاقة في `first_run_success_page.dart` (المفتاح `first_run_success_license_note`). **حذفه من الخطوة 1 (`step_mode.dart`، المفتاح `first_run_license_note`) مؤجَّل لدمج الفرعين** لأن الملف لعامل المرآة؛ حتى ذلك الحين يظهر السطر في الخطوة 1 وفي صفحة النجاح معاً.
7. **اقتراح رمز الفرع:** `first_run_branch_code_hint.dart` — `suggestBranchCode(String name, {int nextId = 1})` دالة خالصة بلا استيراد. **لم تُوصَل بأي حقل** (ملف T3 هو من يضعه عند حقل الاسم) ولا تُرسَل للمنطق ولا تغيّر `branchCode`.
8. **العقد:** لم يُلمس شيء من `lib/domain/models/first_run/**` ولا المتحكّم ولا مخزن المسودة ولا `first_run_finish*` ولا `first_run_ops/providers/facts` ولا `setup_wizard/**` ولا `services/setup/**`؛ ولا ملفات المرآة/التبويبات؛ ولا مخطط ولا هجرات ولا `*.g.dart` ولا pubspec.

مفاتيح ترجمة جديدة في `assets/i18n/en.json` (4، نهايات CRLF محفوظة): «قراراتك حتى الآن»، «لم تختر بعد»، «ملاحظات هذه الخطوة»، «يُحفظ تقدّمك تلقائيًا (بدون كلمات المرور)». كل باقي النصوص الجديدة استُعملت بصيغ موجودة أصلاً.

## 3. جدول الملفات

| الملف | الحالة | ملاحظة |
|---|---|---|
| `lib/presentation/screens/first_run/first_run_setup_screen.dart` | معدَّل | الإطار الجديد (LF) |
| `lib/presentation/screens/first_run/widgets/first_run_stepper.dart` | معدَّل | صفحات فرعية؛ `_Item` كما هو |
| `lib/presentation/screens/first_run/widgets/first_run_field.dart` | معدَّل (صغير) | يقرأ `FirstRunFieldErrorScope` إن لم يُمرَّر `errorText` |
| `lib/presentation/screens/first_run/first_run_success_page.dart` | معدَّل | بطاقة سطر التفعيل |
| `assets/i18n/en.json` | معدَّل | +4 مفاتيح (CRLF) |
| `lib/presentation/screens/first_run/first_run_view_state.dart` | جديد | فهرس صفحة فرعية (عرض فقط) |
| `lib/presentation/screens/first_run/first_run_step_notes.dart` | جديد | `firstRunStepNotes` |
| `lib/presentation/screens/first_run/first_run_issue_fields.dart` | جديد | الخريطة + النطاق + التركيز |
| `lib/presentation/screens/first_run/first_run_branch_code_hint.dart` | جديد | `suggestBranchCode` |
| `lib/presentation/screens/first_run/widgets/first_run_header.dart` | جديد | |
| `lib/presentation/screens/first_run/widgets/first_run_rail.dart` | جديد | الشريط + «قراراتك» |
| `lib/presentation/screens/first_run/widgets/first_run_notes_column.dart` | جديد | |
| `test/widget/first_run/first_run_frame_test.dart` | جديد | 12 اختباراً |
| `test/unit/first_run/first_run_branch_code_hint_test.dart` | جديد | 9 |
| `test/unit/first_run/first_run_issue_fields_test.dart` | جديد | 13 |
| `test/widget/first_run/first_run_acceptance_branch_offline_blocked_test.dart` | معدَّل | من `onPressed == null` إلى «النقر يُبقي ويُظهر `first_run_error`» |
| `test/widget/first_run/first_run_acceptance_hq_full_test.dart` | معدَّل | كذلك |
| `test/widget/first_run/first_run_currency_test.dart` | معدَّل | كذلك |
| `.agents/qa/wizard2_report.md` | جديد | هذا التقرير |

النهايات: المعدَّلة كلها `i/lf w/lf` (الفهرس LF)، و`en.json` `i/crlf w/crlf`، والجديدة LF. نُقل أولاً الملفات المعدَّلة من CRLF العمل إلى LF لأن `verify_delivery` أفشلها بـ«EOL flip» (7 ملفات)؛ أُعيد التحقق بعدها FAIL=0. لا BOM ولا أحرف تحكم (وُجد حرف FF واحد من هروب خاطئ في سكربتي فأُصلح).

## 4. نتائج التشغيل (الأوامر الفعلية)

- اختباراتي: `flutter test --no-pub --timeout=5m <ملف>` لكل ملف — `first_run_frame_test` 12/12، `first_run_branch_code_hint_test` 9/9، `first_run_issue_fields_test` 13/13.
- **كل ملف `.dart` تحت `test/` اسمه يحوي `first_run`** (28 ملفاً فيه `main`، ماعدا `pg_test/_pg_/http_e2e/integration_pg/first_run_mirror_steps_render_test`): **28/28 أخضر، 0 فشل** (السجلات في `D:\qa\wizard2_run\*.log` والملخص `summary.txt`). تشمل `first_run_contract_snapshot_test` (3/3، المرجع غير معدَّل)، `first_run_render_sweep_test` (26، ومنها 125%/150% DPI وعرض 700)، `first_run_server_render_sweep_test` (71)، `first_run_stepper_resume_test`، `first_run_components_test`، وتكاملات `test/integration/first_run_*` الأربعة.
- `dart analyze lib`: **0 أخطاء** (10 تنبيهات info/warning قديمة خارج `first_run`؛ لا واحد منها في ملفاتي). وتحليل `lib/.../first_run` + `test/widget/first_run` + `test/unit/first_run`: لا مشاكل في ملفاتي سوى info واحد في اختباري `prefer_const_declarations` (`first_run_issue_fields_test.dart:181`)؛ والآخر في `first_run_test_kit.dart` القديم.
- `dart run tool/gen_assistant_kb.dart --check`: خرج 0.
- `D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-lanes\wizard2 -Base 5f3e8d57 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` بلا `-Fix`: **FAIL=0 WARN=1** (WARN: عملية dart/flutter أخرى قيد التشغيل — من أشجار العاملين الآخرين). أول تشغيل كان FAIL=7 (انقلاب EOL) وصُحّح كما في §3.
- `flutter test --no-pub --timeout=5m test/structural` (مرة واحدة): **أخضر — 1236 ناجح، 7 متجاوَزة**، يشمل تغطية الترجمة وسقف حجم الملفات.
- **الطفرة (د):** في `first_run_setup_screen.dart` غُيّر `onPressed: s.busy ? null : …` إلى `(s.busy || issue != null) ? null : …` (أي «التالي» معطّل مجدداً عند عدم الصلاحية). النتيجة: `first_run_frame_test` فشل 3 اختبارات (`+9 -3`) و`first_run_currency_test` فشل 2 (`+1 -2`) — **الطفرة قُتلت**. استُعيد الملف بالبايتات، و`FileHash256` (دالة pwsh بهذا الاسم، تغلّف `Get-FileHash -Algorithm SHA256`) أكّدت التطابق: قبل = بعد = `3123BC11DAD32C1B8009B81D6ABED161CB357D396F595C61682433EC991752A7` (وقت الطفرة `F54EC693…5DD9`).

## 5. ما لم يُشغَّل

- ملفات الاستثناء المطلوبة: `first_run_mirror_steps_render_test` و`test/integration_pg/first_run_hq_pg_test.dart` (لا PostgreSQL).
- `first_run_server_kit.dart` و`first_run_test_kit.dart` (اسمهما يحوي `first_run` لكن لا `main` فيهما؛ مساعدان).
- التطبيق نفسه لم يُشغَّل؛ **لا فحص بصري ولا لقطات ذهبية** (لم تُطلب في T2). التحقق السلوكي كله بودجت اختبارات فقط، فلم تُقارن المظهر بلقطات `A_*.png` إلا بالقراءة.
- لم أُحدِّث `first_run_stepper_resume_test` و`first_run_render_sweep_test` لتشمل صفحات فرعية (لا صفحات فرعية بعد: T3/T4)؛ تحمل الاختبارات القائمة التحقق من عدم الفيض في الإطار الجديد (700، 910، 1093، 1366).
- `test/structural` شُغِّل مرة واحدة كما طُلب، وبعد تحويل EOL؛ لم أُعد تشغيل بقية الاختبارات بعد التحويل (تغيّر EOL فقط).

## 6. انحرافات ومخاطر وملاحظات للدمج

1. **رمز الفرع: 3 أحرف لا 10.** قاعدة التوليد الفعلية في `branches_dao.dart:125-140` (`insertBranchWithDefaultCode`) تحذف المسافات وتأخذ أوّل **3** أحرف كبيرة إن طابقت `^[A-Z0-9]{1,3}$` وإلا `B<id>`. اتبعتُ القاعدة الفعلية (مثلاً `Main Branch` ⇒ `MAI`، `الفرع الرئيسي` ⇒ `B1`)، وليس «حدّ 10 أحرف» الوارد في التكليف (10 هو حدّ العمود فقط). اختبار يربط الدالة بنص الـDAO حتى لا ينجرفا. الاقتراح `B1` تقدير (المعرّف الحقيقي لا يُعرف قبل الإدراج)؛ لذا الوسيط `nextId`.
2. **تعديل صغير خارج قائمة الملفات:** `widgets/first_run_field.dart` (T1) يقرأ الآن `FirstRunFieldErrorScope`. ضرورته: ربط الخطأ بالحقل في كل الخطوات دون لمس ملفات الخطوات (T3–T6/المرآة). السلوك القديم محفوظ حرفياً حين لا نطاق ولا `errorText` (`first_run_components_test` أخضر).
3. **عدد خطوات المقر:** الكود الحالي يعرض **6** للمقر أيضاً (`stepsFor(hq)`)، لا 7/8؛ 7/8 هي الصفحات بعد T3/T4.
4. **تكرار مؤقت:** عمود الملاحظات يعرض نصوص لا تزال داخل الخطوات (callouts)؛ تحذفها T6 من الخطوات. بنفس الأسلوب: سطر التفعيل يظهر في الخطوة 1 (`step_mode.dart`) وفي صفحة النجاح حتى الدمج مع فرع المرآة.
5. **عناصر الخطأ غير النصية:** بطاقتا العملة وقوائم الدور/النطاق/مدة الأوفلاين ليست `FirstRunField`؛ تتلقى التمرير فقط، وعلى T3/T4 تمرير `errorText` أو نغمة خطأ لها (المفاتيح جاهزة في الخريطة).
6. **الصفحات الفرعية:** الإطار يعرضها ويحمل فهرسها لكن **لم أربط «التالي/السابق» بها** (يحتاج تحققاً لكل صفحة تحدّده T3/T4)؛ حالياً صفحة واحدة لكل خطوة.
7. **العرض الأدنى للشريط 900px كما كان** (لا 1100 كما في ملاحظة التصميم) كي لا تتغير اختبارات 910×512.
8. `first_run_blocked_hint` و`first_run_error` يعرضان نصاً واحداً حين يوجد خطأ (مقصود بحسب التكليف: المفتاحان محفوظان).
9. إضافي: نفّذتُ `git add -N` عرضاً ثم أزلتُ مدخلاته بـ`git rm --cached` فقط (لا reset)؛ الفهرس نظيف (لا staged).
