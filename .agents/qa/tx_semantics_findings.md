# دلالات المعاملات المتداخلة (nested transaction) على SQLite — تحقّق بالتشغيل

> **HEAD:** `ad1de88a` · **Drift 2.32.1** · الاختبار: `test/qa_e2e/tx_semantics_test.dart` (57 حالة، كلها خضراء).
> **النطاق:** اختبار فقط — لم يُعدَّل `lib/` ولا أي ملف قائم. PostgreSQL لم يُختبر (لا خادم هنا) — انظر §هـ.
> **السؤال:** تعليقات في `lib/` تقول إن وضع القيد داخل معاملة الفاتورة يسبّب deadlock أو `SqliteException 517`، ولذلك كُتبت القيود خارج معاملة الفاتورة (لاذرّية). مراجعة المحاسبة (`posting_engine_design.md` §A.5، خطر R5) ترى أن التداخل SAVEPOINT على الاتصال نفسه وأن 517 لا يحدث إلا بين اتصالين.

## الحكم المختصر

| الادعاء | الحكم |
|---|---|
| «التداخل (`transaction()` داخل `transaction()`) على SQLite يسبّب deadlock / 517» | **REFUTED** |
| 517 = `SQLITE_BUSY_SNAPSHOT` ولا يظهر إلا مع اتصال ثانٍ على الملف | **CONFIRMED** (استُنسخ بالتشغيل) |
| وضع قيد البيع داخل معاملة الفاتورة ذرّي ويعمل (حالياً مستعمل في المنسّق) | **CONFIRMED** |
| «ابتلاع/تأجيل القيد خارج المعاملة» يترك فاتورة بلا قيد عند الفشل | **CONFIRMED** (وهو ما يعمله المسار الافتراضي `deferAutoPost:false` الآن) |
| ما الذي ولّد 517 في الإنتاج فعلاً؟ | **UNDETERMINED** — لا يوجد اتصال ثانٍ في الكود المعتاد؛ أسباب مرجّحة في §د |
| الانتظار على Future من zone آخر داخل معاملة يسبب **تعليقاً** (لا 517) | **CONFIRMED** — وهو المصدر الحقيقي لـ«deadlock» داخل العملية الواحدة |
| إعادة المحاولة `unawaited(Future.delayed(150ms))` المنشأة داخل معاملة خارجية تنجح بعد إغلاقها | **REFUTED** — تفشل صامتة (رسالة `transaction used after being closed`) |

## أ) الادعاءات الموجودة في `lib/` (grep: `deadlock|517|nested transaction|database is locked|SQLITE_BUSY`)

**ادعاء «التداخل = 517/deadlock» (المرفوض):**

1. `lib/data/database/daos/sales_mutations_dao.dart:596-599` — «autoPostCashSale/autoPostCreditSale each wrap themselves in transaction() … nesting them inside would cause SQLite deadlock (SqliteException 517)».
2. `sales_mutations_dao.dart:1206-1210` — `updateSalesDeliveryStatus`: لا نلفّ الكتابتين بمعاملة لأن التداخل «سبّب "database is locked" (517) مرتين».
3. `lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart:95-102` — `autoPostDeliveryConfirmed` «not wrapped… confirmed production deadlock (517) twice».
4. `lib/data/database/daos/treasury_shift_dao.dart:201-203` — «Removed outer transaction() wrapper to prevent nested transaction deadlocks (517)».
5. `treasury_shift_dao.dart:226-231` — «merging … caused 517 in production because the write-lock from `_settleShift` conflicted with the second nested savepoint used by `createJournalEntry`».
6. `lib/data/database/daos/treasury_shift_settlement_dao.dart:146-149` — «نفس نمط التعشيش الذي سبّب 517».
7. `lib/data/repositories/purchases_repository_impl.dart:1018-1025` و`lib/data/repositories/returns_repository_impl.dart:493-512` — «createSafeTransaction يفتح معاملة متداخلة … سبب تجمّد الواجهة (freeze) في مرتجع كامل» (يصف **تعليق** لا 517 — راجع (e1) أدناه).
8. `lib/presentation/screens/region_management_screen.dart:205-210` — نقرتان متوازيتان على `deactivateRegion` «قد تُعلّق ضد قفل الكتابة في Drift».

**ادعاء «HTTP داخل معاملة يحجز القفل» (صحيح كمبدأ):**

9. `lib/data/database/daos/accounting_dao_writes.dart:100-102` و`:656-658` — مزامنة القيد خارج المعاملة «تعالج 517 عند جلسات الكاشير المتزامنة».
10. `lib/data/database/daos/fixed_assets_dao_ext.dart:285-289` — «نفس علاج 517».

**ادعاءات صحيحة تؤكد المراجعة:**

11. `lib/data/database/database_numbering.dart:29-34` — «نداء `transaction()` متداخل يصبح SAVEPOINT» (يوافق الاختبار).
12. `lib/data/repositories/sales_transaction_orchestrator.dart:1074-1077` و`lib/data/database/daos/inventory_dao.dart:365` — «SAVEPOINT آمن داخل المعاملة الخارجية».

**أخرى (ليست عن التداخل):** `connection_io.dart:111-113` (`busy_timeout=60000` «Multi-client fix»)، `inventory_dao.dart:160-166`، `app_error_handler.dart:82`، `wh_error_classifier.dart:44-45`، `business_profile_provider.dart:201`.

## ب) ما أثبتته الاختبارات

أُجريت على ثلاثة أنواع من `AppDatabase` الحقيقي: `memory` (`forTesting`)، `fileSync` (ملف + `NativeDatabase`)، `fileIsolate` (ملف + `NativeDatabase.createInBackground` كما في `connection_io.dart:66`، مع PRAGMAs الإنتاج: WAL، `busy_timeout=60000`، `foreign_keys`).

- **(a)** 4 مستويات متداخلة بإدراج في كل مستوى: كل المستويات تُلتزم؛ `isInTransaction` يعود false؛ في الملف يراها اتصال ثانٍ مستقل (التزام فعلي).
- **(b1)** فشل داخلي يلتقطه الخارجي ⇒ يُرجع **السطور الداخلية فقط** (`ROLLBACK TO SAVEPOINT`) والخارجية تُكمل وتلتزم. الداخلي **يعيد رمي** الخطأ الأصلي.
- **(b2)** فشل المستوى 4 يلتقطه 3 ⇒ يسقط 4 فقط.
- **(b3)** فشل داخلي يصل للخارجية ⇒ **كل شيء** يُرجع، حتى الأخوات التي انتهت بنجاح (`RELEASE SAVEPOINT` ليس التزاماً).
- **(b4)** فشل الخارجية بعد نجاح الداخلية ⇒ الداخلية تُرجع.
- **(b5)** خطأ UNIQUE داخل مستوى متداخل لا يسمّم المعاملة على SQLite (بخلاف PG: 25P02).
- **(c1)** `createSalesInvoice(deferAutoPost:true)` + `dispatchSaleAutoPost` داخل `db.transaction`: فاتورة + قيد (≥2 سطر) + مخزون −3 + خزنة +300 تلتزم معاً، بلا `failed_autoposts`.
- **(c2)** `deferAutoPost:false` داخل معاملة خارجية (4 مستويات: خارجية ← `createSalesInvoice` ← `autoPostCashSale` ← `createJournalEntry`): يعمل بلا 517 ولا deadlock.
- **(c3)** فشل بعد إدراج الفاتورة وقبل القيد ⇒ لا فاتورة، لا قيد، المخزون والخزنة كما كانا.
- **(c4)** فشل بعد كتابة القيد ⇒ القيد يُرجع مع الفاتورة (كان مرئياً داخل المعاملة).
- **(c5)** فشل كتابة القيد نفسه (حساب مقلوب إلى `view`) في مسار `defer:true` ⇒ لا فاتورة تبقى، لا `failed_autoposts`.
- **(c6)** **الواقع الحالي** `deferAutoPost:false` بلا معاملة خارجية: فشل القيد يُبتلع (`sales_mutations_dao.dart:655-672`) ⇒ **فاتورة موجودة بلا قيد** + صف `failed_autoposts`. (لاذرّية مؤكدة.)
- **(c7)** **الواقع الحالي** `deferAutoPost:false` داخل معاملة خارجية: الـ`catch` في Phase 8 يبتلع، فتلتزم المعاملة الخارجية بفاتورة بلا قيد. **المعاملة الخارجية وحدها لا تحمي** ما دام الابتلاع قائماً. وإعادة المحاولة بعد 150ms (`:678`) **لا تنجح** (حتى بعد رفع سبب الفشل): القيد لا يظهر والصف `failed_autoposts` يبقى (يعالجه إصلاح الإقلاع).
- **المنسّق الحقيقي** `completeSalesTransaction` (`QaWorld`): البيع الناجح ينتج قيداً وحيداً متوازناً؛ وعند فشل كتابة القيد **لا أثر** على الفاتورة/المخزون/الخزنة/الحركات/القيود (`expectNoEffect`). أي إن **المنسّق يكتب القيد اليوم داخل معاملة الفاتورة** (`sales_transaction_orchestrator.dart:199` ← `:308` `deferAutoPost:true` ← `:458-485` `generateSalesAccountingEntry` ← `:488` نهاية المعاملة) وهو ذرّي — أي المسار الحار يعمل بالتداخل الذي تعتبره التعليقات خطراً.
- **(e1)** استعلام من `Zone.root` داخل المعاملة ينتظر انتهاءها (`TimeoutException` عند انتظاره من داخلها)، لا يرمي 517، ويكتمل بعد الالتزام. **هذا هو deadlock الحقيقي:** أي `await` داخل المعاملة لعمل يُجدول خارج zone المعاملة ينتظر قفل Drift الداخلي الذي تمسكه المعاملة نفسها.
- **(e2)** `unawaited(Future.delayed(...))` أُنشئ داخل معاملة ويعمل بعد انتهائها ⇒ يرمي: «A transaction was used after being closed» (memory/file-sync) أو assertion `Transaction used after it was closed` (isolate). لا 517.

## ج) عن الـ517 — اتصالان فقط (d)

على ملف مع اتصال ثانٍ مستقل (`GeneratedDatabase` خفيف فوق `NativeDatabase(file)`)، والتطبيق على `createInBackground` بإعدادات الإنتاج:

- **(d1)** التطبيق داخل معاملة كتابة مفتوحة؛ الاتصال الثاني يحاول الكتابة (`busy_timeout=0`) ⇒ `database is locked` فوراً (SQLITE_BUSY=5، ليس 517). القراءة من الثاني **لا تُحجب** (WAL) ولا ترى غير الملتزَم.
- **(d2)** استنساخ 517: معاملة التطبيق تبدأ بـ`SELECT` (لقطة قراءة)، الاتصال الثاني يكتب ويلتزم، ثم يحاول التطبيق الكتابة ⇒ `SqliteException(517): database is locked` **فوراً** رغم `busy_timeout=60000` (لا ينتظر). المعاملة تُرجع.
- **(d3)** ضابط: التسلسل نفسه (قراءة ثم كتابة بأربعة مستويات) على اتصال واحد ⇒ لا خطأ.
- **(d4)** كتابة أولاً داخل معاملة التطبيق ⇒ الثاني يحصل على BUSY(5) لا 517، والتطبيق يلتزم بسلام (يدعم قاعدة «write-first» §ز).
- **(d5)** `busy_timeout=400ms` للاتصال الثاني: ينتظر ≈400ms ثم يفشل بـ`database is locked` (يؤكد أن المهلة تعمل بين الاتصالات).

(الاستنتاج: 517 خاصية «اتصال آخر التزم بعد لقطتي»؛ SAVEPOINT على اتصال واحد لا يصنعه.)

## د) هل التطبيق يستعمل منفّذاً واحداً؟ ومن يستطيع فتح الاتصال الثاني؟

**نعم لاتصال واحد في العملية للمسار الاعتيادي:**
- `AppDatabase()` singleton (`database.dart:575-581`) ← `openConnection()` ← `LazyDatabase` ← `NativeDatabase.createInBackground(file)` (`connection_io.dart:38-66`): **اتصال sqlite واحد في isolate خلفي**، ويُخدَم منه الـUI والعمل الخلفي وخادم الـAPI (shelf داخل العملية، `network_service.dart:862`) كلهم عبر نفس الـsingleton (`main_desktop.dart:328`، `providers.dart:61`). لا يوجد `DriftIsolate` ولا `Isolate.spawn` يفتح الملف.
- PRAGMAs (`connection_io.dart:105-119`): `foreign_keys`، `journal_mode=WAL`، `synchronous=NORMAL`، `busy_timeout=60000`.
- خادم «القراءة للويب» `createWebReadDriftServer` (`web_read_policy_interceptor.dart:34-38`) يلفّ **منفّذ المضيف نفسه** (لا اتصال جديد).

**مكوّنات تستطيع أن تُنشئ اتصالاً ثانياً على الملف (وهي المرشّحة لما تصفه التعليقات):**
1. `lib/services/sqlcipher_engine.dart:82-102` (`NativeDatabase(file, setup:)` + `ensureOpen`) — يُستعمل في ترحيل/تدوير المفتاح والتصدير المحمول والفحص (`db_key_migration_service.dart:355,396,502`, `db_key_manager.dart`, `db_key_portable_export.dart`, `pending_restore.dart`). مسارات إدارية، يُفترض عند الإقلاع أو بإيقاف التطبيق، لكن الحماية بقفل ملف `.key-migration.lock` وليس بإغلاق اتصال التطبيق.
2. **أي عملية PicPos ثانية على الملف نفسه:** لا يوجد حارس single-instance في `lib/` (بحثت `single.?instance|Mutex`: لا شيء إلا قفل ترحيل المفتاح). تشغيل نسختين/نافذتين أو أداة خارجية (متصفح SQLite، أداة نسخ) هو اتصال ثانٍ حقيقي — وتعليق `busy_timeout` «Multi-client fix» (`connection_io.dart:111`) يلمّح إلى هذا السيناريو.
3. `createDatabaseBackup`/`restore` تنسخ الملف بـ`File.copy` (ليس اتصالاً؛ يسبب مشاكل اتساق لا 517).
4. `AppDatabase.withExecutor` الأخرى (`main.dart:233`, `offline_fallback_sync_service.dart:198`, `server_setup_writer.dart:145`, `server_provisioning_service.dart:60`, `db_connection_strategy.dart:137`) كلها **PostgreSQL** لا SQLite.

**ملاحظة مهمة (ليست ادعاءً مُختبَراً بالكامل):** `inventory_dao.dart:160-166` تعلّق «IMMEDIATE acquires a write lock upfront» لكنها تنفّذ فقط `PRAGMA busy_timeout = 5000` — لا تغيّر نمط `BEGIN`. وبما أن الـPRAGMA على **الاتصال الوحيد** فهي تخفّض مهلة الإنتاج من 60000 إلى 5000 للأبد بعد أول `adjustStock`، ولا تحوّل المعاملة إلى write-first. (لم أختبر أثرها؛ مجرد قراءة.)

لذلك: **UNDETERMINED** ماذا ولّد الـ517 المذكور في الإنتاج. الفرضيات (بالترتيب): (1) عملية/نافذة ثانية أو أداة على الملف؛ (2) مسار إداري (SQLCipher) يعمل أثناء عمل التطبيق؛ (3) ما سُمّي «deadlock/freeze» كان في الأصل **تعليقاً** (e1) من `await` خارج zone المعاملة أو من HTTP داخلها، وأعراضه تُوصف خطأً بـ«قفل». لم أستطع إثبات أي منها من الكود وحده.

## هـ) PostgreSQL (لم يُشغَّل)

لا يوجد خادم Postgres هنا (المنفذ 55432 غير متاح؛ لم أشغّل Docker). يوجد `test/integration_pg/` (مثلاً `fixes_2026_10_30_pg_test.dart`, `phase1_quick_return_pg_test.dart`) ومساعدات `_support`. **الاختبار المطلوب** (نسخة PG من هذا الملف):
1. نفس (a),(b1-b4),(c1-c5) عبر `AppDatabase.withExecutor(PgDatabase(...), isPostgres:true)`؛ التوقع: SAVEPOINT على جلسة واحدة (`pg_database.dart` `NoTransactionDelegate`) فنفس النتائج.
2. **(b5) مختلف على PG:** خطأ SQL داخل معاملة ثم ابتلاعه ⇒ المعاملة مسمومة (25P02) ويفشل `COMMIT`؛ المطلوب أن يكون كل `try/catch` حول SQL داخل `transaction()` فرعي (SAVEPOINT) خاص به. اختبر `awardLoyaltyForSale/_loyaltyGidExists` (`loyalty_flow_dao.dart:194-217`) داخل معاملة خارجية.
3. (e1) نفسه: `PgDatabase` متسلسل (`isSequential`) ⇒ استعلام خارج الـzone ينتظر؛ تأكّد أنه لا يُنتج `40P01` deadlock بل تعليقاً.
4. اتصالان PG حقيقيان (مستويا عزل): تحديث نفس صف المنتج من جلستين لإظهار `40001/40P01`؛ هذا هو المعادل الفعلي لـ517 (يعالجه `wh_error_classifier.dart:44-45`).

## و) التوصية: هل **آمن** نقل قيد البيع إلى داخل معاملة الفاتورة على SQLite؟

**نعم، آمن من جهة Drift/SQLite، ويفيد الذرّية.** التداخل SAVEPOINT على الاتصال نفسه (مُثبَت في 3 أنواع قواعد)، والمنسّق يفعله اليوم وفشل القيد فيه يُرجع كل شيء. ما يجب تغييره حتى يصبح فعلاً ذرّياً:

1. **إزالة ابتلاع الأخطاء داخل المعاملة:** Phase 8 في `createSalesInvoice` (`sales_mutations_dao.dart:611-731`) يلتقط ويبتلع (c6/c7). عند تشغيله داخل معاملة خارجية يجب أن **يرمي** (أو يمرّر `deferAutoPost:true` ويصدر المنادي القيد صراحة داخل معاملته). الأفضل: الـDAO نفسه يكتب القيد داخل معاملته الخاصة ويرمي عند الفشل؛ وإبقاء `failed_autopost` + إعادة المحاولة للمنادين بلا معاملة فقط إن لزم.
2. **حذف `unawaited(Future.delayed(150ms …))`** (`:678-730`) أو نقله بعد الالتزام (خارج zone المعاملة): داخل معاملة تفشل صامتة (c7/e2).
3. **منادو `autoPost*` التي تفتح `transaction()` بنفسها** (`autoPostCashSale:39`، `autoPostCreditSale`، `createJournalEntry:109`): تعمل بلا تعديل (تصير SAVEPOINT)؛ لا حاجة لتغييرها. أما «التعليقات» (§أ 1-6) فيجب تصحيحها كي لا تمنع المطوّرين من إصلاح اللاذرّية.
4. **`createJournalEntry` وHTTP:** مزامنة القيد (`accounting_dao_writes.dart:665-687`) تعمل **بعد** `transaction()`؛ فإن نُودي `createJournalEntry` داخل معاملة خارجية صار «بعد الالتزام» = بعد `RELEASE` فقط وتبقى المعاملة الخارجية مفتوحة طوال زمن الشبكة (تعليق، لا 517). عند التحويل يجب **تأجيل المزامنة إلى ما بعد COMMIT الخارجي** (قائمة callbacks تُنفَّذ بعد الخارجية، أو الاعتماد على outbox).
5. **write-first في SQLite:** `createSalesInvoice` يقرأ (فترة، حدّ ائتماني) قبل أول كتابة (`:109-152`) — معاملة تبدأ بقراءة ثم تكتب عُرضة لـ517 **إن وُجد اتصال ثانٍ فقط** (d2). إن أُريد التحصين: أول جملة في معاملة المستند كتابة (مثلاً عدّاد الترقيم `generateInvoiceNumber`)، أو `BEGIN IMMEDIATE`. ولا يعتمد على `PRAGMA busy_timeout` (لا يُفيد مع 517).
6. **PG:** أي `try/catch` يبتلع خطأ SQL داخل المعاملة يجب أن يلفّ نفسه بـ`transaction()` فرعي (§هـ.2).
7. حارس single-instance للعملية (أو إغلاق الاتصال الثاني) إن كان الاتصال الثاني هو سبب 517 الفعلي (§د).

### استدعاءات يجب ألا تعمل داخل المعاملة
- أي **شبكة/HTTP**: `SyncInterceptor.submitJournalEntry` (`accounting_dao_writes.dart:667`)، `ClientWriteInterceptor.submitSale/dispatchWrite` (`sales_transaction_orchestrator.dart:601`)، `_pushFixedAssetCreate` (`fixed_assets_dao_ext.dart:290`)، `SyncInterceptor`/DeltaPull عموماً — تحجز قفل الكتابة طوال زمن الشبكة.
- **الطباعة** والأجهزة (طابعة/ميزان/شاشة العميل/`Isolate.run` لـAclas): `label_scale_service.dart:947`, `aclas_sdk_upload.dart:192`، وأي نداء جهاز بطيء.
- **Isolate hops** و`compute()` (`product_import_workbook.dart:19`, `offline_sync_worker_reconciliation.dart:207`): لا تلمس `db` من isolate آخر داخل معاملة (لن ترى المعاملة).
- **`await` على Future من Zone آخر:** `Zone.root.run`، أو `Timer`/`Future.delayed`/`scheduleMicrotask` يلمس `db` وتنتظره المعاملة (e1)؛ `scheduleDeferredPhase` (`test_connection_marker.dart`) مثال مقصود خارج zone.
- **`unawaited(...)` يلمس `db`:** يعمل بعد الإغلاق وفي zone المعاملة المنتهية فيرمي (e2). `unawaited(DiagnosticLogger.log(...))` يكتب ملفاً لا قاعدة (آمن)، لكن راجع كل `unawaited` في `sales_transaction_orchestrator.dart` أنه لا يلمس `_db`.
- **منتظرات واجهة المستخدم** (حوارات، موافقات `showDialog`) داخل `transaction()` — تُبقي القفل مفتوحاً (وهو أصل «freeze» الموصوف في `returns_repository_impl.dart:506-509`).
- **`awardLoyaltyForSale`** يبتلع الأخطاء (`loyalty_flow_dao.dart:194-217`): على SQLite آمن، على PG يسمّم المعاملة (§هـ.2).

## ز) الأوامر والنتائج

```
flutter test test/qa_e2e/tx_semantics_test.dart -r expanded   → 02:31 +57: All tests passed!  (EXIT=0)  [log: D:\qa\logs\tx_run4.log]
flutter analyze test/qa_e2e/tx_semantics_test.dart            → No issues found!                   (EXIT=0)  [log: D:\qa\logs\tx_analyze2.log]
```
تشغيلات سابقة: `tx_run1.log` (3 إخفاقات في (c7) فقط لأن توقّعي الأول أن إعادة المحاولة تنجح كان خاطئاً — صُحّح ليؤكد السلوك الفعلي)، `tx_run3.log` (57 ناجحة قبل تنظيف lint).

الحالات: `[TX-memory|fileSync|fileIsolate]` × {a, b1-b5, c1-c7, e1, e2} = 3×15؛ `[TX-2CONN-fileIsolate|fileSync]` × {d1-d5} (d5 على isolate فقط؛ في file-sync يعود مبكراً لأن الانتظار المتزامن في الـisolate نفسه يجمّد المعاملة المالكة) ؛ `[TX-orchestrator]` × 2 (بيع ناجح، فشل قيد ⇒ لا أثر).

**حدود:** لم يُختبر PG؛ تعليل ما سبّب 517 في الإنتاج غير مثبت (§د)؛ لم أختبر أثر `PRAGMA busy_timeout=5000` في `adjustStock`؛ الاختبارات بلا SQLCipher (PRAGMA key)؛ `(c7)` يثبت فشل إعادة المحاولة بالنتيجة ورسالة (e2) تفسّره، لكن الاستثناء داخل الـretry نفسه مبتلع فلا يُلتقط مباشرة.
