# CON-C: فشل تنفيذ أمر الإدارة البعيد يجب ألا يبقى صامتاً

الفرع `lane/conC` من `eb030e44`. لا commit ولا push. المنفِّذ: Avalon / فريق المطورين.

## 0) الاستثناء الفعلي الذي وُجد (البند 1)

أُعيدت الحالة في اختبار على SQLite: مسودة مرتجع مبيعات نقدي (D-1 بقيمة 100، `draft`)، ثم `approve.sales_return_draft` عبر `AdminCommandExecutor.execute` بأمر موقَّع.

- **(أ) وردية مفتوحة لكن لا خزنة نقدية فعّالة** (الحالة التي رجّحها التحليل) ترمي استثناء عاماً من الصنف `_Exception` في Dart:
  - النوع: `Exception` (من `dart:core`).
  - الرسالة: `لا توجد خزنة نقدية صالحة لصرف المرتجع. اضبط الخزائن من الإعدادات ← الخزينة (المرتجع لم يُحفظ).`
  - الموضع: `lib/data/repositories/returns_repository_impl.dart:540` داخل `processSalesReturn`، وبعد أن كتب الترحيل المخزون والقيد. استدعاؤه من `_apply` في `admin_command_executor.dart` (نحو :513).
  - قبل الإصلاح خرج الاستثناء من `execute` كما هو (اختبار أحمر: `Exception: لا توجد خزنة نقدية...`). المعاملة كلها رُجعت بما فيها سطر التدقيق، فيبتلعه العامل ويُعاد التسليم.
- **بلا وردية مفتوحة** يرمي `ShiftRequiredException`، وهو ملتقَط أصلاً ويصير `validation_failed`. هذا لا يفسر الصمت، فلم أغيّره.
- **(ب) النجاح الطبيعي** ينجح كما اليوم.
- ما لم أستطع إثباته: أن هذا هو الاستثناء الذي وقع في الجهاز الحي. هو الأرجح وحالة قابلة للتكرار بالدليل، لكن لا وصول إلى قاعدة المالك. السبب الفعلي هناك يظهر الآن في `picpos_login_log_server.txt` عند أول إعادة تسليم.

## 1) السلوك كما يراه المستخدم والهاتف والمكتب

- **المكتب:** أي استثناء غير ملتقَط أثناء التنفيذ ينتهي برفض نهائي `rejected/execution_failed`. يُكتب سطر `remote_command_rejected` واحد في `activity_logs` باسم المستخدم الموثَّق (لا `system`). يُكتب سطر تشخيصي `[ADMIN-CMD]` في `picpos_login_log_server.txt`: نوع الاستثناء + أول سطر من الرسالة بعد الإخفاء ومقصوص عند 200 حرف. أُضيف معرّف الأمر ونوعه.
- **الخزنة:** غياب الخزنة النقدية يعطي الآن الرمز `no_cash_safe` بدل أن يُسقط الأمر. هو رفض معروف: أثر الترحيل يُرجَع، ويُحجز معرّف الأمر في الدفتر كسائر الرفوض المعروفة.
- **الهاتف:** يعرض بدل «بانتظار جهاز المكتب — ينتهي خلال 6 يوم»:
  - `execution_failed`: «تعذّر تنفيذ الأمر على جهاز المكتب. اطلب من المسؤول مراجعة سجل النشاط.»
  - `no_cash_safe`: «لا توجد خزنة نقدية صالحة لصرف المرتجع على جهاز المكتب؛ اضبط الخزائن هناك ثم أعد المحاولة».
- **العامل** (`cloud_relay_worker.dart`): يكتب الآن في `DiagnosticLogger` (وسم `[RELAY]`) عند فشل التنفيذ وعند الحالة غير النهائية (`deferred/offline_fallback`) مع معرّف العنصر. الأخطاء بنص مُخفى ومقصوص. وبقي `developer.log` كما هو.
- **هاتف قديم** لا يعرف الرمزين: `commandReasonKey` يعيد `null` فيسقط إلى النص العام `approvalRejected` («رفض الخادم الأمر…») (`approvals_page.dart:372`). اختبار قائم يغطي ذلك (`weird_code_x`) ولم يتغير.

## 2) الصلاحيات والقيود

- لا رموز صلاحية جديدة. ترتيب التحقق في المنفِّذ (المفتاح، التوقيع، الجهاز، المستخدم، الصلاحيات، الفرع، `stale`) لم يتغير. الالتقاط العام يقع فقط حول المعاملة نفسها.
- لا Drift ولا مخطط ولا `schemaVersion` ولا `pubspec` ولا `*.g.dart` ولا شاشات مجمَّدة. الخادم السحابي لم يُعدَّل: `server/lib/src/service/admin_commands.dart:354-398` يقبل أي نص رفض غير فارغ (`reason` نص يُقصّ)، فلا فلترة بقائمة.
- `CommandRejectCodes` (إضافة فقط): `executionFailed = 'execution_failed'` و`noCashSafe = 'no_cash_safe'`، وكلاهما في `all`.
- ملفات جديدة في نطاق `lib/services/admin_commands/`:
  - `no_cash_safe.dart`: `NoCashSafeException implements Exception` و`toString()` يطابق النص السابق حرفياً (`Exception: …`)، فكل من يلتقط `Exception` أو يعرض النص لم يتأثر.
  - `diagnostic_text.dart`: إخفاء الأسرار والبيانات الشخصية وقصّ 200 حرف.
- سقف `file_size_ratchet` لـ `returns_repository_impl.dart` (47048 بايت) لم يُرفع. الحجم بعد التعديل 46720 بايت (LF): اختصرتُ تعليقاً في الكتلة نفسها لتعويض سطر الاستيراد. السبب أن الهامش كان 9 بايت فقط.

## 3) الحالات الطبيعية والاستثنائية

| الحالة | النتيجة |
|---|---|
| اعتماد طبيعي | `done`، المسودة `posted`، لا سطر رفض |
| وردية مفتوحة بلا خزنة نقدية | `rejected/no_cash_safe`، لا أثر جزئي (مخزون وقيد وخزنة وفاتورة)، سطر تدقيق واحد |
| لا وردية | `rejected/validation_failed` (كما كان) |
| إصدار قديم | `rejected/stale` (كما كان) |
| إعادة نفس الأمر بعد التنفيذ | يعيد النتيجة المخزنة (كما كان) |
| استثناء عام داخل الترحيل (فخ SQLite على `safe_transactions`) | `rejected/execution_failed`، سطر تدقيق واحد، بلا أثر جزئي، **بلا صف في `remote_commands`**، وأمر جديد بمعرّف جديد ينجح بعد زوال السبب |
| فشل كتابة سطر التدقيق نفسه داخل المعاملة | `rejected/execution_failed` ثم سطر `remote_command_rejected` (كُتب خارج المعاملة المرجَعة) |
| رسالة فيها `password=…` أو بريد أو رمز طويل | تُخفى في السطر المسجَّل، وتُقصّ عند 200 حرف |

**تغيير سلوك مقصود يحتاج قراراً منك:** كان خطأ عابر في القاعدة (مثل فشل `UPDATE remote_commands`) يرمي من `execute` فيُعاد التسليم تلقائياً. الآن أي استثناء رفض نهائي، فلا إعادة تسليم تلقائية، ويعيد المسؤول إرسال أمر جديد من الهاتف. هذا ما طلبه البند (2) ويمنع حلقة صامتة لا تنتهي، لكنه يحوّل العطل العابر إلى رفض يدوي الإعادة. عدّلتُ اختبارين قائمين كانا يثبّتان السلوك القديم:
- `m3_admin_command_executor_test.dart` («runtime persistence failure»)
- `s6_admin_adversarial_test.dart` («a crash while auditing rolls the whole command back»)

## 4) نتائج الاختبار الفعلية

الأوامر عبر `D:\qa\tools\flutter_serial.ps1` على SQLite.

- **اختبار أحمر أولاً:** `con_c_execution_failed_test.dart` قبل الإصلاح: 4 فاشلة من 8 (الاستثناء الخارج + `execution_failed` + السطر التشخيصي + خطأ في اختبار الإعادة صُحّح لاحقاً). بعد الإصلاح: **8/8 نجحت**.
- **طفرات (SHA-256 يطابق الأصل بعد كل واحدة):** الأصل `8BD83596FB99BB83DE5B8B589DD2DF29AC7B784305D177E059EA2C13D0BAA9EA`.
  - (م1) إزالة الالتقاط العام (`83378E1C…BB83`): فشل اختباران من (أ).
  - (م2) كتابة التدقيق داخل معاملة تُرجَع (`1523FDFD…B6A1`): فشل اختبار (أ) الرئيسي.
- `con_c_relay_worker_diagnostics_test.dart`: 2/2.
- **مرتبطة:** `test/integration_devices` كاملاً + `admin_command_executor_lite`، `cond_grant_*`، `admin_remote_commands_switch`، `round12_negative_probe`، `desktop_cloud_e2e`، `cloud_sync_i3`، واختبارات المرتجعات والوردية (`sales_return_shift_and_branch_safe`، `return_drafts_lifecycle_j2`، `return_refund_hits_shift_drawer`، `returns_accuracy_b9`، `spec_151_return_key`): نجحت كلها عدا ما يلي. في أول تشغيل فشل `s6_admin_adversarial` (كما أُعلن أعلاه، وعُدّل). وفشلت بمهلة 30 ثانية `m1_pos_catalog_effective_tax` و`m1_pos_holds_contract` و`sqlite_sync_stamp_triggers`، والجهاز مشغول؛ **أُعيد تشغيلها وحدها فنجحت** (57/57 مع m3 وs6).
- `mobile_admin` كاملاً (`flutter test --no-pub`): **372 نجاح**، بينها اختبار جديد `command_execution_failed_strings_test.dart` (4) وحلقة `approvals_page_test.dart` التي تفحص كل رمز في `all` أنه لا يظهر خاماً.
- `packages/picpos_api_client` (`dart test`): **287 نجاح، 1 متخطّى** (قائم). حدّثتُ فيه اختبار «reject codes are exactly the documented set».
- `test/structural` + `test/security` + `permission_audit_invariants_test.dart`: **1422 نجاح، 7 متخطّاة**.
- `dart analyze`: 0 أخطاء وتحذيرات في `lib/services/admin_commands` و`cloud_relay_worker.dart` و`returns_repository_impl.dart` واختبارات المنفِّذ، ولـ`packages/picpos_api_client` و`mobile_admin/lib/l10n`. (ظهرت info واحدة `prefer_const_constructors` وأُصلحت).
- `dart run tool/gen_assistant_kb.dart --check`: خرج 0. لم أمسّ `signoffs.json`.
- `verify_delivery.ps1` بلا `-Fix`: **FAIL=0 WARN=1** (تحذير عمليات dart/flutter قائمة على الجهاز وليست لي). أول تشغيل أعطى 8 إخفاقات EOL لأن نسخة العمل CRLF، فحوّلتُ ملفاتي الثمانية إلى LF كما في الفهرس؛ `numstat` بعد `--ignore-cr-at-eol` يطابق ما غيّرتُه فقط: 110 سطر مضاف و21 محذوف على 8 ملفات.

## 5) الأثر على بقية النظام وما لم يتحقق

- المرتجع النقدي من الكاشير (`processSalesReturn`) لم يتغير سلوكه: الاستثناء نفسه، بصنف مسمّى يطابق نصه، وتلتقطه كل `catch (e)`/`isA<Exception>()` السابقة (اختبارات الوردية/الخزنة نجحت).
- مرتجع المشتريات الذي يرمي `Exception` عاماً (رسالة «لاستلام مرتجع المشتريات» في `purchases_repository_impl.dart`) يخرج الآن من المنفِّذ كـ`execution_failed` لا `no_cash_safe`، لأن ذلك الملف خارج النطاق.
- الأمر الذي رُفض بـ`execution_failed` لا يُحجز معرّفه (لا إعادة تسليم تلقائية)؛ وإن رُفض بـ`no_cash_safe` فمعرّفه محجوز كغيره من الرفوض المعروفة. الهاتف ينشئ معرّفاً جديداً مع كل محاولة.
- **لم يتحقق:**
  - لا تشغيل على PostgreSQL (55432 أو غيرها): الاختبارات كلها على SQLite. على PG تسقط المعاملة كلها عند أول خطأ SQL، ثم يُفتح سطر التدقيق في معاملة جديدة بعد الإرجاع؛ هذا مسار منطقي لكنه غير مجرَّب هنا.
  - لا هاتف حقيقي ولا فحص بصري لشاشة الموافقات (اختبارات ويدجت فقط).
  - لم أتحقق أن الاستثناء الذي ظهر في الجهاز الحي هو `no_cash_safe` تحديداً.
  - لم أشغّل اختبارات `server/` لأنه لم يُعدَّل.
  - لم أُصلح ما ذكره التحليل في §5-ج (علم `isOfflineFallback` الكامن في `lib/main.dart`): خارج النطاق.
- **أُنشئت في الشجرة (مُتجاهَلة في git):** `.dart_tool/package_config.json` و`package_graph.json` و`version` و`native_assets.yaml` و`lib/sqlite3.dll` (نسخ قراءة فقط من `D:\PICPOS-ERP`) في الجذر وفي `mobile_admin` و`packages/picpos_api_client` و`server`.
