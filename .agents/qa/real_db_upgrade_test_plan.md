# خطة اختبار ترقية قاعدة المالك الحقيقية (200 ثم 201) على نُسخ معزولة

> **النطاق:** خطة فقط. لم يُعدَّل كود، ولم يُشغَّل flutter ولا PostgreSQL، ولم يُفتح محتوى أي ملف قاعدة من `Documents`.
> **الوسوم:** **[كود]** تعني أنني قرأته في الملف والسطر المذكورين. **[استنتاج]** تعني رأياً بنيته على الكود أو على أسماء الملفات وتواريخها، ويحتاج إثباتاً بخطوة من الخطة.
> **ما قمت به على جهاز المالك:** استعرضت **البيانات الوصفية فقط** (الاسم والحجم وتاريخ التعديل) عبر `Get-ChildItem` في `C:\Users\Dell\Documents` ومجلداته الفرعية الثلاثة. لم أقرأ أي بايت من محتوى الملفات، ولم أحسب أي بصمة، ولم أنسخ شيئاً.

---

## 0. الخلاصة في سطور

1. **المرشّح الأول هو `picpos-db-backup-2026-08-23-0243\picpos_unified.db` مع ملف `-wal` المرافق.** هو أحدث مجموعة بيانات (23/8/2026 02:43)، واسمه هو الاسم الذي يبحث عنه PicPos مباشرة. والثاني هو `uralcash_unified.db` (21/8/2026) مع `-wal`. نسخ `backups\uralcash_unified.db_backup_*` أقدم، وتنقصها بيانات الـWAL على الأرجح. وملف الحجر الصحي بحجم صفر ولا قيمة له.
2. **ملف `-wal` إلزامي في النسخ.** حجمه (‏2.0–2.2MB) أكبر من الملف الرئيسي نفسه. نسخ `.db` وحده يُسقط معاملات ملتزمة دون أي رسالة **[استنتاج من الأحجام والتواريخ]**.
3. **القاعدتان على الأرجح نص صريح غير مشفّر**، لأنهما سابقتان لإصلاح SQLCipher في 30/8/2026. والإصدار الحالي من PicPos **يرفض فتح القاعدة النصية** ويعرض شاشة حجب، فلا ينشئ قاعدة بديلة ولا يحذف شيئاً **[كود]**. لذلك لا يمكن اختبار الترقية على هاتين النسختين قبل خطوة تحويل معملية إلى قاعدة مشفّرة على النسخة. هذه الخطوة غير موجودة في المنتج اليوم، وتحتاج موافقة المالك (القسم 3-د).
4. **العزل عبر `PICPOS_DATA_DIR` يحوّل كل شيء**: القاعدة والنسخ والسجلات وSharedPreferences و**التخزين الآمن**. والنتيجة أن مفاتيح التشفير المحفوظة في تخزين ويندوز الآمن الحقيقي **غير مرئية** في المعمل. هذا جيد للعزل، لكنه يعني أن قاعدة مشفّرة بمفتاح v2 أو بالمفتاح الاحتياطي القديم لن تُفتح في المعمل إلا بمفتاح نضعه في ملف المعمل **[كود]**.
5. **لا توجد مرحلة «ترقية من UralCash» في الكود.** العلامة التجارية تغيّر **اسم الملف** فقط (`uralcash_` إلى `picpos_`)، والمخطط والمحرّك واحد. إذا وجد PicPos ملف `uralcash_unified.db` وحده في مجلد البيانات فإنه يتجاهله وينشئ `picpos_unified.db` **فارغاً جديداً** بجواره **[كود]**.
6. **التشغيل دون `PICPOS_DATA_DIR` خطر حقيقي.** لا يوجد اليوم `picpos_unified.db` في جذر `Documents`، فيسلك التطبيق مسار «تنصيبة جديدة» داخل `Documents` الحي ويكتب مفتاحاً جديداً في التخزين الآمن الحقيقي. وإن كانت تفضيلات المالك الحقيقية على وضع PostgreSQL، فقد يتصل بخادم PG الحقيقي **[كود + استنتاج]**.

---

## أ) الملفات المرشّحة وسلامتها وكيف يفتحها التطبيق

### أ-1. جرد الملفات (بيانات وصفية فقط، 2026-11-19)

| # | المسار تحت `C:\Users\Dell\Documents` | الحجم | آخر تعديل | ملاحظة |
|---|---|---|---|---|
| A | `picpos-db-backup-2026-08-23-0243\picpos_unified.db` | 1,900,544 | 23/8/2026 02:43 | ومعه `-wal` بحجم **2,220,712** و`-shm` بحجم 32,768 بالتوقيت نفسه |
| B | `uralcash_unified.db` (في الجذر) | 1,724,416 | 21/8/2026 00:22 | ومعه `-wal` بحجم **2,092,992** (00:28، **أحدث** من `.db`) و`-shm` |
| C | `backups\uralcash_unified.db_backup_2026-08-12…` و`08-13T12…` | 1,675,264 | 12/8 | **الملفان بالحجم والتوقيت نفسيهما**، فالأرجح أنهما متطابقان |
| D | `backups\uralcash_unified.db_backup_2026-08-13T17…` و`08-18T18…` | 1,712,128 | 13/8 | وهذان أيضاً متطابقان حجماً وتوقيتاً **[استنتاج]** |
| E | `picpos-failed-start-quarantine-2026-10-17\picpos_unified.db` | **0** | 17/10 | ومعه `picpos_unified.db.keyinfo.json` بحجم 415 بايت و`.key-migration.lock` بحجم 0 |

ملاحظات إضافية من الجرد:
- **لا يوجد `picpos_unified.db` في جذر `Documents`.** يوجد فيه `picpos_login_log_server.txt` و`picpos_startup_log.txt` بتاريخ 19/11/2026، أي أن PicPos شُغّل على هذا الجهاز مؤخراً ومجلد بياناته `Documents`. واسم السجل (`_server`) يوحي بوضع الخادم **[استنتاج]**.
- **لا يوجد `*.keyinfo.json` بجوار A ولا B.** الملف `keyinfo.json` يُكتب منذ نظام المفتاح الجديد E-01 ([db_keyinfo_file.dart:155](<lib/services/db_keyinfo_file.dart#L155>))، فغيابه يعني أن القاعدتين أقدم من E-01 **[استنتاج]**.
- في `Documents` قواعد لمنتجات أخرى (`avalon_unified.db` و`equipment_rental_erp.db` و`legal_erp.db` وملفات `clinic_db_backup_*`) لا علاقة لها بهذه الخطة، **ولا تُلمس**.

### أ-2. أيّها الأحدث والأنسب

1. **A هو الأنسب لاختبار PicPos.** أسباب ذلك:
   - هو الأحدث (23/8 مقابل 21/8 لـ B).
   - بياناته أكبر (‏1.9MB + ‏2.2MB WAL)، وهذا يتسق مع كونه استمراراً لبيانات B **[استنتاج]**.
   - اسمه مطابق لما يبحث عنه PicPos، فلا يحتاج إعادة تسمية.
   - المجلد نفسه نسخة أُخذت عمداً تطبيقاً لتوصية [go-blockers-roadmap.md:49-52](<docs/handoff/2026-08-30-go-blockers-roadmap.md#L49-L52>): «خذ نسخة قبل أول تشغيل» **[استنتاج من الاسم والتاريخ]**.
2. **B سيناريو ثانٍ** لاختبار «قاعدة بعلامة UralCash». يحتاج إعادة تسمية الملف **وملف الـWAL معاً** إلى `picpos_unified.db` و`picpos_unified.db-wal` (انظر د-2).
3. **C وD غير مناسبة كمرجع.** كانت النسخ الاحتياطية القديمة تُؤخذ بـ`File.copy` للملف الخام دون لقطة ([pre_migration_backup.dart:14-19](<lib/data/database/pre_migration_backup.dart#L14-L19>) تصف هذا العيب). وتطابق الحجم والتوقيت بين نسختين تفصلهما أيام يرجّح أن التغييرات بقيت في `-wal` ولم تدخل النسخ **[استنتاج]**.
4. **E مستبعد.** القاعدة فيه بحجم صفر، ومعها `keyinfo.json` من محاولة تنصيب فاشلة. **لا يُنسخ `keyinfo.json` هذا إلى أي مجلد اختبار**، لأن وجوده بجوار قاعدة أخرى قد يقود مسار المفتاح إلى تصنيف مضلل مثل `keyMissing` ([db_key_manager.dart:308-313](<lib/services/db_key_manager.dart#L308-L313>)).
5. **إصدار المخطط المتوقّع:** نحو **v158** لـB ونحو **v161** لـA. هذه قيمة `schemaVersion` في `git log` عند تاريخي الملفين (cc3d6ffee وَ 835a93b45) **[استنتاج]**. القيمة الحقيقية تُقرأ من `PRAGMA user_version` على النسخة في الخطوة ب-4. المخطط الحالي **200** ([database.dart:676](<lib/data/database/database.dart#L676>) و[schema_version_limit.dart:7](<lib/data/database/schema_version_limit.dart#L7>)).

### أ-3. مشفّرة أم نص صريح؟

- **[كود/وثائق]** [build_picpos.bat:107-146](<build_picpos.bat#L107-L146>) يذكر قياساً في 2026-08-30: الـDLL المشحون كان sqlite3 عادياً، والقاعدة الحية تبدأ بـ`SQLite format 3`. ويقول [go-blockers-roadmap.md:49-52](<docs/handoff/2026-08-30-go-blockers-roadmap.md#L49-L52>) نصاً: «أي قاعدة قائمة اليوم نص صريح (بما فيها `Documents/picpos_unified.db` على جهاز التطوير)».
- **[استنتاج]** A (23/8) وB (21/8) أقدم من الإصلاح، فالأرجح أنهما **نص صريح**.
- **طريقة الإثبات** (على النسخة الرئيسية في المعمل، لا على الأصل): قراءة أول 16 بايت من `.db`. إذا كانت `SQLite format 3\0` فالقاعدة نص صريح، وأي شيء آخر يعني أنها مشفّرة. هذه الطريقة نفسها التي يستعملها التطبيق ([db_key_manager.dart:251-264](<lib/services/db_key_manager.dart#L251-L264>) و[backup_verify.dart:56-63](<lib/data/database/backup_verify.dart#L56-L63>)).
- **فحص السلامة:** على **نسخة قابلة للإتلاف** (لا على النسخة الرئيسية)، تُشغَّل الأوامر `PRAGMA integrity_check` و`PRAGMA foreign_key_check`، وتُضاف `PRAGMA cipher_integrity_check` إن كانت القاعدة مشفّرة. هي الفحوص نفسها في [backup_verify.dart:75-104](<lib/data/database/backup_verify.dart#L75-L104>). فتح قاعدة في وضع WAL يدمج الـWAL في الملف عند الإغلاق، ولهذا لا يُفتح إلا على نسخة.

### أ-4. كيف يحدد التطبيق مكان القاعدة ويفتحها **[كود]**

| الخطوة | الموضع | السلوك |
|---|---|---|
| مجلد البيانات | [data_dir.dart:20-50](<lib/core/config/data_dir.dart#L20-L50>) | إذا كان `PICPOS_DATA_DIR` موجوداً **ومطلقاً** يصبح هو المجلد، والمسار غير المطلق يرمي `StateError`. وإلا فالمجلد `getApplicationDocumentsDirectory()`، أي `C:\Users\Dell\Documents` |
| تحويل الإضافات | [data_dir_plugins.dart:16-22](<lib/core/config/data_dir_plugins.dart#L16-L22>)، ويُستدعى أول سطر في [main.dart:87](<lib/main.dart#L87>) | مع المتغير يصبح SharedPreferences ملف `<dir>\support\shared_preferences.json`، والتخزين الآمن ملف `<dir>\support\secure_storage.json` **بنص صريح** (للمعمل فقط) |
| اسم الملف | [db_paths.dart:18-29](<lib/data/database/db_paths.dart#L18-L29>)، [brand.dart:85](<lib/core/config/brand.dart#L85>) | الصيغة `'${Brand.dbPrefix}_${flavor.code}.db'`. بناء PicPos يستعمل `APP_FLAVOR=unified` ([build_picpos.bat:83](<build_picpos.bat#L83>))، فالاسم **`picpos_unified.db`** حصراً |
| حارس النسخة الواحدة | [db_instance_guard.dart:12](<lib/core/config/db_instance_guard.dart#L12>)، [main.dart:290-295](<lib/main.dart#L290-L295>) | قفل على `<db>.instance.lock` **لكل مسار**. لا يمنع تشغيل نسخة المعمل والنسخة الحية معاً لأن مساريهما مختلفان |
| خطر المسار | [db_path_risk.dart:11-28](<lib/core/config/db_path_risk.dart#L11-L28>) | تحذير فقط للمسارات الشبكية وOneDrive. المسار `D:\qa\…` لا يثير تحذيراً |
| بوابة المفتاح | [main.dart:299-308](<lib/main.dart#L299-L308>) → [db_key_startup.dart:17-35](<lib/data/database/db_key_startup.dart#L17-L35>) | الترتيب: استعادة معلّقة، ثم ترحيل مفتاح مؤجّل (بطلب صريح فقط، [db_key_boot.dart:183](<lib/services/db_key_boot.dart#L183>))، ثم `resolveForOpen` |
| ترتيب مرشّحي المفتاح | [db_key_manager.dart:212-243](<lib/services/db_key_manager.dart#L212-L243>) | الفتحة الأساسية `db_key_v2__picpos_unified.db`، ثم الظل `db_key_v2_shadow__…` ([db_key_names.dart:31-35](<lib/services/db_key_names.dart#L31-L35>))، ثم **المشتق القديم من معرّف الجهاز** ([legacy_device_seed.dart:26-56](<lib/services/legacy_device_seed.dart#L26-L56>)، أي `sha256(deviceId:pepper)`)، ثم المفتاح الاحتياطي القديم من التخزين الآمن ([db_key_manager.dart:184-210](<lib/services/db_key_manager.dart#L184-L210>)) |
| لا مرشّح يفتح | [db_key_manager.dart:294-316](<lib/services/db_key_manager.dart#L294-L316>) | يحدد سبب الرفض: `plaintextDatabase` أو `storeFailure` أو `keyMissing` أو `noCandidateOpens` أو `wrongKey`. **لا توليد ولا حذف ولا إعادة إنشاء** |
| الملف غير موجود | [db_key_manager.dart:318-358](<lib/services/db_key_manager.dart#L318-L358>) | **تنصيبة جديدة**: يولّد مفتاحاً عشوائياً ويكتبه في الفتحتين ويكتب `keyinfo.json` |
| الفتح الفعلي | [connection_io.dart:27-113](<lib/data/database/connection_io.dart#L27-L113>) | يطبّق `PRAGMA key`، و**يرفض** الفتح إن كان `cipher_version` فارغاً، أي إن لم يكن المحرّك SQLCipher (`:80-93`). ثم يضبط `foreign_keys=ON` و`journal_mode=WAL` |
| فحص المرشّح | [sqlcipher_engine.dart:58-110](<lib/services/sqlcipher_engine.dart#L58-L110>) | يقرأ `user_version` من الملف ويعيده كما هو، فلا يكتب فوقه، ولا يغيّر المرشّح الأصلَ |
| التصدير المحمول | [db_key_portable_export.dart:28-65](<lib/services/db_key_portable_export.dart#L28-L65>) | دالة دون واجهة مستخدم: تصدّر قاعدة **مفتوحة أصلاً** إلى ملف بكلمة مرور (12 حرفاً على الأقل) وتتحقق منه. **لا تفيد في فتح نسخة قديمة**، فهي تفترض أن المفتاح معروف |

### أ-5. ما يلزم لفتح نسخة قديمة على جهاز المالك دون المساس بملفاته الحية

| حالة النسخة (تُحسم بـ أ-3) | هل تُفتح في المعمل مع `PICPOS_DATA_DIR`؟ | السبب **[كود]** | ما يلزم |
|---|---|---|---|
| **نص صريح** (المتوقّع لـA وB) | **لا**. تظهر شاشة الحجب «ملف القاعدة بصيغة غير مشفّرة غير مدعومة في هذا المسار» | [db_key_manager.dart:304-305](<lib/services/db_key_manager.dart#L304-L305>)، [db_key_blocked_screen.dart:58-59](<lib/presentation/db_key/db_key_blocked_screen.dart#L58-L59>). وتصف الوثيقة [db-key-design.md:115](<docs/security/db-key-design.md#L115>) هذه الحالة بأنها «خارج نطاق هذا الترحيل؛ يمكن لاحقًا ترحيلها بنفس `exportTo` من مفتاح فارغ» | **تحويل معملي على النسخة** (القسم ب-5) بموافقة المالك |
| مشفّرة بالمشتق القديم من معرّف الجهاز | **نعم على الجهاز نفسه**، لأن المشتق لا يعتمد على التخزين الآمن | [legacy_device_seed.dart:47-50](<lib/services/legacy_device_seed.dart#L47-L50>) يستعمل `windowsInfo.deviceId` | لا شيء. ولن يحدث ترحيل للمفتاح تلقائياً ([db_key_boot.dart:183](<lib/services/db_key_boot.dart#L183>)) |
| مشفّرة بالمفتاح الاحتياطي القديم (عشوائي في التخزين الآمن) | **لا**. التخزين الآمن في المعمل ملف فارغ، فالنتيجة `noCandidateOpens` | [data_dir_plugins.dart:21](<lib/core/config/data_dir_plugins.dart#L21>) | يجب الحصول على المفتاح من تخزين ويندوز الحقيقي. **لا توجد أداة لذلك ولا أوصي بها**، والأفضل اعتماد ملف آخر |
| مشفّرة بمفتاح v2 (بعد E-01) | **لا** دون المفتاح. يمكن عرض الاسترداد برمز الاسترداد إن نُسخ `keyinfo.json` الخاص بها | [db_key_manager.dart:373-402](<lib/services/db_key_manager.dart#L373-L402>) | رمز الاسترداد من المالك. ينطبق فقط على ملف غير A وB |

> **[استنتاج]** لا يُطلب من المالك أي «كلمة مرور قاعدة». الإصدارات السابقة لـ E-01 لم تكن تطلب كلمة من المستخدم، فالمفتاح كان مشتقاً آلياً أو احتياطياً مولَّداً.

---

## ب) خطوات النسخ والتشغيل المعزول

> **القاعدة الذهبية:** اتجاه النسخ واحد فقط، من `Documents` إلى `D:\qa\owner_db_copy\`. لا أمر يكتب أو ينقل أو يعيد تسمية أي شيء تحت `C:\Users\Dell\Documents`. لا `Move-Item` ولا `Rename-Item` ولا `robocopy /MIR` على الأصل.

### ب-1. التحضير (قبل أي نسخ)

1. **أغلق كل نسخ PicPos وUralCash** ثم تحقق: `Get-Process PicPos,UralCash -ErrorAction SilentlyContinue` يجب ألا يُرجع شيئاً. إذا كان تطبيق حي مفتوحاً على B فقد يتغيّر الـ`-wal` أثناء النسخ.
2. **لقطة وصفية لـ`Documents`** (الأسماء والأحجام والتواريخ فقط، بشكل متكرر)، تُحفظ في `D:\qa\owner_db_copy\hashes\documents_before.csv`. تُقارن بلقطة مماثلة بعد كل مرحلة في ب-7.
3. **لقطة وصفية** لمجلدي `%APPDATA%\PicPos*` و`%LOCALAPPDATA%\PicPos*` إن وُجدا، ففيهما SharedPreferences والتخزين الآمن الحقيقيان. المسار الدقيق لم أتحقق منه **[استنتاج]**، فتؤخذ اللقطة لما يوجد.
4. **أعد البناء من الإجراء الرسمي.** الملف `FlavorBuilds\PicPos\PicPos.exe` مؤرخ 18/11 18:13، بينما آخر تعديل على `database.dart` في 19/11 04:21 (2f3e99e8)، فالبناء الحالي قد يكون قديماً. شغّل `build_picpos.bat` وسجّل `git rev-parse HEAD` في تقرير الاختبار. البناء **تجريبي** افتراضياً بحدود 50/50/50 ([build_picpos.bat:72-83](<build_picpos.bat#L72-L83>))، والبناء الكامل يحتاج قراراً (هـ-6).
5. تأكد أن المتغير **غير مضبوط بشكل دائم**: `[Environment]::GetEnvironmentVariable('PICPOS_DATA_DIR','User')` و`'Machine'` يجب أن يكونا فارغين (هذا ما تحققت منه اليوم). **ممنوع استعمال `setx`**، فالمتغير يُضبط لعملية واحدة فقط.

### ب-2. هيكل مجلد المعمل

```
D:\qa\owner_db_copy\
  hashes\                 بصمات وجرد قبل/بعد (CSV)
  00_master\A_2026-08-23\ picpos_unified.db + picpos_unified.db-wal   (للقراءة فقط بعد النسخ)
  00_master\B_2026-08-21\ uralcash_unified.db + uralcash_unified.db-wal
  10_baseline\            نسخ قابلة للإتلاف لقياس "قبل"
  20_convert\             ناتج التحويل المعملي (إن كانت القاعدة نصية)
  30_run_v200_A\          ← PICPOS_DATA_DIR للتشغيل الأول (200)
  31_run_v201_A_from_master\  و  32_run_v201_A_from_200\   (لاحقاً)
  35_run_v200_B\          سيناريو UralCash
  40_measure\             تقارير JSON قبل/بعد والفروق
```

### ب-3. النسخ مع البصمة قبل وبعد (يكتبه العامل وينفّذه، فأنا لم أنفّذه)

```powershell
$src = 'C:\Users\Dell\Documents\picpos-db-backup-2026-08-23-0243'
$dst = 'D:\qa\owner_db_copy\00_master\A_2026-08-23'
$files = 'picpos_unified.db','picpos_unified.db-wal'      # -shm اختياري؛ SQLite يعيد بناءه
New-Item -ItemType Directory -Force $dst | Out-Null
# 1) بصمة الأصل قبل (قراءة فقط)
$before = foreach($f in $files){ Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $src $f) }
# 2) نسخ (المصدر يُقرأ فقط)
foreach($f in $files){ Copy-Item -LiteralPath (Join-Path $src $f) -Destination (Join-Path $dst $f) }
# 3) بصمة النسخة + بصمة الأصل بعد
$copy  = foreach($f in $files){ Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $dst $f) }
$after = foreach($f in $files){ Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $src $f) }
# 4) الشرط: before == copy == after لكل ملف، وإلا توقّف
# 5) قفل النسخة الرئيسية
Get-ChildItem $dst -File | ForEach-Object { $_.IsReadOnly = $true }
```

- تُكرّر الخطوات نفسها لـ B (`uralcash_unified.db` و`uralcash_unified.db-wal`).
- تُحفظ البصمات الثلاث في `hashes\A.csv` وَ `hashes\B.csv`، **ويُعاد حساب بصمة الأصل في نهاية الاختبار كله** (ب-7).
- **لا يُعمل أي شيء على `00_master`.** كل خطوة لاحقة تبدأ بنسخ من `00_master` إلى مجلد عمل.

### ب-4. فحص الترويسة والإصدار

1. فحص الترويسة: قراءة أول 16 بايت من `00_master\A…\picpos_unified.db`، وهي قراءة لا تغيّر الملف. إذا كانت `SQLite format 3` فالقاعدة نصية.
2. انسخ `00_master\A…` إلى `10_baseline\A\`. على هذه النسخة: `PRAGMA user_version` و`integrity_check` و`foreign_key_check`، ثم سكربت القياس (ج-3). هذه الأرقام هي **خط الأساس**.

### ب-5. التحويل المعملي (فقط إن كانت القاعدة نصية وبموافقة المالك)

- **لماذا:** الإصدار الحالي يحجب القاعدة النصية (أ-5). من دون التحويل لا ترقية تُختبر، ويقتصر الاختبار على إثبات الحجب الآمن (د-3).
- **كيف** (أداة معملية يكتبها عامل، غير موجودة في المستودع اليوم): تفتح نسخة `10_baseline` بمحرّك SQLCipher **دون مفتاح**، ثم `ATTACH '…\30_run_v200_A\picpos_unified.db' AS v2 KEY "x'<hex64>'"`، ثم `SELECT sqlcipher_export('v2')`، ثم `PRAGMA v2.user_version = <الأصلي>`. هذا يحاكي [sqlcipher_engine.dart:53-55](<lib/services/sqlcipher_engine.dart#L53-L55>) و`:184-192` في نسخ `user_version` صراحة. ويُشغَّل بالـDLL الخاص بـSQLCipher على طريقة [tool/run_sqlcipher_tests.ps1](<tool/run_sqlcipher_tests.ps1>).
- **المفتاح:** تُولَّد 64 خانة hex صغيرة عشوائياً، وتُكتب في `30_run_v200_A\support\secure_storage.json` (صيغة JSON بسيطة، [data_dir_plugins.dart:78-118](<lib/core/config/data_dir_plugins.dart#L78-L118>)) تحت المفتاحين `db_key_v2__picpos_unified.db` وَ `db_key_v2_shadow__picpos_unified.db`. التطبيق سيجد الفتحة الأساسية أولاً ([db_key_manager.dart:224-231](<lib/services/db_key_manager.dart#L224-L231>)). **لا** يُنشأ `keyinfo.json`، فهو غير لازم للفتح.
- **بديل اختياري** (أكثر واقعية لعملاء ما بعد 30/8 وقبل E-01): التشفير بالمشتق القديم من معرّف الجهاز بدل المفتاح الخام، فيفتحها التطبيق عبر المرشّح `legacyDerived`. لا أوصي به كأساس لأنه يربط المعمل بهوية الجهاز ويحتاج الـpepper من [legacy_identifiers.dart:52-56](<lib/services/legacy_identifiers.dart#L52-L56>).
- **تحقق إلزامي بعد التحويل:** سكربت القياس على الناتج المشفّر (بالمفتاح) يجب أن **يطابق خط الأساس حرفياً**: نفس `user_version` ونفس العدّادات والمجاميع والبصمات. أي فرق هنا خطأ في التحويل لا في الترقية.

### ب-6. التشغيل المعزول

غلاف تشغيل (مثلاً `D:\qa\owner_db_copy\run_isolated.ps1`) **يرفض الإقلاع** في أيٍّ من هذه الحالات:
- المتغير غير مطلق أو غير موجود.
- المجلد لا يقع تحت `D:\qa\owner_db_copy\`.
- لا يوجد `picpos_unified.db` في المجلد (وإلا سيبدأ التطبيق «تنصيبة جديدة»).
- `PicPos.exe` يعمل حالياً.

```powershell
$dir = 'D:\qa\owner_db_copy\30_run_v200_A'
if (-not $dir.StartsWith('D:\qa\owner_db_copy\')) { throw 'outside lab' }
if (-not (Test-Path (Join-Path $dir 'picpos_unified.db'))) { throw 'no db in lab dir' }
if (Get-Process PicPos -ErrorAction SilentlyContinue) { throw 'PicPos already running' }
$env:PICPOS_DATA_DIR = $dir                       # نطاق هذه العملية وأبنائها فقط
Start-Process -FilePath 'D:\PICPOS-ERP\FlavorBuilds\PicPos\PicPos.exe' -WorkingDirectory 'D:\PICPOS-ERP\FlavorBuilds\PicPos'
```

- **افصل الشبكة** (الكابل أو Wi-Fi) أثناء التشغيل المعملي. إعداد `network_mode` المحفوظ في **القاعدة** يتغلّب على التفضيلات ([network_service.dart:380-411](<lib/services/network_service.dart#L380-L411>)). إذا كانت النسخة من جهاز خادم فستحاول فتح منفذ HTTP (الافتراضي 8080، [network_service.dart:67](<lib/services/network_service.dart#L67>)). وإذا كانت من جهاز عميل فستحاول المزامنة مع الخادم المحفوظ، وقد تدفع ما في صندوق الصادر إلى خادم حقيقي **[استنتاج]**.
- **ممنوع التشغيل من الاختصار أو قائمة ابدأ أو بالنقر المزدوج**، لأنها لا ترث المتغير.
- **الدليل على أن العزل يعمل** (يُفحص خلال أول دقيقة):
  - ظهور `30_run_v200_A\support\shared_preferences.json` وَ `support\secure_storage.json`.
  - ظهور `picpos_startup_log.txt` أو `picpos_login_log_*.txt` **داخل المعمل**.
  - **عدم** تغيّر تاريخ `C:\Users\Dell\Documents\picpos_startup_log.txt`.
- أثناء التشغيل يُتجنّب كل ما يكتب خارج `DataDir`: التصدير إلى سطح المكتب في شاشات سجل النشاط والموازين (`USERPROFILE\Desktop`، مثل [activity_log_items_picpos.dart:459](<lib/presentation/activity_log_picpos/screens/activity_log_items_picpos.dart#L459>))، والطباعة، وربط PostgreSQL، والاستعادة.
- **الإغلاق نظيف** من واجهة التطبيق قبل أي قياس. لا يُقتل التطبيق إلا في اختبار الانقطاع (د-6).

### ب-7. التحقق من سلامة الأصل في النهاية

1. إعادة حساب SHA-256 للأصلين (A وB، الملف الرئيسي والـWAL) ومقارنتها بـ `hashes\*.csv`. **يجب أن تتطابق.**
2. لقطة `documents_after.csv` ومقارنتها بـ `documents_before.csv`. **لا ملف جديد ولا تغيير حجم أو تاريخ** في جذر `Documents` ولا في `backups\` ولا في المجلدين الفرعيين.
3. لقطة `%APPDATA%\PicPos*` و`%LOCALAPPDATA%\PicPos*` دون تغيير.
4. أي فرق في هذه البنود يوقف الاختبار ويُبلَّغ فوراً.

---

## ج) ما يجب أن يحدث عند الترقية وكيف نقيسه

### ج-1. التسلسل المتوقّع في أول إقلاع على `30_run_v200_A` **[كود]**

1. `installDataDirPluginRedirects()` يحوّل SharedPreferences والتخزين الآمن ([main.dart:87](<lib/main.dart#L87>)).
2. التفضيلات المعزولة فارغة، فالقيمة `pg_provisioned_ok=false` ويعمل التطبيق على SQLite لا PG ([main.dart:228-251](<lib/main.dart#L228-L251>)).
3. ينشئ الحارس `picpos_unified.db.instance.lock` داخل المعمل ([main.dart:290-295](<lib/main.dart#L290-L295>)).
4. بوابة المفتاح: الفتحة الأساسية من ب-5 تفتح القاعدة، فالنتيجة `DbKeyReady(primarySlot)`. أما إن تُركت نصية فتظهر شاشة الحجب ويقف التطبيق هنا.
5. يفتح drift القاعدة، فيرى `user_version` (مثلاً 161) أصغر من 200، فيستدعي `onUpgrade` ([database.dart:857-869](<lib/data/database/database.dart#L857-L869>)) ثم `runOnUpgrade` ([database_migrations.dart:113-152](<lib/data/database/database_migrations.dart#L113-L152>)):
   - إذا كان `from > to` يرمي `DatabaseTooNewException` قبل أي تغيير (`:119`).
   - **نسخة ما قبل الترحيل إلزامية** (`:121-145`، [pre_migration_backup.dart:28-45](<lib/data/database/pre_migration_backup.dart#L28-L45>)): لقطة `VACUUM INTO` على اتصال قارئ مستقل، وعند فشلها checkpoint(TRUNCATE) ثم نسخ مفحوص. تُكتب في **`30_run_v200_A\backups\picpos_unified.db_backup_premigration_<ts>.db`** ([backup_manager.dart:131-132](<lib/data/database/backup_manager.dart#L131-L132>) و`:162`، [backup_retention.dart:21](<lib/data/database/backup_retention.dart#L21>)). وتُفحص بـ`integrity_check` و`cipher_integrity_check` ([backup_verify.dart:75-104](<lib/data/database/backup_verify.dart#L75-L104>)).
   - إذا فشلت النسخة يرمي `PreMigrationBackupFailedException` ولا يُفتح التطبيق ولا يتغيّر شيء (`:136-142`).
   - بعد النسخة تُطبَّق الحقب (epochs) من `from` حتى 200. **الترقية ليست داخل معاملة واحدة**: كل خطوة تُلتزم وحدها، ويبقى `user_version` قديماً حتى النهاية، وكل خطوة مكتوبة لتكون idempotent (`:34-37` MIG-002).
6. `beforeOpen` يشغّل `runBeforeOpen` (البذور والإصلاحات) و`ensureM1PosShiftOperationsSchema` و`ensureSqliteSyncStampTriggers` ([database.dart:870-874](<lib/data/database/database.dart#L870-L874>)).
7. بعد الفتح:
   - `InvoiceIntegrityService.initialize` لا يجد سراً في المخزن المعزول **فيولّد سراً جديداً** ([invoice_integrity_service.dart:31-49](<lib/services/invoice_integrity_service.dart#L31-L49>)).
   - `initTrialMode` يعمل في البناء التجريبي، وقد يكتب `trial_manual_journal_grandfather_id` عند أول عدّ ([trial_limits.md](<.agents/qa/trial_limits.md>) F4).
   - `reconcileWithDb` يقرأ `network_mode` من القاعدة.
   - قد يأخذ `autoBackupOnStartup` نسخة إضافية ([database_startup.dart:1773](<lib/data/database/database_startup.dart#L1773>)).

### ج-2. ثوابت القبول (قبل الترقية = بعدها، ما لم يرد الفرق في قائمة المسموح)

| # | الثابت | الشرط |
|---|---|---|
| I1 | السلامة | `integrity_check = ok`، و`foreign_key_check` دون صفوف **جديدة** (تُقارن بخط الأساس)، و`cipher_integrity_check` دون صفوف |
| I2 | الإصدار | `user_version` بعد الترقية = **200**. ونسخة ما قبل الترحيل `user_version` فيها = قيمة الأصل، و**قياسها يطابق خط الأساس** |
| I3 | القيود | عدد `journal_entries` (الكلي وغير المحذوف) متساوٍ. مجموع مدين `journal_entry_lines` يساوي مجموع دائنها، وكلاهما مساوٍ لما قبل الترقية بفرق ≤ 0.005. لا قيد غير متوازن **جديد** |
| I4 | ميزان المراجعة | مجموع المدين والدائن لكل `account_id` من السطور متطابق قبل وبعد |
| I5 | الخزن | `safes.balance` لكل خزنة متطابق، وعدد `safe_transactions` ومجموع `amount` لكل خزنة ونوع حركة (`transaction_type`) متطابقان |
| I6 | العملاء والموردون | `parties.balance` لكل طرف متطابق، ومجموعه للعملاء (`is_customer=1`) والموردين (`is_supplier=1`) متطابق |
| I7 | الفواتير | عدد `sales_invoices` و`purchase_invoices` و`purchase_returns` و`payments` متطابق، ومجاميع `total` و`paid` و`amount` متطابقة، وعدد البنود ومجموع `total` في `sales_invoice_items` و`purchase_invoice_items` متطابق. قيمة `integrity_hash` لكل فاتورة **لم تتغيّر نصياً** |
| I8 | المخزون | مجموع `products.current_stock` متطابق، و`inventory_balances.quantity` لكل (منتج، مستودع) متطابقة، ومجموع `stock_movements.quantity` لكل (منتج، مستودع) متطابق |
| I9 | المفاتيح والهويات | `MAX(id)` و`COUNT(*)` لكل جدول قائم قبلها متطابقان، و`sqlite_sequence` لم ينقص، ولا تكرار في `global_id` |
| I10 | بصمة الصفوف | SHA-256 لصفوف مرتّبة بـ`id` من أعمدة ثابتة (القسم ج-3) متطابقة |

**الفروق المسموحة** (تُسجَّل ويُبرَّر كل منها، ولا تُخفى):
- جداول وأعمدة وفهارس ومشغّلات جديدة أضافتها الحقب.
- ملء `global_id` و`row_version` إن ملأتها الحقب.
- تحويل نصوص التاريخ القديمة إلى صيغة موحدة (`fixLegacyDateTimeStrings`، [database_startup_data_repairs.dart:18](<lib/data/database/database_startup_data_repairs.dart#L18>)). **لهذا تستبعد بصمة I10 أعمدة التاريخ.**
- ملء `stock_movements.unit_cost` بأثر رجعي (`backfillStockMovementUnitCost`، `:87`). **لهذا تستبعده بصمة I10.**
- مفاتيح جديدة في `settings`: `network_mode` و`trial_manual_journal_grandfather_id` وأعلام الحقب.
- تجزئة أرقام PIN وكلمة مرور المدير القديمة (`migrateLegacyPlaintextPins`).
- إعادة احتساب `accounts.balance` إن أصلحها إصلاح بدء التشغيل ([party_coa_repair_dao.dart:311](<lib/data/database/daos/party_coa_repair_dao.dart#L311>)). **شرط ذلك أن يساوي الرصيد الجديد ما يُحسب من السطور** (I4).
- قيود جديدة فقط إن قابلها نقص مساوٍ في `failed_autoposts` (إعادة الترحيل الآلي، [failed_autopost_retry.dart](<lib/data/database/failed_autopost_retry.dart>)).
  - **[استنتاج]** بحثت عن `INSERT INTO journal_entr` في `lib/data/database/migrations/` فلم أجد إلا إعادة بناء جدول في v081-v093، فلا أتوقّع أن تضيف حقب v158 إلى v200 قيوداً.
- **أثر معملي لا عيب ترقية:** الفواتير الموقّعة بسر التنصيبة الأصلي (v2) ستفشل في **التحقق** داخل المعمل، لأن السر وُلّد من جديد. التوقيعات القديمة المبنية على الملح الثابت تبقى صالحة ([invoice_integrity_service.dart:176-184](<lib/services/invoice_integrity_service.dart#L176-L184>)). لهذا يقارن I7 النص المخزّن لا نتيجة التحقق.

### ج-3. سكربت القياس (قراءة فقط، يكتبه عامل)

**المواصفة:**
- **المكان والتشغيل:** `test/qa_lab/owner_db_invariants_test.dart` يُشغَّل عبر `tool/run_sqlcipher_tests.ps1 test/qa_lab/owner_db_invariants_test.dart`. بهذا يكون المحرّك SQLCipher حقيقياً، ويفتح النص الصريح أيضاً حين لا يُمرَّر مفتاح.
- **المدخلات بمتغيرات بيئة:**
  - `OWNER_DB_PATH`: مسار `.db`.
  - `OWNER_DB_KEY_HEX`: اختياري. إن غاب تُفتح القاعدة كنص صريح. **في المعمل** يمكن قراءته من `support\secure_storage.json`.
  - `OWNER_DB_OUT`: ملف JSON للناتج.
- **لا يقيس الملف المعطى مباشرة.** ينسخ `.db` و`-wal` إلى مجلد مؤقت ويقيس النسخة، لأن إغلاق الاتصال يدمج الـWAL في الملف. بعد الفتح يضبط `PRAGMA query_only = ON`، ويقرأ `user_version` في `setup` كما في [test/helpers/sqlcipher_real.dart:55-71](<test/helpers/sqlcipher_real.dart#L55-L71>) حتى لا يكتب drift فوقه.
- **يتسامح مع الأعمدة الغائبة.** المخطط في خط الأساس v158/v161، فيتحقق السكربت من وجود كل عمود عبر `PRAGMA table_info(<t>)` قبل استعماله، ويسجّل «غائب» بدل أن يفشل. مثال: `due_date` أُضيف في v164.
- **أداة الفرق:** `tool/qa/owner_db_diff.dart` تقارن ملفّي JSON بتسامح 0.005 للأرقام الحقيقية، مع قائمة فروق مسموحة مطابقة لـ ج-2.

**الاستعلامات** (أسماء الجداول والأعمدة من [tables/](<lib/data/database/tables>)):

```sql
-- عام
PRAGMA user_version;  PRAGMA integrity_check;  PRAGMA foreign_key_check;
PRAGMA cipher_integrity_check;                         -- عند التشفير فقط
SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name;
-- لكل جدول: SELECT COUNT(*), MAX(id) FROM "<t>";   (MAX(id) إن وُجد العمود)
SELECT name, seq FROM sqlite_sequence ORDER BY name;

-- I3 القيود (accounting_tables.dart:47-111)
SELECT COUNT(*), SUM(is_deleted), SUM(is_posted) FROM journal_entries;
SELECT COUNT(*), ROUND(SUM(l.debit),3), ROUND(SUM(l.credit),3)
  FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id
 WHERE e.is_deleted = 0 AND e.is_posted = 1;
SELECT e.id, e.entry_number, ROUND(SUM(l.debit) - SUM(l.credit), 3) AS diff
  FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id = e.id
 WHERE e.is_deleted = 0 GROUP BY e.id HAVING ABS(diff) > 0.005;
SELECT COUNT(*) FROM journal_entry_lines
 WHERE entry_id NOT IN (SELECT id FROM journal_entries)
    OR account_id NOT IN (SELECT id FROM accounts);

-- I4 ميزان المراجعة + الرصيد المخزَّن
SELECT a.id, a.code,
       ROUND(SUM(CASE WHEN e.id IS NOT NULL THEN l.debit  ELSE 0 END),3) AS dr,
       ROUND(SUM(CASE WHEN e.id IS NOT NULL THEN l.credit ELSE 0 END),3) AS cr,
       ROUND(a.balance,3) AS cached
  FROM accounts a
  LEFT JOIN journal_entry_lines l ON l.account_id = a.id
  LEFT JOIN journal_entries e ON e.id = l.entry_id AND e.is_deleted = 0 AND e.is_posted = 1
 GROUP BY a.id ORDER BY a.code;

-- I5 الخزن (treasury_settings_tables.dart:8-92)
SELECT id, name, ROUND(balance,3), linked_account_id FROM safes ORDER BY id;
SELECT safe_id, transaction_type, COUNT(*), ROUND(SUM(amount),3)
  FROM safe_transactions WHERE deleted_at IS NULL GROUP BY 1,2 ORDER BY 1,2;
SELECT safe_id, ROUND(balance_after,3) FROM safe_transactions
 WHERE id IN (SELECT MAX(id) FROM safe_transactions GROUP BY safe_id);

-- I6 العملاء والموردون (sales_purchase_tables.dart:37-106)
SELECT id, is_customer, is_supplier, ROUND(balance,3) FROM parties ORDER BY id;
SELECT ROUND(SUM(CASE WHEN is_customer=1 THEN balance END),3),
       ROUND(SUM(CASE WHEN is_supplier=1 THEN balance END),3), COUNT(*) FROM parties;

-- I7 الفواتير
SELECT COUNT(*), SUM(is_deleted), ROUND(SUM(total),3), ROUND(SUM(paid),3) FROM sales_invoices;
SELECT status, COUNT(*), ROUND(SUM(total),3) FROM sales_invoices GROUP BY status;
SELECT COUNT(*), SUM(is_deleted), ROUND(SUM(total),3), ROUND(SUM(paid),3) FROM purchase_invoices;
SELECT COUNT(*), ROUND(SUM(total),3) FROM sales_invoice_items;
SELECT COUNT(*), ROUND(SUM(total),3) FROM purchase_invoice_items;
SELECT COUNT(*), ROUND(SUM(total),3) FROM purchase_returns;
SELECT COUNT(*), ROUND(SUM(amount),3) FROM payments;  SELECT COUNT(*) FROM payment_allocations;
SELECT invoice_number, COUNT(*) FROM sales_invoices    GROUP BY 1 HAVING COUNT(*) > 1;
SELECT invoice_number, COUNT(*) FROM purchase_invoices GROUP BY 1 HAVING COUNT(*) > 1;
SELECT id, integrity_hash FROM sales_invoices ORDER BY id;     -- يُختصر إلى SHA-256 في التقرير

-- I8 المخزون (product_tables.dart:68-160، inventory_tables.dart:87-131)
SELECT COUNT(*), ROUND(SUM(current_stock),3) FROM products WHERE deleted_at IS NULL;
SELECT product_id, warehouse_id, ROUND(quantity,3) FROM inventory_balances ORDER BY 1,2;
SELECT product_id, warehouse_id, ROUND(SUM(quantity),3)
  FROM stock_movements WHERE deleted_at IS NULL GROUP BY 1,2 ORDER BY 1,2;
SELECT p.id, ROUND(p.current_stock,3), ROUND(COALESCE(SUM(b.quantity),0),3)
  FROM products p LEFT JOIN inventory_balances b ON b.product_id = p.id
 GROUP BY p.id HAVING ABS(p.current_stock - COALESCE(SUM(b.quantity),0)) > 0.005;  -- لا يزيد بعد الترقية

-- I9 الهويات (لكل جدول فيه global_id)
SELECT global_id, COUNT(*) FROM "<t>" WHERE global_id IS NOT NULL GROUP BY 1 HAVING COUNT(*) > 1;
SELECT COUNT(*) FROM "<t>" WHERE global_id IS NULL;          -- قد ينقص (ملء) ولا يزيد

-- إعدادات (للفروق المسموحة)
SELECT key, value FROM settings ORDER BY key;
```

**بصمة I10:** SHA-256 لنص JSON مرتّب بـ`id`، لكل جدول من الأعمدة التالية:

| الجدول | الأعمدة |
|---|---|
| `journal_entries` | `id`، `entry_number`، `reference_type`، `reference_id`، `is_posted`، `is_deleted` |
| `journal_entry_lines` | `id`، `entry_id`، `account_id`، `round(debit,3)`، `round(credit,3)` |
| `sales_invoices` وَ `purchase_invoices` | `id`، `invoice_number`، الطرف (`customer_id` أو `supplier_id`)، `round(total,3)`، `round(paid,3)`، `status`، `is_deleted` |
| `parties` | `id`، `round(balance,3)` |
| `safes` | `id`، `round(balance,3)` |
| `stock_movements` | `id`، `product_id`، `warehouse_id`، `round(quantity,3)`، `movement_type` |

أعمدة التاريخ مستبعدة لأنها قد تُطبَّع (ج-2).

### ج-4. مصفوفة التشغيلات

| التشغيل | المصدر | البناء | المتوقّع |
|---|---|---|---|
| R0 | `00_master\A` نصية دون تحويل في `29_run_plain_A` | 200 | **شاشة حجب `plaintextDatabase`**. لا قاعدة جديدة، لا نسخ احتياطية، والملف لم يتغيّر (تطابق SHA-256 قبل وبعد) |
| R1 | A بعد ب-5 في `30_run_v200_A` | 200 | ترقية من v161 تقريباً إلى 200، ونسخة premigration، وI1 إلى I10 |
| R2 | B بعد إعادة التسمية وب-5 في `35_run_v200_B` | 200 | مثل R1 من v158 تقريباً |
| R3 | إعادة إقلاع R1 | 200 | لا `onUpgrade` ولا نسخة premigration جديدة، والقياس مطابق لما بعد R1 |
| R4 | A محوّلة في `31_run_v201_A_from_master` | 201 | قفزة من v161 إلى 201 |
| R5 | ناتج R1 (200) في `32_run_v201_A_from_200` | 201 | خطوة 200 إلى 201 فقط |
| R6 | ناتج R5 (201) مع بناء 200 | 200 | `DatabaseTooNewException` ولا تغيير ([database_migrations.dart:119](<lib/data/database/database_migrations.dart#L119>)). يُقارن القياس المنطقي لا بصمة الملف، لأن فتح WAL قد يلمس الملف |
| R7 | انقطاع: قتل العملية أثناء R1 بعد ظهور نسخة premigration، ثم إعادة الإقلاع | 200 | الترقية تُستأنف وتكتمل (MIG-002)، وI1 إلى I10 |

**إضافات خاصة بالمخطط 201** (من [company_requests_roadmap.md:551-615](<.agents/qa/company_requests_roadmap.md#L551-L615>)، والوثيقة المغلقة `schema_v201_spec.md` **لم تُكتب بعد**، فهذه المتطلبات مؤقتة):
- الجداول `delivery_notes` و`delivery_note_items` و`customer_advances` موجودة.
- العمودان `sales_invoices.sales_rep_id` و`sales_order_id` موجودان، وأعمدة `sales_orders` و`quotations` الجديدة موجودة.
- **جداول الحجوزات ما زالت قائمة فعلياً**، فلا `DROP`.
- عدد `customer_advances` = عدد العرابين المحتجزة في الحجوزات قبل الترقية، **وإعادة الإقلاع لا تكرّرها** (فريد على `source_ref`). العرابين نُسخت **دون قيود**، فعدد `journal_entries` متساوٍ.
- صفوف `role_permissions` لصلاحيات `bookings_*` و`pos_booking` حُذفت، وهذا فرق مسموح.
- `settings` يحوي `retired_tables_pending_drop`.
- إن دُمج v201 الخاص بالمعادلات ([recipes_manufacturing_v1_plan.md](<.agents/qa/recipes_manufacturing_v1_plan.md>) ب-2) يُضاف: `products.consumption_mode` والجداول الست وbackfill الخاص بها.

---

## د) سيناريوهات الفشل والمخاطر

| # | السيناريو | ما يحدث | التصنيف |
|---|---|---|---|
| د-1 | قاعدة إصدارها **أقدم من 200** (مثل v158 وv161) | **تُرقّى ولا تُرفض.** يمر `runOnUpgrade` على الحقب من `from` ([database_migrations.dart:147-151](<lib/data/database/database_migrations.dart#L147-L151>)) بعد نسخة إلزامية. الحد الأعلى وحده يُرفض (`from > to`) | [كود] |
| د-2 | ملف باسم **`uralcash_unified.db`** في مجلد البيانات | PicPos **لا يقرؤه**، فهو يبحث عن `picpos_unified.db` فقط ([db_paths.dart:22-23](<lib/data/database/db_paths.dart#L22-L23>)). يرى الملف غائباً فيسلك مسار **التنصيبة الجديدة**: مفتاح جديد و`keyinfo.json` وقاعدة فارغة **بجوار** ملف UralCash، ثم معالج الإعداد. لا يحذف ملف UralCash ولا يعدّله، ولا تمسّ سياسة الاحتفاظ نسخه لأنها تُرشَّح بالبادئة `picpos_unified.db_backup_` ([backup_manager.dart:237-243](<lib/data/database/backup_manager.dart#L237-L243>)). **للاختبار يُعاد تسمية `.db` و`-wal` معاً**. ترويسة الـWAL مرتبطة بملفها، والاسم هو ما يربطهما؛ إعادة تسمية `.db` وحده تُسقط الـWAL | [كود] + [استنتاج للـWAL] |
| د-3 | قاعدة **نص صريح** | شاشة حجب `plaintextDatabase` ([db_key_manager.dart:304-305](<lib/services/db_key_manager.dart#L304-L305>)). **لا قاعدة جديدة ولا حذف.** خيارات الشاشة: إعادة المحاولة، ورمز استرداد (غير متاح لغياب `keyinfo`)، والرجوع (يبحث عن `.pre-v2` أو نسخة premigration في `backups` المعمل، [db_key_startup.dart:70-97](<lib/data/database/db_key_startup.dart#L70-L97>))، وتصدير تشخيص إلى `<DataDir>\backups\db-key-diagnostics-*.txt` | [كود] |
| د-3ب | **أثر على المنتج:** أي عميل ميداني قاعدته نصية من قبل 30/8 سيُحجب بعد التحديث بالشاشة نفسها، ولا مسار تحويل في المنتج | قرار منتج منفصل عن هذا الاختبار. يُبلَّغ ولا يُصلح هنا | [كود + وثائق] |
| د-4 | تشغيل PicPos **دون** `PICPOS_DATA_DIR` | يصبح كل شيء في `C:\Users\Dell\Documents` و`%APPDATA%` الحقيقيين. **لا يوجد اليوم `picpos_unified.db` في الجذر**، فالنتيجة تنصيبة جديدة في `Documents` الحي (قاعدة و`keyinfo.json` وسجلات و`backups\`)، وكتابة مفتاح v2 جديد في **تخزين ويندوز الآمن الحقيقي**. وإن كانت التفضيلات الحقيقية `postgres` مع `pg_provisioned_ok=true` فسيتصل **بخادم PG الحقيقي** ([main.dart:231-243](<lib/main.dart#L231-L243>)). سجلات 19/11 باسم `_server` ترجّح ذلك **[استنتاج]**. لا يُلمس `uralcash_unified.db` بسبب اختلاف الاسم | [كود] + [استنتاج] |
| د-5 | **الكتابة فوق ملف حي** | لا يقع إلا بفعل بشري: نسخ ملف إلى `Documents\picpos_unified.db`، أو إعادة نتيجة المعمل إلى `Documents`، أو استعمال «استعادة» من تطبيق غير معزول (تنقل الحي إلى `.pre-restore`، [connection_io.dart:353-384](<lib/data/database/connection_io.dart#L353-L384>)). الوقاية: اتجاه نسخ واحد، `00_master` للقراءة فقط، الغلاف ب-6، البصمة ب-7، وعدم وضع أي ملف في `Documents` | [كود] + [إجراء] |
| د-6 | انقطاع أثناء الترقية | الخطوات تُلتزم منفردة ويبقى `user_version` قديماً، فإعادة الإقلاع تعيد الخطوات (idempotent). يُختبر في R7 | [كود] |
| د-7 | مساحة قرص غير كافية أو فشل فحص النسخة | `PreMigrationBackupFailedException` ولا ترقية ولا تغيير، ويُسجَّل السبب ([backup_manager.dart:146-157](<lib/data/database/backup_manager.dart#L146-L157>)) | [كود] |
| د-8 | نسخ `.db` دون `-wal` | القاعدة تُفتح وتُرقّى «بنجاح» لكن بلا آخر المعاملات. **خطأ صامت** يُبطل المقارنة. الوقاية: البصمة تشمل الـWAL، وخط الأساس يُقاس على النسخة الكاملة | [استنتاج] |
| د-9 | `setx PICPOS_DATA_DIR` أو ضبطه للمستخدم | كل تشغيل عادي لاحق للمالك سيذهب إلى المعمل، فيظن أن بياناته اختفت. **ممنوع** | [كود data_dir] + [إجراء] |
| د-10 | المعمل والنسخة الحية يعملان معاً | الحارس لا يمنع ذلك لأن المسارين مختلفان. تعارض على المنفذ 8080، أو مزامنة بالشبكة مع أجهزة المالك إن كان `network_mode` في النسخة server أو client أو mirror. الوقاية: إغلاق الحي وفصل الشبكة | [كود] + [استنتاج] |
| د-11 | البناء التجريبي على قاعدة فيها أكثر من 50 فاتورة أو قيداً أو صنفاً | الفتح والترقية لا يتأثران. **إنشاء** مستندات جديدة يُرفض بـ`TrialLimitException`. للاختبار الوظيفي بعد الترقية يلزم بناء كامل (`set PICPOS_FULL_BUILD=1`) بقرار المالك | [كود/وثائق] |
| د-12 | نسخ مجلد الحجر الصحي E أو `keyinfo.json` منه | قاعدة بحجم صفر بلا بيانات، و`keyinfo` من تنصيبة أخرى قد يصنّف الحالة تصنيفاً مضللاً. لا يُستعمل | [استنتاج] |
| د-13 | بناء قديم (18/11) لا يطابق الكود (19/11) | نتائج لا تمثّل الإصدار المرشّح. يُعاد البناء ويُسجَّل SHA | [وصفي] |

---

## هـ) ما أحتاجه من المالك (أقل ما يمكن)

1. **الملف المرجع:** هل نعتمد **A** (`picpos-db-backup-2026-08-23-0243\picpos_unified.db`، الأحدث، وهو ما أوصي به)؟ وهل بياناته استمرار لبيانات B (`uralcash_unified.db`) للمتجر نفسه؟ إن كان كذلك نختبر A أساساً وB سيناريو ثانياً.
2. **التشفير:** هل ضبطتَ يوماً كلمة مرور أو مفتاحاً للقاعدة بنفسك، أو لديك رمز استرداد؟ المتوقّع «لا»: الكود لم يطلب كلمة من المستخدم قبل E-01، والقاعدتان على الأرجح نص صريح. وهل لديك قاعدة **أحدث من 30/8/2026** في مكان آخر؟ ستكون مشفّرة فعلاً وأقرب لواقع العملاء.
3. **موافقة على التحويل المعملي (ب-5):** تحويل **النسخة فقط** من نص صريح إلى قاعدة مشفّرة بمفتاح معملي، لأن PicPos الحالي يرفض القاعدة النصية. ومع الموافقة: علمك بأن العملاء الذين قواعدهم نصية سيواجهون الحجب نفسه (د-3ب)، وهذا قرار منتج منفصل.
4. **سؤال «هل الإقلاع الأول ترقية من UralCash؟»:** الجواب من الكود **لا**. لا توجد مرحلة نقل من UralCash. الفرق اسم الملف فقط، والإقلاع الأول على النسخة (بعد تسميتها `picpos_unified.db`) هو **ترقية مخطط** من v158 أو v161 تقريباً إلى 200. المطلوب منك تأكيد واحد: أن بيانات هذه النسخة هي ما تريد أن يرثه PicPos.
5. **ظروف التشغيل:** موافقتك على إغلاق PicPos الحي وفصل الشبكة أثناء التشغيلات المعملية. وهل كان PicPos على هذا الجهاز يعمل خادماً متصلاً بـPostgreSQL؟ سجلات 19/11 توحي بذلك، والجواب يحدد خطورة أي تشغيل خاطئ دون المتغير.
6. **نوع البناء:** هل نستعمل البناء التجريبي الافتراضي (يكفي للترقية والقياس)، أم تسمح ببناء كامل داخلي (`PICPOS_FULL_BUILD=1`) لتجربة إنشاء مستندات بعد الترقية؟

---

## و) حدود هذه الخطة

- لم أفتح أي قاعدة. «النص الصريح» و«إصدار v158/v161» و«نسخ C وD المتطابقة» **استنتاجات** تُحسم بالخطوة ب-4 وببصمات C وD.
- أداة التحويل (ب-5)، وسكربت القياس وأداة الفرق (ج-3)، وغلاف التشغيل (ب-6) **غير موجودة** في المستودع ويكتبها عامل.
- مسار ملفات التخزين الآمن والتفضيلات الحقيقية تحت `%APPDATA%` لم أتحقق منه في الكود الأصلي للإضافة، وحالة تفضيلات المالك الحقيقية (PG أو عميل) مجهولة.
- متطلبات v201 مؤقتة إلى أن تُغلق `schema_v201_spec.md`.
- لم أشغّل أي فحص. لا شيء في هذه الوثيقة «ناجح» بعد.
