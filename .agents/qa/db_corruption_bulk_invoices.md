# تحقيق: «تلف قاعدة البيانات عند إصدار فواتير بكمية كبيرة»

> **النوع:** تحقيق بالقراءة فقط. لم يُعدَّل أي كود، ولم يُشغَّل أي اختبار، ولم يُتصل بأي PostgreSQL (لا 5432/5433 ولا 55432).
> **المصادر:** كود `lib/` و`.agents/qa/` (خصوصاً `tx_semantics_findings.md` و`defects_register.md` و`pg_test_report.md` و`numbering_audit.md` و`review_trial_gaps.md` و`trial_limits.md`).
> **تنبيه:** كل أرقام الأسطر من شجرة العمل الحالية. فيها تعديلات غير ملتزمة من جلسات أخرى، منها `api_routes_m1_pos.dart` و`checkout_controller.dart` و`picpos_pos_checkout.dart`، فقد تنزاح الأسطر.

---

## ما نُفِّذ (الإصلاحات الآمنة — بالتتالي، كل بند باختبار يفشل أولاً)

لم يُنفَّذ (بقرار): طابور الكتابة، `batch()`، تغيير الترقيم. لا Drift/build_runner/pubspec، ولا مساس بـ`windows/runner`. أسطر `.agents/qa/bulk_load_results.md` تبقى مرجع القياس.

| # | البند | الملفات | الاختبار (فشل ثم نجح) |
|---|---|---|---|
| 1 | حذف `PRAGMA busy_timeout = 5000` من `adjustStock` (تبقى 60s) | `lib/data/database/daos/inventory_dao.dart` | `test/qa_e2e/busy_timeout_kept_test.dart`: قبل الحذف `Expected 60000, Actual 5000`، بعده ينجح |
| 2 | `order_number` على PG: `pg_advisory_xact_lock(hashtext('picpos_order_number'))` أول `getNextDailyOrderNumber` على PG فقط؛ يُحرَّر عند COMMIT فيرى الثاني MAX الملتزم. لا عمود ولا مخطط. المنطق الأصلي (ورديات، حدّ التفاف) كما هو | `lib/data/database/daos/sales_dao.dart` (بلا زيادة بايتات: سقف الحجم 59552) | `test/pg_e2e/order_number_lock_pg_test.dart` + `tool/qa/run_pg_order_number.ps1`: قبل الإصلاح فشل الاثنان (40 رقماً ⇒ 22 فريداً)، بعده نجحا؛ وسيناريو العمليتين L6 أدناه |
| 3 | إغلاق القاعدة قبل الخروج: `closeDatabaseForExit` (ينتظر `isInTransaction` حتى 15s ثم `close()` بمهلة 10s، لا يرمي). موصول في `exitApp` وفي موضعَي `windowManager.destroy()`. حُذفت نسخة `exitApp` الخاطئة (ملف `<exe>/database.sqlite` غير الموجود)؛ النسخ الفعلي يبقى في `backup()` بـ`app_shell_close_action` | `lib/services/app_shutdown.dart` (جديد)، `lib/main_desktop.dart`، `lib/app_main_screen_lifecycle.dart`، `lib/app_main_screen.dart` (import) | `test/services/app_shutdown_test.dart` (3 اختبارات). فشل الاختبار الأول والثالث عند تعطيل الانتظار، ونجحت الثلاثة مع الكود |
| 4 | حارس نسخة واحدة: قفل ملف حصري غير حاجب `<db>.instance.lock` (`RandomAccessFile.lock(exclusive)`، يحرّره النظام عند موت العملية). يُستدعى من `main()` فقط (الاختبارات لا تمرّ بـmain)، وبـ5 محاولات×400ms لحالة إعادة التشغيل؛ تعذّر فتح ملف القفل ⇒ لا منع. شاشة `SingleInstanceBlockedApp` | `lib/core/config/db_instance_guard.dart`، `lib/presentation/shell/db_startup_notices.dart`، `lib/main.dart` | `test/unit/db_instance_guard_test.dart` (Windows: الثانية تُرفض ثم تنجح بعد التحرير) |
| 5 | فحص مسار القاعدة: UNC/`\\?\UNC`/OneDrive (متغيرات `OneDrive*` أو اسم مجلد `OneDrive`/`OneDrive - …`) ⇒ **تحذير مرة واحدة لكل جلسة بلا منع** | `lib/core/config/db_path_risk.dart`، `lib/presentation/shell/db_startup_notices.dart`، `lib/app_main_screen.dart`، `lib/main.dart`، `assets/i18n/en.json` (5 مفاتيح أُضيفت في أول الملف كي لا تتداخل مع تعديلات جلسة أخرى في آخره) | `classifyDbPath` في `db_instance_guard_test.dart` |

حدود صريحة:
- (3) و(4) و(5) لم تُجرَّب على نافذة التطبيق الفعلية (لا تشغيل لـ`flutter run`)، فقط وحدات + تحليل.
- القفل (4): في غير ويندوز لا يتعارض قفل fcntl داخل العملية نفسها فاختبار القفل متخطّى هناك.
- التحذير (5) لا يكشف أقراصاً شبكية مُعيَّنة بحرف (Z:)؛ فقط UNC وOneDrive.
- (3): التقريب «انتظار المعاملات» يعتمد `AppDatabase.isInTransaction` (متحفّظ عمداً). يغطي SQLite الافتراضي؛ على PG يُغلق مجمّع الاتصال فقط حيث يمرَّر `db` المنادي.
- نتائج الفحوص الحاكمة وأوامرها في خاتمة الرد على المهمة (لم تُكرَّر هنا).

نتيجة تشغيل L6 (عمليتان على PG الاختباري 127.0.0.1:55432، `picpos_qa_bulk_20261117_135940`، 200 فاتورة لكل عملية، بعد الإصلاح وبحدّ عدّاد 100000): 400/400 نجحت، `dup_order_number_per_shift=0` و`dup_order_number_global=0`، `deadlocks=0`، لا 23505/40P01/25P02، كل الثوابت 0. السجل: `D:\qa\logs\l6_after_ordno_fix.log`. (تغيَّر بذر الاختبار: رفع `order_counter_limit` وقاعدة تحقق عامة جديدة؛ فلا تُقارن مباشرة بتشغيل 134716 الذي أظهر تكراراً.)

---

## 0) الخلاصة

1. **المحرّك:**
   - **SQLite محلي (SQLCipher عبر Drift):** هو المسار الافتراضي لسطح المكتب، والأرجح أن البلاغ يخصه.
   - **PostgreSQL:** يُستعمل في نشر متعدد الفروع. عليه سباقات منطقية موثّقة، مثل F6، لكنها **لا تُتلف القاعدة فيزيائياً**. أثرها أرقام أو أرصدة غير متسقة، أو أخطاء `40P01`/`23505`/`25P02` تُسقط الفاتورة.
2. **لا يوجد في الكود مسار يكتب على ملف `.db` الحي خارج SQLite.**
   - الاتصال واحد، في isolate خلفي، ومعه WAL و`synchronous=NORMAL`.
   - الاستعادة تُطبَّق عند الإقلاع قبل فتح الملف.
   - مع هذا الإعداد على قرص NTFS محلي، **لا يُفسَّر تلف فيزيائي** (`database disk image is malformed` / `file is not a database`) بكود التطبيق وحده. إن حدث تلف فيزيائي فعلاً، فالأرجح عامل خارجي يتضخّم أثره مع الفواتير الكبيرة: مجلد متزامن (OneDrive/شبكة)، أو مضاد فيروسات، أو انقطاع كهرباء مع قرص يكذب في `flush`. هذه الفرضية H1.
3. **الأرجح أن ما يراه المالك «تلفاً» ليس تلفاً فيزيائياً**، بل واحد مما يلي:
   - **تجمّد طويل** لأن فاتورة كبيرة تحجز الاتصال الوحيد لثوانٍ أو دقائق (H2).
   - **قتل التطبيق** أثناء التجمّد، فتضيع الفاتورة الجارية (H3).
   - **رسائل `database is locked` / `SqliteException(517)`** عند وجود نسخة ثانية من البرنامج أو أداة على الملف (H4).
   - **نسخة احتياطية ممزّقة** أُخذت أثناء الكتابة ثم استُعيدت (H5).
   - على PG: **أرقام أو أرصدة متضاربة** بين عدة أجهزة (H6).
4. **لا يمكن الجزم بالسبب من القراءة وحدها.** نحتاج من موقع المالك نص رسالة الخطأ الحرفي، ومسار ملف القاعدة، ووضع الشبكة، وسجلات `DiagnosticLogger` (القسم 6).

---

## 1) الحقائق المؤكّدة من الكود

| البند | الدليل | الملاحظة |
|---|---|---|
| فتح SQLite | `lib/data/database/connection_io.dart:38-66`: `LazyDatabase` ثم `NativeDatabase.createInBackground(file, setup: ...)` | اتصال sqlite **واحد** داخل isolate خلفي |
| singleton | `lib/data/database/database.dart:577-587` (`_instance ??= AppDatabase._internal()`) | الواجهة وخادم shelf (M1 API) والمهام الخلفية تشترك في المنفّذ نفسه (`network_service.dart:808,862`) |
| PRAGMA | `connection_io.dart:71` (`PRAGMA key`)، `:90-103` (رفض الفتح بلا SQLCipher)، `:106-119`: `foreign_keys=ON`, `journal_mode=WAL`, `synchronous=NORMAL`, `busy_timeout=60000`, `cache_size=-16000`, `wal_autocheckpoint=500`, `temp_store=memory` | لا `locking_mode` ولا `mmap_size`. الإعداد سليم من جهة السلامة |
| خفض مهلة الانشغال | `lib/data/database/daos/inventory_dao.dart:160-167`: `PRAGMA busy_timeout = 5000` داخل `adjustStock` | التعليق يقول «IMMEDIATE» لكن الكود لا يغيّر نمط `BEGIN`. ولأن الاتصال واحد، **تنخفض المهلة من 60s إلى 5s لبقية الجلسة** بعد أول بيع (موثّق في `tx_semantics_findings.md:90`) |
| اتصال ثانٍ ممكن | `lib/services/sqlcipher_engine.dart:84` (`NativeDatabase(f, setup: ...)` على الـisolate الرئيسي) | للترحيل وتدوير المفتاح والفحص والتصدير. الحماية بقفل ملف `.key-migration.lock`، لا بإغلاق اتصال التطبيق |
| حارس النسخة الواحدة | بحث `single.?instance|CreateMutex|FindWindow` في `*.dart,*.cpp,*.h`: **لا نتائج** | تشغيل نسختين من البرنامج على الملف نفسه ممكن |
| مسار الملف | `lib/core/config/data_dir.dart:46-50`: `PICPOS_DATA_DIR` أو `getApplicationDocumentsDirectory()` | «المستندات» على ويندوز كثيراً ما تُحوَّل إلى OneDrive أو مجلد شبكي، ولا يوجد فحص أن المسار محلي |
| اتصال PG | `connection_io.dart:137-155`: `PgDatabase(endpoint: ..., settings: ConnectionSettings(connectTimeout: 5s))` | الأرجح اتصال واحد لكل عملية (لم أتحقق من مصدر `drift_postgres`). لا `statement_timeout`/`lock_timeout`، ولا منطق إعادة اتصال، والعزل READ COMMITTED الافتراضي |
| خادم السحابة | `server/lib/src/db/database.dart:23-48`: `Pool` بـ`maxConnections = 8` | لم أتحقق أنه يكتب في القاعدة نفسها التي تكتب فيها أجهزة المكتب |

### مسار حفظ الفاتورة (المكتب)
- **سلسلة النداء:**
  - تبدأ في `picpos_pos_checkout.dart:32` (`_processPaymentAndSave`)، ثم `:318` (`processPayment`).
  - تمر بـ`checkout_controller.dart:308` (`useCase.execute`)، ثم `sales_transaction_orchestrator.dart:639` (`completeSalesTransaction`).
  - **المعاملة الخارجية** في `:203` (`await _db.transaction(() async {`)، ويُولَّد الرقم في `:209` (`generateInvoiceNumber`).
  - داخلها `sales_mutations_dao.dart:105` (`transaction` متداخلة، أي SAVEPOINT).
- **داخل المعاملة نفسها:**
  - حدّ التجربة: `:108` (`enforceTrialLimit`، عدّ ثم إدراج، وهو F6 على PG).
  - الفترة المالية: `:118`.
  - رقم الفاتورة (`:130`) ورقم الطلب اليومي `getNextDailyOrderNumber` (`:137`، وهو `MAX()` في `sales_dao.dart:921-949`).
  - الحد الائتماني: `:152`.
  - **حلقة سطور بـ`await` لكل سطر:**
    - فحص الصلاحية: منتج + دفعات (`:163-177`).
    - `getProductById` (`:347`).
    - حلّ التكلفة (`:378-388`).
    - `insert` (`:419`).
    - `adjustStock` (`:440/451`)، وهي نفسها `transaction` متداخلة فيها `PRAGMA` وفحص فترة مغلقة وقراءة وتحديث رصيد وحركة مخزون، وقيد تسوية أحياناً.
  - ثم السندات والولاء والقيد المحاسبي (`orchestrator:462`).
- **لا `batch()`.** فاتورة من N سطر تساوي تقريباً **10×N إلى 15×N** جملة SQL تحت قفل الكتابة. هذا تقدير بالقراءة ولم يُقَس.
- لا شبكة ولا طباعة داخل المعاملة في هذا المسار. الطباعة بعد الحفظ (`picpos_pos_checkout.dart:403-418`)، والإرسال للخادم في وضع العميل قبل المعاملة (`orchestrator:1046`).

### مسار M1 POS API (الهاتف)
- **المسار:** `api_routes_m1_pos.dart:7` (`POST /api/m1/pos/sales`)، ثم `:574` (`_sales.postSale`)، ثم `api_sales_handler.dart:282` (`db.transaction`)، ثم `:289` (`db.createSalesInvoice`).
- **القاعدة والـisolate:** القاعدة نفسها والـisolate نفسه. **لا قفل ولا طابور على مستوى التطبيق.** التسلسل الوحيد هو تسلسل Drift للمعاملات على الاتصال الوحيد.
- **منع التكرار:** يُفحص مفتاح `x-idempotency-key` (`:100-117`) ثم `globalId` (`:132-155`) **قبل** المعاملة. طلبان متزامنان بالـ`globalId` نفسه يمرّان معاً. الفهرس الفريد `sales_invoices.global_id` (`tables/sales_purchase_tables.dart`، و`epoch_3_v119_v133.dart:352` للقواعد المرقّاة) يجعل الثاني يفشل بخطأ قيد فريد، لا بتكرار.
- **حجم الطلب:** لا حد أقصى لعدد السطور ولا لحجم الجسم. الموجود فقط فحص «غير فارغ» (`api_routes_m1_pos.dart:436` حسب القارئ) و`ApiRateLimiter` للمعدّل.
- **مهلة عميل الهاتف:** 30 ثانية (`packages/picpos_api_client/lib/src/transport.dart:58,78`).

---

## 2) الفرضيات مرتبة بالاحتمال

> «الاحتمال» تقدير بالقراءة مشروط بالبيئة. **الكلمة الحاسمة في ترتيبها هي نص رسالة الخطأ عند المالك** (القسم 6).

### H1 — ملف القاعدة على مجلد متزامن أو شبكي، أو تحت مضاد فيروسات (تلف فيزيائي حقيقي) · احتمال: **متوسط–عالٍ إن كان العَرَض `malformed`/`not a database`**، ومنخفض غير ذلك
- **الدليل:**
  - `data_dir.dart:46-50` يضع القاعدة في «المستندات» دون أي تحقق أن المسار محلي.
  - WAL في `connection_io.dart:108` يعتمد على ملف `-shm` بذاكرة مشتركة، و**لا يعمل بأمان على أنظمة الملفات الشبكية**. ومزامنة OneDrive أو أي أداة نسخ تلتقط `.db` و`-wal` في لحظتين مختلفتين.
- **علاقته بالفواتير الكبيرة:**
  - فاتورة ضخمة تولّد WAL كبيراً.
  - `wal_autocheckpoint=500` صفحة يعني عدة checkpoints خلال فاتورة واحدة، أي كتابات كثيرة متتالية على `.db`.
  - هذا يرفع احتمال أن يقفل المزامن أو المضاد الملف، أو أن يستعيد «نسخة أقدم» من السحابة فوق الملف الحي.
  - SQLCipher يتحقق من HMAC لكل صفحة، فأي صفحة ممزقة تُقرأ خطأً «file is not a database».
- **ما لا يمكن الجزم به:** مكان ملف المالك الفعلي. يُعرف من `getDatabasePath()` أو من الدليل `Documents\<prefix>_<flavor>.db` على جهازه.
- **إعادة الإنتاج (آلة اختبار فقط، ليست آلة المالك):** قاعدة SQLite مؤقتة تحت `D:\qa\db_corruption\<ts>\onedrive_sim\`.
  1. سكربت يقرأ `.db` و`-wal` بقفل حصري قصير كل 200ms ويحاكي النسخ. أو مجلد OneDrive حقيقي على آلة اختبار.
  2. حلقة 200 فاتورة × 500 سطر.
  3. بعدها `PRAGMA integrity_check`.
- **الإصلاح المقترح:**
  1. عند الإقلاع، فحص أن مسار القاعدة ليس UNC/شبكة وليس تحت `OneDrive*` (قراءة `%OneDrive%`)، مع تحذير يمنع العمل التجاري أو نقل القاعدة إلى `%LOCALAPPDATA%`/`ProgramData`.
  2. توصية استثناء مجلد البيانات من مضاد الفيروسات في المثبّت.
  3. خيار `synchronous=FULL` لوضع «الخادم».
- **الجهد:** 1–2 يوم (فحص المسار + رسالة + ترحيل اختياري للمسار مع اختبارات `data_dir`).

### H2 — معاملة الفاتورة الكبيرة تحجز الاتصال الوحيد طويلاً، فيتجمّد التطبيق ويتعطل M1 · احتمال: **عالٍ** (عَرَض «مشاكل» وليس تلفاً)
- **الدليل:**
  - معاملة واحدة تضم كل شيء (`orchestrator:203` وحتى نهاية القيد).
  - N+1 لكل سطر (`sales_mutations_dao.dart:163-177, 347, 378-388, 419, 440/451`).
  - اتصال واحد للواجهة والـAPI والمهام الخلفية (`connection_io.dart:66`, `network_service.dart:808`).
  - مرجع زمني: `pg_test_report.md:51-56` سجّل 1000 بيع متسلسل في 686s، أي نحو 0.7s للفاتورة الصغيرة على PG حتى مع `fsync=off`. لا يوجد قياس لفاتورة كبيرة على SQLite.
- **الأثر:**
  - كل استعلامات الواجهة (Drift تسلسل خارج الـzone) تنتظر حتى COMMIT، فتتجمد الشاشة.
  - طلبات الهاتف تتجاوز 30s (`transport.dart:58`) فيعيد الهاتف المحاولة، أو يرى المستخدم «فشل».
  - المهام الخلفية تتراكم خلفها: `sync_worker.dart:56`، `offline_fallback_sync_service.dart:138` كل 60s، `cloud_document_poster.dart:172` (وهو مصدر ثالث للمبيعات)، `loyalty_expiry_job.dart:24`، مؤقت الفاتورة الإلكترونية `network_service.dart:980`.
  - في الدقائق الأولى بعد الإقلاع تتزاحم أيضاً المهام المؤجّلة (`database_startup.dart:1752-1773`: فحوص سلامة، `retryFailedAutoposts`، بناء فهارس فريدة، نسخة احتياطية).
- **ما لا يمكن الجزم به:** زمن القفل الفعلي لفاتورة من 200/500/2000 سطر، وهل هو كافٍ لتجاوز 30s أو لتجميد يدفع المستخدم إلى القتل (H3). يحتاج قياساً.
- **إعادة الإنتاج:** الاختبار L1 في القسم 4.
- **الإصلاح المقترح:**
  1. جلب المنتجات والضرائب والدفعات **مرة واحدة** قبل الحلقة (`isIn(ids)`) بدل كل سطر.
  2. إدراج السطور بـ`batch()` داخل المعاملة نفسها.
  3. نقل `PRAGMA busy_timeout` وفحص الفترة المغلقة من `adjustStock` إلى مستوى الفاتورة، مرة واحدة.
  4. حد أقصى لعدد السطور في `POST /api/m1/pos/sales` (مثلاً 500) ولحجم الجسم، مع 413 واضح.
  5. طابور كتابة صريح للـAPI مع مهلة خادم أقصر من مهلة العميل وإرجاع 503 مع `Retry-After`، بدل ترك الهاتف ينتظر حتى انتهاء مهلته.
- **الجهد:**
  - (1)+(2): 2–3 أيام مع اختبارات الانحدار المالية الموجودة (`tx_semantics_test`، و`consistency_invariants_test`).
  - (3): نصف يوم.
  - (4): نصف يوم.
  - (5): 1–2 يوم.

### H3 — إنهاء العملية أثناء الكتابة (إغلاق/`exit(0)`/قتل من مدير المهام) · احتمال: **متوسط** كعَرَض «فاتورة ضاعت»، و**منخفض** كتلف فيزيائي على قرص محلي
- **الدليل:**
  - مسارات الإغلاق لا تنتظر أي معاملة جارية ولا تغلق القاعدة:
    - `app_main_screen_lifecycle.dart:410-412, 425-427` (`windowManager.destroy()`).
    - `main_desktop.dart:62-77` (`exitApp`): ينسخ ملفاً **خاطئاً** (`dirname(resolvedExecutable)/database.sqlite` لا `Documents/<prefix>_<flavor>.db`، فالنسخة لا تُؤخذ أبداً) ثم `exit(0)`.
    - `exit(0)` أخرى: `db_key_startup.dart:114`، `login_screen.dart:87`، `first_run_*`، `device_reprovision_tile.dart:123`، `provisioning_reset_done_app.dart:95`.
- **الآلية:**
  - مع WAL على قرص محلي، القتل يُسقط المعاملة غير الملتزمة بالكامل. لا تلف، لكن الفاتورة الجارية تختفي.
  - مع `synchronous=NORMAL`، انقطاع الكهرباء قد يُسقط آخر معاملات **ملتزمة**: يرى الكاشير «تم» ثم تختفي الفاتورة. هذا ليس تلفاً، لكنه يُفهم تلفاً.
  - يصبح تلفاً فقط مع H1، أو مع قرص/تحكم يكذب في `FlushFileBuffers`.
- **علاقته بالفواتير الكبيرة:** التجمّد في H2 يدفع المستخدم إلى الإغلاق القسري تحديداً أثناء معاملة كبيرة.
- **إعادة الإنتاج:** L3 (قتل عشوائي).
- **الإصلاح المقترح:**
  1. في معالج الإغلاق: منع الإغلاق أثناء الحفظ (عدّاد معاملات جارية)، ثم `await AppDatabase().close()` قبل `destroy()`.
  2. تصحيح `exitApp` ليستعمل `createDatabaseBackup(checkpoint: ...)` بالمسار الصحيح، أو حذف النسخة منه، ثم إغلاق القاعدة قبل `exit(0)`.
  3. خيار `synchronous=FULL` (كلفة أداء تُقاس في L1).
- **الجهد:** 1 يوم.

### H4 — اتصال ثانٍ على ملف SQLite (نسخة ثانية من البرنامج، أداة SQLite خارجية، أو مسار SQLCipher الإداري أثناء العمل) · احتمال: **متوسط** إن كانت الرسالة `database is locked`/`517`
- **الدليل:**
  - لا حارس single-instance (بحث فارغ).
  - `sqlcipher_engine.dart:84` يفتح `NativeDatabase` ثانياً.
  - `tx_semantics_findings.md:65-75` **أثبت بالتشغيل** أن `517 SQLITE_BUSY_SNAPSHOT` يظهر فوراً، رغم `busy_timeout`، عندما تبدأ معاملة التطبيق بقراءة ثم يلتزم اتصال آخر ثم يكتب التطبيق.
  - معاملة الفاتورة **تبدأ بقراءات**: `enforceTrialLimit` (`sales_mutations_dao.dart:108`)، و`validateFinancialPeriod` (`:118`)، وقراءة الإعدادات في `generateInvoiceNumber` (`database_numbering.dart:56,67`)، أي «read-first».
  - `inventory_dao.dart:165` يخفض المهلة إلى 5s، فيظهر `database is locked` أسرع مع أي كاتب ثانٍ.
  - `tx_semantics_findings.md:92`: مصدر 517 في الإنتاج **UNDETERMINED**.
- **علاقته بالفواتير الكبيرة:** كلما طالت المعاملة، طالت نافذة التصادم وطال انتظار الكاتب الآخر حتى يتجاوز 5s.
- **الأثر:** فشل الحفظ ورجوع المعاملة كاملة. **ليس تلفاً.**
- **إعادة الإنتاج:** L4. موجود جزئياً في `test/qa_e2e/tx_semantics_test.dart` (d1-d5) ويُوسَّع بفاتورة كبيرة وبمهلة 5000.
- **الإصلاح المقترح:**
  1. حارس single-instance: Mutex مسمّى في `windows/runner/main.cpp`، أو قفل ملف بجانب القاعدة.
  2. حذف `PRAGMA busy_timeout = 5000` من `adjustStock` (`inventory_dao.dart:163-167`).
  3. جعل أول جملة في معاملة المستند كتابةً (write-first)، مثل تقديم `generateInvoiceNumber` على الفحوص، أو `BEGIN IMMEDIATE` إن أتاحه Drift. التوصية نفسها في `tx_semantics_findings.md:110`.
  4. منع مسارات `sqlcipher_engine` ما دام `AppDatabase` مفتوحاً.
- **الجهد:** (1) نصف يوم إلى يوم. (2) ساعة. (3) يوم مع اختبار d2 معكوس. (4) نصف يوم.

### H5 — نسخة احتياطية تُؤخذ بـ`File.copy` أثناء الكتابة (نسخ ممزقة، ثم استعادتها) · احتمال: **منخفض–متوسط** (يتطلب استعادة لاحقة)
- **الدليل:**
  - `connection_io.dart:375-428`: `wal_checkpoint(TRUNCATE)` ثم `dbFile.copy(candidate)`، **دون أي قفل بين الخطوتين**.
  - النسخة التلقائية تعمل في مرحلة مؤجّلة **بالتوازي** مع العمل بعد الإقلاع (`database_startup.dart:1762-1772`)، وتقبل checkpoint ناقصاً (`connection_io.dart:612-614`).
  - إن كتبت فاتورة كبيرة أكثر من 500 صفحة أثناء النسخ، فإن `wal_autocheckpoint` يكتب في `.db` أثناء قراءته، فتنتج نسخة من صفحات بأجيال مختلفة.
  - `lib/core/services/backup_service.dart:40` ينسخ دون checkpoint أصلاً. نداؤه الوحيد في `exitApp` يشير إلى ملف غير موجود (H3)، فهو عملياً لا يعمل.
  - `tx_semantics_findings.md:87` يذكر مشاكل الاتساق هذه، ولم تُختبر.
- **ما يخفّف الخطر:** الاستعادة تفحص النسخة بـ`quick_check` قبل التطبيق، وتحذف `-wal`/`-shm` (`pending_restore.dart:17-56, 89-125`). لكن `quick_check` لا يلتقط كل عدم اتساق منطقي بين جداول من أجيال مختلفة. هذا يحتاج قياساً.
- **إعادة الإنتاج:** L5.
- **الإصلاح المقترح:** استبدال `File.copy` بـ`VACUUM INTO '<path>'` على الاتصال نفسه (لقطة متسقة ضمن معاملة قراءة). مع SQLCipher يجب التحقق أن `VACUUM INTO` ينتج ملفاً مشفّراً بالمفتاح نفسه، وإلا يُستعمل `sqlcipher_export`/ATTACH، أو backup API. وحذف `BackupService.performBackup` أو تصحيحه.
- **الجهد:** 1–2 يوم مع اختبار استعادة.

### H6 — PostgreSQL: سباقات متعددة العمليات وأقفال (منطقية لا فيزيائية) · احتمال: **عالٍ** لعدم الاتساق في نشر متعدد الأجهزة، و**صفر** للتلف الفيزيائي
- **أ. F6 الموثّق:**
  - `lib/core/trial/trial_limits.dart:126-127` يعدّ ثم يقارن بلا قفل، ويُنادى داخل معاملة الفاتورة (`sales_mutations_dao.dart:108`).
  - تحت READ COMMITTED تتجاوز عمليتان الحد (49 تصير 51)، كما في `review_trial_gaps.md:44,79-81`.
  - **الحالة:** «توثيق فقط» (`trial_limits.md:36-37`، `defects_register.md:669`). لا يخص إلا نسخ التجربة.
- **ب. رقم الطلب اليومي:** `getNextDailyOrderNumber` (`sales_dao.dart:921-949`) يستعمل `MAX(order_number)` بلا قفل، فيتكرر رقم الطلب بين جهازين متزامنين. مشكلة عرض ومطبخ لا تلف. رقم الفاتورة نفسه محمي بـ`FOR UPDATE` (`database_numbering.dart:91-96, 161-172`).
- **ج. قفل الترقيم يحجز طوال المعاملة:**
  - قفل الصف `document_sequences` يبقى حتى COMMIT الفاتورة كلها.
  - لذلك تتسلسل **كل** فواتير البادئة نفسها، من كل الأجهزة، على طول أطول فاتورة، دون `lock_timeout`، فتنتظر بلا حد.
  - فاتورة من 2000 سطر على جهاز تجمّد كل الكاشيرات الأخرى على PG.
- **د. أقفال المخزون بترتيب السطور:**
  - `inventory_dao.dart:176-185` يأخذ `FOR UPDATE` على المنتج ثم الرصيد، سطراً بسطر بترتيب الفاتورة، لا بترتيب `product_id`.
  - فاتورتان ببادئتين مختلفتين (مثل POS وSINV، أو ما يمر عبر `RET-`) تصنعان دورة قفل، فيظهر `40P01 deadlock` وتسقط إحداهما.
  - إن لم يوجد صف الرصيد بعد فلا شيء يُقفل (`:181-185`)، فقد تصطدم عمليتان على إدراج الرصيد الأول. يتوقف ذلك على وجود قيد فريد على `(product_id, warehouse_id)`، **ولم أتحقق منه**.
- **هـ. ابتلاع أخطاء SQL داخل المعاملة يسمّمها (`25P02`):**
  - DEFECT-038/040/041/043 «مُصلَح — بانتظار إعادة اختبار» (`defects_register.md:368,388,392,400`، `defect038_fix_report.md:5`).
  - **غير محسوم:** ما يفعله `drift_postgres` عند COMMIT لمعاملة مسمومة. PostgreSQL يعيد `ROLLBACK` لـCOMMIT في معاملة aborted. إن لم تُحوَّل إلى استثناء فقد يُعرض «نجاح» لفاتورة لم تُحفظ. يحتاج اختباراً.
- **إعادة الإنتاج:** L6 على `127.0.0.1:55432`.
- **الإصلاح المقترح:**
  1. F6: `SELECT pg_advisory_xact_lock(hashtext('trial_' || kind))` قبل العدّ (نصف يوم، والإصلاح المقترح نفسه في `review_trial_gaps.md:81`).
  2. رقم الطلب: عدّاد في `document_sequences` بـ`FOR UPDATE`، أو `UPDATE ... RETURNING` (يوم).
  3. `SET LOCAL lock_timeout = '10s'` في معاملات المستندات على PG، مع رسالة «الخادم مشغول» (نصف يوم).
  4. فرز سطور الفاتورة حسب `product_id` قبل `adjustStock`، أو قفل كل المنتجات دفعة واحدة `... WHERE id = ANY(?) ORDER BY id FOR UPDATE` قبل الحلقة (1–2 يوم).
  5. `INSERT ... ON CONFLICT DO NOTHING` لصف الرصيد ثم `FOR UPDATE` (نصف يوم).
  6. إعادة اختبار DEFECT-038/040/041/043، واختبار COMMIT بعد تسميم (يوم).

### H7 — منع التكرار في M1 قبل المعاملة · احتمال: **منخفض** (يسبب خطأ لا تكراراً)
- **الدليل:** `api_sales_handler.dart:100-155` يفحص قبل `db.transaction` (`:282`). فهرس `global_id` الفريد يمنع التكرار الفعلي، والطلب الثاني يفشل بخطأ قيد. ومع الاتصال الواحد على SQLite تتسلسل المعاملات أصلاً.
- **الأثر:** خطأ 500 لإعادة محاولة الهاتف إن تزامنت مع الأولى، وهو متوقع مع H2 حين تتجاوز المعاملة 30s.
- **الإصلاح المقترح:** نقل فحص `globalId` إلى داخل المعاملة، وتحويل خطأ القيد الفريد على `global_id` إلى رد `duplicate: true` (نصف يوم).

### H8 — نافذة نقر مزدوج في كاشير PicPos · احتمال: **منخفض–متوسط** (فواتير مكررة منطقياً)
- **الدليل:** `checkout_controller.dart:84` (`if (state.isProcessing) return false;`)، والتعليق في `:172` يقول إن `processCheckout` بلا حارس. في `picpos_pos_checkout.dart` توجد `await` (سياسة البيع السريع، وحوار الدفع) قبل `processPayment` (`:318`). لم أتحقق هل الزر نفسه معطّل.
- **الأثر:** يخفّفه `_attemptId.idFor(...)` (`checkout_controller.dart:261`)، و`globalId` ثابت عند إعادة المحاولة.
- **الإصلاح:** علم `_saving` على مستوى الشاشة يُضبط قبل أول `await` (ساعتان).

### تشخيص تفريقي (غير مرتبط بالكمية لكنه يبدو «تلفاً»)
- **SQLCipher والمفتاح:**
  - فقدان أو تغيّر مصدر المفتاح يجعل الفتح يُحجب (`connection_io.dart:50-53`، `DbKeyBlockedException`) أو يعطي `file is not a database`.
  - استبدال `sqlite3.dll` بنسخة عادية يمنع الفتح عمداً (`:94-103`).
  - هذان يظهران «القاعدة تلفت» دون أي علاقة بحجم الفواتير. **يُستبعدان بنص الرسالة.**

---

## 3) خطة إعادة الإنتاج (قواعد اختبار فقط)

**قواعد صارمة:**
- لا اتصال بـ5432/5433.
- PG فقط على `127.0.0.1:55432`، بقاعدة `picpos_qa_bulk_<ts>` تُنشأ وتُحذف عبر `tool/pg/run_pg_suite.ps1` ونمط `test/pg_e2e/pg_world.dart:23-29`، وبتشغيل `--concurrency=1`.
- SQLite تحت `D:\qa\db_corruption\<ts>\`. هذا يخالف عادة الاختبارات الحالية (`Directory.systemTemp`) لكنه يحقق شرط المهمة، ويُضبط بـ`PICPOS_DATA_DIR` أو بمسار صريح.

**الإعداد المشترك لـSQLite:**
- `AppDatabase` على ملف بـ`NativeDatabase.createInBackground` مع **نفس PRAGMA الإنتاج** (`connection_io.dart:106-119`)، على نمط `fileIsolate` في `test/qa_e2e/tx_semantics_test.dart`.
- **قيد:** الاختبارات لا تحمّل SQLCipher. يجب ذكر ذلك في النتائج، وتشغيل L5 أيضاً على بناء Windows حقيقي إن أمكن.

| رمز | الفرضية | السيناريو | القياس / الحكم |
|---|---|---|---|
| L1 | H2 | فاتورة واحدة بـ{50, 200, 500, 2000} سطر عبر `completeSalesTransaction`. وأثناءها: (أ) استعلام قراءة «واجهة» كل 100ms، (ب) `ApiSalesHandler.postSale` بفاتورة 5 سطور كل 500ms | زمن المعاملة، وأقصى زمن انتظار للقراءة ولطلب الـAPI، وعدد الطلبات التي تتجاوز 30s. بعدها `PRAGMA integrity_check` = `ok` وثوابت مالية (القسم 4) |
| L2 | H2/H7 | 2 «كاشير» + 4 «هواتف» (`Future.wait`) × 100 فاتورة بأحجام مختلطة (5–500 سطر)، وإعادة إرسال 10% من طلبات الهاتف بالـ`globalId` نفسه بعد 30s | لا تكرار، ولا 500 غير مفسَّر، وثوابت سليمة. يمتد من `test/unit/api_concurrent_branches_stress_test.dart` |
| L3 | H3 | عملية Dart **منفصلة** (`dart run tool/qa/bulk_writer.dart`) تكتب فواتير كبيرة في حلقة. السكربت الأب يقتلها بـ`Stop-Process -Force` بعد زمن عشوائي، 100 مرة | بعد كل قتل: فتح القاعدة، و`integrity_check`، وكل فاتورة لها سطور + قيد متوازن + حركات مخزون، ولا فاتورة جزئية. المتوقع على قرص محلي: **صفر تلف** |
| L4 | H4 | اتصال ثانٍ مستقل (`NativeDatabase(file)`) يكتب كل 50ms أثناء فاتورة 500 سطر، بعد `adjustStock` أول (مهلة 5000)، مع تكرار حالة d2 | عدد `517`/`BUSY`، وأن الفاتورة الفاشلة رجعت كاملة. ثم بعد إصلاح write-first: صفر 517 |
| L5 | H5 | حلقة `createDatabaseBackup(checkpoint: walCheckpointTruncate)` كل 2s أثناء L1/L2 | لكل نسخة: فتح + `integrity_check` (لا `quick_check` فقط) + الثوابت. نسبة النسخ الفاسدة أو غير المتسقة |
| L6 | H6 | **PG:** عمليتا OS منفصلتان (`dart test` × 2 أو `dart run` × 2) على `picpos_qa_bulk_<ts>`. كل واحدة 200 فاتورة متعددة السطور على **المنتجات نفسها بترتيب معكوس**، ببادئتين مختلفتين، مع نسخة تجربة `maxInvoices=50` لـF6 | عدد `40P01`/`23505`/`25P02`، وتكرار `order_number`، و`COUNT(*)` مقابل حد التجربة، وأن كل فاتورة أُبلغ بنجاحها موجودة فعلاً، وزمن الانتظار على قفل `document_sequences` |
| L7 | H1 (اختياري) | آلة اختبار فقط: مجلد البيانات تحت OneDrive، أو محاكٍ يقفل ويقرأ `.db`/`-wal` كل 200ms. ثم L2 | `integrity_check` بعد كل 50 فاتورة |

---

## 4) اختبار الحمل المقترح

**الملفات المقترحة (لم تُنشأ):**
- `test/qa_e2e/bulk_invoice_load_test.dart` لـL1/L2/L4/L5.
- `tool/qa/bulk_writer.dart` + `tool/qa/run_kill_loop.ps1` لـL3.
- `test/pg_e2e/bulk_invoice_multiprocess_pg_test.dart` + مشغّل عمليتين لـL6.

**المعاملات (تُضبط بمتغيرات بيئة):**
- `LINES`، `INVOICES`، `WRITERS`، `PHONE_WRITERS`، `RETRY_RATIO`، `BACKUP_EVERY_MS`.

**الثوابت المفحوصة بعد كل جولة (SQL):**
1. `PRAGMA integrity_check` = `ok` و`PRAGMA foreign_key_check` فارغ (SQLite).
2. كل `sales_invoices` له ≥1 سطر، و`SUM(items.total)` يطابق رأس الفاتورة ± التقريب.
3. كل فاتورة غير مسودة لها قيد واحد متوازن (`SUM(debit)=SUM(credit)`)، ولا صفوف جديدة في `failed_autoposts`.
4. `products.current_stock` = مجموع `inventory_balances.quantity` = الرصيد الافتتاحي − مجموع حركات البيع، لكل منتج.
5. `invoice_number` و`global_id` فريدان، و`order_number` فريد ضمن الوردية (يُتوقع فشله اليوم على PG، H6-ب).
6. كل فاتورة أبلغ عنها المنادي بالنجاح موجودة (يكشف COMMIT الصامت، H6-هـ).

**المقاييس:**
- زمن الفاتورة: p50/p95/max.
- أقصى انتظار للقراءة ولـAPI.
- عدد الأخطاء حسب الرمز.
- حجم `-wal` الأقصى.
- عدد النسخ الاحتياطية الفاسدة.

**معيار القبول المقترح:**
- صفر انتهاك للثوابت 1–4 و6.
- p95 لطلب الهاتف أقل من 10s أثناء فاتورة 500 سطر.
- صفر 517 بعد إصلاح H4.
- صفر نسخ فاسدة بعد إصلاح H5.

**الربط بالبنية القائمة:**
- يدخل ضمن shard `seq` في `tool/qa/run_suite_sharded.ps1` (`parallel_test_runner.md:32,77`).
- PG فقط عبر `tool/pg/run_pg_suite.ps1`.

---

## 5) ملخص الإصلاحات والجهد

| # | الإصلاح | الفرضية | الجهد |
|---|---|---|---|
| 1 | حذف `PRAGMA busy_timeout = 5000` من `adjustStock` | H4 | ساعة |
| 2 | إغلاق القاعدة وانتظار الحفظ قبل `destroy()`/`exit(0)`، وتصحيح `exitApp` | H3 | 1 يوم |
| 3 | حارس single-instance | H4 | 0.5–1 يوم |
| 4 | فحص مسار القاعدة (شبكة/OneDrive) وتحذير أو نقل | H1 | 1–2 يوم |
| 5 | تجميع قراءات السطور + `batch()` + رفع الفحوص من `adjustStock` | H2 | 2–3 أيام |
| 6 | حد سطور وحجم لـM1 + طابور كتابة بمهلة خادم | H2/H7 | 1.5–2.5 يوم |
| 7 | معاملة write-first أو `BEGIN IMMEDIATE` | H4 | 1 يوم |
| 8 | `VACUUM INTO`/backup API بدل `File.copy` | H5 | 1–2 يوم |
| 9 | PG: advisory lock لـF6 + عدّاد رقم الطلب + `lock_timeout` + فرز أقفال المنتجات + `ON CONFLICT` للرصيد | H6 | 3–4 أيام |
| 10 | فحص `globalId` داخل المعاملة | H7 | 0.5 يوم |
| 11 | علم `_saving` قبل أول `await` في الكاشير | H8 | ساعتان |
| 12 | بناء اختبارات L1–L6 | الكل | 3–4 أيام |

**الأولوية المقترحة قبل أي إصلاح:**
1. جمع البيانات من الموقع (القسم 6).
2. ثم L1 + L3 + L4، لأنها رخيصة وتحسم بين «تجمّد/قفل» و«تلف».
3. الإصلاحات 1 و2 و3 صغيرة وآمنة، ويمكن البدء بها.

---

## 6) ما لا يمكن الجزم به من القراءة وحدها، وما نحتاجه من المالك

1. **نص الخطأ الحرفي:**
   - `database disk image is malformed` / `file is not a database` تعني تلفاً فيزيائياً، فتتجه إلى H1 أو التشخيص التفريقي.
   - `database is locked` / `517` تعني H4/H2.
   - `40P01` / `25P02` / `23505` تعني PG، أي H6.
   - «البرنامج علّق» أو «الفاتورة اختفت» تعني H2/H3.
2. **المحرّك ووضع الشبكة عند المالك:** standalone/server/client/mirror، وهل يعمل على PG. ويُعرف من إعدادات `NetworkService` و`pg_config`.
3. **مسار ملف القاعدة الفعلي**، وهل «المستندات» على OneDrive أو مجلد شبكي، ومضاد الفيروسات المستعمل.
4. **هل تعمل نسختان من البرنامج** أو أداة SQLite على الجهاز نفسه.
5. **سجلات `DiagnosticLogger`** (`API-SALE`، `[BACKUP]`، `[WAL]`) حول وقت الحادثة، وهل حصلت استعادة من نسخة احتياطية.
6. **معنى «كمية كبيرة»:** فاتورة واحدة بسطور كثيرة؟ أم عدد كبير من الفواتير متتالية؟ أم كمية رقمية ضخمة في سطر؟ الحالة الأخيرة لم تُفحص هنا، ولا تتلف القاعدة لكنها قد تكشف مشاكل دقة أو تجاوز.
7. **لم يُقَس:** زمن قفل الفاتورة الكبيرة، وأثر `busy_timeout=5000`، وسلوك `drift_postgres` عند COMMIT لمعاملة مسمومة، ووجود قيد فريد على `inventory_balances(product_id, warehouse_id)`، وهل خادم السحابة (`server/`) يكتب في قاعدة أجهزة المكتب نفسها، وهل يعمل `db_key_migration_service` أثناء تشغيل التطبيق.
8. **لم يُقرأ بالكامل:** `runBeforeOpen`، و`adjustProductStockGlobal`، و`packages/` (عدا مهلة العميل)، وكل مؤقتات المزامنة (هل كل منها يكتب فعلاً)، و`formal_plan_v3*.md` و`server_trust_audit.md` و`known_failures_register.md` (فُحصت بالبحث فقط).
9. **لا يوجد** في `.agents/qa` أو `docs/` أي بلاغ سابق عن `malformed`/`SQLITE_CORRUPT`. أقرب تقارير الحمل `pg_test_report.md:51-56` (1000 بيع متسلسل + 50 جلسة متوازية، صفر deadlock، لكن بفواتير صغيرة وبـ`fsync=off`). ولا يوجد اختبار حمل لفاتورة كبيرة السطور على مستوى القاعدة. الموجود اختبارات طباعة فقط: `test/helpers/long_invoice_harness.dart`.


## إصلاح ملاحظات المراجعة (review_db_hardening.md)

الاختبارات: `test/unit/backup_review_fixes_test.dart` (جديد) + إضافات في `db_instance_guard_test` و`app_shutdown_test` و`app_shell_close_action_test` و`api_sales_concurrent_resend_test`. كلها نجحت (البداية: فشل ترجمة/تجميع لعدم وجود الدوال).

- **(0) سقف الحجم:** `connection_io.dart` نُقل منه النسخ الاحتياطي إلى `backup_manager.dart` والمسارات إلى `db_paths.dart` (إعادة تصدير، بلا تغيير سلوك) ⇒ 19.5KB. لم يُرفع الأساس.
- **C1:** `pre_migration_backup.dart`: `takePreMigrationBackup` = لقطة القارئ المستقل، ثم احتياطيًا checkpoint(TRUNCATE) + نسخ مفحوص (يشفي الخام الممزَّق). تبقى النسخة إلزامية؛ سبب الفشل الفعلي (`BackupDiagnostics.lastFailure`) يدخل في `cause` ونص الاستثناء صُحّح. الاختبار يحاكي خامًا ممزَّقًا (صفحات مصفّرة موجودة نسختها في WAL) ويثبت فشل السلوك القديم ونجاح الجديد.
- **M1:** mutex داخل العملية حول `createDatabaseBackup`؛ و`walCheckpointTruncate` يخفّض `busy_timeout` مؤقتًا (5s) ثم يعيده فلا يجمّد الاتصال الوحيد.
- **M2:** فشل الفحص/رفض اللقطة يُكتب في `DiagnosticLogger` (وسم BACKUP)؛ النسخ اليدوي يعرض toast بالسبب (مفاتيح en.json أُضيفت يدويًا). **لم يُنفَّذ:** رسالة التصفير في `lib/services/admin/data_wipe_service.dart` (خارج النطاق المسموح)، وعلم دائم/شريط للمدير، وتراجع بين المحاولات التلقائية.
- **M3:** كان `backup()` ينسخ ملفًا غير موجود (الادّعاء السابق خاطئ). الآن `backupBeforeExit` ينسخ فعلًا بنفس مسار `createBackup` (لقطة مفحوصة) مع مؤشر ومهلة 90s؛ الفشل ⇒ حوار «البقاء / إغلاق بدون نسخة». أُزيل نداء `_performAutoBackup` من `initState` (النسخ التلقائي في `autoBackupOnStartup`). تنبيه: كل إغلاق يضيف نسخة وسياسة «آخر 7» قد تُخرج نسخ أيام سابقة (S8 لم يُعالج).
- **M4:** `ShutdownConfig.txWait` = 45s قابلة للضبط، مؤشر «جارٍ حفظ البيانات…» (`saving_data_dialog.dart`)، وإيقاف قبول اتصالات جديدة عبر `NetworkService.stopAcceptingRequests` قبل الانتظار، واستعلام `SELECT 1` كحاجز طابور. لم يُعالج: سؤال «انتظار/إغلاق قسري» عند المهلة، ومعاملات `batch()`.
- **M6:** `isLockContention`: ويندوز 32/33، POSIX 11/35/13 ⇒ «نسخة أخرى»؛ غير ذلك ⇒ `unavailable` ويتابع التشغيل مع تسجيل. أُضيف نص «قد تكون نسخة تُغلق الآن» في شاشة المنع.
- **M7:** مسار `_duplicateAfterRace` يسجّل `duplicate-after-race`، ويقارن الإجمالي (0.01) وعدد البنود؛ الاختلاف ⇒ 409 `globalId_conflict` + سجل WARN؛ فشل الاستعلام ⇒ `null`. لم يُطبَّق على الفحص المسبق (خطر 409 كاذب على إعادات متأخرة مشروعة)، ويحتاج قبول المالك للتغيير التعاقدي.
- **M5 (توثيق فقط، لم يُغيَّر القفل):** `pg_advisory_xact_lock(hashtext('picpos_order_number'))` عام ويُحجز حتى COMMIT، فكل كتابة بيع على PG تتسلسل من لحظة رقم الطلب؛ فاتورة كبيرة (≈17s) تحجز بقية الفروع؛ لا `lock_timeout`؛ deadlock غير مُثبَت ولا منفيّ. البدائل: مفتاح لكل فرع/يوم (قرار مالك)، استثناء المرتجعات، `SET LOCAL lock_timeout`. **القياس بعاملين لم يتحقق:** `tool/qa/run_pg_bulk_r2.ps1` يتطلب قاعدة الصيانة `picpos_qa` وهي غير موجودة الآن على 55432 (عامل PG آخر يعمل: `picpos_qa_s5`)؛ لم أنشئها ولم أعدّل الخادم.
