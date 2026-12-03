# تقرير الدفعة B1 من الموجة ع-3 «حذف الكود الميت»

المنفِّذ: Avalon. الأساس: HEAD `cbfff019`. لا commit ولا push. لم تُلمس ملفات المالك (`scale_label_preview.pdf`، `docs/نظام ادارة…`، غير المتعقَّبة).

## الخلاصة

- **حُذف 11 ملفاً من 14** (+ اختبار قديم صرف واحد).
- **أُوقف حذف 3 ملفات** (`customer_picker_card/results/value.dart`) لأن ملفاً **محجوزاً** بقرار المالك (`customer_picker_field.dart`، `HELD_69.txt` سطر 51) يستوردها: حذفها يُنتج استيراداً يتيماً وخطأ تحليل. هذا الشرط الذي نصّ عليه التكليف («أي import يتيم يعني حذفاً خاطئاً: توقف وأبلغني»). سُجّل DEFECT-189 وينتظر قرار المالك.

## 1. التحقق لكل ملف من الـ14

(أ) أُعيد تشغيل `python D:\qa\wave3_map\build_graph.py` (files 2654, dead 340): الملفات الـ14 كلها `reachable=False` في `out\rows.json`، ولا واحد منها في `HELD_69.txt`.
(ب) بحث نصي (Grep) في `lib/` و`test/` و`tool/` و`.github/` و`windows/` عن اسم الملف وأصنافه (والأنواع: `PaymentStatus`، `StockStatus`، `TouchKeyboardMixin`، `TouchKeyboardTextField`، `FieldAuditButton`، `DetailRow`، `FormSection`، `DialogHeader`…). لا `export` من ملف حيّ لأي منها: الوحيد `shared_widgets.dart` نفسه (يصدّر `form_components.dart` و`dashboard_widgets.dart` من `shared_widgets/`، وهما محجوزان وباقيان) ولا أحد يستورده.

| الملف | reachable | مستورِدون حيّون | اختبارات/نص | القرار |
|---|---|---|---|---|
| `dialogs/daily_cash_closing_dialog.dart` | False | 0 | شرط ميت في `i18n_runtime_safety_test` | حُذف |
| `shared_widgets/shared_widgets.dart` | False | 0 (ملف `export` فقط، لا مستورد) | لا شيء | حُذف |
| `widgets/app_dialogs.dart` | False | 0 | لا شيء | حُذف |
| `widgets/app_loading_skeleton.dart` | False | 0 | لا شيء | حُذف |
| `widgets/base_form_dialog.dart` | False | 0 | لا شيء | حُذف |
| `widgets/field_audit_viewer.dart` | False | 0 | مدخل في قائمة سماح `presentation_db_import_guard_test` | حُذف |
| `widgets/form_components.dart` | False | 0 | `database_test` (يستورد؛ عُدِّل) | حُذف |
| `widgets/settings/user_management_widget.dart` | False | 0 (إشارة داخل ملفه فقط، وتعليق تاريخي في `settings_picpos_screen.dart:41`) | مدخل في `screens_theme_contrast_round7b_test` | حُذف |
| `widgets/status_badge.dart` | False | 0 | `database_test` و`purchases_returns_treasury_test` و`status_badge_test` | حُذف |
| `widgets/touch_keyboard.dart` | False | 0 (المجلد `touch_keyboard/` حيّ ولم يُمسّ) | لا شيء | حُذف |
| `widgets/touch_text_field.dart` | False | 0 | لا شيء | حُذف |
| `customer_picker/customer_picker_card.dart` | False | **1: `customer_picker_field.dart` (محجوز)** | `customer_picker_card_masking_test` | **لم يُحذف** |
| `customer_picker/customer_picker_results.dart` | False | **1: `customer_picker_field.dart` (محجوز)** | عبر `customer_picker_field_test` | **لم يُحذف** |
| `customer_picker/customer_picker_value.dart` | False | **1: `customer_picker_field.dart` (محجوز)** | `customer_picker_field_test` | **لم يُحذف** |

الحذف بـ`git rm` للأحد عشر فقط. `permission_categories` و`widgets/touch_keyboard/**` وملفات `HELD_69` لم تُمسّ.

## 2. جدول الاختبارات

| الاختبار | الإجراء | لماذا | نظيره في PicPos |
|---|---|---|---|
| `test/widget/status_badge_test.dart` | **حُذف** | يختبر `StatusBadge` المحذوف حصراً (14 حالة)، ولا يحرس سلوك PicPos | شارات PicPos خاصة بكل شاشة (`_PurOrderStatusBadge`، `_StatusBadge` في `*_picpos`)؛ لا نظير مشترك لهذه الدالات |
| `test/unit/database_test.dart` | **عُدِّل** | اختبار واسع: أُزيل استيرادا `status_badge`/`form_components` ومجموعتا `StatusBadge Factories` و`FormComponents`؛ بقيت `SummaryCard Data` (حالتان) | `summary_card.dart` حيّ، لم يُمسّ |
| `test/widget/purchases_returns_treasury_test.dart` | **عُدِّل** | أُزيلت مجموعة `StatusBadge` (3 حالات) وكذا الاستيرادان وتعليق الرأس؛ بقيت `ConfirmDialog` و`AppStateView` (10 حالات خضراء) | — |
| `test/widget/screens_theme_contrast_round7b_test.dart` | **عُدِّل** | حذف مدخل `widgets/settings/user_management_widget.dart` من قائمة الملفات | الباقي كما هو |
| `test/unit/presentation_db_import_guard_test.dart` | **عُدِّل** | حذف مدخل `field_audit_viewer.dart` من قائمة السماح | — |
| `test/structural/i18n_runtime_safety_test.dart` | **عُدِّل** | أُزيل شرط خاص بملف محذوف (ميت)، وبقي الفحص العام على كل `lib/` | — |
| `test/widget/customer_picker_card_masking_test.dart` و`customer_picker_field_test.dart` | **لم تُمسّ** | الملفات الثلاثة لم تُحذف؛ الاختباران أخضران (2 و14) ويحرسان إخفاء بيانات العميل | — |
| `test/presentation/widgets/form_components_test.dart` | لم يُمس | يستورد `shared_widgets/form_components.dart` (محجوز، باقٍ) لا `widgets/form_components.dart` | — |
| `test/widget/pos_keyboard_and_safety_test.dart` | لم يُمس | لا يستورد شيئاً من المحذوف (`invoice_safety_guards.dart` باقٍ)؛ أخضر (10) | — |

## 3. الحراس البنيوية

- `dark_mode_guard_test.dart`: لا مدخل لأي من الملفات المحذوفة (بحث نصي) فلم يُعدَّل.
- `file_size_baseline.txt`: لا مدخل بائت من هذه الدفعة؛ لم تُشغَّل الأداة ولم يُرفع شيء.
- لا حارس آخر يذكر ملفاً محذوفاً. `tool/i18n/wrap_arabic_literals.dart` يذكر المجلد الحيّ `widgets/touch_keyboard/` فقط (لم يُمس).

## 4. أوامر التحقق ونتائجها

- `dart analyze lib`: 0 أخطاء، 0 تحذيرات (3 `info` قائمة سابقاً).
- `dart analyze test`: 0 أخطاء (42 تحذير `unused_import` سابقة في ملفات لم أمسّها؛ لا تحذير في الملفات التي عدّلتها).
- `run_full_gate.ps1 -Target` (كلها `exit=0`): `test/unit/database_test.dart` (+2)، `test/widget/purchases_returns_treasury_test.dart` (+10)، `test/widget/screens_theme_contrast_round7b_test.dart` (+8)، `test/unit/presentation_db_import_guard_test.dart` (+2)، **`test/structural` كاملاً (+1027)**، `test/presentation` (+30)، `test/static` (+128)، `customer_picker_card_masking_test` (+2)، `customer_picker_field_test` (+14)، `pos_keyboard_and_safety_test` (+10). `test/i18n_runtime_safety_test` ضمن structural.
- نهايات الأسطر: كل ملف عدّلته CR=LF بعد التعديل (CRLF محفوظ؛ لا انقلاب). `git -c core.autocrlf=false diff --numstat` يُظهر تغييرات الأسطر المقصودة فقط. سجل العيوب: أُضيف DEFECT-189 في آخره بـEdit بنهايات CRLF (سطر الخاتمة السابق صار له سطر جديد بعده، لأن آخر ملف لم يكن ينتهي بسطر جديد).

## 5. البحث النهائي

لا إشارة حيّة إلى الملفات الأحد عشر المحذوفة في `lib/` و`test/` و`tool/`، عدا تعليق تاريخي واحد: `lib/presentation/settings_picpos/screens/settings_picpos_screen.dart:41` (يذكر `UserManagementWidget`). المطابقات الباقية في `test/` (`form_components_test.dart:5` و`round7b:76`) تخص `shared_widgets/form_components.dart` المحجوز الباقي، لا المحذوف.

## 6. ما لم يتحقق

- لم تُشغَّل الجولة الكاملة `test/` ولا `test/widget` كلها (حسب التكليف)؛ شُغِّلت المجموعات المجاورة المذكورة. لا مجلد `test/screens` في المستودع.
- الملفات الثلاثة للـcustomer_picker بانتظار قرار المالك (DEFECT-189): الخيار الأنظف رفع الحجز عن `customer_picker_field.dart` وحذف الأربعة مع اختباريهما (16 حالة)، أو إبقاؤها كلها.
- مفاتيح الترجمة اليتيمة الناتجة عن الحذف لم تُحصَ (مهمة B7).
