# تقرير تشغيل اختبارات PostgreSQL (الخادم السحابي + المتخطّاة)

التاريخ: 2026-12-09. لم يُعدَّل أي ملف متتبَّع، ولم يُستعمل Git للكتابة. السجلات في `D:\qa\pg_run\`.

## البيئة
- الحاوية: `picpos-cloud-test-postgres-1` (PostgreSQL 16.15) على `127.0.0.1:55432` فقط. لم تُلمس 5432 ولا 5433 ولا 55433 ولا أي PostgreSQL مثبّت (`psql.exe` المحلي موجود لكن لم يُستعمل).
- قاعدة `picpos_cloud` فيها جدول `public` (38 جدولاً) وسكيمتان يتيمتان `t_*` من تشغيلات سابقة. لم تُستعمل ولم تُمسّ.
- أُنشئت قاعدتان مؤقتتان بـ `docker exec ... psql` ثم أُسقطتا بعد الانتهاء (تحقّقت أن القائمة النهائية: `postgres, picpos_cloud, template1, template0`):
  - `picpos_qa_20261209_144202` لاختبارات الخادم. المستخدم superuser في الحاوية فلا حاجة لمستخدم جديد.
  - `picpos_qa_http_<تاريخ>` لاختبارات HTTP. السبب: `pg_fleet.dart:183` ينفّذ `DROP SCHEMA public CASCADE` على قاعدة `PG_TEST_DSN`.
- الترحيلات تُطبَّق تلقائياً من `CloudDatabase.open` (`migrations.dart`) داخل سكيما لكل اختبار (`t_<timestamp>`)، فلا حاجة لإعداد يدوي.
- المتغيّرات: `TEST_DB_HOST=127.0.0.1`، `TEST_DB_PORT=55432`، `TEST_DB_USER=picpos`، `TEST_DB_PASSWORD` (من compose)، `TEST_DB_NAME=<القاعدة المؤقتة>`. و`PG_TEST_DSN` لاختبارات HTTP (كلمة المرور من compose). تحقّقت أن السجلات لا تحوي كلمة المرور.

## (2) مجموعة اختبارات الخادم كاملة
الأمر (من `D:\PICPOS-ERP\server`):
`D:\qa\tools\flutter_serial.ps1 dart test -r expanded`
النتيجة: **199 نجاح، 0 فشل، 3 تخطٍّ، EXIT=0** (حوالي 28 دقيقة). السجل `server_full.log`.
المتخطّاة الثلاثة هي اختبارات `cond_grant_*` الموسومة `skip` أدناه.
شملت المجموعة `cloud_config_db_password_test.dart` (DB_PASSWORD يفشل مغلقاً) و`cond_grant_*` النقية (`canExecute`) و`m1/m3/m4/m5/m6` و`security_hardening` وغيرها، وكلها نجحت.

`run_pg_suite.ps1` لم يُشغَّل: يشترط `C:\Program Files\PostgreSQL\18\bin\psql.exe` و`pg_ctl` ومجلد `D:\qa\pg-test\data`، ويتصل بالمستخدم `picpos_test`، وهو يشغّل اختبارات التطبيق الجذرية (`test/integration_pg` و`test/e2e`) وليس `server/test`. هذا يعني نسخة PostgreSQL المثبّتة محلياً، وهي ممنوعة.

## (3) الاختبارات الموسومة `skip` بسبب PostgreSQL
وُجدت ثلاثة في `server/test` (أجسامها `() {}` فارغة أصلاً، فرفع الوسم وحده لا يثبت شيئاً):

| الاختبار | الملف | رفع `skip` فقط | فحص حقيقي على PG |
|---|---|---|---|
| `syncUsers`: بلا الكود ولا `cond:الكود` تُبطَل الأجهزة | `cond_grant_semantics_test.dart` | نجح (جسم فارغ) | **نجح** |
| `AdminCommands.create` بمستخدم مشروط ⇒ 403 `approval_required` | `cond_grant_semantics_test.dart` | نجح (جسم فارغ) | **نجح** |
| إدخال الأمر في الطابور بكل مخفّفاته | `cond_grant_mitigations_test.dart` | نجح (جسم فارغ) | **نجح** جزئياً (المسارات: مشروط/بلا منح/كامل؛ بلا فحص PIN/انتهاء/تكرار، وهذه مغطّاة في `m3`/`m4`) |

الطريقة: نسختان من الملفين في `D:\qa\pg_run\unskipped\` مع إزالة وسم `skip` فقط. الاستيراد `package:picpos_cloud/...` يعمل لأن الأمر يُشغَّل من `server` (إعداد الحزم هناك). اختبارات قراءة المصدر تستعمل `File('lib/src/...')` نسبةً لـ`server` فتعمل كذلك. أُضيف ملف فحص حقيقي `cond_grant_pg_probe_test.dart` (خارج المستودع) يستعمل `Harness` عبر مسار `file:///` ويغطي المشاهد الثلاثة بتنفيذ فعلي:
- `[cond:mobile_admin_access]` وحده ⇒ `devicesRevoked: 0` والجهاز غير مبطل. ثم صلاحية بلا الكود ولا `cond:` ⇒ `devicesRevoked: 1` والجهاز مبطل.
- `[mobile_admin_access, approve_journal, cond:approve_journal]` + `journal.approve` ⇒ 403 `approval_required`، و`relay_queue` فارغ.
- بلا منح ⇒ 403 `permission_denied`. منح كامل ⇒ مقبول (200/201/202) وصف واحد في `relay_queue`.

الأمر: `dart test D:\qa\pg_run\unskipped\cond_grant_semantics_test.dart D:\qa\pg_run\unskipped\cond_grant_mitigations_test.dart D:\qa\pg_run\unskipped\cond_grant_pg_probe_test.dart -r expanded`
النتيجة: **42 نجاح، 0 فشل، 0 تخطٍّ، EXIT=0**. السجل `unskipped.log`.

لم أشغّل اختبارات `skip` في `test/**` الجذر (مثل `phase6_statements_pg_parity_test.dart` و`fs16_sales_report_profit_pg_test.dart` بسبب «isolated PostgreSQL fixture»): ليست من مهمة الخادم السحابي، وتحتاج fixture خاصاً بالتطبيق الجذري. **لم تُشغَّل ولم تُقيَّم.**

## (4) اختبارات HTTP الشاملة
- `run_http_e2e.ps1` و`run_http_file.ps1`: **لم تُشغَّلا كما هما**. الأول يشترط `psql.exe`/`pg_ctl` المحليين ومجلد `D:\qa\pg-test\data` والمستخدم `picpos_test`، وهذا PostgreSQL محلي مثبّت ممنوع. الثاني يكتب في `D:\qa\logs` خارج المسموح، وDSN الافتراضي فيه لمستخدم `picpos_test`.
- لا توجد ملفات باسم `api_sale_*` أو `api_expense_*`. أقرب ما يخص المبيعات والمشتريات والمنح: `j01_04_sales_http_test.dart` (إقران وصلاحيات ومنح مثل `pos_payment_credit` وبيع نقدي/آجل/مختلط) و`j07_purchase_http_test.dart`. لا يوجد ملف مصروفات.
- شُغّل ما يكافئ أمر السكربت دون تعديل (مع `PG_TEST_DSN` إلى قاعدة مؤقتة على 55432):
  `D:\qa\tools\flutter_serial.ps1 flutter test test/http_e2e/j01_04_sales_http_test.dart test/http_e2e/j07_purchase_http_test.dart --no-pub --tags needs_postgres --run-skipped --concurrency=1 -r expanded`
- النتيجة: **16 نجاح (11 + 5)، 0 فشل، 0 تخطٍّ، EXIT=0**. السجل `http_e2e_sales_purchase.log`.
- ملاحظة: الإعداد يمرّر `port: 8080` لـ`ActivationPlan` (`pg_fleet.dart:271`) والمنفذ الفعلي يُقرأ من `main.serve()`. المنفذ 8080 لم يكن مشغولاً أثناء التشغيل، ولا أثر على قواعد البيانات.
- باقي ملفات `test/http_e2e` (j00 وj05 وj06 وj08–j16 وj22–j24) **لم تُشغَّل** (خارج نطاق المبيعات/المشتريات المطلوب).

## الفشل ونسبته إلى الإصلاحات الأخيرة
لا فشل في أي مجموعة شُغّلت. اختبارات DEFECT-306 (`AdminUser.canExecute` وأوامر الإدارة، commit `b2df6e96`) واختبارات فشل كلمة مرور القاعدة مغلقاً (commit `02ea01b7`، `cloud_config_db_password_test.dart`) نجحت. اختبارات الخادم تمرّر كلمة المرور صراحةً عبر `TEST_DB_PASSWORD` (`harness.dart`)، فلا تتأثر بشرط `DB_PASSWORD`. **لم أشغّل `server/bin/server.dart` فعلياً**، فمسار إقلاع الخادم بلا `DB_PASSWORD` مغطّى باختبار الإعداد فقط وليس بإقلاع حقيقي.

## ما لم يُشغَّل
- `tool/pg/run_pg_suite.ps1` و`run_http_e2e.ps1` و`run_http_file.ps1` (تتطلب PostgreSQL محلياً مثبّتاً).
- باقي `test/http_e2e`، واختبارات `test/integration_pg` و`test/e2e` و`test/pg_e2e` و`skip` الجذر.
- لم أقارن بسلوك الكود قبل الإصلاحات عبر checkout (ممنوع)؛ لا حاجة لأنه لا فشل.

## ما ترك أثراً
- ملفات في `D:\qa\pg_run\` فقط (سجلات، نسختا `unskipped`، وملف الفحص).
- القاعدتان المؤقتتان أُسقطتا. السكيمتان اليتيمتان `t_*` في `picpos_cloud` سابقتان لتشغيلي ولم أمسّهما.
