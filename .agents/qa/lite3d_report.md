# LITE-3d — لقطات الإدارة ومنفّذ الأوامر على جهاز المكتب في «لايت» (د-3 + د-4)

الفرع `lane/lite3d` من `016efea8`. لا commit. النطاق: `lib/` و`test/` فقط.

## (1) السلوك بعد التغيير

**د-3 — `lib/services/admin_snapshots/admin_snapshot_builder.dart`**
- في «لايت» (`EffectiveEdition.isLite`) لا تُبنى لقطات اعتماد `approvals.leave` و`approvals.payroll` و`approvals.journals` (الأسماء الفعلية `SnapshotKinds.approvalsLeave/Payroll/Journals`) لأي نطاق (`all` وكل فرع)، ولو وُجدت صفوف مستحقة في الجداول. تبقى لقطتا مرتجعات المبيعات والمشتريات.
- «الكاملة»: الفئات الخمس كما كانت (التعريف نفسه بلا تعديل).
- `admin.devices` يحمل الآن `edition` (`lite`/`full`) **داخل الحمولة الموقَّعة**. الحزمة `AdminDevicesSnapshot.build` لا تقبل حقولاً إضافية ولا يجوز تعديل `packages/**`، فبُنيت اللقطة عبر `buildSignedSnapshot` نفسها (الدالة التي تستعملها الحزمة) بالحقلين `devices` و`capabilities` كما هما + `edition`؛ فالتوقيع يُحسب على الحمولة الكاملة ويبقى صالحاً.

**د-4 — `lib/services/admin_commands/admin_command_executor.dart`**
- ثابت نصي محلي `kEditionNotEnabled = 'edition_not_enabled'` (مستوى الملف) + `_isLiteBlockedCommand` (البادئات `leave.` و`payroll.` و`journal.`، وهي أسماء الأنواع الستة في `_permissions`).
- في «لايت» يُرفض أمر كهذا داخل المعاملة التي تحجز سطر الدفتر، **بعد** التحقق من التوقيع والجهاز والمفتاح/التفعيل وإعادة قراءة الحالتين، و**قبل** قراءة المستخدم وكل فحص صلاحية (`userHasPermission` و`userGrantMode` والفروع). النتيجة `{status: rejected, reason: edition_not_enabled}` تُخزَّن في `remote_commands` (حالة `rejected` وسبب الرفض) وتُدوَّن في `activity_logs` (`remote_command_rejected`) وتُرسل الإشعارات المعتادة، كأي رفض نهائي آخر.
- إعادة الأمر نفسه (بايتات موقَّعة متطابقة) تُعيد النتيجة المخزَّنة نفسها عبر مسار idempotency القائم (يسبق كل شيء) ولو تغيّر الإصدار لاحقاً؛ ومعرّف نفسه بحمولة مختلفة ⇒ `command_id_conflict` كما اليوم.
- تحديد الإصدار: `EffectiveEdition.isLite` كبقية `lib/`.
- «الكاملة» وأوامر المرتجعات: لا تغيير في المسار.

## (2) الصلاحيات والقيود
- لا رموز صلاحية جديدة؛ لا Drift ولا مخطط ولا `database.dart` ولا `*.g.dart` ولا `pubspec*`؛ لا `packages/**` ولا `server/**` ولا `mobile*/**`؛ لا `lib/presentation/screens/**`.
- الرفض يسبق الصلاحية فيشمل مدير النظام (مثبت بدور «مدير النظام» النظامي في الاختبار).
- حجم الملفين تحت 30KB (سقف `file_size_ratchet` لم يُمسّ).
- الأوامر البعيدة تبقى مطفأة افتراضياً (`AdminRemoteCommandsSwitch`)؛ هذا الفحص طبقة دفاع إضافية عند تفعيلها.

## (3) الحالات الطبيعية والاستثنائية
- لايت + مدير نظام: الأوامر الستة كلها `edition_not_enabled`، صفوف الإجازة والرواتب تبقى `submitted`/`reviewed`.
- لايت + مستخدم بلا أي منح: `edition_not_enabled` وليس `permission_denied`.
- لايت: `reject.sales_return_draft` ينجح (`done`) والمسودة تصبح مرفوضة.
- لايت: نوع مجهول (`leaves.approve`) يبقى `validation_failed`.
- لايت: إعادة الأمر ⇒ النتيجة نفسها، سطر واحد في الدفتر، وبعد التحويل إلى «كاملة» لا تنفيذ بل النتيجة المخزنة.
- كاملة: `payroll.approve` / `leave.approve` يمرّان بوابة الإصدار والصلاحية؛ `journal.approve` لقيد وهمي ⇒ `not_found`؛ بلا منح ⇒ `permission_denied`.
- لايت: الاستعلامات SQL للفئات المحجوبة لا تزال تُنفَّذ داخل `_approvalsForScope` ثم تُهمل نتائجها (لم أُعد هيكلة الدالة لتبقى الحزمة التغييرية صغيرة)؛ لا أثر وظيفي.

## (4) نتائج الاختبار الفعلية (عبر `D:\qa\tools\flutter_serial.ps1`)
- جديد `test/unit/admin_snapshot_builder_lite_test.dart`: `+8` كلها ناجحة (لايت ⇒ الفئات الثلاث غائبة مع وجود صفوف حقيقية في الجداول الثلاثة؛ `buildAll` بلا الفئات ومع `admin.devices`؛ `edition=lite/full` والتحقق `verifySnapshot` صالح؛ كاملة ⇒ الفئات الخمس وعدّاد 1 لكلٍّ من الثلاث؛ المحلّل الصارم القديم `AdminDevicesSnapshot.fromPayload` يقرأها ويتجاهل `edition`؛ باقي الحمولة مطابق لما تبنيه الحزمة بعد حذف `edition`).
- جديد `test/unit/admin_command_executor_lite_test.dart`: `+17` كلها ناجحة (الأوامر الستة لمدير النظام؛ سبق الصلاحية؛ الدفتر والتدقيق؛ الإعادة؛ المرتجعات؛ المجهول؛ كاملة؛ الإصدار الافتراضي لبناء PicPos = لايت).
- **طفرات (بإعادة الملف وتطابق SHA-256 مع النسخة الأصلية بعد كل طفرة، تحقّقتُ منه يدوياً)**:
  - A: استبدال `EffectiveEdition.isLite &&` بـ`false &&` في المنفّذ ⇒ فشل 10 اختبارات (`+7 -10`) تشمل الأوامر الستة وسبق الصلاحية وعدم المساس بالصفوف والدفتر والإعادة.
  - B: `final lite = false;` في الباني ⇒ فشل اختبارين (`+6 -2`: `approvals()` و`buildAll`).
  - C: نقل الفحص إلى ما بعد فحوص الصلاحية (قبل `_target`) ⇒ يفشل `الرفض يسبق فحص الصلاحية` (`+16 -1`).
  - SHA-256 النهائي: المنفّذ `80FB9A32…932CEE`، الباني `AF542F79…EA31A` (مطابقان لنسخ ما قبل الطفرات).
- اختبارات قائمة مرتبطة (كل ما يطابق `admin_snapshot|admin_command|admin_devices|admin_envelope|AdminCommandExecutor|AdminSnapshotBuilder` خارج `phone_e2e`: 16 ملفاً): قبل التعديل على الاختبارات فشل 36 اختباراً في ثلاثة ملفات تنفّذ أوامر `leave/payroll/journal` لأن الإصدار الافتراضي في الاختبارات هو «لايت» (نتيجة مباشرة للمطلوب). عدّلتُ هذه الملفات الثلاثة فقط بسطور تضبط `EffectiveEdition.debugOverride = 'full'` وتُعيدها في `addTearDown` (6 أسطر لكلٍّ): `cond_grant_mitigations_test` و`cond_grant_semantics_executor_test` و`m3_admin_command_executor_test` ⇒ `+74` ناجحة. باقي الملفات الـ13 نجحت بلا تعديل.
- `flutter test test/security`: `+194` ناجحة. `test/unit/permission_audit_invariants_test.dart`: `+6` ناجحة.
- `flutter test test/structural` كاملاً مرة واحدة في النهاية: `+1222 ~7` «All other tests passed».
- `dart analyze lib`: 4 infos قائمة، 0 أخطاء. `dart analyze test`: 352 issues كلها info/warning، 0 أخطاء (info واحدة في ملفي الجديد `prefer_const_constructors`).
- `dart run tool/gen_assistant_kb.dart --check`: خرج بالرمز 0 (لم أعدّل أي بطاقة ولا `signoffs.json`).
- `verify_delivery.ps1 … -Base 016efea8` بلا `-Fix`: `FAIL=0 WARN=1` (التحذير: عمليات dart/flutter لمسارات أخرى). ملفات الشجرة كانت CRLF بعد الاستخراج فحوّلتُ الملفات الخمسة المعدَّلة إلى LF (النسخة الأساس LF)؛ `numstat` النهائي: المنفّذ +16/-0، الباني +25/-14، وثلاثة اختبارات +6/-0 لكلٍّ، والملفان الجديدان LF.

## (5) الأثر على بقية النظام وعلى تطبيق الإدارة القائم
- يتجاهل المستهلكون القدامى `edition`: المحلّل الصارم القديم `AdminDevicesSnapshot.fromPayload` لا يقرأ إلا `devices` و`capabilities` (اختبار `+2` ناجح للحالتين)، والتحقق من التوقيع يتم على الحمولة المستلمة كاملة فيبقى صالحاً. لم أفحص تطبيق `mobile_admin` الفعلي (خارج النطاق ولا يجوز لمس `mobile*/`).
- هاتف لم يتحدّث: في «لايت» لن تصله لقطات اعتماد الإجازات/الرواتب/القيود (تظهر فارغة/غائبة بحسب تعامل الهاتف مع فئة غائبة)، وإن أرسل أمراً منها يُرجَع له `edition_not_enabled` (رمز غير معروف عند الحزمة الحالية؛ تبقى معالجته على الهاتف بدفعة أخرى). **لم أتحقق من سلوك الهاتف مع الفئة الغائبة أو الرمز الجديد.**
- أي اختبار مستقبلي يشغّل أوامر `leave/payroll/journal` على المنفّذ يحتاج `debugOverride = 'full'` لأن الافتراضي لايت.

## ما لم يتحقق / ملاحظات
- لم أشغّل `test/phone_e2e` (مستثناة بالتكليف)؛ `round12_negative_probe_test.dart` فيه نوع `leave.`/`journal.` عند السطر 27 وقد يتأثر بالإصدار الافتراضي؛ لم أعدّله (خارج التكليف).
- لم أختبر على هاتف حقيقي أو على مضيف PostgreSQL.
- `edition_not_enabled` ثابت محلي إلى أن تضيفه دفعة ه-1 إلى `CommandRejectCodes` في الحزمة.
- لم أتحقق من رسالة نجاح لـ`gen_assistant_kb --check` (لا مخرجات)، فقط رمز الخروج 0.
