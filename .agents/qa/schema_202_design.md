# تصميم المخطط 202 (دورة توليد Drift الثانية): سير العمل V3، المرفقات الموسَّعة، الشيكات الأجنبية، التحصيل الجزئي للشيك

> **النوع:** تصميم فقط، قراءة فقط. لم يُعدَّل كود ولا اختبار ولا وثيقة أخرى، ولم يُشغَّل flutter ولا dart ولا PG ولا الهاتف ولا build_runner. لا commit ولا push.
> **الشجرة:** HEAD `bcf0559f`، `schemaVersion => 201` [قرأت `lib/data/database/database.dart:676`]، `kMaxSupportedSchemaVersion = 201` [قرأت `lib/data/database/schema_version_limit.dart:7`]. الملفات غير الملتزمة في الشجرة (`.agents/egm/` وغيرها) لم تُمسّ.
> **القاعدة الحاكمة:** 202 دورة توليد واحدة لا تُعاد. كل عمود أو جدول يُكتشف لاحقاً يعني 203. لذلك يحدّد §7 ما يُدمج الآن لتفادي 203، وما يبقى خارج 202 وسببه.

## 0. المصادر ومنهج الوسم

**المصادر المقروءة بنفسي:**
- **وثائق التصميم:** `.agents/qa/schema_201_spec_v2.md` كاملة (869 سطراً)، و`.agents/qa/p4_balances_cheques_analysis.md` كاملة.
- **ردود الشركة:** `wf.txt` كاملاً (86)، و`fin.txt` كاملاً (51)، و`reply.txt` كاملاً (95)، و`ans.txt` بالبحث عن الموافقة والمرفق والعملة والشيك.
- **تقارير الأثر:** `company_reply3_impact_analysis.md` و`schema_201_v2_decision_report.md`، بالبحث عن 202 وسير العمل والمرفق وWord والعملة وIAS و`collected_amount`.

**المختصرات:** `spec` = `schema_201_spec_v2.md`، `wf` = `D:\qa\company_reply_3\wf.txt`، `fin` = `D:\qa\company_reply_3\fin.txt`، `ans` = `D:\qa\company_reply_3\ans.txt`، `r4` = `D:\qa\company_reply_4\reply.txt`، `p4` = `p4_balances_cheques_analysis.md`، `impact` = `company_reply3_impact_analysis.md`، `dec` = `schema_201_v2_decision_report.md`. مسارات الكود نسبية إلى `lib/` ما لم يُذكر غيرها.

**الوسوم:**
- **[قرأت]** فتحتُ السطر بنفسي في هذه الجلسة.
- **[قارئ]** نقله قارئ مساعد بمرجع ملف:سطر ولم أُعِد فتحه.
- **[سابق]** منقول من `spec` أو `p4` أو `impact` أو `dec` بلا إعادة تحقق.
- **[استنتجت]** مبني على ما سبق ولم يُختبر.
- **[لم أتحقق]** يُحسم في أول جلسة تنفيذ.

**ما قالته الشركة عن 202 بنصّه، وهو مرجع كل ما يلي:**
- **و-9:** «سير العمل والموافقات جزء من المرحلة الحالية، وينفذ بعد الانتهاء من تطوير مستندات المبيعات واعتمادها»، و«مراعاة الربط المستقبلي منذ الآن، وتقديم تصميم المسارات والشاشات والتخزين قبل التنفيذ. اعتماد أنواع المرفقات وحجمها وعددها ضمن التصميم، مع فحص أمني للملفات» (`r4:92`).
- **و-10:** «العربون بعملة النظام الأساسية للشركة فقط… لا تغيير على تعدد العملات القائم في بقية الحركات. تفاصيل الشيكات الأجنبية والتسديد بعملة مختلفة تحتاج اعتماداً محاسبياً» (`r4:93`).
- **مواصفات V3:** «يقدم المبرمج مخططًا فعليًا مطابقًا للبنية القائمة قبل تثبيت الجداول» (`wf:43`)، و«أي تعارض مع الإجابات الـ23 يرفع للإدارة قبل التنفيذ» (`wf:82`).
- **قرار المالك م-1:** 201 ثم 202 (محرك سير العمل والمرفقات الموسَّعة) (`spec:14`). وتُدمج الشيكات الأجنبية والتحصيل الجزئي في 202 بالتكليف الحالي، ومرجع التحصيل الجزئي `commercial_paper_cash_account_dao.dart:79-85` [قرأت].

## 1. جرد القائم

### 1-أ سير العمل والموافقات

**ما يوجد:**

| البند | القائم | الدليل |
|---|---|---|
| محرك موافقات قديم (4 جداول مزامَنة منذ v173) | `approval_workflows` (`entityType`، `amountThreshold`، `requiredLevels`، `conditionRules` JSON، `escalationHours`، **`autoApproveBelow`**، `isActive`)، `approval_steps` (`stepOrder`، `roleId` أو `userId`، `canReject`)، `approval_requests` (**`entityId` رقم محلي**، `currentStep`، `status` pending/approved/rejected)، `approval_decisions` | [قرأت `data/database/tables/enterprise_tables.dart:94-181`] |
| DAO المحرك القديم | `submitForApproval` يختار المسار بعتبة المبلغ (`:69-98`)، `processDecision` خطي (رفض ينهي، موافقة تتقدم خطوة) (`:101-158`)، `getPendingApprovalsForUser` بالدور العام فقط بلا فرع (`:161-190`)، **`escalateApprovalRequest` ينقل `current_step` مباشرة**، أي يتجاوز المرحلة بلا موافقة (`:230-238`) | [قرأت `data/database/daos/approval_workflow_dao.dart`] |
| مستدعو المحرك القديم | كل فاتورة مبيعات تُرسل طلب موافقة «غير قاتل» (`accounting_autopost_cash_sale_dao.dart:462-475` [قرأت])، ولوحة التنبيهات (`presentation/dashboard_picpos/widgets/home_alerts_panel.dart:30` [قرأت بالبحث])، وشاشة `approval_dashboard_screen.dart:137` [قرأت بالبحث]. `ApprovalEngineService` معرَّف ولا يُنشئه أحد [قرأت بالبحث: لا مستدعٍ لمُنشئه] | — |
| مزامنة الجداول الأربعة | في `pullTables` (`delta_pull_service.dart:266-287`)، وفي `_syncPullTables` (`api_sync_pull_tables.dart:105-106`)، وفي `namespacedTables` (`id_namespace_service.dart:136-137`) | [قرأت بالبحث] |
| اعتماد طلب البيع (مستوى واحد) | `sales_orders.approved_at/approved_by` بلا FK (`sales_order_tables.dart:67-70`)، وخريطة `salesOrderTransitionAllowed` (`domain/models/sales_order_flow.dart:27-44`)، وكود `sales_orders_approve` (`core/permissions/permission_codes.dart:967`) ممنوح لمدير النظام ومدير الفرع (`role_grant_matrix_v201.dart`)، والمضيف يفحص السقف عند `confirmed` (`services/api/data/api_sales_order_status.dart:73-91`) | [قارئ] |
| عرض السعر | حالات نصية `draft/approved/converted_to_order/converted/cancelled` **بلا خريطة انتقالات** (`domain/models/quotation_draft.dart:12-21`). المضيف `putQuotationStatus` يكتب أي حالة بصلاحية `sales_edit` فقط (`api_data_documents.dart:412-436`). كود واحد `quotes_manage` للإنشاء والتعديل والحذف والاعتماد والإلغاء (`spec:467`) | [قارئ]، و[سابق] للكود |
| موافقة «أربع أعين» | إثبات موقَّع `X-Approval-Proof` يقوم مقام صلاحية ناقصة لعملية واحدة (`services/api/approval_proof.dart:1-28`)، ويرفض الاعتماد الذاتي (`api_approval_handler.dart:160-161` [قارئ]) | [قرأت الترويسة] |
| منع الاعتماد الذاتي | قائم في المستودعات والجرد والموافقة المزدوجة (`wh_http.dart:155`، `dual_approval_service.dart:221-224`)، و**غائب** عن طلب البيع وعرض السعر | [قارئ] |
| الصلاحية بفرع المستند | `ApiUserCtx.requirePermission(request, db, code, {documentBranchId})` يشتق الفرع ويطابقه بفروع المستخدم، ثم `userHasPermission(…, branchId:)` (`services/api/api_user_context.dart:49-107`، `services/api/api_request_branch.dart:50-78`) | [قرأت] |
| سجل التدقيق | `field_audit_logs` (`tables/field_audit_tables.dart:14-54`) يكتبه `logFieldChange` ويتخطى `changedBy <= 0` بصمت، **ويُحذف القديم صلباً** بـ`deleteOldFieldAuditLogs` (`daos/field_audit_dao.dart:162-166`) | [قارئ] |
| الإشعارات | جدول `notifications` (`userId` FK محلي، `relatedEntityId` رقم محلي) **بلا أعمدة مزامنة** (`enterprise_tables.dart:236-248` [قرأت])، وليس في أي قائمة سحب [قرأت بالبحث: لا `'notifications'` في `lib/services`] | — |
| سياسة منع تعديل الفاتورة | `InvoiceEditPolicy.assertEditable` يرمي `InvoiceLockedException` عند `locked`، وهو الافتراضي (`domain/models/invoice_edit_policy.dart:52-65`) | [قرأت] |
| البيانات التنظيمية | لا «مدير فرع» ولا «مدير موظف»: لا عمود `manager*` في أي جدول [قرأت بالبحث في `tables/`]، و`Users` بلا ربط بـ`Employees` (`tables/auth_tables.dart:64-93`، `tables/hr_tables.dart:7-48`) | [قرأت] |

**ما ينقص لـV3 (`wf:17-45`):** إصدارات المسار وتثبيت الإصدار للطلب الجاري، والتوازي (واحد أو الكل)، والشروط، والتفويض بمدة ونطاق، والمهلة والتذكير والتصعيد **دون موافقة تلقائية**، و«طلب معلومات» و«سحب»، وحالات سير عمل منفصلة عن حالة المستند، وسجل قرارات غير قابل للحذف، وإشعارات تصل جهاز المكلَّف، وتجميد النسخة المقدَّمة وإبطال الموافقات بالتغيير الجوهري، ومفتاح تفعيل لكل فرع ونوع مستند، والشاشات الخمس.

**ما يتعارض مع المطلوب في القائم:**
1. `autoApproveBelow` يناقض «دون موافقة تلقائية» (`wf:33`، `wf:74`) [قرأت `enterprise_tables.dart:109`].
2. `escalateApprovalRequest` يناقض «لا يتجاوز المرحلة بصمت» (`wf:18`) [قرأت `approval_workflow_dao.dart:230-238`].
3. `entityId` محلي لا يصلح بين الأجهزة، والقيد ب-2/3 قائم أصلاً (`spec:826`).
4. فحص المكلَّف بالدور العام بلا فرع يناقض «تطبيق صلاحيات الشركة والفرع» (`wf:35`).
5. إرسال كل فاتورة مبيعات إلى الموافقة بلا معنى بعد و-2، فالفاتورة الصادرة لا تُعدَّل، ونطاق V3 الأول هو الطلب والعرض (`wf:40`).
6. `field_audit_logs` يُحذف قديمه، فلا يصلح «سجلاً لا يُحذف» (`wf:35`).
7. كود عرض السعر الواحد يناقض «صلاحيات الإنشاء والعرض والتعديل والحذف والإلغاء بشكل مستقل» (`wf:61`).
8. المضيف يكتب حالة العرض بلا تحقق، وهذا يناقض «التحقق من حالة المستند… في كل إجراء» (`wf:45`).

### 1-ب المرفقات

| البند | القائم | الدليل |
|---|---|---|
| الجداول | `attachments` بالوصف (17 عموداً: `entityType`، `entityGlobalId`، `entityId`، `fileName`، `mimeType`، `byteSize`، `shaHex`، `docType`، `attachedByUserId`، `attachedAt`، `notes` + 5 مزامنة)، و`attachment_blobs` بالبايتات (`attachmentGlobalId` نص فريد بلا FK، `bytes` BLOB، `cachedAt`)، وفهارس `(entityType, entityId)` و`(entityType, entityGlobalId)` و`shaHex` | [قارئ `tables/attachment_tables.dart:25-96`] |
| التخزين | **BLOB داخل القاعدة**. Base64 على السلك فقط. البايتات **لا تركب سحب الدلتا** وتُجلب عند الفتح بـ`GET /api/attachments/<gid>` ثم تُخبَّأ في `attachment_blobs` على جهاز العميل | [قرأت `services/api/data/api_data_attachments.dart:194-232`] |
| السياسة | 5 ميغا للملف، و10 ملفات للمستند، و**صور (jpeg/png/webp/gif/bmp) وPDF فقط** «قرار المالك §8.4»، والامتداد يُحوَّل إلى نوع بالاسم فقط | [قرأت `domain/models/attachment_policy.dart:17-54`] |
| المستندات المسموحة | تسعة: فاتورة مشتريات، مشتريات خارجية، مردود مشتريات، فاتورة مبيعات، قيد يومية، سند قبض، سند صرف، بطاقة أصل، طلب استبعاد أصل. **لا `sales_order` ولا `quotation` ولا `delivery_note`** | [قرأت `attachment_policy.dart:143-207`] |
| الصلاحيات | لكل مستند صلاحية عرضه وصلاحية تعديله، **ورُفض عمداً كود عام** `attachments_manage` (`attachment_policy.dart:108-113`). المضيف يفحص `requirePermission(…, entity.attachPermission)` **بلا `documentBranchId`** (`api_data_attachments.dart:39-41,176-178,207-209`) | [قرأت] |
| الفحص الأمني | `validateAttachment` يفحص النوع المُعلَن والحجم والعدد (`attachment_policy.dart:244-267`)، والمضيف يعيد حساب SHA-256 (`api_data_attachments.dart:117-131`). **لكنه يثق بـ`mimeType` المرسَل من العميل ولا يفحص البايتات السحرية** (`:97-111`)، ولا مضاد فيروسات | [قرأت] |
| الحذف | ناعم للوصف (`deletedAt`) و**نهائي للبايتات** في المعاملة نفسها، وإعادة الحذف ترد `false` | [قارئ `daos/attachments_dao.dart:276-289`]، والاختبار [قارئ `test/unit/attachments_dao_test.dart:174-206`، خصوصاً `:183-190` «البايتات تذهب»] |
| تنظيف البايتات | `purgeOrphanAttachmentBlobs` يحذف بايتات كل وصف محذوف أو مفقود | [قارئ `attachments_dao.dart:297`، الاختبار `:257-281`] |
| المزامنة | `attachments` في `pullTables` (`delta_pull_service.dart:293`)، و`branchScopedPullTables` (`:401`)، و`deltaOnlyTables` (`:562`)، وفي `_transactionalPullTables` على المضيف (`api_sync_pull_tables.dart:272`)، **وليس** في `_syncPullBranchColumn` (`:157-183`)، أي بلا قصّ بالفرع. والرفع والحذف عبر `cwi_sync_foundation.dart:127,142` وإعادة الصندوق الصادر `offline_sync_worker_replay_finance.dart:142` | [قرأت `api_sync_pull_tables.dart:157-183`، والباقي بالبحث] |
| الواجهة | `PicPosAttachmentsPanel` في ستّ شاشات (السندات، المشتريات الخارجية، المشتريات، استبعاد الأصل، بطاقة الأصل، القيود). **ليس في شاشة طلب البيع ولا العرض** [قرأت بالبحث: لا `Attachments` في `presentation/sales_orders_picpos` ولا `quotations_picpos`]، فبند `spec:789` (أ-13) **لم يُنفَّذ بعد** [استنتجت]. الكود `sales_orders_attach` معرَّف (`permission_codes.dart:970` [قارئ]) | — |
| الهاتف | التطبيقات `mobile/` و`mobile_pos/` و`mobile_admin/` و`mobile_warehouse/` لا تلمس `attachments`. `mobile/` يرسل صور مصاريف ميدانية إلى جدول سحابي مستقل `field_attachments` (`server/lib/src/db/migrations.dart:562`) بسقف 1 ميغا | [قارئ] |
| النسخ الاحتياطي | SQLite: نسخة إقلاع يومية للملف كله بـ`VACUUM INTO` (`backup_manager.dart:323-345` [قرأت])، فالمرفقات داخلة فيها. PG: لا نسخة تلقائية (`spec:527`، `dec:237`) | — |

**ما ينقص (`wf:53-58`، `wf:61-62`):** ملفات Word وExcel، وأنواع وأحجام وأعداد **تحددها الإدارة** لا ثوابت الكود (`wf:56`)، وفحص محتوى وملفات ضارة، ونسخ المرفق وتاريخه وقفل المعتمد، وحفظ «المرحلة» مع المرفق (`wf:55`)، وصلاحيات مستقلة للإضافة والتعديل والحذف والعرض والتنزيل (`wf:61`)، وإنفاذ الفرع، ومرفقات الطلب والعرض والإلغاء (`wf:50`)، والهاتف (`wf:54`: «على سطح المكتب والهاتف»).

**ما يتعارض مع المطلوب:**
- «صورة وPDF فقط» قرار مالك قائم (`attachment_policy.dart:27`)، والشركة تطلب Word وExcel (`wf:54`).
- الحذف النهائي للبايتات (اختبار `:183-190`) يعاكس «لا يسمح بحذف أو استبدال مرفق سبق اعتماده بصمت؛ تحفظ نسخه» (`wf:55`) في حالة المرفق المعتمد.
- الثقة بـ`mimeType` العميل تعاكس «فحص المحتوى» (`wf:56`).

### 1-ج العملات والشيكات الأجنبية

| البند | القائم | الدليل |
|---|---|---|
| العملات | `currencies` (`code`، `exchangeRate` «مقابل العملة الأساسية»، `decimalPlaces`، `isDefault`) و`exchange_rate_history` (`currencyId`، `rate`، `effectiveDate`) | [قرأت `tables/commercial_finance_tables.dart:121-147`] |
| العملة الأساسية | لا صف إعداد مستقل. `currencies.isDefault` و`ReceiptSettings.currencySymbol` (افتراضي `'JOD'`) | [قارئ `treasury_settings_tables.dart:176`] |
| **`commercial_papers`** | `amount REAL` وحده (`:65`)، و**لا عملة ولا سعر صرف ولا مبلغ أجنبي** (`:59-103`). و`paper_status_history` بلا أعمدة مزامنة (`:107-115`) **ولا يُسحب** [قرأت بالبحث: لا `'paper_status_history'` في قوائم السحب؛ يظهر في `offline_fallback_sync_service.dart:109` فقط] | [قرأت] |
| السندات | `safe_transactions.currencyId` و`exchangeRate` و`foreignAmount` قابلة للفراغ، و`amount` بالعملة الأساسية | [قارئ `treasury_settings_tables.dart:83-86`] |
| الفواتير والقيود | `currencyId` و`exchangeRate` لقطة حجز على الفاتورتين (`sales_purchase_tables.dart:168-169,316-317`)، وعلى رأس القيد فقط (`accounting_tables.dart:71-74`). **أسطر القيد بلا عملة** (`:102-111`)، و`payments` بلا عملة (`:582-608`) | [قارئ] |
| فرق الصرف المحقَّق | التحصيل المرتبط بفاتورة: المقيَّد على الفاتورة = `foreignAmount × سعر الحجز`، والفرق `foreign × (سعر الدفع − سعر الحجز)` إلى حساب 6313 مع تعديل رصيد الطرف | [قارئ `daos/sales_mutations_dao.dart:1329-1416`؛ المشتريات `purchase_payments_dao.dart:215-216`] |
| حسابات الفروق | 6313 «خسائر فروق العملة» **للربح والخسارة معاً** (لا حساب ربح مستقل)، والغرض `fx_gain_loss`. وإعادة التقييم في `fx_revaluation_dao.dart:127-382` | [قارئ `database_seeder_accounts.dart:279`، `accounting_dao_reads.dart:572`] |
| رصيد الطرف | `parties.balance` رقم واحد بالأساسية، و`parties.currencyId` موجود | [سابق `impact:202`] |

**ما ينقص:** عملة الورقة وسعرها وتاريخه ومبلغها الأجنبي، وفرق الصرف عند تحصيل الورقة أو ارتدادها، و«اتجاه السعر وتاريخه» على الحركة (`fin:18`). وقواعد المحاسب كلها غائبة: «يجب توثيق أمثلة القيود قبل تثبيت التخزين» (`fin:19`).

**ما يتعارض:**
- سند القبض النقدي يقبل عملة أجنبية ولا يميّز العربون، والقرار «لا تغيير على تعدد العملات القائم» (`r4:93`، `dec` ش-8). فلا تعارض يُبنى عليه.
- و-10 يمنع العملة على العربون، والورقة الأجنبية **ليست** عربوناً بالضرورة، فلا تعارض في التخزين [استنتجت].

### 1-د التحصيل الجزئي للشيك

| البند | القائم | الدليل |
|---|---|---|
| التعطيل | `partialCollection` يرمي `kPartialCollectionDisabledMessage` ما دام `_cpPartialCollectionEnabled` = `false` (getter لا const)، والمضيف يرد 409 `partial_collection_disabled` | [قرأت `daos/commercial_papers_dao.dart:997-1017`، `daos/commercial_paper_cash_account_dao.dart:79-85`، `services/api/data/api_data_commercial_papers.dart:250,264`] |
| التنفيذ القديم المحفوظ | `_cpPartialCollectionLegacy`: يرفض `cashed`/`cancelled` فقط (`:249-251`)، و**يكتب `amount = remaining` فوق المبلغ** (`:260-264`)، ويُدرج تاريخاً بـ`toStatus='partial_collected'` والحالة لا تتغير (`:267-276`)، وقيد **مدين `cash` دائماً / دائن `notes_receivable`** ولو كانت الورقة صادرة أو مودعة (`:278-298`)، و**يتخطى القيد صامتاً** إن غاب الربط (`:280`)، بلا `globalId` حتمي، **وبلا حركة خزنة** | [قرأت `commercial_paper_cash_account_dao.dart:238-301`] |
| العيب 3 (`p4:200`) | الكتابة فوق المبلغ، وغياب الخزنة، والنقد دائماً، وقبول `collected/bounced/endorsed`، والتخطي الصامت، وغياب المعرّف الحتمي | [سابق] |
| العيب 4 (`p4:201`) | الكشف يعرض إنشاء الورقة بـ`paper.amount` **الحالي** (`party_transactions_dao.dart:327`) بينما الرصيد خُفِّض بالأصل، فيفترقان بالمبلغ المحصَّل جزئياً | [سابق] |
| تفاعل مع إصلاح bcf0559f | الإلغاء وإعادة الإيداع يعكسان أو يعيدان **`paper.amount`** (`commercial_paper_cash_account_dao.dart:185,229,231`). لو عاد الجزئي بالكتابة فوق المبلغ لعكس الإلغاء المتبقي فقط، أي صحيحاً عرضاً، بينما يبقى الكشف مفترقاً | [قرأت] |
| الدورات | فعل القيد الحتمي مرقَّم بدورة إعادة الإيداع من عدّ صفوف `paper_status_history` (`:110-140`) | [قرأت] |
| الحالات | الحالات الحيّة الواردة `pending/in_portfolio/deposited/deposited_for_collection` (`:71-76`). تعليق الجدول يذكر `partially_cashed` (`commercial_finance_tables.dart:72`) ولا يكتبها كود | [قرأت؛ سابق `p4:31`] |

### 1-هـ الترحيل والمزامنة وحارس الميزات (النمط المتّبع في 201)

| البند | القائم | الدليل |
|---|---|---|
| نقطة الترحيل | كتلة `if (from < 201)` داخل `epoch_3_v196_v205.dart`، والملف يقول «تُضاف الخطوات هنا حتى v205» (`:5-6`). كل خطوة في `_safeMigrate` مستقل لأن الترقية **ليست داخل معاملة** (`:54-60`) | [قرأت `migrations/epoch_3_v196_v205.dart:1-90`] |
| ملف المخطط | `schema_v201.dart`: `kV201AddedColumns` (39 عموداً)، `addV201Columns` يمرّ على `_dmAddColumns` بفحص `PRAGMA`، و`ensureSchemaV201` كل إقلاع (أعمدة SQLite، وفهارس خام، وفريدة بعد فحص التكرار، وملء شرطي)، ويحرس التطابق `schema_v201_columns_guard_test` | [قرأت `data/database/schema_v201.dart:1-140`] |
| النسخة قبل الترحيل | إلزامية. فشلها يرمي `PreMigrationBackupFailedException` ولا تُمسّ القاعدة، والرجوع إلى إصدار أقدم مرفوض بـ`DatabaseTooNewException` | [قارئ `database_migrations.dart:113-152`] |
| PG | لا يمرّ بـ`onUpgrade`، والأعمدة من المطابقة، و`ensureSchemaV201` في `runBeforeOpen` بعدها | [قارئ `database.dart:760-777`، `database_startup.dart:54-101`] |
| `columnsAddedAt` | مفتاح 201 فقط (38 عموداً)، والجداول الجديدة لا تُدرج | [قرأت `services/api/client_schema_gate.dart:30-81`] |
| `kRetiredSyncTables` | الجداول الخمسة المتقاعدة يرد سحبها بقائمة فارغة ناجحة | [قرأت `services/sync/retired_sync_tables.dart:9-15`] |
| `HostSchemaFeatureGuard` | `requiredHostSchema = 201` **ثابت واحد لكل الميزات**، والمخطط المجهول يعني التعطيل (فشل مغلق). الميزات أربع (`deliveryNotes`، `individualBranchGrants`، `salesOrderFields`، `quotationFields`) | [قرأت `services/host_schema_feature_guard.dart:13-62`] |
| القصّ بالفرع | `_syncPullBranchColumn`: `sales_invoices`، `purchase_invoices`، `journal_entries`، `stock_movements`، `warehouses`، `safes`، `branches(id)`، `delivery_notes`. **وليس فيها** `sales_orders` ولا `quotations` ولا `commercial_papers` ولا `attachments` | [قرأت `api_sync_pull_tables.dart:157-183`] |
| ترتيب السحب | `roles:68`، `currencies:69`، `safes:74`، `branches:89`، `users:93`، `parties:103`، `sales_invoices:113`، `sales_orders:116`، `quotations:118`، `journal_entries:120`، `safe_transactions:121`، `commercial_papers:122`، `employees:193`، `delivery_notes:219`، `approval_workflows:266`، `approval_requests:286`، `attachments:293` | [قرأت أسطر `delta_pull_service.dart`] |
| الكتابة على المضيف فقط | إذن التسليم والمنح الفردية بلا صندوق صادر، ومسارات `POST` تلفّها `withBroadcast`، وحالة إعادة تُسقط الصف الشارد | [قارئ `api_delivery_notes_handler.dart:5-11,169-174`، `offline_sync_worker_replay_admin.dart:384-396`] |

## 2. التصميم المشترك لـ202 (الترحيل، المزامنة، الحارس، التوافق)

### 2-أ أنماط 201 السارية بلا تغيير (`spec:104-123`)

الأنماط:
- أعمدة المزامنة الخمسة تُكتب صراحة في كل جدول مزامَن: `global_id`، `last_modified_at`، `deleted_at`، `origin_client_id`، `row_version`.
- `created_at INTEGER`، ولا `updated_at`.
- التواريخ المضافة بـ`ALTER` نوعها `INTEGER` (F18).
- لا CHECK على عمود مضاف بـ`ALTER`.
- لا CHECK على قائمة نصية مفتوحة في جدول مزامَن.
- الفهارس الفريدة الجزئية خام في `ensureSchemaV202()`.
- لا `@DriftAccessor` جديد.

**قاعدة المفاتيح الأجنبية F3:** FK الجدول الجديد مسموح فقط إلى جدول تتحقق فيه ثلاثة شروط: (1) يُسحب قبله، (2) لا يُقصّ بالفرع أضيق من الابن، (3) لا يُحذف صلباً. ما عدا ذلك مرجع منطقي.

**نتائج القاعدة على جداول 202:** الجداول الجديدة تُسحب في آخر `pullTables` (بعد `attachments:293`)، فكل الآباء قبلها. وثلاثة آباء مقصوصة بالفرع: `safes` و`journal_entries` و`branches`، فـ**أي إشارة إليها من جدول غير مقصوص تبقى منطقية بلا FK**. أما `users` و`roles` و`currencies` و`commercial_papers` وجداول 202 بعضها إلى بعض فـFK فيها آمن، لأنها غير مقصوصة، وتُسحب قبلها، ولا حذف صلب لها [قرأت `api_sync_pull_tables.dart:157-183`؛ عدم الحذف الصلب لـ`commercial_papers` و`currencies`: لم أتحقق].

### 2-ب الترحيل 201 ← 202

**الملف:** `data/database/schema_v202.dart` (part) على نمط `schema_v201.dart`، بمحتوى ثلاثة أجزاء: `kV202AddedColumns`، و`addV202Columns()`، و`ensureSchemaV202()`. الجداول الجديدة في ملفين جديدين: `tables/workflow_tables.dart` و`tables/paper_collection_tables.dart`.

**الكتلة:** `if (from < 202)` تُلحق في `migrations/epoch_3_v196_v205.dart` بعد كتلة 201. كل خطوة في `_safeMigrate` بوسم مستقل، والترتيب كالتالي:

1. **`'v202 workflow tables'`:** `m.createTable` لكل جدول بغلاف مستقل يتسامح مع `isIdempotentMigrationError`، بترتيب الآباء أولاً: `wfDefinitions`، `wfDefinitionVersions`، `wfInstances`، `wfTasks`، `wfEvents`، `wfDelegations`، `wfNotifications`.
2. **`'v202 paper collections table'`:** `m.createTable(paperCollections)`.
3. **`'v202 added columns'`:** `addV202Columns` على أربعة جداول (§7-ب): `attachments` (8)، `commercial_papers` (4)، `users` (1)، `branches` (1).
4. **`'v202 schema ensure'`:** `ensureSchemaV202()`. يُستدعى أيضاً من `onCreate` ومن `runBeforeOpen` بعد مطابقة PG، على نمط `spec:516-518`. يقوم بثلاثة أمور:
   - **الفهارس الخام:** العادية `IF NOT EXISTS`، والفريدة الجزئية بعد فحص التكرار، وفشلها يُسجَّل ولا يوقف الإقلاع.
   - **ملء شرطي متساوي الأثر:** `attachments.version_no` يملؤه الافتراضي 1. `attachments.scan_status = 'legacy'` حيث `IS NULL`، أي مرفق قديم لم يُفحص، فيُعرض بشارة ولا يُحذف. لا ملء لـ`locked_at`، فالمرفقات القديمة غير مقفلة لأن لا محرك قبل 202. لا ملء لعملة الأوراق: الفراغ يعني العملة الأساسية، كما في `safe_transactions` اليوم.
   - **جرد قراءة فقط:** الأوراق التي عليها صفوف `paper_status_history.to_status = 'partial_collected'` تُكتب في `v202_legacy_partial_papers_baseline` بصيغة `{count, paper_ids, sum_from_notes_if_parseable}`، **دون مساس بـ`amount`**. التفصيل في §6-هـ.
5. **`'v202 permissions'`:** الأكواد الجديدة (§3-ح، §4-و، §6-و) تُمنح على نمط م-17 بالفرق وحده. تُحفظ قائمة الأكواد المعروفة وتُختم البصمة، **ولا يُعاد ما نزعه المشغّل** (`wf:47`، `spec:476`). الاستثناء الوحيد نقل الحقوق لا منحها: حامل `quotes_manage` يأخذ أكواد العرض المقسومة الخمسة، فقدرته لا تزيد ولا تنقص (§3-ح).
6. **`'v202 settings defaults'`:** `INSERT OR IGNORE` لثلاث مجموعات:
   - مفاتيح سياسة المرفقات بقيم **مطابقة للسلوك الحالي**: `image/*`+PDF، و5 ميغا، و10 ملفات (§4-أ).
   - `wf_enabled__<document_type>` = `0`.
   - `papers_partial_collection_enabled` = `0` و`papers_foreign_currency_enabled` = `0`.

   **الترقية لا تغيّر أي سلوك**، والتفعيل قرار إداري بعدها.
7. **`'v202 retired approval tables marker'`:** مشروط بقرار ق-م5 (§8). إن تقاعدت جداول المحرك القديم الأربعة فهي تبقى فعلياً ولا `DROP`، تماماً كالحجوزات في 201 (`spec:392-440`). وتُكتب العلامة `v202_retired_approval_tables_pending_drop`.
8. **لا `DROP` ولا مساس بأرصدة أو قيود.**

**السجل والإصدار:** `schemaVersion => 202` (`database.dart:676`)، و`kMaxSupportedSchemaVersion = 202` (`schema_version_limit.dart:7`)، وفقرة v202 في `database_schema_history.dart`.

**مفاتيح `settings` المحلية للجهاز** (تُضاف إلى `kDeviceLocalSettingKeys`): `v202_legacy_partial_papers_baseline`، `v202_known_permission_codes`، `v202_retired_approval_tables_pending_drop`. **أما مفاتيح السياسة** (`wf_enabled__*`، `attachments_*`، `papers_*`) فقرار شركة يُزامَن كـ`invoice_edit_policy` (`invoice_edit_policy.dart:11-15` [قرأت]).

**النسخة الاحتياطية:**
- **SQLite:** `takePreMigrationBackup` إلزامي قبل أي خطوة كما اليوم. والمرفقات داخل الملف، فتشملها النسخة ما دام التخزين داخل القاعدة.
- **PG:** `scripts/backup_postgres.ps1` يدوياً بند في دليل الترقية (`spec:527`).
- **إن اعتُمد مخزن الملفات (§4-ب):** النسخة تشمل مجلد المرفقات، وهذا كود ودليل تشغيل لا مخطط.

**الاختبارات الواجبة** (تُكتب فاشلةً أولاً):

| الاختبار | ما يثبته |
|---|---|
| `schema_v202_columns_guard_test` | تطابق `kV202AddedColumns` مع الأصناف ومع `columnsAddedAt[202]` |
| `schema_v202_migration_test` (`buildV201File` على نمط `buildV200File`) | `runOnUpgrade(201,202)` مرتين بلا تكرار؛ عدد `journal_entries` وأرصدة `parties` وعدد `attachment_blobs` قبل وبعد متساوية؛ الأوراق المحصَّلة جزئياً قديماً لم يتغير `amount` لها والجرد مكتوب؛ أكواد كل مستخدم قبل = بعد ما عدا الجديدة؛ المنزوعة لا تعود؛ إقلاع `onCreate` جديد ينجح |
| `migration_numbering_test` (قائم) | وسوم v202 فريدة |
| القاعدة الكبيرة L2 | `compare_baselines -ExpectedUserVersionAfter 202` بلا VIOLATION |
| PG على 55432 | `picpos_qa_v202_fresh` و`_upgrade` |
| `older_client_201_compat_test` | جدول §2-هـ |

### 2-ب-1 لماذا لا CHECK على `status` في جداول المحرك

حالات المحرك نصّ الشركة (`wf:24`)، لكن قيمة جديدة من مضيف أحدث تُرفض على عميل أقدم لو وُضع CHECK (`spec:120`). فالقيم تُفرض في الكاتب ويثبتها اختبار. **CHECK مسموح فقط** على تماسك صف جديد في جدول جديد: `paper_collections.amount > 0`.

### 2-ج المزامنة

| الجدول | يُسحب؟ | الموضع في `pullTables` | قصّ بالفرع | `_transactionalPullTables` / `branchScopedPullTables` | الكتابة |
|---|---|---|---|---|---|
| `wf_definitions`، `wf_definition_versions` | نعم، دلتا فقط | بعد `attachments` | **لا** (`branch_id = 0` تعني الكل، ويحتاجها كل جهاز لعرض المسار) | لا (إعداد مرجعي) | المضيف فقط |
| `wf_instances`، `wf_tasks`، `wf_events` | نعم، دلتا فقط | بعد `wf_definition_versions` بالترتيب | **لا**، كمستنداتها `sales_orders` و`quotations` غير المقصوصة اليوم [قرأت `:157-183`]. قصّ المحرك أضيق من المستند لا معنى له ويكسر FK | **نعم** (بيانات عمل: لا تُسلَّم بلا توكن) | المضيف فقط |
| `wf_delegations` | نعم، دلتا فقط | بعد `wf_events` | لا | نعم | المضيف فقط |
| `wf_notifications` | **لا يُسحب** (جدول مضيف بلا أعمدة مزامنة، كـ`notifications` القائم) | — | — | — | المضيف فقط، وتُقرأ عبر `GET /api/wf/notifications` |
| `paper_collections` | نعم، دلتا فقط | بعد `wf_*` (آباؤه `commercial_papers:122` و`users:93` قبله) | **لا**، كأمّه `commercial_papers` | نعم | المضيف فقط |

**التسجيل في القوائم** (بنمط `spec:199-208`)، لكل جدول مزامَن أعلاه:
- `_syncHardenedTables`، و`_syncPullTables`، و`deltaOnlyTables`، و`namespacedTables`، و`DeltaPullReconcile.parentFks` للإشارات المنطقية.
- `web_table_policy`: لـ`wf_*` الكود `anyOf({'wf_reports','wf_review'})`، ولـ`paper_collections` الكود `anyOf({'treasury_view'})` [لم أتحقق من اسم كود الأوراق].
- `_transactionalPullTables` و`branchScopedPullTables` بتساوٍ صارم يحرسه اختبار (`spec:278`).
- **لا** في `kFinancialSyncTables`، ما عدا `paper_collections` [لم أتحقق من معنى القائمة؛ يُفحص قبل الإدراج].

**الكتابة على المضيف فقط، بلا صندوق صادر.** السبب نص الشركة: «منع قرارين متعارضين أو تكرار الانتقال عند التزامن أو إعادة الإرسال… بشكل ذري» (`wf:45`)، و«ضغط متكرر… وانقطاع الاتصال؛ قرار وانتقال واحد فقط» (`wf:76`). والصندوق الصادر يعيد العملية بعد ساعات على حالة تغيّرت. ويُضاف لكل جدول حالة في `offline_sync_worker_replay_*` تُسقط الصف الشارد وتسجّله، على نمط `offline_sync_worker_replay_admin.dart:384-396`. **والعميل المنقطع لا يوافق**، فتظهر له رسالة «يتطلب الاتصال بالخادم».

**مرفقات 202:** مسارها القائم (رفع عبر المعترض، والإعادة في الصندوق الصادر) يبقى. يُضاف إليه رفض المضيف لما لا يجتاز الفحص (§4-ج)، ورفضه حذف المرفق المقفل (§4-هـ) بـ409 نهائي يصنّفه الصندوق الصادر رفضاً نهائياً لا يُعاد [لم أتحقق من `isTerminalBusinessConflict` للمرفقات].

### 2-د حارس الميزات (`HostSchemaFeatureGuard`)

**تعديل كود لا مخطط:**
- `requiredHostSchema` الثابت يصير خريطة `feature → schema`: ميزات 201 الأربع = 201، والجديدة = 202. وتبقى قاعدة «المخطط المجهول = معطَّلة».
- الرسالة تُشتق من الخريطة: «تتطلب ترقية الخادم إلى 202».

**الميزات الجديدة:**

| الميزة | ما يُعطَّل على عميل 202 مع مضيف 201 |
|---|---|
| `workflowEngine` | كل شاشات سير العمل، وزر «إرسال للموافقة». يبقى الاعتماد الحالي بمستوى واحد (`wf:47`) |
| `attachmentVersions` | الاستبدال بنسخة، وعرض شارة القفل والفحص. الرفع والعرض بالسياسة القديمة يبقيان |
| `attachmentExtendedTypes` | اختيار Word وExcel، ومرفقات الطلب والعرض والإذن |
| `partialChequeCollection` | زر التحصيل الجزئي وعكسه |
| `foreignCheques` | حقل العملة في استلام الورقة |

**والعكس:** عميل 201 مع مضيف 202 لا يملك الحارس الجديد، فيُحكم على المضيف (§2-هـ).

### 2-هـ توافق العميل 201 مع المضيف 202

| الحالة | ما يحدث | ما يُبنى / الحكم |
|---|---|---|
| **سحب عميل 201 من مضيف 202** | `X-Client-Schema: 201`. المضيف يجرّد الأعمدة الأحدث | **`columnsAddedAt[202]` (14 عموداً):** `attachments{version_no, supersedes_global_id, locked_at, stage_key, scan_status, scanned_at, deleted_by, delete_reason}`، `commercial_papers{currency_id, exchange_rate, foreign_amount, exchange_rate_date}`، `users{manager_user_id}`، `branches{manager_user_id}`. الجداول الجديدة لا يطلبها 201. وإن تقاعدت جداول المحرك القديم دخلت `kRetiredSyncTables` فيرد سحبها بقائمة فارغة ناجحة |
| **عميل 201 يعتمد طلباً أو عرضاً** في فرع فعّل المسار لنوعه | المسار القديم `PUT /api/sales-orders/<id>/status` بـ`confirmed`، وحالة العرض `approved` | **يُرفض** 409 `workflow_required` برسالة «هذا المستند يخضع لمسار موافقات؛ حدّث التطبيق وأرسله للموافقة». السماح يتجاوز مرحلة إلزامية (`wf:22`، `wf:73`) |
| **عميل 201 يعدّل طلباً قيد المراجعة** | `PUT` الطلب بحمولته | **يُرفض** 409 `document_frozen` (`wf:37`: «تجميد النسخة المقدمة»). وتعديل المعتمد بصلاحية `sales_orders_edit_approved` **يُقبل** ويُبطل الموافقة (§3-د)، لأنه سلوك 201 المسموح نفسه |
| **عميل 201 يلغي طلباً قيد المراجعة** | المسار القائم بسبب إلزامي | **يُقبل**، ويغلق المضيف المهام ويكتب حدث `cancel` (`wf:51`) |
| **عميل 201 يرفع مرفقاً** | حمولة بلا الأعمدة الجديدة | يُقبل: `version_no = 1`، و`stage_key` من المسار الجاري إن وُجد، والفحص على المضيف دائماً (§4-ج). وعميل 201 يرسل الصور وPDF فقط بسياسته المحلية |
| **عميل 201 يحذف مرفقاً مقفلاً** | `POST /api/attachments/delete` | **يُرفض** 409 `attachment_locked` نهائياً (`wf:55`). واليوم «حذف ما لا وجود له نجاح» (`api_data_attachments.dart:168-173` [قرأت]) فيبقى |
| **عميل 201 يرى ورقة محصَّلة جزئياً** | لا يعرف `paper_collections` | يعرض المبلغ الأصلي غير محصَّل في قسم الكشف، **وهو مبالغة في «غير المحصَّل» لا فقد بيانات**، والرصيد نفسه صحيح لأن الجزئي لا يحرّك `parties.balance` (§6). يُقبل مؤقتاً، وترتيب الترقية: المضيف ثم العملاء خلال أيام |
| **عميل 201 يحصّل كلياً ورقة محصَّلة جزئياً** | `changePaperStatus(collected)` عبر المضيف | المضيف 202 يقيّد **المتبقي** لا `amount`، فهو صحيح (§6-ج) |
| **عميل 201 يستلم ورقة** | بلا عملة | تُسجَّل بالأساسية، كما اليوم |
| **عميل 201 يرى ورقة أجنبية** | `currency_id` مجرَّد | يعرض `amount` بالأساسية، وهو صحيح لأن `amount` يبقى بالأساسية (§5-أ) |
| **هواتف M1 (الكاشير والمستودع)** | لا تلمس المحرك ولا المرفقات (§1-ب) | لا تغيير في العقد |
| **عميل أقدم من 195** | 426 كما اليوم | — |

**ما يتجاهله 201 بأمان:** الأعمدة المجرَّدة، والجداول الجديدة، والإشعارات.
**ما يُرفض على المضيف:** الاعتماد المباشر لمستند يخضع لمسار، وتعديل المجمَّد، وحذف المرفق المقفل، والملف غير المجتاز للفحص.
**ما لا يُرفض ويُقبل نقصه:** عرض «غير المحصَّل» على عميل 201.

## 3. سير العمل والموافقات V3

### 3-أ ما قالته الشركة (بالإشارة لا بالنسخ) ثم قرار التصميم

| المحور | نص الشركة | التصميم |
|---|---|---|
| النموذج | «محرك مركزي… قابل للتفعيل حسب الشركة والفرع ونوع المستند. تحدد الإدارة مسار العمل والأدوار وترتيبها دون تعديل الكود. لا يفرض… سلسلة موافقات ثابتة» (`wf:5`) | **مسارات قابلة للضبط بإصدارات**، لا مرحلة واحدة. التعطيل هو الافتراضي لكل نوع مستند، فيبقى السلوك الحالي |
| المراحل | لكل مرحلة: اسم، ومسؤول أو مجموعة، وبديل مفوَّض، وشرط دخول، ونوع الموافقة، ومهلة وتنبيه، ومسار الإعادة أو الرفض، ومعاينة قبل النشر (`wf:17`) | مواصفة المسار JSON في صف إصدار غير قابل للتعديل بعد النشر (§3-ب)، ومحقِّق نقي يمنع الدورات والمراحل بلا مسؤول والنهايات غير القابلة للوصول (`wf:45`) |
| أنماط الموافقة | تسلسلي، ومتوازٍ (يكفي واحد أو يلزم الجميع)، وشرطي بنوع العملية أو الفرع أو الخصم أو طريقة الدفع أو حالة الائتمان، **بلا سقف قيمة حسب الموظف** (`wf:20`) | المرحلة `mode: sequential\|parallel` و`quorum: any\|all`، وشرط الدخول تعبير مغلق على حقول مسمّاة في الكود لكل نوع مستند (§3-ب-2). **لا عتبة مبلغ لكل موظف** (يسقط `amountThreshold` القديم) |
| المسؤول | الدور، أو المستخدم، أو مدير الفرع، أو مدير الموظف من البيانات التنظيمية. وعند غياب مسؤول صالح يتوقف المسار ويُبلَّغ مدير النظام (`wf:18`) | أربعة أنواع إسناد (§3-ج). مدير الفرع ومدير الموظف **غير موجودين في البيانات اليوم** (§1-أ)، فيلزم عمودان (§7-ب). غياب المسؤول ⇒ توقّف مع إشعار، **لا تجاوز** |
| الإجراءات | إرسال، موافقة، رفض بسبب، إعادة بملاحظات، طلب معلومات، إعادة تعيين أو تفويض مضبوط، سحب. لا اعتماد ذاتي افتراضياً. لا تجاوز لمرحلة إلزامية إلا باستثناء موثَّق (`wf:22`) | الإجراءات العشرة في §3-د، ولكل منها كوده (§3-ح) |
| الحالات | مسودة، قيد الموافقة (باسم المرحلة)، معاد للتعديل، مرفوض، مكتمل الموافقات، مسحوب، ملغى. **منفصلة عن حالة المستند**، ولا حالة جديدة لإذن التسليم (`wf:24`) | `wf_instances.status`. المسودة = لا مثيل مفتوح، و`sales_orders.status` لا يُمسّ إلا بنقطتي ربط (§3-د) |
| التعديل أثناء المسار | تجميد المقدَّم؛ الإعادة ثم التعديل ثم إعادة الإرسال مع حفظ النسخة السابقة؛ التغيير الجوهري يبطل الموافقات المتأثرة؛ لا تعديل لفاتورة صادرة أو إذن (`wf:37`) | بصمة المستند `document_hash` على المثيل، ولقطة JSON في حدث الإرسال (§3-ب) |
| النطاق الأول | «طلبات البيع وعروض الأسعار»، والتوسع إلى المشتريات وسندات الصرف واسترداد العرابين والمردودات والتحويلات والموارد البشرية «لا يعتمد… دون موافقة الإدارة» (`wf:40`). المردود والصرف قبل الإصدار والترحيل (`wf:41`) | **المستندان فقط** يُفعَّلان في 202 (`sales_order`، `quotation`). والتصميم لا يحتاج عموداً على جدول أي مستند، فالتوسع لاحقاً **كود لا مخطط** (§3-ب-3) |
| التخزين | تعريف المسار وإصداراته، والمراحل والانتقالات والشروط، وتعيين الأدوار والمستخدمين، ونسخة تشغيل للمستند، ومهام الموافقة، وسجل القرارات والتفويضات والتنبيهات، مع معرّف الشركة والفرع ونوع المستند ومعرّفه ونسخته (`wf:43`) | سبعة جداول (§3-ب). «المراحل والانتقالات والشروط وتعيين الأدوار» داخل JSON الإصدار، ومبرّر ذلك في §3-ب-1 |
| التوافق | التعطيل يُبقي الاعتماد الحالي، ولا أثر رجعي، ولا منح تلقائي لصلاحية حساسة (`wf:47`) | §2-ب الخطوتان 5 و6، و§3-د |
| الأثر | «لا يتغير أثر المستند المالي أو المخزني بسبب سير العمل» (`wf:14`)، والمحاسب يراجع «دون إنشاء قبض أو قيد من الموافقة نفسها» (`wf:10`) | المحرك لا يستدعي `adjustStock` ولا `createJournalEntry` ولا `adjustPartyBalance`، ويحرسه اختبار عدّ صفوف كاختبار الإذن (`spec:189`) |

**ما لا أضيفه بلا سند من الشركة:**
- **قنوات إشعار خارجية** (بريد، SMS، Push): الشركة قالت «إشعار» و«تذكير» و«تصعيد» فقط (`wf:33`)، وتُقرأ داخل التطبيق.
- **سقف قيمة لكل موظف:** ممنوع نصاً (`wf:20`).
- **موافقة تلقائية بانتهاء المهلة:** ممنوعة نصاً (`wf:33`).
- **مُعرِّف الشركة:** لم أجد جدول شركات متعددة في القاعدة الواحدة [لم أتحقق بحثاً كاملاً]، فالقاعدة = الكيان (ق-ش4).

### 3-ب الجداول (7 جداول، 109 عموداً)

**الملف:** `tables/workflow_tables.dart` (part). البادئة `wf_` تفصلها عن `approval_*` القديم.

#### 3-ب-1 لماذا المراحل JSON في الإصدار لا جداول مستقلة

الحجج للـJSON:
- **الإصدار المنشور غير قابل للتعديل بالتعريف** (`wf:45`: «تثبيت إصدار المسار لكل طلب جارٍ»). صف واحد بـ`spec_json` و`spec_hash` يثبت ذلك ببصمة. أربعة جداول للمراحل والانتقالات والشروط والإسنادات لكل إصدار تحتاج نسخها صفاً صفاً عند كل نشر، ومنع تعديلها في أربعة كتّاب.
- **لا استعلام يحتاج المراحل علائقياً:** «من عليه مهمة» يُقرأ من `wf_tasks` (الإسناد يُجسَّد عند إنشاء المهمة)، و«اسم المرحلة» من JSON الإصدار المثبَّت.
- **سابقة قائمة:** `approval_workflows.conditionRules` JSON [قرأت `enterprise_tables.dart:103-105`].
- **المزامنة أبسط:** صف واحد لكل نشر.

**الكلفة المقبولة:** مراجع الأدوار والمستخدمين داخل JSON بلا FK. فتُكتب بـ`global_id` لا برقم محلي (القيد ب-2/3، `spec:826`)، ويتحقق المحقِّق من وجودها **عند النشر**، ويُفحص غيابها **عند التشغيل** فيتوقف المسار ويُبلَّغ (`wf:18`).

#### 3-ب-2 مواصفة `spec_json` (يحرسها محقِّق نقي `WorkflowSpecValidator` في `domain/`)

```
{ "stages": [ { "key": "coord", "name": "منسق المبيعات", "mode": "sequential",
    "quorum": "any|all",
    "assignees": [ {"type": "role|user|branch_manager|employee_manager", "ref": "<global_id|null>"} ],
    "fallback": {"type": "user|role", "ref": "<global_id>"},       // البديل المفوَّض (wf:17)
    "entry": {"all": [ {"field": "has_discount", "op": "eq", "value": true} ]},   // شرط الدخول
    "allow_self_approval": false, "mandatory": true,
    "sla_hours": 48, "remind_after_hours": 24, "escalate_to": {...},
    "on_return": {"to": "creator|<stage_key>"}, "on_reject": "terminate" } ],
  "on_substantive_change": "restart|from_first_affected_stage" }
```

- **قواعد المحقِّق:**
  - لا مرحلة بلا مُسنَد (مع `fallback`).
  - مفاتيح `key` فريدة، و`on_return.to` يشير إلى مرحلة سابقة أو إلى المنشئ (لا دورة إلى الأمام).
  - المرحلة الأخيرة قابلة للوصول، و`quorum: all` غير مسموح لإسناد `role` بلا أعضاء.
  - `allow_self_approval: true` لا يُقبل مع `mandatory: true` إلا بكود `wf_exception_manage` (§3-ح).
- **حقول الشروط** قائمة مغلقة في الكود لكل نوع مستند (`branch_id`، `payment_method`، `has_discount`، `discount_pct`، `credit_status`، `currency_id`، `order_source`)، وتطابق `wf:20` حرفياً. **لا `total` مقابل موظف.**

#### 3-ب-3 لماذا لا عمود على جداول المستندات (`revision`/`workflow_status`)

`spec:622` و`dec:350-352` أجّلا `revision` و`workflow_status` على الطلب والعرض إلى 202. **اقتراحي ألا يُضافا:**
- **التجميد والإبطال:** يكفيهما `wf_instances.document_hash`. هذا SHA-256 لتمثيل قانوني لـ«الحقول الجوهرية» لكل نوع مستند، معرَّف في الكود (ق-ش3)، يُحسب عند الإرسال ويُعاد حسابه عند كل تعديل.
- **حالة سير العمل:** تُقرأ من المثيل المفتوح بفهرس `(document_type, document_global_id)`.
- **«حفظ النسخة السابقة»** (`wf:37`): لقطة JSON كاملة في `payload_json` لحدث `submit`.
- **النتيجة: توسيع المحرك إلى أوامر الشراء والسندات والمردودات لاحقاً لا يحتاج `ALTER`، فلا 203 بسببه.** أما `revision` على كل جدول فيعني `ALTER` لكل نوع يُضاف، أي دورة توليد لكل توسع.

#### 3-ب-4 `wf_definitions` (12 عموداً): المسار لكل نوع مستند ونطاق فرع

| العمود | Drift | SQL | الافتراضي | القيود | السبب |
|---|---|---|---|---|---|
| `id` | `integer().autoIncrement()` | `INTEGER PK` | — | PK | `namespacedTables` |
| `name` | `text().withLength(max: 100)` | `TEXT NOT NULL` | — | — | «اسم المسار» (`wf:17`) |
| `document_type` | `text().withLength(max: 40)` | `TEXT NOT NULL` | — | — | `sales_order`/`quotation` في 202. نص لا CHECK، لأنه يتسع لاحقاً |
| `branch_id` | `integer().withDefault(const Constant(0))` **بلا FK** | `INTEGER NOT NULL DEFAULT 0` | 0 | — | 0 = كل الفروع، ومسار فرع محدد يغلبه. بلا FK لأن الصفر ليس فرعاً ولأن `branches` مقصوص (نمط `user_branch_permissions.branch_id`، `spec:241`) |
| `is_active` | `boolean().withDefault(const Constant(false))` | `INTEGER NOT NULL DEFAULT 0` | false | — | «حالة التفعيل» (`wf:17`). التفعيل الفعلي يتطلب أيضاً `wf_enabled__<type>=1` |
| `created_by` | `integer().nullable().references(Users, #id)` | `INTEGER REFERENCES users(id)` | NULL | FK | — |
| `created_at` | `dateTime().withDefault(currentDateAndTime)` | `INTEGER NOT NULL` | الآن | — | — |
| الخمسة | §2-أ | | | | — |

فهرس خام فريد جزئي: `ux_wf_def_type_branch(document_type, branch_id) WHERE deleted_at IS NULL`، فلكل نوع ونطاق مسار واحد.

#### 3-ب-5 `wf_definition_versions` (15 عموداً): الإصدار المنشور غير القابل للتعديل

| العمود | Drift | SQL | الافتراضي | القيود | السبب |
|---|---|---|---|---|---|
| `id` | `integer().autoIncrement()` | PK | — | — | — |
| `definition_id` | `integer().references(WfDefinitions, #id)` | `INTEGER NOT NULL REFERENCES wf_definitions(id)` | — | FK (الأب قبله، وغير مقصوص) | — |
| `version_no` | `integer()` | `INTEGER NOT NULL` | — | — | «إصدارات» (`wf:43`) |
| `status` | `text().withDefault(const Constant('draft'))` | `TEXT NOT NULL DEFAULT 'draft'` | draft | بلا CHECK | `draft` يُعدَّل، `published` مجمَّد، `retired` لا تُبدأ منه مثيلات جديدة وتكمل الجارية (`wf:45`). نشر إصدار يُقاعد السابق في معاملة واحدة |
| `spec_json` | `text()` | `TEXT NOT NULL` | — | — | §3-ب-2 |
| `spec_hash` | `text().withLength(min: 64, max: 64)` | `TEXT NOT NULL` | — | — | SHA-256 لـ`spec_json`. الكاتب يرفض تعديل `published`، ويثبته اختبار بأن البصمة بعد النشر ثابتة |
| `published_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | — |
| `published_by` | `integer().nullable().references(Users, #id)` | FK | NULL | — | صلاحية `wf_publish` مستقلة عن `wf_design` (`wf:35`) |
| `created_by` | `integer().nullable().references(Users, #id)` | FK | NULL | — | — |
| `created_at` | `dateTime().withDefault(currentDateAndTime)` | `INTEGER NOT NULL` | الآن | — | — |
| الخمسة | | | | | — |

الفهارس: خام فريد جزئي `ux_wf_ver(definition_id, version_no) WHERE deleted_at IS NULL`. وفريد جزئي آخر `ux_wf_ver_published(definition_id) WHERE status = 'published' AND deleted_at IS NULL`، أي إصدار منشور واحد.

#### 3-ب-6 `wf_instances` (20 عموداً): «نسخة تشغيل المستند»

| العمود | Drift | SQL | الافتراضي | القيود | السبب |
|---|---|---|---|---|---|
| `id` | PK | | | | — |
| `definition_version_id` | `integer().references(WfDefinitionVersions, #id)` | `INTEGER NOT NULL REFERENCES …` | — | FK | **الإصدار مثبَّت للمثيل** (`wf:45`) |
| `document_type` | `text().withLength(max: 40)` | `TEXT NOT NULL` | — | — | — |
| `document_global_id` | `text()` | `TEXT NOT NULL` | — | — | المرجع بين الأجهزة (القيد ب-2/3 و9، `spec:826,832`) |
| `document_number` | `text().nullable()` | `TEXT` | NULL | — | لقطة للوحة والبحث برقم الطلب (`wf:64`، `wf:66`) بلا ضمّ |
| `party_id` | `integer().nullable()` **بلا FK** | `INTEGER` | NULL | — | لقطة «العميل» للوحة (`wf:64`). بلا FK لأن `parties` مقيَّد بـ`PartyVisibility` [سابق `dec`] |
| `branch_id` | `integer().nullable()` **بلا FK** | `INTEGER` | NULL | — | فرع المستند. **عليه تُفحص كل صلاحية** (`requirePermission(…, documentBranchId:)`)، وبلا FK لأن `branches` مقصوص |
| `status` | `text().withDefault(const Constant('in_review'))` | `TEXT NOT NULL DEFAULT 'in_review'` | in_review | بلا CHECK | `in_review`/`returned`/`rejected`/`approved`/`withdrawn`/`cancelled`، و«المسودة» = لا مثيل مفتوح (`wf:24`) |
| `current_stage_key` | `text().nullable()` | `TEXT` | NULL | — | «قيد الموافقة (مع اسم المرحلة الحالية)» |
| `document_hash` | `text().withLength(min: 64, max: 64)` | `TEXT NOT NULL` | — | — | بصمة الحقول الجوهرية عند آخر إرسال (§3-ب-3) |
| `started_by` | `integer().references(Users, #id)` | `INTEGER NOT NULL REFERENCES users(id)` | — | FK | المنشئ/المرسِل، **ومنه يُمنع الاعتماد الذاتي** |
| `started_at` | `dateTime()` | `INTEGER NOT NULL` | — | — | — |
| `completed_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | متوسط زمن الاعتماد في اللوحة (`wf:31`) |
| `last_event_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | «آخر إجراء وتاريخه» (`wf:64`) |
| `created_at` | الافتراضي الآن | | | | — |
| الخمسة | | | | | — |

**الفهارس:**
- `@TableIndex` `idx_wfi_doc(document_type, document_global_id)` و`idx_wfi_status(status, current_stage_key)`.
- خام فريد جزئي `ux_wfi_open_doc(document_type, document_global_id) WHERE status IN ('in_review','returned') AND deleted_at IS NULL`. **مثيل مفتوح واحد لكل مستند**، فإرسالان متزامنان لا ينشئان مسارين (`wf:45`).

#### 3-ب-7 `wf_tasks` (19 عموداً): مهام الموافقة

| العمود | Drift | SQL | الافتراضي | القيود | السبب |
|---|---|---|---|---|---|
| `id` | PK | | | | — |
| `instance_id` | `integer().references(WfInstances, #id)` | `NOT NULL REFERENCES wf_instances(id)` | — | FK | — |
| `stage_key` | `text()` | `TEXT NOT NULL` | — | — | — |
| `round_no` | `integer().withDefault(const Constant(1))` | `INTEGER NOT NULL DEFAULT 1` | 1 | — | الجولة بعد كل إعادة إرسال، فتبقى مهام الجولات السابقة سجلاً |
| `assignee_user_id` | `integer().nullable().references(Users, #id)` | FK | NULL | — | المكلَّف باسمه (`wf:64`: «اسم المستخدم المكلف حالياً وليس المسمى الوظيفي فقط») |
| `assignee_role_id` | `integer().nullable().references(Roles, #id)` | FK | NULL | — | مهمة جماعية «غير مسندة» (`wf:65`). أحد العمودين على الأقل يكتبه الكاتب |
| `delegated_to_user_id` | `integer().nullable().references(Users, #id)` | FK | NULL | — | المفوَّض الفعلي إن سرى تفويض لحظة الإسناد |
| `status` | `text().withDefault(const Constant('open'))` | `TEXT NOT NULL DEFAULT 'open'` | open | بلا CHECK | `open`/`info_requested`/`approved`/`rejected`/`returned`/`cancelled`/`superseded` |
| `assigned_at` | `dateTime()` | `INTEGER NOT NULL` | — | — | «وقت وصول المهمة إليه» (`wf:64`) |
| `due_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | المهلة (`wf:17`) |
| `reminded_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | منع تكرار التذكير (`wf:45`) |
| `escalated_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | التصعيد **يضيف مُسنَداً بديلاً ولا يوافق** (`wf:33`) |
| `decided_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | — |
| `decided_by` | `integer().nullable().references(Users, #id)` | FK | NULL | — | المستخدم الفعلي، والمفوِّض في الحدث |
| الخمسة | | | | | لا `created_at` (`assigned_at` يغني) |

**الفهارس:** `@TableIndex` `idx_wft_instance(instance_id)`، و`idx_wft_user(assignee_user_id, status)`، و`idx_wft_role(assignee_role_id, status)`، و`idx_wft_due(status, due_at)`.
**منع القرار المزدوج:** `UPDATE wf_tasks SET status=? … WHERE id=? AND status IN ('open','info_requested')`، و`rowsAffected = 0` ⇒ 409 «سبق اتخاذ القرار».

#### 3-ب-8 `wf_events` (19 عموداً): سجل القرارات، إلحاق فقط

| العمود | Drift | SQL | الافتراضي | القيود | السبب |
|---|---|---|---|---|---|
| `id` | PK | | | | — |
| `instance_id` | `integer().references(WfInstances, #id)` | FK | — | — | — |
| `task_id` | `integer().nullable().references(WfTasks, #id)` | FK | NULL | — | — |
| `event_type` | `text().withLength(max: 30)` | `TEXT NOT NULL` | — | — | `submit`، `approve`، `reject`، `return`، `request_info`، `provide_info`، `reassign`، `delegate`، `withdraw`، `cancel`، `remind`، `escalate`، `invalidate`، `halt`، `exception_skip` |
| `actor_user_id` | `integer().references(Users, #id)` | `NOT NULL` FK | — | — | «المستخدم الفعلي» (`wf:35`) |
| `on_behalf_of_user_id` | `integer().nullable().references(Users, #id)` | FK | NULL | — | «والمفوض» (`wf:35`) |
| `stage_key` | `text().nullable()` | | NULL | — | — |
| `from_status` | `text().nullable()` | | NULL | — | — |
| `to_status` | `text().nullable()` | | NULL | — | — |
| `reason` | `text().nullable()` | | NULL | — | إلزامي في الكاتب للرفض والإعادة والإلغاء والاستثناء والسحب وإعادة التعيين (`wf:22`، `wf:66`) |
| `document_hash` | `text().nullable()` | | NULL | — | «وإصدار المستند» (`wf:35`) |
| `payload_json` | `text().nullable()` | | NULL | — | لقطة المستند عند `submit`، وهدف الإعادة، وتفاصيل التعيين |
| `idempotency_key` | `text().withLength(max: 64)` | `TEXT NOT NULL` | — | — | من `X-Idempotency-Key` للطلب. خام فريد جزئي `ux_wfe_idem(idempotency_key) WHERE deleted_at IS NULL`. **إعادة الإرسال لا تنتج قراراً ثانياً** (`wf:76`) |
| `created_at` | الافتراضي الآن | | | | — |
| الخمسة | | | | | — |

**«لا حذف لسجل الموافقات»** (`wf:35`): لا مسار تعديل ولا حذف في الكود، واختبار بنيوي يمنع `update(wfEvents)` و`delete(wfEvents)` في `lib/`. ولا مُشغِّل قاعدة يمنع `UPDATE`، لأن مشغّلات ختم المزامنة تحدّث الصف نفسه بعد الإدراج [استنتجت من `spec:111`]. **ولا يُكتب في `field_audit_logs`** لأن قديمه يُحذف صلباً (§1-أ).

**الربط بـ`field_audit_logs`:** يبقى لتعديلات **المستند** قبل/بعد (`ans:264`)، ويحمل `transactionId` = `idempotency_key` الحدث [لم أتحقق من دلالة `transactionId`].

#### 3-ب-9 `wf_delegations` (17 عموداً)

| العمود | Drift | الافتراضي | القيود | السبب |
|---|---|---|---|---|
| `id` | PK | | | — |
| `from_user_id` | `integer().references(Users, #id)` | — | FK | المفوِّض |
| `to_user_id` | `integer().references(Users, #id)` | — | FK | المفوَّض. **لا يُمنح صلاحية لا يملكها** (`wf:33`): يُفحص إسناده بصلاحياته هو في فرع المستند |
| `document_type` | `text().nullable()` | NULL = الكل | — | «النطاق» |
| `branch_id` | `integer().withDefault(const Constant(0))` بلا FK | 0 | — | «النطاق» |
| `starts_at` | `dateTime()` | — | — | «المدة» |
| `ends_at` | `dateTime()` | — | CHECK `ends_at > starts_at` (جدول جديد) | — |
| `reason` | `text().nullable()` | | | — |
| `created_by` | `integer().references(Users, #id)` | | FK | — |
| `revoked_at` | `dateTime().nullable()` | | | — |
| `revoked_by` | `integer().nullable().references(Users, #id)` | | FK | — |
| `created_at` | الآن | | | — |
| الخمسة | | | | — |

#### 3-ب-10 `wf_notifications` (7 أعمدة، **مضيف فقط بلا مزامنة**)

| العمود | Drift | القيود | السبب |
|---|---|---|---|
| `id` | PK | | — |
| `user_id` | `integer().references(Users, #id)` | FK | المستلم |
| `instance_id` | `integer().references(WfInstances, #id)` | FK | — |
| `event_id` | `integer().references(WfEvents, #id)` | FK | الحدث المسبِّب |
| `kind` | `text().withLength(max: 30)` | — | `task_assigned`، `returned`، `rejected`، `approved`، `reminder`، `escalated`، `halted`، `cancelled` |
| `read_at` | `dateTime().nullable()` | — | — |
| `created_at` | الآن | — | — |

فهرس خام فريد `ux_wfn(user_id, event_id, kind)`: «إرسال التنبيهات دون تكرار» (`wf:45`).

**لماذا بلا مزامنة:** آلية السحب تقصّ بالفرع لا بالمستخدم [قرأت `api_sync_pull_tables.dart:157-183`]، فلو سُحب الجدول لوصلت إشعارات الجميع إلى كل جهاز. والإشعار لا قيمة له بلا مضيف، فالإجراء نفسه يتطلب المضيف (§2-ج). العميل يقرؤه بـ`GET /api/wf/notifications?since=`، ويستطلعه بفاصل الفحص الدوري القائم لـ`/api/health` [لم أتحقق من فاصله]. وهو نمط `notifications` القائم (بلا مزامنة).

### 3-ج من يوافق، وربطه بصلاحيات الفرع (P3-ب1/ب2)

**يُجسَّد المُسنَد عند دخول المرحلة**، وتُكتب مهمة لكل مكلَّف، أو مهمة واحدة جماعية للدور:

| نوع الإسناد | الحلّ | مصدر البيانات |
|---|---|---|
| `user` | المستخدم بـ`global_id` | `users` |
| `role` | مهمة جماعية `assignee_role_id`، وأعضاؤها المؤهَّلون = المستخدمون الذين **مجموعتهم الفعلية في فرع المستند** هي الدور: `user_branch_access(U,B).role_id`، وإلا `users.role_id` (`spec:224-227`) | قائم منذ 201 |
| `branch_manager` | `branches.manager_user_id` لفرع المستند | **عمود جديد** (§7-ب). البديل بلا عمود: «من مجموعته في الفرع مدير فرع»، وهو يتعدد فيصير مهمة جماعية ويعتمد على اسم الدور |
| `employee_manager` | `users.manager_user_id` لمنشئ المستند | **عمود جديد** (§7-ب). لا بديل في البيانات اليوم |

**الأهلية عند كل قرار:** شرطان معاً (`wf:35`: «فصل الصلاحية العامة عن تعيين المهمة؛ يجب تحقق الشرطين معاً»)، ويُعاد فحصهما على المضيف عند كل إجراء لا عند الإسناد وحده:
1. **التعيين:** المستخدم هو `assignee_user_id`، أو `delegated_to_user_id` بتفويض ساري المدة والنطاق، أو عضو مؤهَّل في `assignee_role_id`.
2. **الصلاحية:** `ApiUserCtx.requirePermission(request, db, '<code>', documentBranchId: instance.branch_id)` [قرأت `api_user_context.dart:49-107`]، فالمنح والمنع الفرديان لكل فرع (`user_branch_permissions`، المنع يغلب) يسريان تلقائياً.

**غياب مسؤول صالح:** يقع حين لا مستخدم نشط مؤهَّل ولا بديل. عندها يُكتب حدث `halt` وإشعار `halted` لكل مدير نظام، ويبقى المثيل `in_review` **بلا مهمة مفتوحة**، فـ«متوقف» حالة مشتقة. **ولا تقدّم صامت** (`wf:18`). الحلّ إعادة تعيين بصلاحية `wf_reassign` وسبب (`wf:66`).

### 3-د الحالات والانتقالات (على نمط `salesOrderTransitionAllowed`)

**خريطة المثيل** (دالة نقية `wfInstanceTransitionAllowed(from, event)` في `domain/`، يستدعيها المضيف وحده):

| من | الحدث | إلى | الشرط |
|---|---|---|---|
| (لا مثيل) = مسودة | `submit` | `in_review` @ أول مرحلة تنطبق شروطها | `wf_submit` + المنشئ أو مخوَّل؛ مستند `draft`؛ مسار فعّال للنوع والفرع |
| `in_review` | `approve` (اكتمل نصاب المرحلة، وتوجد تالية) | `in_review` @ التالية | الأهلية (§3-ج)؛ **لا اعتماد ذاتي** ما لم يسمح المسار والمرحلة غير حساسة |
| `in_review` | `approve` (آخر مرحلة) | `approved` | كالسابق. **ثم في المعاملة نفسها:** فحص السقف الائتماني القائم (`api_sales_order_status.dart:73-91`، `wf:77`)، ثم كتابة `sales_orders.status='confirmed'` و`approved_at/approved_by`، أو `quotations.status='approved'`. فشل السقف ⇒ لا انتقال ويُسجَّل |
| `in_review` | `reject` | `rejected` (نهائي للمثيل) | سبب إلزامي. المستند يبقى `draft` |
| `in_review` | `return` | `returned` | سبب وملاحظات، والهدف `on_return` |
| `returned` | `submit` (إعادة إرسال) | `in_review` @ هدف الإعادة، أو من المرحلة المتأثرة بحسب `on_substantive_change` | `round_no + 1`، وبصمة جديدة، ومهام الجولة السابقة `superseded` |
| `in_review` | `request_info` / `provide_info` | `in_review` (المهمة `info_requested` ثم `open`) | — |
| `in_review` أو `returned` | `withdraw` | `withdrawn` | المنشئ + `wf_withdraw`؛ المستند يعود `draft` |
| أي غير نهائي | `cancel` | `cancelled` | إلغاء **المستند** بالمسار القائم (سبب إلزامي، `sales_orders_cancel`)، فيغلق المهام (`wf:51`) |
| `approved` | تعديل جوهري (بصلاحية `sales_orders_edit_approved`) | مثيل جديد `in_review`، والقديم `superseded`، وحدث `invalidate` | المستند يعود `draft` (انتقال `confirmed → draft` مسموح في 201) ويُفرَّغ `approved_at`. **الجزء المفوتر لا يُعدَّل** (`ans:264`) |
| `in_review` | تعديل المستند | **مرفوض** | 409 `document_frozen` (`wf:37`) |
| `in_review` | `exception_skip` | التالية | `wf_exception_manage` وسبب، **وغير مسموح للمرحلة `mandatory`** (`wf:22`) |

**نقطتا الربط بحالة المستند (لا غيرهما):**
1. اكتمال المثيل يكتب «معتمد» على المستند.
2. الإبطال يعيده مسودة.

وما عداهما لا يمسّ `status` (`wf:24`، والقيد ب-2/2، `spec:825`)، و`sent` لا يُستعمل بمعنى «قيد الموافقة».

**حين المسار مفعَّل للنوع والفرع:**
- `PUT /api/sales-orders/<id>/status` بـ`confirmed` يُرفض 409 `workflow_required`، وكذلك اعتماد العرض المباشر. **المحرك وحده يعتمد.**
- **حين معطَّل:** الاعتماد بمستوى واحد بـ`sales_orders_approve` كما في 201 (`wf:47`)، **ويُضاف إليه** منع الاعتماد الذاتي للطلب، وهو غائب اليوم (§1-أ). هذا يغيّر سلوكاً قائماً، فيحتاج قراراً (ق-م7).
- **إصلاح يسبق المحرك:** خريطة انتقالات للعرض على المضيف بدل كتابة أي حالة (§1-أ التعارض 8). كود بلا مخطط.

**الذرّية:**
- **على PG:** معاملة واحدة لكل إجراء، فيها: `SELECT … FROM wf_instances WHERE id=? FOR UPDATE`، ثم الانتقال، ثم المهام، ثم الحدث، ثم الإشعار، ثم كتابة المستند عند الاكتمال.
- **على SQLite المستقل:** الكاتب الواحد يكفي [استنتجت].
- **التكرار:** ترويسة `X-Idempotency-Key` من الواجهة لكل نقرة. التكرار يعيد نتيجة الحدث الأول (`wf:76`).

### 3-هـ منع الالتفاف

| الالتفاف | المنع |
|---|---|
| يوافق المستخدم على مستنده | `actor_user_id ≠ started_by`، و`≠` منشئ المستند (`sales_orders.user_id`، `quotations.user_id`)، إلا بمرحلة `allow_self_approval` غير حساسة. ويُطبَّق على المفوَّض أيضاً (المفوِّض المنشئ لا يوافق عبر مفوَّضه) |
| يمنح نفسه مهمة | إعادة التعيين لا تُسند إلى المُعيد نفسه، وقاعدتا منع التصعيد الذاتي القائمتان في 201 للصلاحيات (`spec:265`) |
| يعدّل بعد الاعتماد | المعتمد يُعدَّل فقط بالكود القائم وبإبطال المثيل (§3-د). **الفاتورة الصادرة خارج المحرك أصلاً**: لا نوع `sales_invoice` في 202، و`InvoiceEditPolicy.assertEditable` يبقى الحكم الوحيد (`invoice_edit_policy.dart:62-64`، `wf:79`). وإذن التسليم كذلك (`wf:37`) |
| يتجاوز بعميل قديم | §2-هـ: رفض على المضيف |
| يحوّل طلباً غير معتمد إلى فاتورة | `salesOrderCanConvert` يشترط `confirmed` [قارئ `sales_order_flow.dart:48`]، و`confirmed` لا يكتبه إلا المحرك حين مفعَّل |
| تعديل مرفق معتمد | §4-هـ |
| المحرك القديم يعتمد تلقائياً | `autoApproveBelow` و`escalateApprovalRequest` لا يُستعملان في المسار الجديد. ويُحذف استدعاء `requestSaleApprovalNonFatal` من ترحيل الفاتورة (ق-م5) |

### 3-و الإشعارات (`wf:33`)

| الحدث | المستلم | النوع |
|---|---|---|
| وصول مهمة | المكلَّف، أو أعضاء الدور المؤهَّلون | `task_assigned` |
| إعادة، رفض، اعتماد نهائي | المنشئ | `returned`/`rejected`/`approved` |
| تجاوز المهلة | المكلَّف (تذكير)، ثم البديل (تصعيد بمهمة إضافية لا موافقة) | `reminder`/`escalated` |
| توقف لغياب مسؤول | مديرو النظام | `halted` |
| إلغاء الطلب | المنشئ والمكلَّفون المفتوحون (`wf:51`) | `cancelled` |

**المحرّك الزمني:**
- مهمة دورية على المضيف بفاصل 15 دقيقة تفحص `due_at` و`reminded_at`، ولا تعمل على عميل.
- **«المهلة» بالساعات المطلقة** في 202. التقويم وأيام العطل سؤال (ق-ش9).

### 3-ز الشاشات (بلا تصميم بصري)

1. **مصمم المسارات** (`wf:27`): قائمة المسارات لكل نوع وفرع؛ تحرير إصدار مسودة (المراحل وترتيبها، والمكلَّفون والبديل، والشروط، والنمط والنصاب، والمهلة، والإعادة والرفض)؛ معاينة نصية للمسار؛ «تحقق» (المحقِّق النقي)؛ «نشر» بصلاحية مستقلة؛ تفعيل وتعطيل.
2. **صندوق مهامي** (`wf:28`): بانتظاري، ومتأخرة، ومعادة، ومكتملة، وتصفية بالفرع والنوع والتاريخ.
3. **تفاصيل الطلب** (`wf:29`): المستند (للقراءة)، والمرحلة الحالية، ومسار المراحل بحالاتها، والملاحظات، و**لوحة المرفقات** (§4)، وسجل القرارات، وأزرار **المسموح فقط** (يحسبها المضيف ويعيدها مع التفاصيل).
4. **طلباتي** (`wf:30`): المرحلة والمكلَّف الحالي وسبب الإعادة أو الرفض.
5. **لوحة الإدارة** (`wf:31`، `wf:63-66`): رقم الطلب، والعميل، والفرع، والمنشئ، والحالة، والمرحلة، **المكلَّف باسمه**، ووقت الوصول، ومدة الانتظار، والمهلة والتأخر، وآخر إجراء. وبحث وتصفية، وفتح السجل، و«تذكير» و«إعادة تعيين» بسبب.
6. **التفويض:** إنشاء تفويض بمدة ونطاق وإلغاؤه.
7. **إعداد التفعيل:** مفاتيح `wf_enabled__*` لكل نوع، داخل شاشة الإعدادات القائمة.
8. **نوافذ صغيرة:** رفض، وإعادة (هدف وملاحظات)، وطلب معلومات، وسحب، وإعادة تعيين. كلها بسبب إلزامي. **ونافذة إلغاء الطلب قائمة** (201)، ويُضاف إليها «إرفاق مستند مؤيد» (`wf:50`).

**الهاتف** (`wf:35`، `wf:80`: «تطابق صندوق المهام… على الهاتف وسطح المكتب»): مسارات المضيف (`GET /api/wf/tasks`، `POST /api/wf/tasks/<id>/<action>`) تصلح للهاتف بلا تغيير. **واجهة الهاتف غير مقدَّرة هنا** وتتبع قناة الهاتف (ق-ش7).

### 3-ح الصلاحيات الجديدة (بيانات، بلا توليد؛ بفرع المستند)

**الافتراض:** مدير النظام يأخذ الكل بـ`syncAllPermissions`. **والحساسة لمدير النظام وحده** (`wf:47`).

| الكود | يحرس (`wf:35`، `wf:61`) | المنح الافتراضي المقترح |
|---|---|---|
| `wf_design` | تحرير مسودة المسار | مدير النظام |
| `wf_publish` | نشر الإصدار وتفعيله وتعطيله | مدير النظام (حساس) |
| `wf_submit` | الإرسال للموافقة | من يملك إنشاء المستند: كاشير متقدم، مدير فرع |
| `wf_review` | فتح تفاصيل مهمة وطلب معلومات | الأدوار المراجِعة (منسق، محاسب، أمين مستودع، مدير فرع) |
| `wf_approve` | الموافقة على مهمة مسندة | كالسابق |
| `wf_reject` | الرفض بسبب | كالسابق |
| `wf_return` | الإعادة للتعديل | كالسابق |
| `wf_withdraw` | سحب طلب قيد المراجعة | المنشئون |
| `wf_reassign` | إعادة التعيين والتذكير اليدوي (`wf:66`) | مدير النظام، مدير فرع |
| `wf_delegate` | إنشاء تفويض لنفسه | الأدوار المراجِعة |
| `wf_delegate_others` | تفويض نيابةً عن غيره | مدير النظام (حساس) |
| `wf_reports` | لوحة الإدارة | مدير النظام، مدير فرع (فروعه) |
| `wf_exception_manage` | تجاوز مرحلة غير إلزامية بسبب، ومرحلة بسماح ذاتي | **مدير النظام فقط**، ومرشح لـ`criticalFinancialOps` (ق-م8) |

**تقسيم كود العرض** (`wf:61` «بشكل مستقل»): `quotes_create`، `quotes_edit`، `quotes_delete`، `quotes_cancel`، `quotes_approve`. حامل `quotes_manage` القائم يأخذ الخمسة في الترحيل نقلاً لحقّه لا منحاً، ثم يُتقاعَد `quotes_manage` من `masterList`. **الطلب مقسوم أصلاً** في 201 (`spec:461-466`).

**التعديل والحذف والإلغاء صلاحيات المستند** القائمة، و«لا تمنح صلاحية الموافقة حق التعديل أو الحذف تلقائياً» (`wf:61`) تتحقق لأن أكواد `wf_*` لا تُقرأ في مسارات التعديل.

### 3-ط التكلفة التقديرية

**وحدة القياس:** «جلسة» = جلسة تنفيذ واحدة لعامل كامل. الأحجام تقدير لا قياس.

| الموجة | المحتوى | الحجم | البوابة |
|---|---|---|---|
| W-0 | اعتماد الشركة لهذا التصميم (`wf:82`)، وأجوبة §8 الحاجبة | — | **حاجبة** |
| W-1 (حصري) | الجداول السبعة، وأعمدة §7-ب، و`schema_v202.dart`، والترحيل واختباراته، والأكواد، ثم **`build_runner` مرة واحدة** (~ساعتان) | 1–2 | الترحيل والحرّاس خضراء |
| W-2 | المزامنة وقوائمها، و`columnsAddedAt[202]`، والحارس بالخريطة، و`kRetiredSyncTables` إن قُرر | 1 | توافق 201 |
| W-3 | المحقِّق النقي، والموجِّه (المرحلة التالية والشروط والنصاب)، ومحلّل المُسنَدين، وخريطة الانتقالات، وبصمة المستند، **كلها دوال نقية باختبارات** | 2–3 | — |
| W-4 | مسارات المضيف (~14)، والذرّية والتكرار، والأهلية بالفرع، والإشعارات، والمهمة الدورية، وربط الطلب والعرض، ورفض الاعتماد المباشر | 2–3 | سيناريوهات القبول 1–6 (`wf:71-76`) على المضيف |
| W-5 | الشاشات الثمانية. **المصمم وحده نحو نصفها** | 4–6 | — |
| W-6 | قبول V3 العشرة (`wf:70-80`) + الإلغاء + المرفقات (`wf:58`، `wf:68`) | 2 | **ثم التسليم** |
| **المجموع للمحرك** | | **12–17 جلسة** | |

## 4. المرفقات الموسَّعة

### 4-أ الأنواع والحجم والعدد

**ما قالته الشركة:**
- الملفات المذكورة: «طلب شراء العميل، عرض السعر، الاتفاقيات، الصور، وملفات PDF وWord وExcel، مع المعاينة أو التنزيل حسب نوع الملف» (`wf:54`).
- «تحدد الإدارة أنواع الملفات المسموحة وحجمها وعددها، مع فحص المحتوى والملفات الضارة» (`wf:56`).
- و«اعتماد أنواع المرفقات وحجمها وعددها ضمن التصميم» (`r4:92`).

**الخلاصة:** **لم تذكر رقماً**. فالتصميم سقف صلب في الكود، وإعداد إداري تحته، وتوصية للقيم الافتراضية تُسأل (ق-ش5).

| البند | السقف الصلب (كود، لا تتجاوزه الإدارة) | الافتراضي بعد الترقية (= السلوك الحالي) | التوصية للإدارة |
|---|---|---|---|
| الأنواع | jpeg، png، webp، gif، bmp، pdf، **docx**، **xlsx** | jpeg/png/webp/gif/bmp/pdf (`attachment_policy.dart:32-39`) | تفعيل docx وxlsx. **رفض** `.doc` و`.xls` (OLE يحمل الماكرو)، و`.docm`/`.xlsm`، و`.csv` (حقن الصيغ عند فتحه في Excel)، وكل ما عدا ذلك |
| حجم الملف | 10 ميغا (الجسم Base64 ≈ 13.4 ميغا) | 5 ميغا (`:22`) | 5 ميغا. والاتفاقيات الممسوحة ترفعها الإدارة إلى 10 إن احتاجت |
| العدد للمستند | 20 | 10 (`:25`) | 10 |

**مفاتيح `settings`** (قرار شركة يُزامَن، يحرسها كود `attachments_policy_manage`):
- `attachments_allowed_types`
- `attachments_max_bytes`
- `attachments_max_per_document`
- `attachments_require_av_scan`
- `attachments_storage` (`db`|`fs`)

**مستندات جديدة في `kAttachmentEntities`** (كود، والاختبار يُعدَّل من 9 إلى 12):

| النوع | صلاحية العرض | صلاحية الإرفاق |
|---|---|---|
| `sales_order` | `sales_orders_view` | `sales_orders_attach` (`wf:54`؛ و`spec:789` أ-13 لم يُنفَّذ بعد، §1-ب) |
| `quotation` | `quotes_view` | `quotes_edit` |
| `delivery_note` | `delivery_notes_view` | `delivery_notes_issue` |

الإذن هنا تجهيزٌ لـ«التوقيع والمرفقات مستقبلاً» (`ans:231,272`)، **فصورة التوقيع مرفق بنوع `docType='signature'` بلا عمود**. ومرفق الإلغاء المؤيِّد (`wf:50`) هو `docType='cancellation'` على مستند الطلب نفسه.

### 4-ب التخزين: BLOB في القاعدة أم مخزن ملفات على المضيف؟ (بالأرقام)

**الأساس المقيس:**
- القواعد الاصطناعية 139.4 ميغا (`D:\qa\synthetic_db\l2_probe*`) و324.9 ميغا (`l3`) [قرأت أحجام الملفات؛ لم أتحقق من عدد صفوفها].
- النسخة اليومية للملف كله بـ`VACUUM INTO` (`backup_manager.dart:323-345` [قرأت]).
- القاعدة مشفّرة بـSQLCipher (`sqlcipher_engine.dart` [قرأت وجوده]).
- البايتات في جدول مستقل لا تمسّه الاستعلامات العادية، ولا تركب السحب (§1-ب).

**ثلاثة سيناريوهات حجم** لـ40 ألف عميل و100 ألف فاتورة، والمرفقات أساساً على الطلبات والعروض والسندات [استنتجت، النسب افتراض يُسأل عنه ق-ش6]:

| السيناريو | الافتراض | عدد الملفات | الحجم المضاف |
|---|---|---|---|
| منخفض | 10% من 100 ألف مستند، ملفان، 0.4 ميغا | 20 ألفاً | **≈ 8 جيجا** |
| متوسط | 30%، 3 ملفات، 1 ميغا | 90 ألفاً | **≈ 88 جيجا** |
| سقف السياسة | كل مستند 10 × 5 ميغا | مليون | ≈ 4.8 تيرا (نظري) |
| بطاقات العملاء (غير مطلوبة الآن) | 40 ألفاً × ملفان × 0.5 ميغا | 80 ألفاً | ≈ 39 جيجا إن طُلبت لاحقاً |

**المقارنة:**

| المعيار | BLOB في القاعدة (القائم) | مخزن ملفات على المضيف (`attachments/<sha[0:2]>/<sha>.bin`) |
|---|---|---|
| حجم ملف القاعدة | ×25 في المنخفض (8 جيجا مقابل ~0.3)، و×270 في المتوسط | لا يتغير |
| النسخة اليومية | تنسخ كل البايتات كل يوم. ونسخة ما قبل كل ترقية كذلك، فتطول نافذة الترقية | القاعدة كما هي، والملفات **غير قابلة للتغيير ومعنونة بالبصمة**، فالنسخة تزايدية (الجديد وحده) |
| زمن النسخة [استنتجت: قرص SSD بنحو 300 ميغا/ث] | 8 جيجا ≈ 1–2 دقيقة، و88 جيجا ≈ 10–25 دقيقة يومياً، مع `integrity_check` على الملف كله | ثوانٍ للقاعدة + الملفات الجديدة فقط |
| مساحة النسخ | (عدد النسخ المحتفظ بها + 1) × الحجم. بسبع نسخ في المتوسط: ≈ 700 جيجا [عدد النسخ المحتفظ بها: لم أتحقق] | الملفات مرة واحدة + نسخ القاعدة الصغيرة |
| التشفير في السكون | **مجاني** (SQLCipher) | يلزم AES-GCM لكل ملف بمفتاح مشتق من مفتاح القاعدة، أو BitLocker (ق-ش6) |
| «منع الوصول المباشر» (`wf:56`) | قوي افتراضياً (المفتاح) | صلاحيات مجلد على حساب الخدمة + التشفير |
| الاتساق عند الاستعادة | ذرّي (ملف واحد) | زوج (لقطة قاعدة + مجلد). الملف الزائد بلا أثر، والناقص يرد 410 القائم (`api_data_attachments.dart:212-217` [قرأت]). يلزم اختبار «الاستعادة من النسخة» (`wf:58`) |
| المزامنة إلى الأجهزة | **متساويان:** البايتات لا تركب الدلتا وتُجلب عند الفتح وتُخبَّأ في `attachment_blobs` على الجهاز. يلزم في الحالين تنظيف ذاكرة الجهاز بالأقدم (`cachedAt`)، وهو كود | ← |
| أداء الاستعلامات | لا أثر على الجداول الأخرى، لأن البايتات منفصلة. الأثر على `VACUUM` و`integrity_check` والنسخة | لا أثر |
| PG مضيفاً | `bytea`، و`pg_dump` يشملها، ولا نسخة تلقائية اليوم (`spec:527`) | نفس منطق SQLite |

**التوصية:** القرار **كود لا مخطط**. المضيف يقرأ الملف بالبصمة أولاً، ثم `attachment_blobs`، فلا عمود «مكان التخزين».
1. **202:** إبقاء BLOB افتراضياً (`attachments_storage = db`)، وبناء مخزن الملفات المشفَّر خلف الإعداد، مع أداة نقل لمرة واحدة من BLOB إلى الملفات على المضيف، ونسخة تزايدية لمجلده.
2. **التحويل إلى `fs`** بقرار المشغّل حين يتجاوز حجم `attachment_blobs` 2 جيجا أو 20% من القاعدة. يُعرض الرقم في شاشة النسخ الاحتياطي.
3. **لا يحجب 202 هذا القرار**، ولا يحتاج 203.

### 4-ج الفحص الأمني على المضيف (Windows محلي)

**قاعدة البناء:** كل الفحص على المضيف في `postAttachment` **قبل** `insertAttachment`، والفحص المحلي في الواجهة تجميلي. والنوع المخزَّن = **النوع المكتشف من المحتوى** لا المرسَل. اليوم يُخزَّن `mimeType` المرسَل (`api_data_attachments.dart:98,139` [قرأت]).

**مراحل الفحص بالترتيب، وأول فشل يرد 400 برسالة عربية:**

| # | الفحص | التفصيل |
|---|---|---|
| 1 | حد الجسم | يُرفض الطلب إن تجاوز `ceil(max×4/3)+64KB` **قبل** `json.decode` (اليوم يُقرأ الجسم كله `:26-27`) |
| 2 | الاسم | حذف فواصل المسار والمحارف الضابطة و**محرف الاتجاه U+202E** (يقلب الامتداد بصرياً `exe.pdf`)، وطول ≤ 255 (قائم) |
| 3 | البايتات السحرية | JPEG `FF D8 FF`، وPNG `89 50 4E 47 0D 0A 1A 0A`، وWEBP `RIFF….WEBP`، وGIF `GIF87a/89a`، وBMP `BM`، وPDF `%PDF-`، وOOXML `PK 03 04`. وOLE `D0 CF 11 E0` يُرفض صراحة. **الامتداد يجب أن يطابق المكتشف** |
| 4 | بنية OOXML (docx/xlsx) | قراءة الدليل المركزي للضغط دون فكّ إلى القرص. يلزم `[Content_Types].xml`، و`word/document.xml` أو `xl/workbook.xml`. **يُرفض:** `vbaProject.bin`، وأي نوع محتوى `macroEnabled`، و`activeX`، و`oleObject`، و**العلاقات الخارجية** `TargetMode="External"` (حقن قالب بعيد). وحدود قنبلة الضغط: عدد المدخلات ≤ 2000، والحجم المفكوك ≤ 100 ميغا، والنسبة ≤ 100. [لم أتحقق من وجود حزمة `archive` في `pubspec.yaml`] |
| 5 | PDF | بحث في البايتات عن `/JavaScript` و`/JS` و`/Launch` و`/EmbeddedFile` و`/RichMedia` و`/XFA` ⇒ رفض (قابل للضبط). **`/OpenAction` وحده لا يُرفض** (شائع في ملفات سليمة) |
| 6 | الصور | التحقق من الترويسة والأبعاد. وإعادة الترميز لإزالة EXIF (موقع GPS) وأي ملف متعدد الصيغ **اختيارية** بإعداد، لأنها تغيّر البصمة |
| 7 | مضاد الفيروسات | Microsoft Defender الموجود على Windows: كتابة البايتات في مجلد حجر مؤقت تحت بيانات التطبيق، ثم `"%ProgramFiles%\Windows Defender\MpCmdRun.exe" -Scan -ScanType 3 -File <path> -DisableRemediation` بمهلة 60 ثانية. الرمز 0 نظيف، و2 تهديد ⇒ رفض، ثم حذف الملف المؤقت. **غياب Defender أو تعطيله** (مضاد آخر) ⇒ `scan_status='unscanned'`، و`attachments_require_av_scan` يقرر الرفض أو القبول بشارة. البديل الأنظف بلا ملف مؤقت **AMSI** (`AmsiScanBuffer` عبر `dart:ffi`)، ويعمل مع أي مضاد مسجَّل، لكنه كود أكبر. [لم أتحقق من وجود `MpCmdRun` على أجهزة العميل] |
| 8 | البصمة | قائم (`:117-131`) |

**عند التنزيل والفتح على سطح المكتب** (كود):
- الملف يُكتب مؤقتاً مع **علامة الويب** (`Zone.Identifier`، `ZoneId=3`)، فيفتح Office الملف في «العرض المحمي».
- لا تنفيذ، والفتح بالبرنامج الافتراضي فقط.
- **المعاينة داخل التطبيق** (`wf:54` «المعاينة أو التنزيل حسب نوع الملف») للصور وPDF، والتنزيل لـWord وExcel.

### 4-د من يرى ماذا

**الإنفاذ على المضيف:** أي عملية على مرفق تتطلب ثلاثة شروط معاً:
1. **صلاحية المستند:** صلاحية عرضه أو تعديله، كما في `kAttachmentEntities` القائم، فيبقى مبرر رفض الكود العام الواحد في `attachment_policy.dart:108-113`.
2. **صلاحية المرفق:** كود من §4-و.
3. **فرع المستند:** `requirePermission(…, documentBranchId:)`. اليوم بلا فرع (§1-ب).
   - **للتنفيذ:** يُضاف `branchColumn` إلى `AttachmentEntity`: `branch_id` لـ`sales_orders` و`quotations` و`sales_invoices` و`purchase_invoices` و`journal_entries` و`delivery_notes`، وفرع الخزنة لسندات `safe_transactions` [لم أتحقق من عمود الفرع على `fixed_assets` و`import_purchase_details`].

**ما يبقى بلا تغيير:**
- **الوصف** (اسم الملف وحجمه ورافعه) يُسحب إلى كل جهاز مسجَّل الدخول بلا قصّ، كما اليوم وكما مستنداته `sales_orders`/`quotations` غير المقصوصة. **البايتات وحدها محروسة بالفرع على المضيف.** قصّ الوصف بالفرع يتطلب عمود فرع على `attachments` (+1)، ولا أوصي به لأن المستند نفسه غير مقصوص.
- «تظهر لجميع المعنيين بالطلب ضمن حدود صلاحياتهم» (`wf:55`): المكلَّفون بمهام المثيل يرونها بصلاحية `wf_review` حتى بلا `sales_orders_view`؟ **لا أوصي:** شرطا الأهلية في §3-ج يكفيان، ومن يراجع الطلب يملك عرضه.

### 4-هـ الحذف والنسخ والقفل

**القائم:** وصف ناعم وبايتات نهائية (`attachments_dao_test.dart:174-206` [قارئ]).

**التصميم:**

| الحالة | الحذف | الاستبدال |
|---|---|---|
| مرفق **غير مقفل** (`locked_at IS NULL`): مسودة أو لم تمر عليه موافقة | كما اليوم: وصف ناعم وبايتات تُحذف، **ويُضاف** `deleted_by` و`delete_reason` (السبب اختياري هنا). اختبار `:183-190` يبقى صحيحاً لهذه الحالة | حذف + رفع جديد، أو «استبدال» بنسخة (أدناه) |
| مرفق **مقفل** | **ممنوع** بالكود العادي (409 `attachment_locked`). بكود `attachments_delete_approved` الحساس: وصف ناعم بسبب إلزامي، **والبايتات تبقى**: `purgeOrphanAttachmentBlobs` يتخطى كل صف `locked_at IS NOT NULL`. ويُكتب حدث في `wf_events` إن وُجد مثيل (`wf:62`) | صف جديد `version_no = n+1` و`supersedes_global_id` = القديم. **القديم يبقى حيّاً ظاهراً كتاريخ** («تحفظ نسخه وتاريخه»، `wf:55`) |

**متى يُقفل:** عند كل حدث `approve` يُقفل كل مرفق حيّ رُفع قبله على مستند المثيل (`locked_at = now`). المرفق الذي مرّ عليه مراجِع «سبق اعتماده» [استنتجت تفسير `wf:55`].

**«تعاد الموافقات المتأثرة إذا تغير مستند جوهري»** (`wf:55`): بصمة المستند (§3-ب-3) **تشمل** قائمة بصمات المرفقات الحيّة ذات `docType` في مجموعة «جوهري» (طلب شراء العميل، اتفاقية، عرض سعر). فالاستبدال أو الحذف بعد الموافقة يغيّر البصمة، فيُبطل الموافقة بالمسار نفسه بلا منطق ثانٍ.

**بعد إلغاء المستند:** المرفقات تبقى (`wf:56`)، ولا حذف تتابعي.

### 4-و الأعمدة والصلاحيات

**`attachments`: 8 أعمدة `ALTER`** (كلها قابلة للفراغ ما لم يُذكر، بلا CHECK، وتدخل `columnsAddedAt[202]`):

| العمود | Drift | SQL | الافتراضي | السبب |
|---|---|---|---|---|
| `version_no` | `integer().withDefault(const Constant(1))` | `INTEGER NOT NULL DEFAULT 1` | 1 | «تحفظ نسخه» (`wf:55`) |
| `supersedes_global_id` | `text().nullable()` | `TEXT` | NULL | النسخة السابقة. منطقي بلا FK (ذاتي) |
| `locked_at` | `dateTime().nullable()` | `INTEGER` | NULL | «مرفق سبق اعتماده» |
| `stage_key` | `text().nullable()` | `TEXT` | NULL | «والمرحلة» (`wf:55`)، أي مرحلة المثيل المفتوح عند الرفع، و`'draft'` بلا مثيل |
| `scan_status` | `text().nullable()` | `TEXT` | NULL | `clean`/`unscanned`/`legacy` (§2-ب) |
| `scanned_at` | `dateTime().nullable()` | `INTEGER` | NULL | — |
| `deleted_by` | `integer().nullable()` بلا FK | `INTEGER` | NULL | «يحفظ أثر حذف» (`wf:62`). بلا FK على نمط `cancelled_by` (`spec:327`) |
| `delete_reason` | `text().nullable()` | `TEXT` | NULL | — |

**فهرس خام:** `idx_attachment_supersedes(supersedes_global_id)`.

**أكواد جديدة** (`wf:61`: «إضافة المرفقات وتعديلها وحذفها وعرضها وتنزيلها»):
- **عادية:** `attachments_view`، `attachments_download`، `attachments_add`، `attachments_edit` (الاستبدال بنسخة وتعديل `docType`/الملاحظات)، `attachments_delete`.
- **حساسة لمدير النظام وحده:** `attachments_delete_approved`، `attachments_policy_manage`.
- **في الترحيل، نقل حقّ لا منح جديد:** كل دور يملك اليوم أياً من صلاحيات الإرفاق التسع يأخذ `attachments_view/download/add/edit/delete`، وإلا فقد قدرته الحالية بإضافة شرط ثالث.

### 4-ز الهاتف

**الشركة:** «على سطح المكتب والهاتف» (`wf:54`).

**الواقع:**
- لا تطبيق هاتف يلمس `attachments` اليوم (§1-ب).
- مسارات `/api/attachments` تصلح لهاتف M1 بلا تغيير في العقد.
- `mobile/` (المندوب) يمر بالسحابة `server/` بمخطط مستقل لم يُفتح في 201 (`spec:558`).

**التوصية (ق-ش7):**
- **في 202 لا واجهة هاتف**، والمسارات جاهزة.
- **بعد التسليم:** موجة «عرض وتنزيل» على هواتف M1 أولاً، ثم «رفع من الكاميرا» بالفحص نفسه على المضيف.
- **المندوب عبر السحابة:** رهن قناته (`spec:850` ش-2).

**لا يحتاج ذلك عموداً** في أي حالة.

## 5. الشيكات الأجنبية والتسديد بعملة مختلفة

> **حدّ هذا القسم:** لا قيد مخترَع. نص الشركة «تحتاج اعتماداً محاسبياً» (`r4:93`)، و«يجب توثيق أمثلة القيود قبل تثبيت التخزين» (`fin:19`)، و«يراعى IAS 21 وIFRIC 22 عند انطباقهما» (`fin:19`). ما يلي **بيانات فقط** وأسئلة، بلا حكم محاسبي. والعربون خارجه (و-10: العملة الأساسية فقط).

### 5-أ تصميم البيانات

**المبدأ:** `amount` يبقى **بالعملة الأساسية** على الورقة، كما في `safe_transactions.amount` اليوم (§1-ج). السبب أن كل مستهلك قائم يقرأ `amount`: الكشف، والملخص، وقسم غير المحصَّل، والقيود، وعميل 201 الذي يجرَّد عنه العمود الجديد. ويُضاف المبلغ الأصلي وسعره بجانبه. **الفراغ = عملة أساسية**، فلا ملء للقائم.

**`commercial_papers`: 4 أعمدة `ALTER`** (تدخل `columnsAddedAt[202]`):

| العمود | Drift | SQL | الافتراضي | FK | السبب |
|---|---|---|---|---|---|
| `currency_id` | `integer().nullable().references(Currencies, #id)` | `INTEGER REFERENCES currencies(id)` | NULL | نعم. `currencies` في الطبقة 0 (`:69`)، وغير مقصوص؛ سابقة `sales_orders.currency_id` (`spec:313`) [عدم الحذف الصلب للعملة: لم أتحقق] | عملة الورقة الأصلية (`fin:18` «حفظ العملة الأصلية») |
| `exchange_rate` | `real().nullable()` | `REAL` | NULL | — | سعر الاعتراف بالورقة. **الاتجاه ثابت في الكود:** وحدات أساسية لكل وحدة أجنبية، كتعليق `currencies.exchangeRate` (`commercial_finance_tables.dart:126-128` [قرأت])، فلا عمود «اتجاه» (`fin:18` يذكر الاتجاه؛ ق-ح2) |
| `foreign_amount` | `real().nullable()` | `REAL` | NULL | — | «المبلغ» الأصلي. الثابت: `amount = round(foreign_amount × exchange_rate, منازل الأساسية)` يفرضه الكاتب، والفرق يذهب للتقريب (ق-ح9) |
| `exchange_rate_date` | `dateTime().nullable()` | `INTEGER` | NULL | — | «سعر الصرف وتاريخه» (`fin:18`). قد يختلف عن تاريخ الاستلام إن اعتُمد سعر يوم سابق (ق-ح1) |

**`paper_collections`** (جدول §6): عمودان للعملة، `foreign_amount` و`exchange_rate` (سعر يوم التحصيل). **فرق الصرف المحقَّق مشتق لا مخزَّن** = `amount_part − foreign_part × paper.exchange_rate`، ويُقيَّد بقيد مستقل حتمي `fx_<n>` مرجعه الجزء.

**السندات:** `safe_transactions` يحمل `currencyId` و`exchangeRate` و`foreignAmount` أصلاً (§1-ج)، فلا عمود. **ناقص:** تاريخ السعر. يُضاف `safe_transactions.exchange_rate_date` **فقط** إن أجاب المحاسب في ق-ح1 بأن السعر قد يكون ليوم غير يوم السند (+1 مشروط).

**«التسديد بعملة مختلفة»** (فاتورة بعملة وسداد بأخرى):
- **القائم:** يعالج سداد فاتورة أجنبية بعملتها، والمقيَّد = الأجنبي × سعر الحجز والفرق إلى 6313 (`sales_mutations_dao.dart:1329-1416` [قارئ]).
- **الناقص:** عملة ثالثة. السداد بالدينار لفاتورة بالدولار، أو بشيك يورو. يحتاج تحويلاً عبر الأساسية.
- **إن اختار المحاسب «التسوية بعملة الفاتورة بسعر تقاطعي»** (ق-ح8)، فيلزم تخزين المبلغ المطبَّق بعملة الفاتورة على سطر الربط: `payments.currency_id` و`exchange_rate` و`foreign_amount` (+3 مشروطة؛ `payments` بلا عملة اليوم [قارئ `sales_purchase_tables.dart:582-608`]).
- **وإن اختار «التسوية بالأساسية»** (التوصية) فلا عمود.

**السلوك:**
- **التفعيل:** خلف `papers_foreign_currency_enabled = 0` حتى توقيع المحاسب. والواجهة بحارس `foreignCheques`.
- **القيود الحالية لا تتغير للأوراق المحلية.**
- **ورقة أجنبية والإعداد معطَّل:** لا تُنشأ.

### 5-ب قيد التوقيت: الأعمدة قبل الأمثلة؟

نص الشركة «قبل تثبيت التخزين» (`fin:19`) يعني حرفياً ألا تُثبَّت أعمدة العملة قبل أمثلة المحاسب. والبدائل:

| البديل | النتيجة |
|---|---|
| (س) إدراج الأعمدة الأربعة (+2 في `paper_collections`) **الآن** معطّلة، فهي حقائق محايدة (عملة، سعر، تاريخه، مبلغ أصلي) لا تفترض معالجة | تُفادى 203. والخطر أن يطلب المحاسب حقلاً لم يُتوقع (رصيد لكل عملة، أو سعر ثانٍ)، فيصير 203 على أي حال |
| (ص) انتظار الأمثلة قبل توليد 202 | يحجب المحرك والمرفقات (و-9) بمسار المحاسب |
| (ع) إخراج العملة من 202 | 203 مؤكدة عند الاعتماد |

**التوصية (س).** شرطها سطر موافقة من الشركة على تفسير «تثبيت التخزين» بأنه **تفعيل الخاصية** لا وجود الأعمدة، مع مهلة لجواب المحاسب على ق-ح1 وق-ح7 وق-ح8 قبل التوليد (§7-د). وإن لم يأتِ الجواب في المهلة تبقى الأعمدة الستة (محايدة)، ويخرج المشروط (+4).

### 5-ج الأسئلة المحاسبية التي لا يُبنى قبل جوابها

كل سؤال ببدائله وتوصيتي. التوصية ترتيب منطقي للبيانات **لا رأي محاسبي**، والقرار للمحاسب.

| # | السؤال | البدائل | التوصية |
|---|---|---|---|
| ق-ح1 | **مصدر السعر وتاريخه:** أي سعر يُعتمد للورقة الأجنبية عند استلامها؟ | (أ) `currencies.exchangeRate` الحالي لحظة الإدخال؛ (ب) `exchange_rate_history` بتاريخ الاستلام؛ (ج) سعر يدخله المستخدم (سعر البنك) | (ب) افتراضاً، و(ج) تعديل بصلاحية وسبب. يُحفظ على الصف ولا يُعاد حسابه (`fin:18` «عدم تعديل السعر التاريخي») |
| ق-ح2 | **اتجاه السعر:** وحدات أساسية لكل أجنبية؟ | ثابت أو عمود | ثابت في الكود، مطابق لـ`currencies` |
| ق-ح3 | **الاعتراف:** متى تُثبت الورقة الأجنبية؟ وبأي قيمة يُخفَّض رصيد العميل؟ | (أ) عند الاستلام بالأساسية بسعر الاستلام (مدين أوراق قبض / دائن العميل)؛ (ب) عند التحصيل فقط | (أ)، اتساقاً مع و-5 «الشيك يؤثر على الرصيد… عند استلامه» (`r4:88`) |
| ق-ح4 | **فرق الصرف عند التحصيل** (سعر التحصيل ≠ سعر الاستلام): أي حساب؟ وهل يمسّ رصيد العميل؟ | (أ) 6313 للربح والخسارة معاً، كالقائم (§1-ج)؛ (ب) حساب ربح مستقل + 6313 للخسارة؛ (ج) تعديل ذمة العميل | (ب) بلا مساس برصيد العميل: العميل سُوِّي عند الاستلام، والفرق على الورقة نفسها. **يلزم حساب ربح جديد في الشجرة** (بيانات بذرة لا مخطط) |
| ق-ح5 | **الارتداد:** بأي سعر يُعاد الدين؟ | (أ) سعر الاستلام، أي عكس المبلغ الأساسي نفسه؛ (ب) سعر يوم الارتداد مع فرق صرف | (أ)، فيعكس القيد الأصلي حرفياً («يعكس أثر القبض مرة واحدة ويرتبط العكس بحركة الشيك الأصلية»، `fin:11`). وفرق أي تحصيل جزئي سابق يبقى محقَّقاً |
| ق-ح6 | **تقييم نهاية الفترة:** هل تُعاد ترجمة الأوراق الأجنبية غير المحصَّلة بسعر الإقفال؟ | (أ) نعم، بإدخالها في `fx_revaluation_dao` القائم مع قيد عكسي أول الفترة؛ (ب) لا، حتى التحصيل | سؤال للمحاسب (طبيعة البند بنص `fin:19`). **لا أثر على المخطط في الحالين** |
| ق-ح7 | **عملة الرصيد:** يبقى `parties.balance` رقماً واحداً بالأساسية، أم أرصدة لكل عملة؟ | (أ) أساسي واحد، والكشف يعرض العملة الأصلية للحركة بياناً؛ (ب) رصيد لكل عملة | (أ) في 202. (ب) **مشروع مستقل كبير** (كشف وسقف ومتاح للاسترداد لكل عملة)، **ويعني 203 إن طُلب** |
| ق-ح8 | **التسديد بعملة مختلفة:** فاتورة بعملة X وسداد بعملة Y. كيف يُطبَّق المبلغ؟ | (أ) تحويل السداد إلى الأساسية بسعر يومه وتطبيقه على الفاتورة بالأساسية، والفرق مع سعر الحجز فرق محقَّق كالقائم؛ (ب) تحويل تقاطعي Y→X وتسوية الفاتورة بعملتها | (أ) بلا عمود. (ب) يحتاج 3 أعمدة على `payments` (§5-أ) |
| ق-ح9 | **التقريب:** منازل كل عملة (`currencies.decimalPlaces`)، وأين يذهب فرق `round(foreign × rate)`؟ | (أ) 4319 «فروق تقريب» القائم [قارئ `database_seeder_accounts.dart:204`]؛ (ب) حساب الفروق | (أ) |
| ق-ح10 | **مصاريف البنك على الشيك الأجنبي:** كالمحلي (`fin:11` مستقلة)؟ | — | نعم |
| ق-ح11 | **التظهير:** هل يُسمح بتظهير ورقة أجنبية إلى مورد؟ وبأي سعر؟ | (أ) يُمنع في 202؛ (ب) بسعر يوم التظهير مع فرق | (أ) حتى يُحسم، فعيوب التظهير المحلي نفسها قائمة (`p4:126`) |
| ق-ح12 | **عملة الورقة مقابل عملة الطرف** (`parties.currencyId`): هل يلزم تطابقهما؟ | (أ) أي عملة نشطة مع تحذير؛ (ب) عملة الطرف فقط | (أ) |
| ق-ح13 | **أسطر القيد بلا عملة** (`accounting_tables.dart:102-111` [قارئ]): هل تكفي عملة رأس القيد مع المبلغ الأجنبي على الورقة للتدقيق؟ | (أ) نعم؛ (ب) عملة لكل سطر | (أ)، وإلا فهو تغيير شامل للأستاذ خارج 202 |
| ق-ح14 | **أمثلة القيود** المطلوبة نصاً (`fin:19`، `r4:64`): استلام شيك أجنبي، وتحصيله بسعر مختلف، وارتداده، وتحصيله جزئياً، وتسديد فاتورة بعملة مختلفة | — | يُرسل للمحاسب قالب الحالات الخمس بالأرقام لملئه |

## 6. التحصيل/الدفع الجزئي للشيك

**المشكلتان المطلوب علاجهما** (`p4:200-201`، §1-د):
- **العيب 3:** المبلغ الأصلي يضيع بالكتابة فوقه، ولا حركة خزنة، والقيد على النقد دائماً، وحالات غير صالحة تُقبل، والتخطي صامت، ولا معرّف حتمي.
- **العيب 4:** الكشف يعرض المبلغ الحالي فيفترق عن الرصيد.

**و«الدفع الجزئي»** هو الورقة الصادرة (`direction='issued'`). التنفيذ القديم كان يقيّدها كواردة (مدين نقد / دائن أوراق قبض) [قرأت `commercial_paper_cash_account_dao.dart:278-298`]، وهذا عيب إضافي يعالجه التصميم نفسه.

### 6-أ الخياران

**(أ) عمود `commercial_papers.collected_amount REAL NOT NULL DEFAULT 0`:**
- `amount` يبقى الأصل، والمتبقي = `amount − collected_amount`.
- التحديث شرطي: `SET collected_amount = collected_amount + ? WHERE id=? AND collected_amount + ? < amount`، و`rowsAffected = 0` ⇒ رفض (نمط `invoiced_qty`، `spec:338`).
- تاريخ كل جزء في `paper_status_history` (نص حر، **غير مزامَن**، §1-د)، والقيد بفعل حتمي `partial_<n>`.

**(ب) جدول `paper_collections`:** صف لكل تحصيل أو دفع جزئي بتاريخه وخزنته ومرجع قيده، و`amount` يبقى الأصل، والمتبقي = `amount − Σ` الأجزاء غير المعكوسة.

### 6-ب المقارنة

| المعيار | (أ) عمود | (ب) جدول |
|---|---|---|
| **التدقيق** (من حصّل كم ومتى وفي أي خزنة وبأي قيد) | المجموع فقط على الصف. التفاصيل في نص `notes` لتاريخ **لا يُسحب** إلى العملاء، أي غير متاحة على أجهزة الشبكة ونصها هش (`p4:172`) | صف مستقل بكل الحقائق، مزامَن، ومرجع قيده حتمي |
| **عكس تحصيل جزئي واحد** (خطأ إدخال) | لا يُعرف أي جزء يُعكس إلا بتحليل النص. والعكس ينقص العمود بلا أثر يبيّن ما عُكس | `reversed_at/by/reason` + مرجع القيد العكسي على **الصف نفسه**، والأجزاء الأخرى سليمة |
| **الارتداد بعد جزئي** | المتبقي = `amount − collected_amount` يُعاد ديناً، وهو صحيح | المتبقي = `amount − Σ` غير المعكوس، وهو صحيح. ويبقى كل جزء محصَّل محقَّقاً بقيده |
| **إعادة الإيداع بعد ارتداد بعد جزئي** | تعمل بالمتبقي | تعمل بالمتبقي، والدورات (`_cpJeVerb`) لا تتأثر |
| **إلغاء ورقة حيّة بعد جزئي** | يجب أن يعكس المتبقي لا `amount`. **اليوم يعكس `paper.amount`** (`commercial_paper_cash_account_dao.dart:185,229`)، فيلزم تعديل في الحالين | كذلك |
| **العيب 4 (الكشف)** | يُحلّ: الإنشاء يُعرض بـ`amount` الأصلي الذي لم يعد يُكتب فوقه | يُحلّ بالمثل |
| **قسم «غير المحصَّل» والأرقام الثلاثة** (`p4:132`) | `amount − collected_amount` في الاستعلام | `amount − (SELECT Σ …)` بفهرس `paper_id`، ورقم الأوراق للطرف صغير |
| **المزامنة** | عمود في `columnsAddedAt[202]`. عميل 201 يُجرَّد عنه فيرى الورقة كاملة غير محصَّلة | جدول جديد لا يطلبه 201 فيرى الشيء نفسه. **متساويان** |
| **التزامن** (تحصيلان جزئيان معاً من جهازين) | التحديث الشرطي يمنع التجاوز ذرياً | قفل صف الورقة `FOR UPDATE` على PG، ثم فحص `Σ + جديد < amount`، ثم الإدراج، في معاملة المضيف. والمستقل بكاتب واحد |
| **عملة الجزء** (§5) | لا مكان لسعر كل جزء | `foreign_amount` و`exchange_rate` لكل جزء، فيُشتق فرق الصرف لكل جزء |
| **الورقة الصادرة (دفع جزئي)** | نفس العمود باسم مضلِّل | نفس الجدول، والاتجاه من الورقة |
| **الكلفة** | 1 عمود | جدول 22 عموداً |

**التوصية: (ب) `paper_collections`.**
- **الدليل الحاسم ثلاثة:**
  1. «العكس لا الحذف» مبدأ الشركة (`fin:16`، `fin:38`: «التصحيح بقيود عكسية»)، و(أ) لا يسع عكس جزء بعينه.
  2. «سجل تدقيق للمستخدم والوقت والفرع والسبب» (`fin:38`) غير ممكن على أجهزة الشبكة في (أ)، لأن التاريخ لا يُسحب.
  3. عملة كل جزء (§5) لا مكان لها في (أ).
- **الكلفة الإضافية** جدول واحد يركب دورة 202 الواقعة أصلاً، **وتُفادى 203** إن طُلب لاحقاً عكس جزء أو عملته.
- **لا أوصي بالجمع** (جدول + عمود مخبَّأ): العمود المخبَّأ مصدر حقيقة ثانٍ يفترق.

### 6-ج `paper_collections` (22 عموداً)

**الملف:** `tables/paper_collection_tables.dart` (part).

| العمود | Drift | SQL | الافتراضي | القيود | السبب |
|---|---|---|---|---|---|
| `id` | `integer().autoIncrement()` | PK | — | — | `namespacedTables` |
| `paper_id` | `integer().references(CommercialPapers, #id)` | `INTEGER NOT NULL REFERENCES commercial_papers(id)` | — | FK (`:122` قبله، وغير مقصوص) | — |
| `amount` | `real()` | `REAL NOT NULL` | — | CHECK `amount > 0` (جدول جديد) | مبلغ الجزء بالأساسية |
| `collected_at` | `dateTime()` | `INTEGER NOT NULL` | — | — | تاريخ القيمة، ويُفحص بالفترة المفتوحة (`validateFinancialPeriod`، كالقديم `:257`) |
| `method` | `text().withLength(max: 10)` | `TEXT NOT NULL` | — | — | `cash`/`bank`: من حالة الورقة (مودعة ⇒ بنك)، أي علاج «النقد دائماً» |
| `safe_id` | `integer().nullable()` **بلا FK** | `INTEGER` | NULL | — | الخزنة أو البنك المقابل، وحركة الخزنة في المعاملة نفسها (`_cpCreditSafeForPaper`). بلا FK لأن `safes` مقصوص بالفرع (§2-أ) |
| `journal_entry_global_id` | `text().nullable()` | `TEXT` | NULL | — | مرجع منطقي، لأن `journal_entries` مقصوص. القيد حتمي `JournalEntryGid.compute(sourceCommercialPaper, paperGid, 'partial_<collectionGid8>')`، فإعادة الإرسال لا تكرر |
| `reversed_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | عكس الجزء |
| `reversed_by` | `integer().nullable().references(Users, #id)` | FK | NULL | — | — |
| `reverse_reason` | `text().nullable()` | `TEXT` | NULL | — | إلزامي في الكاتب عند العكس |
| `reversal_journal_entry_global_id` | `text().nullable()` | `TEXT` | NULL | — | القيد العكسي الحتمي `partial_rev_<…>` |
| `user_id` | `integer().references(Users, #id)` | `INTEGER NOT NULL` | — | FK | المحصِّل |
| `branch_id` | `integer().nullable()` **بلا FK** | `INTEGER` | NULL | — | فرع العملية (`fin:38`)، وعليه فحص الصلاحية |
| `notes` | `text().nullable()` | `TEXT` | NULL | — | — |
| `foreign_amount` | `real().nullable()` | `REAL` | NULL | — | §5-أ |
| `exchange_rate` | `real().nullable()` | `REAL` | NULL | — | §5-أ (سعر يوم التحصيل) |
| `created_at` | `dateTime().withDefault(currentDateAndTime)` | `INTEGER NOT NULL` | الآن | — | — |
| الخمسة | §2-أ | | | | — |

**الفهارس:** `@TableIndex` `idx_pc_paper(paper_id)`، و`idx_pc_date(collected_at)`.

### 6-د القواعد (كود على المضيف، دوال نقية تُختبر)

**`remaining(paper)`** = `paper.amount − Σ amount (reversed_at IS NULL AND deleted_at IS NULL)`.

**التحصيل أو الدفع الجزئي:**
- **مسموح فقط** من الحالات الحيّة: `pending`، `in_portfolio`، `deposited`، `deposited_for_collection` للوارد (`commercial_paper_cash_account_dao.dart:71-76`)، و`pending`/`issued` للصادر.
- **يُرفض** من `collected`/`cashed`/`bounced`/`endorsed`/`cancelled`/`returned`. هذا علاج «يقبل `collected/bounced/endorsed`».
- **شرط المبلغ:** `0 < x < remaining`. المساواة تُعامل تحصيلاً كلياً بالانتقال العادي.
- **قيد الوارد:** مدين البنك (إن كانت مودعة) أو النقد / دائن أوراق القبض.
- **قيد الصادر:** مدين أوراق الدفع / دائن البنك.
- **الحركة:** حركة خزنة مقابلة، **ولا `adjustPartyBalance`**، لأن الرصيد خُفِّض بكامل الورقة عند الاستلام (و-5). فالجزئي نقل من أصل إلى أصل، والكشف لا يتغير.
- **الربط الناقص للحساب** ⇒ `warnMissing` ورفض، **لا تخطٍّ صامت**.

**التحصيل الكلي بعد أجزاء:** انتقال `collected`/`cashed` العادي يقيّد **`remaining`** لا `amount` (تعديل في `_autoPostPaperStatusChange`).

**ما يُعكس بـ`remaining` لا `amount`** (تعديل `commercial_paper_cash_account_dao.dart:185,229,231` و`_cpApplyBalanceSideEffects`):
- **الارتداد بعد أجزاء:** يعيد ديناً بـ`remaining` (مدين العميل / دائن أوراق القبض)، والأجزاء المحصَّلة تبقى. ويؤكده المحاسب (ق-ح5، ق-ج1).
- **الإلغاء بعد أجزاء:** يعكس `remaining` فقط.
- **إعادة الإيداع:** تعيد `remaining`.

**عكس جزء:** بصلاحية `papers_partial_reverse`، وسبب إلزامي، في فترة مفتوحة. يُكتب قيد عكسي حتمي وحركة خزنة عكسية، ثم `reversed_*`. **لا حذف للصف.** ولا عكس لجزء بعد ارتداد الورقة أو إلغائها (يُحسم مع ق-ج2).

**الكشف** (`party_transactions_dao.dart:316-399`): الإنشاء يبقى بـ`amount` الأصلي (يحلّ العيب 4 تلقائياً بعدم الكتابة فوقه). والأجزاء **لا تظهر حركاتٍ** في الكشف لأنها لا تمسّ الرصيد. وقسم غير المحصَّل يعرض `remaining`، مع عمود «محصَّل جزئياً» بياناً.

**الحالة:** لا حالة جديدة. «محصَّلة جزئياً» **مشتقة** (`Σ > 0` والحالة حيّة)، كما «محوَّل جزئياً» للطلب في 201 (`spec:347`). ولا تُكتب `partial_collected` في التاريخ بعد اليوم، وتعليق `partially_cashed` في الجدول يُصحَّح.

### 6-هـ البيانات القديمة (قبل bcf0559f)

أوراق حُصِّلت جزئياً بالمسار القديم: `amount` = المتبقي، وصف تاريخ `partial_collected` بنص فيه المبلغ، وقيد نقد بلا خزنة.
- **الترحيل لا يمسّها** (§2-ب الخطوة 4): يجرد فقط في `v202_legacy_partial_papers_baseline`.
- **السبب:** استرداد الأصل من نص حر يعتمد صيغة `toStringAsFixed(AppConstants.decimalPlaces)` (`commercial_paper_cash_account_dao.dart:273-274` [قرأت]). وكتابة `amount` من جديد تغيّر الكشف لطرف قائم، فهو تصحيح بيانات يعتمده المحاسب (`p4:230` ق-9).
- **أداة المشغّل** (بعد التسليم، على نمط `p4` ب-2): تقرير بكل ورقة، فيه المبلغ المستعاد من النص والفرق بين الكشف والرصيد والخزنة. ثم بتوقيع المحاسب ولكل ورقة: يُدرج صف `paper_collections` بـ`notes='legacy'` ويُعاد `amount` للأصل، **بلا قيد جديد** للجزء لأن القيد القديم موجود، مع قيد تصحيح الخزنة إن قرره المحاسب.

### 6-و كيف تعود الميزة المعطَّلة

1. **W-1 (التوليد):** الجدول والأكواد.
2. **كود:**
   - `_cpPartialCollectionEnabled` لا يعود ثابتاً، بل يقرأ الإعداد `papers_partial_collection_enabled` (افتراضي 0)، وحارس `partialChequeCollection` على العميل.
   - **يُحذف `_cpPartialCollectionLegacy` نهائياً.** كان «محفوظاً حرفياً لعودته» (`:235-237`)، لكن العودة بتنفيذ جديد لا بذلك الجسم.
   - `partialCollection` الجديد على المضيف، ومسار عكس `POST /api/commercial-papers/<id>/collections/<gid>/reverse`.
3. **الأكواد** (بيانات): `papers_partial_collect` لمن يملك اليوم التحصيل، و`papers_partial_reverse` حساس لمدير النظام.
4. **الاختبارات الفاشلة أولاً:**
   - لكل انتقال بعد جزء: **الكشف = `parties.balance` = الأستاذ**.
   - جزءان متزامنان لا يتجاوزان.
   - إعادة الإرسال لا تكرر.
   - الصادر يقيّد أوراق الدفع.
   - عكس جزء يعيد الخزنة والقيد ولا يمسّ الرصيد.
   - الارتداد والإلغاء بعد جزء بـ`remaining`.
5. **التفعيل:** المالك يقلب الإعداد بعد اجتياز الاختبارات وتوقيع المحاسب على صيغة الارتداد بعد جزء (ق-ج1).

## 7. الأخطار والتبعيات والترتيب وعدّ 202 وما لا يدخل وسؤال 203

### 7-أ الأخطار

| # | الخطر | التخفيف |
|---|---|---|
| خ-1 | **الدورة الواحدة:** أي عمود يُكتشف بعد التوليد يعني 203 | §7-د: كل قرار يمسّ الأعمدة يُحسم قبل W-1، والمشروط يُقرَّر بنعم أو لا لا بـ«لاحقاً» |
| خ-2 | **حدود حجم الملفات** (`file_size_ratchet`): `permission_codes.dart` كان 92971/93672 و`role_grant_matrix.dart` 29674/30720 (`spec:582-583`)، ونحو 30 كوداً جديداً ≈ 3 كيلوبايت | ملفات `permission_master_entries_v202.dart` و`role_grant_matrix_v202.dart` على نمط v201 (§1-ب). **القياس الحالي لم يُعَد** [لم أتحقق] |
| خ-3 | **عدم توقيع الشركة:** الرد الرابع (`r4:95`) ووثيقة V3 (`wf:85-86`) بلا توقيع | توقيع هذا التصميم بوابة W-0 (`wf:82`) |
| خ-4 | **Defender غير متاح أو معطَّل** على مضيف العميل | `scan_status='unscanned'` + إعداد الرفض، واختبار ميداني على مضيف حقيقي قبل تفعيل Word/Excel |
| خ-5 | **نمو القاعدة بالمرفقات** يطيل النسخة اليومية ونسخة الترقية | §4-ب: مخزن ملفات خلف إعداد، ورقم الحجم في شاشة النسخ |
| خ-6 | **عميل 201 يبالغ في «غير المحصَّل»** لورقة محصَّلة جزئياً | الترقية: المضيف ثم العملاء، وعدم تفعيل الجزئي قبل ترقية العملاء. يُكشف بـ`lan_paired_devices.last_client_schema` القائم (`spec:435`) |
| خ-7 | **المحرك القديم يقرؤه `home_alerts_panel` و`approval_dashboard_screen`** | تُعاد كتابتهما على `wf_tasks` في W-5 قبل تقاعد الجداول القديمة (ق-م5) |
| خ-8 | **حرّاس المزامنة** (`sync_coverage_guard_test`، `pg_sync_hardened_tables_guard_test`، `client_schema_*`، `schema_v201_columns_guard_test`) تفشل بإضافة جداول | تُحدَّث في W-1/W-2 كما في 201 (`spec:540`). وجدول `wf_notifications` بلا أعمدة مزامنة قد يحتاج استثناءً في حارس التغطية [لم أتحقق] |
| خ-9 | **المهمة الدورية للمهل** على المضيف وحده | تعمل على المضيف والمستقل، وتتسامح مع الإيقاف (تحسب المتأخر عند الإقلاع) |
| خ-10 | **«مدير الموظف»** يتطلب إدخال `users.manager_user_id` لكل مستخدم | فراغه ⇒ المسار يتوقف ويبلّغ (`wf:18`)، والمحقِّق يحذّر عند النشر إن كان المسار يستعمل الإسناد وأي مستخدم نشط بلا مدير |
| خ-11 | **مسار المضيف لحالة العرض يكتب أي حالة** (§1-أ) | يُصلح **قبل** المحرك (كود بلا مخطط) |
| خ-12 | **اتساع المحرك بلا موافقة** | `document_type` خارج `{sales_order, quotation}` يرفضه المحقِّق في 202 بقائمة بيضاء في الكود (`wf:40`) |

### 7-ب عدد أعمدة وجداول 202 الإجمالي (على نمط `spec:65-98`)

**الجداول الجديدة (8 جداول، 131 عموداً):**

| الجدول | الأعمدة | التفصيل |
|---|---|---|
| `wf_definitions` | **12** | 7 خاصة + 5 مزامنة |
| `wf_definition_versions` | **15** | 10 + 5 |
| `wf_instances` | **20** | 15 + 5 |
| `wf_tasks` | **19** | 14 + 5 (بلا `created_at`) |
| `wf_events` | **19** | 14 + 5 |
| `wf_delegations` | **17** | 12 + 5 |
| `wf_notifications` | **7** | 7، بلا مزامنة (مضيف فقط) |
| `paper_collections` | **22** | 17 + 5 |
| **المجموع** | **131** | 109 للمحرك + 22 |

**الأعمدة المضافة على جداول قائمة (14 عموداً):**

| الجدول | المضاف | الأعمدة |
|---|---|---|
| `attachments` | **8** | `version_no`، `supersedes_global_id`، `locked_at`، `stage_key`، `scan_status`، `scanned_at`، `deleted_by`، `delete_reason` |
| `commercial_papers` | **4** | `currency_id`، `exchange_rate`، `foreign_amount`، `exchange_rate_date` |
| `users` | **1** | `manager_user_id` (بلا FK، مرجع ذاتي) |
| `branches` | **1** | `manager_user_id` (بلا FK: `users` يُسحب بعد `branches`) |
| **المجموع** | **14** | 8 + 4 + 1 + 1 |

**الإجمالي في Drift: 8 جداول جديدة و145 عموداً (131 + 14).**

**مشروط يُحسم قبل التوليد (حتى +4 أعمدة، وجدول محتمل):**
- `safe_transactions.exchange_rate_date` (+1، ق-ح1).
- `payments.currency_id/exchange_rate/foreign_amount` (+3، ق-ح8).
- `sales_invoice_payment_parts` إن أكدت الشركة الشيك أو الرصيد الدائن ساقاً في مختلط POS (`r4:90` «للتأكيد»؛ `spec:812`)؛ تصميمه خارج هذه الوثيقة.

**الحد الأقصى بلا الجدول المحتمل: 149.**

**إزالة من Drift (مشروطة بـق-م5):** الأصناف الأربعة `ApprovalWorkflows` و`ApprovalSteps` و`ApprovalRequests` و`ApprovalDecisions`، وتُبقى الجداول فعلياً على نمط الحجوزات. تدخل `kRetiredSyncTables` و`rawSqlManagedTables` على PG. `sod_*` و`notifications` لا تُمسّ.

**خارج Drift (بلا توليد):**
- **الفهارس الخام:**
  - الفريدة الجزئية: `ux_wf_def_type_branch`، و`ux_wf_ver`، و`ux_wf_ver_published`، و`ux_wfi_open_doc`، و`ux_wfe_idem`، و`ux_wfn`.
  - العادية: `idx_attachment_supersedes`.
- **الإعدادات وأكواد الصلاحيات:** 13 للمحرك + 5 لتقسيم العرض + 7 للمرفقات + 2 للأوراق = **27 كوداً**، و`quotes_manage` يتقاعد.

**المطابقة مع 201:** 201 = 3 جداول و89 عموداً (`spec:90`). و202 = 8 جداول و145 عموداً، والحد الأقصى المشروط 149.

### 7-ج ما لا يُدخل في 202 ولماذا

| البند | السبب |
|---|---|
| `revision` و`workflow_status` على الطلب والعرض (`spec:622`) | تحلّ محلهما `wf_instances.document_hash` واللقطة (§3-ب-3)، فلا `ALTER` لكل نوع مستند يُضاف لاحقاً |
| `branch_id` على `attachments` | المستند نفسه غير مقصوص، والإنفاذ بفرع المستند على المضيف (§4-د) |
| أرصدة الطرف لكل عملة | مشروع مستقل كبير (ق-ح7). إن طُلب فهو **203 حتماً** |
| فاتورة المبيعات وإذن التسليم في المحرك | و-2 و`wf:37`، `wf:79` |
| توسيع المحرك إلى المشتريات والسندات والمردودات والتحويلات والموارد البشرية | «لا يعتمد التوسع الفعلي دون موافقة الإدارة» (`wf:40`). **المخطط جاهز بلا تغيير** (§3-ب-3)، فالتوسع كود |
| واجهة الهاتف للمحرك والمرفقات | تتبع قناة الهاتف (ق-ش7)، والمسارات جاهزة |
| السحابة `server/` (تطبيق المالك والمندوب) | مخطط مستقل لم يُفتح في 201 (`spec:558,817`) |
| بريد أو SMS أو Push | لم تطلبه الشركة (`wf:33` «إشعار» و«تذكير» فقط) |
| تقويم العمل والعطل للمهل | غير منصوص؛ ساعات مطلقة (ق-ش9) |
| مزامنة `notifications` العام | لا حاجة له بوجود `wf_notifications` |
| جدول مصادرة مستقل | «لا شاشة مستقلة للمصادرة أو الإرجاع» (`r4:94`) |
| أعمدة التوقيع الإلكتروني للإذن | صورة التوقيع مرفق (§4-أ) |
| CHECK على أعمدة `ALTER` | قاعدة 201 (`spec:120`) |
| إسقاط الجداول المتقاعدة | مؤجَّل بشروط، كالحجوزات |
| إعادة استعمال المحرك القديم بـ`ALTER` | `entityId` محلي و`autoApproveBelow` والتجاوز بالتصعيد تناقض V3 (§1-أ)، وجداول جديدة أنظف من ترقيعه |

### 7-د هل تكفي 202 أم نحتاج 203؟

**الحكم: تكفي 202 بشرطين.**
1. **يُدمج الآن ما يسدّ أسباب 203 المعروفة:**
   - أعمدة العملة المحايدة الستة (§5-ب البديل «س»).
   - `paper_collections` بدل عمود (§6-ب).
   - عمودا المدير (§3-ج).
   - البصمة بدل `revision` (§3-ب-3).
2. **يُحسم المشروط بنعم أو لا قبل W-1** بمهلة يحددها المالك. أقترح أسبوعين من تسليم هذه الوثيقة للشركة والمحاسب. والمشروط ثلاثة: ق-ح1 (+1)، وق-ح8 (+3)، ودخول الشيك أو الرصيد في مختلط POS (جدول). **الصمت يعني لا.**

**اعتراضات بدليل على البديل الأضيق:**
- **ضد إخراج العملة إلى 203:** الأعمدة حقائق لا معالجة، وأمثلة المحاسب تُحدد **القيود** لا **الحقول**. وكلفة إدراجها معطّلة ستة أعمدة قابلة للفراغ، مقابل دورة توليد كاملة (~ساعتان + ترحيل + إصدار مزامنة ثالث + اختبار توافق 201/202/203).
- **ضد عمود `collected_amount`:** يعالج العيبين 3 و4، لكن أول طلب «اعكس هذا الجزء» أو «بأي سعر حُصِّل هذا الجزء» يعيدنا إلى جدول، أي 203 (§6-ب).
- **ضد `revision` على المستندات:** كل نوع مستند يدخل المحرك لاحقاً سيحتاج `ALTER`، أي دورة توليد. والبصمة تُغني تماماً (§3-ب-3).

**ما يجعل 203 حتمية رغم ذلك:**
- أرصدة لكل عملة (ق-ح7 = ب).
- تأكيد متأخر لجدول أجزاء الدفع.
- طلب الشركة حقلاً تنظيمياً غير «المدير» (القسم أو الإدارة) للإسناد.
- **قصّ الإشعارات بالمستخدم في المزامنة:** آلية جديدة لكنها كود. وإن طُلبت الإشعارات على أجهزة غير متصلة فهي عمود فرع أو مستخدم في جدول مزامَن.

### 7-هـ الترتيب المقترح للموجات

**موقع 202 من 201:** موجات 201 المتبقية (P4 ب-1ب التظهير، وج ذرّية سند الشيك، ود الاسترداد، وهـ «رصيد دائن»، وP5) **تسبق** توليد 202، بنص «بعد الانتهاء من تطوير مستندات المبيعات واعتمادها» (`r4:92`). أما ما لا يحتاج مخططاً فيبدأ الآن بالتوازي.

| الموجة | المحتوى | يحتاج قبله | يبدأ |
|---|---|---|---|
| **الآن-1** | دوال المحرك النقية: المحقِّق، والموجِّه، ومحلّل المُسنَدين، والخريطة، والبصمة، **باختبارات فاشلة أولاً**. **لا تلمس قاعدة** | لا شيء | **فوراً** |
| **الآن-2** | الفحص الأمني النقي: المُكتشف السحري، وفحص OOXML وPDF، وغلاف Defender وتجربته على مضيف Windows | لا شيء (التفعيل يحتاج ق-ش5) | **فوراً** |
| **الآن-3** | سدّ ثغرات 201 بلا مخطط: خريطة انتقالات العرض على المضيف (خ-11)، ومرفقات الطلب والعرض بالسياسة الحالية (`spec:789`)، وإنفاذ فرع المستند على مسارات المرفقات (§4-د) | — | **فوراً** |
| **الآن-4** | دوال التحصيل الجزئي النقية (`remaining`، ومن أي حالة، والقيد بحسب الاتجاه والإيداع) | — | **فوراً** |
| **W-0** | توقيع الشركة لهذا التصميم + أجوبة §8 الحاجبة (ق-ش1 إلى ق-ش6، ق-م1 إلى ق-م4) + جواب المحاسب على المشروط أو انقضاء المهلة | تسليم الوثيقة | بعد التسليم |
| **W-1 (حصري)** | الجداول والأعمدة، والاستخراجات (خ-2)، و`schema_v202.dart`، والترحيل واختباراته، والأكواد، **ثم `build_runner` مرة واحدة** | W-0 + تسليم مستندات 201 | بعد W-0 |
| **W-2** | المزامنة، و`columnsAddedAt[202]`، والحارس بالخريطة، والتقاعد إن قُرر، واختبار توافق 201 | W-1 | — |
| **W-3/W-4** | المحرك على المضيف (§3-ط) | W-2 | — |
| **A-1** | المرفقات: الأعمدة الثمانية في الكتّاب، والقفل والنسخ، والفحص على المضيف، والإعداد الإداري، ومخزن الملفات خلف إعداد | W-2، والآن-2 | بالتوازي مع W-3 |
| **C-1** | التحصيل الجزئي (§6-و)، وتصحيح الإلغاء والارتداد بالمتبقي | W-2، والآن-4. **التفعيل** بعد ق-ج1 | بالتوازي |
| **W-5** | الشاشات | W-4، A-1 | — |
| **F-1** | الشيكات الأجنبية: الكتّاب والقيود والكشف | W-2 + **أمثلة المحاسب** (ق-ح14) | **ينتظر المحاسب** |
| **W-6** | قبول V3 والمرفقات والأوراق، ثم التسليم | الكل ما عدا F-1 إن تأخر المحاسب | — |

**التكلفة الإجمالية:**
- **المحرك:** 12–17 جلسة (§3-ط).
- **المرفقات (A-1):** 3–4، **والتحصيل الجزئي (C-1):** 1–2، **والأجنبي (F-1):** 2–3.
- **الآن-1 إلى الآن-4:** 3–4، وتُحتسب من المحرك جزئياً.
- **المجموع:** نحو **19–27 جلسة** [استنتجت، تقدير].

**ما يحتاج الشركة أو المحاسب قبل البناء:**
- **الشركة قبل W-1:** اعتماد التصميم، وأنواع المرفقات، والنطاق.
- **المحاسب قبل تفعيل F-1:** أمثلة القيود.
- **المحاسب قبل تفعيل C-1:** صيغة الارتداد بعد جزء.
- **الباقي يبدأ فوراً.**

## 8. الأسئلة المرتَّبة

> مرتّبة: **الحاجب للتوليد أولاً**، ثم الحاجب للتفعيل، ثم ما لا يحجب. **لا تكرار للمحسوم:**
> - و-9 «جزء من المرحلة الحالية بعد المستندات».
> - و-10 «العربون أساسي».
> - و-8 «صلاحيات لكل فرع».
> - م-1 «201 ثم 202».
> - «لا شاشة مصادرة» (`r4:94`).
> - تعطيل الجزئي حتى 202 (bcf0559f).

### 8-أ للشركة (الإدارة)

| # | السؤال | توصيتي | يحجب |
|---|---|---|---|
| ق-ش1 | **اعتماد هذا التصميم** بديلاً عن «مخطط المسارات والشاشات وتصميم قاعدة البيانات» المطلوب (`wf:82`)، **ومنه:** المراحل JSON في إصدار مجمَّد، وجداول تشغيل علائقية (§3-ب-1) | نعم | **التوليد** |
| ق-ش2 | **نطاق المرحلة الأولى:** طلب البيع وعرض السعر فقط، والبقية لا تُفعَّل في 202 (`wf:40`)؟ | نعم | **التوليد** (القائمة البيضاء) |
| ق-ش3 | **«التغيير الجوهري»** الذي يبطل الموافقة (`wf:37`): العميل، والأصناف، والكميات، والأسعار، والخصومات، وطريقة الدفع، والعملة، **والمرفقات ذات النوع «طلب شراء العميل/اتفاقية/عرض سعر»**. وغير جوهري: الملاحظات، ومرجع العميل، وشروط التسليم، وعنوانه | كما أعلاه | التفعيل (كود) |
| ق-ش4 | **الشركة:** القاعدة الواحدة = كيان قانوني واحد، فلا عمود شركة؟ (`wf:5` «حسب الشركة») | نعم، وإن وُجدت شركات متعددة في قاعدة واحدة فأخبرونا الآن | **التوليد** |
| ق-ش5 | **أنواع المرفقات وحجمها وعددها** (`wf:56`، `r4:92`): صور jpeg/png/webp، وPDF، وdocx، وxlsx؛ 5 ميغا (حتى 10 بإعداد)؛ 10 ملفات (حتى 20). و**رفض** .doc/.xls/.docm/.xlsm/.csv | كما أعلاه | تفعيل Word/Excel |
| ق-ش6 | **حجم المرفقات المتوقع وتشفيرها:** كم مستنداً شهرياً بمرفقات، وبأي متوسط حجم؟ وهل أقراص المضيف مشفّرة (BitLocker)؟ | الإجابة تحدد `db` أو `fs` (§4-ب). التوصية `db` حتى 2 جيجا | لا |
| ق-ش7 | **الهاتف:** صندوق المهام والمرفقات على الهاتف شرط لقبول 202 (`wf:54`، `wf:80`)، أم موجة تالية بعد قناة الهاتف؟ | تالية؛ المسارات جاهزة، والعرض والتنزيل على هواتف M1 أولاً | لا (كود) |
| ق-ش8 | **المرفوض:** هل يُعاد إرسال المستند المرفوض بعد تعديله، أم يبقى الرفض نهائياً (`wf:14` «الرفض يوقف المسار»)؟ | يبقى المثيل نهائياً، ويجوز إرسال جديد بعد التعديل بصلاحية `wf_submit`، كمثيل جديد له سجله | لا |
| ق-ش9 | **المهلة:** بالساعات المطلقة، أم بساعات العمل وتقويم العطل؟ | مطلقة في 202 | لا |
| ق-ش10 | **مضاد الفيروسات:** إن لم يتوفر Defender على المضيف، يُرفض Word/Excel أم يُقبل بشارة «لم يُفحص»؟ | يُرفض المكتبي، ويُقبل الصور وPDF بعد الفحص البنيوي | لا |
| ق-ش11 | **أجزاء الدفع في POS:** هل يدخل الشيك أو الرصيد الدائن ساقاً في الدفع المختلط (`r4:90` «للتأكيد»)؟ | **لا** (`spec:812`). والجواب مطلوب قبل التوليد، فـ«نعم» متأخرة تعني 203 | **التوليد** |

### 8-ب للمالك

| # | السؤال | توصيتي | يحجب |
|---|---|---|---|
| ق-م1 | الحجم: 8 جداول و145 عموداً (حتى 149 مشروطاً) في دورة واحدة | موافقة | **التوليد** |
| ق-م2 | **التحصيل الجزئي بجدول `paper_collections`** بدل عمود `collected_amount` المذكور في تعليق الكود (`commercial_paper_cash_account_dao.dart:79-85`) | الجدول (§6-ب) | **التوليد** |
| ق-م3 | **أعمدة العملة المحايدة الستة** معطّلة قبل أمثلة المحاسب (§5-ب «س») | نعم، بسطر موافقة من الشركة | **التوليد** |
| ق-م4 | **`users.manager_user_id` و`branches.manager_user_id`** لإسناد «مدير الموظف ومدير الفرع» (`wf:18`) | نعم (عمودان رخيصان يمنعان 203) | **التوليد** |
| ق-م5 | **تقاعد المحرك القديم** (`approval_*` الأربعة) على نمط الحجوزات، وحذف طلب الموافقة التلقائي لكل فاتورة (`accounting_autopost_cash_sale_dao.dart:462-475`)؟ يسبقه تقرير قراءة فقط على قاعدة حقيقية بعدد الصفوف | نعم إن كان التقرير فارغاً أو تجريبياً، وإلا تُبقى الأصناف للقراءة | **التوليد** (يغيّر قائمة الأصناف) |
| ق-م6 | **الأوراق المحصَّلة جزئياً قديماً:** جرد في الترحيل بلا مساس، وتصحيح لكل ورقة بأداة وتوقيع المحاسب (§6-هـ) | نعم | لا |
| ق-م7 | **منع الاعتماد الذاتي لطلب البيع حين المحرك معطَّل:** غائب اليوم (§1-أ). يُطبَّق الآن؟ | نعم، مع استثناء مدير النظام بسبب وسجل، على نمط `wh_self_approval` | لا (كود) |
| ق-م8 | **`wf_exception_manage` و`attachments_delete_approved` و`papers_partial_reverse`:** لمدير النظام وحده، وهل تُدرج في `criticalFinancialOps` (صف صريح حتى للمدير)؟ | لمدير النظام وحده. `papers_partial_reverse` فقط في `criticalFinancialOps` | لا |
| ق-م9 | **مهلة جواب المحاسب** على المشروط قبل التوليد | أسبوعان من التسليم، والصمت = خروج المشروط (§7-د) | **التوليد** |

### 8-ج للمحاسب

**الشيكات الأجنبية والتسديد بعملة مختلفة:** ق-ح1 إلى ق-ح14 في §5-ج. **الحاجب للتوليد منها:** ق-ح1 (تاريخ السعر على السند) وق-ح7 (أرصدة لكل عملة) وق-ح8 (التسديد التقاطعي). **والباقي يحجب التفعيل فقط.**

**التحصيل الجزئي:**

| # | السؤال | توصيتي | يحجب |
|---|---|---|---|
| ق-ج1 | **الارتداد بعد تحصيل جزئي:** يُعاد المتبقي وحده ديناً على العميل (مدين العميل / دائن أوراق القبض)، وتبقى الأجزاء المحصَّلة؟ | نعم | تفعيل C-1 |
| ق-ج2 | **عكس جزء محصَّل:** بقيد عكسي في فترة مفتوحة، وممنوع بعد ارتداد الورقة أو إلغائها؟ | نعم | تفعيل C-1 |
| ق-ج3 | **الدفع الجزئي لشيك صادر:** مدين أوراق الدفع / دائن البنك لكل جزء، كالتحصيل الكلي؟ | نعم | تفعيل C-1 |
| ق-ج4 | **الأوراق المحصَّلة جزئياً بالمسار القديم** (قيد نقد بلا حركة خزنة): يُصحَّح فرق الخزنة بقيد لكل ورقة بعد التقرير؟ | لكل ورقة على حدة بعد المراجعة (`p4:230`) | لا |

---

**حدود هذه الوثيقة:**
- لم يُشغَّل أي اختبار ولا بناء، و«يفشل أولاً» خطة لا نتيجة.
- **الأعداد** في §7-ب محسوبة من جداول هذه الوثيقة.
- **ما نقله القرّاء المساعدون** (المسوم [قارئ]) لم أُعِد فتحه، ومنه: جداول المرفقات ودالة حذفها واختبارها، وتفاصيل `delta_pull_service` خارج الأسطر التي قرأتها، والفواتير والعملات خارج `commercial_finance_tables.dart`.
- **الأحكام المحاسبية** أسئلة لا آراء.
- **عدد صفوف القواعد الاصطناعية** وعدد النسخ الاحتياطية المحتفظ بها لم أتحقق منهما، فأرقام §4-ب تقدير بافتراضات معلنة.
