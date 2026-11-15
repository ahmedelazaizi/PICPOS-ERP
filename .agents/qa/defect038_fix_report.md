# DEFECT-038 — إصلاح حدود SAVEPOINT وتدقيق الابتلاع

## السبب والقاعدة

على PostgreSQL، التقاط استثناء SQL في Dart لا يعيد صلاحية المعاملة: الخطأ الأول (`42P01` في المسبار) يتركها aborted، فتفشل العبارة التالية بـ`25P02`. كان lookup الولاء يسبق المعاملة المتداخلة التي تحمي الكتابة فقط. SQLite لا يملك السلوك نفسه، ولذلك لم يكشفه نجاح اختبار SQLite القديم.

[runNonFatal](<../../lib/data/database/non_fatal_transaction.dart>) يفتح معاملة Drift متداخلة ويلتقط **خارجها**، بعد الرجوع إلى SAVEPOINT. يستعمل القاعدة نفسها على PG وSQLite؛ لا يعتمد على فحص نص الاستثناء ولا يحاول متابعة معاملة مسمومة.

- الكسب اختياري: تشمل الحماية كل القراءات والنقاط والقيد المؤجل. الفشل يرجعها معاً، ويسجّل `NONFATAL` مع الاستثناء وأول إطار من الـstack، ثم يحاول كتابة [ملاحظة الإصلاح](<../../lib/data/database/loyalty_award_repair.dart>) داخل SAVEPOINT آخر. `loyalty_earn` ملاحظة **مراجعة يدوية** في `failed_autoposts` وليست وعداً بإعادة آلية؛ معالج retry الحالي لا ينفّذ هذا النوع. إذا تعذّر جدول الملاحظات نفسه يبقى تحذير التشخيص ولا تُسقط البيعة.
- الاستبدال وعكس المرتجع/الإلغاء يمسّان رصيداً مصروفاً ورداً والتزاماً محاسبياً: أخطاؤها تنتشر، ولا يثبت مستند بآثار ناقصة. أُحيط كامل العكس، لا كتابته فقط، بمعاملة متداخلة، ونُقل خطاف الولاء إلى داخل معاملة `createSalesInvoice` نفسها حتى لا يعتمد rollback المرتجع على وجود معاملة من المستدعي.
- تحرير المعلّق وكتابة دفعة الانتهاء كانا يلتقطان خارج معاملتهما المتداخلة أصلاً. أضيفت حماية المعاملة إلى مدخل الانتهاء الآمن أيضاً لأن قراءات المدة/الدفعات تسبق معاملة الدفعة. لا تغيير متعمداً لتوقعات `tx_semantics`.
- قفل المستند وتحرير حجز أمر البيع وقيد السند المخزني ليست أعمالاً اختيارية: الفشل يرجع المعاملة.

لم تُغيَّر تعريفات Drift أو الاعتماديات، ولم يُشغَّل `build_runner`. النسخ السابقة لكل ملف معدَّل محفوظة تحت `D:\qa\backup-defect038`؛ لا استرجاع لتعديلات الآخرين.

## جدول التدقيق

جرت فهرسة catches في `lib/data` و`lib/services` وقراءة سياقات المرشحين والبحث في `lib/` كلها، مع ماسح نطاقات نصّي يستبعد strings/comments ويحدد `catch` داخل `transaction`، ثم قراءة السياقات واستدعاءات الحالات المالية المهمة. الماسح **ليس محللاً دلالياً كاملاً**: دوال SQL المدعوة من داخل معاملة تحتاج تتبّعاً يدوياً أيضاً، كما في lookup إيصال المرتجع وremap الإقلاع. الأرقام أدناه **قبل الإصلاح**؛ الروابط إلى النسخ الاحتياطية تحفظ موضع الدليل رغم تغيّر الأسطر بالتنسيق.

| الموضع الأصلي | الخطر/القصد | الإجراء |
|---|---|---|
| [loyalty_flow_dao.dart:205–250](<D:/qa/backup-defect038/lib/data/database/daos/loyalty_flow_dao.dart#L205-L250>) | S2: lookup الكسب خارج SAVEPOINT | `runNonFatal` لكل الكسب + تحذير وملاحظة إصلاح؛ DEFECT-038 |
| [loyalty_flow_dao.dart:491–542](<D:/qa/backup-defect038/lib/data/database/daos/loyalty_flow_dao.dart#L491-L542>)، [sales_actions_dao.dart:420–426](<D:/qa/backup-defect038/lib/data/database/daos/sales_actions_dao.dart#L420-L426>) | S2: عكس يمس الرد والالتزام؛ وvoid كان يبتلع العكس كله | العكس ذرّي، الأخطاء تنتشر |
| [sales_mutations_dao.dart:263–270](<D:/qa/backup-defect038/lib/data/database/daos/sales_mutations_dao.dart#L263-L270>)، [sales_transaction_orchestrator.dart:1145–1155](<D:/qa/backup-defect038/lib/data/repositories/sales_transaction_orchestrator.dart#L1145-L1155>) | lookup اختياري للفرع داخل معاملة مستند | SAVEPOINT؛ DEFECT-040 |
| [sales_dao.dart:455–491](<D:/qa/backup-defect038/lib/data/database/daos/sales_dao.dart#L455-L491>)، [purchase_queries_dao.dart:192–226](<D:/qa/backup-defect038/lib/data/database/daos/purchase_queries_dao.dart#L192-L226>) | اشتباه أولي في كتابة تحذير النزاهة | مستبعد بعد تتبع [logFieldChange:24–26](<../../lib/data/database/daos/field_audit_dao.dart#L24-L26>): `changedBy: 0` لا يرسل SQL. أزيلت أغلفة أضفتُها أولياً ولم يبق تعديل في الملفين |
| [returns_repository_impl.dart:905–917](<D:/qa/backup-defect038/lib/data/repositories/returns_repository_impl.dart#L905-L917>) | lookup إيصال اختياري قد يُستدعى داخل معاملة مرتجع محيطة | SAVEPOINT؛ DEFECT-040، واختبار PG بإخفاء جدول الخزينة وقت lookup فقط |
| [accounting_autopost_cash_sale_dao.dart:512–524](<D:/qa/backup-defect038/lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L512-L524>) | طلب اعتماد اختياري؛ lookup أو insert قد يفشل | SAVEPOINT؛ DEFECT-040 |
| [accounting_autopost_cash_sale_dao.dart:471–477](<D:/qa/backup-defect038/lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L471-L477>)، [accounting_autopost_documents_dao.dart:264–270](<D:/qa/backup-defect038/lib/data/database/daos/accounting_autopost_documents_dao.dart#L264-L270>) و[458–464](<D:/qa/backup-defect038/lib/data/database/daos/accounting_autopost_documents_dao.dart#L458-L464>) | قفل البيع النقدي/الآجل والشراء بعد الترحيل ضمان نزاهة | فشل قاتل؛ DEFECT-041 |
| [sales_orders_dao.dart:214–222](<D:/qa/backup-defect038/lib/data/database/daos/sales_orders_dao.dart#L214-L222>) و[318–326](<D:/qa/backup-defect038/lib/data/database/daos/sales_orders_dao.dart#L318-L326>) | الحجز قد يبقى بعد الإلغاء/التحويل | إعادة رمي؛ DEFECT-041 |
| [api_data_inventory.dart:557–604](<D:/qa/backup-defect038/lib/services/api/data/api_data_inventory.dart#L557-L604>) | قيد سند مخزني يُبتلع داخل المعاملة | إعادة رمي؛ DEFECT-041؛ غياب mapping القائم ما زال تحذيراً منفصلاً |
| [treasury_shift_dao.dart:56–69](<D:/qa/backup-defect038/lib/data/database/daos/treasury_shift_dao.dart#L56-L69>) | التحقق من حسابات الفتح قد يُستدعى داخل M1 transaction | فشل الحسابات الإلزامية ينتشر؛ DEFECT-042 |
| [treasury_shift_dao.dart:154–171](<D:/qa/backup-defect038/lib/data/database/daos/treasury_shift_dao.dart#L154-L171>) | النشاط اختياري لكنه قد يفسد معاملة إقفال محيطة | SAVEPOINT؛ DEFECT-042 |
| [treasury_shift_close_safes_dao.dart:430–447](<D:/qa/backup-defect038/lib/data/database/daos/treasury_shift_close_safes_dao.dart#L430-L447>)، [treasury_voucher_dao.dart:293–316](<D:/qa/backup-defect038/lib/data/database/daos/treasury_voucher_dao.dart#L293-L316>) و[475–497](<D:/qa/backup-defect038/lib/data/database/daos/treasury_voucher_dao.dart#L475-L497>) | sync/outbox اختياري تحت معاملة المال | SAVEPOINT؛ DEFECT-042؛ لا نقل للشبكة إلى post-commit في هذا الإصلاح |
| [api_data_m1_pos_shifts.dart:369–421](<D:/qa/backup-defect038/lib/services/api/data/api_data_m1_pos_shifts.dart#L369-L421>) | catch فتح الوردية يحاول كتابة نتيجة الفشل داخل نفس المعاملة | كامل محاولة الفتح في SAVEPOINT قبل التعافي؛ DEFECT-042 |
| [offline_fallback_sync_service.dart:406–411](<D:/qa/backup-defect038/lib/services/offline_fallback_sync_service.dart#L406-L411>) | PG صريح: فشل صف واحد يفسد كل دفعة upsert | SAVEPOINT لكل صف؛ DEFECT-043 |
| [delta_pull_service.dart:808–812](<D:/qa/backup-defect038/lib/services/delta_pull_service.dart#L808-L812>)، [role_permission_sync_strategy.dart:114–121](<D:/qa/backup-defect038/lib/services/sync/strategies/role_permission_sync_strategy.dart#L114-L121>) | حلقة تحت transaction تسجّل الخطأ وتواصل | SAVEPOINT لكل صف؛ DEFECT-043 |
| [purchase_sync_strategy.dart:37–41](<D:/qa/backup-defect038/lib/services/sync/strategies/purchase_sync_strategy.dart#L37-L41>) و[244–246](<D:/qa/backup-defect038/lib/services/sync/strategies/purchase_sync_strategy.dart#L244-L246>) | `_applySinglePurchase` يلتقط **داخل** معاملته | الخطأ ينتشر ويُرجع المستند؛ DEFECT-043 |
| [coa_management_service.dart:107–167](<D:/qa/backup-defect038/lib/services/coa_management_service.dart#L107-L167>) | استيراد CSV: فشل حساب يفسد بقية الدفعة | SAVEPOINT لكل صف مع إبقاء عدّادات النجاح/الفشل؛ DEFECT-043 |
| [inventory_dao.dart:510–542](<D:/qa/backup-defect038/lib/data/database/daos/inventory_dao.dart#L510-L542>) | قيد opening stock اختياري وفق عقد backfill القائم؛ قراءاته قبل معاملة JE | SAVEPOINT لكل الخطوة؛ DEFECT-044 |
| [accounting_dao_writes.dart:1315–1326](<D:/qa/backup-defect038/lib/data/database/daos/accounting_dao_writes.dart#L1315-L1326>) و[1347–1360](<D:/qa/backup-defect038/lib/data/database/daos/accounting_dao_writes.dart#L1347-L1360>) | mapping seed يتجاوز UNIQUE؛ reset قد يحذف ثم يفشل insert | SAVEPOINT، وإرجاع delete+insert معاً؛ DEFECT-044 |
| [party_coa_repair_dao.dart:53–144](<D:/qa/backup-defect038/lib/data/database/daos/party_coa_repair_dao.dart#L53-L144>) و[202–282](<D:/qa/backup-defect038/lib/data/database/daos/party_coa_repair_dao.dart#L202-L282>) | كل طرف تحت transaction واحدة؛ فشل صف يسمّم الباقي | SAVEPOINT لكل طرف؛ DEFECT-044 |
| [parties_dao_ext.dart:100–122](<D:/qa/backup-defect038/lib/data/database/daos/parties_dao_ext.dart#L100-L122>)، [fk_resolver_dao.dart:177–190](<D:/qa/backup-defect038/lib/data/database/daos/fk_resolver_dao.dart#L177-L190>) | كتابات اختيارية قد يستدعيها محيط transactional | SAVEPOINT؛ DEFECT-044؛ لا مستدعٍ إنتاجي مكتشف لـ`recordInsertMapping` |
| [product_crud_dao.dart:319–326](<D:/qa/backup-defect038/lib/data/database/daos/product_crud_dao.dart#L319-L326>) | فحص SQLite FTS عبر `sqlite_master` على PG | لا يُرسل الاستعلام على PG؛ DEFECT-044 |
| [manufacturing_v180_dao.dart:38–42](<D:/qa/backup-defect038/lib/data/database/daos/manufacturing_v180_dao.dart#L38-L42>) | ابتلاع أخطاء DDL idempotent حين يستدعيه مسار تصنيع transactional | SAVEPOINT حول العبارة؛ نفس تصنيف الأخطاء ونفس DDL؛ DEFECT-044 |
| [database_startup_data_repairs.dart:256–282](<D:/qa/backup-defect038/lib/data/database/database_startup_data_repairs.dart#L256-L282>) | helper remap يُستدعى من transaction؛ جدول mobile اختياري قد يغيب | SAVEPOINT لكل lookup يُلتقط؛ DEFECT-044 |
| [purchase_dao.dart:250–257](<../../lib/data/database/daos/purchase_dao.dart#L250-L257>) | **باقٍ S2:** lookup فرع داخل معاملة الشراء | لم يُعدَّل: كتلة متداخلة مع تعديل العامل الآخر؛ DEFECT-045 |
| [database_seeder.dart:303–438](<../../lib/data/database/database_seeder.dart#L303-L438>) | **باقٍ S3:** 11 catch تنظيف client/master data؛ لا اختبار لمساره على PG | توثيق منفصل DEFECT-046، لا تغيير عقد أول مزامنة العميل |

### حالات لم تُعامل كابتلاع SQL داخل معاملة PG

- `inventory_dao` PRAGMA داخل `!isPostgres` فقط؛ catch تكرار JE يعوّل على معاملة `createJournalEntry` المتداخلة، وغير التكرار يُعاد رميه.
- catches إعادة تغليف استثناء المخزون/BOM في orchestrator والتصنيع ترمي استثناءً آخر؛ ليست استمراراً ناجحاً.
- عكس شراء/landed cost يعيد رمي السبب الأصلي؛ محاولات audit بعد فشله لا تلتزم المعاملة وليست مسار استمرار مالي. لم تُمسّ ملفات عامل المشتريات.
- `admin_command_executor` يلتقط رفض المجال خارج معاملة `_apply` المتداخلة أصلاً.
- `deferred_schedule_dao` و`fixed_assets_dao_ext` يلتقطان خارج معاملة كل عنصر أصلاً. لا تغيير.
- تنظيف schema/PG parity ومهاجرات SQLite القديمة تضم catches كثيرة، لكن لم يُثبت محيط PG transaction في استدعاءات الإقلاع التي قُرئت؛ لم تُغيَّر تعريفات الجداول ولا يُدَّعى اختبار fault injection لكل مسار ترقية. `seedInitialDataPostgresAtomic` يفرض انتشار الخطأ أصلاً.
- cache المرتجع في وضع client يلتقط خارج معاملته الداخلية، وlookup طباعة إيصال المرتجع أُصلح لأنه قابل للوقوع في معاملة محيطة؛ لا شهادة لمزامنة client كاملة على PG.
- خدمات batch repair و`auto_posting_service` لها catches خارج معاملات الكتّاب؛ لم يُكتشف لها محيط transaction في المستدعين الذين قُرئوا. قد تستحق اختبارات fault injection مستقلة قبل استخدامها من داخل معاملة جديدة.
- تقارير المحاسبة/الامتثال/الصيانة، parsing JSON في payroll والاعتماد، diagnostics الذاكرة/الملفات، وواجهات المستخدم ليست مسارات كتابة بيع/مال محاطة بمعاملة مثبتة في هذا التدقيق. ليست شهادة بأن كل catch في المشروع آمن لأي مستدعٍ مستقبلي.

## DEFECT-039

المصدر نفسه كان mojibake، قبل أي JSON serialization. أُصلح [النص الحرفي](<../../lib/services/api/api_sales_post_support.dart#L203>) وأضيف تأكيد عربي كامل إلى [اختبار API الحقيقي](<../../test/pg_e2e/server_numbering_pg_test.dart>). لا `ensureAscii` في التغيير ولا تغيير charset؛ [jsonResponse](<../../lib/services/api/api_handler_base.dart#L365-L370>) يستعمل `json.encode` و`application/json` كما كان.

## التحقق — حالة تشغيل مبدئية

- التحليل الأول: **فشل**؛ أخطاء عابرة أثناء إكمال التعديل، nullable capture من تغييري صُحّح، وخطأ syntax غير مملوك في شاشة quick-sale policy. [الدليل](<D:/qa/logs/defect038_analyze_initial_readable.log>).
- الاختبار المركز الأول: **فشل compilation** بسبب nullable capture الذي صُحّح بعده. ratchet كشف زيادتين من تغييري (imports وwrapper) صُححتا، وسبعة ملفات متغيرة غير مملوكة. [الدليل](<D:/qa/logs/defect038_focused_sqlite_readable.log>).
- أول PG runner: **33 passed / 4 failed / 0 skipped**، `EXIT=1`، زمن اختبار Flutter `24m03s`. إخفاقا تحميل compile من snapshot سبق إصلاح nullable capture، وإخفاقا تجهيز الاختبار الجديد (فلترة JE على `sale` وحده بدل المرجعين المقبولين، وحقن audit لا يُنفَّذ بسبب `changedBy: 0`). كلاهما صُحح بلا تخفيف العقد المالي. **الاختبار الأصلي DEFECT-038 نجح**، وكذلك حقن نشاط إقفال الوردية وانتشار فشل reversal. [السجل الكامل](<D:/qa/logs/defect038_pg_initial_complete.log>)؛ اكتملت 1000 بيعة في `457718ms` ثم `50/50` كاتباً على 50 جلسة في `25539ms`، deadlock delta = 0، ولا ادعاء معيار أداء إنتاجي. [سجل runner والتنظيف](<D:/qa/logs/defect038_pg_runner_readable.log>) يثبت حذف قاعدتيه.
- `dart format` للملفات الجديدة وملفَي الاستيراد/إصلاح الأطراف: **EXIT=0**؛ [السجل](<D:/qa/logs/defect038_format.log>).
- الإعادة المصححة لـPG، `qa_e2e`، structural/i18n، sales/returns/shift، والتحليل النهائي: قيد التشغيل/الانتظار تحت `Global\PicposFlutterSerial`؛ لا نتائج نجاح نهائية لهذه الإعادة بعد. [سجل PG المصحح](<D:/qa/logs/defect038_pg_final.log>) و[برنامج بقية الفحوص](<D:/qa/logs/defect038_remaining_checks.ps1>).
- الاختبار الأصلي DEFECT-038 باقٍ بلا `skip` أو تخفيف؛ اختبارات تسميم PG الخام متروكة عمداً لأنها تصف سلوك المحرك. التغطية الجديدة: sale optional award + repair note، return optional receipt-lookup SQL، shift-close optional activity SQL، وفشل reversal ينتشر، ورفض reversal يرجع مستند المرتجع حتى عند استدعاء DAO مباشرةً بلا معاملة خارجية. SQLite يختبر rollback الداخلي، متابعة الخارجي، التشخيص، وتراجع نجاح داخلي مع رفض الخارجي.

## الحدود والتعديلات المتزامنة

الشجرة مشتركة ومتسخة قبل البدء: POS/drawer/vouchers UI، purchases، permissions، إعدادات quick-sale policy، واختبارات QA أخرى. لا استرجاع لأي منها. جرى حصر تعديل السجل في 038/039 وإلحاق 040–046 بعد أعلى رقم مقروء، مع نسخة احتياطية. زيادة unrelated ratchet وخطأ الشاشة ليسا مبرراً لتنظيف شجرة الآخرين. تغيّرت الشجرة أثناء التحليل الأول، والنتائج تخص حالة العمل عند التنفيذ لا `HEAD` ثابتاً.

كل أوامر Flutter/Dart التي بدأتُها تمر بالقفل العام؛ PG runner يحتفظ بالقفل حول العملية كاملة، بما فيها أوامر Flutter الداخلية. شوهد analyzer خارجي متزامن لا يحمل wrapper عند 23:01؛ لم أوقف عملية الآخر ولم أشغّل Flutter خارج القفل. لا اتصال بـ5432/5433 ولا حذف لقاعدة غير منشأة بواسطة runner، ولا تشغيل واجهة/أجهزة/طباعة أو قياس إنتاجي.
