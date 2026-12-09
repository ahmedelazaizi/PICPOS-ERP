# تقرير: معنى المنح المشروط `cond:<code>` في كل طبقة (اختبارات توصيف)

الشجرة: `D:\PICPOS-lanes\sec-b` (فرع `lane/sec-b`، الأساس `fe61743d`). لم يُغيَّر أي كود إنتاجي (ولا `@visibleForTesting`). كل ما أُضيف ملفات اختبار جديدة + هذا التقرير.

## 0. الخلاصة

- **تصحيح لخريطة الإنفاذ (ج-1):** `roleHasPermission` يعيد true بمجرد وجود صف الدور بصرف النظر عن `grant_mode` (`lib/data/database/daos/permissions_dao.dart:117-131`)، فـ`userHasPermission` يعدّ المشروط ممنوحاً. وقائمة الأكواد التي يبنيها الحاسوب `getUserPermissionCodes` تحمل للمشروط **الكود نفسه وعلامة `cond:<code>` معاً** (`permissions_dao.dart:353-358, 385-389, 392-396`). هذا يغيّر قراءة الطبقات التي تفحص القائمة (السحابة والهاتف) عمّا افترضه التقرير.
- **المعنى المرجعي (المكتبي):** «ممنوح، لكن التنفيذ يتطلب موافقة مدير آخر (four-eyes) في كل مرة، وصاحب المنح المشروط لا يصلح موافقاً».
- **ثغرة مثبتة بالتشغيل:** مستخدم بمنح مشروط لـ`approve_journal` (أو `sales_return_approve` وبقية أوامر الإدارة) ينفّذ الأمر من تطبيق الإدارة عبر السحابة بلا موافقة مدير، بينما يحتاج موافقة على سطح المكتب وعلى LAN (انظر §3).
- **تصحيح لطبقة الكاشير المحمول:** مع القوائم الواقعية `[X, cond:X]` يعدّه تطبيق الكاشير **ممنوحاً كاملاً** (لا وسم موافقة)، وليس «غير ممنوح» كما ذكر التقرير؛ يعدّه غير ممنوح فقط إن وصلت `[cond:X]` وحدها وهي شكل لا يصدره الحاسوب.

## 1. الدوال الفعلية التي تقرر «هل لدى المستخدم X؟»

| الطبقة | الدالة | الملف:السطر |
|---|---|---|
| (أ) مكتبي | `AppDatabase.userHasPermission` (+`roleHasPermission`) | `permissions_dao.dart:~270-324`, `:117-131` |
| (أ) مكتبي | `getUserPermissionCodes` (يضيف علامات `cond:`) / `isConditionalIn` | `permissions_dao.dart:329-418`, `permission_codes.dart:884-891` |
| (أ) مكتبي | `userGrantMode` / `userHasUnconditionalPermission` | `permission_grant_mode.dart:24-84` |
| (أ) مكتبي | `ManagerApprovalRules.canApprove` | `manager_approval_rules.dart:12-25` |
| (أ) مكتبي | `canOpenScreen` / `isConditional` | `screen_access_resolver.dart:156-172` |
| (أ) مكتبي | `PermissionEnforcer.requireCode` (يستعمل `userHasPermission`) | `permission_enforcer.dart:81-111` |
| (أ) مكتبي | `PermissionGuard` (ودجت: المشروط ⇒ غلاف موافقة) | `permission_guard.dart:213-258` — قراءة لا تشغيل |
| (أ) ويب | `WebTablePolicy.allowedTables` (المشروط لا يكفي) | `web_table_policy.dart:404-420` — قراءة + اختبار قائم `test/core/permissions/web_table_policy_test.dart:117` لم أشغّله |
| (ب) LAN | `ApiUserCtx.requirePermission` | `api_user_context.dart:54-131` (الفرع `:102-108`) |
| (ج) منفّذ الأوامر | فحص `db.userHasPermission` | `admin_command_executor.dart:208-222` |
| (د) السحابة | `AdminUser.has` / `canRead` / `canUseApp`؛ و`admin_commands.dart:123` يستعمل `has` | `admin_service.dart:47, 149, 52`; `admin_commands.dart:123` |
| (هـ) كاشير | `_methodLabel` (وسم «طلب موافقة») | `mobile_pos/lib/screens/pos_payment_dialog.dart:51-56` |

الرمزان التمثيليان: مالي `approve_journal` (`accountingJournalApprove`، ليس ضمن `criticalFinancialOps`)، وغير مالي `pos_discount`. في المنفّذ استُعمل `sales_return_approve` كغير مالي لأن `pos_discount` ليس أمراً إدارياً؛ وفي الكاشير `pos_payment_credit` لأنه الرمز الذي تقرؤه الدالة.

## 2. جدول النتائج (المثبت بالتشغيل)

allowed = مسموح، denied = مرفوض، needsApproval = يحتاج موافقة مدير.

| الطبقة | كامل `X` | مشروط `cond:X` | بلا منح | الدليل (اختبار) |
|---|---|---|---|---|
| (أ) `userHasPermission` | allowed | **allowed** | denied | `test/unit/cond_grant_semantics_test.dart` «userHasPermission» |
| (أ) `userGrantMode` | `allow` | `conditional` | `none` | نفس الملف «userGrantMode / userHasUnconditionalPermission» |
| (أ) `userHasUnconditionalPermission` | true | **false (needsApproval)** | false | نفس الملف |
| (أ) قائمة الأكواد | `[X]` | `[X, cond:X]` | بلا X | «getUserPermissionCodes» |
| (أ) `ManagerApprovalRules.canApprove` (كموافِق) | allowed | **denied** | denied | «قاعدة الموافِق»؛ مدير النظام يوافق على غير الحرج حتى مع علامة مشروطة (`[system_admin, cond:X]` ⇒ allowed) |
| (أ) `canOpenScreen` | يفتح | يفتح + `isConditional=true` | لا يفتح | «فتح الشاشة»؛ علامة `cond:` وحدها لا تفتح |
| (أ) `PermissionEnforcer.requireCode` | allowed | **allowed (لا طلب موافقة)** | error (`PermissionDeniedException`) | «PermissionEnforcer.requireCode» |
| (ب) LAN POST/PUT/DELETE | allowed | **needsApproval** (403 + `code=approval_required`) | denied (403 `lacks permission`) | `test/unit/cond_grant_semantics_lan_test.dart` |
| (ب) LAN GET | allowed | allowed (بوّابة دخول) | denied | نفس الملف |
| (ب) LAN بلا جلسة | — | — | error 401 | نفس الملف |
| (ج) منفّذ الأوامر `journal.approve` | يمرّ البوّابة (`not_found` لأن القيد وهمي) | **يمرّ البوّابة بنفس النتيجة** | `rejected/permission_denied` | `test/integration_devices/cond_grant_semantics_executor_test.dart` |
| (ج) منفّذ `reject.sales_return_draft` | `done` والمسودّة `rejected` | **`done` والمسودّة `rejected` (بلا موافقة)** | `permission_denied`، المسودّة كما هي | نفس الملف |
| (د) السحابة `AdminUser.has` | allowed | **allowed** (للشكلين `[X,cond:X]` و`[cond:X]`) | denied | `server/test/cond_grant_semantics_test.dart` |
| (د) `canRead('approvals.journals')` / `canUseApp` | allowed | **allowed** | denied | نفس الملف |
| (د) إبطال الأجهزة في `syncUsers` (`admin_service.dart:240`) | — | — | — | **skip**: يحتاج PostgreSQL، انظر §6 |
| (هـ) كاشير `pos_payment_credit` | بلا وسم (allowed) | `[X,cond:X]` ⇒ **بلا وسم (يظهر كامل)**؛ `[cond:X]` وحدها ⇒ وسم موافقة | وسم موافقة (`[]`)؛ غياب القائمة ⇒ بلا وسم | `mobile_pos/test/cond_grant_semantics_test.dart` |

نتائج التشغيل: مكتبي 13 ناجحاً؛ LAN 5؛ منفّذ 6؛ سحابة 11 ناجحاً + 1 `skip`؛ كاشير 5.

## 3. تحليل عدم الاتساق بأمثلة ملموسة

**المثال الأساسي — مستخدم بمنح مشروط لـ`approve_journal`:**

| أين | النتيجة |
|---|---|
| الواجهة المكتبية (ودجت `PermissionGuard`) | يرى الزر ويُطلب موافقة مدير آخر (قراءة، `permission_guard.dart:220-237`) |
| LAN `POST` | 403 `approval_required` إلا بإثبات موافقة |
| الهاتف (تطبيق الإدارة ⇒ السحابة ⇒ منفّذ سطح المكتب) | **ينفَّذ بلا موافقة**: السحابة `has()` ⇒ true (`admin_service.dart:47`)، والمنفّذ `userHasPermission` ⇒ true (`admin_command_executor.dart:220`) |
| الموافِق (four-eyes) | لا يصلح موافقاً على غيره |
| الويب | المشروط لا يكفي (قراءة جداول) |

### ثغرات (مستخدم مشروط ينفّذ ما يحتاج موافقة في طبقة أخرى)

| # | الوصف | الخطورة | ملاحظات |
|---|---|---|---|
| ث-1 | أوامر الإدارة (`journal.approve/reject`، اعتماد مرتجعات مبيعات/مشتريات، إجازات، رواتب) تُنفَّذ لصاحب منح مشروط بلا موافقة مدير؛ مثبتة بالتشغيل على `journal.approve` (تمرّ البوّابة) و`reject.sales_return_draft` (تُنفَّذ فعلاً) | **عالية** | مخفِّفات: يتطلب `mobile_admin_access` وجهازاً موثوقاً وأمراً موقَّعاً، وللقيود فحص maker-checker (`JournalMakerCheckerException`). لم أختبر تلك المخفِّفات هنا |
| ث-2 | السحابة تعدّ `cond:X` وحدها كافية (`has`) مع أن الحاسوب لا يصدر هذا الشكل؛ أي أن السحابة أكثر تساهلاً من المصدر إن ظهر هذا الشكل | متوسطة | لا يتحقق اليوم لأن القائمة تحمل الكود دائماً |
| ث-3 | `PermissionEnforcer.requireCode` وكل مسار خدمات يستعمل `userHasPermission` يمرّ للمشروط؛ الأمان يعتمد على أن واجهة أو بوّابة LAN سبقته بجمع الموافقة | متوسطة | لم أحصِ المسارات التي تصل الخدمة دون الواجهة/LAN (غير مغطّى) |
| ث-4 | المنفّذ يفحص `userHasPermission` **دون `branchId`** (`:220`) ثم يفحص نطاق الفروع يدوياً (`:225-237`)؛ فارق بنيوي عن LAN | منخفضة | ملاحظة جانبية، لم تُختبر |
| ث-5 | كاشير الهاتف يعرض المشروط كمنح كامل، فيجرّب الكاشير ويتلقى 403 `approval_required` من المضيف؛ وغير الممنوح يحمل الوسم نفسه «طلب موافقة» (التباس بين المشروط وغير الممنوح) | منخفضة (تجربة استعمال؛ الخادم يفرض) | الإنفاذ سليم لأن LAN POST يرفض |

## 4. التوصية: المعنى الرسمي الموحَّد

ما يقرره الكود المكتبي (المرجع): تعليق `manager_approval_rules.dart:3-8` يقول إن الموافِق يملك الكود «منحاً غير مشروط» وإن صاحب المنح المشروطة «هو نفسُه يحتاج موافقةً»، فلا يصلح موافقاً لغيره؛ ومدير النظام يوافق إلا على `criticalFinancialOps`. و`permission_grant_mode.dart:1-14` يعرّف ثلاثة أنماط `none/allow/conditional`: `userHasPermission` يبقى «وجود الصف = ممنوح» (لفتح الشاشة)، و**بوّابة الإجراء** لا تعدّ المشروط ممنوحاً (`userHasUnconditionalPermission`). `permission_codes.dart:863-865` يعرّف `conditional`: «الصلاحية ممنوحة ويمرّ تنفيذها بموافقة مسؤول في كل مرة».

**المعنى الموحَّد المقترح للاعتماد:** `cond:X` = «يرى ويدخل (قراءة/فتح شاشة)، ولا ينفّذ الإجراء إلا بموافقة مدير آخر غير مشروط منحُه (four-eyes) في كل مرة، ولا يصلح موافقاً، ويُحسب غير ممنوح للويب». أي أن **الإجراء الذي يغيّر الحالة** يتطلب `allow` أو إثبات موافقة؛ **والقراءة/الدخول** تكفيها `allow` أو `conditional`.

### الإصلاحات المقترحة (لم تُنفَّذ)

1. **المنفّذ (ج) — الأولوية الأولى:** فحص أمر الإدارة (`:220`) عبر `userHasUnconditionalPermission`/`userGrantMode`؛ للمشروط إما `permission_denied` مؤقتاً أو رمز رفض جديد `approval_required` بعد إقرار بروتوكول الهاتف. مع تمرير الفرع كما في LAN.
2. **السحابة (د):** إضافة `AdminUser.mode(code)` تميّز `allow` عن `conditional` (بوجود `cond:X`)؛ `admin_commands.dart:123` يرفض (أو يعلّم «يحتاج موافقة») عند المشروط؛ وتبقى `canRead`/`canUseApp` تقبل المشروط (دخول/قراءة). وتوحيد معنى شرط `cond:` وحدها (إما رفضها أو توثيق أنها لا تصدر).
3. **الكاشير (هـ):** عرض وسم الموافقة عند وجود `cond:X` في `policy['permissions']` (لا عند غياب الكود فقط)، وتمييز «غير ممنوح» عن «يحتاج موافقة». الإنفاذ على المضيف سليم.
4. **المكتبي — خدمات (ث-3):** حصر المسارات التي تستدعي `requireCode`/`userHasPermission` للأفعال دون بوّابة موافقة وتحويل ما يلزم إلى `userHasUnconditionalPermission` أو تسجيل الاستثناء.
5. **LAN والويب والموافِق والشاشة:** مطابقة للمعنى المرجعي ولا تحتاج تغييراً.
6. **وثائق:** تصحيح ج-1 في `D:\qa\enforcement_map\gaps_report.md` (ما كتب عن الهاتف والكاشير) بعد اعتماد المعنى.

## 5. الملفات المضافة والتحقق

الملفات (كلها جديدة، LF، أول الملف تعليق «اختبار توصيف…»):
- `test/unit/cond_grant_semantics_test.dart` (أ)
- `test/unit/cond_grant_semantics_lan_test.dart` (ب)
- `test/integration_devices/cond_grant_semantics_executor_test.dart` (ج)
- `server/test/cond_grant_semantics_test.dart` (د)
- `mobile_pos/test/cond_grant_semantics_test.dart` (هـ)

ما شُغِّل فعلاً:
- `tool\qa\run_full_gate.ps1 -Target <ملف>` لكل ملف من الثلاثة المكتبية: exit=0.
- `run_full_gate.ps1 -Target test/structural`: exit=0 (`+1143 ~7: All other tests passed`).
- `dart test test/cond_grant_semantics_test.dart` في `server/`: ناجح (11 + 1 skip).
- `flutter test test/cond_grant_semantics_test.dart` في `mobile_pos/` (حزمة Flutter؛ استُعمل `flutter test` لا `dart test`): ناجح (5).
- `dart analyze lib`: 0 أخطاء (4 ملاحظات سابقة غير مرتبطة). `dart analyze test`: 0 أخطاء (336 ملاحظة سابقة، لا واحدة في ملفاتي).
- `verify_delivery.ps1` بلا `-Fix`: `FAIL=0 WARN=1` (تحذير: عمليات dart/flutter كانت لا تزال تعمل وقت الفحص؛ وأظهر سطر «1 file changed 184/184» بنهايات أسطر autocrlf-off ولم أجد ملفاً معدَّلاً عبر `git status` ولا `git diff --stat` بعده، فلم أُشغّل `-Fix`).

### اختبار الطفرات (mutation) — 3 طبقات

| الطبقة | التعديل المؤقت | النتيجة | استرجاع |
|---|---|---|---|
| السحابة | حذف `|| permissions.contains('cond:$code')` من `AdminUser.has` | سقط 4 اختبارات (`+7 ~1 -4`) | SHA-256 مطابق |
| المكتبي | `ManagerApprovalRules.canApprove`: استبدال `!isConditionalIn(...)` بـ`true` | سقط اختبار (`+12 -1`) | SHA-256 مطابق |
| LAN | بوّابة الإجراء `grantMode == allow` ⇒ `grantMode != 'none'` | سقط 2 (`+3 -2`) | SHA-256 مطابق |

بعدها `git status` يُظهر الملفات الخمسة الجديدة فقط.

## 6. ما لم يتحقق / قيود

- **سحابة `syncUsers` (`admin_service.dart:240`)**: اختبار `skip` بسبب حاجته إلى PostgreSQL (لم يُشغَّل PG). يلزم: harness PG على `127.0.0.1:55432` ثم دفع مستخدم بـ`[cond:mobile_admin_access]` وتأكيد عدم إبطال `admin_devices`. أي اختبار لمسار الأوامر الكامل في السحابة (`admin_commands.dart:123` داخل خدمة بقاعدة بيانات) غير مشغَّل؛ اختُبرت `has` النقية التي يستعملها.
- **`PermissionGuard` و`TableActionGate` و`WebTablePolicy`**: قراءة لا تشغيل من طرفي (للأخيرين اختبارات قائمة لم أشغّلها: `web_table_policy_test.dart`, `table_action_gate_test.dart`).
- **ث-1**: لم أتحقق من المخفِّفات (الجهاز الموثوق، maker-checker) بالتشغيل ضمن هذه المهمة، ولا من أن كل أنواع الأوامر العشرة تسلك المسار نفسه عملياً؛ اختُبر `journal.approve` و`reject.sales_return_draft`، وبقية الأنواع تمرّ بالسطر نفسه (`:220`).
- لم يُشغَّل `test/` كاملاً ولا `dart test` كاملاً في الحزم.
- تهيئة البيئة: `flutter pub get` في الجذر و`server/` و`mobile_pos/`، ونُسخ `sqlite3.dll` بقراءة فقط من `D:\PICPOS-ERP\build\...` إلى `build\` في الشجرة (ملفات غير متتبَّعة/مُتجاهَلة).
- الاختبارات تثبّت الحالي: أي إصلاح من §4 سيُسقط ما يخالفه عمداً (المنفّذ، السحابة، الكاشير) ويستلزم تحديثها بقرار موثّق.
