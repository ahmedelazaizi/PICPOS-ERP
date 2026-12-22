# WIZ-4 (T6) — تقرير التنفيذ

## الخماسي

| البند | الحالة |
|---|---|
| المطلوب | نقل ملاحظات T6 إلى عمود الملاحظات، ربط أخطاء الحقول، تحديث المراجعة والتخزين، واختبارات التحقق دون لمس العقد. |
| المنفَّذ | نُقلت الملاحظات الثابتة، أزيلت مرئيات المرآة من T6، وبطاقات المراجعة متجاوبة؛ أضيفت اختبارات للملاحظات/المراجعة/الحقول. |
| المشغَّل | 32 ملف اختبار `first_run` مؤهلاً كلٌّ على حدة: ناجحة؛ اختبار العقد 3/3؛ render sweep 26/26؛ notes 4/4؛ review layout 2/2؛ inline fields 7/7؛ الطفرة قُتلت واستعاد الملف مطابق SHA-256. |
| لم يُشغَّل | لا شيء من الفحوص المطلوبة. |
| الانحرافات/المخاطر | `first_run_issue_fields.dart` يربط `accountNotVerified` بزر التحقق فقط ولا يعرّف ربطاً لاسم المستخدم/كلمة المرور أو رمز الإقران؛ تُركت الخريطة كما هي حسب التكليف. |

## تغييرات وملاحظات مرحلية

- الشجرة `D:\PICPOS-lanes\wizard4` على `lane/wizard4`، HEAD `c167843f5f4850ddf8ebd92b49f65338a58a5400`. ملفات النموذج `.agents/qa/wizard_design_v2.md` و`.agents/qa/wizard_v2_proto/` غير متتبعة عند البدء، ولم تُعدّل.
- أزيلت الملاحظات الثابتة من الخطوات المحددة؛ تبقى أخطاء الاتصال/التهيئة ونتائج الفحوص/المزامنة حالات ديناميكية.
- مراجعة الاستثناء: لا يوجد `errorText` محدد لحقلي الحساب في خريطة T1؛ لم يُغيّر ملف الخريطة المحمي للقراءة فقط.
- نجحت اختبارات الخطأ بجانب حقول PG الأربعة وحقول الربط ذات المفاتيح الثلاثة الموجودة في الخريطة؛ لا يوجد مفتاح لحقل رمز الإقران ولا لحقلي حساب الفرع.
- نجحت مراجعة 1099px و1100px، واختبار زر تعديل الشركة يعود إلى `FirstRunStep.company`.
- `dart analyze lib`: لا توجد أخطاء؛ 10 ملاحظات `info` قائمة خارج ملفات T6. `dart run tool/gen_assistant_kb.dart --check` خرج بنجاح.
- الدفعة الشاملة 32 ملفاً نجحت؛ سجّلت اختبارات التكامل بعض تحذيرات `MissingPluginException` من `path_provider` لكنها لم تفشل.
- `flutter test --no-pub --timeout=5m test/structural`: 1237 ناجحاً و7 متجاوزة. `verify_delivery.ps1` الأخير: `FAIL=0 WARN=1` بسبب عملية Dart/Flutter ما تزال تعمل خارج هذه الدفعة (كشف الحارس 3 عمليات في مسحِه؛ استعلام العملية الظاهر أظهر Dart واحداً)؛ فحص EOL أخضر.
- طفرة إعادة ملاحظة التخزين إلى الجسم فشلت اختبار الملاحظات بسبب تكرار النص على 700 و1440px. بعد التراجع تطابق `FileHash256` قبل/بعد: `AC4E6099AC3AB4563570D11BB947058AE1D1B25042365D13EAFC6E660346E7E5`، ثم نجح اختبار الملاحظات مجدداً.

## جدول الملفات

| الملف | التغيير |
|---|---|
| `lib/presentation/screens/first_run/first_run_step_notes.dart` | إزالة نصوص المرآة وتحديث ملاحظات الخطوة |
| `lib/presentation/screens/first_run/steps/step_storage_local.dart` | إزالة الملاحظة الثابتة |
| `lib/presentation/screens/first_run/steps/step_storage_pg.dart` | إزالة ملاحظة الإعادة الثابتة |
| `lib/presentation/screens/first_run/steps/step_storage_branch.dart` | إزالة الملاحظة الثابتة |
| `lib/presentation/screens/first_run/steps/step_prep.dart` | إزالة ملاحظة الطابعة الثابتة |
| `lib/presentation/screens/first_run/steps/step_link.dart` | إزالة ملاحظة ثابتة ونصوص واجهة المرآة |
| `lib/presentation/screens/first_run/steps/step_first_sync.dart` | نقل الإرشادات الثابتة إلى العمود |
| `lib/presentation/screens/first_run/steps/step_account.dart` | إزالة الإرشادات الثابتة مع إبقاء نتيجة التحقق |
| `lib/presentation/screens/first_run/steps/step_review.dart` | تخطيط بطاقات المراجعة وفق عرض النافذة |
| `lib/presentation/screens/first_run/steps/step_review_server.dart` | إزالة عرض المرآة من المراجعة |
| `test/widget/first_run/first_run_acceptance_branch_additional_and_mirror_test.dart` | التحقق من الملاحظة في الموضع الجديد |
| `test/widget/first_run/first_run_inline_error_test.dart` | اختبار الحقول السبعة المربوطة في الخريطة |
| `test/widget/first_run/first_run_notes_test.dart` | عرض الملاحظات ومنع تكرارها على عرضين |
| `test/widget/first_run/first_run_review_layout_test.dart` | عمود واحد/عمودان وزر التعديل |

## ما لم يُشغَّل

لا شيء.
