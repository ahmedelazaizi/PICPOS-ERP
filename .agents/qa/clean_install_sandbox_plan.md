# خطة اختبار «التنصيب النظيف» لـPicPos على Windows Sandbox

التاريخ: 2026-11 · تخطيط فقط: لم يُبنَ شيء، ولم يُشغَّل flutter أو PG أو Sandbox أو الهاتف، ولم يُعدَّل كود.
الوسوم: **[مقروء]** = قرأته بنفسي في الملف أو رأيته بأمر قراءة (`Get-ChildItem` / `Get-AuthenticodeSignature`). **[مستنتج]** = استنتاج أو معرفة عامة عن Windows/Inno/Flutter لم أتحقق منها هنا.

---

## 0. الحقائق الحاكمة (ملخص)

- **يوجد مثبّت جاهز لكنه قديم.** [مقروء] أحدث مثبّت هو `installer/output/PicPos-Setup-3.9.2.280.exe` (51,142,767 بايت، 13/11/2026 02:46، **NotSigned**).
  - مجلد `build\windows\x64\runner\Release` أحدث منه: `PicPos.exe` و`data\app.so` بتاريخ 18/11/2026 18:11–18:13، و`sqlite3.dll` بحجم 5,427,200 (SQLCipher)، وقد شُذّب منه `logo.PNG`. يبدو أنه ناتج `build_picpos.bat` [مستنتج من `FlavorBuilds\PicPos` 18:16].
  - رأس المستودع `1ecb7b98` بتاريخ 22/11/2026، فهو أحدث من الاثنين.
  - الإصدار في `pubspec.yaml:19` = `3.9.2+280` = `AppVersion` في `installer/setup_picpos.iss:65`. لذلك **رقم الإصدار لا يميّز بين المثبّت والبناء**، والتمييز يكون بـSHA-256 فقط.
- **المثبّت هو Inno Setup 6 وليس MSIX.** [مقروء] السكربت `installer/setup_picpos.iss`، ويُبنى بـ`build_installer_picpos.bat` الذي يستدعي `ISCC` من `C:\Program Files (x86)\Inno Setup 6\ISCC.exe:21`. رأيت `ISCC.exe` موجوداً على المضيف (`Test-Path` = True).
  - [مقروء] `installer/setup.iss` سكربت قديم لا يُستعمل لـPicPos (`setup_picpos.iss:12-14`).
- **التنصيب النظيف لا يحتاج PostgreSQL ولا شبكة.** [مقروء] الوضع الافتراضي SQLite مشفّر، وPG مكوّن اختياري للخادم (`setup_picpos.iss:181-183`).

---

## 1. ما يحتاجه التطبيق على جهاز نظيف

| المتطلب | يُحزَّم مع المثبّت؟ | الدليل | ملاحظة |
|---|---|---|---|
| ملفات التطبيق: `PicPos.exe` و`flutter_windows.dll` و`data\` (`app.so` و`flutter_assets`) و8 DLL للإضافات و`pdfium.dll` و`AclasSDK.dll/.ini` | نعم، يُنسخ مجلد Release كاملاً | [مقروء] `setup_picpos.iss:68,189`؛ إضافات `windows/flutter/generated_plugins.cmake:5-18`؛ AclasSDK في `windows/CMakeLists.txt:170-175`؛ قائمة الملفات من `Get-ChildItem` على مجلد Release | يرفض الـ`.iss` الترجمة إن غاب `PicPos.exe` (`:110-112`) |
| `sqlite3.dll` بمحرّك SQLCipher | نعم، بشرط البناء عبر `build_picpos.bat` | [مقروء] `build_picpos.bat:107-146` يستبدلها ويفحص العلامة `sqlcipher`. الحارس وقت التشغيل `lib/data/database/connection_io.dart:56-93` يرفض المحرّك العادي | الأمر الخام `flutter build windows --release` يخرج DLL عادية (1,665,536)، فيرفض التطبيق فتح القاعدة: **DEFECT-088** (`defects_register.md:729-733`) |
| Visual C++ 2015-2022 x64 Runtime | نعم، **مضمَّن** (`vc_redist.x64.exe` 14.44.35211.0) ويُثبَّت صامتاً عند الحاجة | [مقروء] `setup_picpos.iss:102-103,191,250-257,311-324,366-375`؛ الملف موجود في `installer/prereqs/vc_redist.x64.exe` (25,635,768) | الحاجة إليه [مستنتج]: لا يوجد `/MT` أو `MSVC_RUNTIME_LIBRARY` تحت `windows/`، فالربط بـCRT ديناميكي (`/MD`). شرط الكشف هو مفتاح التسجيل `...\VC\Runtimes\x64\Installed` |
| خطوط الواجهة العربية | نعم، كأصول داخل `flutter_assets` | [مقروء] Cairo ×6 وNoto Naskh ×2 موجودة في `Release\data\flutter_assets\assets\fonts\`؛ `pubspec.yaml:170-176,191,194,220-233`. الجلب من الشبكة معطَّل: `GoogleFonts.config.allowRuntimeFetching = false` في `lib/main.dart:90` | لا اعتماد على خطوط النظام في الواجهة [مستنتج]. معالج Inno نفسه يستعمل خطوط النظام (590 ملف خط في الصندوق) |
| .NET | لا يلزم | [مستنتج] لا يوجد مكوّن .NET في الـ`.iss` ولا في CMake، وInno أصلي | — |
| صلاحيات | المثبّت يطلب admin، والتطبيق asInvoker | [مقروء] `setup_picpos.iss:151`؛ `windows/runner/runner.exe.manifest` بلا `requestedExecutionLevel` و`PerMonitorV2` في `:5` | التطبيق لا يكتب تحت `Program Files` إلا سجل الإقلاع (انظر صف السجلات) |
| مسار البيانات | يُنشأ وقت التشغيل | [مقروء] القاعدة `<Documents>\picpos_unified.db` و`.keyinfo.json` بجوارها (`lib/data/database/db_paths.dart:22-28`، `lib/services/db_keyinfo_file.dart:155`). تجاوز المسار بـ`PICPOS_DATA_DIR` (`lib/core/config/data_dir.dart:20,44-56`) | **ليس `%APPDATA%`**. `%APPDATA%\PicPos\PicPos` لـ`shared_preferences` [مستنتج من سلوك path_provider_windows] |
| مفتاح القاعدة | يُولَّد في أول تشغيل | [مقروء] `Random.secure` في `lib/services/db_key_manager.dart:74-77`، ويُخزَّن في `flutter_secure_storage` (خانتان) في `:113-124` | على Windows يُخزَّن في Credential Manager/DPAPI للمستخدم [مستنتج]. ويبقى بعد إلغاء التنصيب [مستنتج] |
| السجلات | تُنشأ وقت التشغيل | [مقروء] `<Documents>\picpos_login_log_<mode>.txt` (`lib/core/logging/diagnostic_logger.dart:26,42,138-140`)، و`picpos_startup_log.txt` في ثلاثة مواضع: بجوار الـexe وDocuments و`%TEMP%` (`lib/main.dart:973-998`)، وstdout يحمل `debugPrint` في Release (`rc1_release_clean_arabic_report.md:34`) | الكتابة بجوار الـexe تحت `Program Files` قد تفشل بلا رفع صلاحيات [مستنتج]، وهذا متوقَّع |
| جدار الحماية لمنفذ LAN | **لا شيء**: لا قاعدة `netsh` في أي مكان | [مقروء عبر تقرير القارئ: grep على `*.dart *.cpp *.iss *.ps1`] الخادم `shelf` على `0.0.0.0:8080` (`lib/services/network_service.dart:67,297`) | في وضع standalone **لا يبدأ الخادم أصلاً** (`lib/main_desktop.dart:89-92`). في وضع الخادم سيظهر حوار جدار حماية Windows عند أول bind [مستنتج] |
| PostgreSQL | اختياري، و**يُنزَّل من الإنترنت** وقت التنصيب ولا يُضمَّن | [مقروء] `setup_picpos.iss:104,325-333,376-385`. تعليق الرأس `:98-101` يقول «EMBEDDED since 2026-10»، وهذا **يناقض الكود**: `tool/fetch_prereqs.ps1` لا يجلب إلا vc_redist (`:3,18,24`) | ⚠️ `Types: full` يختار `pgsql` افتراضياً (`:183`)، فالتنصيب الصامت **يجب** أن يمرّر `/COMPONENTS="app"` |
| الكاميرا / QR | لا يلزم | [مقروء عبر القارئ] خطوة الربط تُدخل كود الإقران يدوياً (`lib/presentation/screens/first_run/steps/step_link.dart:76-163`)، ولا توجد تبعيات `camera` أو `mobile_scanner` في `pubspec` | — |
| الشهادة / التوقيع | غير موقَّع افتراضياً | [مقروء] `setup_picpos.iss:21-30,133-138`؛ `build_installer_picpos.bat:78-87`؛ `docs/ops/WINDOWS-SIGNING.md:8-9`. المثبّت 280 = **NotSigned** | المثبّت لا يضيف أي شهادة إلى مخازن الثقة (B-01) |
| `AclasSDK.dll` (الموازين) | نعم | [مقروء] `windows/CMakeLists.txt:170-175` | ⚠️ لم تُفحص تبعياته (جدول الاستيراد). إن احتاج CRT أقدم (VC 2010/2013) فلن يغطيه redist 14.x [مستنتج]. يُفحص في الصندوق (الخطوة 3) |

**التطبيق يفترض وجود:** Windows 10/11 x64 (`ArchitecturesAllowed=x64compatible` في `:149`؛ وsupportedOS في الـmanifest يذكر Win10 فقط)، ومجلد Documents قابلاً للكتابة، وخدمة Credential Manager. ولا يفترض Flutter ولا Visual Studio [مستنتج من بنية البندل].

---

## 2. ملف `.wsb` المقترح

الإعداد على المضيف (المالك أو العامل المنفّذ):

```
D:\qa\sandbox_clean\in\     ← للقراءة فقط: PicPos-Setup-<ver>.exe + run_clean_install.ps1 + expected.json (SHA-256 المثبّت)
D:\qa\sandbox_clean\out\    ← للكتابة: السجلات، اللقطات، summary.json، ملفات الأعلام
D:\qa\sandbox_clean\clean_install.wsb
```

يُنسخ إلى `in\` المثبّت المستهدف وحده، ولا يُربط `installer\output` كله لأن فيه zip بحجم 370MB ونسخاً متعددة. هكذا يبقى SHA الذي نختبره واحداً لا لبس فيه.

```xml
<Configuration>
  <VGpu>Disable</VGpu>                 <!-- كما في probe.wsb المجرَّب؛ إن ظهرت النافذة سوداء أعد بـEnable -->
  <Networking>Disable</Networking>     <!-- المرحلة A: تنصيب دون اتصال (انظر المبرر) -->
  <MemoryInMB>6144</MemoryInMB>
  <AudioInput>Disable</AudioInput>
  <VideoInput>Disable</VideoInput>     <!-- لا كاميرا مطلوبة -->
  <ClipboardRedirection>Disable</ClipboardRedirection>
  <PrinterRedirection>Disable</PrinterRedirection>
  <ProtectedClient>Disable</ProtectedClient>
  <MappedFolders>
    <MappedFolder><HostFolder>D:\qa\sandbox_clean\in</HostFolder><SandboxFolder>C:\in</SandboxFolder><ReadOnly>true</ReadOnly></MappedFolder>
    <MappedFolder><HostFolder>D:\qa\sandbox_clean\out</HostFolder><SandboxFolder>C:\out</SandboxFolder><ReadOnly>false</ReadOnly></MappedFolder>
  </MappedFolders>
  <LogonCommand>
    <Command>powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\in\run_clean_install.ps1</Command>
  </LogonCommand>
</Configuration>
```

**الشبكة:**
- **المرحلة A معطَّلة.** هكذا تُثبت الخطوة أن التنصيب لا يعتمد على الإنترنت: VC++ مضمَّن، والخطوط مضمَّنة والجلب معطَّل، والتحقق من الترخيص يفشل بأمان إلى التجريبي (`rc1_release_clean_arabic_report.md:28,39`). وتعطيلها يمنع أيضاً أي اتصال عرضي بـPG أو Supabase.
- **المرحلة B اختيارية والشبكة فيها مفعّلة،** لثلاثة أغراض فقط: (أ) سلوك SmartScreen مع ملف منزَّل بعلامة MotW، (ب) مكوّن PG المنزَّل، (ج) الوصول إلى المضيف كخادم. الصندوق خلف NAT على المضيف [مستنتج].

**الذاكرة:** 6GB تكفي لتطبيق Flutter مع SQLite [مستنتج]. ويمكن رفعها إلى 8192 إن ظهر بطء.

**الصندوق يأتي ببرامج Windows PowerShell 5.1 فقط** (`pf.txt` في المسبار لا يحوي `PowerShell\7`). لذلك يُكتب السكربت متوافقاً مع 5.1.

---

## 3. السكربت داخل الصندوق `C:\in\run_clean_install.ps1` (الهيكل خطوة بخطوة)

هذا تصميم وليس سكربتاً نهائياً، والمنفّذ يكتبه حرفياً. لكل خطوة سطر في `C:\out\steps.log` (طابع زمني + OK/FAIL)، وتُجمع النتائج في `C:\out\summary.json`.

0. **التمهيد:**
   - `Start-Transcript C:\out\transcript.txt`.
   - تُعرَّف الدالة `Shot($name)`: تحمّل `System.Windows.Forms` و`System.Drawing`، وتأخذ `[Windows.Forms.SystemInformation]::VirtualScreen`، ثم `Graphics.CopyFromScreen`، وتحفظ في `C:\out\shots\NN_<name>.png`.
   - تُعرَّف الدالة `Flag($n)`: تكتب `C:\out\flags\<n>`.
1. **لقطة البيئة قبل التنصيب (خط الأساس):**
   - `Get-CimInstance Win32_OperatingSystem` و`whoami /groups` لمعرفة هل الحساب WDAGUtilityAccount مرفوع الصلاحية.
   - `Test-Path` على `C:\Windows\System32\{vcruntime140,vcruntime140_1,msvcp140}.dll`، وقراءة `HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64`. هذا يحسم سؤال «هل الصندوق بلا VC++؟» الذي بقي مفتوحاً في المسبار.
   - `Get-Process` و`Get-NetTCPConnection -State Listen`، تُحفظ كخط أساس في `baseline_*.txt`.
2. **سلامة المثبّت:**
   - `Get-FileHash -Algorithm SHA256 C:\in\PicPos-Setup-*.exe` يُقارن بـ`expected.json`.
   - `Get-AuthenticodeSignature` يُسجَّل، والمتوقع الآن NotSigned.
3. **التنصيب الصامت:**
   - الأمر: `Start-Process -Wait -PassThru C:\in\PicPos-Setup-<ver>.exe -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-','/COMPONENTS="app"','/TASKS="desktopicon"','/LOG="C:\out\setup.log"'`، ويُسجَّل `ExitCode` والمتوقع 0.
   - [مستنتج] `[Run]` معلَّم `skipifsilent` (`setup_picpos.iss:201`)، فلن يُطلق التطبيق تلقائياً.
   - [مستنتج] `PrepareToInstall`/`PreUpgradeBackup` لا يفعل شيئاً على جهاز نظيف (`installer/preupgrade_backup.isi:16,54-55`).
   - **فحوص ما بعد التنصيب:**
     - (أ) `C:\Program Files\PicPos\PicPos.exe` موجود، وملفاته تطابق قائمة الـRelease (تُولَّد `expected.json` على المضيف بـ`Get-ChildItem` + hash).
     - (ب) `sqlite3.dll` بحجم 5,427,200 ويحوي النص `sqlcipher` (بحث ASCII على البايتات).
     - (ج) مفتاح VC Runtimes صار `Installed=1`، والـDLL الثلاث في System32. وفي `setup.log` يظهر تنفيذ `vc_redist` إن كان غائباً في الخطوة 1.
     - (د) مفتاح إلغاء التنصيب `HKLM:\...\Uninstall\{6700CCE0-EF37-4843-A057-F7799252DAA9}_is1` بـ`DisplayVersion` [المسار مستنتج من عرف Inno؛ الـAppId مقروء في `:38`].
     - (هـ) اختصار سطح المكتب وقائمة ابدأ (`:193-196`).
     - (و) تبعيات `AclasSDK.dll` [مستنتج: لا `dumpbin` في الصندوق]. البديل محاولة `[System.Runtime.InteropServices.NativeLibrary]::Load` — غير متاح في PS 5.1 — أو `Add-Type` بـ`LoadLibrary` عبر P/Invoke وتسجيل `GetLastError` (126 = تبعية ناقصة).
4. **التشغيل الأول:**
   - `Start-Process 'C:\Program Files\PicPos\PicPos.exe' -RedirectStandardOutput C:\out\stdout.txt -RedirectStandardError C:\out\stderr.txt -PassThru`.
   - حلقة حتى 120 ثانية تنتظر `MainWindowHandle -ne 0`، ثم تسجّل `MainWindowTitle` (المتوقع `PicPos`، حسب `rc1_release_clean_arabic_report.md:37`).
   - `Shot first_window` بعد 10 و30 و60 ثانية. التطبيق ملء الشاشة (`lib/main_desktop.dart:38`)، فاللقطة تغطي النافذة.
5. **جمع الحالة:**
   - `Get-Process PicPos | Select Id,WS,CPU,MainWindowTitle`.
   - نسخ `~\Documents\picpos_*` (عدا `.db` إن أردنا الحجم فقط: `.db` يُسجَّل حجمه وأول 16 بايت، **ويجب ألا تكون `SQLite format 3`** لأنها مشفّرة) و`$env:TEMP\picpos_startup_log.txt` و`C:\Program Files\PicPos\picpos_startup_log.txt` إن وُجد، و`$env:APPDATA\PicPos\` كله إلى `C:\out\appdata\`.
   - `Select-String` على stdout والسجلات يبحث عن الأخطاء `FLUTTER_ERROR|PLATFORM_ERROR|Unhandled|Exception|FATAL|RECONCILE-FAIL|SQLCipher` (يُستعمل النمط نفسه في `rc1_release_clean_arabic_report.md:37`)، وعن الأسطر المتوقعة `Standalone mode — HTTP API server NOT started` و`[TRIAL]` و`[EDITION]` و`Post-seed verify OK` و`RECONCILE-OK`.
6. **فحص المنفذ:** `Get-NetTCPConnection -State Listen -OwningProcess <pid>`. **المتوقع في standalone: لا شيء على 8080** (`lib/main_desktop.dart:89-92`)، ويُسجَّل أي منفذ آخر يفتحه PicPos. فحص «الخادم يستمع» ممكن فقط في مسار «سيرفر رئيسي»، وهذا المسار يكتب إلى PG (`lib/presentation/screens/first_run/first_run_finish_server.dart:138`)، فهو خارج المرحلة A (انظر §4).
7. **حارس النسخة الواحدة:** تشغيل نسخة ثانية، ثم `Shot second_instance`. المتوقع شاشة «البرنامج يعمل بالفعل» (`rc1_release_clean_arabic_report.md:40`). تُنهى النسخة الثانية فقط بـ`Stop-Process` على PID الجديد.
8. **نقطة انتظار المالك (معالج الإعداد):**
   - يكتب السكربت `C:\out\WAITING_FOR_OWNER.txt` بقائمة §5-يدوي، ثم يدخل حلقة تلتقط `Shot wizard_<t>` كل 15 ثانية إلى أن يظهر `C:\out\flags\owner_done`.
   - المالك ينشئ هذا الملف **من المضيف** في `D:\qa\sandbox_clean\out\flags\`، والمجلد مشترك للكتابة، أو داخل الصندوق.
   - المهلة 30 دقيقة، وبعدها يكمل السكربت ويسجّل `owner_timeout`.
9. **الإغلاق النظيف (إعادة اختبار DEFECT-089):**
   - `CloseMainWindow()` ثم `Shot close_dialog` بعد 3 ثوانٍ. المتوقع حوار تأكيد حسب الإصلاح في `defects_register.md:739`.
   - ينتظر السكربت 60 ثانية حتى يؤكد المالك (أو حتى `flags\close_confirmed`)، ثم يسجّل `HasExited`. إن لم يُغلق → `Stop-Process`، والنتيجة FAIL لهذا البند.
10. **إعادة التشغيل:** تشغيل ثانٍ على البيانات نفسها، والمتوقع `RECONCILE-OK`، بلا شاشة `DbKeyBlockedApp`، ثم شاشة تسجيل الدخول (إن اكتمل المعالج) و`Shot relaunch`. بعدها إغلاق.
11. **إلغاء التنصيب:**
    - الأمر: `Start-Process -Wait 'C:\Program Files\PicPos\unins000.exe' '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/LOG="C:\out\uninstall.log"'` (اسم `unins000.exe` عرف Inno [مستنتج]).
    - التحقق: اختفى `C:\Program Files\PicPos` واختفى مفتاح Uninstall والاختصارات. **يبقى بالتصميم:** `Documents\picpos_unified.db` و`.keyinfo.json` والسجلات، لأن الـ`.iss` لا يحوي `[UninstallDelete]` [مقروء: لا يوجد قسم كهذا في `setup_picpos.iss`]، وتبقى مدخلات Credential Manager [مستنتج].
    - VC++ يبقى مثبتاً [مستنتج].
    - يُسجَّل `cmdkey /list` قبل الإلغاء وبعده.
12. **الختام:** `summary.json` (كل بند: PASS/FAIL/SKIP + دليل)، ثم `Stop-Transcript`، ثم `done.txt`. **لا يُغلق الصندوق تلقائياً**، لأن المالك قد يريد الفحص اليدوي.

**التقاط اللقطات من الخارج:** كل اللقطات تُكتب داخل `C:\out\shots`، وتظهر فوراً على المضيف في `D:\qa\sandbox_clean\out\shots` لأن المجلد مشترك. ولا داعي لالتقاط نافذة الصندوق من المضيف. احتياطياً، يستطيع المالك أخذ لقطة لنافذة Windows Sandbox من المضيف بـ`Win+Shift+S`.

---

## 4. ما يُؤتمت وما يحتاج المالك

| البند | آلي؟ | السبب |
|---|---|---|
| التنصيب الصامت، فحص الملفات وSQLCipher وVC++، خط الأساس، التشغيل، ظهور النافذة، السجلات، المنفذ، النسخة الثانية، اللقطات، إلغاء التنصيب | **آلي بالكامل** | Inno يدعم `/VERYSILENT` [مستنتج]، والباقي PowerShell |
| **معالج الإعداد داخل التطبيق** (6 خطوات لمسار standalone/HQ: mode ← company ← storage ← users ← prep ← review، حسب `lib/domain/models/first_run/first_run_steps.dart:26-49`) | **يدوي (المالك)** | النقر الآلي على نوافذ Flutter كان غير حاسم (`rc1_release_clean_arabic_report.md:40`)، ولا توجد طبقة UIA موثوقة مُعدّة [مستنتج]. لا ترخيص في المعالج (`first_run_steps.dart:3`) |
| تأكيد حوار الإغلاق (DEFECT-089) | يدوي، والإرسال آلي | الحوار يحتاج نقرة |
| **الكاميرا / QR** | لا يلزم | الإقران بكود يدوي، وQR مجرد أيقونة [مقروء عبر القارئ] |
| **معالج Inno التفاعلي** (الصور، RTL، صفحة النهاية «ابدأ إعداد النظام الآن»، `setup_picpos.iss:177-179,285-293`) | يدوي، تشغيل ثانٍ اختياري | يُختبر في صندوق جديد بلا `/VERYSILENT` ليرى المالك تجربة العميل الحقيقية |
| مسار «سيرفر رئيسي» + خادم LAN 8080 + حوار جدار الحماية | **خارج المرحلة A** | يتطلب PG (`first_run_finish_server.dart:138`)، والمكوّن يُنزَّل من الإنترنت ومثبّته تفاعلي (`setup_picpos.iss:380`). يمكن في المرحلة B بالشبكة، لكنه ثقيل (374MB) |
| مسار فرع/مرآة (يحتاج خادماً) | خارج النطاق | صندوق واحد فقط يعمل في وقت واحد [مستنتج]. والمضيف كخادم ممكن نظرياً عبر NAT، لكن ممنوع المساس بـPG 5432/5433 على المضيف (`full_gate_howto.md:15`) |

**قائمة المالك اليدوية** (تُكتب في `WAITING_FOR_OWNER.txt`):
1. النصوص العربية سليمة وغير معكوسة، والخط Cairo وليس بديلاً.
2. اختيار نمط «نسخة مستقلة».
3. بيانات منشأة تجريبية عربية.
4. التخزين: SQLite المحلي.
5. مستخدم + كلمة مرور جديدة.
6. الوصول إلى «المراجعة» ثم «إنهاء».
7. ظهور شاشة الدخول/الرئيسية.
8. شارة/رسالة «تجريبي» (الحدود 50/50/50، `build_picpos.bat:72-82`).
9. أخيراً: إنشاء `flags\owner_done`.

---

## 5. مخاطر خاصة بـSandbox

- **لا شيء يبقى بعد إغلاق الصندوق:** كل ما لم يُكتب إلى `C:\out` يضيع. لذلك يجمع السكربت السجلات قبل أي إغلاق. لا يمكن اختبار «ترقية من نسخة سابقة» عبر جلستين؛ تُختبر الترقية **في الجلسة نفسها** بتنصيب 3.9.1.276 ثم 3.9.2.x [مستنتج]، وهذا خارج هذه الخطة.
- **vGPU معطَّل:** Flutter على Windows يرسم عبر ANGLE/D3D11. بدون GPU يعمل غالباً على WARP البرمجي ببطء، وقد تظهر نافذة سوداء [مستنتج]. إن حدث هذا يُعاد بـ`<VGpu>Enable</VGpu>` ويُذكر ذلك في التقرير، لأنه ليس عيب تنصيب.
- **الحساب WDAGUtilityAccount** مسؤول، وغالباً بلا مطالبة UAC [مستنتج]. هذا يخفي مشكلة «مستخدم عادي + UAC»، فيُذكر قيداً. ولا يوجد OneDrive، فلا يُختبر تحذير مسار OneDrive (`lib/main.dart:289-298`).
- **SmartScreen:** الملف المنسوخ عبر المجلد المشترك لا يحمل MotW (Zone.Identifier) [مستنتج]، فلن يظهر تحذير SmartScreen في المرحلة A. **المرحلة A لا تثبت شيئاً عن SmartScreen.** لمحاكاته في B: `Set-Content -Stream Zone.Identifier` بـ`ZoneId=3` مع شبكة مفعّلة، لأن فحص سمعة SmartScreen سحابي [مستنتج].
- **Defender موجود** في الصندوق (`pf.txt`)، وقد يفحص `app.so` و`AclasSDK.dll` ويبطّئ أول تشغيل، أو يعزل ملفاً غير موقَّع [مستنتج]. يُسجَّل `Get-MpThreatDetection` في الختام.
- **العتاد:** لا منفذ تسلسلي/USB أو طابعة حرارية أو ميزان أو شاشة عميل HDMI [مستنتج]. هذه خارج نطاق «التنصيب النظيف». و`PrinterRedirection` معطَّل عمداً.
- **البطء:** أول إقلاع يُنشئ المخطط ويبذر البيانات (269 صلاحية…، `rc1_release_clean_arabic_report.md:38`). لذلك مهلات الانتظار سخية (120 ثانية للنافذة).
- **النسخة الواحدة:** لا يمكن تشغيل صندوقين معاً [مستنتج]، فلا اختبار جهازين.
- **LogonCommand** يعمل عند الدخول. ولو تعطّل السكربت لا يوجد إعادة محاولة، فالمسبار السابق نجح بأمر قصير فقط. يُنصح بتشغيل مسبار تمهيدي ثانٍ قصير يثبت ثلاثة أمور: `CopyFromScreen` ينجح، و`whoami /groups`، وحالة VC++ قبل التنصيب.
- **ملء الشاشة** (`lib/main_desktop.dart:38`) يغطي نافذة الصندوق. يستطيع المالك الخروج بـ`Ctrl+Alt+Break` لنافذة الصندوق [مستنتج].

---

## 6. قائمة التحقق النهائية لتقرير «التنصيب النظيف»

النجاح = كل البنود الإلزامية PASS بدليل في `out\`:

| # | البند | الإلزام | الدليل المتوقع |
|---|---|---|---|
| 1 | SHA-256 المثبّت = المعلَن، وحالة التوقيع مسجَّلة | إلزامي | `summary.json` |
| 2 | التنصيب الصامت بـexit 0 وبلا رسائل خطأ في `setup.log` | إلزامي | `setup.log` |
| 3 | VC++ ثُبّت تلقائياً إن كان غائباً، أو كُشف أنه موجود (حسب الخطوة 1)، بلا شبكة | إلزامي | `baseline_vc.txt` + `setup.log` |
| 4 | ملفات `Program Files\PicPos` تطابق البناء، و`sqlite3.dll` = SQLCipher | إلزامي | قائمة hash |
| 5 | النافذة ظهرت بعنوان `PicPos` خلال 120 ثانية، ولقطة تُظهر «إعداد النسخة 1 من 6» بعربية سليمة | إلزامي | `shots\*first_window*` |
| 6 | لا `FLUTTER_ERROR/Unhandled/FATAL/RECONCILE-FAIL` في stdout والسجلات، و`stderr` فارغ | إلزامي | `logs\` |
| 7 | القاعدة أُنشئت في Documents، وأول 16 بايت ليست `SQLite format 3`، و`.keyinfo.json` موجود | إلزامي | `db_header.txt` |
| 8 | `[TRIAL]` و`[EDITION]` مسجَّلان، والوضع standalone، ولا استماع على 8080 | إلزامي | سجل + `listen.txt` |
| 9 | حارس النسخة الواحدة يعمل | إلزامي | لقطة |
| 10 | المعالج اكتمل يدوياً إلى شاشة الدخول، والدخول بالمستخدم الجديد نجح | إلزامي (يدوي) | لقطات + ملاحظة المالك |
| 11 | الإغلاق النظيف: حوار ثم خروج العملية (DEFECT-089) | إلزامي | `close.txt` + لقطة |
| 12 | إعادة التشغيل تفتح القاعدة (`RECONCILE-OK`) بلا `DbKeyBlockedApp` | إلزامي | سجل |
| 13 | إلغاء التنصيب بـexit 0، و`Program Files` والمفتاح والاختصارات أُزيلت، والبيانات بقيت (سلوك موثَّق) | إلزامي | `uninstall.log` + `post_uninstall.txt` |
| 14 | تبعيات `AclasSDK.dll` تُحمَّل (`LoadLibrary` بلا خطأ 126) | مستحسَن | `aclas_load.txt` |
| 15 | معالج Inno التفاعلي بالعربية والصور وصفحة «عتبة» النهاية | مستحسَن (يدوي، صندوق ثانٍ) | لقطات |
| 16 | SmartScreen مع MotW (المرحلة B) | معلوماتي | لقطة |

لا يُقال «نجح التنصيب النظيف» إن كان أي بند إلزامي SKIP. وتُذكر صراحةً في التقرير القيود: حساب admin بلا UAC، بلا GPU، بلا OneDrive، بلا خادم LAN.

---

## 7. ما ينقص قبل التنفيذ

1. **قرار أي مثبّت يُختبر** (المالك/المنسّق):
   - (أ) **`PicPos-Setup-3.9.2.280.exe` الموجود** يُختبر فوراً بلا بناء. لكنه من 13/11، أي قبل قرار البناء التجريبي في 15/11 (`build_picpos.bat:72`) وقبل إصلاح DEFECT-089 على الأرجح [مستنتج من التواريخ]. لذلك يفشل البند 11 أو يكون بلا معنى.
   - (ب) **إعادة تحزيم مجلد Release الحالي (18/11) فقط** بـ`build_installer_picpos.bat`. لا يحتاج Flutter ولا القفل، فقط ISCC (موجود). لكن الـRelease أقدم من HEAD (22/11) ولا ضمان أنه ناتج `build_picpos.bat` إلا القرائن (SQLCipher 5,427,200، `logo.PNG` غائب، FlavorBuilds 18:16).
   - (ج) **بناء جديد من HEAD (موصى به للتقرير الرسمي):**
     ```
     cd D:\PICPOS-ERP
     & D:\qa\tools\flutter_serial.ps1 cmd /c build_picpos.bat      ← يحجز قفل Flutter
     set ALLOW_UNSIGNED=1 & build_installer_picpos.bat              ← بلا Flutter
     ```
     [مستنتج: صيغة تمرير `.bat` عبر `flutter_serial.ps1` لم أتحقق منها؛ في التقرير استُعمل `flutter_serial.ps1 flutter build ...` مباشرة (`rc1_release_clean_arabic_report.md:19`)، فيُراجع السكربت قبل الاستعمال.]
     - `build_picpos.bat` **يمسح `build\windows`** (`:68`)، ويعدّل `windows\runner\resources\app_icon.ico` المتعقَّب (`:60`)، ويشغّل `flutter test` لعزل العلامة (`:51`). هذا يمسّ الشجرة، فيلزم إذن.
     - **الزمن التقريبي:**
       - الانتظار على القفل متغيّر (كان 153 ثانية).
       - `flutter build windows --release` نفسه سُجّل بنحو 182.5–183.1 ثانية (`rc1_release_clean_arabic_report.md:19-20`). [مستنتج] بعد مسح `build\windows` قد يطول أكثر.
       - اختبار عزل العلامة وفحص الأصول يضيفان دقيقة إلى دقيقتين.
       - [مستنتج] ترجمة ISCC (`lzma2/max` على ~120MB) قد تستغرق 1–3 دقائق.
       - **الإجمالي ≈ 6–10 دقائق + انتظار القفل.**
     - `RELEASE=1` بلا توقيع يفشل عمداً (`build_installer_picpos.bat:84-87`)، فالبناء الداخلي يمرّر `ALLOW_UNSIGNED=1` ولا يضبط `RELEASE`.
     - ثم `tool\make_release_checksums.ps1` لـSHA (`docs/ops/WINDOWS-SIGNING.md:22`).
2. **ملفا المضيف:** `run_clean_install.ps1` و`expected.json` (قائمة ملفات Release وهاشاتها + SHA المثبّت)، ثم إنشاء `D:\qa\sandbox_clean\{in,out}`. لا يوجد أي منهما بعد.
3. **مسبار تمهيدي ثانٍ قصير** (≤ دقيقتين): حالة VC++، و`whoami /groups`، ولقطة `CopyFromScreen`، و`$PSVersionTable`. هذا يحسم المجاهيل قبل السكربت الطويل.
4. **التوقيع الرقمي:**
   - **ليس مطلوباً لاختبار التنصيب النظيف نفسه.** المرحلة A لا تُظهر SmartScreen أصلاً (بلا MotW).
   - **لكنه مطلوب للتسليم الفعلي:**
     - غير الموقَّع يُظهر للعميل «Windows protected your PC / ناشر غير معروف» ويحتاج «More info ← Run anyway» [مستنتج، ومتّسق مع `docs/ops/WINDOWS-SIGNING.md:8-9`].
     - قد يرفع احتمال عزل Defender [مستنتج].
     - يُظهر UAC «ناشر غير معروف» بدل `PicPos`، رغم `AppPublisher` (`setup_picpos.iss:44,122`) [مستنتج].
     - الشهادة الذاتية لا تزيل التحذير (`WINDOWS-SIGNING.md:9`). المطلوب OV/EV أو Azure Trusted Signing. وقرار «الشحن بلا توقيع» مسجَّل سابقاً (`docs/handoff/HANDOFF-CLOSING-SESSION.md:209`، حسب تقرير القارئ)، والتدقيق يعدّه FAIL (REL-002).
5. **تصحيح توثيق صغير يُبلَّغ ولا يُصلَح هنا:** تعليق `setup_picpos.iss:98-101` يقول إن PG مضمَّن، والكود `:104,:325-333` ينزّله. يجب إبلاغ من يكتب دليل العميل، لأن خيار «خادم PostgreSQL» يفشل بلا إنترنت.

---

### مراجع قرأتها بنفسي
- `installer/setup_picpos.iss` (كامل)
- `installer/preupgrade_backup.isi` (كامل)
- `build_installer_picpos.bat` (كامل)
- `build_picpos.bat` (كامل)
- `.agents/qa/full_gate_howto.md`
- `.agents/qa/rc1_release_clean_arabic_report.md:1-60`
- `.agents/qa/defects_register.md:729-739`
- `lib/main_desktop.dart:25-119`
- `docs/ops/WINDOWS-SIGNING.md`
- `D:\qa\sandbox_probe\probe.wsb` و`out\*`
- قوائم: مجلد Release، و`installer\`، و`FlavorBuilds\`، والخطوط داخل البندل، وتوقيع المثبّت 280، وgrep على `allowRuntimeFetching` و`8080` و`fetch_prereqs.ps1`

### نقلتها عن قارئَين ولم أعد قراءتها سطراً سطراً
- `lib/main.dart` (تسلسل الإقلاع، والسجلات `:973-998`)
- `db_paths` و`db_key_manager` و`connection_io`
- `first_run_steps` و`step_link`
- `windows/CMakeLists.txt` و`generated_plugins.cmake` والـmanifest
- `pubspec.yaml` بأرقام أسطره
- `HANDOFF-CLOSING-SESSION.md:209`
- نتيجة grep «لا netsh»

هذه موسومة [مقروء] في الجداول لأن مصدرها ملف:سطر محدد، لكن مراجعتها قبل التنفيذ تستحق دقائق.
