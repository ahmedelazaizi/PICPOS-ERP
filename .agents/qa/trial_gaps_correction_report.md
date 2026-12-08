# تقرير تصحيح مراجعة حدود التجربة — 17/11/2026

الحزمة الأولى للعيوب DEFECT-080..083 **رُفضت** في [مراجعة خارجية](<.agents/qa/review_trial_gaps.md>)؛ هذا تصحيح لها، وليس ادعاء قبول مستقل. لا commit ولا push. النسخ السابقة للتعديل تحت `D:\qa\backup-trialgaps2\`، وسجلات هذه الجولة تحت `D:\qa\logs\trialgaps2_*`.

## النتيجة لكل ملاحظة

| الملاحظة | ما تغيّر والدليل |
|---|---|
| F1 | استعادة `referenceType/referenceId/isAutoPosted` في [api_data_accounting.dart:201–203،248–261](<lib/services/api/data/api_data_accounting.dart#L201-L261>). فُصل العدّ عن التصنيف بوسم خادم في `idempotency_key`؛ فحص العدد/الإدراج/الوسم في معاملة واحدة في [server_journal_source.dart:19–35](<lib/services/api/server_journal_source.dart#L19-L35>)، وعدّه مرة واحدة في [trial_usage_dao.dart:10–21](<lib/data/database/daos/trial_usage_dao.dart#L10-L21>). المسار غير التجريبي يرجع مباشرة إلى DAO القديم بلا وسم أو تجاوز حقول. رفض الدفع 402 يُبلّغ واجهة التجربة ويعاد رميه في [accounting_dao_writes.dart:687](<lib/data/database/daos/accounting_dao_writes.dart#L687>) و[اعتماد المسودة:1854](<lib/data/database/daos/accounting_dao_writes.dart#L1854>) عبر [trial_journal_sync.dart:32–65](<lib/data/database/trial_journal_sync.dart#L32-L65>). |
| F2 | إعادة تمرير حقول التصنيف تعيد [حارس DAO:130–178](<lib/data/database/daos/accounting_dao_writes.dart#L130-L178>) للمرجع والأسماء البديلة وإعفاءات `opening_balance/fiscal_open/fiscal_close` من الفترة المغلقة. الاختبارات تثبت إزالة تكرار نسخة مفعّلة رغم اختلاف السطور، وإعفاء الفترة في التجربة والتفعيل. في التجربة لا يُعترف بمعرف مصدر محلي كهوية مستند؛ التصادم غير الموثق يُرفض صراحةً بدلاً من إقرار خاطئ، كما في F3. |
| F3 | حُذفت مطابقة المصدر الرقمي/السطور كلياً؛ الاختيار الصريح هو توصية المراجع: `globalId` للقيد وحده في [api_data_accounting.dart:217–234](<lib/services/api/data/api_data_accounting.dart#L217-L234>). لذلك لا مساواة `double` ولا اعتماد على معرف حساب محلي ولا شرط `is_auto_posted=1` يستبعد السندات. [server_journal_source.dart:37–56](<lib/services/api/server_journal_source.dart#L37-L56>) يمنع حارس المرجع القديم من ابتلاع قيد تجريبي مختلف؛ يرد 409 `journal_source_identity_required`، لا نجاحاً صامتاً. فحص نهائي كشف أن catch العميل القديم يبتلع هذا الرفض الجديد أيضاً؛ أُعيد إنتاجه بحالتي red ثم صُحّح: [trial_journal_sync.dart:10–30](<lib/data/database/trial_journal_sync.dart#L10-L30>) يسجل رفض الهوية كـ`skipped` في سجل التعارضات القائم، فيظهر ضمن غير المحلول، ثم يعيد catch الإنشاء/الاعتماد رمي الرفض. المهمة المؤجلة لا تفقد أثره حتى لو عزلت الاستثناء. التفعيل لا يُنشئ سجلاً ولا يغير تعامله القديم مع 402/409. |
| F4 | **إعفاء انتقالي مقترح منفّذ:** لقطة أكبر هوية قيد عند أول عدّ مفروض، محفوظة مرة واحدة في إعداد المضيف، ثم احتساب تسميات المكتب الجديدة فقط. التنفيذ [trial_journal_upgrade.dart:7–26](<lib/data/database/trial_journal_upgrade.dart#L7-L26>) والحماية من API/المزامنة في [host_owned_setting_keys.dart:5–14](<lib/services/sync/host_owned_setting_keys.dart#L5-L14>). القديم NULL ووسم API لا يُعفيهما cutoff. اختبار حقيقي بـ51 صفاً تاريخياً، ثم جديد ورفض 51، واختبار قاعدة على القرص وإعادة فتحها. **يلزم تأكيد المالك للسياسة**؛ التفاصيل والأثر على السحب الأول في [trial_limits.md](<.agents/qa/trial_limits.md#L12-L16>). |
| F5 | [trial_limits.dart:80–93](<lib/core/trial/trial_limits.dart#L80-L93>) يعيد `error: 'trial_limit_reached'` والنص العربي في `message`. اختبارات المسار العام وغلافَي المستودع تقرأ الرد عبر محلّل [حزمة العميل](<packages/picpos_api_client/lib/src/api_error.dart#L87-L117>) الفعلي وتثبت `retryable=false`. فُحص [wh_outbox.dart:170–192](<mobile_warehouse/lib/sync/wh_outbox.dart#L170-L192>) قراءةً: يرفض نهائياً؛ لم يُعدَّل كود الهاتف. تأكيدا العقد القديم في [trial_limits_test.dart:273–278](<test/unit/trial_limits_test.dart#L273-L278>) و[j14_trial_limits_http_test.dart:86–91](<test/http_e2e/j14_trial_limits_http_test.dart#L86-L91>) صُحّحا إلى الرمز والرسالة المنفصلين. |
| F6 | **توثيق فقط** للسباق الموروث بين عمليات PostgreSQL متعددة تحت READ COMMITTED؛ لا قفل جديد ولا ادعاء إصلاحه. [trial_limits.md:36–37](<.agents/qa/trial_limits.md#L36-L37>). |
| F7 | **قرار مالك معلّق، لم تتغير القاعدة:** هل تُحسب `transfer_receipt/transfer_payment` يدوياً، أم يقيد حساب الخزينة بالنقد/البنك، أم يستمر الاستثناء؟ [trial_limits.md:39–40](<.agents/qa/trial_limits.md#L39-L40>). |
| F8 | أُزيل ضجيج التنسيق السابق من ملفَي الحارس/العدّاد. لم تُعد بناء شاشات المكتب أو تُفرض إعادة تنسيق عليها؛ أضيف حارس اتفاق مفردات القوائم الثلاث في [manual_journal_sources_test.dart:7–20](<test/structural/manual_journal_sources_test.dart#L7-L20>) بدلاً من توسيع تعديل الواجهات. تظل القوائم النصية مكررة، لكن إضافة نوع غير محسوب تفشل هذا الفحص. لا تعديل لأي baseline. |

بقي إصلاح الصنف البديل السليم من DEFECT-080 كما هو: [api_handler_base.dart:619](<lib/services/api/api_handler_base.dart#L619>) يستعمل `insertProduct`. حُدّثت إدخالات العيوب الأربعة في [السجل](<.agents/qa/defects_register.md>) بتمييز نتائج الجولة الأولى المرفوضة عن التصحيح.

## الأوامر والنتائج الفعلية

كل استدعاء Flutter استعمل القفل العالمي، في الخلفية مع سجلات واستعلامات حالة قصيرة. استعمل سكربت HTTP قفله الداخلي. الأوامر من `D:\PICPOS-ERP`؛ `*> <log>` لحفظ stdout/stderr تحت `D:\qa\logs`.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_gaps_test.dart --no-pub -r expanded
```
- **red قبل التصحيح:** 9 ناجحة/16 فاشلة، exit 1؛ التصنيف والتكرار على النسخة المفعّلة وحقل `error` في [trialgaps2_red.log](<D:/qa/logs/trialgaps2_red.log>).
- **green أولي:** 36 ناجحة، exit 0، في [trialgaps2_green1.log](<D:/qa/logs/trialgaps2_green1.log>).

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_journal_push_refusal_test.dart test/qa_e2e/trial_gaps_test.dart --no-pub --plain-name 'trial' -r expanded
```
- **red إضافي:** 4 فاشلة، exit 1؛ 51 بدلاً من 0 للصفوف القديمة، وابتلاع رفض الإنشاء/الاعتماد وعدم إخطار المهمة المؤجلة. [trialgaps2_red_upgrade_sync.log](<D:/qa/logs/trialgaps2_red_upgrade_sync.log>).

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_gaps_test.dart test/qa_e2e/trial_journal_push_refusal_test.dart --no-pub -r expanded
```
- **41 ناجحة، exit 0** في [trialgaps2_green2.log](<D:/qa/logs/trialgaps2_green2.log>).

```powershell
$targets = Get-Content -LiteralPath D:\qa\logs\trialgaps2_existing34.txt
& D:\qa\tools\flutter_serial.ps1 flutter test @targets --no-pub -r expanded
```
- القائمة [trialgaps2_existing34.txt](<D:/qa/logs/trialgaps2_existing34.txt>) هي الملفات القديمة الـ34 المحتوية `trial` دون حساسية حالة الأحرف، عدا ملفات التصحيح الجديدة والمساعدات غير الاختبارية.
- الجولة الأولى: 207 ناجحة/34 متجاوزة/فشل واحد، exit 1؛ تأكيد قديم يطلب رسالة عربية في `error`، في [trialgaps2_existing34.log](<D:/qa/logs/trialgaps2_existing34.log>). صُحح التأكيد إلى العقد المطلوب ولم تُخفف الاستجابة أو الاختبارات.
- إعادة المجموعة قبل آخر تصحيح: 208 ناجحة/34 متجاوزة، exit 0، في [trialgaps2_existing34_final.log](<D:/qa/logs/trialgaps2_existing34_final.log#L24161>).
- **إعادة نهائية بعد آخر تصحيح: 208 ناجحة/34 متجاوزة، exit 0** في [trialgaps2_existing34_complete.log](<D:/qa/logs/trialgaps2_existing34_complete.log#L24315>).

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e --no-pub -r expanded
& D:\qa\tools\flutter_serial.ps1 flutter test test/structural --no-pub -r expanded
```
- QA الأول: 598 ناجحة/skip موروث واحد DEFECT-028، exit 0، في [trialgaps2_qa_e2e.log](<D:/qa/logs/trialgaps2_qa_e2e.log#L76249>).
- **QA النهائي بعد آخر تصحيح: 602 ناجحة/skip موروث واحد DEFECT-028، exit 0** في [trialgaps2_qa_e2e_complete.log](<D:/qa/logs/trialgaps2_qa_e2e_complete.log#L76539>).
- Structural الأول: 924 ناجحة، exit 0، في [trialgaps2_structural.log](<D:/qa/logs/trialgaps2_structural.log#L1154>).
- **Structural النهائي: 924 ناجحة، exit 0** بعد آخر تصحيح في [trialgaps2_structural_complete.log](<D:/qa/logs/trialgaps2_structural_complete.log#L1151>)؛ شمل `file_size_ratchet` دون رفع baseline.

```powershell
$targets = Get-Content -LiteralPath D:\qa\logs\trialgaps2_permissions.txt
& D:\qa\tools\flutter_serial.ps1 flutter test @targets --no-pub -r expanded
```
- **84 ملفاً، 714 ناجحة/2 متجاوزتان موسومتان PostgreSQL، exit 0** في الجولة الأولى [هنا](<D:/qa/logs/trialgaps2_permissions.log#L23835>)، وبالنتيجة نفسها **بعد آخر تصحيح** في [trialgaps2_permissions_complete.log](<D:/qa/logs/trialgaps2_permissions_complete.log#L24136>). [القائمة الكاملة](<D:/qa/logs/trialgaps2_permissions.txt>) تشمل role grants وpermission/gate واختبارات API الأمنية. الملفان الموسومان لم يُفعّلا في هذه المجموعة، لكنهما شُغلا صراحةً في مجموعة PostgreSQL المنفصلة أدناه.

```powershell
$targets = Get-Content -LiteralPath D:\qa\logs\trialgaps2_extra_gates.txt
& D:\qa\tools\flutter_serial.ps1 flutter test @targets --no-pub -r expanded
```
- **14 ملف gate إضافياً، 72 ناجحة، exit 0**؛ [القائمة](<D:/qa/logs/trialgaps2_extra_gates.txt>) و[السجل](<D:/qa/logs/trialgaps2_extra_gates.log#L1082>). استُبعدت المطابقات الاسمية الكاذبة `aggregates`؛ بوابات structural الأخرى ضمن مجلد structural الكامل.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter analyze lib
& .\tool\pg\run_http_e2e.ps1 -LogDirectory D:\qa\logs -MaintenanceDatabase picpos_qa_trialgaps
```
- **التحليل: exit 1، لا يُسمّى نجاحاً نظيفاً.** فقط معلومتان معروفتان `use_build_context_synchronously`، بلا أخطاء أو تحذيرات: [purchase_returns_picpos_logic.dart:48](<lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart#L48>) و[sales_returns_picpos_logic.dart:84](<lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart#L84>). [السجل الأول](<D:/qa/logs/trialgaps2_analyze.log#L4-L7>)، مدة 103.6s بخلاف انتظار القفل. **أعيد بعد آخر تصحيح**: exit 1 بالمعلومتين نفسيهما فقط، بلا أخطاء أو تحذيرات جديدة، 101.2s في [trialgaps2_analyze_complete.log](<D:/qa/logs/trialgaps2_analyze_complete.log#L4-L7>).
- **HTTP الأول: 56 ناجحة/فشل واحد، exit 1** في [http_e2e_20261117_020933.log](<D:/qa/logs/http_e2e_20261117_020933.log#L19645-L19652>) و[ملخصه](<D:/qa/logs/trialgaps2_http_runner.log>). الفشل الوحيد J14: تأكيد قديم يطلب الرسالة العربية في `error`. صُحّح [j14_trial_limits_http_test.dart:86–91](<test/http_e2e/j14_trial_limits_http_test.dart#L86-L91>) إلى رمز ثابت و`message` عربية، مع نسخة احتياطية قبل التعديل. أعيد إطلاق **المجموعة كاملة** بالأمر نفسه؛ النتيجة الثانية وإعادة J11 المعزولة أدناه.
- **HTTP الثاني: 56 ناجحة/فشل واحد J11.2، exit 1** في [السجل](<D:/qa/logs/http_e2e_20261117_022923.log#L15286-L15293>) و[الملخص](<D:/qa/logs/trialgaps2_http_runner_final.log>). J14 والعقد المصحح والتفعيل نجحت؛ سبب تأكيد J11.2 هو `r.isSuccess=false` مع عدم توفر مخزون «صنف أ» في fixture، ولم يُعدّل الاختبار أو الانتظار أو قاعدة البيع.
- J11.2 كان قد نجح في الجولة الأولى؛ في الثانية أُعيد **ملفه وحده** بالسكربت المطلوب كما يلي، ونجحت **5/5، EXIT=0** في [trialgaps2_j11_isolated.log](<D:/qa/logs/trialgaps2_j11_isolated.log#L1146-L1147>). لم تُسمَّ المجموعة الكاملة exit 0، ولم يُخفَ الفشل المتذبذب.

```powershell
& .\tool\pg\run_http_file.ps1 -Name j11_delta_pull_http_test.dart -Dsn 'postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_http'
```
- حُفظ سجل J11 السابق قبل أن يعيد السكربت الكتابة إلى اسمه الثابت، تحت `D:\qa\backup-trialgaps2\external-logs\`. بقيت نسخة نتيجة هذه الجولة باسم منفصل في السجل المرتبط أعلاه.
- PostgreSQL محصور في `127.0.0.1:55432`، مستخدم `picpos_test`، و`picpos_qa_http` مع صيانة على `picpos_qa_trialgaps`. لا اتصال بـ5432/5433. كانت قاعدة HTTP موجودة ولا جلسات نشطة عليها قبل الإطلاق؛ نتيجة J11.2 وإعادته المنفردة موثقتان أعلاه.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_gaps_test.dart test/qa_e2e/trial_journal_push_refusal_test.dart test/qa_e2e/trial_journal_counter_persistence_test.dart test/structural/manual_journal_sources_test.dart --no-pub -r expanded
```
- الجولة قبل إغلاق catch الهوية: **45 ناجحة، exit 0** في [trialgaps2_focused_final.log](<D:/qa/logs/trialgaps2_focused_final.log#L3515>).
- **النهائية بعد إغلاقه: 49 ناجحة، exit 0** في [trialgaps2_focused_complete.log](<D:/qa/logs/trialgaps2_focused_complete.log#L3813>). تشمل الإقرار بالهوية الثابتة، عدم ابتلاع 409 في الإنشاء والاعتماد، بقاء أثر المهمة المؤجلة في التعارضات غير المحلولة، وغياب أثر 402/409 الجديد في التفعيل؛ وحارس القوائم متسامح مع فروق المسافات والتنسيق.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_journal_push_refusal_test.dart --no-pub --plain-name 'source identity refusal' -r expanded
```
- **red قبل آخر تصحيح F3: حالتان فاشلتان، exit 1**؛ الإنشاء لا يرمي 409، والمهمة المؤجلة لا تترك تعارضاً. [trialgaps2_red_identity_push.log](<D:/qa/logs/trialgaps2_red_identity_push.log#L71-L150>). لم يُحوّل تعارض الهوية إلى خطأ حصة أو نجاح.

```powershell
$env:PG_TEST_DSN = 'postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_trialgaps2_permissions_20261117'
& D:\qa\tools\flutter_serial.ps1 flutter test test/integration_pg/pg_permission_backfill_idempotent_pg_test.dart test/integration_pg/pg_startup_permission_sync_pg_test.dart --no-pub --tags pg --run-skipped --concurrency=1 -r expanded
```
- **6 ناجحة، exit 0** لملفَي PostgreSQL المتجاوزين في مجموعة الأذونات، بعد تفعيلهما صراحةً: [trialgaps2_pg_permissions.log](<D:/qa/logs/trialgaps2_pg_permissions.log#L2942>). خُصصت لهما قاعدة جديدة بعد التحقق أنها غير موجودة؛ أُنشئت ثم **حُذفت القاعدة الجديدة وحدها** في `finally` بنجاح ([سجل الإنشاء/الحذف](<D:/qa/logs/trialgaps2_pg_permissions_setup.log>)). لا إعادة استخدام أو مسح لقاعدة مملوكة لعمل آخر.

```powershell
git -c core.whitespace=cr-at-eol diff --check
```
- exit 0. الفحص الافتراضي السابق أبلغ عن CRLF في السطور المضافة من [سجل العيوب](<.agents/qa/defects_register.md>)، بما فيها سطر 632 السابق لهذه المهمة والمملوك لعمل الهاتف؛ لم يُعد تنسيق الملف كله أو يُمس عمل الهاتف. الفحص الواعي بـCRLF لا يرى مخالفات أخرى.

## حدود التحقق والقرارات المتبقية
- **F4:** تأكيد إعفاء تسميات المكتب التاريخية وفق cutoff لأول عدّ مفروض؛ ليس قراراً منسوباً للمالك مسبقاً.
- **F7:** اختيار سياسة سند التحويل، بلا تغيير غير مأذون.
- **F6:** السباق متعدد العمليات موثّق ولم يُصلح أو يُختبر كاختبار تنافس متعدد العمليات.
- **رفض الدفع بعد الالتزام:** أصبح ظاهراً لا نجاحاً صامتاً، لكنه ليس rollback موزعاً. القيد المحلي الملتزم يحتاج تسوية/إعادة مزامنة عند الرفض؛ اختبارات الرفض تثبت بقاءه ولا تدّعي اختفاءه.
- لم تُشغّل اختبارات mobile* أو تُعدّل ملفات الهاتف بسبب ملكية العامل الآخر. تحقق 402 استعمل حزمة العميل الفعلية من اختبارات الجذر وقراءة فرع الرفض في صندوق المستودع.
- لا حكم قبول مستقل: المطلوب مراجعة القائد وإعادة فحوصه.

## عمل الآخرين المحفوظ
لم تُعدّل التغييرات غير التابعة للمهمة أو تُرجع: [PDF خطة الملصق](<docs/plans/scale_label_2026-11-03/scale_label_preview.pdf>)؛ [نصوص الإدارة](<mobile_admin/lib/l10n/strings.dart>)؛ [نصوص الكاشير](<mobile_pos/lib/l10n/strings.dart>)؛ [pos_manager_approval.dart](<mobile_pos/lib/screens/pos_manager_approval.dart>)؛ [returns_page.dart](<mobile_pos/lib/screens/returns_page.dart>)؛ [sale_page.dart](<mobile_pos/lib/screens/sale_page.dart>)؛ والملفات غير المتعقبة [user_facing_strings_test.dart](<mobile_admin/test/user_facing_strings_test.dart>) و[user_facing_error.dart](<mobile_pos/lib/l10n/user_facing_error.dart>) و[user_facing_errors_test.dart](<mobile_pos/test/user_facing_errors_test.dart>) و[phone_visual_review.md](<.agents/qa/phone_visual_review.md>).

تُركت مجلدات المالك `.agents/egm/`, `.agents/guide-work/`, `.agents/pos-buttons/`, `Cairo,Noto_Naskh_Arabic/`, `backups/`, `design-mockups/`, `logs/`، ومجلدا [تصميم شاشات فواتير PicPos-handoff](<تصميم شاشات فواتير PicPos-handoff/>) و[صور لاعادة تصميم الشاشات الموضحه](<صور لاعادة تصميم الشاشات الموضحه/>) و[طلب مراجعه.txt](<طلب مراجعه.txt>) وكل `docs/plans/**` دون فحص محتوى أو تعديل. لم يُعدَّل [الروتين المرفق](<.agents/qa/free_workers_routine.md>) أو [المراجعة المرفقة](<.agents/qa/review_trial_gaps.md>). لا reset/checkout/حذف لعمل قائم.
