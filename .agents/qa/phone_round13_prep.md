# الجولة 13 — تجهيز جولة الهاتف الثانية (HONOR) — 2026-11-19

**الحالة: تجهيز فقط.** لم يُستعمل الهاتف: الأمر الوحيد عليه كان `adb devices -l` (قراءة)، ولم يُثبَّت شيء ولم تُغيَّر إعدادات ولم يُضف reverse. لا نتيجة اختبار هاتفي في هذه الوثيقة. HEAD المبني: `2c7ca77b5064786aba5ec43da6baa0871a5fa7e1`.

## ما جُهّز

| البند | الحالة والدليل |
|---|---|
| APK عادية (debug، `flutter build apk --debug --no-pub --target lib/main.dart` عبر `D:\qa\tools\flutter_serial.ps1`) للتطبيقات الأربعة | بُنيت من HEAD الحالي، `BUILD_EXIT=0` لكل منها، [السجل](<D:/qa/logs/phone_round13_build.log>)، [المجلد](<D:/qa/phone_round13/>) |
| SHA256 | في [SHA256SUMS.txt](<D:/qa/phone_round13/SHA256SUMS.txt>) وفي سجل البناء (مطابقان) |
| قاعدة المضيف `picpos_qa_phone13` على `127.0.0.1:55432` | أُنشئت فارغة ثم زُرعت بنفس بذرة الجولات السابقة (261 صنفاً، 100 وحدة لكل صنف بتكلفة 6، آجل بحد 25، خزن CASH/CLICK/BANK، مستخدمون cashier/advanced/manager/warehouse/admin): 0 فواتير، 0 ورديات، 0 أجهزة مقترنة |
| قاعدة السحابة/الإدارة `picpos_qa_phone13_admin` | نسخة `TEMPLATE` من `picpos_qa_phone13` بعد إيقاف مضيف البذر؛ مخطط `phone_cloud` يُنشأ عند تشغيل السحابة (وُجد في التجربة الجافة) |
| مفتاح الأوامر عن بُعد | `admin_remote_commands_enabled='true'` مضبوط صراحةً في `picpos_qa_phone13_admin` فقط (قاعدة المنفِّذ المكتبي). في `picpos_qa_phone13` لا مفتاح (الافتراضي مطفأ) |
| قيدا مسودة جديدان | في `picpos_qa_phone13_admin`: #2 `PHONE13 approve one JOD` و#3 `PHONE13 reject one JOD`، الحالة `draft`/`is_posted=f`، المنشئ cashier، متوازنان (مدين `111-00006` / دائن `4121`). [الدليل](<D:/qa/phone_round13/admin-seed.txt>) |
| بيانات 093 | لم يلزم زرع جديد: أي صنف سعره 10 يصلح؛ صلاحية `pos_discount` ممنوحة بحسب مصفوفة الأدوار لـ«كاشير متقدم» (`advanced`) و«مدير فرع» (`manager`) لا للكاشير الأساسي. الخصم يُختبر بطلب بيع فعلي من الهاتف لا بقيد؛ فسّرت عبارة «قيد بخصم سطر» هكذا |
| PG | كل الاتصالات على `55432` فقط؛ لم يُوقف الخادم ولا 5432/5433 |

### الملفات الجديدة (غير متعقبة، لا commit)
- [round13_prepare.ps1](<../../tool/phone_e2e/round13_prepare.ps1>) — يتحقق من القواعد، يشغّل مضيف LAN (TLS) والسحابة ومنفّذ المكتب، ويطبع المنافذ ورموز الإقران والبصمات وأوامر `adb reverse` (لا تُنفَّذ إلا بالمفتاح `-ApplyAdbReverse` بعد إشارة المالك).
- [round13_teardown.ps1](<../../tool/phone_e2e/round13_teardown.ps1>) — يُوقف المضيفين (ملفات stop ثم PID احتياطاً)، يزيل reverse، يعيد `font_scale=0.85` والتدوير `0/0` واللغة `en-EG` و`stay_on_while_plugged_in=0`، ويطبع قراءة التحقق. لا يوقف PG ولا يحذف قاعدة.
- [round13_pair_code.ps1](<../../tool/phone_e2e/round13_pair_code.ps1>) — رمز إقران LAN جديد (مضيف فقط).
- [round13_force_close.ps1](<../../tool/phone_e2e/round13_force_close.ps1>) + [round13_force_close_test.dart](<../../tool/phone_e2e/round13_force_close_test.dart>) — الإغلاق القسري من «سطح المكتب» لوردية الكاشير المفتوحة عبر `forceCloseShift` الإنتاجي بحساب `manager` (مستخدم DAO مباشرة وليس واجهة سطح المكتب).
- [round13_assert.sql](<../../tool/phone_e2e/round13_assert.sql>) — استعلامات أدلة للقراءة فقط (شُغّل على قاعدة فارغة فنجح تركيبه).
- [round13_admin_cloud.dart](<../../tool/phone_e2e/round13_admin_cloud.dart>)، [round13_admin_host_test.dart](<../../tool/phone_e2e/round13_admin_host_test.dart>)، [round13_admin_seed_test.dart](<../../tool/phone_e2e/round13_admin_seed_test.dart>).

**عن تصحيح سكربتات round12:** ملفا round12 مُتعقَّبان ويشيران لقاعدة/مجلد الجولة 12، فلم أعدّلهما؛ أنشأت نسخ round13 منهما بتبديل الأسماء. `round12_admin_host_test.dart` كان أصلاً يستدعي `AdminRemoteCommandsSwitch.setEnabled(db,true)`؛ في نسخة round13 صار الضبط صريحاً بالمفتاح `admin_remote_commands_enabled='true'` مع `expect` يفشل إن لم يثبت، والبذر المسبق يضبطه أيضاً. سكربت السحابة لا يحتاج المفتاح (يُضبط في المنفِّذ المكتبي).

### ما اختُبر فعلاً
- `flutter analyze` لملفات الاختبار الثلاثة (seed/host/force_close): بلا مشاكل. `round13_admin_cloud.dart` يعطي `uri_does_not_exist` لـ`picpos_cloud` عند تحليل جذر المشروع، وهو نفس سلوك نسخة round12؛ يُشغَّل بـ`dart --packages=server/.dart_tool/package_config.json` (وقد عمل فعلاً في التجربة الجافة). [سجل التحليل](<D:/qa/logs/phone_round13_analyze.log>).
- `round13_admin_seed_test.dart`: نجح (`All tests passed`)، [السجل](<D:/qa/logs/phone_round13_admin_seed.log>).
- **تجربة جافة** لـ`round13_prepare.ps1` بدون الهاتف: بدأ المضيف LAN والسحابة ومنفّذ المكتب، وطبع الرموز، وأُغلقت المنافذ 18443/18081 كلها (listeners)، ثم `round13_teardown.ps1 -SkipPhone` أوقفها؛ [المخرجات](<D:/qa/logs/phone_round13_prepare_dryrun.log>). كذلك نجح `round13_pair_code.ps1`. (رموز الإقران في هذا السجل استُهلكت/ستنتهي؛ سيولّد التشغيل الفعلي رموزاً جديدة.)
- في جلسة التجهيز `pwsh` غير موجود في PATH (Windows PowerShell 5.1)، فالسكربتات تعمل بأي منهما (تستعمل المفسّر الحالي). شغّلها بـ`powershell -NoProfile -ExecutionPolicy Bypass -File ...` أو `pwsh -File ...`.

### ما لم يُجهَّز / لم يُختبر
- لم يُنفَّذ أي شيء على الهاتف: التثبيت، reverse، الخط، IME، وجزء الهاتف من `round13_teardown.ps1` (لم يُجرَّب إطلاقاً؛ قراءة اللغة/إعادتها قد تتطلب إعدادات Android إن لم يقبل `settings put system system_locales`).
- `round13_force_close_test.dart` لم يُشغَّل (يحتاج وردية مفتوحة فعلية)؛ مسار 086 كله غير مثبت هاتفياً.
- لم يُشغَّل منفّذ المكتب مع هاتف حقيقي؛ الاقتران/الاعتماد غير مجرَّبين هذه الجولة.
- لم يُجرَّب وجود طابعة إيصال متصلة بالهاتف؛ «طباعة الإيصال» تعني فتح/معاينة الإيصال من التطبيق ما لم يتوفر جهاز طباعة.
- بناء `mobile_warehouse` و`mobile` و`mobile_admin` أنهى Gradle في 7–12 ث (تخزين مؤقت)، وكلها `BUILD_EXIT=0`؛ لم أفحص محتوى APK بعد البناء. بُنيت التطبيقات الأربعة من HEAD لكن شجرة العمل فيها تغييرات المالك غير المتعقبة (لا تمس التطبيقات المحمولة).

## أوامر الجولة بالترتيب (بعد إشارة المالك)

```powershell
cd D:\PICPOS-ERP
$adb='D:\dev-cache\android-sdk\platform-tools\adb.exe'; $s='A3SQUT5530001476'
# 0) خط الأساس للقراءة ثم التجهيز
& $adb devices -l
& $adb -s $s shell settings get system font_scale ; & $adb -s $s shell getprop persist.sys.locale   # الأصل: 0.85 و en-EG
# 1) المضيفون (طباعة الرموز) ثم reverse بإشارة المالك
powershell -NoProfile -ExecutionPolicy Bypass -File tool\phone_e2e\round13_prepare.ps1 -ApplyAdbReverse
# 2) تثبيت (الكاشير أولاً ثم الإدارة؛ المستودع/المندوب اختياريان في هذه الجولة)
foreach($a in 'mobile_pos','mobile_admin'){ & $adb -s $s install -r "D:\qa\phone_round13\$a-normal.apk" }
# 3) اختبار 1.3 (و stay_on=3 إن طلب المالك)
& $adb -s $s shell settings put system font_scale 1.3
& $adb -s $s shell settings put global stay_on_while_plugged_in 3
# ... الجولة ...
# النهاية
powershell -NoProfile -ExecutionPolicy Bypass -File tool\phone_e2e\round13_teardown.ps1
```

الحزم: `com.picpos.pos`، `com.picpos.admin` (`com.picpos.warehouse` و`com.picpos.picpos_van` غير لازمين لهذه الخطة). حدود الجولة: 100 دقيقة من أول استعمال للهاتف.

## خطة 100 دقيقة بالأولوية

| الدقائق | البند | التنفيذ والتحقق |
|---|---|---|
| 0–10 | الإعداد | الأوامر أعلاه؛ إقران الكاشير بالرمز المطبوع (`POS pair code`) ودخول `cashier / PhoneCash#2026` وفتح وردية برصيد 0 |
| 10–45 | **الدفع الفعلي + طباعة الإيصال** | بيع صنف سعره 10 لكل وسيلة وفحص الإيصال بعد كل واحدة: **نقد** (مستلم 20 ← باقي 10، ورفض مستلم أقل)، **بطاقة**، **Click** (يتطلب مرجعاً؛ جرّب رفض بلا مرجع)، **تحويل** (مرجع)، **مختلط** (نقد+بنك+Click)، **آجل** (بحساب `manager`/`PhoneMgr#2026` للعميل «عميل آجل Phone Credit»، حده 25؛ الكاشير الأساسي لا يملك `pos_payment_credit`). بعدها SQL: `psql -h 127.0.0.1 -p 55432 -U picpos_test -d picpos_qa_phone13 -f tool\phone_e2e\round13_assert.sql` (الخزن المستقبلة: CASH/CLICK/BANK، ذمم الآجل بلا حركة خزنة، اتزان القيود). أغلق الوردية بعد النهاية |
| 45–58 | بحث `إ` والتشكيل بـSwiftKey عند 1.3 | `إرز`/`إسعاف`: اضغط مطولاً على `ا` وجرّب اختيار `إ` من النافذة المنبثقة (في الجولة 12 ظهر `أ` فقط؛ إن تكرر فسجّل أنه حد لوحة لا منتج وجرّب `إ` من الصف الرمزي)، `ارز`/`أرز`/`قهوه`/`قهوة`/`حلوى`/`حلوي`، وبحث `معكرونة` ثم `مَعكرونة` المشكّلة إن وُجد مفتاح التشكيل (لم يثبت في الجولة 12). XML+لقطة لكل حالة |
| 58–73 | **إعادة اختبار 086** | (أ) cashier يفتح وردية جديدة (تأكد بـSQL أن لا وردية أخرى مفتوحة له) ← (ب) في التطبيق «إلغاء ربط هذا الجهاز» ← (ج) `round13_pair_code.ps1` وإقران برمز جديد ودخول cashier ← المتوقع بعد 2f3e99e8: رسالة إرشاد `recoveryState=previous_device` بدل «لا توجد وردية» (لا تغيير SQL) ← (د) إغلاق قسري من المكتب: `powershell -NoProfile -ExecutionPolicy Bypass -File tool\phone_e2e\round13_force_close.ps1 -ActualCash 0` (يطبع `ROUND13_FORCE_CLOSED`، وردية `closed`/`force_close`) ← (هـ) تحديث الوردية في الهاتف ثم **فتح وردية جديدة** ويجب أن تنجح؛ تحقق `shifts` و`lan_paired_devices.revoked` للجهاز القديم |
| 73–83 | **087 و092** على 1280×2800 + SwiftKey + 1.3 | شاشة البيع بلا لوحة: زر «معاينة السعر» كامل (الإصلاح يختصر التسمية في عرض ≤380dp وخط ≥1.2)؛ ثم لوحة البحث ظاهرة وكتابة `ارز`: يجب ظهور بطاقات النتائج وشريط الدفع فوق اللوحة (112/113 من الجولة 12 للمقارنة). لقطة+XML بدون/مع اللوحة |
| 83–93 | **اعتماد قيد من الإدارة (091)** | `pm clear com.picpos.admin` ثم الاقتران بـJSON الـQR المطبوع (يصلح 9 دقائق فقط؛ للتجديد `New-Item D:\qa\phone-tmp\round13_admin_real\issue` ثم اقرأ `host.json`) كما في الجولة 12 (لصق JSON عبر ملف و`adb shell sh`، لا `input text` المباشر)، دخول `admin / PhoneAdmin#2026` وPIN من 6 أرقام وتفعيل الموافقات؛ اعتمد `PHONE13 approve one JOD` وارفض `PHONE13 reject one JOD` بسبب `PHONE13 rejected`. ثم على `picpos_qa_phone13_admin`: `select id,status,is_posted,approved_by,rejected_by from journal_entries where description like 'PHONE13 %'` ← المتوقع **`status='posted'`** للمعتمد (091) و`rejected` للمرفوض، وصفا `remote_commands` بحالة `done`. الشاشة FLAG_SECURE فالمرجع XML |
| 93–98 | **093 خصم السطر** | بحساب `advanced / PhoneAdv#2026` (وردية جديدة): صنف سعره 10 كمية 5 وخصم سطر 5–10% عبر تطبيق الكاشير، معاينة ثم دفع نقدي. المتوقع قبول الفاتورة (لا 422 `totals_mismatch`)، وإجماليها = 50 − خصم السطر مرة واحدة فقط: تحقق بقسم الفواتير/البنود في `round13_assert.sql` (حقل `discount` في `sales_invoice_items` ومجموع الفاتورة والقيد) |
| 98–100 | الإنهاء | `round13_teardown.ps1` وقراءة التحقق (reverse فارغة، 0.85، 0/0، en-EG، stay_on=0) |

## ملاحظات تشغيلية
- بيانات الدخول (QA فقط): cashier/`PhoneCash#2026`، advanced/`PhoneAdv#2026`، manager/`PhoneMgr#2026`، admin/`PhoneAdmin#2026`. `pos_price_edit` لـadmin فقط.
- الهاتف يصل المضيف عبر `adb reverse` فقط (18443 للـLAN، 18081 للسحابة)؛ لا إضافة للهاتف إلى أي شيء حي.
- قفل Flutter العام: `round13_prepare.ps1` يمسكه أثناء بناء كل مضيف ويفلته عند جاهزيته؛ `round13_force_close.ps1` يمر بالقفل أيضاً.
- لا تعدّلات في `lib/` أو `mobile*/` أو `packages/` أو `server/` أو pubspec/Drift، ولا commit/push؛ ملفات المالك غير المتعقبة لم تُمس.
