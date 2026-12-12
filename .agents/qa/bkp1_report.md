# bkp1 — فشل «النسخ الاحتياطي عند الإغلاق» على قاعدة SQLCipher (SQLITE_NOTADB 26)

الشجرة: `D:\PICPOS-lanes\bkp1` (فرع `lane/bkp1`، الأساس `8011c3dc`). لا commit ولا push.

## السبب الجذري
مفتاح التشفير الذي يستعمله النسخ يُخزَّن في متغيّر عام `_backupKey`
(`lib/data/database/backup_manager.dart:22`). لا يُضبط إلا **أثرًا جانبيًّا** لفتح الاتصال:
`connection_io.dart:44` (`setBackupKey(key)` داخل `openConnection()`).

حين لا يُفتح هذا الاتصال في العملية والملف المحلي مشفَّر، يبقى المفتاح `null`:
- `snapshotViaReaderConnection` (`backup_manager.dart:35`) ← `_open(src, key: null)` في `backup_verify.dart:31-44`
  يفتح الملف المشفَّر بلا `PRAGMA key` فتفشل `select user_version` برمز 26، ويرجع المسار إلى `File.copy`.
- الفاحص الافتراضي (`backup_manager.dart:165`) يستدعي `verifyBackupFile(path, key: null)`، فيتخطّى
  فحص «رأس نص صريح» (`backup_verify.dart:79`) ويفتح النسخة المشفَّرة بلا مفتاح ← 26 ←
  `تعذّر الفحص: SqliteException(26)…` (`backup_verify.dart:102`) ← `CloseBackupFailed` ← نافذة «تعذّر النسخ الاحتياطي».

سجل جهاز التطوير `C:\Users\Dell\Documents\picpos_login_log_server.txt` (13 حادثة من 2026-12-09 إلى 2026-12-12)
يطابق ذلك: دائمًا `copy rejected by verification … code 26` (المحاولتان) ولا يظهر أبدًا
`snapshot rejected by verification` — أي أن اللقطة نفسها فشلت (مفتاح غائب) لا أن نسخةً مفتوحةً بالمفتاح فسدت.
في `Documents\backups` لا توجد أي نسخة `picpos_unified.db_backup_*` (فقط نسخ العلامة الأخرى القديمة).
الجهاز في وضع الخادم على PostgreSQL (أسطر `PG-PARITY-*` في السجل)؛ في `main.dart:223-233` يُنشأ
`AppDatabase` على PostgreSQL ولا يُستدعى `openConnection()`، بينما ملف `picpos_unified.db` المشفَّر المحلي
(نوع المفتاح rawV2 بحسب keyinfo؛ لم أقرأ أي مفتاح) موجود ويستهدفه النسخ.

**متى بدأ:** `7e1fcbcf` (2026-11-18، «DB backup hardening») أدخل `_backupKey` المعتمد على أثر جانبي وفحصَ
النسخة قبل اعتمادها؛ قبله لم يكن هناك فحص يفتح النسخة، فلم تظهر المشكلة.

## ما لم أستطع إثباته
- لم أُعِد إنتاج الفشل في وضع SQLite العادي: كل الاختبارات عبر `openConnection()` الحقيقي (مفتاح rawV2 جديد
  ومفتاح قديم مشتقّ) **تنجح** على المحرّك الحقيقي، وتشمل مسار «زر الإغلاق»
  (`SettingsRepositoryImpl.createBackup`). السبب المثبَّت إذن هو حالة «مفتاح غير مضبوط في العملية»؛
  وأن حالة المالك هي وضع PostgreSQL مرجَّحة بالسجل لكنها غير مؤكَّدة (لا وصول لبيئته).
- في وضع PostgreSQL النسخة التي تُؤخذ الآن هي نسخة الملف المحلي المشفَّر، وليست نسخة بيانات PostgreSQL
  (التي لها سكربت `pg_dump` منفصل). قرار المنتج: هل يُعرض خيار الإغلاق بنسخة ملف محلي في هذا الوضع؟ لم أغيّره.

## ما غُيِّر
- `lib/data/database/backup_key.dart` (جديد): `findKeyForEncryptedFile` (قراءة فقط عبر
  `DbKeyManager.findOpeningKey`، لا كتابة ولا توليد ولا ترحيل) و`fileHeaderIsPlain`.
- `lib/data/database/backup_manager.dart` (+15 سطرًا، قبل حجز المجلد): إن لم يُضبط المفتاح والملف مشفَّر
  والمسار يستعمله (فاحص افتراضي أو لقطة) نبحث عن المفتاح؛ إن لم يوجد يفشل النسخ **بسبب صريح**
  («قاعدة البيانات مشفَّرة ولم يُعثر على مفتاحها…») مع سجل تشخيصي، لا بـ«تعذّر الفحص».
- لم يُضعَف الفحص: يبقى `integrity_check` + `cipher_integrity_check` + رفض النص الصريح كما هي.
- لم يُلمس: `database.dart`، المخطط، `*.g.dart`، `pubspec.yaml`، `packages/**`، `user_branch_permissions/**`.

## الاختبارات
`test/integration/backup_close_encrypted_real_test.dart` (يتخطّى نفسه بلا SQLCipher؛ التشغيل
عبر `tool/run_sqlcipher_tests.ps1` من شجرتي مع نسخ `sqlite3.dll` للقراءة فقط). المفتاح يُولَّد داخل الاختبار
بمسار الإنتاج ولا يُطبع:
1. مسار الإغلاق الكامل عبر `SettingsRepositoryImpl.createBackup` على `AppDatabase` مشفَّرة ← نسخة ← استعادة ← مطابقة الصفوف و`user_version` و`integrity_check` (يمرّ قبل الإصلاح وبعده).
2. مفتاح قديم مشتقّ عبر `openConnection()` ← نسخة ناجحة غير نصّية (يمرّ قبل/بعد).
3. **بلا مفتاح مضبوط** (فشل أولًا): دورة كاملة قاعدة مشفَّرة فيها صفوف ← نسخة (لقطة+فحص) ← استعادة ← مطابقة الصفوف.
4. **ملف مشفَّر لا مفتاح يفتحه** (فشل أولًا): يفشل بالسبب الصريح.

قبل/بعد (الطفرة بإزالة كتلة الإصلاح): الاختباران 3 و4 يفشلان قبل الإصلاح بنص المالك نفسه:
`تعذّر الفحص: SqliteException(26): while selecting from statement, file is not a database…`، وينجحان بعده.
SHA-256 لـ`backup_manager.dart`: مع الإصلاح `92DBF2A2…1AA7B` ← مطفَّر `A8CC2006…37F6F01` ← بعد الاسترجاع
`92DBF2A2…1AA7B` (مطابق). ثم أضفت شرط `usesKey` (لا حاجة للمفتاح حين يُحقَن فاحصٌ ولا لقطة) بعد أن كسرت
الكتلةُ الأولى 7 اختبارات `backup_retention_policy_test` (ملفات صورية) فعدّلتها؛ التجزئة النهائية
`BA90CD16…12A8D3`، وأُعيد تشغيل كل شيء بعدها.

نتائج التشغيل بعد التعديل الأخير:
- 26 ملف اختبار متعلق بالنسخ/الاستعادة/المفاتيح/التشفير (`flutter test` عادي): 231 نجاح، 35 متخطّى (اختبارات المحرّك الحقيقي)، 0 فشل.
- الاختبارات الحقيقية على SQLCipher (`run_sqlcipher_tests.ps1`: `*_real_test` + `db_key_rekey_engine_test` + `bulk_backup_concurrent_test`): 15 نجاح، 0 فشل.
- `test/structural` كاملاً (164 ملفًا، 3 دفعات): 365 + 394 + 408 نجاح، 0 فشل.
- `dart analyze lib test`: 0 أخطاء (تحذيرات/معلومات قائمة سابقًا في ملفات أخرى).
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 WARN=0 (ملف واحد معدَّل +15 سطرًا، وجديدان).

## لم يتحقق
- الاستعادة على بيانات المالك الحية، والفحص البصري لنافذة الإغلاق.
- تأكيد أن بيئة المالك في وضع PostgreSQL (استنتاج من سجل جهاز التطوير فقط).
- التشغيل على exe مبنيّ (AOT)؛ اختباراتي JIT مع DLL SQLCipher.
- سقف `file_size_ratchet` لم يتأثّر (الإضافة في ملف جديد صغير +15 سطرًا فقط)؛ ضمن دفعات `test/structural` الناجحة.
