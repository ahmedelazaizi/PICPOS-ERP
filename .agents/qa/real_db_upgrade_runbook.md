# سجل تشغيل: ترقية نسخة قاعدة المالك الحقيقية على بيئة معزولة

> **المرجع:** [real_db_upgrade_test_plan.md](<real_db_upgrade_test_plan.md>) (خطة المراجِع الخارجي). هذا السجل **يحدّثه** بعد أن تبيّن أن النسخة المسلَّمة (`picpos_unified.db`، 30/10/2026) **مشفّرة SQLCipher بمفتاح rawV2** ومعها `keyinfo.json` فيه `recoveryEnvelope`. لذلك **لا حاجة** لأداة تحويل «نص صريح ← مشفّر» (القسم ب-5 من الخطة) لهذه النسخة. باقي أقسام الخطة (ثوابت القبول ج-2 والمخاطر د) سارية.
> **حالة التنفيذ:** الأدوات مكتوبة ومُختبرة على **قاعدة تجريبية مشفّرة بالمخطط الحقيقي v200** تحت `D:\qa\owner_db_test\` فقط. **لم تُفتح ولا قُرئت أي قاعدة أو سجل من مجلد المالك** في الجلسة التي كتبت هذه الأدوات، ولم يُشغَّل `prepare_isolated_copy.ps1` على مجلد المالك بعد. **لم يُجرَّب** التشغيل على بيانات المالك الحقيقية ولا إقلاع `PicPos.exe` (البناء الحالي أقدم من الكود، انظر الخطوة 1).

## الأدوات (كلها في [tool/owner_db](<../../tool/owner_db>))

| الملف | الدور |
|---|---|
| [prepare_isolated_copy.ps1](<../../tool/owner_db/prepare_isolated_copy.ps1>) | نسخ قراءة-فقط من مجلد المالك إلى `D:\qa\owner_db_copy\<stamp>\{original,work}` مع SHA-256 قبل/بعد وmanifest |
| [seed_lab_key.ps1](<../../tool/owner_db/seed_lab_key.ps1>) + `.dart` | يفكّ المفتاح الخام من رمز الاسترداد ويضعه في `work\support\secure_storage.json` (معمل فقط) |
| [measure_baseline.ps1](<../../tool/owner_db/measure_baseline.ps1>) + `.dart` | قياس الثوابت إلى JSON (قراءة فقط) و`-VerifyOnly` للتحقق من المفتاح |
| [compare_baselines.ps1](<../../tool/owner_db/compare_baselines.ps1>) | مقارنة قبل/بعد: ALLOWED / REVIEW / VIOLATION |
| [run_isolated_app.ps1](<../../tool/owner_db/run_isolated_app.ps1>) | غلاف إقلاع `PicPos.exe` على `work` مع رفض كل حالة عزل ناقص |
| [owner_db_key.dart](<../../tool/owner_db/owner_db_key.dart>) | مشترك: حل المفتاح، وحارس المسار (`D:\qa\` فقط، لا `original` ولا Documents/Downloads) |
| [owner_db_tools_test.dart](<../../test/tool/owner_db_tools_test.dart>) | اختبار مطابقة الاستعلامات للمخطط الحقيقي + مولّد قواعد تجريبية مشفّرة |

## كيف يُفكّ المفتاح (من الكود، لا من التخمين)

- مفتاح `rawV2` = 64 hex، يُخزَّن في التخزين الآمن باسمين: `db_key_v2__picpos_unified.db` و`db_key_v2_shadow__picpos_unified.db` ([db_key_names.dart](<../../lib/services/db_key_names.dart>)).
- `keyinfo.json` يحمل `recoveryEnvelope`: `AES-256-GCM(KEK, rawKey)` حيث `KEK = Argon2id(رمز الاسترداد، salt)`. رمز الاسترداد **32 حرفاً Base32 بمجموعات `XXXX-XXXX-…`** (160 بت)، وليس «كلمة مرور قاعدة» ([db_key_recovery.dart](<../../lib/services/db_key_recovery.dart>)). فكّه يعطي المفتاح الخام، وتُطابَق بصمته (`fingerprint`، المتوقّع للمالك `076fc83fba24d1d0`) مع `keyinfo.json` قبل أي فتح ([db_key_manager.dart](<../../lib/services/db_key_manager.dart>) `recoverWithCode`).
- لذلك صيغة متغير البيئة لهذه الأدوات: **`QA_SQLCIPHER_KEY='recovery:<رمز الاسترداد>'`** (أو `raw:<64 hex>` إن أعطاه المالك). الصيغة `pass:<…>` تُجرَّب حرفياً أولاً (للتصدير المحمول `PortableExport`)، وإن كان نصها بشكل رمز استرداد ويوجد غلاف تُجرَّب كفكّ للغلاف أيضاً. أي خطأ في الرمز أو المفتاح ينتهي برمز خروج 2 ولا يكتب شيئاً.
- المفتاح لا يُطبع ولا يُكتب في أي سجل أو JSON (اختُبر بالبحث في ناتج القياس). يظهر فقط `fingerprint` (غير سرّي، موجود أصلاً في `keyinfo.json`).
- **في وضع العزل** (`PICPOS_DATA_DIR`) التخزين الآمن = الملف `<work>\support\secure_storage.json` بنص عادي ([data_dir_plugins.dart](<../../lib/core/config/data_dir_plugins.dart>))، فمفتاح تخزين ويندوز الحقيقي للمالك **غير مرئي ولا يُقرأ**. يوضع المفتاح هناك بإحدى طريقتين: `seed_lab_key.ps1` (المفتاح من متغير بيئة)، أو إدخال رمز الاسترداد يدوياً في شاشة الحجب `keyMissing` التي ستظهر لأن التخزين المعزول فارغ و`keyinfo` يقول إن القاعدة مرحَّلة (المسار `recoverWithCode` يكتب الفتحتين في ملف المعمل نفسه).

## الخطوات بالترتيب

كل أوامر flutter/dart تُشغَّل عبر `D:\qa\tools\flutter_serial.ps1` (لا تُقتل الأوامر الطويلة). **لا تُدرَج عبارة الاسترداد في أي ملف أو سجل أو سطر أوامر:** تُضبط في جلسة PowerShell وقت التشغيل فقط (`$env:QA_SQLCIPHER_KEY = 'recovery:…'`) وتُمسح في الآخر (`Remove-Item Env:\QA_SQLCIPHER_KEY`).

0. **تحضير:** أغلق PicPos وUralCash (`Get-Process PicPos,UralCash` فارغ). تأكد أن `PICPOS_DATA_DIR` غير مضبوط دائماً: `[Environment]::GetEnvironmentVariable('PICPOS_DATA_DIR','User')` وَ `'Machine'` فارغان (لا `setx` أبداً؛ الغلاف يرفض إن وُجد).
1. **إعادة بناء Release (يجريها المالك أو يأذن بها).** عند كتابة هذا السجل: `FlavorBuilds\PicPos\PicPos.exe` مؤرخ 18/11/2026 18:13 وأقدم من آخر تعديل على `lib\data\database\database.dart` (18/11 22:16 على القرص، وآخر commit له `2f3e99e8` في 19/11 04:21). الغلاف يرفض الإقلاع على بناء أقدم ولا يبني بنفسه. الأمر: `build_picpos.bat` ثم سجّل `git rev-parse HEAD`. البناء تجريبي افتراضياً بحدود 50/50/50 (الفتح والترقية لا يتأثران؛ إنشاء مستندات جديدة يُرفض)، ولاختبار وظيفي بعد الترقية يلزم `set PICPOS_FULL_BUILD=1` بقرار المالك.
2. **النسخ المعزول** (هذا الأمر الوحيد الذي يلمس مجلد المالك، قراءة فقط، دون فتح أي قاعدة):
   ```powershell
   powershell -NoProfile -File tool\owner_db\prepare_isolated_copy.ps1 -DryRun            # قائمة الملفات المختارة فقط
   powershell -NoProfile -File tool\owner_db\prepare_isolated_copy.ps1                    # النسخ الفعلي
   ```
   ينسخ `picpos_unified.db` و`-wal` و`-shm` و`.keyinfo.json` معاً، ونسخة `backups` بتاريخ 2026-10-30 ونسخ `backups\pre-upgrade` الأحدث (تاريخ يُستخرج من الأسماء وتُنبَّه إن لم يكن 2026-11-11). لا يُنسخ `*.lock` ولا السجلات النصية. النتيجة: `original\` (للقراءة فقط، مرجع)، `work\` (قابل للكتابة)، `manifest.json`، `SHA256SUMS.txt`. يرفض الهدف داخل Documents أو داخل المصدر أو عبر junction أو خارج `D:\qa\` أو موجود مسبقاً. إن اختلفت البصمات (مصدر قبل ≠ نسخة ≠ مصدر بعد) يخرج برمز 3 ولا يُعتمد المجلد.
3. **التحقق من المفتاح** (تحقق أن المفتاح المفكوك يفتح نسخة work):
   ```powershell
   $env:QA_SQLCIPHER_KEY = 'recovery:<رمز الاسترداد>'
   $w = 'D:\qa\owner_db_copy\<stamp>\work'
   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\measure_baseline.ps1 -DbFile "$w\picpos_unified.db" -VerifyOnly
   ```
   المتوقع: `KEY OK: source=recovery fingerprint=076fc83fba24d1d0 … user_version=<N>`. `N` هو إصدار المخطط الأصلي (قيمته غير معروفة حتى هذه الخطوة).
4. **قياس «قبل»** (على نسخة مؤقتة من work تُحذف بعد القياس؛ ملف work لا يتغيّر ويتحقق الناتج من ذلك بالبصمة):
   ```powershell
   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\measure_baseline.ps1 -DbFile "$w\picpos_unified.db" -OutFile "D:\qa\owner_db_copy\<stamp>\measure\before.json" -Label before
   ```
   راجع `before.json`: `pragmas.user_version`، `integrity_ok`، `foreign_key_check.total` (قيمة الأساس؛ المقارنة بالجديد فقط)، `journal.unbalancedEntries` (أي قيد غير متوازن في الأصل يُسجَّل كخط أساس).
5. **وضع المفتاح في التخزين المعزول** (أو تخطَّ هذه الخطوة وأدخل الرمز في شاشة الحجب):
   ```powershell
   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\seed_lab_key.ps1 -WorkDir $w
   ```
6. **افصل الشبكة** (كابل/Wi-Fi) ثم الإقلاع المعزول:
   ```powershell
   powershell -NoProfile -File tool\owner_db\run_isolated_app.ps1 -WorkDir $w -DryRun                 # كل الفحوص بلا إقلاع
   powershell -NoProfile -File tool\owner_db\run_isolated_app.ps1 -WorkDir $w -ConfirmOffline -WaitForExit
   ```
   أثناء التشغيل: **إغلاق نظيف من واجهة التطبيق**، وتجنّب التصدير إلى سطح المكتب والطباعة وربط PostgreSQL والاستعادة. بعد الإقلاع يفحص الغلاف ظهور `support\shared_preferences.json` أو سجل داخل `work`، ويقارن أسماء/أحجام/تواريخ ملفات `picpos_*` وَ`uralcash_*` وَ`*.keyinfo.json` في جذر Documents قبل/بعد (بلا قراءة محتوى). أي تغيّر أو غياب دليل = رمز 3 وتوقّف.
7. **قياس «بعد» والمقارنة:**
   ```powershell
   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\measure_baseline.ps1 -DbFile "$w\picpos_unified.db" -OutFile "D:\qa\owner_db_copy\<stamp>\measure\after.json" -Label after
   powershell -NoProfile -File tool\owner_db\compare_baselines.ps1 -Before D:\qa\owner_db_copy\<stamp>\measure\before.json -After D:\qa\owner_db_copy\<stamp>\measure\after.json -ExpectedUserVersionAfter 200 -ShowAllowed -ReportFile D:\qa\owner_db_copy\<stamp>\measure\compare.json
   ```
   (`-ExpectedUserVersionAfter` = إصدار المخطط في البناء المختبَر: 200 اليوم، أو 201 بعد دمجه.) الخروج 0 = لا مخالفات. كل `REVIEW` يُفسَّر سطراً سطراً في التقرير (انظر «التصنيف» أدناه).
8. **نسخة ما قبل الترحيل:** تُنشأ تلقائياً في `work\backups\picpos_unified.db_backup_premigration_<ts>.db`. انسخها إلى مجلد مخبري جديد تحت `D:\qa\owner_db_copy\<stamp>\premig\` مع `keyinfo.json` (يمكن نسخ `picpos_unified.db.keyinfo.json` من work بالاسم المناسب)، وقِسها بالأداة نفسها؛ يجب أن تطابق `before.json` بلا فروق (`ExpectedUserVersionAfter` = الإصدار الأصلي).
9. **إعادة الإقلاع (R3):** شغّل الخطوة 6 مرة ثانية على work نفسها: يجب ألا تظهر نسخة premigration جديدة، وقياس ثالث يطابق `after.json` تماماً.
10. **سلامة المرجع:** تحقق أن `original\` لم يتغيّر: قارن `Get-FileHash -Algorithm SHA256` لكل ملف بـ`SHA256SUMS.txt`. وإن شئت، أعد حساب بصمة المصدر نفسه في مجلد المالك ضد `manifest.json` (`sha256SourceBefore`).
11. **تنظيف:** احذف `work\support\secure_storage.json` (فيه المفتاح الخام بنص عادي) وأي نسخة مؤقتة `.measure_tmp_*`/`.seed_tmp_*` إن بقيت بعد انقطاع، وامسح `$env:QA_SQLCIPHER_KEY`. **لا شيء من `D:\qa\owner_db_copy` يُعاد إلى Documents أو إلى جهاز المالك الحي.**

اختيارياً بعد النجاح: R6 (فتح قاعدة 201 ببناء 200 ← `DatabaseTooNewException` دون تغيير)، وR7 (قتل العملية أثناء الترقية بعد ظهور نسخة premigration ثم إعادة الإقلاع)، كما في ج-4 من الخطة.

## التصنيف في compare_baselines (يطابق ج-2)

- **VIOLATION:** أي فرق في الفواتير/القيود/الخزن/الأطراف/المخزون/الورديات/الحجوزات (عدد، `MAX(id)`، مجاميع، بصمة صفوف I10)، مدين/دائن أي حساب (I4)، قيد غير متوازن أو سطر يتيم جديد، تكرار فاتورة أو `global_id` جديد، تغيّر `integrity_hash`، `integrity_check ≠ ok`، مخالفات `foreign_key_check` جديدة، `cipher_integrity_check` غير صفر، تراجع `sqlite_sequence`، حذف جدول/عمود أساسي، `user_version` بعد الترقية ≠ المتوقع.
- **ALLOWED:** جداول/أعمدة/فهارس/مشغّلات جديدة، مفاتيح `settings` جديدة، ملء `global_id` الناقص، تغيّر `user_version` للمتوقع، انخفاض مخالفات FK.
- **REVIEW:** تغيّر `accounts.balance` المخزَّن (يُقبل إن طابق إعادة الاحتساب من السطور؛ ينبغي أن يتزامن مع ثبات `dr/cr` لكل حساب)، تغيّر قيمة إعداد (بصمة فقط)، تغيّر عدد صفوف جداول غير أساسية (`role_permissions` يُتوقَّع أن ينقص لصلاحيات الحجوزات في 201)، فهارس/مشغّلات محذوفة، حساب جديد من إصلاح بدء التشغيل.
- لا يُغطّي: تحويل نصوص التاريخ وملء `stock_movements.unit_cost` (أعمدة التواريخ والتكلفة خارج بصمات I10 عمداً)، والتجزئة الجديدة لـPIN (ليست في الـJSON).

## ما أحتاجه من المالك

1. **عبارة الاسترداد** (رمز `recoveryEnvelope`، 32 حرفاً بمجموعات `XXXX-`) تُمرَّر **وقت التشغيل فقط** في متغير بيئة جلسة الاختبار، لا في ملف ولا رسالة محفوظة. **بديل:** تشغيل التطبيق المعزول وإدخال الرمز بنفسه في شاشة الحجب. **لا أوصي** باستخراج المفتاح من تخزين ويندوز الآمن الحقيقي؛ لا أداة له ولا حاجة إليه ما دام الرمز متاحاً. إن ضاع الرمز وبقي الجهاز الأصلي فالطريق «تصدير نسخة محمولة بعبارة» من إعدادات PicPos ثم `pass:`، وهذا قرار منك ويحتاج التطبيق الحي.
2. **إعادة بناء Release** (`build_picpos.bat`) أو إذنك بتشغيله، وقرار نوع البناء: التجريبي (يكفي للترقية والقياس) أم `PICPOS_FULL_BUILD=1` (لتجربة إنشاء مستندات بعدها).
3. **موعد الاختبار:** نافذة 1–2 ساعة والتطبيق الحي مغلق على الجهاز، وموافقتك على **فصل الشبكة** أثناء الإقلاع المعزول.
4. **تأكيد** أن بيانات `picpos_unified.db` (30/10/2026) هي ما يجب أن يرثه البناء الجديد، وهل كان الجهاز خادماً/عميلاً (`network_mode`) أو على PostgreSQL، لأن ذلك يحدد خطورة أي إقلاع خاطئ دون `PICPOS_DATA_DIR`.
5. إذنك الصريح بتشغيل `prepare_isolated_copy.ps1` على مجلد `C:\Users\Dell\Downloads\New folder (2)` (قراءة فقط).

## المخاطر والحدود

- **تشغيل `PicPos.exe` دون `PICPOS_DATA_DIR`** يكتب في Documents و`%APPDATA%` وتخزين ويندوز الحقيقيين ويبدأ تنصيبة جديدة بجوار بيانات المالك. لذلك لا يُشغَّل إلا بالغلاف. لا تُطلقه من الاختصار أو قائمة ابدأ أو النقر المزدوج.
- **الشبكة:** إعداد `network_mode` محفوظ داخل القاعدة وقد يفتح منفذاً (8080) أو يزامن مع خادم/جهاز حقيقي. الغلاف يشترط `-ConfirmOffline` لكنه لا يتحقق من الشبكة فعلياً: الفصل مسؤولية المنفّذ.
- **أثر معملي لا عيب ترقية:** `InvoiceIntegrityService` يولّد سراً جديداً في التخزين المعزول، فتحقق التوقيع للفواتير الموقّعة بالسر الأصلي قد يفشل داخل المعمل؛ المقارنة تتم على نص `integrity_hash` المخزَّن لا على نتيجة التحقق.
- **المفتاح الخام في المعمل بنص عادي** في `secure_storage.json` (والمعمل `D:\qa` خارج المستودع). تنظيف الخطوة 11 إلزامي، ولا يُنسخ المجلد خارج الجهاز.
- **فتح WAL:** الإقلاع الحقيقي على `work` يدمج `-wal` في الملف عند الإغلاق (ويغيّر بصمته). هذا متوقع؛ المرجع الثابت هو `original\` والقياس المنطقي لا بصمة الملف. أداة القياس نفسها تعمل على نسخة مؤقتة ولا تغيّر work.
- **`with_sqlcipher.ps1`** يبدّل `sqlite3.dll` مؤقتاً داخل `.dart_tool` ثم يستعيده: لا تشغّل أمرين منه معاً (استعمل `flutter_serial.ps1`)، ويتطلب شجرة مبنية مرة واحدة على الأقل (`build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll` موجود هنا).
- **قاعدة من نوع نصٍّ صريح لم تعد محتملة** لهذه النسخة، لكن أثر المنتج على أي عميل بقاعدة نصية قديمة (حجب بلا مسار تحويل) يبقى قراراً منفصلاً (د-3ب في الخطة).
- **حد المقارنة:** الأداة تقيس ثوابت محاسبية وجردية عامة. أي منطق جديد في 200/201 يعدّل بيانات خارجها (إعادة ترحيل تلقائي، تطبيع تواريخ) يظهر كـREVIEW ويحتاج حكماً بشرياً.

## ما اختُبر وما لم يُختبر (حتى كتابة هذا السجل)

اختُبر (على قاعدة تجريبية مشفّرة بمخطط AppDatabase الحقيقي v200 ومفتاح/رمز استرداد عشوائيين، تحت `D:\qa\owner_db_test\`):

- `flutter test test/tool/owner_db_tools_test.dart` تحت `with_sqlcipher.ps1`: نجح (اختبارا مطابقة الاستعلامات وبناء القواعد التجريبية). `dart analyze tool/owner_db test/tool/owner_db_tools_test.dart` بلا ملاحظات.
- `prepare_isolated_copy.ps1`: رفض الهدف داخل Documents وداخل المصدر وخارج `D:\qa\` ومصدراً غائباً؛ نجح `-DryRun` والنسخ على مجلد «مالك» مصطنع (أربع بصمات متساوية، `original` للقراءة فقط، المصدر دون تغيير، لا نسخ لـ`*.lock` ولا للسجلات).
- فكّ `recoveryEnvelope` الحقيقي (Argon2id) وفتح نسخة work بالمفتاح المفكوك (`KEY OK`)، ورفض رمز خاطئ ومفتاح خام خاطئ وعبارة خاطئة (خروج 2)، ورفض مسار `original` أو خارج `D:\qa\` (خروج 3)، ورفض غياب المفتاح.
- `measure_baseline`: JSON كامل، ملف work بلا تغيّر بالبصمة، لا أسماء أطراف ولا مفاتيح في الناتج، لا ملفات مؤقتة متبقية، رفض الكتابة فوق ناتج موجود.
- `compare_baselines.ps1`: before≡before = PASS؛ فرق مسموح (جدول/عمود/فهرس/إعداد + user_version 201) = PASS؛ فروق مفتعلة (رصيد طرف وسطر قيد وفاتورة) = 20 VIOLATION وخروج 1؛ `user_version` غير المتوقع = VIOLATION. (اختُبر على Windows PowerShell 5.1 فقط.)
- `run_isolated_app.ps1`: رفض الأصل (`original`) والمسار النسبي والخارج عن المعمل والمجلد بلا قاعدة و`-RequireKey` بلا فتحة مفتاح ودون `-ConfirmOffline`؛ **رفض `PicPos.exe` الحالي لأنه أقدم من `database.dart`**؛ وإقلاع بديل (`.cmd` وهمي) أثبت وصول `PICPOS_DATA_DIR` للعملية الابنة دون تغيير بيئة الجلسة الأم، وكشف الدليل ومقارنة Documents.
- `seed_lab_key.ps1`: يكتب الفتحتين فقط بعد إثبات أن المفتاح يفتح النسخة، ويرفض `pass:` والرمز الخاطئ ومجلد `original` دون إنشاء الملف.

**لم يُختبر:** أي شيء على بيانات المالك الحقيقية؛ إقلاع `PicPos.exe` الحقيقي معزولاً (البناء قديم) وبالتالي أن التطبيق الفعلي يلتزم العزل (مستنتج من قراءة `data_dir.dart` و`main.dart` والاختبار الساكن `data_dir_guard_test`، لا من تجربة)؛ قياس قاعدة يعيش جزء من بياناتها في `-wal` فقط (النسخ يشمل `-wal/-shm` لكن لم أبنِ قاعدة WAL حقيقية مفتوحة لاختباره)؛ رفض `PICPOS_DATA_DIR` المضبوط على مستوى المستخدم/الجهاز (الفحص موجود في الكود، لم أغيّر متغيرات النظام لاختباره)؛ مجموع ما يقيسه `compare_baselines` على قاعدة حقيقية كبيرة (حدّ `20000` مدخل لكل خريطة فرعية، وما زاد يُقارَن ببصمة التجزئة فقط).

## سجل التنفيذ الفعلي: تهيئة النسخة ومفتاحها وbaseline (20261120-063449، بلا أسرار)

- **التخزين الحقيقي على Windows (من الكود وpubspec.lock):** `flutter_secure_storage 9.2.4` + `flutter_secure_storage_windows 3.1.2`؛ لا Credential Manager. ملف DPAPI واحد (نطاق المستخدم، بلا entropy) `%APPDATA%\PicPos\PicPos\flutter_secure_storage.dat` (الشركة/المنتج `PicPos`/`PicPos` افتراضياً من windows/CMakeLists.txt) يحوي JSON، منه `db_key_v2__picpos_unified.db` و`db_key_v2_shadow__picpos_unified.db` (64 hex). البصمة = أول 8 بايت من `HMAC-SHA256(key=بايتات المفتاح، "picpos-dbkey-fp-v1")`.
- **لماذا PowerShell/DPAPI مباشر لا حزمة Dart:** `load()` في حزمة Windows يحذف `flutter_secure_storage.dat` إن فشل فكّه ومسار backward-compat قد يكتب، فلا يضمن «قراءة فقط». الأداة تقرأ البايتات بـ`FileAccess.Read` وتفكّ `ProtectedData.Unprotect(CurrentUser)` ولا تكتب في التخزين: [extract_lab_key.ps1](<../../tool/owner_db/extract_lab_key.ps1>) (يقبل `-WorkDir` تحت `D:\qa\owner_db_copy\<stamp>\work` فقط و`-KeyInfo` و`-ExpectedFingerprint`)، واختبارها الذاتي [test_extract_lab_key.ps1](<../../tool/owner_db/test_extract_lab_key.ps1>) (مخزن DPAPI وهمي ومفتاح عشوائي: 20/20 PASS، بحث عن المفتاح في المخرجات، رفض المسارات، عدم تطابق البصمة والمفتاح المفقود بلا كتابة).
- **النسخ:** `prepare_isolated_copy.ps1` على `C:\Users\Dell\Downloads\New folder (2)` → `D:\qa\owner_db_copy\20261120-063449\{original,work}`؛ 46 ملفاً، SHA-256 مصدر قبل = نسخة = مصدر بعد = work.
- **الاستخراج:** `EXTRACT OK: fingerprint=076fc83fba24d1d0` (تطابق `keyinfo.json` وَ`-ExpectedFingerprint`؛ الفتحتان موجودتان وصحيحتان). ملف التخزين الحقيقي لم يتغيّر (SHA-256 وLastWriteTime قبل/بعد). كُتب المفتاح فقط في `work\support\secure_storage.json`؛ بحث نصي في `.agents` و`tool` و`test` و`D:\qa\tools` وناتج القياس لم يجده إلا هناك.
- **التحقق (`measure_baseline.ps1 -VerifyOnly` على work، المفتاح عبر `QA_SQLCIPHER_KEY` داخل العملية فقط):** `KEY OK: source=raw fingerprint=076fc83fba24d1d0 cipher_version=4.10.0 user_version=196`.
- **baseline قبل الترقية:** `D:\qa\owner_db_copy\20261120-063449\baseline_before.json`: `user_version=196 integrity_ok=true fk_violations=0 warnings=0`. SHA-256: `baseline_before.json` = `08862bab4a657efa193c531bc7122ba0d50a1c3a3467a286984bbbde16ed4009`.
- **بصمات work بعد القياس (= original):** `picpos_unified.db` `9152744cbeff0368907bfbb936f5ce45387d0be57ee45ff592655bcdd9c0e422`؛ `-wal` `773784ed19ff9d10bf0bc5a754f4a0cc1b2221d7ef14cb56af0e11257ec202b0`؛ `.keyinfo.json` `494304be9460e491b693b2b310ffd509a336a250323ce8decdf0d69d169f0884`.
- **ملاحظة:** نسخ `pre-upgrade` اختيرت بالأحدث تاريخ كتابة (2026-10-30) وليس 2026-11-11 كما توقّعت الخطة (الأسماء تحمل تواريخ 06–11/11)؛ للمراجعة. لم يُشغَّل `PicPos.exe` ولا ترقية. **بقي `work\support\secure_storage.json` (فيه المفتاح بنص عادي) حتى انتهاء الاختبار، ويُحذف وفق الخطوة 11.**

## سجل التنفيذ الفعلي: ترقية headless 196→200 على نسخ جديدة (2026-11-20، بلا بيانات شخصية)

**الأدوات الجديدة** (في [tool/owner_db](<../../tool/owner_db>)): [run_upgrade_headless.ps1](<../../tool/owner_db/run_upgrade_headless.ps1>) (منسّق بإجراءات منفصلة: `Fingerprint` `Prepare` `Upgrade` `Rewind` `Measure` `Premig` `Compare` `Kill`) + [run_upgrade_headless_test.dart](<../../tool/owner_db/run_upgrade_headless_test.dart>) (يعمل بـ`flutter test` تحت `with_sqlcipher.ps1` مع `--dart-define=APP_BRAND=picpos --dart-define=APP_FLAVOR=unified`؛ بدونهما يكون الافتراضي `uralcash` فيرفض الاختبار) + [inspect_readonly.ps1](<../../tool/owner_db/inspect_readonly.ps1>)/`.dart` (SELECT فقط على نسخة مؤقتة، لتحليل الفروق).

**المسار المُحاكى** (من `lib/main.dart:287-316` و`connection_io.dart` و`database.dart`): `installDataDirPluginRedirects()` ← `checkDatabaseKeyGate()` ← `AppDatabase()` (الـsingleton الحقيقي) ← أول استعلام يفتح `LazyDatabase`: `resolveDatabaseKey` ثم `PRAGMA key` ثم `MigrationStrategy` (`runOnUpgrade` مع النسخة الإلزامية قبل الترحيل، ثم `beforeOpen`=`runBeforeOpen` بما فيه `repairApprovedDraftJournalStatus` والبذور وإصلاحات أغراض الحسابات وربط حسابات التحويل) ← انتظار المرحلة المؤجلة 6 (`autoBackupOnStartup`، فحوص السلامة) ← إغلاق. **لا يُشغَّل:** `claimDbInstance`، `InvoiceIntegrityService`، `initTrialMode`، `NetworkService.reconcileWithDb`، خادم HTTP، أي واجهة.

**العزل (قُرئ من الكود وفُحص وقت التشغيل):** `PICPOS_DATA_DIR` يُحوِّل `DataDir.documents/support/roamingAppData` (كل مسارات القاعدة وkeyinfo والنسخ والسجلات)؛ و`installDataDirPluginRedirects` يضع `FileSecureStoragePlatform` و`FileSharedPreferencesStore` على ملفات `<dir>\support\*.json`. الاختبار **يفشل قبل أي لمس** إن: لم يُضبط المتغير، أو كان خارج `D:\qa\owner_db_copy\` أو بلا `\runs\` أو فيه `original`/`documents`/`downloads`، أو لم يُحوَّل التخزين الآمن أو SharedPreferences، أو خرج أي مسار من `resolvedLocations()` عن المجلد، أو لم يكن اسم الملف `picpos_unified.db`. تحت `flutter test` لا توجد إضافات أصلية، لكن حزمتا Windows لـ`flutter_secure_storage` و`path_provider` تعملان بـFFI، لذلك الحارس إلزامي لا تجميلي. المفتاح لا يُقرأ في الاختبار: يحمّله مسار التطبيق (`SecureStorageSecretStore` ← الملف المعزول، الفتحة الأساسية). **لم يُستخدم** تخزين ويندوز الحقيقي (لقطة الملفات قبل/بعد: `picpos*`/`uralcash*`/`*keyinfo*` في جذر Documents، ومجلد `%APPDATA%\PicPos` (ملفان موجودان: التخزين الآمن الحقيقي وSharedPreferences، حجماً وتاريخاً) و`%APPDATA%\UralCash` (غير موجود)، ومجلد المصدر عند المالك: 121 سطراً بين الثلاثة، متطابقة قبل/بعد دون أي فرق). مرشّح المفتاح القديم المشتق من معرّف الجهاز يُحاوَل نظرياً بعد الفتحتين، ولم يُحتَج إليه (الفتحة الأساسية فتحت القاعدة).

**الاختلاف الجوهري عن الإقلاع الحقيقي:** لا واجهة ولا خدمات ما بعد `AppDatabase()` (انظر «لا يُشغَّل» أعلاه)؛ ويُنتظَر انتهاء المرحلة 6 صراحة (في التطبيق تعمل بعد ظهور الواجهة).

**النتائج** (كلها على نسخ جديدة من `original`، تحت `D:\qa\owner_db_copy\20261120-063449\results\`):

| التشغيل | النتيجة |
|---|---|
| work2 / run1 (196→200) | نجح: `user_version=200`، `integrity_check=ok`، `foreign_key_check`=0، بلا استثناء هجرة. فتح+هجرة+`beforeOpen` **2.2 ثانية** (النسخة الإلزامية بعد 0.74 ثانية من بدء العملية)، المرحلة 6 انتهت في 2.4 ثانية |
| قياس `after_run1` مقابل `baseline_before` | **VIOLATION=1، REVIEW=19، ALLOWED=22** (التحليل أدناه) |
| نسخة ما قبل الترحيل (`premigration`) | قياسها = `baseline_before` بلا أي فرق (`user_version=196`): PASS |
| work2 / run2 (التشغيل الثاني على النتيجة نفسها) | نجح بلا هجرة جديدة (لا `premigration` جديدة)، 1.2 ثانية؛ مقارنة `after_run2` مقابل `after_run1`: **صفر فروق** (PASS) ⇒ متساوية القوة |
| work3 / قتل أثناء الهجرة | قُتلت عملية `flutter_tester` (تحقق من الاسم أولاً) بعد 300ms من ظهور رسالة النسخة الإلزامية: `user_version` ما زال 196، الفروق عن الأساس **9 ALLOWED و0 VIOLATION/REVIEW** (خطوات هجرة جزئية)؛ إعادة التشغيل أكملت الهجرة (2.1 ثانية) و`integrity_check=ok` و`fk=0`؛ مقارنتها بـ`after_run1`: **صفر فروق**. أُنشئت نسخة `premigration` ثانية من الحالة الجزئية (2.83MB) إلى جانب النظيفة الأولى (2.66MB): ينبغي ألا يُعتمد على الأحدث للتراجع بعد انقطاع |
| work3b / قتل بعد 750ms | `user_version=196` أيضاً (13 ALLOWED، 0 غيرها)؛ الاستئناف نجح وطابق `after_run1` بلا فروق |
| work4 / إعادة تشغيل فوق بيانات مرحَّلة | بعد `run1` أُرجع `user_version` إلى 196 بأداة الاختبار (حالة صناعية، لا مسار تطبيق) ثم أُعيد الإقلاع: نجح (1.8 ثانية، `safe-skip` متوقع «duplicate column name» في v197) وطابق `after_run1` بلا فروق |

**الأحجام والزمن (وصف عام):** قاعدة المصدر 2,666,496 بايت + `-wal` 238,992 بايت. بعد الترقية والإغلاق: 2,875,392 بايت و**لا `-wal`** (يُدمج ويُحذف عند الإغلاق النظيف)؛ وأثناء التشغيل قبل الإغلاق: 2,752,512 + `-wal` 2,064,152 بايت (نمو الـWAL بسبب إنشاء 276 مشغِّل ختم مزامنة وعدة جداول). نسخة `premigration` 2,662,400 بايت. زمن الهجرة ثانيتان تقريباً لهذا الحجم.

**تحليل الفروق (before→after_run1):**
- **VIOLATION واحد: `globalIds/accounts/nullCount 180→181`.** حسابات جديدة بعد الإقلاع 6 (خمسة منها بـ`global_id`)؛ حساب «بضاعة بالطريق» (1138) أنشأه `ensureStagedTransferAccounts` عبر `_acct` بلا `global_id`. لا أسطر قيد عليها (0) ولا رصيد. **مسجَّل DEFECT-095 (S4) للقائد، لا إصلاح**. ليس تغيراً في ثوابت المال.
- **REVIEW:** `accounts` +6 (ومعه `sqlite_sequence`)، `account_mappings` +4 (53→57) مع إعادة ربط `goods_in_transit` من 1134 إلى 1138 وحذف ثلاثة أغراض متقاعدة وربط أغراض الولاء/النصف مصنّع، `permissions` +8 (262→270) و`role_permissions` +29 (460→489)، وتغيّر بصمة `role_grant_matrix_fingerprint`، وست حسابات جديدة في ميزان المراجعة (بلا حركة). كلها متوقعة من إصلاحات بدء التشغيل ومزامنة الصلاحيات. تحويل نوعَي 4211/4212 إلى `contra_revenue` ظاهر في سجل الإقلاع (لا يقيسه الأداة).
- **ALLOWED:** `user_version` 196→200، 4 جداول M1 جديدة + `remote_commands` + `product_locations`، أعمدة جديدة في 11 جدولاً، 4 فهارس، 276 مشغِّلاً، مفتاح إعداد جديد.
- **لا أي تغيّر** في الفواتير/القيود/الخزن/الأطراف/المخزون/الورديات/الحجوزات (عدداً ومجاميع وبصمات)، ولا في مدين/دائن أي حساب. **لا خطأ حرجاً.**

**تحذير تغطية مهم:** نسخة المالك هذه **شبه فارغة من المعاملات**: فواتير البيع/الشراء 0، القيود 0، الأصناف 0، حركات المخزون 0، الدفعات 0، الورديات 0؛ فيها 4 خزن و5 أطراف فقط. لذلك ثباتات القيود/الفواتير/المخزون **ثابتة بلا معاملات تُهاجَر** (نجاحها حقيقي لكن ضعيف الدلالة)؛ إصلاحات الفواتير (`repairAllMissingInvoiceJEs` مسح 0) لم تُجرَّب على بيانات. تُجرَّب الهجرة على بيانات معاملات حقيقية فقط بنسخة أخرى للمالك.

**ما لم يتحقق:** إقلاع `PicPos.exe` أو أي واجهة؛ مسار `claimDbInstance`/`InvoiceIntegrityService`/`initTrialMode`/الشبكة؛ ترقية 200→201؛ القتل أثناء خطوة قتل موزّعة بدقة (القتلان وقعا داخل `onUpgrade` قبل ختم الإصدار، لا داخل `beforeOpen`)؛ قاعدة فيها معاملات؛ اختبار على PowerShell 7 (نُفّذ على Windows PowerShell 5.1).

**التنظيف:** حُذفت `runs\work2` و`work2_premig` و`work3` و`work3b` و`work4` (فيها نسخ من ملف المفتاح)؛ بقيت `work` الأولى وفيها `secure_storage.json` (يحذفه القائد) و`original` (بصمات 46 ملفاً متطابقة مع `SHA256SUMS.txt` قبل وبعد، وكل ملفات `work` مطابقة أيضاً) ونتائج JSON/السجلات. بحث نصي عن المفتاح في `results` و`tool` و`.agents` و`test`: 0 تطابقاً. لا عملية `PicPos`/`flutter_tester` متبقية ولا `.plain-bak` متبقٍ.