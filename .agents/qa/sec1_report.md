# تقرير الدفعة SEC-1: الصلاحيات والإعدادات والسحابة

- الشجرة: `D:\PICPOS-lanes\sec1`، الفرع `lane/sec1`، الأساس `5369ca59`. لا commit ولا push.
- التاريخ: 12-12-2026.
- لا مخطط، لا Drift، لا `database.dart`، لا `*.g.dart`، لا `pubspec.yaml`، لا رمز صلاحية جديد، لا ملف مجمَّد.

## الخلاصة

| # | البند | الحال |
|---|---|---|
| 1 | ن-18 «بلا دور = بلا صلاحيات» | منفَّذ ومختبَر. **الكود خالف التحليل في نقطتين** (انظر 1) |
| 2 | ن-13/ن-46 الإثبات للمنح المشروط فقط | منفَّذ ومختبَر في البوابة العامة وحارس السعر والخصم. **أثر على هاتف المستودع** (انظر 2) |
| 3 | ن-14 الإعدادات الحساسة | منفَّذ ومختبَر لأربع مجموعات |
| 4 | سجل النشاط: هوية الجلسة | منفَّذ ومختبَر؛ بقي منفذ «بلا جلسة» موسوماً لا مغلقاً (العيب 322) |
| 5 | السحابة: علم التطوير ومفتاح الجلسات | منفَّذ ومختبَر على مستوى العملية (بلا PostgreSQL) |
| 6 | سجل العيوب | حُدِّث 297، وسُجِّلت 320 إلى 323 |

نتائج التشغيل والطفرات وما لم يُشغَّل في آخر التقرير.

---

## 1. ن-18: «بلا دور = بلا صلاحيات»

### ما وجدته في الكود

- **السطر 65 خامد فعلاً (يؤكد التحليل).** `lib/data/database/permission_grant_mode.dart:29-30` يرجع «لا شيء» إن فشل `userHasPermission`. وللوصول إلى السطر 65 بدور فارغ يجب أن ينجح ذلك الفحص بلا دور، وهذا لا يقع: المنح الفردي يرجع عند `:47`، ومدير النظام عند `:53`، وما عداهما يقتضي أكواد مجموعة لها رقم دور. فلا اختبار سلوكي يبلغ السطر.
- **يخالف التحليل (1): المستخدم بلا دور لم يكن «مرفوضاً دائماً».** صف منح فردي في `user_branch_permissions` كان يكفي وحده: `lib/core/permissions/permissions_branch_resolver.dart:126` (صف `allow` ⇒ ممنوح)، و`permission_grant_mode.dart:47` (يرجع «منح كامل» قبل قراءة الدور)، و`permissions_dao.dart` في قائمة الرموز. فمستخدم بلا دور وله منح فردي كان يملك تلك الصلاحية على المضيف وسطح المكتب. سُجِّل عيباً 320 وأُغلق.
- **يخالف التحليل (2): مواضع أخرى تنتج مستخدماً بلا دور لم يذكرها التحليل.**
  - `POST /api/users` يقبل `roleId` فارغاً (`api_data_users_roles.dart:43` قبل التغيير).
  - `PUT /api/users/<id>` بـ`roleId: null` ينزع الدور، **ومنه دور مدير النظام الأصلي**: حارسه كان يفحص `newRoleId != null` فقط (`:116-117`).
  - `updateUserInfo` في `user_dao.dart` يكتب `role_id` دائماً، فاستدعاؤه بلا دور ينزع الدور بصمت. و`server_setup_writer.dart:371` يمرّر دوراً قد يكون فارغاً إن لم يُعثر على اسمه.
  - `assignRoleToUser(userId, null)` في `permissions_dao.dart`.
  - `lib/main.dart` (إعادة ضبط مدير النظام): يُدرج `admin` بلا `role_id` إن فشل إنشاء الدور (يؤكد التحليل).
- **مواضع سليمة:** بذرتا القاعدة تُدرجان `admin` بـ`role_id` (`database_seeder.dart:46-47`، `database_seeder_postgres.dart:449-453`)، و`database_startup.dart:1398` يسند دور المدير. المزامنة الهابطة (`user_sync_strategy.dart:129-136`) مرآة لصفوف المضيف فلا تُقيَّد.
- **السحابة:** نموذج مستخدميها مختلف (`server/lib/src/service/admin_service.dart`)؛ لم أغيّره، ولم أفحص فيه مسار «بلا دور».

### ما غُيّر

| الملف | قبل | بعد |
|---|---|---|
| `lib/data/database/permission_grant_mode.dart` | `roleId == null \|\| roleId == 0` ⇒ `grantAllow` | ⇒ `kGrantModeNone` |
| `lib/data/database/daos/permissions_dao.dart` | صف منح فردي يكفي بلا دور | `_hasEffectiveRole`: بلا دور عام ولا مجموعة فرع ⇒ `false` و`[]`، قبل المحلِّل، في `userHasPermission` و`getUserPermissionCodes`. و`assignRoleToUser(null/0)` يرمي |
| `lib/data/database/daos/user_dao.dart` | `createUser` بلا دور ينجح؛ `updateUserInfo` ينزع الدور | `UserRoleRequiredException` (رمز `role_required`): الإنشاء بلا دور مرفوض قبل أي كتابة؛ نزع دور قائم مرفوض؛ من هو بلا دور سلفاً يبقى كما هو |
| `lib/data/repositories/auth_repository_impl.dart` | `assignRoleToUser(null)` يُرسل للمضيف | يُرفض محلياً قبل الإرسال |
| `lib/services/api/user_role_required_guard.dart` (جديد) | — | `requireExistingUserRole`: 400 `role_required` لدور فارغ أو صفر أو غير موجود |
| `lib/services/api/data/api_data_users_roles.dart` | الإنشاء والتعديل يقبلان دوراً فارغاً | يرفضان (+7 أسطر) |
| `lib/main.dart` | يُدرج `admin` بلا دور عند فشل إنشاء الدور | لا يُدرج، ويطبع سبب الإلغاء |

**لا دور افتراضي يُسنَد في أي موضع.**

**تغيير سلوك يجب أن يعلمه القائد:** مستخدم قديم بلا دور وله منح فردية يفقدها حتى يُسند له دور. وفشل حلّ اسم الدور في إعداد الخادم يُفشل الإعداد كله (داخل معاملة) بدل إنشاء مستخدم بلا دور.

### الاختبارات

`test/integration/sec1_host_enforcement_test.dart`، مجموعة «ن-18» (7 اختبارات): سطح المكتب لكل الرموز؛ صف منح فردي لا يقوم مقام الدور؛ المضيف قراءةً وفعلاً (GET/POST/PUT/DELETE) ولو بإثبات، والإثبات لا يُستهلك؛ المضيف عبر HTTP؛ إنشاء بلا دور مرفوض بأربع صيغ ولا صف يُكتب؛ نزع الدور مرفوض ومنه مدير النظام الأصلي؛ المستودع المحلي.

`test/structural/sec1_no_role_dormant_path_test.dart` (4 اختبارات): تثبيت نصّي للسطر 65 (لا يُبلَغ سلوكياً)، ولفحص الدور الفعلي، ولعبارات إدراج المستخدمين في `main.dart` والبذرتين.

---

## 2. ن-13/ن-46: الإثبات للمنح المشروط فقط

### ما وجدته في الكود (يؤكد التحليل)

`lib/services/api/api_user_context.dart:109-113` قبل التغيير: عند الرفض تُستدعى `ApprovalGate.authorise` لأي مستخدم، **قراءةً وفعلاً**، فالإثبات يقوم مقام «لا منح» ويُستهلك. و`ApprovalGate.authorise` (`approval_proof.dart:280-313`) لا تفحص منح الطالب: تفحص التوقيع والطالب والرمز والجهاز والتكرار والمدة وصلاحية المعتمِد فقط.

### كل مستدعٍ لـ`ApprovalGate.authorise` ولكل مسار يقبل `X-Approval-Proof`

| الموضع | الحال قبل | القرار |
|---|---|---|
| `api_user_context.dart` البوابة العامة | يرفع غير الممنوح | **أُصلح**: الإثبات يُستشار فقط حين `grantMode == conditional` |
| `server_price_discount_guard.dart` `denyUnlessApproved` (البيع والمرتجع والاستبدال) | يرفع غير الممنوح | **أُصلح**: يُستشار فقط إن لم يكن نمط المنح «لا شيء» |
| `server_sale_tax_guard.dart:134-151` | سليم (مدموج) | بلا تغيير؛ اتُّبع نمطه |
| `server_payment_permission_guard.dart` | يمرّ بالبوابة العامة | يُصلَح بإصلاحها؛ صُحِّح تعليقه |
| `m1_wh/wh_http.dart:97-100` و`wh_doc_approval.dart:47-56` (هاتف المستودع) | يمرّ بالبوابة العامة | يُصلَح بإصلاحها، **وله أثر** (أدناه) |
| `expense_delete_policy.dart:120` (عكس مصروف وردية مغلقة) | موافقة مستقلة فوق صلاحية يملكها المنفّذ | بلا تغيير: ليست بديلاً عن منح. المنفّذ يمرّ أولاً بالبوابة العامة (`api_data_expenses.dart:178`) |
| `m1_shift_variance_policy.dart:56` (فرق الوردية) | موافقة مستقلة مطلوبة حتى من حامل الصلاحية | بلا تغيير: الرمز في الإثبات هو سلطة المعتمِد لا صلاحية يفتقدها المغلِق |
| `api_approval_handler.dart` (إصدار الإثبات) | لا يفحص منح الطالب | بلا تغيير: الفحص عند الاستعمال؛ ورفضه عند الإصدار يكسر الفئتين السابقتين |

**دلالة حارس السعر والخصم:** الإثبات يُسقط المخالفة لصاحب المنح المشروط، ولصاحب المنح الكامل الذي تجاوز سقفه (خصم فوق الحد)، ولا يُسقطها لمن لا منح له. هذا أوسع من «مشروط فقط» حرفياً، وهو ما يقوله الكود: مخالفة السقف تقع على حامل الصلاحية نفسه.

**أثر على هاتف المستودع (يحتاج قرار القائد):** أمين المستودع بلا `stock_adjust_approve` كان يعتمد المستند بإثبات المشرف على هاتفه (WH-010). الآن يُرفض، ولا يعمل الإثبات إلا إن كان دوره يحمل الرمز **مشروطاً**. والأدوار الافتراضية لا تحمل أي منح مشروط (ق-11). فمسار «المشرف يوقّع على هاتف الأمين» متوقف للأدوار الافتراضية حتى يُمنح الأمين الرمز مشروطاً بقرار صريح. هذا تطبيق مباشر لردّ الشركة ن-15 («حتى حضورياً»)، ولم أمنح شيئاً تلقائياً (ن-12).

### ما غُيّر

- `lib/services/api/api_user_context.dart`: `authorise` داخل فرع `grantConditional` فقط.
- `lib/services/api/server_price_discount_guard.dart`: فحص نمط المنح قبل `authorise`.
- تعليقات فقط: `approval_proof.dart`، `server_payment_permission_guard.dart`.

### الاختبارات

المجموعتان «ن-13/ن-46» (4 اختبارات) و«حارس السعر والخصم» (3 اختبارات) في الملف نفسه: لغير الممنوح يُرفض ولا يُستهلك (**والإثبات نفسه يعمل بعد منح مشروط**، دليلاً على عدم الاستهلاك)؛ للمشروط `approval_required` بلا إثبات، ويُقبل مرة واحدة ثم `approval_already_used`؛ للممنوح كاملاً لا حاجة والإثبات المرفق لا يُستهلك؛ القراءة لغير الممنوح مرفوضة ولو بإثبات.

---

## 3. ن-14: الإعدادات الحساسة عبر `POST /api/settings`

### ما وجدته في الكود (يؤكد التحليل)

المدخل `settings_edit` وحدها (`api_data_system.dart:13-14`). المحجوب أربع فئات (خاص بالجهاز، أسرار، مملوك للمضيف، إعدادات الباقة). المفتاح الوحيد بصلاحية خاصة وتدقيق: `zero_cost_policy`. الرموز الثلاثة قائمة: `permission_codes.dart:617` (`settings_tax`)، `:620` (`settings_currency`)، `:795` (`settings_pos_edit`).

**تأكيد قارئ `pos_total_rounding`:** موجود في `lib/data/repositories/sales_transaction_orchestrator.dart:777` (طبقة البيانات)، فبقي في الجدول.

### المجموعات (ملف جديد `lib/services/api/sensitive_settings_guard.dart`)

| المجموعة | الرمز القائم | المفاتيح |
|---|---|---|
| `tax` | `settings_tax` | `pos_default_tax_rate`، `tax_rate`، `prices_include_tax` |
| `currency` | `settings_currency` | `system_currency` |
| `sale_policy` | `settings_pos_edit` | `enable_negative_sales`، `pos_manual_discount_cap`، `pos_total_rounding`، **وزيادة على جدول القرار:** `stock_shortage_policy` وصيغتاه لكل فرع ولكل طرفية، `pos_default_payment_method`، `pos_shift_diff_threshold`، `pos_shift_critical_threshold`، `pos_shift_variance_threshold`، `pos_no_invoice_return_cap`، `pos_no_invoice_return_require_sold` |
| `credit_policy` | `settings_pos_edit` | `credit_limit_policy`، `supplier_credit_limit_policy` |

**الزيادة على جدول القرار (9 مفاتيح)** أضفتها لأن طلب المهمة سمّى «طرق الدفع الافتراضية» وسياسة البيع، ولها قرّاء: `stock_shortage_policy_service.dart:67-69`، `quick_sale_policy.dart:478`، `m1_shift_variance_policy.dart:15-23`، `sales_mutations_dao.dart:1407`، `no_invoice_return_policy.dart:18`. إن رأى القائد قصرها على جدول القرار فهي أسطر تُحذف من قائمة واحدة.

### القاعدة

- الفحص للمفتاح الذي **تغيّرت** قيمته فقط (`16` و`16.0` قيمة واحدة)؛ إعادة إرسال القيمة القائمة لا تتطلب شيئاً.
- المطلوب منح **غير مشروط**. المنح المشروط يُحجب (لا مسار موافقة للإعدادات).
- غير المأذون يُحجب، ويُذكر في `blocked`، وفي حقل جديد `permissionDenied` (مفتاح ⇒ الرمز الناقص)، ولا يُرفض الطلب كله.
- **التدقيق:** سطر `settings_change_denied` لكل مفتاح محجوب، وسطر `settings_change` لكل مفتاح طُبِّق، بالقيمتين في `oldValue` و`newValue`. القيم التي يشبه اسم مفتاحها سراً تُكتب `***`.

### ما غُيّر

`api_data_system.dart` (+11 سطراً في `postSettings`)، واستيرادان في `api_data_handler.dart`.

### الاختبارات

مجموعة «ن-14» (7 اختبارات): لكل مجموعة من الأربع: رفض بلا الرمز مع بقاء القيمة وحفظ المفتاح العادي، وسطر تدقيق الرفض بالقيمتين، وإعادة الإرسال بلا حجب، ومنح مشروط لا يكفي، ومرور بالمنح الكامل، وسطر تدقيق التطبيق بالقيمتين. واختبار أن كل مفتاح في القائمة محجوب. واختبار الإخفاء.

---

## 4. سجل النشاط: هوية الجلسة تُفرض

### ما وجدته

`POST /api/activity-logs/push` معفى من فحص الصلاحية عمداً، ويأخذ `userId` و`userName` من الجسم (`api_data_system.dart:392-396` قبل التغيير). والوسيط لا يشترط جلسة على المسار (`api_auth_middleware.dart:403-415`).

### ما غُيّر (أضيق تغيير)

ملف جديد `lib/services/api/activity_log_identity.dart`:
- **مع جلسة:** الفاعل في السطر هو صاحب الجلسة (رقمه واسمه من القاعدة). وإن ادّعى الجسم غيره يُحفظ الادعاء نصاً في آخر الوصف (`[هوية مُدَّعاة تخالف الجلسة: #رقم اسم]`) ولا يصير هو الفاعل.
- **بلا جلسة:** يُحفظ السطر بما ادّعاه ويُوسَم `[هوية غير موثَّقة بجلسة]`.

**ما لم أفعله ولماذا:** لم أرفض الطلب بلا جلسة، لأن أحداث ما قبل الدخول (فشل الدخول) والسجلات المعاد دفعها من الطابور بعد الخروج تصل بلا جلسة. فبقي منفذ: حامل رمز جهاز مقترن بلا جلسة يكتب سطراً موسوماً باسم غيره. سُجِّل عيباً 322 مفتوحاً.

**أثر جانبي معروف:** سجل قديم أنشأه المستخدم (أ) دون اتصال وأُعيد دفعه بجلسة (ب) يُنسب إلى (ب) مع وسم ادعاء (أ) في الوصف.

### الاختبارات

مجموعة «ق-6» (3 اختبارات): ادعاء مستخدم آخر؛ ادعاء مطابق بلا وسم؛ بلا جلسة.

---

## 5. السحابة

### ما وجدته (يؤكد التحليل)

- كلمة المرور الحرفية تُرجَع فقط مع `PICPOS_ALLOW_DEV_DEFAULTS=true`، وإلا `StateError` ورمز خروج 78.
- العلم يطبع تحذيراً فقط، بلا أي قيد على مكان التشغيل.
- `TOKEN_SECRET` الغائب أو الأقصر من 32 يُستبدل بعشوائي مع سطر في stderr.
- `tokenSecret` كانت تُقرأ **بعد** فتح القاعدة.

### ما غُيّر

`server/lib/picpos_cloud.dart`:
- `devDefaultsProblem`: العلم مرفوض إن كان عنوان الربط غير محلي (**والافتراضي كل الواجهات**، فتشغيل التطوير يحتاج `BIND_ADDRESS=127.0.0.1`) أو مع `DB_SSL=true`.
- `tokenSecretProblem` و`minTokenSecretLength = 32`: غائب أو قصير ⇒ خطأ إقلاع. وضع التطوير المحلي المقبول وحده يولّد مفتاحاً.
- `dbPassword`: القيمة الاحتياطية فقط حين يكون وضع التطوير مقبولاً.

`server/bin/server.dart`: رفض علم التطوير، وحسم كلمة المرور ومفتاح الجلسات معاً **قبل** أول محاولة اتصال، برمز 78 وسطر `[config] FATAL:`.

**أثر تشغيلي:** `docker/docker-compose.yml` يضع `TOKEN_SECRET` بطول كافٍ ولا يستعمل علم التطوير، فلا يتأثر. من يشغّل محلياً بالعلم بلا `BIND_ADDRESS=127.0.0.1` سيُرفض. حدّثتُ سطرَي الوصف في `docs/ops/CLOUD-SERVER-DEPLOY.md` و`server/README.md` ليطابقا السلوك الجديد.

### الاختبارات

`server/test/sec1_cloud_boot_refusal_test.dart`:
- **على مستوى العملية** (تشغيل `bin/server.dart` الحقيقي): بلا كلمة مرور؛ علم التطوير مع ربط غير محلي (بصيغتين)؛ علم التطوير مع `DB_SSL`؛ مفتاح 31 حرفاً ومفتاح غائب. كلها: رمز 78، وسطر `FATAL`، **وبلا أي محاولة اتصال**. واختبارا مرور: إعداد كامل، ووضع تطوير محلي، يبلغان محاولة الاتصال.
- **على مستوى الإعداد:** 4 اختبارات للدوال.

`server/test/cloud_config_db_password_test.dart`: صُحِّحت فرضية (أدناه).

---

## 6. اختبارات قائمة عُدِّلت فرضيتها (لم يُضعَف أي منها)

| الملف | الفرضية القديمة | التصحيح |
|---|---|---|
| `test/integration/four_eyes_approval_host_test.dart` | كاشير بلا منح يمرّ بإثبات | دور جديد يحمل `pos_expense` و`pos_expense_delete` مشروطين. كل التوكيدات باقية |
| `test/integration/wh_doc_bound_approval_test.dart` | أمين بلا `stock_adjust_approve` يعتمد بإثبات المشرف | دور الأمين يحمل الرمز مشروطاً. كل التوكيدات باقية |
| `server/test/cloud_config_db_password_test.dart` | علم التطوير يعطي كلمة احتياطية بالربط الافتراضي | أُضيف `BIND_ADDRESS=127.0.0.1`، وأُضيف اختبار رفض بلا ربط محلي |
| `test/integration/pir_permission_guard_test.dart` | ينشئ مستخدماً بلا دور ثم يتحقق أنه بلا صلاحيات | يتحقق أولاً أن الإنشاء مرفوض، ثم ينشئه بدور وينزعه مباشرة في القاعدة (صف قديم)، والتوكيد الأصلي باقٍ |
| 9 ملفات أخرى (27 استدعاء `createUser` بلا دور؛ التاسع `test/integration/customer_refund_voucher_test.dart` أضافه العاملُ الثاني) | الدور لا يعني الاختبار | `roleId: await emptyRoleId(db)`: دور فارغ بلا أي صلاحية من `test/helpers/empty_role.dart` (جديد). سلوك المستخدم في الاختبار لم يتغير |
| `test/integration/wh_voucher_flow_test.dart` (اختبار WH-010) | أمين بلا منح يُرفض برمز `approval_not_document_bound` | أُضيف أولاً توكيد أن غير الممنوح يُرفض ولا يُستهلك إثباته، ثم يُمنح الرمز مشروطاً ويبقى التوكيد الأصلي |
| `test/unit/api_sales_handler_perm_gates_test.dart` | «الإثبات يقوم مقام المنح الغائب» للكاشير الأساسي | أُضيف توكيد أن غير الممنوح يُرفض ولا يُستهلك إثباته، ثم يُمنح `sales_return_create` مشروطاً ويبقى توكيد المرور |
| `test/integration/mirror_console_fleet_test.dart` (P5.1) | كاشير بلا `users_manage` يمرّ بإثبات مدير آخر | دور الكاشير يحمل الرمز مشروطاً على المضيف. كل التوكيدات باقية |
| `test/integration/api_permission_guards_test.dart` | `POST /api/users` بلا `roleId` ينجح | الجسم يسمّي دوراً فارغاً صريحاً |
| `test/unit/permission_audit_invariants_test.dart` | `settings_pos_edit` «واجهة فقط» | حُذف من خط الأساس كما يطلب الاختبار نفسه («now server-enforced: delete from _uiOnlyBaseline»): تشديد لا إضعاف |

الملفات الثمانية: `test/unit/duplicate_password_blocked_test.dart` (13)، `test/unit/auth/online_authoritative_login_test.dart` (3)، `test/integration/hr_attendance_leave_j4_test.dart` (2)، `test/widget/hr_picpos_screens_test.dart` (2)، `test/integration/e2e_scenarios_test.dart`، `test/integration/hr_employee_file_j4_test.dart`، `test/integration_pg/pg_hr_employee_file_pg_test.dart`، `test/security/offline_login_credential_binding_test.dart`.

---

## 7. التشغيل الفعلي (كل الأوامر عبر `flutter_serial.ps1` من هذه الشجرة)

| ما شُغِّل | النتيجة |
|---|---|
| `flutter test test/integration/sec1_host_enforcement_test.dart test/structural/sec1_no_role_dormant_path_test.dart test/integration/four_eyes_approval_host_test.dart` | 43 نجح، 0 فشل |
| `dart test test/sec1_cloud_boot_refusal_test.dart test/cloud_config_db_password_test.dart test/security_hardening_test.dart test/tls_config_test.dart` (داخل `server`) | 35 نجح، 0 فشل |
| `dart analyze` داخل `server` | No issues found |
| `dart analyze lib` | 0 أخطاء، 0 تحذيرات، 4 ملاحظات `info` في ملفات لم أمسّها |
| الدفعة B1: 41 ملف اختبار قائم يمسّ ما غيّرته (القائمة في `build/sec1_chain.ps1`) | 357 نجح، 1 متخطّى (يحتاج PostgreSQL)، **7 فشل** (تفصيلها أدناه) |
| إعادة التحقق (عاملٌ ثانٍ) `flutter test` للملفات الجديدة والإخفاقات السبعة: `sec1_host_enforcement` و`sec1_no_role_dormant_path` و`four_eyes_approval_host` و`sec_expense_reversal` و`permission_audit_invariants` و`wh_voucher_flow` و`api_sales_handler_perm_gates` و`api_permission_guards` و`mirror_console_fleet` | 106 نجح، 0 فشل (بما فيها `sec_expense_reversal`: انتهاء المهلة السابق كان حملاً على الجهاز) |
| بقية الاختبارات القائمة التي تطابق `createUser`/`getUserPermissionCodes`/`requirePermission`/`ApprovalGate`/`postSettings`/`host_owned_setting_keys`/`api_data_users_roles`: 235 ملفاً (270 مطابقاً ناقص 35 شُغِّلت سابقاً، ناقص 3 ملفات `integration_pg`) على 5 دفعات | 1918 نجح، 72 متخطّى (وسوم skip قائمة)، 4 فشل: انظر أدناه |
| `server`: `dart test` كاملاً مع PostgreSQL على `127.0.0.1:55432` (حاوية المشروع) | **213 نجح، 0 فشل** (يشمل `sec1_cloud_boot_refusal_test` و`cloud_config_db_password_test`) |
| `test/structural` كاملاً (164 ملفاً على 3 دفعات؛ استدعاء المجلد دفعة واحدة أسقط أداة flutter بـ`PathAccessException` على `D:\$RECYCLE.BIN`، فشلٌ بيئي لا صلة له بالكود) | 1167 نجح، 7 متخطّى، 0 فشل (يشمل `file_size_ratchet`) |
| `dart analyze lib` / `dart analyze test` / `dart analyze` داخل `server` | lib: 0 أخطاء، 4 info قديمة في ملفات لم تُمسّ؛ test: **0 أخطاء** (340 ملاحظة/تحذير قائم، لا أخطاء)؛ server: No issues found |

**الإخفاقات الأربعة في بقية الدفعات:**
- `customer_refund_voucher_test` (اختباران، «٢-أ/ب» و«٥»): `createUser(... roleId: null)` يرمي الآن `UserRoleRequiredException`. **فرضية مستخدم بلا دور لا يعني الاختبار** (يختبر صلاحية `customer_refund` لا الدور). صُحِّح بإسناد `await emptyRoleId(db)` (دور فارغ بلا صلاحيات) واستيراد `../helpers/empty_role.dart`؛ التوكيدات كما هي. أُعيد تشغيله: ناجح.
- `e2e_fleet/f06_mirror_test` (F6.4) و`e2e_fleet/f03_offline_test` (F3.4): **ليسا من هذه الدفعة.** السبب في السجل: `403 tax_override_not_allowed` (`zero_rate_on_taxable_item`): أداة بيع الأسطول ترسل بنداً بنسبة ضريبة 0 على صنف نسبته 16%، وحارس الضريبة (التزام `cf3505a3`/`4101ab53`، أقدم من أساس هذه الدفعة) يرفضه. `f02_data_flow_test` عولج بسطر «S-TAX: zero-tax fixture» ولم يُعالَج هذان. **تحققتُ من السبب** بإضافة `setSetting('pos_default_tax_rate','0')` مؤقتاً في الاختبارين: نجح الاثنان (9 اختبارات)، ثم أعدتُ الملفين كما كانا (لا أثر في `git status`). **لم أُبقِ الإصلاح لأنه خارج نطاق SEC-1**؛ لم أشغّل الأساس النظيف فالقول «سابق للدفعة» مبنيّ على القراءة والتجربة أعلاه لا على تشغيل الأساس. الإصلاح المقترح: سطر الـfixture نفسه في اختبارَي f03 وf06.

**إخفاقات B1 السبعة:**
1. `permission_audit_invariants_test`: يطلب حذف `settings_pos_edit` من خط الأساس. حُذف.
2. `wh_voucher_flow_test` (WH-010): فرضية «غير الممنوح يستعمل إثباتاً». صُحِّحت.
3. `api_sales_handler_perm_gates_test`: الفرضية نفسها. صُحِّحت.
4 و5. `api_permission_guards_test` (اختباران): `POST /api/users` بلا دور. صُحِّحت.
6. `mirror_console_fleet_test` P5.1: فرضية «غير الممنوح يستعمل إثباتاً». صُحِّحت.
7. `sec_expense_reversal_test` («inside the current open shift own expense is cancelled»): `TimeoutException after 30 seconds` ثم «Can't re-open a database after closing it». الجهاز كان محمَّلاً (مشروع آخر يشغّل اختباراته خارج القفل). **لم أثبت سببه**؛ إعادة تشغيله في الجدول أعلاه إن اكتملت.

**«fail-first»:** لم أشغّل الاختبارات الجديدة على الكود قبل الإصلاح. الدليل البديل هو الطفرات: كل طفرة تُرجع الحارس إلى حاله القديم والاختبار يفشل.

## 8. الطفرات

السكربت `build/sec1_mutations.ps1`: يطبّق الطفرة، يشغّل الاختبار الحارس، يعيد بايتات الملف الأصلية، ويقارن SHA-256 قبل وبعد.

أُعيد تشغيلها فعلاً (عاملٌ ثانٍ، `build/v2_mutations.ps1` المتجاهَل، السجل `build/v2_mutations.log`)؛ كل طفرة: SHA-256 قبل = بعد (`restored=True`). **ملاحظة:** وجدتُ عند البدء أن تشغيل العامل السابق انقطع أثناء الطفرة M5 وترك `server/lib/picpos_cloud.dart` مطفَّراً (`minTokenSecretLength = 8` و`if (false)`)؛ أعدتُ الأسطر الاثنين إلى أصلهما قبل أي اختبار، وتحققتُ بالبحث النصي، ثم نجح `dart test` كاملاً في `server` (213).

| الطفرة | الملف | النتيجة | الاختبار الذي قتلها |
|---|---|---|---|
| M1: السطر 65 (`roleId == null` ⇒ `grantAllow` بدل `none`) | `permission_grant_mode.dart` | **KILLED** | `sec1_no_role_dormant_path_test` (التثبيت النصّي) |
| M2: «مشروط فقط» ⇒ `!= grantAllow` في البوابة العامة | `api_user_context.dart` | **KILLED** | «ن-13/ن-46 … القراءة لغير الممنوح مرفوضة ولو بإثبات» |
| M4: `hasEffectiveRole` ⇒ `|| true` | `permissions_branch_resolver.dart` | **KILLED** | «ن-18 … المستودع المحلي يرفض الإنشاء بلا دور ونزعَ الدور» |
| M3-tax: تجاوز فحص `settings_tax` | `sensitive_settings_guard.dart` | **KILLED** | «ن-14 tax: رفضٌ بلا الرمز…» + «كل مفتاح حسّاس محجوب» |
| M3-currency | نفسه | **KILLED** | «ن-14 currency…» + «كل مفتاح حسّاس محجوب» |
| M3-sale_policy | نفسه | **KILLED** | «ن-14 sale_policy…» + «كل مفتاح حسّاس محجوب» |
| M3-credit_policy | نفسه | **KILLED** | «ن-14 credit_policy…» + «كل مفتاح حسّاس محجوب» |
| M5a: `minTokenSecretLength = 8` | `server/lib/picpos_cloud.dart` | **KILLED** | «refused boots TOKEN_SECRET shorter than 32» (عملية) + اختبار الإعداد |
| M5b: تعطيل رفض علم التطوير مع ربط غير محلي | نفسه | **KILLED** | «refused boots dev flag while bound off the local machine» (عملية) + اختبار الإعداد |

كل طفرة مجموعة أُجريت **مستقلةً** (شرط واحد يتجاوز المجموعة المسمّاة فقط)، وقتلها اختبار مجموعتها بالاسم. (الطفرة M3 الجماعية السابقة تبقى في `build/sec1_mutations.log`.) لا طفرة نجت.

## 9. نهايات الأسطر والتسليم

- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: يسرد الملفات التي غيّرتها فقط.
- `verify_delivery.ps1` بلا `-Fix` (أول تشغيل): 28 إخفاق «EOL flip LF->CRLF»، كلها ملفاتي المعدَّلة (شجرة العمل CRLF بسبب `core.autocrlf=true` والأساس LF). لم أشغّل `-Fix`.
- عند الفحص الثاني: إخفاق واحد فقط «EOL flip» لملفي `test/integration/customer_refund_voucher_test.dart` (أنا عدّلتُه بـCRLF). حوّلتُه يدوياً إلى LF (بلا `-Fix`). النتيجة: `verify_delivery.ps1` بلا `-Fix`: **FAIL=0 WARN=0** (37 ملفاً، 381 إضافة، 105 حذفاً بلا `autocrlf`).
- `git diff --ignore-cr-at-eol --numstat HEAD`: 37 ملفاً متعقَّباً + 9 غير متعقَّبة = ما غيّره العاملُ السابق + ملف واحد أضفتُه (`customer_refund_voucher_test.dart`، +3 −2). لا ملف آخر. تذكير: التغييران `lib/core/auth/bootstrap_admin.dart` (تصدير) و`lib/core/permissions/permissions_branch_resolver.dart` (`hasEffectiveRole`) و`lib/core/auth/user_role_required.dart` (جديد) من إعادة الهيكلة لحجم الملفات، وكانا غائبين عن قائمة القسم 11؛ والترجمة سليمة والقواعد البنيوية (`file_size_ratchet`) خضراء، ولم يُرفع أي سقف.
- فحص الهوية: لا اسم نموذج أو أداة أو فريق في الملفات المعدَّلة والجديدة.

## 10. ما لم يتحقق

**تحقق الآن (عاملٌ ثانٍ):** إعادة `sec_expense_reversal` (أخضر)، والإخفاقات السبعة (خضراء)، وبقية الاختبارات القائمة (235 ملفاً) عدا إخفاقين بيئيين غير مرتبطين (أعلاه)، و`server/test/**` كاملاً مع PostgreSQL (213 أخضر)، والطفرات (كلها قُتلت)، و`test/structural` كاملاً، وanalyze، و`verify_delivery`.

- **PostgreSQL الجذري:** `test/integration_pg/**` **لم يُشغَّل** (يحتاج PostgreSQL 18 محلياً عبر `tool/pg/run_pg_suite.ps1`، ولم أحاوله). منها ثلاثة ملفات تطابق كلمات البحث (`auth_password_flow_pg_test` و`pg_hr_employee_file_pg_test` و`phase1_quick_return_pg_test`)؛ و`pg_hr_employee_file_pg_test` عُدِّل فيه استدعاء `createUser` ولم يُشغَّل. منطق البنود 1 إلى 4 يمرّ بدوال الـDAO على المحرّكين لكنه **غير مثبت على PostgreSQL** في الجذر. أمّا `server/test/**` فشُغِّل مع PostgreSQL فعلاً.
- **ملفات الاختبار الجذرية التي لا تطابق الكلمات المطلوبة** لم تُشغَّل (لا هذا ولا السابق)؛ ولا تُشغَّل البوابة الكاملة `run_full_gate.ps1` (تعمل على شجرة أخرى). اختبار ينشئ مستخدماً بلا دور بطريق غير مباشر لا يطابق البحث قد يفشل ولم أره.
- **`f03_offline` (F3.4) و`f06_mirror` (F6.4)** يفشلان بسبب حارس الضريبة وفقدان سطر الـfixture (أعلاه)؛ لم أُصلحهما (خارج النطاق) ولم أشغّل أساساً نظيفاً لإثبات «سابق للدفعة».
- **الفحص البصري:** لم أفتح أي شاشة. حوارات إضافة المستخدم وتعديله (ومنها ملفات مجمَّدة لم أمسّها) إن أُرسل منها دور فارغ سترى الآن استثناء `UserRoleRequiredException` برسالة عربية؛ لم أتحقق كيف تعرضه كل شاشة. الرسالة عربية فقط (لا مفتاح في `en.json`).
- **الهاتف:** لم يُختبر. أثر البند 2 على هاتف المستودع موصوف أعلاه. والحقل الجديد `permissionDenied` في ردّ الإعدادات لا يقرؤه أي عميل بعد.
- **مسارات لم أفحصها:** كتابة الإعدادات محلياً من شاشة سطح المكتب على المضيف (`db.setSetting` مباشرة) لا تمرّ بحارس الواجهة البرمجية؛ حراستها في بلاطات الواجهة (`settings_permission_tiles.dart`) ولم أراجعها. وحوار موافقة المدير المحلي على سطح المكتب (خارج الواجهة البرمجية) لم أفحص هل يرفع غير الممنوح.
- **العيب 323** (استهلاك الإثبات مرتين لصاحب منح مشروط عند عكس المصروف): من قراءة الكود فقط، بلا اختبار تأكيد.
- **«fail-first»:** الاختبارات الجديدة لم تُشغَّل على الكود القديم؛ الدليل البديل الطفرات (القسم 8).
- **سياق: بلد أول عميل هو الأردن (لا أثر على هذه الدفعة).**
## 11. الملفات

**جديدة (كود):** `lib/core/auth/user_role_required.dart`، `lib/services/api/user_role_required_guard.dart`، `lib/services/api/sensitive_settings_guard.dart`، `lib/services/api/activity_log_identity.dart`.
**جديدة (اختبار):** `test/integration/sec1_host_enforcement_test.dart`، `test/structural/sec1_no_role_dormant_path_test.dart`، `test/helpers/empty_role.dart`، `server/test/sec1_cloud_boot_refusal_test.dart`.
**معدَّلة (كود):** `lib/core/auth/bootstrap_admin.dart` (تصدير)، `lib/core/permissions/permissions_branch_resolver.dart` (`hasEffectiveRole`)، `lib/data/database/permission_grant_mode.dart`، `lib/data/database/daos/permissions_dao.dart`، `lib/data/database/daos/user_dao.dart`، `lib/data/repositories/auth_repository_impl.dart`، `lib/main.dart`، `lib/services/api/api_data_handler.dart`، `lib/services/api/api_user_context.dart`، `lib/services/api/approval_proof.dart` (تعليق)، `lib/services/api/data/api_data_system.dart`، `lib/services/api/data/api_data_users_roles.dart`، `lib/services/api/server_payment_permission_guard.dart` (تعليق)، `lib/services/api/server_price_discount_guard.dart`، `server/bin/server.dart`، `server/lib/picpos_cloud.dart`.
**معدَّلة (وثائق وسجل):** `docs/ops/CLOUD-SERVER-DEPLOY.md`، `server/README.md`، `.agents/qa/defects_register.md`.
**غير مسلَّمة (تحت `build/` المتجاهَل):** سكربتات التشغيل وسجلاتها.

