# تقرير CON-Q: سجل أوامر «العمليات» (الدفعة 4) والسجل اليومي لرسم 30 يوماً (الدفعة 6)

المنفِّذ: فريق المطورين / Avalon. الفرع `lane/conQ` من `ab4f85c7`. قرارات المالك 16-12-2026 (الملزمة).
القيود المحترمة: لا مخطط (لا لمس لـ`migrations.dart`)، لا رموز صلاحية جديدة، لا تغيير في شكل الأوامر الموقَّعة، لا `pubspec`/`*.g.dart`/Drift، لا شيء في `mobile_admin/**` ولا `lib/**` ولا `test/**` في الجذر.

## 1) ما سُلِّم

**الدفعة 4: `GET /manage/commands?limit=50&before=<created_at>`**
- الخادم: `AdminCommands.history` في `server/lib/src/service/admin_commands.dart` والمسار في `server/lib/src/http/admin_routes.dart`.
- القيد: `company_id + user_id + device_id` (فهرس `relay_queue_requester_idx`)، الترتيب `created_at DESC, id DESC`. يمرّ بنفس حماية `GET /manage/commands/<id>` حرفياً: `device(req)` ثم `requireSession`. ويستدعي `_expire` أولاً كما تفعل `status`.
- `limit`: الافتراضي 50 والسقف 50 يُفرض في `history` نفسها (لا في المسار فقط). قيمة غير صحيحة أو أقل من 1 ⇒ 400 `invalid_limit`، و`before` غير صحيح ⇒ 400 `invalid_before`.
- الرد: `{commands:[...], hasMore, serverTime}`، وكل أمر: `id` و`type` و`params` و`status` و`created_at` (epoch ms) و`delivered_at` (إن وُجد) و`reason` (إن وُجد، ≤200 حرف) و`result` (إن وُجد).
- **ما يُخرَج فعلاً (بعد قراءة كيف يُبنى):** `params` في `relay_queue` هو ما وقّعه الهاتف كاملاً (أي مفاتيح؛ ومنها `reason` نص الرفض الحر)، و`result` هو `payload` الذي يدفعه المكتب كما هو. لذلك:
  - `params` ⇐ قائمة بيضاء `draftId` و`requestId` و`runId` و`entryId` و`branchId` فقط، وبقيمة عدد صحيح أو نص قصير (≤64)؛ أي مفتاح آخر أو كائن متداخل يُسقَط (ومنه سبب الرفض الحر).
  - `result` ⇐ `{id}` فقط (عدد أو نص قصير)، وإلا يُحذف الحقل.
  - لا يخرج: المغلف الموقَّع ولا التوقيع ولا `payload_hash` ولا `user_global_id` ولا `device_id` ولا `expiresAt`.
  - `reason`: العمود نفسه (رموز مثل `stale` و`cancelled` و`expired`) مقصوص عند 200 حرفاً.
- الحزمة: `CloudManageClient.commandHistory({limit, before})` ⇒ `CommandHistoryPage` (عناصر `CommandHistoryEntry`، و`hasMore` و`nextBefore` و`skipped` و`serverTime`)، و`ManageRoutes.commandHistory` في `contracts.dart`. (أُضيفت إلى `CloudManageClient` لا إلى الواجهة `ManageApi` كي لا تنكسر أي تطبيقات وهمية.)
- رد قديم: خادم قديم يعيد 404 ⇒ `ApiError` بـ`kind == ApiErrorKind.notFound` (نصّاً أو JSON). صفوف مشوّهة أو بحالة مجهولة تُتخطّى وتُحسب في `skipped` (لا تُخمَّن `queued` حتى لا يظهر زر إلغاء)، ورد بلا قائمة `commands` ⇒ `invalid_response`.

**الدفعة 6: `GET /manage/snapshots?history=1&kinds=..&branch=N`**
- `AdminService.snapshots(..., history:)` في `server/lib/src/service/admin_service.dart`: يعيد كل صفوف `as_of_day` المحفوظة (≤35 يوماً، وفق `dailyRetention`) بدل `DISTINCT ON`، مرتبة تصاعدياً بالنوع ثم `as_of`، ويضيف الحقل `day` لكل صف.
- `history` تُلزم `kinds` و`branch` وإلا 400 `history_requires_kinds_and_branch`، وتُلزم أن تكون الأنواع يومية (`kpi.today`/`profit.today`) وإلا 400 `history_kind_not_daily` (غير اليومي صفٌّ واحد `latest` فلا معنى للتاريخ).
- `canRead` يُطبَّق على كل صف كما اليوم؛ كل صف يبقى موقَّعاً أصلياً (`kind/scope/asOf/payload/signature` كما دُفع).
- بلا `history` لا شيء يتغير (اختبار انحدار).
- الحزمة: `CloudManageClient.snapshotHistory({kind, branch})` ⇒ `List<SnapshotDay>` (`day` = تاريخ UTC من `asOf` الموقَّع لا من حقل غير موقَّع، يوم واحد لكل صف، تصاعدي). الصفوف غير مُتحقَّق منها: يمرّرها الهاتف إلى `verifySnapshot` القائم. `find(kind)` لم يُمَسّ.

## 2) الملفات (الإنتاجية 5، والاختبارات 5 جديدة)

- `server/lib/src/service/admin_commands.dart` (+77)، `server/lib/src/service/admin_service.dart` (+32/-2)، `server/lib/src/http/admin_routes.dart` (+26/-1)
- `packages/picpos_api_client/lib/src/manage_client.dart` (+168)، `packages/picpos_api_client/lib/src/contracts.dart` (+4)
- جديد: `server/test/con_q_command_history_test.dart`، `server/test/con_q_snapshot_history_test.dart`، `server/test/support/con_q_fixture.dart`، `packages/picpos_api_client/test/con_q_history_test.dart`، `packages/picpos_api_client/test/e2e/con_q_history_e2e_test.dart`، وهذا التقرير.
- الملفات الخمسة الإنتاجية كانت CRLF في الشجرة وLF في الفهرس؛ حُوِّلت إلى LF (كالفهرس)، فيطابق `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD` الأرقام أعلاه.

## 3) الأدلة

**اختبارات تفشل أولاً ثم تمر (خادم):** قبل التنفيذ فشل 10 من 14 (404 على المسار الجديد، و200 بدل 400 لـ`history`)، وبعده نجحت الـ14؛ ثم أُضيف اختبار «كل مفتاح على حدة» فصارت 15 للخادم (8+7 بعد الإضافة: سجل الأوامر 8، اللقطات 7). **اختبارات الحزمة (10 وحدة و3 طرفين) كُتبت بعد الكود** ولم تُشاهَد فاشلة قبله؛ ضمانها الفعلي هو الطفرات أدناه واختبار الطرفين على الخادم الحقيقي.

**الخادم:**
- ثلاثة كيانات: مستخدم/جهاز أول، المستخدم نفسه بجهاز ثانٍ، مستخدم ثانٍ، شركة أخرى ⇒ كلٌّ يرى أوامره فقط.
- اختبار «كل مفتاح على حدة»: صفوف تشارك مفتاحين من ثلاثة (شركة+جهاز لمستخدم آخر، مستخدم+جهاز لشركة أخرى، شركة+مستخدم لجهاز آخر) لا تظهر.
- الترقيم و`before` بلا فجوات ولا تكرار، سقف 50 (بدون `limit` وبـ51 و500 و999999 تعيد 50 مع `hasMore`)، `limit/before` المشوّهة ⇒ 400.
- `params` لا يحمل `PRIVATE-REASON-TEXT` ولا `SECRET-TOKEN-XYZ` ولا المتداخل، و`result` لا يحمل `CUSTOMER-LEAK` ولا `9999.000` (يُتحقَّق من النص الكامل للرد).
- جلسة بلا رأس/مزوّرة/جلسة جهاز آخر/جهاز مجهول/بعد logout ⇒ 401.
- السجل اليومي: ثلاثة أيام تُعاد مرتبة بتوقيعاتها كما دُفعت، `history` بلا `kinds` أو بلا `branch` أو بقيمة سيئة أو بنوع غير يومي ⇒ 400، مستخدم بلا `dashboard_profit` لا يحصل على صفوف `profit.today`، مستخدم مقيَّد بالفرع 2 لا يحصل على الفرع 3، شركة أخرى لا تتسرب، جلسة سيئة ⇒ 401، وبلا `history` صف واحد (انحدار).

**اختبار الطرفين** (`con_q_history_e2e_test.dart`، خادم حقيقي كعملية فرعية + عميل الحزمة الحقيقي): أمر موقَّع حقيقي ⇒ `queued` في `commandHistory` ⇒ المكتب يسحبه فيظهر `delivered` ⇒ المكتب يرد `done` ⇒ `pollCommand` يعطي `done` ⇒ `commandHistory` يعرضه `done` مع `result={id}` ولا يرى مستخدمٌ آخر أمره؛ جلسة سيئة ⇒ `unauthorized`؛ يومان من `kpi.today` للفرع 2 يظهران في `snapshotHistory` مرتبين وكلٌّ يمر `verifySnapshot` (والقراءة العادية تعيد صفاً واحداً).

**الطفرات (تطابق SHA-256: الملف الأصلي ⇒ الطفرة ⇒ إعادة الأصل بنفس التجزئة، وفي كل مرة `restoredEqual=True`):**

| الطفرة | الملف | النتيجة |
|---|---|---|
| حذف شرط `user_id` (`(user_id=@u OR true)`) | `admin_commands.dart` (`8922D21E…`) | فشل الاختبارات |
| حذف شرط `device_id` | `admin_commands.dart` | فشل |
| حذف شرط `company_id` | `admin_commands.dart` | فشل |
| تجاوز سقف `limit` (`take = limit`) | `admin_commands.dart` | فشل |
| إسقاط `canRead` في السجل اليومي | `admin_service.dart` (`EA07B6F1…`) | فشل |
| قبول `history` بلا `kinds` (`history && false`) | `admin_service.dart` | فشل |

ملاحظة صدق: في أول جولة نجت طفرتا `user_id` و`company_id` لأن الاختبار الأول كان يعزل بالجهاز أيضاً؛ أُضيف اختبار «كل مفتاح على حدة» وأُعيدت الطفرات الثلاث فسقطت كلها.

**التشغيل الكامل (قاعدة مؤقتة `picpos_qa_conq_20261216203257` على `127.0.0.1:55432` فقط، كلمة المرور قُرئت داخل العملية ولم تُطبع ولم تُكتب، وحُذفت القاعدة بعد التشغيل وتأكدتُ أن لا قاعدة `picpos_qa_conq_%` باقية):**
- `server`: `dart test` الكاملة ⇒ 248 نجحت، 0 فشل (لم يُستبعد شيء؛ كلها على 55432).
- `packages/picpos_api_client`: غير الشبكية (بلا `test/e2e`) ⇒ 334 نجحت و1 متخطى (كانت 324 و1) أي +10 هي اختباراتي؛ واختبارات e2e الثلاثة الجديدة نجحت على حدة.
- `dart analyze`: الحزمة «No issues found!»، الخادم «No issues found!».
- الجذر: `test/structural` ⇒ 1222 نجحت و7 متخطاة؛ `test/security` ⇒ 194 نجحت؛ `dart run tool/gen_assistant_kb.dart --check` ⇒ خروج 0. لم يُلمس `signoffs.json` ولا نصوص البطاقة.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conQ -Base ab4f85c7 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (بلا `-Fix`): `FAIL=0 WARN=1` (التحذير: 5 عمليات dart/flutter قيد التشغيل على الجهاز ليست لي ولم أُنهِها)، و`5 files changed, 307 insertions(+), 3 deletions(-)`.

## 4) ترتيب النشر والمخاطر

**هذه تغييرات خادم سحابي. ترتيب النشر: الخادم أولاً ثم الحزمة/الهاتف.** لا نشر فعلي هنا (بيئة اختبار فقط).
- هاتف جديد بخادم قديم: `GET /manage/commands` يعيد 404 ⇒ `ApiErrorKind.notFound` فيتراجع الهاتف بأمان إلى الأوامر المحلية المعلّقة. و`history=1` يتجاهله الخادم القديم فيعيد الصف الأحدث فقط (يوماً واحداً) دون خطأ، فيرسم الهاتف نقطة واحدة.
- خادم جديد بهاتف قديم: لا أثر (مسار ومعامل اختياريان).
- لا هجرة ولا تعديل مخطط؛ الاستعلام يستعمل الفهرس القائم.
- الترقيم بمؤشر `created_at` (ms) بشرط `<` صارم: صفان لهما `created_at` نفسه عند حد الصفحة قد يُتخطى أحدهما. الاحتمال ضئيل (ms) ويقبله التصميم (O-A)، ومع ذلك أذكره.
- `relay_queue` لا يُنظَّف (مذكور في التصميم §5.2) فالقراءة مفهرسة ومحدودة بـ50 للصفحة.
- السجل اليومي لنطاق `branch:N` فقط (كما طُلب: `branch` إلزامي وعدد صحيح). مالك بلا قيد فروع يريد رسماً لـ`all` لا يستطيعه بهذا الطلب؛ توسعة `branch=all` قرار منفصل لم أنفذه.
- `e2e_desktop.dart` في `mobile_admin/test/e2e/support/` نسخة مطابقة لنسخة الحزمة؛ لم أعدّل أياً منهما (اختبار الطرفين استعمل `cloud.call` الموجود لسحب المكتب ونتائجه).

## 5) ما لم يتحقق

- **`flutter test --no-pub` لـ`mobile_admin` و`mobile_pos` و`mobile_warehouse` لم تُشغَّل**: لا يوجد `.dart_tool/package_config.json` لها في هذه الشجرة، والتعليمات لم تأذن بنسخه لها (ولا بالكتابة في `mobile_admin/**`). البديل الذي فُعل: تغيير الحزمة إضافي بحت (صنفان ونموذج جديد ودالتان وثابت)، لا تعديل في توقيع قائم ولا في `ManageApi`، وبحثتُ في الشجرة كلها عن تضارب الأسماء `CommandHistoryEntry/CommandHistoryPage/SnapshotDay/commandHistory/snapshotHistory` فلا يوجد خارج الحزمة. هذا ليس بديلاً عن التشغيل؛ يلزم تشغيلها بعد تجهيز الإعداد (412 و477 و423 مع `cost_required` القديم في warehouse).
- لم تُشغَّل اختبارات e2e القديمة للحزمة (`manage_client_e2e_test.dart`) في هذه الجولة ضمن «غير الشبكية»، لكنها لم تتأثر بالكود (القراءة العادية بلا `history` مغطاة بانحدارين).
- لم يُجرَّب خادم قديم حقيقي؛ سلوك 404 مختبَر بنقل مُحاكى (`FakeTransport`) بنصّ shelf الفعلي `Route not found` وبجسم JSON.
- لم أتحقق من نشر فعلي ولا من أداء الاستعلام على جدول كبير.
- لم يُنفَّذ الهاتف (تبويبا «العمليات» و«التقارير»): ذلك عمل conP.

## 6) تصحيح بعد المراجعة: النطاق `all` في السجل اليومي

- **الخادم:** `branch=all` يُقبل مع `history=1` فقط (المسار `admin_routes.dart` يمرّر `allScope`، والخدمة تقرأ `scope='all'`). أي قيمة أخرى (`abc` و`ALL` و`all2` و`branch:2`) ⇒ 400 `invalid_branch`؛ و`branch=all` بلا `history` ⇒ 400 كما كان. الإلزام (`kinds` و`branch`/`all`) و`dailyKinds` كما هما. الحجب بـ`canRead(u, kind, scope)` لكل صف دون تغيير: **المقيَّد بفروع يحصل على قائمة فارغة (200)** لنطاق `all` — وهو سلوك `canRead` القائم نفسه (`scope=='all'` ⇒ `allBranches` فقط)، لا 403.
- **الحزمة:** `snapshotHistory({required kind, int? branch, bool allBranches = false})` يشترط واحداً بالضبط وإلا `ArgumentError`؛ الاستدعاء القائم `branch: N` لم يتغير. الصفوف من نطاق آخر تُسقَط على العميل.
- **اختبارات:** 3 جديدة للخادم فشلت أولاً ثم نجحت (غير مقيَّد يحصل على صفوف `all` موقَّعة بالترتيب؛ مقيَّد بفرع لا يحصل على `all` ولا فرع آخر؛ بلا `dashboard_profit` لا صفوف ربح؛ `branch=abc` وغيره ⇒ 400؛ `branch:N` لم يتأثر)، و2 وحدة للحزمة، و1 اختبار طرفين (مالك غير مقيَّد: صفان `all` يمران `verifySnapshot`؛ مقيَّد بالفرع 2: فارغ). اختبارا الحزمة والطرفين كُتبا بعد الكود.
- **الطفرة (SHA-256):** إسقاط `canRead` لنطاق `all` في السجل (`if (!(history && scope == 'all') && !canRead(...))`) على `admin_service.dart` (`1369900C0872…` ⇒ `6D4F85DC1962…`) ⇒ فشل اختبارين؛ وعاد الملف بالتجزئة الأصلية (`restoredEqual=True`).
- **البوابات بعد التصحيح (قاعدة مؤقتة جديدة على 55432 حُذفت، ولا `picpos_qa_conq_%` باقية):**
  - `server`: `dart test` الكاملة ⇒ 251 نجحت، 0 فشل؛ `dart analyze` ⇒ No issues.
  - الحزمة: غير الشبكية ⇒ 336 نجحت و1 متخطى؛ `test/e2e` كاملاً ⇒ 12 نجحت؛ `dart analyze` ⇒ No issues.
  - الجذر: `test/structural` ⇒ 1222 نجحت و7 متخطاة؛ `test/security` ⇒ 194 نجحت؛ `gen_assistant_kb.dart --check` ⇒ خروج 0.
  - **التطبيقات (بعد نسخ `package_config.json`/`package_graph.json` بلا BOM من المصدر، دون لمس أي ملف داخلها):** `mobile_admin` (بلا `test/e2e`) ⇒ 402 نجحت، 0 فشل (الرقم المرجعي 412 كان على الأرجح يشمل ما استثنيتُه؛ لم أحقق الفرق)؛ `mobile_pos` ⇒ 477 نجحت و3 متخطاة؛ `mobile_warehouse` ⇒ 423 نجحت و1 متخطى و1 فشل هو `domain_errors_test.dart` («every error code literal in lib/services/api/m1_wh has a specific message»)، وهو الفشل القديم المعروف (`cost_required`)؛ لم أقارنه بالرأس `ab4f85c7` بتشغيل منفصل، وهو خارج ملفاتي.
  - `verify_delivery.ps1` بلا `-Fix`: `FAIL=0 WARN=1` (عمليات dart/flutter ليست لي)، و`5 files changed, 326 insertions(+), 5 deletions(-)`؛ LF في كل الملفات المعدَّلة ولا أحرف تحكم.
- **أُلغي من «ما لم يتحقق» (القسم 5):** بند تطبيقات الهاتف الثلاثة صار مشغَّلاً أعلاه، وقيد «النطاق `all` غير مدعوم» في القسم 4 لم يعد قائماً.