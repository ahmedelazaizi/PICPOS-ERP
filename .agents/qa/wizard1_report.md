# تقرير WIZ-0/1 — لقطة العقد + مكوّنات «إعداد البدء» (T1)

الشجرة: `D:\PICPOS-lanes\wizard1` · الفرع `lane/wizard1` · الأساس `e2d59378` · بلا commit.

## الخماسي

1. **ما طُلب**: (أ) لقطة عقد قبل أي تغيير إنتاجي؛ (ب) T1: `errorText` للحقل، `meta` للبطاقة، نغمات callout بلا شريط جانبي؛ (ج) اختبارات ودجت؛ ثم تشغيل كل ما ورد.
2. **ما نُفّذ**
   - WIZ-0: `first_run_contract_snapshot_test.dart` + `contract_snapshot_reference.json` (LF، 7347 بايت). مسودة ثابتة لكل مسار؛ يُلتقط `toJson()` للثلاثة، و`toSetupDraft` للمستقل (كل حقول `SetupDraft`؛ `extraStage` كوجود فقط)، و`buildServerSetupInput` للمقر. المقارنة حرفية. الكتابة فقط عند `UPDATE_CONTRACT_SNAPSHOT=1`. كلمات المرور اختبارية (`Test#1234` …) وتُحجب إلى `<secret:admin>` وأخواتها (فتبديل حقل بآخر يُكشف). اختبار يؤكد أن النص لا يحوي أي قيمة سرّ.
   - WIZ-1: ثلاثة ملفات فقط في `widgets/`. الحقل: `errorText` (حدّ 1.5 أحمر، 2 عند التركيز، رسالة تحته بأيقونة، `Semantics(validationResult: invalid)` للحقل و`liveRegion` للرسالة). البطاقة: `meta` و`checkIndicator` (دائرة ✓ كالنموذج A). Callout: ألفا لكل نغمة من النموذج، حدّ 1px موحّد بلا شريط، أيقونة افتراضية لكل نغمة.
   - اختبارات الودجت: 25 اختباراً في `first_run_components_test.dart`.
3. **قرارات**
   - الحقل: غلاف `Semantics` ثابت في الحالتين كي لا يُعاد بناء `TextField` فيضيع التركيز (يغطيه اختبار). لا مفتاح جديد؛ `first_run_error` لم يُمَسّ. حدّ التركيز يبقى لثيم المنصة إلا عند الخطأ.
   - البطاقة: مؤشر ✓ خلف معامل `checkIndicator` (افتراضي `false` = الراديو القديم حرفياً) لأن الافتراضي يجب أن يعيد السلوك القديم؛ T2+ تفعّله صراحة.
   - Callout: **تغيّر مقصود للاستعمالات الحالية**: الأيقونة الافتراضية صارت بحسب النغمة (كانت `info_outline` للكل)، وألفا الخلفية/الحدّ ولون النص الثانوي وانحناء 12 من النموذج. الواجهة البرمجية (`title/body/tone/icon`) و`firstRunToneColor` و`FirstRunStatusBadge` بلا تغيير. لا اختبار قديم يعتمد على أيقونة callout.
   - المقاييس: الألوان كلها من `AppColors` و`picpos*` (`picpos_surface.dart`). **لا مقياس عام للانحناءات**: `PicPosTheme._radiusCard/_radiusControl` خاصة (private)، فبقيت أرقام الانحناء محلية (9 للحقل كما كان، 12 للبطاقة/callout).
   - نهايات الأسطر: الفهرس LF والشجرة LF (التحقق يقارن بايتات الأساس؛ تحويلي المؤقت إلى CRLF أفشل `verify_delivery` ثم أعدته LF). الملفات الجديدة LF.
4. **ما شُغّل ونتيجته**
   - طفرة: تغيير `'touchMode'` إلى `'touchModeX'` في `first_run_draft.dart` ⇒ اختبار اللقطة **فشل** (التقاط الفرق)، ثم استُعيد. SHA-256 قبل `A5994B509E29…ED39D` = بعد الاستعادة (متطابق)، والطفرة `41B353DB…946A1`. `git status` لا يُظهر الملف معدّلاً.
   - اختبارا اللقطة والمكوّنات: يمرّان (26 اختباراً معاً بعد الإعدادات النهائية).
   - كل ملفات `*first_run*` (26 ملفاً فيها `main`، عدا pg/`integration_pg`): **251 نجاح، 1 متخطّى، 0 فشل** (السجل `D:\qa\wizard1_firstrun_run.txt`).
   - `dart analyze lib`: 0 أخطاء (`^\s+error`)، 11 info سابقة لا تخصني؛ مجلد `first_run` وحده: No issues.
   - `dart run tool/gen_assistant_kb.dart --check`: خروج 0.
   - `verify_delivery.ps1` (بلا `-Fix`): **FAIL=0 WARN=1** (التحذير: عمليات dart/flutter لعاملَين آخرَين تعمل). **لم يظهر اعتراض على مسارات مجمّدة** (`FROZEN_KEEP.txt` لا يذكر `first_run`)، فلا قائمة لإرفاقها. التفويض يخص ثلاثة ملفات `widgets/` المعدّلة. الخرج في `D:\qa\wizard1_verify.txt`.
   - `test/structural`: **1236 نجاح، 7 متخطّاة، 0 فشل** (يشمل `file_size_ratchet`)، مرة واحدة (`D:\qa\wizard1_structural.txt`).
5. **ما لم يُشغَّل / حدود**
   - اختبارات PostgreSQL (`first_run_hq_pg_test`) وتشغيل التطبيق، حسب التعليمات.
   - لم أشغّل `first_run_test_kit.dart` و`first_run_server_kit.dart` (مساعدات بلا `main`، تُستعمل من الاختبارات المشغَّلة).
   - لم أفحص لقطات Chrome للنموذج A بصرياً؛ المطابقة من قراءة CSS (`wizard_A_rail.html` الأسطر 39-120)، ولا لقطات للمكوّنات المبنية.
   - لقطة العقد لا تلتقط ما يُكتب عبر `extraStage` (وجوده فقط) ولا مسار المرآة.
   - تغيّر مظهر callout أعلاه لم يُراجَع بصرياً في الشاشات الفعلية.

## جدول الملفات

| الملف | الحالة | ملاحظة |
|---|---|---|
| `lib/presentation/screens/first_run/widgets/first_run_field.dart` | معدَّل | `errorText` |
| `lib/presentation/screens/first_run/widgets/first_run_choice_card.dart` | معدَّل | `meta`، `checkIndicator` |
| `lib/presentation/screens/first_run/widgets/first_run_callout.dart` | معدَّل | نغمات؛ أُضيفت `firstRunToneIcon` |
| `test/unit/first_run/first_run_contract_snapshot_test.dart` | جديد | LF |
| `test/unit/first_run/contract_snapshot_reference.json` | جديد | LF، من الكود الأساسي قبل أي تعديل إنتاجي |
| `test/widget/first_run/first_run_components_test.dart` | جديد | LF |
| `.agents/qa/wizard1_report.md` | جديد | هذا التقرير |

ملفات غير مسّتها يداي وكانت موجودة غير متتبَّعة: `.agents/qa/wizard_design_v2.md` و`.agents/qa/wizard_v2_proto/`. لم يُلمس أي ملف من العقد ولا من ملفات العاملَين الآخرَين. `pubspec` بلا تغيير (`flutter test` ينفّذ `pub get` ولم يعدّل شيئاً: `git status` نظيف).
