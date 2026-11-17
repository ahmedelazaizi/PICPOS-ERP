# تقرير F7 — احتساب سندات التحويل ضمن حد التجربة — 17/11/2026

الحالة: نُفّذ الإصلاح، والتحقق الأوسع جارٍ. لا commit ولا push. بدأ العمل نحو 05:00 بتوقيت الجهاز. النسخ السابقة لكل ملف موجود عُدّل تحت `D:\qa\backup-trialF7\`، والسجلات تحت `D:\qa\logs\trialF7_*`.

## القرار والتنفيذ

- أقرّ المالك F4: لقطة cutoff ثابتة لأول عدّ مفروض؛ لم يُعدّل حفظ العلامة أو ملكيتها.
- حسم F7: القيود اليدوية + سندات التحويل المحاسبي = حد مشترك 50. السند يستهلك خانة قيد واحدة، لا خانتين لسطريه.
- السبب الجذري: نوع المستند `transfer_receipt/transfer_payment`، لكن مرجع قيده `receipt_voucher/payment_voucher`. لذلك لم تكفِ إضافة أسماء التحويل إلى قائمة أنواع المكتب.
- [trial_transfer_journal.dart:9–44](<lib/data/database/trial_transfer_journal.dart#L9-L44>) ملف عادي مستقل: يحل المصدر من صف `safe_transactions` المرتبط، بمفردات التحويل القائمة، دون تبديل حقول الأستاذ. يُعدّ أيضاً مرجع التحويل المباشر عندما يكون يدوياً.
- [accounting_dao_writes.dart:110–113](<lib/data/database/daos/accounting_dao_writes.dart#L110-L113>) يستعمل التصنيف قبل الكتابة داخل المعاملة. [trial_usage_dao.dart:10–23](<lib/data/database/daos/trial_usage_dao.dart#L10-L23>) يضيف التحويلات بعد cutoff إلى اتحاد العدّ؛ وسم API لا يُحسب مرتين. [database.dart:24](<lib/data/database/database.dart#L24>) يربط الملف الجديد فقط؛ لا رفع baseline.
- لم تتغير كتابة السند نفسها أو حقول تصنيفه أو globalId. في التثبيت المفعّل لا استعلام تصنيف مستند إضافياً؛ حارس الحد يبقى no-op. لم تُغيّر قواعد الخادم التي تمنع ادعاء مصدر/علم آلي، ولا هوية إقرار `globalId`.
- مسار [API السندات](<lib/services/api/api_voucher_handler.dart#L181-L208>) يصل إلى DAO نفسه؛ رفضه يمر عبر `ApiErrors.fail` إلى `TrialLimitException`/HTTP 402 `trial_limit_reached` بالأعداد المتبقية. [العميل](<lib/services/interceptor/cwi_vouchers.dart#L85-L102>) لا يصفّ الرفض النهائي كعطل شبكة؛ إعادة صندوق الصادر تستعمل المسار نفسه.
- [trial_transfer_vouchers_test.dart](<test/qa_e2e/trial_transfer_vouchers_test.dart>) يغطي الاتجاهين، DAO/API، التفعيل، cutoff، العدّ مرة واحدة، 25+25، الإعادة، رفض العميل المباشر وصندوق الصادر. ويضيف ضبطاً للسندات النقدية العادية عند الامتلاء.
- بحث حرفي شامل داخل اختبارات الجذر لم يجد استثناءً قديماً بأسماء `transfer_receipt/transfer_payment`. التأكيد الأقرب في [trial_gaps_test.dart:522–546](<test/qa_e2e/trial_gaps_test.dart#L522-L546>) كان يعفي مراجع سندات عامة؛ عُدّل اسمه عمداً إلى `standard non-transfer`، دون تخفيف تأكيداته.
- حُدّث [trial_limits.md](<.agents/qa/trial_limits.md>) بالقرارين وقاعدة العدّ، وأُضيف DEFECT-084 بحالة «مُصلَح — بانتظار إعادة اختبار» في [سجل العيوب](<.agents/qa/defects_register.md>).

## الأوامر والنتائج الفعلية

كل Flutter عبر القفل العالمي وفي الخلفية مع سجل. سكربت HTTP يستعمل القفل داخلياً.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_transfer_vouchers_test.dart --no-pub -r expanded
```

- المحاولة الأولى: exit 1 بسبب استيراد ملف part في الاختبار؛ صُحّح إلى المكتبة الحاوية قبل إعادة التشغيل. ليست دليلاً على عيب الإنتاج.
- red قبل الإصلاح: 0 ناجحة / 12 فاشلة، exit 1. العدد 0 بدل 1، قبول 51 على DAO/API، 25+25 تعطي 25، والطابور `synced` بدل `dead_letter`. [السجل](<D:/qa/logs/trialF7_red2_readable.log>).

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_transfer_vouchers_test.dart test/qa_e2e/trial_gaps_test.dart test/structural/file_size_ratchet_test.dart --no-pub -r expanded
```

- green الأول: 50 ناجحة، exit 0. [السجل](<D:/qa/logs/trialF7_green1_readable.log#L4524>). لم تتغير baselines.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_transfer_vouchers_test.dart test/qa_e2e/trial_gaps_test.dart test/integration/client_voucher_server_endpoint_test.dart --no-pub -r expanded
```

- 56 ناجحة، exit 0 في [السجل](<D:/qa/logs/trialF7_focused_readable.log#L6935>). سبقت هذه الجولة إضافة تأكيدات العميل المباشر وضبط السندات النقدية؛ الفحوص اللاحقة هي المرجع النهائي لها.

```powershell
& .\tool\pg\run_http_e2e.ps1 -LogDirectory D:\qa\logs -MaintenanceDatabase picpos_qa_trialgaps
```

- HTTP الكامل: **57 ناجحة، exit 0**، ويشمل J11.2 بلا فشل. [السجل الكامل](<D:/qa/logs/http_e2e_20261117_051154.log#L20121-L20123>) و[ملخص المشغّل](<D:/qa/logs/trialF7_http_runner_readable.log>). لم تلزم إعادة J11 منفردة لأن الجولة الكاملة نجحت من أول محاولة في هذه المهمة.

```powershell
$targets = @([IO.File]::ReadAllLines('D:\qa\logs\trialF7_trial_targets.txt'))
& D:\qa\tools\flutter_serial.ps1 flutter test @targets --no-pub -r expanded
```

- الملفات المطابقة لـ`trial` دون حساسية حالة الأحرف: **39 ملفاً، 270 ناجحة / 34 متجاوزة، exit 0**. [القائمة](<D:/qa/logs/trialF7_trial_targets.txt>) و[السجل](<D:/qa/logs/trialF7_existing_trial_readable.log#L31485>). تشمل النسخة النهائية من الاختبار الجديد وتأكيدات العميل المباشر وضبط السندات النقدية. التجاوزات القائمة تشمل tags PostgreSQL واختبارات audit المؤجلة للمالك وcloud/print الاختيارية؛ لم نضف skip أو نخفف تأكيداً.

```powershell
$env:PG_TEST_DSN = 'postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_trialf7_permissions_20261117_0515'
& D:\qa\tools\flutter_serial.ps1 flutter test test/integration_pg/pg_permission_backfill_idempotent_pg_test.dart test/integration_pg/pg_startup_permission_sync_pg_test.dart --no-pub --tags pg --run-skipped --concurrency=1 -r expanded
```

- PostgreSQL للأذونات: **6 ناجحة، exit 0** في [السجل](<D:/qa/logs/trialF7_pg_permissions_readable.log#L2942>). فُحص غياب القاعدة المخصصة قبل إنشائها، ثم حُذفت القاعدة الجديدة وحدها في `finally` بنجاح؛ [سجل الإنشاء/الحذف](<D:/qa/logs/trialF7_pg_setup_readable.log>). لا إعادة استخدام أو حذف لقاعدة عامل آخر.

بقية التحقق الأوسع قيد الجمع؛ لا يُدّعى اجتياز أي مجموعة قبل قراءة خرجها.

## الحدود وعمل الآخرين

- PostgreSQL حصراً `127.0.0.1:55432`، مستخدم `picpos_test` وكلمة الاختبار، وقواعد `picpos_qa_*`. لا اتصال بـ5432/5433. قاعدة HTTP كانت قائمة ولم توجد جلسة عليها قبل الإطلاق؛ لم نُسقط قاعدة قائمة أو نغيّر بيانات هاتف.
- بقي F6 (سباق PostgreSQL بين عمليات مستقلة) خارج النطاق كما طلب المالك؛ لا ادعاء أمان تنافس متعدد العمليات.
- بقي حد رفض دفع القيد المحلي بعد COMMIT دون rollback موزّع كما هو موثّق سابقاً؛ هذه المهمة لا تصلح ذلك.
- لم تُمس ملفات `mobile*/` أو `tool/phone_e2e/` أو مجلدات المالك أو `docs/plans/**`. التغييرات غير التابعة للمهمة تُركت كما هي: [phone_auto_tests.md](<.agents/qa/phone_auto_tests.md>)، [phone_e2e_report.md](<.agents/qa/phone_e2e_report.md>)، [scale_label_preview.pdf](<docs/plans/scale_label_2026-11-03/scale_label_preview.pdf>)، [cashier_journeys.dart](<mobile_pos/integration_test/support/cashier_journeys.dart>)، [serve_phoneauto_test.dart](<test/phone_e2e/serve_phoneauto_test.dart>)، [assert_auto.ps1](<tool/phone_e2e/assert_auto.ps1>)، [phone_driver.dart](<tool/phone_e2e/dart/phone_driver.dart>)، [run_on_device.ps1](<tool/phone_e2e/run_on_device.ps1>)، [start_auto_host.ps1](<tool/phone_e2e/start_auto_host.ps1>)، [ui.ps1](<tool/phone_e2e/ui.ps1>)، و[serve_host_release_lock.ps1](<tool/phone_e2e/serve_host_release_lock.ps1>). هذه أسماء من حالة git فقط؛ لم تُفحص محتويات الملفات المحظورة أو تُرجع أو يُحفظ فوقها.
- يلزم مراجعة القائد وإعادة اختبار مستقلة؛ لا قرار مالك آخر معلّق لـF4/F7.
