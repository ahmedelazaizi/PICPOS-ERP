# DEFECT-313 — خانة كتابة التاريخ في showDateRangePicker

## السبب الجذري
`lib/main.dart` يسجّل `GlobalMaterialLocalizations.delegate`. للعربية يكون
`compactDateFormat = DateFormat.yMd('ar')` ⇒ سنة/شهر/يوم بأرقام عربية-هندية
(`٢٠٢٦/١٢/٠٩`)، و`parseCompactDate` يستعمل `parseStrict` على الصيغة نفسها،
و`dateHelpText` = `yyyy/mm/dd`. فكتابة `01/10/2026` تفشل ⇒ `invalidDateFormatLabel`.
`InputDatePickerFormField` يستخدم `formatCompactDate` و`parseCompactDate` و`dateHelpText`
و`invalidDateFormatLabel` من `MaterialLocalizations` مباشرة (راجع مصدر Flutter).

## ما غُيّر (3 ملفات)
- جديد `lib/core/l10n/picpos_material_localizations.dart`:
  `PicposMaterialLocalizationAr extends MaterialLocalizationAr` (كل بقية الأعضاء موروثة دون مساس)
  تتجاوز فقط `formatCompactDate` (`dd/MM/yyyy` لاتيني)، `parseCompactDate`، `dateHelpText`
  (`يوم/شهر/سنة`)، `invalidDateFormatLabel` (`اكتب التاريخ بصيغة يوم/شهر/سنة، مثل 25/12/2026`).
  و`PicposMaterialLocalizationsDelegate`: للعربية يبني الصنف المخصّص، ولغيرها يعيد نتيجة
  `GlobalMaterialLocalizations.delegate` كما هي (الإنجليزية بلا أي تغيير).
- `lib/main.dart`: سطر import وسطر مفوِّض قبل `GlobalMaterialLocalizations.delegate` (+2 سطر).
  `main.dart` غير مجمَّد (ليس في FROZEN_KEEP). لا حاجة للبديل (التغليف داخل compact_date_picker لا يشمل
  الشاشات التي تستعمل المنتقي مباشرة: 29 ملفاً تستدعي `showDateRangePicker` مباشرة من أصل 77 تستدعي أحد المنتقيين).
- جديد `test/widget/date_range_picker_input_localization_test.dart`.

## الصيغ المقبولة (اليوم أولاً)
`d/m/yyyy`، `dd/mm/yyyy`، `d-m-yyyy`، `d.m.yyyy`، `yyyy-mm-dd`، `yyyy/mm/dd`، مع قبول الأرقام
العربية-الهندية (٠-٩) والفارسية وتحويلها إلى لاتينية. يُرفض: سنة من رقمين، التاريخ المستحيل
(`32/13/2026`، `31/02/2026`)، نص غير مفهوم.

## الشاشات المتأثرة
كل `MaterialApp` الرئيسي (`lib/main.dart`) بلغة `ar`: كل استدعاءات `showDatePicker`/`showDateRangePicker`
(77 ملفاً في `lib/` تحتوي أحدهما؛ 29 منها `showDateRangePicker`) — لا تعديل عليها. التأثير محصور بحقل
الإدخال النصي (النص، التلميح، رسالة الخطأ). لا يوجد في `lib/` أي استعمال لـ`formatCompactDate`
أو `parseCompactDate` خارج المنتقي نفسه (grep: لا نتائج)، فلا يتغير عرض أي تاريخ آخر. الأرقام الهندية
في شبكة التقويم (`formatDecimal`) وبقية صيغ التواريخ (`formatMediumDate` وغيرها) لم تُمسّ.
تطبيقات `MaterialApp` الثانوية (شاشات الإقلاع/الأخطاء/الويب) لا تسجّل `GlobalMaterialLocalizations` أصلاً
ولا تحتوي منتقياً؛ لم تُعدَّل.

## الاختبارات
`test/widget/date_range_picker_input_localization_test.dart` (6 اختبارات، تمرّ):
`01/10/2026`+`9/12/2026` ⇒ المدى 1-10 إلى 9-12-2026 بلا رسالة خطأ؛ `2026-10-01` و`9-12-2026`؛
`٠١/١٠/٢٠٢٦` و`٢٠٢٦/١٢/٠٩`؛ `32/13/2026` ⇒ الرسالة المخصّصة؛ الحقل يعرض `01/10/2026` و`09/12/2026`
والتلميح `يوم/شهر/سنة`؛ الإنجليزية تبقى `10/1/2026`.
- Mutation: استبدال `parsePicposDate(inputString)` بـ`super.parseCompactDate(inputString)` ⇒ فشل 4 اختبارات؛
  SHA-256 الملف المعدّل `8664AE82…EDE9F`؛ بعد الاسترجاع `7229AF3A…2181B6` مطابق للأصل (قبل التجربة).
- `run_full_gate.ps1 -Target test/structural`: exit=0 (يشمل file_size_ratchet وحراس بنيوية)، 1149 نجاح، 7 متخطّاة.
- مشغَّل بـ`flutter test`: `report_components_date_preset_test`, `i18n_locale_switch_test`,
  `i18n_all_screens_english_sweep_test`, `user_language_toggle_test`, `login_screen_test`,
  `presentation_db_import_guard_test`, `report_filter_region(_warning)_guard_test`, `dashboard_reports_test`,
  `picpos_new_reports_test`, `voucher_records_screen_test` ⇒ كلها نجحت (77 اختباراً).
- `dart analyze lib` و`dart analyze test`: 0 أخطاء (4 و340 info موجودة سابقاً، لا شيء في الملفات الجديدة).
- `verify_delivery.ps1`: أولاً بلا `-Fix` ⇒ FAIL بسبب تحويل `lib/main.dart` إلى CRLF بعد التحرير؛ أُصلح بـ`-Fix`
  وأعيد التشغيل: FAIL=0 (تحذير وحيد: عمليات dart/flutter قائمة لجلسات أخرى؛ لم تُنهَ).

## لم يتحقق
- الفحص البصري للنافذة الفعلية على Windows (اختبارات widget فقط).
- لم تُشغَّل كل اختبارات `test/widget` (تشغيل منتقى فقط) ولا الحزمة الكاملة.
- لم يُختبر السلوك على لغة `ar_EG` الفعلية في التطبيق إلا عبر `ar` في الاختبار (الصنف يستعمل `canonicalizedLocale` نفسه).
- نسخ `sqlite3.dll` لبوابة SQLCipher: سُحب من `D:\PICPOS-ERP\build` (قراءة فقط)؛ سكربت البوابة يعيد dll عادية بعد التشغيل.
