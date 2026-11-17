# أتمتة جولات الهاتف

هذه اختبارات QA وليست نسخة للاستخدام اليومي. لم يُستخدم الهاتف أثناء تطويرها؛ كان محجوزاً لإثبات `DEFECT-078`. لا تعتبر نجاح اختبارات المضيف إثباتاً لعمل لوحة مفاتيح Android أو الجهاز الحقيقي.

## النطاق

- [cashier_journeys.dart](<mobile_pos/integration_test/support/cashier_journeys.dart>): اقتران TLS من الواجهة، دخول `cashier`، فتح وردية برصيد صفر، بحث `Phone QA Milk` وإضافته، معاينة، دفع `cash` و`card` و`click` و`transfer` و`mixed`، وفحص إيصال مقبول على الخادم بصيغة `B1-T<id>-POS-n` وإجمالي 10. المختلط: نقد 4 وClick بقيمة 6. يجرب Click والتحويل والمختلط دون مرجع، ويتحقق من الرفض ثم يدخل المرجع.
- `return`: يعود إلى شاشة الدخول ويسجل `manager`، ثم يرجع كامل كمية فاتورة النقد التي أنشأها نفس التشغيل. لا تُرفع صلاحيات `cashier` ولا تُتجاوز موافقة المدير برمز مزيف.
- `arabic`: بحث `ارز`، `اسعاف`، `معكرونة`، `قهوه عربيه`، `حلوى`، `عبوة 123` في الأسماء الحقيقية المزروعة، مع توقع النتائج البديلة وعدم ظهور `Phone QA Milk` كاقتراح غير متعلق.
- [warehouse_smoke.dart](<mobile_warehouse/integration_test/support/warehouse_smoke.dart>): اقتران، دخول `warehouse`، إنشاء PIN محلي، تحقق نطاق المخازن الثلاثة، وبحث باركود `6221234567890` عن `Phone QA Milk`. لا ينشئ مستندات مخزنية.
- [van_smoke.dart](<mobile/integration_test/support/van_smoke.dart>): اقتران cloud، دخول PIN، خط اليوم، مخزون ماء/خبز، فتح عميل وبحث عربي وإضافة ماء للسلة. لا يحفظ فاتورة؛ بيانات cloud التجريبية ليست كتالوج الكاشير.
- [assert_auto.ps1](<tool/phone_e2e/assert_auto.ps1>): استعلامات قراءة فقط لعدد المبيعات وطريقة الدفع والإجمالي، صيغة الترقيم، المراجع، الكمية والتكلفة المجمدة، قيد لكل بيع واتزان القيود وCOGS، تقسيم المختلط، وقيد المرتجع العكسي. نطاق المبيعات هو `id > AfterInvoiceId` المسجل قبل الجولة. فحص المستودع/المندوب وحده يفحص اسم قاعدة QA فقط؛ لا يدّعي إثبات حركة مخزون أو بيع لم يحدث.

تستخدم التطبيقات شجرة الواجهات الحقيقية وعميل الشبكة الحقيقي على الجهاز، لكن بمخازن `MemorySecretStore` / `MemoryLocalStore` معزولة، لا `main()` الخاص بالتطبيق. لا تُقرأ إقرانات المستخدم أو سلاله وقواعده المحلية ولا تُمسح. لذلك لا تغطي هذه الجولة تشفير SQLCipher أو Keystore أو الاستعادة بعد قتل العملية أو المزامنة الخلفية.

## التشغيل بعد تحرير الهاتف

يلزم Flutter SDK الموجود بالمضيف، Android SDK و`adb`، و`tar.exe`، وعميل PostgreSQL. جميع أوامر Flutter تمر عبر `D:\qa\tools\flutter_serial.ps1`؛ القفل قد ينتظر عملاً آخر. لا تتجاوز القفل ولا توقف عملية تخص عاملاً آخر.

يجب على مالك بيئة QA توفير قاعدة `picpos_qa_phoneauto` مسبقاً لحساب `picpos_test` بكلمة `picpos_test_only` على `127.0.0.1:55432`. محاولة التطوير الفعلية أعادت `FATAL: database "picpos_qa_phoneauto" does not exist`؛ لم تُنشأ قاعدة بالاتصال بقاعدة أخرى. لا تتصل بـ`5432` أو `5433`. المشغّل لا ينشئ أو يحذف أو يعيد ضبط قاعدة.

من جذر المشروع، **بعد موافقة المالك على أن الهاتف أصبح متاحاً**:

```powershell
& .\tool\phone_e2e\run_on_device.ps1 -Serial A3SQUT5530001476 -Journeys cash,card,click,transfer,mixed,return,arabic,warehouse -DeviceAvailable
```

يُبنى APK اختبار واحد لكل تطبيق مختار، ويثبت مرة واحدة، ثم تُنفذ الخطوات داخل Flutter دون رحلة adb لكل نقرة. يبدأ مضيف LAN بعد البناء، لأن المضيف الطويل نفسه يحتفظ بالقفل. مضيف الجولة يستعمل بذور [serve_phone_test.dart](<test/phone_e2e/serve_phone_test.dart>) وخادم TLS الحقيقي على `18443`؛ لا يوجد خادم مبيعات وهمي على الجهاز.

للتشغيل التالي على نفس قاعدة LAN المزروعة، أضف `-ResumeHost`. لا تعِد الزرع فوقها. كل اقتران جديد يحصل على طرفية جديدة، لكن الوردية السابقة تبقى مفتوحة في QA؛ لا يُنفذ إغلاق وردية أو حذف بيانات تلقائياً. إذا رفض الخادم فتح وردية بسبب حالة سابقة، سجل الرفض وعالج حالة QA صراحة بدلاً من إسقاط مخططها.

المندوب مستقل لأن cloud وLAN يتنافسان على نفس القفل:

```powershell
& .\tool\phone_e2e\run_on_device.ps1 -Serial A3SQUT5530001476 -Journeys van -DeviceAvailable
```

يشغّل ذلك [cloud_host.dart](<tool/phone_e2e/cloud_host.dart>) بقاعدة `picpos_qa_phoneauto` فقط، داخل schema `phone_cloud` وعلى `18080`، مع PIN تجريبي `1234`. المستودع PINه `314159`، والكاشير يستخدم `PhoneCash#2026`، والمرتجع `PhoneMgr#2026`، والمستودع `PhoneWh#2026xx`، كما في بذور الجولات السابقة. بيانات cloud التجريبية لا تستخدم المستخدم `vanrep` في مضيف LAN.

للبناء فقط، دون أي adb أو اتصال قاعدة:

```powershell
& .\tool\phone_e2e\run_on_device.ps1 -Serial reserved -Journeys cash,warehouse -BuildOnly
& .\tool\phone_e2e\run_on_device.ps1 -Serial reserved -Journeys van -BuildOnly
```

يمكن استعمال `-SkipBuild` لإعادة APK الاختبار المبني بالفعل، وليس APK التطبيق العادي. `-HostJson` اختياري لمضيف LAN جارٍ يستهدف القاعدة نفسها ويدعم ملفات `kind` و`issue`؛ لا يستعمله المندوب. لا يُوقف المشغّل مضيفاً خارجياً. لا تبدأ مضيفاً طويل العمر بالقفل ثم تطلب بناء جديداً: سينتظر البناء انتهاء المضيف.

**تنبيه التثبيت:** APK الاختبار يحل محل الملف التنفيذي للتطبيق نفسه بواسطة `install -r`، دون مسح بياناته. بعد الانتهاء أعد تثبيت APK التطبيق العادي الموثوق بنفس التوقيع؛ لا تفتح نسخة الاختبار للاستخدام اليومي. المشغّل لا يخمّن APK استعادة ولا يزيل التطبيق.

## الأدلة والحكم

المجلد الافتراضي `D:\qa\phone_auto\<timestamp>_<id>` يحتوي سجل البناء والتثبيت، بصمة SHA256 للـAPK، إعداد التشغيل، سجل المضيف ومعرّف عمليته، ومجلد كل تطبيق مع `results.json` و`done.json` وصور PNG مرقمة ونصوص الشاشة، و`sql.jsonl` و`logcat.txt` و`summary.json`. تُطبع طاولة `PASS`/`FAIL`، ويخرج المشغّل بـ`1` عند فشل أو غياب رحلة مطلوبة. لا تعني رسالة اكتمال adb نجاح الاختبار؛ يلزم نجاح نتائج الرحلات و`frameworkPassed` وفحوص SQL.

الصور من `OffsetLayer.toImage`، مقتبسة من طريقة [visual_harness.dart](<integration_test/support/visual_harness.dart>)، وليست `takeScreenshot` التي تحتاج تهيئة خاصة على Android ولا تعمل بالطريقة نفسها على Windows. الصور تشمل Flutter فقط، لا IME أو شريط النظام أو إشعارات التطبيقات الأخرى. غياب صورة لا يُحوّل الاختبار إلى نجاح. استخراج cache عبر `run-as` وtar يتطلب APK debug قابل التصحيح، وسياسة الجهاز الفعلية لم تُثبت بعد.

يضيف المشغّل reverse للمنفذ المطلوب فقط إن لم يكن موجوداً ويزيل ما أضافه فقط. لا يستخدم `--remove-all`، ولا يمسح logcat أو بيانات التطبيق أو لغة الهاتف أو إعداداته. يُرسل ملف إيقاف إلى المضيف الذي بدأه، ويسجل PID في الأدلة إذا بقي ينتظر القفل. تحفظ القاعدة لفحص النتائج. لا تشغّل جولتين بالتوازي على القاعدة أو الهاتف نفسيهما.

مهلة الخطوة في Dart هي 25 ثانية، ومهلة الاختبار الكامل للكاشير 12 دقيقة؛ مهلة الانتظار الافتراضية للمشغّل 900 ثانية لكل تطبيق/إقلاع مضيف. هذه حدود انتظار وليست قياسات أداء. مدة الجولة على الهاتف **غير مقاسة**؛ البناء الأول وانتظار القفل خارج سرعة النقرات. راجع `milliseconds` في نتائج أول تشغيل موثّق لتحديد المدة المتوقعة عملياً.

## أدوات الجولة اليدوية

[ui.ps1](<tool/phone_e2e/ui.ps1>) لا ينفذ adb عند تحميله. بعد تحرير الهاتف:

```powershell
. .\tool\phone_e2e\ui.ps1
Initialize-PhoneUi -Serial A3SQUT5530001476 -DeviceAvailable
Tap-Ui -Value 'الدفع'
Tap-Ui -Value 'وصف الزر' -By content-desc
Tap-Ui -Value 'package:id/name' -By resource-id
Wait-UiText -Text 'تأكيد الدفع' -TimeoutSeconds 15
Scroll-UiUntilVisible -Value 'النص المطلوب' -X 600 -FromY 1800 -ToY 700
Save-UiScreenshot -Name payment
$marker = New-PhoneLogMarker
Save-PhoneLogTail -Marker $marker
Assert-Sql -Query 'SELECT current_database()' -Expected 'picpos_qa_phoneauto'
```

المحددات مطابقة حرفية افتراضياً، و`-Contains` متاح للنقر والانتظار. `-Index` يميز النص المتكرر. cache شجرة UI مدته 750ms، ويلغى بعد النقر/التمرير/الإدخال؛ عند غياب الهدف يعاد التفريغ مرة واحدة، ولا يعاد النقر الناجح تلقائياً لتجنب تكرار البيع. اضبط إحداثيات التمرير لحجم الشاشة لا إحداثيات لوحة المفاتيح. إذا لم يعرض Flutter النص عبر accessibility فلن يخمّن المساعد مكانه؛ استعمل رحلة Flutter أو افحص صورة وXML.

### العربية وAndroid 17

لا يوجد إثبات جديد على Android 17 في هذه المهمة، ولا ادعاء بأن `cmd clipboard` أو أمر `uiautomator dump` يملكان واجهة موثوقة لإدخال العربية. التفريغ يقرأ الشجرة ولا ينفذ `ACTION_SET_TEXT`. مسار [AOSP InputShellCommand](<https://raw.githubusercontent.com/aosp-mirror/platform_frameworks_base/master/services/core/java/com/android/server/input/InputShellCommand.java>) يحول النص عبر `KeyCharacterMap` إلى ضغطات، لذلك لا نعتمد `adb shell input text` للعربية.

المسار اليدوي المنفذ هو `Set-UiArabicText`: يرسل UTF-8 Base64 بواسطة `ADB_INPUT_B64` إلى `com.android.adbkeyboard` **فقط إذا كان** `com.android.adbkeyboard/.AdbIME` هو IME المختار أصلاً. يجب على المالك تثبيت/اختيار نسخة موثوقة بعد المراجعة؛ المساعد لا يثبت لوحة ولا يغيرها. وثائق [ADBKeyboard](<https://github.com/senzhk/ADBKeyBoard>) تذكر `v2.5-dev` بإصلاح Android 16؛ هذا ليس ضمان Android 17. الدالة تدخل النص في الحقل المركّز ولا تمسح النص القديم، ونجاح broadcast وحده لا يثبت وصوله: تحقق من UI أو لقطة بعدها.

إذا لم توجد ADBKeyboard تتوقف الدالة برسالة صريحة. البديل المتاح دون clipboard هو `tester.enterText` داخل رحلات Flutter، لا تخمين مواضع SwiftKey ولا الادعاء باختبار IME الحقيقي. عدم فتح لوحة المفاتيح، تباين التركيب/التشكيل والاقتراحات، وسلوك focus بعد ظهور IME تبقى اختبارات يدوية إلزامية، خصوصاً `DEFECT-078`.

## فحوص المضيف

من جذر المشروع، PowerShell دون هاتف أو PostgreSQL:

```powershell
& .\tool\phone_e2e\self_test.ps1
```

لإعادة التحقق دفعة واحدة من الجذر، يشغّل [check_host.ps1](<tool/phone_e2e/check_host.ps1>) حل الاعتماديات والتحليل واختبار widget في كل حزمة، ثم يحلل مضيف QA الجديد؛ ويسجل الصور عند نجاح الوصول إلى خطواتها:

```powershell
& .\tool\phone_e2e\check_host.ps1
```

أو من مجلد كل حزمة، عبر القفل:

```powershell
# mobile_pos
& D:\qa\tools\flutter_serial.ps1 flutter test ../tool/phone_e2e/host_cashier_test.dart --no-pub --reporter expanded
& D:\qa\tools\flutter_serial.ps1 flutter analyze --no-pub
# mobile_warehouse
& D:\qa\tools\flutter_serial.ps1 flutter test ../tool/phone_e2e/host_warehouse_test.dart --no-pub --reporter expanded
& D:\qa\tools\flutter_serial.ps1 flutter analyze --no-pub
# mobile
& D:\qa\tools\flutter_serial.ps1 flutter test ../tool/phone_e2e/host_van_test.dart --no-pub --reporter expanded
& D:\qa\tools\flutter_serial.ps1 flutter analyze --no-pub
```

إذا لم تُحل الاعتماديات بعد إضافة SDK dependency، نفّذ `flutter pub get` عبر القفل أولاً. أضيف `integration_test: sdk: flutter` إلى الحزم الثلاث بعد التأكد أنه لم يكن معلناً. لم يُعدل `pubspec.yaml` الرئيسي ولا أي Drift table ولا شُغّل `build_runner`. ملفات الاختبارات المضيفة خارج `integration_test/` عمداً كي لا يعتبرها Flutter اختبارات تحتاج جهازاً؛ وهي تستورد **نفس** منطق الرحلات، مع استبدال الشبكة الخارجية فقط ومخازن الذاكرة الحقيقية. لا توجد منصة Windows لهذه الحزم، لذا `flutter test integration_test -d windows` غير قابل للتطبيق دون إضافة منصة غير مأذون بها.

## نتائج التحقق في هذه المهمة

انتظرت أول محاولة widget نحو 4346 ثانية للقفل العام. لا تدخل هذه المدة في قياس سرعة الرحلات.

| الفحص الفعلي | النتيجة |
|---|---|
| `self_test.ps1` | 24 فحصاً نجحت: حدود adb/psql وهمية، واستخراج tar فعلي ومقارنة bytes، ورفض رمز اقتران قديم أو JSON ناقص؛ صفر أمر جهاز أو قاعدة |
| PowerShell parser | ملفات الأتمتة التسعة نجحت صياغياً؛ وثلاث حالات رفض للمشغّل نجحت دون جهاز |
| `dart format --output=none --set-exit-if-changed` | الملفات الجديدة الأحد عشر نجحت، دون تغيير بعد التنسيق |
| `flutter analyze --no-pub integration_test` في `mobile_pos` | نجح: `No issues found!`؛ [السجل](<D:/qa/logs/phoneauto_mobile_pos_journeys_analyze.log>) |
| widget المندوب، بنفس منطق الرحلة | نجح؛ إعادة التشغيل النهائية مع خطوط Cairo وMaterialIcons نجحت في نحو 3 ثوانٍ، مع صور root-layer فعلية؛ [السجل](<D:/qa/logs/phoneauto_host_van_final.log>) |
| APK اختبار المندوب | نجح `flutter build apk --debug --target integration_test/phone_auto_test.dart --dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false`؛ Gradle 68.1 ثانية، دون تثبيت أو جهاز؛ [السجل](<D:/qa/phone_auto/buildcheck_van/van-build.log>) |
| widget الكاشير وبناء APK الكاشير | فشلا في كود منتج متزامن، قبل تنفيذ الرحلة: `The getter 'retry' isn't defined for the type 'ProductScanFeed'` عند [product_scanner_page.dart:113](<mobile_pos/lib/scan/product_scanner_page.dart#L113>)؛ لم يُعدل هذا الكود؛ [سجل widget](<D:/qa/logs/phoneauto_host_cashier.log>) |
| تحليل الحزم الثلاث كاملاً | أُجري وأعاد `1`؛ توجد تحذيرات `unused_import` في اختبارات scanner المتزامنة، وخطأ الكاشير السابق. ملاحظتا braces في ملف الاختبار الجديد صُححتا، وأعيد تحليل رحلة الكاشير بنجاح. لم تُصلح ملفات الغير؛ [الكاشير](<D:/qa/logs/phoneauto_pos_analyze_final.log>)، [المستودع](<D:/qa/logs/phoneauto_wh_analyze.log>)، [المندوب](<D:/qa/logs/phoneauto_van_checks/mobile-analyze.log>) |
| widget المستودع | نجحت الإعادة النهائية في نحو ثانيتين مع صورتَي الرئيسية والبحث وفحص PIN المُعدّ؛ [السجل](<D:/qa/logs/phoneauto_host_warehouse_final.log>). أوقفت محاولة سابقة عالقة في تحقق PIN مباشر مكرر خارج ضخ widget؛ أزيل ذلك التحقق الزائد فقط |
| `flutter analyze --no-pub integration_test` في `mobile_warehouse` | نجح: `No issues found!`؛ [السجل](<D:/qa/logs/phoneauto_mobile_warehouse_journeys_analyze.log>) |
| تحليل مجلد integration_test للمندوب، وphone_driver.dart، وserve_phoneauto_test.dart | لم يكتمل: انتظر القفل العام مجدداً؛ أُلغيت مهام الانتظار قبل موعد التقرير. ليس نجاحاً ولا فشل تحليل مصدر؛ أعد الأوامر الموجّهة نفسها حين يتاح القفل |
| SQL حقيقي / تشغيل الهاتف | غير منفذين: قاعدة QA غير موجودة والهاتف محجوز؛ probe القاعدة أعاد `psql [exit code: 2]` لا نجاحاً |

لم يُبنَ APK المستودع في محاولة LAN المجمّعة لأنها توقفت عند فشل بناء الكاشير. لقطات المضيف **ليست** إثبات جهاز: [سلة المندوب](<D:/qa/logs/phoneauto_van_shots_final/003_van_sale_cart.png>)، [بحث المستودع](<D:/qa/logs/phoneauto_wh_shots_final/002_warehouse_lookup.png>). استُخدمت مخازن الذاكرة على المضيف أيضاً، دون منصة أو قناة Keystore/SQLCipher وهمية.

أُزيلت فقط إضافات lockfiles التي ولّدتها أوامر حل الاعتماديات الخاصة بهذه المهمة، بعد مقارنة الفرق؛ بقي تعديل SDK dependency المصرح به في `pubspec.yaml` للحزم الثلاث. تُعاد توليد lockfiles محلياً مع `flutter pub get`. تغييرات المالك السابقة والمتزامنة في شاشات البيع والماسح وتقارير QA واختبارات scanner بقيت كما هي.

## ما يبقى يدوياً

IME الحقيقي وفتح/إخفاء لوحة المفاتيح والتشكيل والاختيار؛ الكاميرا وصلاحياتها والماسح الفيزيائي؛ الطباعة الفعلية والبلوتوث ودرج النقد؛ airplane mode وفقد الشبكة الحقيقي وإعادة الاتصال؛ GPS وصلاحيات الموقع؛ تغيير الاتجاه وحجم الخط مع IME؛ قتل العملية واستعادة التخزين المشفر؛ تثبيت/استعادة APK العادي. صور Flutter والحدود الوهمية لا تثبت أياً من ذلك.

## الجولة 9 — حالة إثبات التشغيل على الجهاز (2026-11-17)

- لم يثبت التشغيل السابق على الهاتف: الأثر `D:\qa\phone_auto\20261116_224846_48f6a0\inspection\001_current.png` يبقى Splash، ولا توجد `results.json`/`done.json` أو host request. `logcat.txt` يذكر أن marker لم يعد موجوداً في ring buffer، ولذلك لا يكفي لتحديد crash.
- مسار `run_on_device.ps1` حالياً يشغّل integration APK يدوياً عبر `am start` بدلاً من إبقاء Flutter integration-test runner على الجهاز أثناء الاختبار. هذا لا يوفر اتصال driver الذي يحتاجه `testWidgets`؛ فتصميم التشغيل يحتاج تصحيحاً قبل عدّ الرحلات أو الأزمنة.
- لم تُسجل أزمنة رحلات حقيقية بعد. لا تعِد استخدام قاعدة `picpos_qa_phoneauto`؛ ينبغي أن يكون أي تشغيل جديد على قاعدة الجولة الجديدة `picpos_qa_phone9`، بعد تحديث guards/options داخل الأدوات المسموح بها.
- في الجولة الحالية لم تُشغّل رحلة أو فحص Flutter؛ كل حالات الدفع/المرتجع/البحث/المستودع/الفان/التجربة/الإدارة ما تزال غير مثبتة على الجهاز. سجّل المدد الفعلية من `results.json` فقط بعد نجاح runner، ولا تعامل زمن الانتظار أو Splash كمدة رحلة.
- عند إنهاء الجولة أُوقفت تطبيقات QA الأربعة، وأُعيد `font_scale=0.85` والدوران `0/0`، وأُزيلت قواعد `adb reverse`؛ لم تُشغّل خوادم ولم تُنشأ قاعدة.


## الجولة 9ب — طريقة التشغيل المُصحَّحة، الأزمنة والدروس (2026-11-17)

**ما تغيّر (يلغي ما سبق في «التشغيل بعد تحرير الهاتف» حين يتعارض):**

- المشغّل لم يعد يبني APK ثم `am start`؛ يُشغّل `flutter test integration_test/phone_auto_test.dart -d <serial> --no-pub --dart-define=PHONE_AUTO_CONFIG=<base64>` عبر القفل العام، فيبني ويثبّت ويُشغّل ويبقى متصلاً ويطبع `PHONE_AUTO_RESULT`. `-SkipBuild` بلا أثر؛ `-BuildOnly` ما زال يبني APK فقط.
- اسم القاعدة من `PHONE_QA_DB` (أي `picpos_qa_[a-z0-9_]+`)، الافتراضي `picpos_qa_phoneauto`. قاعدة جديدة لكل تشغيل cashier (أنشئها بـ`CREATE DATABASE` على 55432)، لأن الكاشير يترك وردية مفتوحة والخادم يرفض الثانية؛ أما `-ResumeHost` فيصلح فقط لرحلات لا تفتح وردية جديدة (المستودع/المندوب) أو لقاعدة مزروعة بلا وردية.
- المضيف يبدأ عبر [serve_host_release_lock.ps1](<tool/phone_e2e/serve_host_release_lock.ps1>): يحمل القفل العام أثناء بنائه فقط ويفرجه عند ظهور `host.json`/`cloud.json`. لذلك لا يتعارض مع `flutter test -d`. لم يعد صحيحاً أن «المضيف الطويل يحجز القفل».
- `flutter test -d` **يزيل التطبيق بعد الانتهاء** (يُمسح cache وإقرانه): لا تعتمد على `run-as` بعد التشغيل. اللقطات والنصوص تُبَثّ عبر stdout (`PHONE_AUTO_SHOT <png|txt> <name> i/n <base64>`) ويعيد المشغّل تركيبها تحت `<RunDir>\<kind>\`. هذا يعني أن إقران/بيانات تطبيقات QA على الهاتف تُمسح بكل تشغيل؛ لا يُستعمل هذا المسار مع تثبيت يحمل بيانات المالك.
- رحلات جديدة: `credit` (الآجل للكاشير: عرض موافقة المدير + جملة عربية باسم الصلاحية ولا `permission_denied`، ولا شيء يُخزَّن)، `returndenied` (المرتجع للكاشير بالمثل)، `trial` (مضيف `PHONE_TRIAL=1 -ResumeHost` حدوده نشطة: 50 فاتورة مقبولة والـ51 مرفوضة). يلزم `cash` في التشغيل نفسه مع `return`/`returndenied`.

**أزمنة فعلية على HONOR DNP-NX9 (من `results.json`/السجل):** اقتران+دخول 3.9 s، فتح وردية 2.0 s، cash 4.0 s، card 5.3 s، click 4.3 s، transfer 4.5 s، mixed 6.0 s، بحث عربي (6 استعلامات) 8.8 s، مرتجع المدير 4.7 s، credit 3.7 s، returndenied 2.6 s، مستودع 8.5 s، مندوب 5.5 s. التشغيل الكامل للكاشير 91 s، المستودع 91 s، المندوب 59 s، مع بناء Gradle 35–77 s وتثبيت 6–7 s وانتظار القفل 0–330 s (ليس جزءاً من السرعة).

**دروس:**

1. على الهاتف تُطوى السلة خلف `cart.summary` — افتحها قبل البحث عن `SaleCartLine`.
2. `Finder.first/last` يرمي `StateError` حين لا يوجد مطابق؛ استعمل `wait` المُصحَّح.
3. `find.text(<رقم الفاتورة>)` يطابق حقل البحث أيضاً (EditableText)؛ ضيّقه بـ`descendant(ListTile)`. و«إلغاء» يتكرر بين الصفحة والحوار؛ ضيّقه بـ`AlertDialog`.
4. قائمة طرق الدفع تعرض «آجل — طلب موافقة مدير» لمن يفتقد الصلاحية؛ استعمل `textContaining`.
5. بعد أول بيع قد يضيع أول `enterText` في حقل البحث؛ أُضيفت إعادة محاولة مع نقرة حقيقية.
6. تشغيل المستودع الأول (run8) علق 5 دقائق بلا نتيجة ثم نجح في run9 بلا تغيير في الكود: سبب التعليق (غالباً شاشة الهاتف/إطار لم يُنتج) غير محسوم؛ إن تكرر فاعرض الشاشة وراجع logcat.
7. صور الجهاز الآن بحجم 0.6 من البكسل الفيزيائي (≈768×1680) لتبقى أجزاء stdout صغيرة؛ الحقل `view.size` منطقي لا فيزيائي.
8. هذه الرحلات تحقن النص بـ`enterText` — **ليست** اختبار لوحة مفاتيح حقيقية؛ DEFECT-077/078 تحتاجان لوحة فعلية وخط 1.3.