# SAFE-1 — تقرير (DEFECT-289 + DEFECT-344)

الحالة: منجز مع استثناء واحد مسمّى (اختبار واحد فشل في تشغيل الدفعة وحده، انظر §5). لا commit ولا push.

## 1. ما تغيّر
- **DEFECT-289:** `lib/services/backup/safe_restore.dart` (جديد): `restoreWithSafetyBackup` — نتيجة `createBackup()` `null`/فارغة/استثناء ⇒ لا تُستدعى `restoreBackup` أبداً، وتظهر رسالة «تعذّر أخذ نسخة أمان قبل الاستعادة، لم يتغيّر شيء في بياناتك؛ تحقق من المساحة والصلاحيات ثم أعد المحاولة.» (الاستعادة أصلاً «تُجدول» ولا تحذف القاعدة الحالية؛ لا يُكتب ملف جزئي من جهة هذا الكود). `backup_restore_widget_io.dart` يستعمله؛ رسالتا النجاح/فشل التجهيز بقيتا حرفياً في الواجهة لأن بطاقة المساعد `proc.restore_backup` ترتكز عليهما (فشل أول اختبار مراسي عند نقلهما، فأُعيدتا).
- **DEFECT-344:** `lib/presentation/startup_guard/stale_settings_guard.dart` (منطق) و`stale_settings_screen.dart` (الشاشة: «المتابعة بها» / «البدء من جديد…» / «إلغاء») جديدان؛ `lib/main.dart` يستدعي `_runStaleSettingsGuard()` في أول `if (!kIsWeb)` قبل قراءة الإعدادات (`loadMode`) وقبل أي اتصال. `main.dart` غير مجمَّد (لا يظهر في `FROZEN_KEEP.txt`)؛ لم يُلمس أي ملف تحت `lib/presentation/screens/**`، فلم يتعذّر الربط.
- `assets/i18n/en.json`: 4 مفاتيح جديدة في آخر الملف (CRLF محفوظ، JSON صالح).
- الملفات الأخرى: لم تُلمس ملفات RET-ROUND ولا `first_run/**`.

## 2. الشرط المختار لـ344 وتبريره
يُسأل المستخدم فقط عند اجتماع: (1) الإعدادات القديمة `db_mode=postgres` أو `network_mode=server`، و(2) لا علامة إقرار `startup_guard_ack_v1` (تُكتب عند «المتابعة بها» فلا يُسأل ثانيةً)، و(3) لا ملف قاعدة SQLite محلي (`getDatabasePath()`).
السبب: من شغّل هذه النسخة محلياً (المعالج الأول ينشئ SQLite) لديه ملف قاعدة فلا يُسأل؛ ومن يعمل على PostgreSQL بقرار منه ولديه SQLite محلي، أو اختار المتابعة مرة، لا يتغيّر سلوكه. لم أعتمد «لايت/مستقل» شرطاً لأن الإصدار مشتق من الترخيص/علامة البناء لا من أصل ملف الإعدادات. الكلفة: من يعمل على PostgreSQL فقط بلا SQLite محلي يرى السؤال مرة واحدة ويختار «المتابعة».
«البدء من جديد» ينقل `shared_preferences.json` (من `DataDir.support()`، يحترم `PICPOS_DATA_DIR`) إلى `shared_preferences.json.bak-<yyyyMMdd-HHmmss>` (لا يستبدل نسخة موجودة؛ يضيف `-n`) ثم `prefs.reload()` فيُفتح المعالج الأول؛ لا يحذف أي قاعدة. «إلغاء» أو تعذّر النقل ⇒ `exitApp` بلا اتصال. عطل الحارس نفسه (استثناء) يُسجَّل ويتابع الإقلاع كما كان.

## 3. الاختبارات (نُفِّذت فعلاً)
- `test/unit/backup_restore_safety_backup_test.dart` (3 اختبارات: null / فارغ / استثناء ⇒ لا استعادة؛ نجاح ⇒ تستمر؛ فشل التجهيز) و`test/unit/startup_stale_settings_guard_test.dart` (أ، أ2، ب، ج، ج2، د، ترتيب `main.dart`، الشاشة): **13/13 نجحت** بعد آخر تعديل.
- صدق: كُتبت الاختبارات بعد الإصلاح لا قبله؛ فشلها «أولاً» مثبت بالطفرتين (§4).
- حدود: لا اختبار ودجت لمسار `_restoreDatabase` نفسه (يمر بمنتقي الملفات وحاجز كلمة)؛ المنطق مفصول في دالة نقية مختبرة. وفحص «لا اتصال» يحقن عدّاد اتصال في محاكٍ لـ`main` + فحص ترتيب نصي في `main.dart`، لا تشغيل `main()` الحقيقي. لم أجرِّب الشاشة على Windows الحقيقي ولا `%APPDATA%` الحقيقي.

## 4. الطفرات (SHA-256 عبر `FileHash256`)
| الطفرة | الملف | الأصلي | الطفرة | النتيجة |
|---|---|---|---|---|
| إسقاط فحص نتيجة النسخة (`if (false)`) | `safe_restore.dart` | 04D00D15A2E85619847A5B91878D6D2EF9C2E716C221162C2E1A8F5BFA8D591A | 9F4F9FAF11089DDA08CD174C4F26F0A91FBF5732C4DFB98C0EDEEE09035C5A82 | الاختبارات فشلت (3 فشل)؛ الاسترجاع طابق الأصلي |
| شرط الإعدادات القديمة دائماً false | `stale_settings_guard.dart` | F0E66FC55ACB2850E6707CCFD0CC0F6AA7B6EC3ACE3DA9652535FEAE30331A93 | A0C180A18A5D5ED8B8ACF4EA5AAA7E90F788F69D7C3CB8D4092E58AF167A03B3 | فشلت (5 فشل)؛ الاسترجاع طابق الأصلي |

## 5. بقية الفحوص
- اختبارات الأسماء `backup|restore|data_dir|first_run_gate|startup|bootstrap` (26 ملفاً، عدا pg_test/http_e2e) — شُغّلت قبل آخر تعديل للرسائل: 143 نجاح، 9 متخطّى، **1 فشل**: `test/unit/auth/offline_upgrade_bootstrap_test.dart` («a hash changed AFTER the bootstrap is not blessed»)؛ أعدت تشغيل الملف وحده فنجح (6/6). لا علاقة ظاهرة بتغييري (مصادقة)؛ لم أحدّد سبب الفشل في الدفعة (يُحتمل تداخل/توقيت)، ولم أعد تشغيل الدفعة الكاملة بعد تعديل الرسائل (أعدت الملفين الجديدين + `assistant_kb_anchors_test`: 34/34).
- `dart analyze lib`: 0 أخطاء `^\s+error` (9 ملاحظات info/warning سابقة).
- `dart run tool/gen_assistant_kb.dart --check`: exit 0.
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (WARN=1: عمليات dart لغيري). أول تشغيل أعطى FAIL EOL (CRLF في ملفين عدّلتهما) فحوّلتهما يدوياً إلى LF.
- `test/security`: 194 نجاح. `test/structural`: 1 فشل هو `assistant_kb_anchors_test` (سببه نقل رسالة الاستعادة) وقد أُصلح وأعيد تشغيله منفرداً ونجح؛ **لم أعد تشغيل `test/structural` كاملاً** بعد الإصلاح (1235 نجاح قبله).

## 6. ملاحظات خارج النطاق (لم أعدّلها)
- `backup_settings_widget.dart` (`_restoreBackup`) مسار استعادة ثانٍ يستدعي `restoreBackup` بلا نسخة أمان قبلها؛ يحتاج قراراً منفصلاً.

## 7. SAFE-1b — محاولة الإكمال
- فحص الحالة: `git -C D:\PICPOS-lanes\fixsafe1 status --short` أظهر تغييرات SAFE-1 السابقة، كما أظهر تغييراً غير متعلق في `lib/presentation/settings/providers/settings_controller.dart`؛ لم أعدّل هذا الملف ولا أعدت كتابة أي تغيير سابق.
- الفحص الحاسم: `D:\qa\wave3_map\FROZEN_KEEP.txt` يسرد `lib/presentation/widgets/settings/backup_settings_widget.dart` (السطر 43). لذلك توقفت قبل تعديل المسار/الاختبار؛ الملف مجمّد ولا يجوز تعديله. لا تُعد SAFE-1b منجزة.
- جرد استدعاءات الاستعادة داخل `lib/**` (استناداً إلى `Grep` للنمط `restoreBackup|restoreDatabase|restoreFrom|importBackup|restoreWithSafetyBackup|restore\s*\(`):

| الموضع | الاستخدام | يمر بنسخة أمان؟ |
|---|---|---|
| `lib/presentation/widgets/settings/backup_restore_widget_io.dart` → `_restoreDatabase` | استعادة يدوية | نعم، `restoreWithSafetyBackup` |
| `lib/presentation/widgets/settings/backup_settings_widget.dart` → `_restoreBackup` | استعادة يدوية ثانية | لا؛ غير مُصلح لأن الملف مجمّد |
| `lib/presentation/settings/providers/settings_controller.dart` → `restoreBackup` | استعادة عبر المتحكّم | نعم، `restoreWithSafetyBackup` (هذا الملف يحمل تغييراً موجوداً لم أعدّله) |
| `lib/data/repositories/settings_repository_impl.dart` → `restoreBackup` | تفويض إلى طبقة الاتصال | لا داخلياً؛ حدّ واجهة خدمة، والحماية تقع في المستدعيين أعلاه |
| `lib/data/database/connection_io.dart` → `restoreDatabaseBackup` | تنفيذ الاستعادة منخفض المستوى | لا داخلياً؛ يُستدعى من المستودع، أو من مسار التراجع المشروح أدناه |
| `lib/data/database/connection_web.dart` → `restoreDatabaseBackup` | تنفيذ ويب لا يفعل شيئاً (`false`) | لا |
| `lib/services/db_encryption_actions.dart` → `scheduleRollback` | استعادة أحدث نسخة ما قبل الترحيل، مع اختيارها من مخزن نسخ ما قبل الترحيل | نعم، النسخة المستعادة هي نسخة التراجع المحفوظة؛ ليست استعادة يدوية من ملف مستخدم |
| `lib/domain/repositories/settings_repository.dart` → `restoreBackup` | تعريف واجهة فقط | لا ينفذ استعادة |
| `lib/services/backup/safe_restore.dart` | الغلاف الذي يشترط نجاح النسخة | نعم، هو الحارس نفسه |
- نتائج بحث إضافية باسم `restore` مثل `mirror_branch_context.dart` و`sidebar_mode.dart` ليست استعادة قاعدة بيانات؛ لا تدخل في مسارات قاعدة البيانات أعلاه.
- فحوص SAFE-1b المطلوبة لم تُشغّل: اختبار `backup_settings_widget.dart`/الطفرة `FileHash256`؛ `test/structural` كاملاً؛ دفعة اختبارات الأنماط كاملة؛ `dart analyze lib`؛ `dart run tool/gen_assistant_kb.dart --check`؛ و`D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-lanes\fixsafe1 -Base 5452bcb3 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (دون `-Fix`). لم أعد تشغيل `offline_upgrade_bootstrap_test.dart` ضمن دفعة SAFE-1، ولم أتحقق من عزل كل اختبار SAFE-1 عن المسارات الحقيقية؛ لم تُنشأ worktree أساساً.
- لا تغييرات كود أو اختبارات جديدة في SAFE-1b؛ لا commit ولا push.
