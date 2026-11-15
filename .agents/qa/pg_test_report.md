# اختبار PostgreSQL الحقيقي — PicPos ERP

## البيئة وحدود السلامة

- البداية: `2026-11-14`؛ `HEAD=e70a092cefb16b047e9d4357453a5b5e294c3560`؛ Windows / PowerShell `5.1.26100.9818`.
- Flutter `3.41.2 stable`، Dart `3.11.0` من [بيانات SDK](<D:/Cash/develop/flutter/bin/cache/flutter.version.json>)؛ `drift 2.32.1`, `drift_postgres 1.3.1`, `postgres 3.5.9` من [pubspec.lock](<../../pubspec.lock>). لا تغيير للاعتماديات أو كاشها.
- الخادم الفعلي: `PostgreSQL 18.4`, `127.0.0.1:55432`, المستخدم `picpos_test`؛ لا Docker. تحقق الاستماع بـ`Get-NetTCPConnection -LocalPort 55432 -State Listen`؛ لم يُوقَف الخادم أو يُعَد تشغيله، ولم يُتصل بـ`5432` أو `5433`.
- إعدادات الخادم المقاسة: `fsync=off`, `synchronous_commit=off`, `max_connections=200`, `shared_buffers=128MB`, `deadlock_timeout=1s`؛ [الدليل](<D:/qa/logs/pg_server_settings_0610.log>). هذه بيئة throwaway بلا ضمان ديمومة الإنتاج؛ قياسات الأداء ليست شهادة throughput لإعداد إنتاجي آمن.
- قواعد هذه الجلسة الجديدة: `picpos_qa_existing_0610`, `picpos_qa_cloud_0610`, `picpos_qa_e2e_0610`. استخدام `picpos_qa` للإدارة وإنشاء/حذف قواعد الجلسة فقط، دون تغيير بياناته.
- محرك التطبيق الحقيقي: `AppDatabase.withExecutor(openPostgresConnection(config), isPostgres: true)`؛ لا استبدال SQLite في اختبارات `pg_e2e`. خدمات Riverpod والمستودعات والمحاسبة حقيقية. `SupabaseDatabase` مسار ويب مختلف، وليس محرك PG لسطح المكتب.
- [QaWorld](<../../test/qa_e2e/qa_world.dart>) و`ScenarioWorld` يثبّتان `AppDatabase.forTesting()` داخل منشئات خاصة؛ لذلك أُعيد تركيب الحد الأدنى من الخدمات في [pg_world.dart](<../../test/pg_e2e/pg_world.dart>) دون تعديل المساعدات القديمة أو `lib/`.
- أجنحة `integration_pg` موسومة `pg` لا `needs_postgres`؛ تشغيل الوسم الأخير وحده لا يشملها. تُشغّل متسلسلةً لأن المساعد القديم يُسقط `public` بين الملفات.

## الأوامر المنفذة

```powershell
$env:PG_TEST_DSN='postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_existing_0610'
flutter test test/integration_pg/ --no-pub --tags pg --run-skipped --concurrency=1 -r expanded
```

`TEST_DB_HOST=127.0.0.1`, `TEST_DB_PORT=55432`, `TEST_DB_USER=picpos_test`, `TEST_DB_PASSWORD=picpos_test_only` تضبط خادم اختبارات السحابة بلا تعديل مصادره. في الجولة النهائية ولّد الـrunner `PG_TEST_DSN=postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_run_20261114_214248_498` و`TEST_DB_NAME=picpos_qa_cloud_20261114_214248_498`؛ القاعدتان حُذفتا بعد التشغيل.

كل أوامر Flutter/Dart الطويلة التي بدأتُها من هذه الجلسة شُغّلت كمهام خلفية متسلسلة، والسجلات في `D:\qa\logs`. سجل الجولة القديمة: [pg_existing_0610.log](<D:/qa/logs/pg_existing_0610.log>)، ونسخة قابلة للبحث [pg_existing_0610_readable.log](<D:/qa/logs/pg_existing_0610_readable.log>).

## النتائج

- الجولة القديمة: **153 passed / 2 failed / 0 skipped** عبر **40 ملفاً**، `EXIT=1`، زمن الجدار `00:22:04.8618941`. التفصيل الآلي: [pg_existing_0610_counts.csv](<D:/qa/logs/pg_existing_0610_counts.csv>).
- آخر تحليل: `flutter analyze --no-pub test/pg_e2e` ⇒ **No issues found!**, `EXIT=0`, `14.6s`؛ [السجل](<D:/qa/logs/pg_analyze_0610_last.log>). أول تحليل كان `EXIT=1` بسبب استيرادين غير مستخدمين، أُزيلا دون تعطيل lint.
- آخر فحص تنسيق: `dart format --output=none --set-exit-if-changed test/pg_e2e` ⇒ **7 files / 0 changed**, `EXIT=0`, `0.13s`؛ [السجل](<D:/qa/logs/pg_format_check_0610.log>).
- تحقق مستندات نهائي: `74` هدف رابط موجود، بلا روابط ملفات مفقودة؛ [السجل](<D:/qa/logs/pg_docs_validation_0610_final.log>). `git diff --check` الافتراضي أعاد `EXIT=2` وعدّ نهايات CRLF في السجل المشترك whitespace؛ أُبقي أسلوب الملف وتعديلات الآخرين، وأزيلت أسطر EOF الفارغة من إضافتي فقط. `git -c core.whitespace=cr-at-eol diff --check -- .agents/qa/defects_register.md` نجح بـ`EXIT=0`؛ [السجل](<D:/qa/logs/pg_diff_check_crlf_0610.log>).
- تشغيل الـrunner النهائي: `& .\tool\pg\run_pg_suite.ps1 -SkipExisting` ⇒ **35 passed / 1 failed / 0 skipped**, `EXIT=1`, `1971812ms` (**32m51.812s**). الإخفاق الوحيد `DEFECT-038`، لا خطأ تجهيز متبقٍ في الملفات الجديدة. [السجل الكامل القابل للبحث](<D:/qa/logs/pg_needs_postgres_20261114_214248_498_readable.log>)، [سجل الأمر والمدة والتنظيف](<D:/qa/logs/pg_suite_20261114_214248_498_readable.log>)، [التفصيل الآلي](<D:/qa/logs/pg_needs_postgres_0610_counts.csv>).
- نُفّذ في الـrunner بالضبط: `flutter test test/e2e/ test/pg_e2e/ --no-pub --tags needs_postgres --run-skipped --concurrency=1 -r expanded`. هذا يشمل كل ملفات `needs_postgres` الحالية؛ ملف LAN غير الموسوم بهذا الوسم ظهر في التحميل لكنه لم يُختر، وليس اختباراً ناجحاً أو متخطّى.
- الخلاصة دون جمع الإعادات: **188 passed / 3 failed / 0 skipped** من **191** حالة: إخفاقا TEST القديمان و`DEFECT-038`. العيب النصّي العام `DEFECT-039` لا يضيف إخفاقاً مالياً للاختبار.
- حُذفت قواعد الجلسة **التسع** (الثلاث اليدوية وثلاثة أزواج للـrunner)، حتى جولة `errno 183`؛ تحقق نهائي بأسمائها أعاد `0 rows` والخادم ما زال يستمع على `55432`: [دليل التنظيف](<D:/qa/logs/pg_cleanup_0610.log>).

### التفصيل النهائي للأجنحة

| الجناح | passed | failed | skipped |
|---|---:|---:|---:|
| `integration_pg` — 40 ملفاً، التفصيل في CSV أعلاه | 153 | 2 | 0 |
| [desktop_cloud_e2e_test.dart](<../../test/e2e/desktop_cloud_e2e_test.dart>) | 5 | 0 | 0 |
| [application_pg_test.dart](<../../test/pg_e2e/application_pg_test.dart>) | 9 | 0 | 0 |
| [conflicts_pg_test.dart](<../../test/pg_e2e/conflicts_pg_test.dart>) | 2 | 0 | 0 |
| [document_writers_pg_test.dart](<../../test/pg_e2e/document_writers_pg_test.dart>) | 5 | 0 | 0 |
| [numbering_tx_pg_test.dart](<../../test/pg_e2e/numbering_tx_pg_test.dart>) | 12 | 1 | 0 |
| [performance_pg_test.dart](<../../test/pg_e2e/performance_pg_test.dart>) | 1 | 0 | 0 |
| [server_numbering_pg_test.dart](<../../test/pg_e2e/server_numbering_pg_test.dart>) | 1 | 0 | 0 |

### الأداء والأقفال — الجولة النهائية

| المرحلة | العدد | الزمن | أقصى منتظري قفل مرصودين | deadlock delta |
|---|---:|---:|---:|---:|
| مبيعات تسلسلية | 1000 | 686.434s | 0 | 0 |
| فتح/بيع/إقفال على جلسات مستقلة | 50/50 ناجحة، 50 PID مختلفاً | 25.486s | 49 | 0 |

[دليل المرحلة التسلسلية:23962](<D:/qa/logs/pg_needs_postgres_20261114_214248_498_readable.log#L23962>) و[دليل 50 جلسة:28649](<D:/qa/logs/pg_needs_postgres_20261114_214248_498_readable.log#L28649>). `errors=[]`، وحالة اختبار الأداء كاملة ناجحة؛ تحققت `1050` فاتورة، مخزون `3950` من أصل `5000`، نقد كلي `105000` بعد نقل حصص الورديات إلى HQ، و`50` وردية مغلقة وقيود متوازنة. البذر وإنشاء المستخدمين وإقلاع الجلسات خارج مؤقت الكتابة؛ اختبار الأداء كله مع التحضير استغرق نحو 21 دقيقة. الجولة الأولى أكملت 1000 في `444.144s` لكنها **ليست حالة أداء ناجحة** لأن تجهيز المستخدمين فشل بعدها. الحمل المتزامن الخارجي وإعدادات الديمومة المخففة موثقان أدناه، فلا تُعامل هذه الأرقام كمعيار إنتاجي معزول.

- الإخفاق القديم الأول: [fixes_2026_10_30_pg_test.dart:414–443](<../../test/integration_pg/fixes_2026_10_30_pg_test.dart#L414-L443>) يرسل `items: []` وإجمالي `10` ثم يتوقع `200`؛ الفعلي `422`. أُضيف اختبار جديد بحمولة صحيحة وفحص مستقل للحمولة القديمة؛ لم يُعدّل الاختبار القديم لأنه خارج النطاق المسموح.
- الـrunner نُفذ حتى `finally` في الجولة الأولى: `30 passed / 6 failed / 0 skipped`, `853620ms`، وحذف قاعدتَيه. [دليل التنظيف والمدة](<D:/qa/logs/pg_suite_20261114_211538_469_readable.log>). خمسة إخفاقات كانت أخطاء تجهيز في الاختبارات الجديدة، وواحد هو `DEFECT-038`؛ تفصيلها أدناه.
- إعادة التشغيل التالية توقفت قبل أي اختبار بثلاثة إخفاقات Flutter `errno = 183` في نسخ [sqlite3.dll](<../../build/native_assets/windows/sqlite3.dll>)؛ الانتظار وحده لم يحلها. جرى فحص العمليات والملف دون حذفه، ثم عُزل `build-dir` عبر `APPDATA` خاص بالعملية داخل `tool/pg/.runtime/`. لا تغيير لإعداد Flutter الخاص بالمالك أو كاش الاعتماديات. [سجل العائق](<D:/qa/logs/pg_needs_postgres_20261114_213547_077_readable.log>).
- [run_pg_suite.ps1](<../../tool/pg/run_pg_suite.ps1>) يستخدم الآن مجلد بناء جديداً لكل محاولة، ويستعيد البيئة، وينظّف قواعده حتى مع إخفاق الاختبارات. قاعدة `*.ps1` في [`.gitignore` الجذري](<../../.gitignore>) تجاوزها ملف [`.gitignore` المحلي](<../../tool/pg/.gitignore>) الجديد؛ لم يُعدّل الملف الجذري أو الـindex.

## تصنيف الإخفاقات — بلا تخفيف تأكيدات المنتج

| المصدر | التصنيف | السبب والإجراء |
|---|---|---|
| [fixes_2026_10_30_pg_test.dart:414–443](<../../test/integration_pg/fixes_2026_10_30_pg_test.dart#L414-L443>) | TEST قديم، ما زال يفشل | `items: []` مع إجمالي موجب ⇒ `422 totals_mismatch` بحق؛ [حارس الخادم](<../../lib/services/api/api_sales_post_support.dart#L140-L205>). لا يمكن تعديل هذا الملف ضمن النطاق المسموح. |
| [phase1_quick_return_pg_test.dart:54](<../../test/integration_pg/phase1_quick_return_pg_test.dart#L54>) | TEST قديم، ما زال يفشل | يرجع صنفاً بلا بيع سابق مع تفعيل الحارس الافتراضي؛ [حارس الكمية](<../../lib/data/database/daos/sales_mutations_dao.dart#L1402-L1419>). البديل الجديد يبيع فعلياً أولاً، لا يعطّل الحارس. |
| [numbering_tx_pg_test.dart](<../../test/pg_e2e/numbering_tx_pg_test.dart>) | TEST جديد، صُحح | توقع `POS-1` بينما الطلب غير-POS يولّد `SINV-1`؛ وقراءتان قارنتا `Setting` بنص بدلاً من استعمال `getSettingValue`. بقيت تأكيدات الذرّية والتسلسل كما هي. |
| [performance_pg_test.dart](<../../test/pg_e2e/performance_pg_test.dart>) | TEST تجهيز، صُحح | كلمة مرور واحدة لخمسين مستخدماً رفضها حارس التفرد قبل أي كاتب متزامن. أصبحت كلمات المرور مميزة، وصارت الجلسات الخمسون حقيقية بـ`pg_backend_pid()` مع درج مستقل لكل كاشير. استمر القياس بعد 1000 بيعة لتكون مرحلة الكتابة دافئة كما طُلب. |
| [server_numbering_pg_test.dart](<../../test/pg_e2e/server_numbering_pg_test.dart>) | TEST تجهيز، صُحح | فرع جديد مع مستودع يتبع الفرع القديم؛ استُعمل الفرع الحقيقي للمستودع بدلاً من تجاوز حارس النطاق. |
| `DEFECT-038` | PRODUCT / S2 | lookup الولاء قبل SAVEPOINT يبتلع `42P01` ويترك المعاملة الخارجية مسمومة بـ`25P02`. الاختبار باقٍ بلا `skip`، ولا تعديل لـ`lib/`. |
| `DEFECT-039` | PRODUCT عام / S4، لا يسبب إخفاقاً مالياً | `message` في رد `totals_mismatch` مشوّه (`ØªØº...`) في المصدر نفسه. أُبلغ كعيب عام شوهد أثناء PG؛ لا يُنسب إلى PostgreSQL ولا يغيّر صحة `422`. |
| `errno = 183` | ENV / Flutter native assets | ثلاث محاولات متسلسلة انتظرت ثم فشلت قبل الاختبارات؛ حُلّ تعارض وجهة البناء ببناء معزول جديد لا بحذف DLL أو تعديل كاش. |

## العيوب المسجلة

[DEFECT-038 في السجل](<defects_register.md#L347>): خطوات الإعادة والمتوقع/الفعلي وشدة S2 وفرضية السبب بالأسطر موثقة هناك. الدليل النهائي المباشر: [42P01 ثم 25P02](<D:/qa/logs/pg_needs_postgres_20261114_214248_498_readable.log#L8463-L8465>)، والإخفاق الوحيد في ملف `12 passed / 1 failed`. نسخة السجل قبل إلحاق العيب، بما فيها تعديل الجلسة الأخرى لـ`DEFECT-032`: [النسخة الاحتياطية](<D:/qa/backup-pg/defects_register_before_pg_20261114_2127.md>)؛ تحقّق تطابق SHA256 قبل التحرير.

[DEFECT-039 في السجل](<defects_register.md#L356>) ملاحظة API/i18n عامة بدرجة S4: [رسالة `totals_mismatch` المسجلة](<D:/qa/logs/pg_needs_postgres_20261114_211538_469_readable.log#L24412>) مشوهة في [النص الأصلي:203](<../../lib/services/api/api_sales_post_support.dart#L203>). ليس إخفاق PG أو الترقيم، ولم يُصلَح خارج النطاق. [نسخة السجل قبل إلحاقه](<D:/qa/backup-pg/defects_register_before_pg_encoding_20261114.md>).


## تغييرات وحمل متزامنان ليسا لهذه الجلسة

بدأت الشجرة بلا تعديلات tracked، ثم ظهرت تعديلات جلسات أخرى في الصلاحيات والمشتريات وواجهات POS والطباعة، وفي اختبارات QA. منها [role_grant_matrix.dart](<../../lib/core/permissions/role_grant_matrix.dart>)، [purchase_dao.dart](<../../lib/data/database/daos/purchase_dao.dart>)، [sale_permission_gate.dart](<../../lib/data/repositories/sale_permission_gate.dart>)، [api_purchase_handler.dart](<../../lib/services/api/api_purchase_handler.dart>)، وتحديث `DEFECT-032` في السجل. [قائمة الأسماء النهائية](<D:/qa/logs/pg_shared_tree_status_0610_final.log>) و[حجم التغييرات النهائي](<D:/qa/logs/pg_shared_tree_diffstat_0610_final.log>) محفوظان. لم يُمسّ شيء منها أو يُسترجَع؛ إلحاق عيوب PG منفصل بعد أعلى رقم ونسخ احتياطي. النتائج لشجرة العمل عند كل تشغيل، وليست شهادة `HEAD` نظيف ثابت.

عند `22:00` ظهر تشغيل خارجي لـ`flutter test test/qa_e2e` في المشروع نفسه، بجوار تشغيل PG الخاص بهذه الجلسة؛ [العمليات ولقطة PG](<D:/qa/logs/pg_external_flutter_contention_0610.log>). كل أوامر Flutter/Dart التي بدأتُها متسلسلة، ولم أوقف عمليات الآخرين. صار زمن أول 100 بيعة في الجولة المعزولة `231369ms` مقابل `41196ms` في الجولة الأولى، مع ظهور `ClientRead` في لقطة جلسة التطبيق لا انتظار قفل SQL. القياسات النهائية تحت حمل متزامن غير مضبوط؛ لا يصح نسب فرق الجولتين إلى PostgreSQL وحده.

## التغطية الجديدة ودليلها

- [application_pg_test.dart](<../../test/pg_e2e/application_pg_test.dart>): مخطط وبذر حقيقيان وإعادة فتح، مزامنة صلاحيات ومنح/سحب، بيع `cash`/`credit`/`mixed` (`40 cash + 60 bank`)، مرتجع مرتبط وسريع بعد بيع، شراء آجل `600` مع `15@0` بونص فوق `100@10` ⇒ `WAC=1000/115`، تحويل، وردية، وعرض سعر محوّل idempotently. الثوابت: توازن كل قيد والإجمالي، قيد واحد للبيع، المخزون، الخزائن مقابل الأستاذ، ذمة العميل/المورد مقابل `1121/2111`، وتقرير المبيعات مقابل إيراد الأستاذ.
- [document_writers_pg_test.dart:29](<../../test/pg_e2e/document_writers_pg_test.dart#L29>): `16` كاتب مستند حقيقي لكل من `journal_entries`, `sales_orders`, `purchase_orders`, `quotations`, `inventory_bonds` عبر اتصالين مستقلين؛ `80` مستنداً، أرقام فريدة ومتجاورة داخل كل دفعة.
- [numbering_tx_pg_test.dart:67](<../../test/pg_e2e/numbering_tx_pg_test.dart#L67>): `32` تخصيصاً متزامناً لكل نوع (`160` تخصيصاً عبر اتصالين)، بلا تكرار/فجوات؛ rollback يعيد الرقم نفسه. [سباق أول استعمال:105](<../../test/pg_e2e/numbering_tx_pg_test.dart#L105>) يُجبر الجلستين على مشاهدة مفتاح غائب قبل الإدراج ليختبر `ON CONFLICT` فعلاً؛ [اختبار القفل:130](<../../test/pg_e2e/numbering_tx_pg_test.dart#L130>) يرصد `wait_event_type='Lock'` قبل تحرير صف العدّاد.
- [numbering_tx_pg_test.dart:180](<../../test/pg_e2e/numbering_tx_pg_test.dart#L180>): trigger PostgreSQL يرمي عند كتابة القيد؛ لا فاتورة/قيد/حركة/تغير مخزون أو خزنة يبقى. اختبارات SAVEPOINT تشمل خطأ SQL داخلياً مستعاداً، أربعة مستويات commit/rollback، وتسميم `25P02` عند ابتلاع SQL؛ اختبار المنتج الاختياري يبقى أحمر بسبب `DEFECT-038`.
- [conflicts_pg_test.dart](<../../test/pg_e2e/conflicts_pg_test.dart>): جلستان حقيقيتان تنتجان `40001` و`40P01` وتتحققان من تصنيف كود المستودعات `503/busy`.
- [server_numbering_pg_test.dart](<../../test/pg_e2e/server_numbering_pg_test.dart>): حمولة فارغة بإجمالي موجب ⇒ `422 totals_mismatch`، وحمولتان سليمتان بنفس رقم العميل ⇒ رقمان مختلفان، وإعادة الإرسال تعيد المستند نفسه.
- [performance_pg_test.dart:73](<../../test/pg_e2e/performance_pg_test.dart#L73>): `1000` بيعة تسلسلية، ثم `50` مستخدماً/درجاً على `50` جلسة PG مثبتة بمعرّفات backend مختلفة، مع فتح/بيع/إقفال وتأكيد `1050` فاتورة والمخزون والنقد الكلي والقيود. إنشاء الجلسات والبذر خارج مؤقت مرحلة التزامن.

## حدود التغطية وما لم يُنفّذ

- اختبار مخطط جديد وإعادة فتحه على PG، لا ترقية قاعدة تاريخية بكل إصداراتها. [مسار PG في onUpgrade](<../../lib/data/database/database.dart#L850-L859>) يتخطى الهجرات المتزايدة؛ لا شهادة بأن كل سيناريو ترقية تاريخي آمن.
- لم تُشغّل واجهة سطح المكتب أو شاشات الإعداد أو انتقال `DbConnectionStrategy` إلى offline fallback. المحرك والخدمات الحقيقية استُدعيت برمجياً على PG صريح؛ لا SQLite fallback داخل الاختبارات الجديدة.
- جناح السحابة القديم يستخدم مكتباً SQLite في الذاكرة وخادم cloud حقيقياً على PG عبر HTTP. الاختبارات الجديدة هي التي تختبر `AppDatabase` نفسه على PG؛ اختبار `ApiSalesHandler` الجديد يمر بـShelf Request مباشرةً لا TCP.
- ثوابت المحاسبة غُطّيت لبيع نقدي/آجل/مختلط بسيط، مرتجع مرتبط وسريع، شراء بونص صفر، تحويل وإغلاق وردية وعرض محوّل. ليست إعادةً لكل بذور الاختبار العشوائي أو كل وصفات BOM والضرائب والعملات الأجنبية في [consistency_invariants_test.dart](<../../test/qa_e2e/consistency_invariants_test.dart>).
- توجد تحذيرات `MissingPluginException` / binding في تشخيص الملفات والنسخ الاحتياطي والقوالب أثناء flutter test؛ ليست إخفاق SQL ولا إثباتاً لسلامة الطباعة/الأجهزة/نسخ ملفات الإنتاج. لم تُختبر تلك الحدود.
- رصد الأقفال عينات كل `50ms`؛ `max_lock_waiters=0`، إن ظهر، يعني لم تُرصد عينة انتظار، لا نفي كل انتظار أقصر. خطأ `40P01` في اختبار التعارض متعمد ويُفصل عن delta اختبار الأداء.
- لم أشغّل تحليل المشروع كله أو اختبارات SQLite الافتراضية ضمن هذه المهمة؛ التحليل مقصور على الملفات الجديدة. لم يُختبر فرع تشغيل cluster المتوقف لأن الخادم كان يستمع، وإيقافه لمجرد التجربة مخالف لقيد المستخدم.
- لم يُشغّل `melos test:pg` لأنه يستدعي Docker؛ نُفّذ أمر Flutter الذي يستدعيه فعلياً بتكوين صريح للعنقود المؤقت. لم تُعدّل scripts القديمة خارج النطاق.

## التوصية لـCI

جهّز Windows runner مخصصاً بالعنقود `18.4` والمستخدم الإداري الاختباري وقاعدة `picpos_qa` كما في [README البيئة](<D:/qa/pg-test/README.txt>)، والمنفذ `55432` و`max_connections=200` كما قيس هنا. الـrunner لا ينفذ `initdb` أو ينشئ role؛ يبدأ العنقود المهيأ فقط إن كان متوقفاً، ثم ينشئ قواعد منفصلة ويضبط `PG_TEST_DSN` و`TEST_DB_*` ويستعيد البيئة بعده.

```powershell
# الإعادة الكاملة المقترحة لـCI؛ اختُبر أمر pg منفرداً و-SkipExisting فعلياً.
& .\tool\pg\run_pg_suite.ps1
# إعادة needs_postgres فقط، كما نُفّذ في هذه الجلسة:
& .\tool\pg\run_pg_suite.ps1 -SkipExisting
```

استعمل checkout منفصلاً وworkspace lock يمنع وظيفتَي Flutter في الشجرة نفسها. وظيفة opt-in منفصلة عن SQLite، بلا Docker أو تعديل تبعيات؛ `--run-skipped --concurrency=1` إلزاميان وتوجد فعلاً في الـrunner. احتفظ بكل ملفات `pg_*` وقياسات `PG_PERF` كـartifacts، وافشل الوظيفة عند أي إخفاق. لا تُخفَ إخفاقات `DEFECT-038` أو تستبدل بتوقع نجاح مزيف؛ إصلاحه وإصلاح تجهيزي الاختبارين القديمين يحتاج صلاحية تعديل ملفات خارج نطاق هذه الجلسة. `DEFECT-039` متابعة i18n عامة منفصلة. لم يُشغّل الخيار الافتراضي الكامل في استدعاء واحد؛ شُغّلت مجموعتاه بالأوامر الدقيقة أعلاه، وجرّب `-SkipExisting` دورة الإنشاء/التشغيل/التنظيف حتى النهاية. إعدادات الديمومة المخففة تخص هذه البيئة المؤقتة ولا تُنسخ للإنتاج.


## الجولة النهائية بعد إصلاح DEFECT-038 (عامل المتابعة)

- الأمر: `& D:\qa\tools\flutter_serial.ps1 powershell -File tool\pg\run_pg_suite.ps1 -SkipExisting` ⇒ `flutter test test/e2e/ test/pg_e2e/ --tags needs_postgres --run-skipped --concurrency=1`: **41 passed / 0 failed / 0 skipped**، `EXIT=0`، 1500s. [السجل](<D:/qa/logs/pg_needs_postgres_20261114_232515_302.log>)، [سجل الـrunner](<D:/qa/logs/pg_suite_20261114_232515_302.log>). القاعدتان `picpos_qa_run_*` و`picpos_qa_cloud_*` حُذفتا في النهاية (`DROP DATABASE` ×2). نُفّذ `-SkipExisting` فلم يُعَد تشغيل جناح `integration_pg` (لهذا الجناح نتيجة الجولة السابقة فقط: إخفاقا TEST القديمان بلا تغيير).
- `DEFECT-038` (`numbering_tx_pg_test.dart`) ينجح الآن بلا `skip`، ومعه اختبارات الإخفاق الجديدة في `non_fatal_steps_pg_test.dart` (فشل منح الولاء ⇒ البيع والمخزون والقيد باقية مع ملاحظة إصلاح).
- **الأداء:** `PG_PERF sequential_sales=1000 sequential_ms=410344` (410s) و`writers=50 concurrent_ms=29070 succeeded=50 max_lock_waiters=49 deadlock_delta=0`. الجهاز لم يكن خاملاً بالضرورة (جلسات وكلاء أخرى على الجهاز نفسه، وقفل Flutter التسلسلي يمنع تشغيل Flutter آخر لا أعمال أخرى؛ حمل CPU اللحظي المقيس قبل البدء ≈18٪)، فأرقام الأداء **غير موثوقة كمعيار** وتُقرأ كحد أقصى تقريبي على خادم `fsync=off`.