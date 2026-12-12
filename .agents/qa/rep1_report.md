# REP-1: المندوب بلا مخطط — التقرير

الشجرة: `D:\PICPOS-lanes\rep1` (فرع `lane/rep1`، من `5369ca59`). لا commit. بلا Drift ولا مخطط ولا `database.dart` ولا `*.g.dart` ولا `pubspec.yaml` ولا رمز صلاحية جديد. لم أمسّ ملفات `sec1` ولا `mobile_*` ولا `packages/**` ولا `lib/presentation/screens/**`.

## 1. ق-8 / ن-20 / ن-21: تجاوز الائتمان لا يُورَّث لمستند المندوب

**ما وجدته (يؤكد التحليل):**
- مستخدم الترحيل = المستخدم الحالي عند حفظ الربط: `cloud_link_settings_screen.dart:89` (`postingUserId: ref.read(authProvider).user?.id`).
- المستند يُرحَّل بـ`userId: postingUserId` (`cloud_document_poster.dart` كان السطر 177، والمرتجع 284) و`permissionsPreVerified: true` (كان 191 و288).
- الحارس يقرر بصلاحية ذلك المستخدم: `credit_limit_guard.dart:116-120`؛ ومُنسِّق البيع يمرّر `request.userId` (`sales_transaction_orchestrator.dart:828-835`) وكذلك `sales_mutations_dao.dart:170`.
- السحابة تقبل وتسجّل التجاوز فقط: `sync_service.dart:727-735` و`:485-487`.
- **الفرق عن التحليل:** لا فرق جوهري. ملاحظة: مرتجع المندوب لا يرفع التعرّض فلا يحتاج الفحص (المرتجعات لا تمرّ بحارس الائتمان أصلاً).

**ما غُيّر:**
- ملف جديد `lib/services/cloud_sync/cloud_rep_credit.dart`: `enforceRepInvoiceCredit` يفحص الجزء الآجل (`total - paid`، وشركة التوصيل تُعامَل آجلة كاملة كما في المُنسِّق) بـ`enforceCreditLimit(userId: null)` ⇒ لا تجاوز يُحتسب ⇒ `CloudPostingException('credit_limit_exceeded')`. و`CloudCreditApproval.approve/approverFor`.
- `cloud_document_poster.dart`: `post(doc, {creditApproverUserId})`؛ `_postInvoice` يستدعي الفحص قبل الترحيل (بعد فحص الازدواج بالـ`globalId` فالمستند المُرحَّل سابقاً لا يمرّ به)؛ وعند اعتماد مخوَّل يُرحَّل باسمه (`userId: creditApproverUserId ?? postingUserId`) فيُسجَّل `credit_limit_override` باسمه في سجل النشاط (يسجّله الـDAO عند الإصدار).
- `cloud_sync_service.dart`: يقرأ المعتمِد من صف التعارض ويمرّره للمُرحِّل.
- الحجز = **طابور التعارض القائم** (`cloud_sync_documents`، حالة `conflict`، سبب `credit_limit_exceeded: …`) + ack `failed` بالسبب فتبقى معلّقة في السحابة ولا تُرفض ولا تُحذف.
- الاعتماد يُخزَّن في عمود `payload` الموجود (مفتاح `_creditApproverUserId`) بلا مخطط؛ أي محاولة تعارض لاحقة تمسح الاعتماد (يُستهلك مرة واحدة).
- `cloud_link_controller.dart`: `approveCreditHold(globalId, approverUserId)`. شاشة التعارضات: زر «اعتماد تجاوز الائتمان» لصفوف `credit_limit_exceeded` يمرّر المستخدم الحالي (`authProvider`). إعادة المحاولة العادية لا تحمل اعتماداً فتُحجز من جديد. نصان في آخر `assets/i18n/en.json` يدوياً.
- مَن يعتمد: من يملك `override_credit_limit` القائمة (يُتحقق بـ`hasCriticalOp` كما يفعل الحارس). الاعتماد المكرَّر مرفوض: `not_held` (بعد الترحيل)، `already_approved`، `approver_not_authorized`، `not_credit_hold`.

**قبل/بعد:** قبل: فاتورة مندوب فوق الحد تمرّ لأن مستخدم الترحيل يملك التجاوز. بعد: تُحجز، وتُرحَّل مرة واحدة فقط باعتماد مخوَّل.

## 2. ن-23: مستند مالي من جهاز مسحوب

**ما وجدته:** `app.dart:137-140` يسمح لجهاز مسحوب بالدفع (`allowRevoked`)، و`sync_service.dart:509-514` يسجّل `revoked_device_push` فقط؛ المستند يُقبل ويظهر في `/desktop/documents/pending` فيُرحَّله المكتب آلياً. (يؤكد التحليل).

**ما غُيّر:**
- الخادم `desktop_service.dart` (`pendingDocuments`): يضع `heldForReview: 'device_revoked'` على المستند المالي (فاتورة/مرتجع/تحصيل/مصروف) الذي قُبل **بعد** تاريخ سحب جهازه (من `audit_log.push_accepted` ⨝ `devices.revoked_at`). ما قُبل قبل السحب لا يُعلَّم.
- المكتب `cloud_document_poster.dart`: مستند مالي بهذا العلم ⇒ `CloudPostingException('device_revoked')` ⇒ طابور التعارض بلا ترحيل. زيارة/عميل غير مالية تُرحَّل كالسابق.
- لا يوجد في هذه الدفعة مسار «قبول استثنائي موثق» لهذا النوع: يبقى محجوزاً. (رمز صلاحية جديد ممنوع وليس في الكود رمز مناسب؛ يُترك لنافذة ملفات الصلاحيات.)

**فروق/قيود:**
- «معطَّل»: في السحابة لا حالة سوى `devices.revoked_at`؛ تعطيل الموظف لا يمسّ الأجهزة هنا.
- إعادة اقتران الجهاز تصفّر `revoked_at` (`auth_service.dart:89`) فيزول العلم عن معلّقات لم تُرحَّل بعد. قرار مكتبي صريح، لكن يُنتبه له.

## 3. ن-24: حد أدنى لإصدار تطبيق المندوب

**ما وجدته:** لا أثر لـ`min_app_version|force_update|upgrade_required|minVersion` في `server/lib`، وتطبيق المندوب لا يرسل أي إصدار (يؤكد التحليل). الإصدار في `mobile/pubspec.yaml` = `0.1.0+1`.

**ما غُيّر:**
- جديد `server/lib/src/service/app_version_gate.dart`: `kMinSupportedAppVersion = ''` (**معطَّل افتراضياً** فلا يكسر الإصدار الحالي)، و`AppVersionGate.check` يرمي `ApiError(426, 'app_update_required')` للإصدار الأقدم أو الغائب/غير المفهوم. يُفعَّل بمتغير البيئة `PICPOS_MIN_APP_VERSION` أو وسيط `CloudApp(minAppVersion:)`. (لم أمسّ `server/bin/server.dart` ولا `picpos_cloud.dart` لأنهما لـ`sec1`، فالتفعيل في النشر بمتغير البيئة.)
- `app.dart`: الفحص على `/mobile/sync/push` (قبل محدّد المعدل وقبل أي كتابة) وعلى `bootstrap` و`pull` عبر `_session`. لا على `pair/login/rotate` فيستمر الدخول.
- تطبيق المندوب `mobile/lib`: `kAppVersion = '0.1.0'` يُرسَل في الترويسة `x-app-version` مع كل نداء؛ `kAppUpdateRequired`؛ `sync_screen.dart` يعرض رسالة `appUpdateRequired` («يلزم تحديث التطبيق…» + English) بدل الرمز الخام؛ المعلّقات تبقى `pending` على الجهاز (لا يُمسّ الـoutbox عند الاستثناء) وتُدفع بعد التحديث. اختبار يضمن تطابق `kAppVersion` مع `pubspec.yaml`.

## 4. الاختبارات (fail-first) والطفرات

اختبارات جديدة:
- `test/integration/rep1_cloud_credit_hold_test.dart` (أ، ب، ج، هـ): (أ) فاتورة فوق الحد ومستخدم الترحيل يملك التجاوز ⇒ لا ترحيل، تعارض بسبب `credit_limit_exceeded`، ack فشل، لا فاتورة؛ إعادة المحاولة العادية تُحجز ثانية. (ب) غير مخوَّل مرفوض، مخوَّل يرحّلها مرة واحدة باسمه ويُسجَّل التجاوز، الاعتماد الثاني مرفوض (`already_approved` ثم `not_held`)، إعادة سحب لا تكرّر الفاتورة. (ج) فاتورة وتحصيل من جهاز مسحوب ⇒ تعارض `device_revoked` بلا كتابة، والزيارة تُرحَّل. (هـ) فاتورة ضمن الحد تُرحَّل باسم مستخدم الترحيل كما قبل.
- `server/test/rep1_app_version_gate_test.dart` (د، بلا PG): الافتراضي معطَّل؛ أقدم/غائب ⇒ 426 `app_update_required`؛ الحد وما فوقه يمرّ؛ مقارنة رقمية.
- `server/test/rep1_gate_pg_test.dart` (د + ج على PG): push/pull مرفوضان بـ426 بلا كتابة ثم مقبولان بإصدار كافٍ؛ علم `heldForReview` بعد السحب فقط.
- `mobile/test/rep1_app_update_test.dart`: الترويسة تُرسَل، 426 ⇒ `app_update_required`، الرسالة بلغتين، المعلّقات محفوظة ثم تُدفع بعد التحديث، تطابق الإصدار مع pubspec.

الطفرات (سكربت `.agents/qa/rep1_mutations.ps1`، السجل `.agents/qa/rep1_mutations.log`) — الملف الأصلي والمُطفَّر والمُستعاد بـSHA-256، وكلها **قُتلت** والملف المستعاد مطابق للأصل:

| الطفرة | الملف | SHA-256 أصل = مستعاد | SHA-256 مُطفَّر | النتيجة |
|---|---|---|---|---|
| M1 تجاوز مستخدم الترحيل يُحتسب | `cloud_document_poster.dart` | `a93af174…cdf4b` | `20f3deee…ddf3` | فشل (2) |
| M2a منع التكرار: اعتماد بعد الترحيل | `cloud_rep_credit.dart` | `aac7baa0…a8d7` | `0670abff…31d0` | فشل (1) |
| M2b منع التكرار: اعتماد ثانٍ لمحجوز | `cloud_rep_credit.dart` | `aac7baa0…a8d7` | `2e20d323…4582` | فشل (1) |
| M3 حفظ المسحوب أُزيل | `cloud_document_poster.dart` | `a93af174…cdf4b` | `c443df9a…7fa9` | فشل (1) |
| M4 الحد الأدنى للإصدار مُتجاهَل | `app_version_gate.dart` | `b474bae1…f71a` | `536a1e6c…3f33` | فشل |
| M5 علم المسحوب أُزيل من الخادم | `desktop_service.dart` | `af8b7fab…61f1` | `6e2eebf8…31b6` | فشل (PG) |

(الهاشات كاملة في السجل.) الفشل الأول قبل الإصلاح مكافئ M1/M3: الكود القديم يرحّل بتجاوز مستخدم الترحيل ويرحّل المسحوب.

## 5. التحقق المُشغَّل (النتائج الفعلية)

- `flutter test` على الملفات القائمة المتأثرة + الجديد: **+108 ~2 نجح** (`cloud_sync_i3`, `cloud_sync_mobile_k`, `p1_rep_issue_date`, `system_cash_parties_j3`, `customer_payment_voucher_defect`, `cash_customer_adhoc_money_path`, `cloud_master_exporter_watermark`, `credit_limit_guard`, `credit_limit_ui`, `picpos_invoice_bottom_bar`, `cloud_sync_conflicts_screen`, `desktop_cloud_e2e`, الجديد).
- `test/structural` كاملاً: **+1163 ~7 نجح**.
- `mobile` كاملاً: **+240 ~1 نجح**.
- `server`: `api_test i2 i3 j3 k desktop_devices p1_revoked_device` + الجديدين: **+61 نجح**.
- `dart analyze lib`: 0 أخطاء (4 info قديمة في ملفات لم ألمسها). `dart analyze test`: 0 أخطاء (341 تنبيه قديم؛ ما كان لملفي تنظّف). `dart analyze` في `server` و`mobile`: No issues found.
- بعد تحويل النهايات إلى LF أعدتُ تشغيل: اختبار REP-1 + شاشة التعارضات + `cloud_sync_i3` (+12 نجح) وتحليل الملفات المعدَّلة (بلا مشاكل).
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 بعد تحويل ملفاتي إلى LF (قبله كانت 12 FAIL لأن ملفات الشجرة CRLF؛ حوّلتها يدوياً). `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: 10 ملفات معدَّلة فقط (+الجديدة غير المتتبَّعة).

## 6. ما لم يتحقق / تنبيهات صادقة

- **PostgreSQL:** قلتم إنه مغلق، لكن `localhost:55432` كان يستجيب في هذه الجلسة فنُفِّذت اختبارات الخادم PG فعلاً (كل اختبار في schema خاص يُحذف). إن كان ما على المنفذ ليس بيئة الاختبار المقصودة فاعتبروا نتائج `rep1_gate_pg_test` وبقية `server/test` المرتبطة بـPG غير معتمدة؛ الاختبار الجديد يتخطّى نفسه تلقائياً عند غياب PG.
- لم يُجرَّب هاتف حقيقي ولا سحابة حقيقية؛ رسالة التحديث اختُبرت على المتحكّم والنصوص فقط، لا بصرياً.
- مسار «قبول استثنائي موثق من مخوَّل» لمستند الجهاز المسحوب (ن-23) غير مبني (لا رمز جديد)؛ يبقى محجوزاً.
- فحص الائتمان في المكتب تقريبي لـ`total - paid` (لا يعيد حساب تقريب الإجمالي)؛ فالمُنسِّق يفحص ثانيةً عند الإصدار بالمعتمِد.
- متغير `PICPOS_MIN_APP_VERSION` غير موثّق في README الخادم ولا في `bin/server.dart` (ملف `sec1`).
- أخطأتُ مرة أثناء العمل بكتابة نسخة معدَّلة من `cloud_document_poster.dart` في `D:\PICPOS-ERP` (مسار نسبي في .NET)، ثم أعدتُ محتواها لما في `HEAD` فوراً (`git diff HEAD` فارغ لهذا الملف؛ ما زال `git status` هناك يعرضه `M` بسبب تحديث وقت/نهايات الأسطر فقط). لم أكتب غيره هناك. يلزم من المنسّق التأكد/تحديث الفهرس.
- `mobile/pubspec.lock` تغيّر بـ`pub get` فأعدتُه إلى الأصل.
