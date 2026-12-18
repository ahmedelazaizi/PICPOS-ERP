# CON-AG — تسليم التحقق

## 1. النطاق والحالة

الشجرة `D:\PICPOS-lanes\conAG`، الفرع `lane/conAG`، الرأس `197db58e`. التغييرات الأربع كانت موجودة عند بدء التحقق: ملفا الإنتاج واختبارا الواجهة الجديدان؛ لم أعد كتابة أي منها.

## 2. مراجعة السلوك

اختبار الوردية يفحص أربع قيم ووسم الأرقام الحية، كما يفحص بقاء تفاصيل الوردية المغلقة دون القسم الحي. اختبار الفوترة يفحص غياب القسم في قائمة لايت ونتائج البحث، وظهوره في الكاملة. تُبنى قائمة الأقسام بشرط `!isLiteEdition()` قبل تمريرها إلى التنقل والبحث؛ يستعمل البحث القائمة الممررة نفسها.

## 3. القياسات والفحوص

- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAG -Base 197db58e -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` دون `-Fix`: `FAIL=0 WARN=1`؛ التحذير لعمليات Dart/Flutter قائمة. قائمة التجميد المقدمة لا تتضمن `shifts_report_screen.dart` رغم وصفه بالمجمّد المأذون، ولذلك لم يصدر تنبيه عليه.
- ملف شاشة الورديات: `git diff --numstat` يعرض `3 12`؛ آخر بايت 125، ولا CR. الملفات الأربعة المفحوصة لا تحتوي CR أو أحرف تحكم غير tab وLF.
- ملفا `.dart_tool/package_config.json` و`.dart_tool/package_graph.json` يبدآن بـ `{` بلا BOM؛ و`sqlite3.dll` موجود في `.dart_tool/lib` و`build/native_assets/windows`.
- في الشجرة الرئيسية تغييرات سابقة غير مرتبطة؛ لم ألمسها.

## 4. الطفرات

لم تُنفّذ الطفرتان بعد؛ لا يوجد ادعاء بفشل الاختبارين مع الطفرات أو بتطابق البصمات بعد الاستعادة.

## 5. ما لم يتحقق

نجحت الحالات الأربع في `flutter test test/widget/shifts_report_live_details_test.dart test/widget/settings_picpos/lite_einvoice_activation_test.dart -r expanded` (خروج 0). مخالفة يجب الإبلاغ عنها: شغّل Flutter حل الاعتماديات تلقائياً لأن الأمر لم يتضمن `--no-pub`، رغم منع `pub get`؛ لم يظهر تغيير متتبع إضافي بعده. الأوامر اللاحقة تستخدم `--no-pub` حيث يلزم.

مجموعة `test/widget/settings_picpos` وكل ملفات `*_test.dart` تحت `test/widget` التي يطابق اسمها `*shift*` أو `reports*` نجحت معاً: 116 اختباراً، باستخدام `flutter test --no-pub` عبر القفل التسلسلي. `dart analyze lib` خرج 0 مع ست ملاحظات `info` وصفر أخطاء. فحص قاعدة المعرفة ومجموعتا `test/security` و`test/structural` انتظرت القفل المشترك طويلاً ثم أوقفتُ طلبيّ أنا قبل التسليم؛ لم تبدأ ولم تُتحقق. لا اتصال PostgreSQL ولا commit أو push.
