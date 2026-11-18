# تقرير RC1 — Release مكتبي · تشغيل نظيف · مسار بيانات عربي

التاريخ: 18/11/2026 · HEAD `7d6f35fb` (شجرة غير نظيفة: ملفات هاتف/مالك غير متعقَّبة لم تُمسّ). لا commit ولا push. لم يُعدَّل `lib/` ولا `mobile*/` ولا `packages/` ولا `server/` ولا `pubspec*`.
الأدلة تحت `D:\qa\` (السجلات `D:\qa\logs\`، التشغيل النظيف `D:\qa\clean_run_20261118_170045\`، مخرجات العربي `D:\qa\rc1_arabic_out\`).

## الخلاصة

| البند | الحكم |
|---|---|
| 1. بناء Windows Release | **نجح** (مرتان؛ انظر الفرق بين الأمرين). الأمر الحرفي ينتج exe **لا يفتح قاعدته** (DEFECT-088). |
| 2. تشغيل نظيف | **نجح جزئياً:** الإقلاع والمخطط والبذور و`[TRIAL]`/`[EDITION]` وحارس النسخة الواحدة وإعادة الفتح ✔. **لم يثبت:** خادم LAN/API على الـexe (انظر أدناه)، والإيقاف النظيف (DEFECT-089)، وفرض الحد 51 على الـexe. |
| 3. مسار بيانات عربي | **نجح على مضيف API حقيقي (لا على الـexe):** API وقاعدة البيانات سليمة حرفياً؛ PDF/إيصال حراري سليمان بفحص بصري للصورة المرسومة. |
| عيوب مسجَّلة | DEFECT-088 و089 و090 في [defects_register.md](<defects_register.md>) (الأعلى السابق 087). |

## 1. بناء Release

الأمر (بالخلفية، عبر القفل، سجل تحت `D:\qa\logs`، لم يُقتل):

1. `& D:\qa\tools\flutter_serial.ps1 flutter build windows --release` — انتظر القفل 153 ث، بناء 182.5 ث، exit 0. السجل: `rc1_win_release_20261118_165049.log`.
2. نفسه + `--dart-define=APP_BRAND=picpos --dart-define=APP_FLAVOR=unified` ومتغيرات `BRAND_*` كما في [build_picpos.bat](<../../build_picpos.bat>) — 183.1 ث، exit 0. السجل: `rc1_win_release_picpos_20261118_165730.log`. هذه هي إعدادات التسليم (بدونها تُبنى هوية UralCash؛ لاحظ تذييل «نظام UralCash» في اختبار PDF لأن `flutter test` بلا define).

مخرجات النسخة 2 (`build\windows\x64\runner\Release`):

- `PicPos.exe`: 432,128 بايت، تاريخ **13/11/2026 02:46:17**، SHA-256 `F5A57FDB…53309B`. التاريخ قديم لأنه مشغّل native ثابت لم يتغيّر؛ **الكود الفعلي في `data\app.so`**: 44,254,128 بايت، **18/11/2026 17:00:30**، SHA-256 `61D479BC277CE6012B664E66152929BD44CB25BBF3D65B38194C5B1D0AF5D043` (النسخة 1: 42,042,288 بايت، 16:56:21).
- **`sqlite3.dll` الناتج 1,665,536 بايت بلا علامة sqlcipher** (عادية). خطوة `build_picpos.bat` رقم 5 تستبدلها بنسخة SQLCipher (5,427,200). لم أشغّل `build_picpos.bat` (يمسح `build\windows` ويعدّل أيقونة متعقَّبة ويشغّل اختبارات)؛ صنعت نسخة `D:\qa\rc1_release_copy\` من مجلد الإصدار واستبدلت فيها `sqlite3.dll` بـ`build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll` (5,427,200، العلامة موجودة) — نفس منطق الخطوة 5. **كل اختبارات التشغيل أدناه على هذه النسخة.**
- لم يُفحص: التوقيع، المثبّت Inno، SHA المطلوبة للخطة الرسمية، `FULL_BUILD` (الافتراضي تجريبي).

**تشغيل الـexe الخام قبل الاستبدال (من النسخة 1، مجلد بيانات `clean_run_20261118_165642`):** لم يقلع المعالج: `[RECONCILE-FAIL] DB_READ_ERROR` برسالة أن المحرّك المحمَّل ليس SQLCipher، `[TRIAL]` سجّل «activation check failed (staying trial)». الرفض مقصود (fail-closed) لكن ناتج الأمر المطلوب حرفياً غير صالح للتسليم → **DEFECT-088**.

## 2. التشغيل النظيف (النسخة المعدّلة، `PICPOS_DATA_DIR=D:\qa\clean_run_20261118_170045`)

لم يُلمس Documents ولا بيانات المالك؛ لم يُستعمل 5432/5433 (PG القائم لا علاقة به؛ لم أتصل بأي PG في هذا البند).

الأوامر: `Start-Process D:\qa\rc1_release_copy\PicPos.exe` مع إعادة توجيه stdout (يعمل في Release: `debugPrint` يصل stdout).

**ثبت:**
- يقلع (عنوان النافذة PicPos) وتظهر شاشة «إعداد النسخة 1 من 6» ([لقطة](<D:/qa/clean_run_20261118_170045/shot_first.png>)). بحث `FLUTTER_ERROR|PLATFORM_ERROR|Unhandled|Exception|❌|FATAL` في stdout وسجلات التشخيص (`picpos_login_log_standalone.txt`, `picpos_startup_log.txt`) = **لا نتائج**؛ `stderr` فارغ.
- المخطط والبذور: `picpos_unified.db` (2.8 MB، مشفّر بـkeyinfo)، `Post-seed verify OK — admin/admin works`، سنة مالية 2026 أُنشئت (id=1)، 269 صلاحية، `GRANT-SELFHEAL` 69، `ACCOUNT-AUDIT purposes=57 ok=57 errors=0`، 4 خزائن مربوطة، محطة مطبخ افتراضية، `enable_negative_sales=false`. (بيانات المنتجات/العملاء لا تُبذر: المعالج لم يُكمل.)
- `[TRIAL] mode=trial limits=50/50/50` و`[EDITION] edition=full source=trial` و`[LICENSE] activated=false, trial=true, remainingDays=30`. **هذا سطر السجل فقط**؛ فرض الرقم 51 مغطى باختبارات الوحدة/HTTP (مثل `trial_limits_test`) وليس مختبَراً على الـexe هنا.
- **حارس النسخة الواحدة:** تشغيل نسخة ثانية على المجلد نفسه (وبينما الأولى حيّة) أظهر شاشة «البرنامج يعمل بالفعل على ملف البيانات هذا ... أغلق النسخة الأخرى ثم أعد التشغيل» مع زر «إغلاق» ([لقطة](<D:/qa/clean_run_20261118_170045/shot_second_instance.png>)) ولم تفتح القاعدة (stdout 183 بايت فقط). نقر «إغلاق» آلياً أنهى إحدى النسختين الثانيتين، وفشل في الأخرى (النقر بالفأرة الآلي، غير حاسم).
- **إعادة التشغيل على البيانات نفسها** (بعد إنهاء قسري): فتحت القاعدة بلا أخطاء: `Fiscal year OK`، `[TRIAL]`/`[EDITION]` كما قبل، `RECONCILE-OK`. لا فقد ظاهر (لكن المعالج لم يكتمل أصلاً فالبيانات الفعلية بذور فقط).

**لم يثبت / مفتوح:**
- **خادم LAN/API على الـexe: لم يُختبر.** الوضع بعد التثبيت النظيف standalone، وسجله: `Standalone mode — HTTP API server NOT started` (سلوك مقصود في [main_desktop.dart:89](<lib/main_desktop.dart#L89>)). تشغيل API يتطلب مسار «سيرفر رئيسي» في المعالج وهو يكتب إلى PostgreSQL ([first_run_finish_server.dart](<lib/presentation/screens/first_run/first_run_finish_server.dart>))؛ لا أتمتة واجهة ولا استعمال PG في هذا البند. لذلك فحص health أُنجز فقط ضمنياً عبر مضيف الاختبار (البند 3).
- **الإيقاف النظيف:** `CloseMainWindow()` (WM_CLOSE) على نافذة المعالج لم يُنهِ العملية خلال 20 ث → **DEFECT-089**؛ أُنهيت العملية بـ`Stop-Process`. أي أن «إعادة التشغيل» اختُبرت بعد إنهاء قسري لا إغلاق نظيف.
- ملاحظة سجل بلا حكم: في `picpos_startup_log.txt` يظهر `defaultVerifies(admin/admin)=false` ثم «preserving custom password» بينما `BootHeal` و`Post-seed verify` يقولان إن admin/admin يعمل (قبل إكمال المعالج). غير مصنَّف عيباً؛ يستحق مراجعة نص السجل.
- لا جهاز جديد حقيقي/VM، لا اختبار ترقية/إلغاء تثبيت، لا اختبار بصري يدوي للواجهة غير اللقطات المذكورة.

## 3. مسار بيانات عربي

**الطريقة:** [rc1_arabic_path_test.dart](<test/rc1_arabic/rc1_arabic_path_test.dart>) — ملف جديد غير متعقَّب أضفته أنا (opt-in: `RC1_ARABIC=1`، يكتب فقط تحت `D:\qa\`). يستعمل `LanHost` (موجّه `ApiHandler` الحقيقي خلف وسيط المصادقة والمحدّد، على مقبس loopback حقيقي) بقاعدة SQLite **في الذاكرة**، يقرن جهازاً بكود إقران ويدخل `admin` عبر `/api/auth/session` كما في `http_e2e`/`device_to_device_sync_test`. **ليس الـexe**: نفس كود الخادم، لا نفس العملية ولا SQLCipher ولا PG. الأمر:
`$env:RC1_ARABIC=1; $env:RC1_OUT='D:\qa\rc1_arabic_out'; & D:\qa\tools\flutter_serial.ps1 flutter test test/rc1_arabic/rc1_arabic_path_test.dart --no-pub --reporter expanded` (سجل `D:\qa\logs\rc1_arabic_test_run5.log`).

**البيانات:** صنف `مُنتَجٌ أُنموذجيّ إسماعيل ٣٣ ة ى ئ ؤ لإنشاء ١٢٣٤٥٦٧٨٩٠`؛ صنف باسم طويل (183 حرفاً، تشكيل وأحرف خاصة)؛ عميل `إبراهيمُ عبدُ اللهِ الحَمَوِيّ ٠١٢ (شركة الأمل ة ى)` بهاتف `٠٥٠١٢٣٤٥٦٧٨` وعنوان؛ مورّد `مُورِّدُ الأَلبانِ والأجبانِ — أبو الفِدَاءِ ٩٨٧`. عمليات: فاتورة شراء (200 OK)، فاتورة بيع RC1-S-1 بسطرين (200)، سند قبض `customer_payment` بوصف عربي (200).

**نتائج التحقق الآلي — 19 نجاح على API/القاعدة (+ فحصا «غير معكوس» في PDF نجحا لكنهما ضعيفان):**
- ردود `GET /api/products|parties|sales` تحوي النصوص **مطابقة حرفياً** (بالتشكيل، الأرقام الهندية، الاسم الطويل، الهاتف، العنوان، ملاحظة الفاتورة)، بلا `U+FFFD` ولا mojibake (`Ø`).
- قاعدة البيانات (SELECT مباشر): `products.name` ×2 و`parties.name` ×2 و`phone` و`address` و`sales_invoices.notes` و`safe_transactions.description` مطابقة حرفياً. قيود اليومية تحمل وصف السند (مع لاحقة `[HASH:…]` بالتصميم).
- فاتورة الشراء والبيع والسند قُبلت بالأسماء العربية.

**فشل آلي (6 فحوص PDF) = قيد في أداتي لا عيب في المنتج، بدليل الصورة:** استخراج النص بـ`probePdf`+`deshapeArabic` يعيد الكلمات بأشكال العرض وبترتيب الرسم (والأرقام الهندية معكوسة الترتيب في المجرى مثل `٨٧٦٥٤٣٢١٠٥٠`)، فمطابقة «الكلمات» فشلت، كما أن `deshapeArabic` يمسح التشكيل ويوحّد أ/إ/آ فلا يميّز الهمزات. لذلك رسمتُ الملفين إلى PNG بـ`pdfium.dll` (من حزمة Release) وراجعتهما بصرياً:
- [فاتورة A4](<D:/qa/rc1_arabic_out/invoice_a4_arabic_p1.png>) ([PDF](<D:/qa/rc1_arabic_out/invoice_a4_arabic.pdf>)) و[إيصال حراري 80mm](<D:/qa/rc1_arabic_out/receipt_thermal80_arabic_p1.png>) ([PDF](<D:/qa/rc1_arabic_out/receipt_thermal80_arabic.pdf>)): الحروف متصلة ومشكَّلة صحيحاً، الاتجاه RTL سليم، الأرقام الهندية والتشكيل والهمزات (أ/إ/ؤ/ئ) و`ة`/`ى` ظاهرة، **لا مربعات ولا عكس**، الاسم الطويل يلتف على 4–5 أسطر **بلا قص** في الجدولين، والإجماليات صحيحة (28.000). كلمة `ى` المنفردة في اسم الشركة (اسم الاختبار) التفّت إلى سطر ثانٍ في الإيصال (تجميلي).
- هذه مراجعة بصرية مني لصورتين مرسومتين، لا اختبار واجهة.

**عيب مسجَّل (DEFECT-090):** اسم صنف أكبر من 200 حرف → HTTP 500 وجسم 2211 بايت يسرّب بنية `ProductsCompanion`؛ المتوقع 4xx. (حد 200 يُرفض كما صُمم.)

**لم يثبت:** الإيصال/الفاتورة من الـexe نفسه (لا API عليه ولا واجهة)، الطباعة الفعلية وقياس طابعة، `POST /api/m1/print/receipt` (يتطلب `RemotePrintBridge` والتطبيق المكتبي)، سند القبض كمستند PDF (لا مولّد مباشر استُعمل؛ فُحص السطر في القاعدة فقط)، مسار بيانات عربي بالمعنى الحرفي (تثبيت/تشغيل/قاعدة داخل مجلد اسمه عربي أو بمسافات) — **لم يُنفَّذ** (مجلد البيانات كان ASCII: `D:\qa\clean_run_...`). هذا البند 1.6 في [rc1_gate_status.md](<rc1_gate_status.md>) يبقى جزئياً: الجزء «نصوص عربية» ثبت على مضيف الاختبار، وجزء «مسار عربي» لم يبدأ.

## ملفات أضفتها (غير متعقَّبة)
- [test/rc1_arabic/rc1_arabic_path_test.dart](<test/rc1_arabic/rc1_arabic_path_test.dart>) (اختبار QA opt-in، لا يعمل بدون `RC1_ARABIC=1`).
- هذا التقرير؛ وإلحاق DEFECT-088..090 في `defects_register.md` (أُلحقت فقط؛ تعديلات عامل الهاتف في الملف باقية). لم أمسّ `phone_e2e_report.md`.
- خارج المستودع: `D:\qa\rc1_release_copy\`، `D:\qa\clean_run_*` (اثنان: 165642 للخام، 170045 للمعدَّل)، `D:\qa\rc1_arabic_out\`.
- لا يوجد في الشجرة أي تعديل على `lib/` أو `pubspec`؛ مجلد `build\` مُعاد بناؤه (متجاهَل من git).

## إعادة البناء الرسمي

التاريخ: 18/11/2026. الإجراء: `build_picpos.bat` كاملاً (لا تعديل على الحارس ولا `lib/` ولا `pubspec*`)، بالخلفية عبر `& D:\qa\tools\flutter_serial.ps1 cmd /c build_picpos.bat`، السجل `D:\qa\logs\official_rebuild_20261118_180702.log` (exit 0، لم يُقتل).

**التشخيص:** البند (b) في [brand_artifact_guard_test.dart](<../../test/structural/brand_artifact_guard_test.dart>) يمسح أسماء وبايتات كل ملف في `build/windows/x64/runner/Release` و`FlavorBuilds/PicPos`. وكان يفشل لأن الناتج كان بناء `flutter build windows --release` خاماً. الإجراء الرسمي يتضمن الخطوة 5a (`tool\prune_picpos_bundle.ps1`) التي تحذف `flutter_assets\logo.PNG` (pubspec يعلن شعار العلامة الأخرى لأن Flutter لا يدعم أصولاً لكل علامة على Windows). **لا عيب جديد:** البناء الرسمي ينظّف الملف بتصميم؛ لذلك لم يُسجَّل DEFECT جديد (الأعلى يبقى 090). الفشل السابق كان استعمال أمر غير رسمي.

**مراحل البناء (من السجل):** [1/6] `brand_picpos_test.dart` 13/13 نجح · [4/6] تجريبي `[TRIAL] mode=trial limits=50/50/50` والبناء 302.9 ث · [5/6] `sqlite3.dll` = SQLCipher (5,427,200 بايت) · [5a] `pruned: flutter_assets\logo.PNG` · [5b] غير موقَّع (لا شهادة) · [5c] `brand scan ... CLEAN; documented exceptions: {data/icudtl.dat :: Uralsk: 1}` · [6/6] نسخ إلى `FlavorBuilds\PicPos`.

**المخرجات (`FlavorBuilds\PicPos`):** `PicPos.exe` 432,128 بايت SHA-256 `ECB05346DBB43F8E74B4EBA7F2B2E9318A905B63CC05310F49A81669087C038D` · `sqlite3.dll` 5,427,200 `EAD80425AF7BEB3C4EAE2BBAC8ED3C37A98F4C9BFEE3FE491038593043D5F55B` · `data\app.so` 44,286,896 `BFAFC4582E417C5B55EB6F0E1B46836F83848BA87C0E42EEA209B8F2331A887B`. `logo.PNG` غير موجود في Release ولا في FlavorBuilds.

**الاختبارات:** `flutter test test/structural/brand_artifact_guard_test.dart` → 15/15 نجح (سجل `D:\qa\logs\guard_20261118_181342.log`) · `flutter test test/structural` كاملاً → 927 نجح، exit 0 (`D:\qa\logs\structural_20261118_181342.log`).

**التشغيل النظيف السريع** (`PICPOS_DATA_DIR=D:\qa\clean_run2_20261118_181603`؛ لم تُمسّ Documents/بيانات المالك ولا 5432/5433): الـexe يقلع (عنوان النافذة PicPos)، قاعدة `picpos_unified.db` + `keyinfo.json` تُنشأ، `Post-seed verify OK`، `[TRIAL] mode=trial limits=50/50/50`، `[EDITION] edition=full source=trial`، `[RECONCILE-OK] fresh install`، `stderr` فارغ. بخلاف الناتج الخام (DEFECT-088) لا يوجد `DB_READ_ERROR`.

**الإنهاء:** `CloseMainWindow()` لم ينهِ العملية خلال 15 ث (متسق مع DEFECT-089) فأُنهيت بـ`Stop-Process`؛ لا عملية PicPos متبقية.

**لم يتحقق:** التوقيع، المثبّت Inno، خادم LAN/API على الـexe، فرض الحد 51 على الـexe، الإغلاق النظيف، جهاز/VM جديد، `FULL_BUILD`.
