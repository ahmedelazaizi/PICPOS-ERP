# نتائج الجولة الثانية — إكمال حدود القياس السابق (SQLCipher، 100 قتل، نسخ متزامن، عمليتان، PG بمتانة)

يُحدَّث أولاً بأول. المرجع: `.agents/qa/db_corruption_bulk_invoices.md` و`.agents/qa/bulk_load_results.md` (الجولة الأولى).
القاعدة العامة: كل رقم هنا مصدره سجل تحت `D:\qa\logs\r2_*` أو مجلد تحت `D:\qa\db_corruption\<ts>\`.
التاريخ على الجهاز: 2026-11-17.

## (أ-0) كيف يحمّل الإنتاج SQLCipher وكيف حمّلناه في الاختبار (بالأدلة)

- الإنتاج: `lib/data/database/connection_io.dart:66-71` يفتح `NativeDatabase.createInBackground(file, setup: ...)` وأول جملة `PRAGMA key = <literal>` (حرفية من `DbKey.pragmaLiteral`: خام `"x'<64hex>'"` أو عبارة مرور للمفتاح القديم). ثم `:90-103` يرفض الفتح إن كان `PRAGMA cipher_version` بلا صفوف (محرّك عادي) — لأن `PRAGMA key` على sqlite3 عادي **تُتجاهل بصمت**.
- المحرّك نفسه: DLL من الحزمة `sqlcipher_flutter_libs` (`pubspec.yaml:39`) تُبنى مع `flutter build windows` وتُنسخ بجانب الـexe باسم `sqlite3.dll` (5,427,200 بايت: `build\windows\x64\runner\Release\sqlite3.dll` و`build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll`). الاعتماد المباشر على `sqlite3` ممنوع في `pubspec.yaml:72-81` لأنه يظلّل هذه الـDLL بنسخة عادية 1,665,536 بايت.
- `sqlcipher_engine.dart:79-100` (`NativeSqlCipherEngine`) يستعمل `NativeDatabase(f, setup:)` + `PRAGMA key` + فحص `cipher_version` نفسه، للفحص/التصدير/ترحيل المفتاح (اتصال ثانٍ).
- **لماذا `flutter test` العادي لا يحمّل SQLCipher:** `sqlite3` 3.3.1 (`pubspec.lock`) بلا `open.overrideFor`؛ يحمّل DLL عادية من `.dart_tool\hooks_runner\shared\sqlite3\build\download-*\sqlite3.dll` (مسارها في `.dart_tool\hooks_runner\sqlite3\*\output.json`). الآلية الموجودة والمُثبتة (`tool/run_sqlcipher_tests.ps1`، `docs/security/db-key-engine-validation.md`): تبديل مؤقت لتلك الملفات بـDLL المشروع نفسها ثم استعادتها.
- **ما أضفته:** `tool/qa/with_sqlcipher.ps1 <أمر...>` (نفس التبديل لأي أمر، منها `run_kill_loop.ps1`)، وفي `tool/qa/bulk_support.dart` الدالة `applyQaKey` تُطبَّق في `prodPragmas` قبل بقية PRAGMA الإنتاج (نفس ترتيب `connection_io.dart:71` ثم `:90-103`) حسب `QA_SQLCIPHER_KEY` = `raw:<64hex>` (نوع rawV2، يُولَّد عشوائياً لكل تشغيل) أو `pass:<نص>` (النوع القديم). الاتصال الثاني ونسخ الفحص يستعملان المفتاح نفسه. عند ضبط المفتاح: `checkInvariants` يضيف `PRAGMA cipher_integrity_check` (HMAC كل صفحة) إلى `integrity_check` الكامل.
- **الإثبات أن الملف مشفَّر فعلاً** (اختبار `ENC evidence`، السجل `D:\qa\logs\r2_enc_evidence.log`): `cipher_version = 4.10.0 community`، أول 16 بايتاً ليست `SQLite format 3`، حجم الملف 2,875,392 بايت. الاستنتاج: التغطية حقيقية لا ادّعاء؛ الـDLL المستعملة هي DLL المشروع (بصمة `sqlcipher` + الحجم >3MB يتحققهما `with_sqlcipher.ps1`).
- حدّ: الإنتاج يفتح بمفتاح مصدره `resolveDatabaseKey` (تخزين آمن) — هنا المفتاح من البيئة (نفس **النوع** والصيغة، لا نفس القيمة).

## (أ-1) L1 + L4 على SQLCipher (4.10.0)

الأمر: `$env:QA_BULK_LOAD='1'; & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/qa_e2e/bulk_invoice_load_test.dart --no-pub --name 'ENC evidence|L1 lines|L4 raw' -r expanded`
السجل: `D:\qa\logs\r2_a_L1L4_sqlcipher.log` (7 اختبارات نجحت، 2:13)؛ المجلد `D:\qa\db_corruption\20261117_171737` (`bulk_load_results.json`). ملاحظة: تشغيل L1/L4 هذا سبق إضافتي `cipher_integrity_check` إلى `checkInvariants`، فالفحص هنا `integrity_check` كامل + `foreign_key_check` + ثوابت مالية (و`cipher_integrity_check` في الأقسام اللاحقة).

| أسطر | فاتورة p50/p95/max ms | قراءة واجهة p50/p95/max | API p50/p95/max (نجح/تخطّي) | أخطاء | wal max | integrity/ثوابت |
|---|---|---|---|---|---|---|
| 50 | 604/694/694 | 93/492/592 | 201/473/473 (5/0) | لا شيء | 2.00MB | ok / سليمة |
| 200 | 1721/1926/1926 | 619/1517/1646 | 962/1691/1731 (12/0) | لا شيء | 2.16MB | ok / سليمة |
| 500 | 4405/4640/4640 | 1468/3560/3819 | 2274/4176/4273 (28/0) | لا شيء | 2.12MB | ok / سليمة |
| 2000 | 17543/18070/18070 | 6979/14953/16072 | 13875/16374/16873 (36/70) | لا شيء | 3.41MB | ok / سليمة |

L4: busy=0: كاتب ثانٍ نجح 11/160 (`sqlite_5` ×149)، فاتورتا التطبيق نجحتا (4102، 3925ms)؛ busy=5000: 160/160 (أقصى 3861ms)، فاتورتان نجحتا (3900، 4107ms)؛ حالة d2: التطبيق فشل 5/5 بـ`sqlite_517` في الحالتين؛ تراجع نظيف؛ integrity=ok؛ ثوابت سليمة.

**الاستنتاج (أ-1):** النتائج تطابق الجولة الأولى (sqlite3 عادي) تقريباً حرفاً بحرف — لا فرق يُعتدّ به في أزمنة الفواتير (الكلفة داخل Dart/المعاملة لا في تشفير الصفحات: 2000 سطر ≈17.5s في الحالتين). لا تلف، لا فاتورة جزئية، لا خطأ بالرمز. التجمّد الجزئي مثبت (واجهة 16s عند 2000 سطر). 517 في d2 100% (سلوك SQLite لا يتغيّر مع التشفير).


## (ج) نسخ احتياطي حقيقي أثناء كتابة فواتير متزامنة (H5)

الأداة: `test/qa_e2e/bulk_backup_concurrent_test.dart` (جديد). تستدعي **`createDatabaseBackup` الإنتاجية** (`connection_io.dart:365-453`: `wal_checkpoint(TRUNCATE)` ثم `dbFile.copy` في `:428`) بالـcallback نفسه الذي تمرّره التطبيق (`walCheckpointTruncate(db)`)، والمسار من `getDatabasePath()` تحت `PICPOS_DATA_DIR`، والكاتب فواتير كبيرة **على الاتصال نفسه** في حلقة متواصلة. بعد كل نسخة: فتحها بالمفتاح نفسه (SQLCipher 4.10.0) + `integrity_check` كامل + `cipher_integrity_check` + الثوابت المالية. لقياس التداخل الفعلي: `QA_COMMIT_MARKER` (commitFilter داخل SQLite يُلحق سطراً بكل COMMIT) + مقارنة ترويسة الملف الحي (بايتات 24-35) في بداية/نهاية نافذة النسخ (تغيّرها = checkpoint تلقائي كتب في `.db` أثناء النسخ).

الأمر العام: `$env:QA_BULK_LOAD='1'; [QA_H5_*]; & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/qa_e2e/bulk_backup_concurrent_test.dart --no-pub -r expanded`

| تشغيل | إعداد | نسخ | نسخ فاسدة | COMMITs داخل نافذة النسخ | ترويسة .db تغيّرت أثناء النسخ | سجل |
|---|---|---|---|---|---|---|
| 1 | حشو 200MB، فواتير 100-400 سطر، `File.copy` الإنتاجي | 40 | **0** | (لم تُقس) | (لم تُقس) | `r2_c_h5_sqlcipher.log` |
| 2 | حشو 60MB، فواتير 3-12 سطر | 100 | **0** | (لم تُقس) | (لم تُقس) | `r2_c_h5_small_sqlcipher.log` |
| 3 | حشو 250MB، 3-12 سطر | 30 | **0** | 91 | (لم تُقس) | `r2_c_h5_heavy_sqlcipher.log` |
| 4 | حشو 500MB، 40-100 سطر | 20 | **0** | 20 | 0 | `r2_c_h5_big_sqlcipher.log` |
| 5 | حشو 300MB، 150-300 سطر | 30 | **0** | 28 | 0 | `r2_c_h5_ckpt_sqlcipher.log` |
| 6 | حشو 300MB + منتجات موزّعة على جانبَي الحشو، 60-150 سطر | 30 | **0** | 28 | 0 | `r2_c_h5_split_sqlcipher.log` |
| **7** | **نفس 6 لكن النسخ على دفعات 4MB بتأخير 40ms (محاكاة قرص/مضاد فيروسات بطيء؛ نافذة ≈4s)** | 20 | **18 ممزّقة** | 201 | **18** | `r2_c_h5_throttled_sqlcipher.log`؛ الأدلة `D:\qa\db_corruption\20261117_174503_H5\slow_*.db` |

نتائج التشغيل 7 (18 نسخة): `SqliteException(11): database disk image is malformed` عند فتح/قراءة النسخة (الاثنتان الأوليان فقط سليمتان — وهما اللتان لم تتغيّر ترويسة `.db` أثناءهما). كل النسخ الفاسدة هي التي تغيّرت ترويسة الملف الحي أثناء نسخها، أي كتب فيها checkpoint تلقائي (`wal_autocheckpoint=500`) أثناء القراءة.

**الاستنتاج (ج):**
- **H5 ثبتت كآلية**: نسخ `.db` وحده بلا قفل/لقطة ينتج نسخة **تالفة فعلاً** (لا مجرد قديمة) متى كتب checkpoint أثناء النسخ. نسبة 18/20 عند نافذة 4s وكتابة فواتير متواصلة.
- **على هذا الجهاز (قرص محلي سريع، `File.copy` الحقيقية ≤1.6s) لم يُرَ تمزق** في 240 نسخة: لم يقع checkpoint داخل أي نافذة نسخ (الترويسة لم تتغيّر في 4-6). فالخطر **شرطي بطول نافذة النسخ**: قاعدة كبيرة، قرص/USB/شبكة بطيئة، مضاد فيروسات يفحص الملف، أو فاتورة كبيرة تلتزم أثناء النسخ. لا تدّعي الجولة تواتراً في الإنتاج — فقط أن الآلية حقيقية وأن النسخة التالفة **لا تُكتشف عند أخذها** (لا فحص بعد النسخ؛ `createDatabaseBackup` ترجع المسار) بل عند الاستعادة (`PendingRestore.schedule` يفحص `quick_check` فقط).
- ثابت: القاعدة الحية نفسها سليمة في كل التشغيلات (integrity_check كامل + ثوابت)، فالضرر يلحق **النسخة** لا القاعدة.


## (و) مراجعة الكود: كل مسار يكتب/ينسخ/يعبث بالملف الحي (بالأدلة ملف:سطر)

طريقة المراجعة: قارئ للقراءة فقط على `lib/` و`server/` + تحقق يدوي من الأسطر الحرجة بـgrep. لا تشغيل فعلي إلا حيث ذُكر.

| المسار | الدليل | متى يعمل / الحارس | الحكم |
|---|---|---|---|
| **النسخ الاحتياطي `File.copy` للملف الحي** (يُنادى من: `settings_repository_impl.dart:62` يدوي، `database_startup.dart:1766` إقلاع تلقائي بالتوازي مع الكتابة، `data_wipe_service.dart:94` قبل التصفير) | `connection_io.dart:428` (قبل الإصلاح؛ بعده `place(...)` الأقرب `:445`) | وقت التشغيل والاتصال مفتوح؛ لا قفل بين `wal_checkpoint(TRUNCATE)` والنسخ؛ `wal_autocheckpoint=500` في `:117` | **عيب مثبت (H5)** — قسم (ج): نسخة ممزّقة 18/20 عند نافذة 4s. أُصلح (قسم ز) |
| نسخة ما قبل الترحيل (`createDatabaseBackup()` بلا معاملات) | `database_migrations.dart:131` | داخل `onUpgrade` عند الإقلاع، بلا كتابة متزامنة (الاتصال لم يكتمل) ولا checkpoint (`:125` تعليل) | آمن؛ لم يُغيَّر عمداً (لا اتصال متاح للـVACUUM INTO داخل الترحيل) |
| `exportBackupToPath` | `connection_io.dart:631` | نسخ ملف نسخة موجودة في `backups/` لا القاعدة الحية | آمن |
| `restoreDatabaseBackup` ← `PendingRestore.schedule` | `connection_io.dart:492`، `pending_restore.dart:64-78` (نسخ إلى `.tmp` ثم `canOpen` على النسخة ثم rename) | وقت التشغيل لكن **لا يلمس الحيّ** | آمن |
| `PendingRestore.apply` (استبدال الملف الحي) | `pending_restore.dart:100-122` (`db.rename(pre)`، حذف `-wal/-shm`، `staged.rename(dbPath)`) | **إقلاع فقط** قبل فتح المقبض: `resolveDatabaseKey` (`db_key_startup.dart:20`) من `openConnection` `connection_io.dart:50`؛ حارس النسخة الواحدة `main.dart:292-293` | آمن بشرط الحارس؛ الحارس **يفشل مفتوحاً** إن تعذّر فتح ملف القفل (`db_instance_guard.dart`: «unavailable ⇒ لا منع») ثم `main.dart` يتابع عند أي استثناء — نافذة نظرية لنسختين |
| ترحيل المفتاح `DbKeyMigrationService.migrate` (نسخ، تصدير، rename للحي، حذف `-wal/-shm`) | `db_key_migration_service.dart:314` (نسخ pre-v2)، `:373-386` (rename)، `:379` | **إقلاع فقط**: الاستدعاء الوحيد `db_key_boot.dart:248/254/287` ضمن `resolveDatabaseKey` قبل إنشاء المقبض؛ زر الواجهة يكتب ملف طلب فقط (`db_encryption_actions.dart:131`) والإقلاع التالي ينفّذه. قفل `.key-migration.lock` يستبعد مرحِّلاً آخر لا مقبض التطبيق | آمن (لا تشغيل أثناء عمل التطبيق). **سؤال المالك السابق «هل يعمل أثناء التشغيل؟»: لا** |
| `NativeSqlCipherEngine.canOpen/inspect` (اتصال ثانٍ على الحي) | `sqlcipher_engine.dart:119,135` | إقلاع (تحديد المفتاح)، وأثناء التشغيل عبر `exportPortable` (`database_encryption_block.dart:147` → `db_encryption_actions.dart:155` → `db_key_portable_export.dart:44`) | قراءة فقط؛ `_NoopUser` يمنع كتابة `user_version` (`:66-75`) |
| `exportTo` (ATTACH + `sqlcipher_export`) على الحي | `sqlcipher_engine.dart:179-197` | تصدير محمول أثناء التشغيل بلا انتظار معاملات | **لا يكتب في المصدر**؛ خطر منطقي صغير: عدّادات `inspect` تختلف إن كُتب أثناء التصدير فيفشل التصدير بلا تلف. **لم يُختبر بالتشغيل** هنا |
| `checkpointTruncate` على الحي | `sqlcipher_engine.dart:167`، المنادي الوحيد `db_key_migration_service.dart:301` | إقلاع فقط | آمن |
| `VACUUM` (`runFullMaintenance`/`compactDatabase`) | `data_maintenance_dao.dart:141` | لا منادٍ في `lib/` (ميّت) | آمن الآن؛ لو فُعِّل يعيد كتابة الملف كله ويحتاج مساحة بحجمه |
| `BackupService.performBackup` | `lib/core/services/backup_service.dart:40` (`dbFile.copy`) | مسار `Directory.current/database.sqlite` ليس مسار القاعدة الحية | غير فعّال (قديم)؛ لا تلف |
| `deleteBackup` | `settings_repository_impl.dart` (يحذف أي مسار يُمرَّر) | بلا حارس مسار؛ الواجهة تمرّر مسارات `listBackups` فقط | غير واضح (UNCLEAR) — لا تلف مثبت |
| `server/` | `server/lib/src/db/database.dart` (Postgres فقط) | لا يلمس SQLite المكتب | آمن |
| الاتصال الوحيد `openConnection` | `connection_io.dart:66-119` | بعد `resolveDatabaseKey`؛ WAL + `synchronous=NORMAL` + `wal_autocheckpoint=500` | سليم |

**ما لم يُفحص / حدود:** `app_shell_close_action.dart` و`app_shutdown.dart` (قُرئا في الجولة الأولى فقط)؛ لا بحث شامل عن كل `File(...).delete()` خارج الأنماط المذكورة؛ لا اختبار فعلي لتصدير محمول أثناء الكتابة.



## (ز) إصلاح H5 — مراجعة الإصلاح الجزئي وإكماله (الجولة 3، 2026-11-17)

### ما وُجد في الإصلاح الجزئي غير الملتزم (git diff) وما صُحّح
الجزئي: `VACUUM INTO` على **اتصال التطبيق نفسه** (`vacuumIntoSnapshot(db, dest)`) يُجرَّب أولاً ثم الرجوع إلى `checkpoint + File.copy`. اختبار SQLCipher الحقيقي له (`backup_snapshot_real_test.dart`, 2 اختبار) **نجح**: ملف الناتج مشفَّر بالمفتاح نفسه (rawV2 والقديم)، يفتح به، يرفضه مفتاح خاطئ وبلا مفتاح، ويشمل ما في الـWAL (السجل `D:\qa\logs\r3_a_snap_tests_0.log`: 6 نجحت).
ثغرات الجزئي (مُثبتة بالقراءة والقياس):
1. **لا فحص بعد النسخ** إطلاقاً: النسخة (من اللقطة أو من `File.copy` الاحتياطي الذي يبقى عرضة للتمزق) تُعتمد دون `integrity_check`/`cipher_integrity_check`.
2. **اسم الملف النهائي `.db` يُكتب مباشرة**: قتل العملية أثناء `VACUUM INTO` يترك ملفاً جزئياً **باسم نسخة صالحة** يظهر في `listBackups` ويدخل في تدوير آخر 7 نسخ (فيدفع نسخة سليمة خارج النافذة).
3. **اللقطة على اتصال التطبيق الوحيد تحجز الكتابة**: قياس (`D:\qa\db_corruption\20261117_191923_H5`، حشو 300MB، فواتير 60–150 سطراً، نسخ متواصل): زمن النسخة 3.3–5.2s، وزمن الفاتورة p50/p95/max = 824/4296/4427ms، و105 فاتورة في 149s (مقابل 158 في 129s مع `File.copy` غير المفحوص). أي أن كل فاتورة تنتظر طول زمن النسخة.
4. رسالة سجل مكسورة (`no free name for )`) — صُحّحت.

### التصحيح المُنفَّذ (ملفات)
- `lib/data/database/backup_verify.dart` (جديد): `verifyBackupFile` (`integrity_check` كامل + `cipher_integrity_check` + رفض الترويسة النصّية عند وجود مفتاح + رفض المفتاح الخاطئ) و`vacuumIntoOnReaderConnection`، كلاهما على **اتصال مستقل داخل isolate منفصل** (قارئ WAL لا يحجز الكاتب). `user_version` يُقرأ في `setup` كي لا يكتب drift فوقه.
- `lib/data/database/backup_placement.dart`: كل نسخة تُكتب `<name>.db.partial` ثم تُفحص ثم `rename` ذرّي إلى `.db`؛ الفاسدة تُحذف (مع `-wal/-shm`) ويُرجَع `null` والسبب في `BackupDiagnostics.lastFailure`؛ الرجوع إلى `File.copy` يبقى لكنه **مفحوص أيضاً** (محاولتان). لا تدوير (`_cleanOldBackups`) إلا بعد نجاح نسخة جديدة ⇒ النسخة السابقة السليمة لا تُمسّ. `cleanStalePartials` ينظّف بقايا `.partial` الأقدم من 30 دقيقة.
- `lib/data/database/connection_io.dart`: `_backupKey` (يُضبط في `openConnection`)، `snapshotViaReaderConnection` (يمرَّر كـ`snapshot:`)، `verify` افتراضي بمفتاح القاعدة الحيّة، `debugSetBackupKey`/`debugCopyFile` للاختبار. المواضع الثلاثة (`settings_repository_impl`, `database_startup`, `data_wipe_service`) تمرّر `snapshotViaReaderConnection`. `connection_web.dart`: بديل `false`.
- اختبارات: `test/unit/backup_consistent_snapshot_test.dart` (+4: لقطة على اتصال مستقل رغم قارئ ممسك، **رفض نسخة ممزّقة مع بقاء السابقة السليمة بايتاً ببايت وبلا `.partial`**، الرجوع المفحوص، تنظيف `.partial`) و`backup_snapshot_real_test.dart` (+1 على SQLCipher: سليمة تمرّ؛ مفتاح خاطئ، صفحة مشفَّرة معطوبة (HMAC)، ونسخة نصّ صريح كلها تُرفض). النتيجة على SQLCipher 4.10.0: 11 اختبار نجح (`D:\qa\logs\r3_a_snap_tests_1.log`).

### إعادة H5 المقيّد وغير المقيّد (حشو 300MB، فواتير 60–150، 20 محاولة، SQLCipher 4.10.0، مفتاح rawV2)
الأمر العام: `$env:QA_BULK_LOAD='1'; $env:QA_H5_PAD_MB='300'; $env:QA_H5_LINES_MIN='60'; $env:QA_H5_LINES_MAX='150'; $env:QA_H5_BACKUPS='20'; $env:QA_H5_FIXED=<1|copy>; $env:QA_H5_THROTTLE_MS=<0|40>; & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/qa_e2e/bulk_backup_concurrent_test.dart --no-pub -r expanded`

| تشغيل | إعداد | نسخ مُعتمدة | **معتمدة فاسدة** | مرفوضة بالفحص | فاتورة p50/p95/max ms | زمن النسخة | فواتير/مدّة | سجل |
|---|---|---|---|---|---|---|---|---|
| قبل (r2_c_h5_throttled) | `File.copy` مبطّأ 40ms/4MB، بلا فحص | 20 | **18** | – | – | 3.7–4.5s | 194/149s | `r2_c_h5_throttled_sqlcipher.log` |
| بعد 1 | الإنتاجي: لقطة على اتصال مستقل + فحص | 20 | **0** | 0 | 966/1419/2006 | 8.3–11.5s | 287/280s | `r3_a_h5_fixed_v2_sqlcipher.log` (`20261117_192944_H5`) |
| بعد 2 | نفسه + `QA_H5_THROTTLE_MS=40` (لا أثر للتبطيء: لا نسخ ملف في هذا المسار) | 20 | **0** | 0 | 1010/1594/2534 | 7.8–11.1s | 287/296s | `r3_a_h5_fixed_throttled_sqlcipher.log` (`20261117_193513_H5`) |
| بعد 3 | **مسار `File.copy` الاحتياطي المبطّأ نفسه (محاكاة قرص بطيء) لكن مع الفحص** | 14 | **0** | **6** (`integrity_check`، بعد محاولتين لكل منها) | 1044/1496/2101 | 8.0–16.2s | 283/295s | `r3_a_h5_copy_throttled_sqlcipher.log` (`20261117_194222_H5`) |
| مرجع: اتصال التطبيق نفسه (مرفوض كتصميم) | `VACUUM INTO` على اتصال التطبيق | 20 | 0 | 0 | 824/4296/4427 | 3.3–5.2s | 105/149s | `r3_a_h5_fixed_v1_sqlcipher.log` |
| مرجع: `File.copy` الأصلي بلا فحص (غير مبطّأ) | – | 30 | 0 | – | – | 0.26–0.97s | 158/129s | `r2_c_h5_split` |

كل نسخة «معتمدة» أُعيد فحصها خارج الإنتاج بـ`checkInvariants` (`integrity_check` كامل + `foreign_key_check` + `cipher_integrity_check` + الثوابت المالية) والقاعدة الحيّة سليمة في كل التشغيلات.

### الاستنتاجات
- **ثبت**: النسخ الفاسدة المعتمدة = **0** في كل أوضاع الإصلاح؛ وحتى المسار الاحتياطي المعرَّض للتمزق صار يرفض النسخة (6 من 20 رُفضت بدلاً من اعتماد 18 فاسدة)، وتُرجع `null` فتُلغي أدواتُ التصفير الحذف.
- **الأداء**: لا تراجع في الحرج (الفاتورة): الكتابة تستمر أثناء النسخة (p95 1.4–1.6s مع نسخ متواصلة، مقابل 4.3s لو اللقطة على اتصال التطبيق). التكلفة: **زمن النسخة نفسه** ≈ 8–11s لقاعدة 300MB (كان 0.3–1s للنسخ غير المفحوص) بسبب `VACUUM INTO` + `integrity_check` + `cipher_integrity_check` كاملة؛ ومعدّل الفواتير أثناء نسخ **متواصل** ≈ −16% (287/280s مقابل 158/129s = 1.02 مقابل 1.22/s). النسخ في الإنتاج نادر (إقلاع/يدوي/قبل تصفير) فالأثر محدود، لكنه حقيقي.
- **لم يثبت/حدود**: (1) نافذة النسخ المبطّأة تحاكي قرصاً بطيئاً بدفعات 4MB لا قرصاً/مضاد فيروسات حقيقياً؛ (2) لم يُقَس سلوك قاعدة بحجم GB (الفحص الكامل خطّي في الحجم ⇒ دقائق)؛ (3) النسخة تُفحص بعد كتابتها لا قبل — يلزم مساحة قرص مرتين مؤقتاً؛ (4) نسخة ما قبل الترحيل (`database_migrations.dart:131`) لم تتغيّر (لا اتصال؛ وتمرّ الآن بالفحص تلقائياً بلا لقطة)، (5) المفتاح المُحتفَظ به في الذاكرة (`_backupKey`) نفس مفتاح الاتصال الحيّ؛ لم يُراجَع أمنياً أبعد من ذلك.


## (ح) 100 قتل فعلي على SQLCipher مع النسخ الاحتياطي الإنتاجي المتوازي (الجولة 3) — يُحدَّث بعد كل دفعة

الأداة: `tool/qa/run_kill_loop.ps1` (جديد في هذه الجولة: `-Backup` يشغّل في العملية الكاتبة حلقة `createDatabaseBackup` الإنتاجية بلقطة القارئ المستقل + الفحص كل 0.1–1.6s، و`-KillMode backup` يقتل أثناء نافذة النسخ، `-PadMb` حشو 120MB لتطويل النسخ، `-KeepSnapshots` لقطة طبق الأصل بعد كل قتل؛ و`taskkill` غير مُسقِط). القتل `Stop-Process -Id <pid flutter_tester> -Force` ثم `taskkill /T /F`؛ الأوضاع `mixed` = random/commit(0–8ms بعد COMMIT)/ckpt(15–120ms بعد COMMIT)/backup. المفتاح rawV2 ثابت عبر الدفعات (`D:\qa\logs\r3_kl_key.txt`). المجلد الواحد للدفعات كلها: `D:\qa\db_corruption\20261117_KL100`. بعد كل قتل تفتح الجولة التالية القاعدة وتفحص: `integrity_check` كامل + `foreign_key_check` + `cipher_integrity_check` + ثوابت مالية (لا فاتورة بلا بنود، رأس=بنود، قيد واحد متوازن، مخزون=حركات=أرصدة، لا تكرار أرقام) + أن كل فاتورة أُبلغ بنجاحها موجودة، ثم تفحص بشكل مستقل كل نسخة `.db` معتمدة جديدة في `backups/` (فحص كامل + ثوابت).

### الدفعة 1 (قتل 1–20؛ 7.4 دقيقة؛ السجل `D:\qa\logs\r3_b_batch1_sqlcipher.log`)
- أوضاع: ckpt=5، random=2، commit=7، backup=6؛ قُتلت العملية أثناء نافذة نسخ احتياطي في 18/20؛ قُتلت وسط معاملة 19/20؛ داخل نافذة COMMIT/checkpoint 10.
- القاعدة الحيّة: `integrity_check=ok` و`foreign_key_check=0` و**الثوابت المالية سليمة في كل الجولات** (لا فاتورة جزئية، لا قيد غير متوازن، لا فاتورة أُبلغ بنجاحها ومفقودة)؛ 13 فاتورة مُلتزَمة (5732 بند) من 31 بداية.
- النسخ: 9 نسخ `.db` معتمدة فُحصت مستقلّاً: **0 فاسدة**؛ 0 رفضتها الإنتاجية؛ بقايا `.partial`/`.partial-journal` من العمليات المقتولة = 28 ملفاً (لا تظهر كنسخ؛ لا تُنظَّف إلا بعد 30 دقيقة — تراكم ≈2.3GB خلال الاختبار).
- **ظاهرة تحتاج تفسيراً — `cipher_integrity_check` على القاعدة الحيّة أعطى 25–31 «صفحة فاسدة» في الجولات 11–14 و17–20** (8 من 22 فحصاً) بينما `integrity_check=ok` والثوابت سليمة وكل ما أُبلغ بنجاحه موجود. الجولتان 15–16 و21 نظيفتان. العلاقة الظاهرة: يظهر بعد قتل اتسع فيه ملف القاعدة (133,373,952 ثم 133,713,920 ثم 134,217,728 بايتاً عند الجولات السيئة).

### الدفعة 2 (قتل 22–41؛ 6.9 دقيقة؛ `r3_b_batch2_sqlcipher.log`) — mixed: ckpt=3، random=4، commit=7، backup=6
فحوص القاعدة الحيّة 22–42: كلها نظيفة؛ نسخ معتمدة مفحوصة مستقلّاً حتى الآن 18، 0 فاسدة؛ الثوابت سليمة. (انتهاكات `cipher_integrity_check` السابقة لم تتكرر هنا.)

### الدفعة 3 (قتل 43–62، `-KillMode ckpt` كله؛ 7.9 دقيقة؛ `r3_b_batch3_ckpt_sqlcipher.log`)
قتل 15–120ms بعد COMMIT (لحظة الـcheckpoint التلقائي). الجولة 52 أعطت `cipher_integrity_check` = 12 صفحة؛ لقطة طبق الأصل (`snap\s_0051.db` + `-wal`) أُخذت قبل فتحها. باقي الفحوص نظيفة، نسخ مفحوصة 30، 0 فاسدة.

### تشخيص ظاهرة `cipher_integrity_check` (أثبتناها، `tool/qa/cipher_diag.dart`، السجل `D:\qa\logs\r3_b_cipher_diag_s51b.log`)
على نسخة عمل من اللقطة (لا تمسّها): ملف القاعدة 33,951 صفحة (4096) بينما `PRAGMA page_count`=34,029 (أي 78 صفحة حالية لا تزال في الـWAL)؛ `cipher_integrity_check` ⇒ 12 صفحة: `HMAC verification failed for page 33932, 33934, 33935, 33936, ...` (ثقوب/أصفار داخل الملف: كتب الـcheckpoint المقتول بعض الصفحات فقط)؛ `integrity_check`=ok؛ `wal_checkpoint(TRUNCATE)` ⇒ [0,0,0]؛ ثم `cipher_integrity_check` ⇒ **0 صف**، وملف القاعدة 34,029 صفحة، و`integrity_check`=ok.
**الاستنتاج:** `PRAGMA cipher_integrity_check` يقرأ ملف القاعدة الخام لا عبر الـWAL، فبعد قتل في منتصف checkpoint يُبلّغ عن صفحات نسختُها الصحيحة في الـWAL. لا تلف: السلامة تُحدَّد بـ`integrity_check` (WAL-aware) وهي ok دائماً. **أثر عملي على النسخ الاحتياطي:** هذا بالضبط ما يجعل `File.copy` بلا checkpoint ناقصة/ممزّقة — واللقطة `VACUUM INTO` (تقرأ عبر الـWAL) لا تتأثر، والفحص الجديد للنسخ يجري على الملف الناتج الكامل (بلا WAL) فلا يقع فيه هذا الالتباس. عُدِّل `checkInvariants` (`tool/qa/bulk_support.dart`): يسجّل عدد صفحات `cipher_integrity_check` قبل التفريغ كمعلومة (`cipher_check_rows_before_checkpoint`) ثم يفرّغ ويعيد الفحص، والانتهاك هو ما يبقى **بعد** التفريغ. الجولات 11–14 و17–20 (دفعة 1) و52 (دفعة 3) ← **تُصنَّف false positive من هذا النوع** (لم تُحفظ لقطات للدفعة 1 فلا تشخيص مباشر لها؛ تصنيفها استدلال من التطابق مع 52: ظهورها بعد قتل اتسع فيه الملف، و`integrity_check`=ok والثوابت سليمة والنهاية سليمة).

### الدفعة 4 (قتل 64–83؛ 6.5 دقيقة؛ `r3_b_batch4_sqlcipher.log`) — بعد تعديل `checkInvariants` (التفريغ قبل الحكم على cipher)
mixed: ckpt=5، random=6، commit=5، backup=4. لا فحص سيئ جديد (الإجمالي ما زال 9 فحوص «سيئة» كلها من الدفعتين 1 و3). الفحص الجديد سجّل `cipher_check_rows_before_checkpoint` = 19 (جولة 66) و19 (79) و23 (82) — **0 انتهاك بعد التفريغ**، أي الظاهرة تتكرر (3 من 21 فحصاً) وتزول بالتفريغ كما في التشخيص. نسخ معتمدة مفحوصة مستقلّاً حتى الآن 40، 0 فاسدة، 0 مرفوضة. القاعدة: 61 فاتورة (25,344 بند)، `integrity_check`=ok، الثوابت سليمة.

### الدفعة 5 (قتل 85–104؛ 8.5 دقيقة؛ `r3_b_batch5_sqlcipher.log`) + **حصيلة الـ100 قتل**
الأمر لكل دفعة: `powershell -NoProfile -File D:\qa\logs\r3_kl_batch.ps1 -StartIter <n> -Kills 20 -Tag batchN -Mode <mixed|ckpt>` الذي يشغّل `& D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 powershell -NoProfile -File tool\qa\run_kill_loop.ps1 -Kills 20 -StartIter <n> -KillMode <mode> -Backup -KeepSnapshots -PadMb 120 -RunDir D:\qa\db_corruption\20261117_KL100 -ProjectRoot D:\PICPOS-ERP -Seed 20261117` بمفتاح SQLCipher rawV2 ثابت. كل دفعة ≤ 8.5 دقيقة (< 15).
**الحصيلة (kill_log.jsonl + check_*.json، 100 سجل قتل، 105 فحصاً بعد-قتل، المجلد `D:\qa\db_corruption\20261117_KL100`):**
- قتل فعلي 100/100 (لا «never ready»)؛ بالأوضاع: ckpt=43، commit=24 (0–8ms بعد COMMIT)، random=16، backup=17؛ **قُتلت العملية وسط معاملة فاتورة 93/100، داخل نافذة COMMIT/checkpoint 59/100، وأثناء نسخة احتياطية جارية 83/100** (133 نسخة بدأت: 50 اكتملت واعتُمدت، الباقي قُتل أثناء `VACUUM INTO`/الفحص ⇒ بقايا `.partial`).
- بعد **كل** قتل: `integrity_check` = ok في 105/105؛ `foreign_key_check` = 0 في 105/105؛ الثوابت المالية سليمة في 105/105 (لا فاتورة بلا بنود/جزئية، رأس=بنود، قيد واحد متوازن لكل فاتورة، مخزون=حركات=أرصدة، لا تكرار `invoice_number`/`global_id`، لا `failed_autoposts`)؛ لا فاتورة أُبلغ بنجاحها ومفقودة (0). النهاية: 79 فاتورة مُلتزَمة (34,156 بنداً).
- `cipher_integrity_check`: 0 انتهاك بعد التفريغ في كل الفحوص؛ 9 فحوص (الجولات 11–14، 17–20، 52) بدت «سيئة» قبل تعديل الأداة وفُسِّرت أعلاه (ملف خام/WAL)، وسُجّل 4 حالات أخرى بعد التعديل (66، 79، 82، 90) زالت بالتفريغ.
- النسخ الاحتياطية: 53 نسخة `.db` معتمدة فُحصت مستقلّاً (فحص كامل + ثوابت): **0 فاسدة**؛ **0 نسخة جزئية ظهرت باسم `.db`** رغم 83 قتلاً أثناء النسخ (بقايا: 59 `.partial` + 35 `.partial-journal` ≈ كلها كبيرة الحجم، لا تظهر في `listBackups` ولا تدخل التدوير)؛ زمن النسخة المكتملة (لقطة + فحص كامل لقاعدة ≈135MB مشفّرة) 3.5–6.0s (متوسط 4.1s) أثناء كتابة فواتير 100–800 سطر.
- لم يُنفَّذ: `-PowerLoss` (بتر WAL) في هذه الجولة؛ ولا قطع كهرباء حقيقي (قتل العملية لا يفقد ما كتبه نظام التشغيل في ذاكرته المؤقتة، فلا يختبر `synchronous=NORMAL` عند انقطاع الطاقة). **حد معروف**: بقايا `.partial` من عملية مقتولة تبقى حتى أول نسخة لاحقة بعد 30 دقيقة (قد تبلغ حجم القاعدة).


## (ط) L2 — كاشيران + 4 هواتف + إعادة إرسال 10% بالـglobalId نفسه، على SQLCipher 4.10.0 (الجولة 3)

الأمر: `$env:QA_SQLCIPHER_KEY=<rawV2>; $env:QA_BULK_LOAD='1'; $env:QA_L2_N='100'; & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/qa_e2e/bulk_l2_multiclient_test.dart --no-pub -r expanded`. السجل `D:\qa\logs\r3_c_l2_sqlcipher.log` (11:30 دقيقة منها 339s قياس)، المجلد `D:\qa\db_corruption\20261117_204209_L2\l2_results.json`. المنفِّذون كلهم على الاتصال الوحيد نفسه (كالتطبيق): 2 كاشير عبر `SalesTransactionOrchestrator.completeSalesTransaction` + 4 هواتف عبر `ApiSalesHandler.postSale`؛ 100 فاتورة لكل منفِّذ بأحجام مختلطة (70% 5–20 سطراً، 25% 50–150، 5% 300–500)؛ 52 إعادة إرسال (28 **متزامنة** والأولى لم تنتهِ، 24 متأخرة).
- الأصل: كاشير 200/200 نجح، هاتف 400/400 نجح، **0 أخطاء**؛ لا تكرار `global_id` (400 فريد)، كل فاتورة موجودة مرة واحدة (0 مفقودة/مكررة)، 600 فاتورة، `integrity_check`=ok، `foreign_key_check`=0، الثوابت المالية 0 انتهاك.
- الإعادة المتأخرة (24): 24/24 ⇒ HTTP 200 `duplicate:true` (سليمة).
- **عيب مثبت (H7)**: الإعادة **المتزامنة (28/28) ⇒ HTTP 500 `{"error":"internal_error","code":"sale_failed"}`** رغم أن الفاتورة محفوظة (فحص التكرار قبل المعاملة يمرّ للطلبين؛ الفهرس الفريد `global_id` يمنع التكرار الفعلي فيفشل الثاني بـSQLite 2067). النتيجة: لا تكرار في القاعدة لكن الهاتف يتلقى فشلاً كاذباً. (هذا ما كان يتوقعه `test/unit/api_sales_concurrent_resend_test.dart` الموجود في الشجرة.)
- زمن الانتظار (طابور اتصال واحد): كاشير p50/p95/max = 471/11,687/26,801ms؛ هاتف 972/11,897/**43,922ms** — الأقصى يتجاوز مهلة العميل 30s، وهو بالضبط شرط إعادة الإرسال المتزامنة.

### الإصلاح المُنفَّذ (صغير، في `lib/services/api/api_sales_handler.dart` + `api_sales_post_support.dart`)
`postSale` يحفظ `globalId` المُرسَل، وفي `catch` إن كان الخطأ تعارض فهرس فريد (`2067`/`23505`/`UNIQUE`) **وصف الفاتورة موجود فعلاً بهذا الـglobalId** يرجع 200 `{success:true, duplicate:true, serverId, invoiceNumber, orderNumber}` كالإعادة المتأخرة. أي خطأ آخر يمرّ كما كان. التحقق: `test/unit/api_sales_concurrent_resend_test.dart` ينجح (`D:\qa\logs\r3_c_resend_unit.log`)؛ إعادة L2 (N=40، إعادة 25%) في القسم التالي.

### إعادة L2 بعد الإصلاح (N=40، إعادة 25%؛ `D:\qa\logs\r3_c_l2_after_fix_sqlcipher.log`، المجلد `D:\qa\db_corruption\20261117_204951_L2`، 119s)
إعادة متزامنة 19/19 ⇒ **200 `duplicate:true`** (كانت 28/28 ⇒ 500)، إعادة متأخرة 23/23 ⇒ 200 duplicate؛ 240 فاتورة (80 كاشير + 160 هاتف)، 160 `global_id` فريداً، 0 مفقود/مكرر، 0 أخطاء في الأصول، `integrity_check`=ok، 0 انتهاك ثوابت. زمن: كاشير p50/p95/max 452/7,099/15,376ms؛ هاتف 1,388/10,674/18,329ms. **لم يثبت/حدّ:** الاختبار على اتصال واحد في عملية واحدة (كالتطبيق) لا عمليتين؛ المسار نفسه تحت PostgreSQL (23505) لم يُجرَّب لـL2 (الشرط في الإصلاح يغطيه لكن بلا اختبار).


## (ي) PostgreSQL الاختباري (127.0.0.1:55432 فقط) — حمل أكبر، ثم fsync=on، ثم انهيار (الجولة 3) — يُحدَّث

الأداة: `tool/qa/run_pg_bulk_r2.ps1` (عمّال OS متوازون على المنتجات نفسها بترتيبات مختلفة + sampler لانتظار الأقفال + verify SQL + `pg_amcheck --heapallindexed` + `checksum_failures`)، القواعد `picpos_qa_bulk_<ts>` تُنشأ وتُحذف. الإعداد الأصلي للخادم (README): `pg_ctl -D D:\qa\pg-test\data -o "-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=off"`؛ **`data_checksums=on` مفعّل أصلاً** (PostgreSQL 18.4 افتراضياً) فلا حاجة لمجموعة بيانات جديدة ولا `pg_checksums --enable`. أُضيف للسكربت `-PgLog` وتفكيك `-Workers` (انظر التالي).

### D1 — تشغيل أول (fsync=off): **عامل واحد بالخطأ** (خلل أداة، صُحّح)
`& D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_bulk_r2.ps1 -Workers A,B -Invoices 600 ...` — الغلاف `flutter_serial.ps1` يمرّر `A,B` كنص واحد `'A B'` فاشتغل **عامل واحد اسمه «A B»** لا اثنان (اكتُشف من `workers=["A B"]` في المخرجات). صُحّح بتفكيك الاسم في السكربت. نتيجة هذا التشغيل تبقى مرجع **عملية واحدة**: 600/600 فاتورة (5–12 سطراً)، 732s، p50/p95/max = 1182/1742/2906ms، 0 أخطاء SQLSTATE، `deadlocks=0`، `pg_amcheck` exit 0 بلا مخرجات، `checksum_failures=0` (216 جدول)، 0 انتهاك ثوابت، لا `order_number` مكرر. السجل `D:\qa\logs\r3_d_pg_load_fsyncoff.log`؛ `20261117_205210_R2pg`.


### D2 — محاولة سابقة مقطوعة (لا نتيجة)
وُجد في بداية هذه الجلسة تشغيل D2 يتيم (`D:\qa\db_corruption\20261117_210803_R2pg`، السجل `D:\qa\logs\r3_d_pg_load2w_fsyncoff.log`، عاملان A,B × 700، fsync=off): توقّفت عملياته عند 21:14:56 دون `worker_*.json` ولا `verify.json` (العملية الأم لم تعد موجودة) — نحو 100 فاتورة معلنة لكل عامل (`ok_A.txt`/`ok_B.txt` ≈ 805 بايت) خلال ≈ 6 دقائق. **لا تُعتمد أي أرقام منه.** حُذفت قاعدته اليتيمة `picpos_qa_bulk_20261117_210803` (اختبارية فقط) وأُعيد التشغيل أدناه.


### D2a — عمليتان OS (A أمامي، B معكوس) على 20 منتجاً نفسها، fsync=off، أسطر 3–8، حدّ زمني 600s/عامل
الأمر: `& D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-ERP\tool\qa\run_pg_bulk_r2.ps1 -ProjectRoot D:\PICPOS-ERP -Workers A,B -Invoices 5000 -MinLines 3 -MaxLines 8 -WorkSec 600 -MaxRunSec 780` (أُضيف للأداة `-WorkSec` وفي اختبار العامل `PG_L6_MAXSEC` ليتوقف العامل بنظافة؛ `-ProjectRoot` صريح لأن `$PSScriptRoot` رجع فارغاً عبر `flutter_serial`). السجل `D:\qa\logs\r3_d2a_pg_2w_fsyncoff.log`، `20261117_212531_R2pg`. (محاولتان سابقتان في هذه الجلسة أُوقفتا يدوياً: فشل `$PSScriptRoot`، ثم تشغيل 4 عمال بلا حدّ زمني تبيّن أنه يتجاوز 840s فأُلغي؛ لا أرقام منهما.)
- **عاملان فعلياً** (`workers=["A","B"]`): 808 فاتورة (404+404) في 602s ⇒ 1.34 فاتورة/ث؛ كلها أُبلغ بنجاحها وكلها موجودة (`reported_but_missing=0`، `in_db_not_reported=0`).
- أخطاء SQLSTATE: **لا شيء** (40P01/25P02/23505 = 0)؛ `deadlocks=0`؛ `xact_rollback=15` (مصدرها غير محدَّد — لم تُفحص؛ لا أخطاء مسجّلة في العمال: `errors_by_sqlstate` فارغة).
- زمن الفاتورة p50/p95/max: A 1453/2064/3504، B 1447/1992/2972 ms (مقابل 1182/1742/2906 لعملية واحدة في D1 ⇒ ≈ +23% للعملية، لكن الإنتاجية الكلية 1.34/ث مقابل 0.82/ث).
- **انتظار `document_sequences`** (sampler كل 25ms): `SELECT 1 FROM document_sequences WHERE prefix=$1 FOR UPDATE` — 806 حلقة انتظار (≈ كل فاتورة تقريباً)، p50/p95/max = 640/950/1682ms، المجموع 532s من أصل ≈1204s عمل للعاملين (≈44%)؛ `INSERT INTO document_sequences … ON` حلقة واحدة 663ms؛ أقصى منتظرين متزامنين 1 (عاملان فقط). لم يظهر انتظار على أقفال المنتجات/الأرصدة في العيّنات (القفل المسلسِل هو الأول في المعاملة ⇒ يمنع ترتيبين مختلفين للمنتجات من التشابك، وهو سبب غياب deadlock لا دليل أن ترتيب المنتجات سليم بذاته).
- الثوابت: 0 انتهاك (فاتورة بلا بنود، رأس≠بنود، قيد واحد متوازن، مخزون=حركات=أرصدة=الافتتاحي−المباع، لا `invoice_number`/`global_id` مكرر، **لا `order_number` مكرر** لا لكل مستخدم ولا عالمياً).
- `pg_amcheck --heapallindexed` exit 0 بلا مخرجات (216 جدولاً)، `checksum_failures=0`.
- **الاستنتاج:** تحت fsync=off وعمليتين: لا deadlock ولا 25P02 ولا 23505 ولا تكرار أرقام. عنق الزجاجة مثبت: قفل `document_sequences FOR UPDATE` يسلسل الفواتير (≈44% من الوقت انتظار). **لم يثبت:** «آلاف» الفواتير في تشغيل واحد (الحدّ 15 دقيقة ⇒ ~800)؛ لا تأثير أمان على الإنتاج (الخادم المكتبي الحقيقي يعمل باتصال واحد غالباً)؛ لم يُقَس تعدّد الأجهزة على مرحلة الشبكة.

### D2b — 4 عمال OS (A أمامي، B معكوس، C مُدوَّر، D خلط) فواتير 2–4 أسطر، fsync=off، 600s
الأمر: نفسه مع `-Workers A,B,C,D -MinLines 2 -MaxLines 4 -WorkSec 600`. السجل `D:\qa\logs\r3_d2b_pg_4w_fsyncoff.log`، `20261117_213747_R2pg`.
- 1069 فاتورة (254/286/272/257) في 604s ⇒ 1.77/ث؛ كلها موجودة (`reported_but_missing=0`، `in_db_not_reported=0`).
- أخطاء SQLSTATE في العمال: لا شيء (40P01/25P02/23505 = 0)؛ `deadlocks=0`.
- زمن الفاتورة p50/p95/max (ms): A 1926/4944/7759، B 1865/3782/5850، C 1892/4318/6886، D 1916/4590/8540. (فواتير أقصر لم تخفّض الزمن كثيراً: الكلفة ثابتة لكل فاتورة وليست خطية بالأسطر.)
- انتظار `document_sequences FOR UPDATE`: 1067 حلقة، p50/p95/max = 1224/3694/7877ms، مجموع 1724s من ≈2400s عمل (≈72%)؛ `INSERT INTO document_sequences … ON` 3 حلقات (≈682ms)؛ أقصى منتظرين متزامنين 3، متوسط 2.87؛ أقصى عمر معاملة منتظِرة 7.9s.
- الثوابت: 0 انتهاك؛ لا `order_number`/`invoice_number`/`global_id` مكرر؛ `pg_amcheck` exit 0 بلا مخرجات؛ `checksum_failures=0` (216 جدول).
- **الاستنتاج (D2):** عمليتان أو أربع على المنتجات نفسها بترتيبات مختلفة: لا 40P01 ولا 25P02 ولا 23505 ولا تكرار order_number في ≈1877 فاتورة (808+1069). الإنتاجية تتحسّن من 1 → 2 → 4 عمليات (0.82 → 1.34 → 1.77/ث) لكن بعوائد متناقصة، والانتظار على `document_sequences` يرتفع من 44% إلى 72% من وقت العمال وزمن p95 يتضاعف. **لم يثبت:** «آلاف» في تشغيل واحد (الحدّ 15 دقيقة)؛ غياب deadlock تفسيره قفل `document_sequences` الأول (يسلسل المعاملات) فلا يعني أن ترتيب أقفال المنتجات وحده آمن؛ لا قياس بشبكة.

### D3 — أُوقف قبل أن ينتج أي رقم (عائق بيئي، أنا سببه جزئياً)
- 21:49: أعدت تشغيل خادم الاختبار (`D:\qa\pg-test\data`، 55432) بـ`-c fsync=on -c full_page_writes=on` وتحقّقت بـ`show`: `fsync=on, full_page_writes=on, data_checksums=on, wal_sync_method=open_datasync, synchronous_commit=on`. `pg_ctl restart -w` علق بالـpipe فقتلتُ الـjob (`job_kill`) ⇒ **قُتلت شجرة الخادم معه** (postmaster 12484) — خطئي: كان يجب تشغيله منفصلاً (`Start-Process`).
- 21:55: فشل D3a وD3b فوراً (`test PG not listening on 55432`، السجلان `D:\qa\logs\r3_d3a_pg_2w_fsyncon.log` و`r3_d3b_pg_4w_fsyncon.log`، لا أرقام).
- 22:01: **جلسة أخرى** شغّلت عنقوداً مختلفاً على المنفذ نفسه 55432 (`postgres -D D:\qa\pg_s5_data -p 55432`، PID 20772، سجله `D:\qa\pg_s5.log`) فصار المنفذ مشغولاً ولا قاعدة `picpos_qa` فيه. **لم ألمسه** ولن أقتله ولا أتصل به بقواعد غير اختبارية.
- لذلك **لم يُنفَّذ**: D3 (مقارنة fsync=on)، D4 (انهيار 10 دورات)، D5 (تشغيل L2 على PG). **الإعداد الأصلي للخادم لم يُستعَد**: `D:\qa\pg-test\data` متوقف الآن (توقّف بقتل شجرته لا بإيقاف نظيف ⇒ سيمرّ بـcrash recovery عند أول تشغيل)، وآخر إعداد طبّقته عليه fsync=on.
- أدوات/اختبارات جاهزة وغير مجرَّبة (لم تُشغَّل بعد): `test/pg_e2e/l2_multiclient_multiprocess_pg_test.dart` + `tool/qa/run_pg_l2_r2.ps1` (D5: كاشيران+4 هواتف بعمليات منفصلة، إعادة إرسال 10% داخل العملية متزامنة/متأخرة وبين عمليتين)، و`tool/qa/run_pg_crash_loop_r2.ps1` (D4: دورات backend/postmaster متناوبة بـfsync=on). لم يُتحقَّق حتى من أنها تُترجَم/تعمل.
- المتابعة المقترحة: عندما يتحرّر المنفذ 55432 (أو يُتَّفق على منفذ آخر ليس 5432/5433)، شغّل: `pg_ctl -D D:\qa\pg-test\data -o "-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=on -c full_page_writes=on" -l D:\qa\pg-test\pg.log start` (بـStart-Process منفصلة) ثم D3a/D3b بنفس أوامر D2 مع `-PgOptions`، ثم D4 وD5، وفي النهاية fsync=off كما في README.


## (ي-تكملة) الجولة 4 — D3/D4/D5 (خادم 55432، data=D:\qa\pg-test\data)

### تعديلات الإعداد والأدوات (مسجَّلة)
- الخادم عند البداية كان يعمل (PID 18044) بـ`fsync=off` (سطر الأوامر كما في README). لا 5432/5433 ولا عنقود جديد.
- أُعيد تشغيله عبر `D:\qa\logs\pg_restart.ps1 -Fsync on|off`: `pg_ctl stop -m fast -W` ثم `pg_ctl start -W` كلٌّ بـ`Start-Process` منفصلة وحلقة فحص منفذ 55432 (بلا `-w`/`restart`). الإعداد: `-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=on -c full_page_writes=on` (والنهاية: fsync=off).
- `tool/qa/run_pg_bulk_r2.ps1`: إعادة تشغيل الخادم بعد القتل صارت `Start-Process pg_ctl start -W` + `Wait-Pg` بدل `pg_ctl -w`؛ والقتل صار `taskkill /F /PID` بدل `Stop-Process`.
- `tool/qa/run_pg_crash_loop_r2.ps1` (جديد): الترجمة سليمة؛ أُصلح تمرير `-Workers` (كان سيصل مصفوفة مفكَّكة موضعياً) و`ErrorActionPreference` حول استدعاء الابن.

### D3a — عاملان A,B، fsync=on + full_page_writes=on (مقارنة بـD2a)
الأمر: `powershell -NoProfile -File tool\qa\run_pg_bulk_r2.ps1 -ProjectRoot D:\PICPOS-ERP -Workers A,B -Invoices 5000 -MinLines 3 -MaxLines 8 -WorkSec 600 -MaxRunSec 780` (بلا غلاف flutter_serial). السجل `D:\qa\logs\r4_d3a_pg_2w_fsyncon.log`، المجلد `D:\qa\db_corruption\20261118_101442_R2pg`. الإعدادات المقروءة: fsync=on، full_page_writes=on، synchronous_commit=on، wal_sync_method=open_datasync، data_checksums=on.

| | D2a (fsync=off) | D3a (fsync=on) |
|---|---|---|
| فواتير/600s | 808 (1.34/ث) | 531 (0.88/ث) = −34% |
| p50/p95/max ms (A) | 1453/2064/3504 | 2005/4541/8825 |
| p50/p95/max ms (B) | 1447/1992/2972 | 1974/4434/8579 |
| انتظار `document_sequences FOR UPDATE` | p50/p95/max 640/950/1682، مجموع 532s | 896/2003/4324، مجموع 536s (530 حلقة) |

- 531 مُبلَغ = 531 في القاعدة (`reported_but_missing=0`، `in_db_not_reported=0`)، 0 انتهاك ثوابت (لا فاتورة بلا بنود، قيد واحد متوازن، مخزون=حركات=أرصدة، لا invoice/global/order_number مكرر)، `deadlocks=0`، لا أخطاء SQLSTATE، `pg_amcheck --heapallindexed` exit 0 بلا مخرجات (216 جدولاً)، `checksum_failures=0`.
- الاستنتاج: تكلفة `fsync=on` ≈ −34% إنتاجية وp50 +38% لعاملين؛ السلامة لم تتغير. القفل المسلسل ما زال العنق (مجموع الانتظار ثابت تقريباً ≈ 535s لكن موزّع على فواتير أقل).
- لم يثبت: أن D2a وD3a على القرص نفسه تحت حمل OS مماثل (تشغيل واحد لكل إعداد، لا تكرار/تباين)؛ لم يُشغَّل D3b (4 عمال) لأنه لم يُطلب.

### D4 — انهيار متتالٍ، fsync=on (10 دورات، نسخة `D:\qa\snap_r4`)
الأمر: `D:\qa\logs\r4_d4_chain.ps1` = لكل s في 1,3,5,7,9: `run_pg_crash_loop_r2.ps1 -ProjectRoot D:\qa\snap_r4 -Cycles 2 -StartCycle s -Summary D:\qa\logs\r4_d4_crash_summary.jsonl` (السجلات `r4_d4_batch_{1,3,5,7,9}.log`). 4 عمال A–D، `taskkill /F` بعد 40 ث: دورات فردية = backend واحد، زوجية = postmaster + أبناؤه. الإعدادات المقروءة في كل دورة: fsync=on، full_page_writes=on، synchronous_commit=on، wal_sync_method=open_datasync، data_checksums=on.
ملاحظة قراءة: الأعداد في الملخص **متداخلة تحت `counts`** (وليست حقولاً علوية) — لذلك بدت فارغة؛ وقرأتها من هناك.

| دورة | النمط | مُبلَغ ok | في القاعدة | reported_but_missing | in_db_not_reported | amcheck | checksum_failures | violations |
|---|---|---|---|---|---|---|---|---|
| 1 | backend | 38 | 38 | 0 | 0 | 0 | 0 | فارغ |
| 2 | postmaster | 38 | 38 | 0 | 0 | 0 | 0 | فارغ |
| 3 | backend | 39 | 39 | 0 | 0 | 0 | 0 | فارغ |
| 4 | postmaster | 36 | 36 | 0 | 0 | 0 | 0 | فارغ |
| 5 | backend | 37 | 37 | 0 | 0 | 0 | 0 | فارغ |
| 6 | postmaster | 18 | 18 | 0 | 0 | 0 | 0 | فارغ |
| 7 | backend | 18 | 18 | 0 | 0 | 0 | 0 | فارغ |
| 8 | postmaster | 9 | 9 | 0 | 0 | 0 | 0 | فارغ |
| 9 | backend | 45 | **46** | 0 | **1** | 0 | 0 | فارغ |
| 10 | postmaster | 45 | 45 | 0 | 0 | 0 | 0 | فارغ |

- كل الدورات: `script_exit=0`، `server_back_up=true`، crash recovery نجح (سجل الخادم: «not properly shut down; automatic recovery in progress» ثم «redo done» ثم «ready to accept connections»)، `pg_amcheck` exit 0 بلا مخرجات، `checksum_failures=0`، `pg_amcheck_output_lines=0`، كل ثوابت الفواتير/القيود/المخزون = 0 وبلا تكرار (invoice_number/global_id/order_number).
- **الاستثناء الوحيد (دورة 9):** `in_db_not_reported=1` (46 في القاعدة مقابل 45 مُبلَغة). التفسير الأرجح: فاتورة التُزمت (COMMIT) لحظة القتل قبل أن يكتب العامل ack؛ هذا لا يخرق المتانة (لا فاتورة مُبلَغة ضاعت) ولا الاتساق (الفاتورة كاملة بنودها وقيدها ومخزونها). **لم أُثبت** السبب بفحص مباشر لتلك الفاتورة؛ هو استنتاج من أن كل ثوابتها سليمة ومن أن كل عامل سجّل خطأً واحداً `failure` أثناء القتل.
- الاستنتاج: لم يُفقد أي إقرار (reported_but_missing=0 في 10/10) مع fsync=on رغم 5 قتل backend و5 قتل postmaster. **لم يثبت:** أن الانهيار على مستوى OS/كهرباء (فقد كاش القرص) مغطّى — `taskkill` يقتل العملية لا الجهاز، فالـkernel يحتفظ بالكتابات حتى لو fsync=off (انظر D4-off أدناه)؛ 10 دورات فقط بحمل ≈9–45 فاتورة قبل القتل (يتفاوت بشدة بين الدورات).
- تنبيه: عامل أمني آخر يستعمل `picpos_qa_s6` على الخادم نفسه؛ قد يتأثر بانقطاع لحظي أثناء قتل postmaster/backend (قتل postmaster يُسقط كل الاتصالات). لم ألمس تلك القاعدة.


### D4-off — انهيار متتالٍ، fsync=off (10 دورات، نفس السكربت والنسخة `D:\qa\snap_r4`)
الأمر: `D:\qa\logs\r4_d4off_chain.ps1` (نفس سلسلة on لكن `-PgOptions '-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=off -c full_page_writes=on'`)؛ الخادم أُعيد إلى fsync=off عبر `pg_restart.ps1 -Fsync off` وتحقّقت `show fsync` = off قبل البدء. الملخص `D:\qa\logs\r4_d4off_crash_summary.jsonl`، سجلات `r4_d4off_batch_*.log`. القتل `taskkill /F` بعد 40 ث، backend للفردية وpostmaster للزوجية.

| دورة | النمط | مُبلَغ ok | في القاعدة | reported_but_missing | in_db_not_reported | amcheck | checksum_failures | violations |
|---|---|---|---|---|---|---|---|---|
| 1 | backend | 40 | 40 | 0 | 0 | 0 | 0 | فارغ |
| 2 | postmaster | 44 | 44 | 0 | 0 | 0 | 0 | فارغ |
| 3 | backend | 45 | 45 | 0 | 0 | 0 | 0 | فارغ |
| 4 | postmaster | 50 | 50 | 0 | 0 | 0 | 0 | فارغ |
| 5 | backend | 50 | 50 | 0 | 0 | 0 | 0 | فارغ |
| 6 | postmaster | 47 | 47 | 0 | 0 | 0 | 0 | فارغ |
| 7 | backend | 50 | 50 | 0 | 0 | 0 | 0 | فارغ |
| 8 | postmaster | 46 | 46 | 0 | 0 | 0 | 0 | فارغ |
| 9 | backend | 42 | 42 | 0 | 0 | 0 | 0 | فارغ |
| 10 | postmaster | 41 | 41 | 0 | 0 | 0 | 0 | فارغ |

- كل الدورات: exit=0، `server_back_up=true`، violations فارغة، amcheck=0، checksum_failures=0.
- **الفرق الموثَّق:** لا فرق في السلامة بين fsync=on وfsync=off في هذا الاختبار (0 مفقود في 20/20 دورة؛ الاستثناء الوحيد `in_db_not_reported=1` كان في دورة on-9 فقط). إنتاجية ما قبل القتل أعلى مع off عموماً (≈41–50 فاتورة في 40 ث مقابل 9–45 مع on) لكنه تباين خام لا قياس مضبوط.
- **لم يثبت — وهو الأهم:** هذا الاختبار **لا يميّز** fsync=on من off أصلاً، لأن `taskkill` يقتل العمليات لا نظام التشغيل؛ الصفحات والـWAL المكتوبة تبقى في كاش نظام الملفات وتُقرأ بعد الإعادة. فقدان البيانات المتوقع مع fsync=off عند انقطاع الكهرباء/انهيار OS **لم يُختبَر ولا يمكن اختباره بهذه الطريقة**؛ غياب الفقد هنا ليس دليلاً على أمان fsync=off. (مصدر الأرقام: ملخص jsonl؛ `invoices_acked_before_crash` يُلتقط لحظة القتل فقد يقلّ عن `reported_ok` النهائي بفاتورة.)


### D5 — L2 على PG: كاشيران + 4 هواتف + إعادة إرسال 10% (fsync=off)
- الأمر: `powershell -NoProfile -File tool\qa\run_pg_l2_r2.ps1 -N 100 -Resend 0.10` (بلا غلاف flutter_serial)، السجل `D:\qa\logs\r4_d5_l2b.log`، المجلد `D:\qa\db_corruption\20261118_135128_L2pg` (القاعدة `picpos_qa_l2_20261118_135128` حُذفت تلقائياً). الإعدادات: fsync=off، full_page_writes=on، synchronous_commit=on، data_checksums=on.
- **محاولة أولى فاشلة (بيئية):** `r4_d5_l2.log` — `flutter test` للـseed مات 5 مرات بـ`PathExistsException` (نسخ `sqlite3.dll` إلى `build\native_assets\windows`) رغم إعادة المحاولة؛ أثر ذلك 5 ملفات `flutter_176..180.log` في جذر المشروع (من صنعي) فحذفتها. إعادة التشغيل بعد دقائق نجحت بلا تعديل؛ السبب الجذري غير مثبت (الأرجح سباق مع `flutter test` لعامل آخر).
- إصلاح وحيد في الاختبار: حذف `import 'dart:async'` الزائد (تحذير analyze الوحيد، 0 أخطاء). السكربت لم يحتج تعديلاً. `verify_exit` يظهر فارغاً في JSON (حقل `ExitCode` من Start-Process) لكن `verify.json` اكتمل.
- النتائج (642 ث للعمل): كاشيران 100/100 نجاح لكلٍّ (p50 ≈ 7.4 ث، p95 ≈ 12.9 ث)؛ 4 هواتف 100/100 لكلٍّ (p50 ≈ 4.8 ث، p95 ≈ 9–10 ث). 0 deadlock، `xact_rollback=61` (بلا خطأ مبلَّغ).
- `invoices_in_db=585` = 200 كاشير + 385 هاتف (= 400 − 15 معرّف مشترك بين العمليات). `reported_but_missing=0`؛ `own_gids_not_exactly_once=0`؛ `xproc_gids_not_exactly_once=0`؛ `phone_rows_in_db = phone_distinct_gid_in_db = 385`؛ كل ثوابت الفواتير/القيود/المخزون = 0؛ لا invoice_number/global_id/order_number مكرر؛ `violations` فارغة؛ `pg_amcheck` exit 0 بلا مخرجات؛ `checksum_failures=0`.
- إعادة الإرسال: داخل العملية متزامنة 27 (كلها `200 duplicate:true`) ومتأخرة 22 (كلها `200 duplicate:true`)؛ بين عمليتين 15 موضعاً بمعرّف واحد: الزوج 0/1 → 11 (فاز p0 في 5 وp1 في 6، والخاسر يرى `duplicate:true`)، الزوج 2/3 → 4 (فاز p3 في 4). لا استجابة غير 200 ولا نجاح جديد مكرر.
- الاستنتاج: ثبت أن إعادة الإرسال بالـglobalId (متزامنة، متأخرة، وبين عمليتين على اتصالين) تنتج فاتورة واحدة ورد `duplicate:true` دون أخطاء وبلا أي انتهاك على PG.
- **لم يثبت:** أن مسار **23505** (`_duplicateAfterRace`) هو الذي عالج السباقات فعلاً؛ الردود لا تميّز بين كشف التكرار المسبق (SELECT) والالتقاط بعد استثناء unique — لم أجد أثراً لـ23505 في سجلات الهواتف. لا إثبات لحمل أطول من N=100 لكل عامل، ولا شبكة حقيقية (نفس الجهاز)، وتشغيل واحد بلا تكرار.

### ختام الجولة 4 (ج) — حالة الخادم
- الخادم الآن `fsync=off`، `full_page_writes=on` (تحقّقت بـ`show` بعد انتهاء D5). أعدتُه إلى off قبل D4-off وبقي كذلك؛ لذا **لم أُعد تشغيله ثانية** (إعادة تشغيل إضافية كانت ستقطع اتصال العامل الآخر بلا فائدة).
- `picpos_qa_s6` موجودة ولم ألمسها. تحذير: عامل أمني آخر يستعملها؛ دورات القتل (خصوصاً postmaster ≈ 20 قتلاً في D4 on/off، كل منها يُسقط كل اتصالات الخادم) كانت قد تسبب انقطاعاً لحظياً/recovery لأي اتصال له.
- بقايا: قواعد `picpos_qa_bulk_*` الناتجة عن دورات D4 لم أحذفها (منها `picpos_qa_bulk_20261118_121454`)؛ لم أتحقّق أيّها يخصّني فتركتها.
