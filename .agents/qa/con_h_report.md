# تقرير CON-H — قفل اعتماد المدير بحسب المدير لا الكاشير

الفرع `lane/conH` من `9942b464`. لا commit ولا push. المنفِّذ: فريق المطورين.

## 1) التغيير

- `lib/services/api/api_approval_handler.dart` (+34/-5): المفتاح الأساسي صار `approval:user:<اسم بحروف صغيرة>` أو `approval:card:<hash>` فقط، وأُزيل `approval:requester:<id>` منه. أُضيف السقف الأوسع على `approval:requester:<id>` بحد `kRequesterCeiling = 20`. الفشل يُحتسب على الأساسي وعلى السقف معاً، حتى للأسماء غير الموجودة. 429 `locked_out` و`retryAfterSeconds` (الأكبر بين المفاتيح المقفلة) وسطر التدقيق مرة لكل قفل كما كانت. رد `invalid_credentials` لم يتغيّر.
- `lib/services/api/server_login_throttle.dart` (+34/-16): وسيط اختياري `{int? maxAttempts}` في `isLockedOut` و`lockoutRemainingSeconds` و`markLockoutAudited` و`recordFailure` (الإهمال = 5 كما كان). وخطّاف `setClockForTesting` (ساعة وهمية، يُعاد في `reset()` و`restartForTesting()`).
- اختباران جديدان: `test/integration/approval_lockout_per_manager_test.dart` (10 اختبارات) و`test/unit/api/server_login_throttle_per_key_limit_test.dart` (3).
- لم يُعدَّل أي اختبار قائم (لا حاجة: كلها تتوافق مع الاسم الواحد).

## 2) الأدلة

- الفشل أولاً: بمعالج HEAD (مع ثابت مؤقت فقط ليُترجَم الاختبار) فشلت (أ) و(د) و(هـ) و(و) واختبار كلمة السر وحدها؛ ثم مرّت كلها بالمعالج الجديد (13/13).
- طفرات SHA-256 (الأصل `93811F83…69B4`، واستُعيد بتطابق الهاش بعد كل طفرة): إعادة `approval:requester:` إلى المفاتيح الأساسية ⇒ فشل (أ) (هاش الطفرة `6BD78F38…F6A1`)؛ تعطيل فحص السقف ⇒ فشل (د) (`0E379C8B…FDF8`).
- الاختبارات: (أ) 5 خاطئة على A ⇒ 429 والكاشير يعتمد بـB؛ (أ2) A مقفل لكاشير آخر أيضاً (بحسب المدير)؛ (ب) الصحيحة على A المقفل تبقى 429 حتى قبل الانتهاء بـ5 ثوانٍ؛ (ج) بانتهاء المدة (ساعة وهمية) ينفك؛ (د) 19 فشلاً على 5 أسماء لا تقفل، ثم الـ20 تقفل الكاشير؛ (هـ) كاشيران مستقلان؛ (و) اسم غير موجود يقفل بعد 5 وبنفس شكل الرد (ومطابقة حالة الأحرف)؛ والتدقيق مرة لكل قفل.
- المشغَّل (كلها نجحت): الحزمة المرتبطة 199 اختباراً (`api_auth_throttle` و`approval_lockout_both_ends` (ز) و`four_eyes_approval_host` و`manager_approval*` و`m1_pos*` و`server_login_throttle_persistence` و`api_web_session` و`go_blockers_*password*` و`e2e_fleet/f09_security`…)؛ `test/security` 194؛ `permission_audit_invariants_test.dart` 6؛ `test/structural` 1222 (7 متخطاة)؛ `dart analyze lib`: 0 أخطاء (4 info سابقة غير مرتبطة)؛ `gen_assistant_kb.dart --check` exit 0.
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD` = ملفا lib فقط؛ `verify_delivery.ps1` ⇒ FAIL=0 WARN=1 (تحذير: عمليات dart لمسارات أخرى تعمل). الملفات LF بلا CR ولا أحرف تحكم ولا BOM.

## 3) قرارات ومخاطر

- مسار «كلمة مرور فقط بلا اسم»: لا مدير يُنسَب إليه الفشل، وإزالة مفتاح الكاشير منه تجعله تخميناً بلا قفل أساسي. فأضفت له مفتاحاً مستقلاً `approval:anon:<id>` بحد 5 (قرار مني، يحتاج إقرار القائد). القفل الأوسع (20) يشمله أيضاً.
- النجاح لا يصفّر السقف الأوسع (كي لا يُستعمل اعتماد صحيح للتداخل وتصفير العدّاد). أثره: كاشير يخطئ 20 مرة في نافذة 15 دقيقة بلا فاصل يُقفل مهما نجح بينها.
- نتيجة القرار: كل من يخمّن 5 مرات على اسم مدير يقفل ذلك المدير لكل الكاشيرات 15 دقيقة (هو القرار نفسه؛ احتمال حرمان مدير عمداً قائم).
- ملاحظة: عدّاد السقف يتجدد بآخر محاولة (لا نافذة منزلقة صرفة)، مثل بقية الاستعمالات؛ ويقصّه التنظيف عند الكتابة بعد 15 دقيقة من آخر محاولة.
- استعمالات `ServerLoginThrottle` الأخرى (`api_auth_handler` و`api_password_change_handler` و`api_web_session_handler` و`admin_password_service` و`developer_auth_service` و`wh_doc_approval`) لم تُلمس وتستدعي بلا الوسيط ⇒ 5 كما كانت؛ ثبّتها اختبارات `server_login_throttle_per_key_limit` و`persistence` و`api_auth_throttle` و`go_blockers_*`.
- `wh_doc_approval.dart` (اعتماد مستندات المستودع) فيه النمط نفسه `wh_approval:requester:<id>`؛ خارج نطاق المهمة فلم يُغيَّر. يُقترح أن يُقرِّر المالك إن كان يريد المعاملة نفسها.
- الاختبار الجديد يحمل `@Timeout(3 دقائق)`: كل اختبار يبني مضيفاً كاملاً (~14 ث) وتحت حمل التشغيل المتوازي تجاوز 30 ث فشل فعلاً مرة ثم أُصلح.
- طُبّعت نهايات سطور `lib/…` الملفين إلى LF (كالفهرس) لأن الشجرة CRLF؛ لا يظهر في الفرق.

## 4) ما لم يتحقق

- لم تُشغَّل اختبارات `*_pg_*` (تحتاج PostgreSQL) ولا اختبارات widget المرتبطة بالاسم (`manager_approval_dialog` وغيرها) ولا باقي `test/` خارج ما ذُكر.
- لم يُشغَّل `run_full_gate.ps1` (ممنوع). لم تُجرَّب الواجهة الحية ولا هاتف حقيقي (ز) فقط عبر عميل الاختبار.
- `flutter test` أخرج «Got dependencies!» تلقائياً؛ `pubspec.lock` لم يتغيّر (لا يظهر في `git status`).

## 5) الخطوة التالية

مراجعة القائد لقرارَي `approval:anon` وعدم تصفير السقف عند النجاح، ثم قرار المالك بشأن `wh_doc_approval`.
