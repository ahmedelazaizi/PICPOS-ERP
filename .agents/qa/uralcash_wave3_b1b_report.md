# الدفعة B1b: حذف الأصناف الأربعة `customer_picker_*` الميتة

المنفِّذ: Avalon. قرار المالك: «نتابع بتوصيتك» (حذفها). لا commit ولا push.

## ما حُذف (`git rm`، ستة ملفات)

- `lib/presentation/shared_widgets/customer_picker/customer_picker_field.dart`
- `lib/presentation/shared_widgets/customer_picker/customer_picker_card.dart`
- `lib/presentation/shared_widgets/customer_picker/customer_picker_results.dart`
- `lib/presentation/shared_widgets/customer_picker/customer_picker_value.dart`
- `test/widget/customer_picker_card_masking_test.dart` (حالتان)
- `test/widget/customer_picker_field_test.dart` (16 حالة)

المجلد `customer_picker/` صار فارغاً ومحذوفاً. لم يُحذف أي ملف آخر.

## التحقق قبل الحذف

- الرسم: أُعيد تشغيل `python D:\qa\wave3_map\build_graph.py` (`files 2644 reach 2315 dead 329`)؛ في `out/rows.json` الأربعة `reachable=False`. المستورِد الوحيد للثلاثة هو `customer_picker_field.dart` (أسطر 15-17)، ولا مستورِد للحقل.
- بحث نصي عن `CustomerPickerField|Card|Results|Value` وعن أسماء الملفات في `lib/ test/ tool/ assets/ .github/`: لا استخدام حيّ خارج الملفات الأربعة واختباريهما. الباقي تعليقات فقط (`add_party_dialog_picpos.dart:57` و`customer_picker_providers.dart:6`) وتوثيق في `docs/`؛ لم تُمسّ.
- بحث `customer_picker` في الحراس والخطوط الأساسية (`dark_mode_guard`, `file_size_baseline.txt`, `presentation_db_import_guard`, `picpos_permission_baseline` وغيرها): لا مدخل يذكر هذه الملفات، فلم يُعدَّل أي حارس ولا سقف.

## ما كان يحرسه الاختباران وأين نظيره الحيّ

- إخفاء الرصيد/تجاوز الحد بلا `customers_view` (RPT-006): النظير الحيّ `test/widget/credit_limit_ui_test.dart:164` («hidden without the figures permission») على `PartyCreditLimitIndicator` في `lib/presentation/shared_widgets/credit_limit_indicator.dart:106-118`، وهو المستعمل في ترويسة الفاتورة. يمر (15/15).
- اختيار الضيف/العميل العابر: `test/widget/picpos_invoice_one_time_customer_test.dart` (20/20). وبحث الطرف بالاسم/الهاتف وعرض الهاتف في التوأم `picpos_party_search_field.dart`: `test/widget/picpos_party_search_field_test.dart` (38/38).
- **فجوة وُجدت وسُدّت:** مجموعة `checkPhoneDuplicate` (4 حالات) داخل `customer_picker_field_test.dart` كانت الحارس الوحيد للملف الحيّ `party_phone_dedupe.dart` (يستدعيه `add_party_dialog_picpos.dart:198`). نُقلت قبل الحذف إلى `test/widget/party_phone_dedupe_test.dart` (جديد، LF)؛ يمر 4/4.
- **ما يُفقد فعلاً:** بطاقة العميل نفسها (هاتف/عنوان وإخفاء الأرقام داخلها) وقائمة النتائج بالأسهم/Enter وزر «عميل جديد» بصلاحية `customers_add` وحالة «عميل محذوف»: كانت خاصة بالمنتقي الميت ولا نظير لها لأن الواجهة الحيّة لا تحتويها. تنبيه: كانت البطاقة الميتة تعرض الرصيد بلا إخفاء في حالتها القديمة وقد أُصلحت ثم حُذفت؛ لا أثر على التطبيق.

## الحراس والسجل

- `defects_register.md` (CRLF): DEFECT-189 ← «مُغلق بحذف الأربعة»؛ إضافة DEFECT-193 (نقل حارس `checkPhoneDuplicate`). بلا أي LF منفرد بعد التعديل.
- ملاحظة للمتابعة (غير منفَّذة): `customer_picker_providers.dart` و`customer_picker_dao.dart` يبقيان حيّين (يستعملهما `credit_limit_indicator.dart` و`party_phone_dedupe.dart`)؛ والتعليقان المذكوران أعلاه يسميان صنفاً محذوفاً.

## أوامر التحقق ونتائجها

- `dart analyze lib`: 0 أخطاء و0 تحذيرات (3 info سابقة). `dart analyze test`: 0 أخطاء؛ لا إشارة إلى `customer_picker` أو `party_phone_dedupe` (التحذيرات القائمة `unused_import` في ملفات أخرى سابقة ولم تُمسّ).
- `run_full_gate.ps1 -Target test\widget\party_phone_dedupe_test.dart`: 4/4، exit=0.
- `-Target test\structural`: 1027 اختباراً، All tests passed، exit=0.
- `-Target` لكل من `credit_limit_ui_test` (15) و`picpos_party_search_field_test` (38) و`picpos_invoice_one_time_customer_test` (20): نجحت، exit=0.
- بحث نهائي: لا إشارة حيّة إلى الملفات المحذوفة في `lib/ test/ tool/`.

## نهايات الأسطر

- `party_phone_dedupe_test.dart`: جديد، LF (CR=0). الملفات المحذوفة لا قياس لها.
- `defects_register.md`: CRLF محفوظ؛ لا LF منفرد (CR=1216 بعد إضافة 5 أسطر).
- هذا التقرير: جديد، LF.

## ما لم يتحقق

- لم تُشغَّل الجولة الكاملة لـ`test/` (يشغّلها المالك/المنسِّق) ولا بقية `test/widget`؛ شُغّلت المجاورة المذكورة فقط.
- لم أحذف التعليقين المتقادمين ولا فحصت إن كان `customer_picker_dao.dart` يملك استعمالات كافية.
