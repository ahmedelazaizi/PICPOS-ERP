# مراجعة تقوية حدود التجربة (DEFECT-080..083)

- **النطاق:** HEAD `689993b1` + تغييرات العامل غير المُودَعة: `git diff -- lib/core/trial lib/data/database/daos lib/services/api` + `lib/core/trial/manual_journal_source.dart` + `lib/services/api/server_journal_source.dart` + `test/qa_e2e/trial_gaps_test.dart`.
- **الطريقة:** مراجعة قراءة فقط. لم يُشغَّل أي أمر Flutter/Dart ولا أي اختبار في هذه المراجعة، فادعاءات «نجح» الواردة في تقرير العامل لم يُعِد المراجع التحقق منها.

## الحكم: **رفض بالصيغة الحالية** (يصبح «قبول مع تعديلات» بعد F1 وF2)

سدّ ثغرة التزوير نفسها سليم: كل إدراج جديد عبر `/api/journals` يمرّ الآن على حارس المعاملة. المشكلة أن الإصلاح طُبّق دون شرط على **كل** التثبيتات، فغيّر شكل بيانات الأستاذ ومنطق إزالة التكرار وبوابة الفترة على النسخ المُفعَّلة أيضاً، وعلى قيود النظام التي يدفعها أجهزة العميل. هذا يخالف صراحةً شرط «التثبيت المُفعَّل لا يتأثر إطلاقاً».

---

## إجابات الأسئلة

### (1) هل ما زال ممكناً تفادي حد الخمسين قيداً يدوياً؟
الحقول التي تحدد «آلي» في المسار العام:

| الحقل | مَن يتحكم | الأثر بعد التغيير |
|---|---|---|
| `isAutoPosted` / `is_auto_posted` | العميل | **يُتجاهل.** لم يعد يُقرأ في [api_data_accounting.dart:200-202](<lib/services/api/data/api_data_accounting.dart#L200-L202>)، والإدراج في [api_data_accounting.dart:265-272](<lib/services/api/data/api_data_accounting.dart#L265-L272>) يأخذ القيمة الافتراضية `false` ([accounting_dao_writes.dart:59](<lib/data/database/daos/accounting_dao_writes.dart#L59>)) |
| `referenceType` / `referenceId` | العميل | يُستعمل **فقط** للبحث عن قيد قائم في [server_journal_source.dart:16-36](<lib/services/api/server_journal_source.dart#L16-L36>)، ولا يُخزَّن أبداً |
| `globalId` | العميل | إذا طابق قيداً قائماً يُعاد `duplicate` **بلا إدراج** ([api_data_accounting.dart:216-233](<lib/services/api/data/api_data_accounting.dart#L216-L233>)) |
| `is_auto_posted`/`is_posted`/`is_deleted` للصف المخزَّن، وسطوره | الخادم | شرط الإقرار في [server_journal_source.dart:22-35](<lib/services/api/server_journal_source.dart#L22-L35>) |
| `TrialState.limitsActive` | الخادم | [trial_limits.dart:119](<lib/core/trial/trial_limits.dart#L119>) |

نتيجة الأشكال العدائية التي جُرّبت:
- **`sales_invoice` + `referenceId` مزيَّف:** لا يوجد مرشّح، فيُدرَج يدوياً ويُحسَب. **لا تفادي.**
- **`sales_invoice` + `referenceId` حقيقي + سطور مطابقة:** يُعاد القيد القائم ولا يُدرَج شيء. **لا تفادي**، لأنه لا صف جديد.
- **إعادة حمولة صندوق الصادر** (`journals`/`journal_entries`): تمرّ بالمسار نفسه ([offline_sync_worker_replay_finance.dart:92-112](<lib/services/offline_sync_worker/offline_sync_worker_replay_finance.dart#L92-L112>)). **لا تفادي.**
- **`globalId` لقيد قائم:** إقرار بلا إدراج. **لا تفادي.**
- **مسارات sync/الاستيراد الجماعي:** لا يوجد مسار POST لرفع قيود بالجملة. الكتابة الوحيدة هي `router.post('/api/journals', …)` في [api_routes_write.dart:78](<lib/services/api/routes/api_routes_write.dart#L78>)، و`/api/sync/heartbeat` لا يكتب قيوداً. السحب (`JournalSyncStrategy`) يعمل على العميل فقط.
- **مسودّة ثم اعتماد:** الحارس في رأس `createJournalEntry` قبل فرع `asDraft` ([accounting_dao_writes.dart:110-112](<lib/data/database/daos/accounting_dao_writes.dart#L110-L112>)). **لا تفادي.**
- **ما يتبقّى قائماً:** قيد مكافئ وظيفياً عبر سند التحويل المحاسبي (انظر F7). هذه مسألة سياسة، لا ثغرة في هذا الفرق.

### (2) هل «إقرار القيد الموثَّق من الخادم» يتحقق فعلاً؟
جزئياً فقط. هو يثبت وجود صف `is_auto_posted=1` مرحَّل غير محذوف بالـ`referenceType/referenceId` نفسيهما وبمجموعة سطور مطابقة. لكنه **لا** يثبت أن الصف يخصّ مستند العميل، لأن `referenceId` معرّف محلي عند العميل، ولا يتحقق من وجود المستند المصدر، ولا يرى قيود النظام المخزَّنة بـ`is_auto_posted=0`. التفاصيل في F3.

### (3) هل يكسر مسارات مشروعة؟
- **قيود الخادم الآلية** (المبيعات والمشتريات والسندات والرواتب والإهلاك والإقفال) لا تتأثر، لأنها تستدعي `createJournalEntry` مباشرة بـ`referenceType` خارج `daily/adjustment/salary`. فحصتُ استدعاءات `createJournalEntry` في `lib/` خارج `presentation` التي لا تمرّر `isAutoPosted: true`: كلها تحمل مرجعاً نظامياً (`receipt_voucher`، `purchase_return`، `return_cancel`…)، والاستثناء الوحيد هو المسار العام نفسه.
- **وضع العميل/المرآة: نعم، يكسر.** انظر F1 وF2.
- **التثبيت المُفعَّل:** المخرج المبكر موجود فعلاً للحارس: `if (!TrialState.limitsActive) return;` في [trial_limits.dart:119](<lib/core/trial/trial_limits.dart#L119>)، و`limitsActive => enforcementEnabled && isTrial` و`isTrial => hasLimits && !isActivatedCached` في [trial_state.dart:23-26](<lib/core/trial/trial_state.dart#L23-L26>). وكذلك `insertProduct` في [product_crud_dao.dart:491-497](<lib/data/database/daos/product_crud_dao.dart#L491-L497>). **لكن** تجريد المرجع وطريقة الإقرار في [api_data_accounting.dart:247-272](<lib/services/api/data/api_data_accounting.dart#L247-L272>) يعملان بلا أي شرط على `TrialState`، فالتثبيت المُفعَّل **متأثر**.

### (4) التزامن عند العدّ 49
- **داخل عملية واحدة:** آمن. SQLite تعمل على اتصال واحد في isolate خلفي (`NativeDatabase.createInBackground`، [connection_io.dart:66](<lib/data/database/connection_io.dart#L66>)). وPostgreSQL تعمل عبر `PgDatabase` باتصال واحد مع `isSequential: true` (`drift_postgres-1.3.1/lib/src/pg_database.dart:20,31`)، فـ drift يسلسل المعاملات، ويقع العدّ والإدراج في المعاملة نفسها.
- **بين عمليات متعددة على PostgreSQL** (عدة أجهزة مكتب على القاعدة نفسها، [connection_io.dart:137-155](<lib/data/database/connection_io.dart#L137-L155>)): **غير آمن.** القاعدة على READ COMMITTED بلا قفل، فيمكن أن يقرأ طلبان القيمة 49 ويُدرجا معاً (51). المشكلة موروثة لا جديدة. انظر F6.

### (5) تحويل 402 في المستودع
لا يعتمد أي منطق إعادة محاولة على 500 الخاص بالحصة. في `ApiError._kind` تتحول 402 إلى `unknown` ([api_error.dart:132-142](<packages/picpos_api_client/lib/src/api_error.dart#L132-L142>))، و`retryable` خاطئ ([api_error.dart:55-56](<packages/picpos_api_client/lib/src/api_error.dart#L55-L56>))، فيُرفض المُدخل نهائياً ([wh_outbox.dart:191-192](<mobile_warehouse/lib/sync/wh_outbox.dart#L191-L192>)). السلوك القديم (500 ثم إعادة محاولات محدودة ثم `dead_letter` في [wh_outbox.dart:183-189](<mobile_warehouse/lib/sync/wh_outbox.dart#L183-L189>)) كان أسوأ. لكن رمز الخطأ الذي يصل الهاتف خاطئ. انظر F5.

---

## الملاحظات

### F1 — S1 — المسار العام يمحو تصنيف كل قيد يدفعه جهاز العميل، في التثبيت المُفعَّل أيضاً
- **الدليل:** في وضع العميل يُدفع **كل** قيد يُنشأ محلياً، بما فيها الآلية، بحقوله `referenceType/referenceId/isAutoPosted` ([accounting_dao_writes.dart:668-685](<lib/data/database/daos/accounting_dao_writes.dart#L668-L685>)، و[accounting_dao_writes.dart:1836-1846](<lib/data/database/daos/accounting_dao_writes.dart#L1836-L1846>)، و[cwi_sync_foundation.dart:19-58](<lib/services/interceptor/cwi_sync_foundation.dart#L19-L58>)). مثال ملموس هو قيد تسوية المخزون `stock_adjustment` وكونه `isAutoPosted: true`، وقد وُثّق صراحةً أن له «ذراعي العميل والخادم» ([inventory_dao.dart:443-470](<lib/data/database/daos/inventory_dao.dart#L443-L470>)). الخادم يخزّنه الآن `is_auto_posted=0` و`reference_type=NULL` ([api_data_accounting.dart:265-272](<lib/services/api/data/api_data_accounting.dart#L265-L272>))، والاختبار يثبّت هذا المحو كسلوك مقصود ([trial_gaps_test.dart:194-213](<test/qa_e2e/trial_gaps_test.dart#L194-L213>)).
- **الأثر:**
  - (أ) في التثبيت **المُفعَّل** تصير قيود النظام على الخادم «يدوية» بلا مصدر. يتعطل بذلك تصنيف قائمة التدفقات النقدية الذي يعتمد على `reference_type` ([accounting_reports_adjustments.dart:27-33](<lib/data/database/daos/accounting_reports_adjustments.dart#L27-L33>))، وكذلك فلترة «آلي/يدوي» ونوع السند (`daily/adjustment/salary` تُمحى على الخادم رغم قول التقرير «labels remain intact»)، والبحث بالمرجع للعكس والإلغاء. وتصل هذه الصفوف إلى أجهزة المرآة الأخرى «يدوية» عبر [journal_sync_strategy.dart:176-178](<lib/services/sync/strategies/journal_sync_strategy.dart#L176-L178>).
  - (ب) في **التجربة** يستهلك كل قيد آلي من جهاز عميل حصة اليدوي على الخادم. بعد 50 قيداً يرد الخادم 402، فيبتلع `pushToServer` الرفض بـ`debugPrint` ([accounting_dao_writes.dart:686-690](<lib/data/database/daos/accounting_dao_writes.dart#L686-L690>)). النتيجة أن القيد المحلي ملتزَم بينما الخادم لا يملكه، فيفترق الأستاذ بصمت إن لم يُنشئ ذراع الخادم القيد نفسه.
- **الإصلاح:** لا تمحُ المرجع. احفظ `referenceType/referenceId` كما ترد، وافصل «هل يُحسب للتجربة؟» عن «ما تصنيفه؟». أصغر إصلاح آمن: احسب حارس التجربة صراحةً في المسار العام عبر `enforceTrialLimit` داخل المعاملة، أو خزّن علماً من الخادم (`created_via='api_journals'`) يُعَدّ في `trialUsage`، مع إبقاء حقول التصنيف. وكحدّ أدنى فوري: نفّذ التجريد فقط عندما `TrialState.limitsActive` ليكون التثبيت المُفعَّل مطابقاً لما قبل التغيير بايتاً بايتاً. أضف اختباراً بوضع مُفعَّل يثبت حفظ `referenceType/isAutoPosted` لقيد مدفوع.

### F2 — S1 — إزالة التكرار وبوابة الفترة لم تعد تعملان على القيود المدفوعة
- **الدليل:** إزالة التكرار المعتمدة على المرجع في الـ DAO (مع أسماء بديلة مثل `sale↔sales_invoice`، بلا مقارنة سطور) مشروطة بـ`isAutoPosted && referenceType != null` ([accounting_dao_writes.dart:130-164](<lib/data/database/daos/accounting_dao_writes.dart#L130-L164>))، وإعفاء `fiscal_close/fiscal_open/opening_balance` من `validateFinancialPeriod` مشروط بـ`referenceType` ([accounting_dao_writes.dart:171-178](<lib/data/database/daos/accounting_dao_writes.dart#L171-L178>)). المسار العام لم يعد يمرّر أياً منهما.
- **الأثر:** في التثبيت **المُفعَّل**، القيد المدفوع الذي له نظير آلي على الخادم بالمرجع نفسه، لكن سطوره ليست متطابقة تماماً (سطر `rounding_difference` إضافي، مركز تكلفة محلول بطريقة مختلفة، أو تقسيم سطور مختلف)، كان يُدمَج ويُزال تكراره، أما الآن فيُدرَج **قيداً ثانياً**، أي ترحيل مزدوج. وقيود الافتتاح والإقفال التي يدفعها جهاز العميل لتاريخ فترة مغلقة كانت تمرّ، وصارت تُرفض الآن على الخادم وتُبتلع (F1-ب).
- **الإصلاح:** يحلّه إصلاح F1 نفسه، أي تمرير `referenceType/referenceId/isAutoPosted` كما كانت إلى `createJournalEntry` مع جعل العدّ قراراً منفصلاً. وإن بقي التجريد في التجربة، فطبّق إزالة التكرار بالمرجع، لا بتطابق السطور، قبل الإدراج.

### F3 — S2 — «الإقرار الموثَّق» هشّ ويمكن أن يقرّ بقيد لا يخصّ العميل
- **الدليل:** في [server_journal_source.dart:22-35](<lib/services/api/server_journal_source.dart#L22-L35>) المطابقة على `referenceId` الخام للعميل، بينما معرّفات المستندات تختلف بين الطرفين، كما يوثّق [journal_sync_strategy.dart:57-65](<lib/services/sync/strategies/journal_sync_strategy.dart#L57-L65>). و`accountId` في السطور خام كذلك ([api_data_accounting.dart:239](<lib/services/api/data/api_data_accounting.dart#L239>))، بخلاف حلّ المعرّف بـ globalId/الرمز في [api_voucher_handler.dart:20-21](<lib/services/api/api_voucher_handler.dart#L20-L21>). المقارنة بمساواة `double` تامة ([server_journal_source.dart:49-56](<lib/services/api/server_journal_source.dart#L49-L56>)). ولا توجد أسماء بديلة `sale↔sales_invoice`. والشرط `isAutoPosted.equals(true)` يستبعد قيود نظام حقيقية مخزَّنة بـ`false`، مثل سندي القبض والصرف ([treasury_voucher_dao.dart:692-701](<lib/data/database/daos/treasury_voucher_dao.dart#L692-L701>)) و`purchase_return`. وفي الرد يُعاد `globalId` الخادم لا globalId العميل ([api_data_accounting.dart:254](<lib/services/api/data/api_data_accounting.dart#L254>))، بينما `submitJournalEntry` من نوع `Future<void>` فيتجاهل الرد ([server_proxy_cash.dart:385-407](<lib/services/server_proxy/server_proxy_cash.dart#L385-L407>)).
- **الأثر:** قد يُقرّ الإقرار بقيد آلي **لمستند آخر** على الخادم صادف أن له المعرّف الرقمي والحسابات والمبالغ نفسها (بيع نقدي متكرر بالمبلغ نفسه)، فيُرد `duplicate` ولا يُرحَّل قيد العميل أبداً، وهذا فقدان صامت. وفي المقابل، الإعادات المشروعة لقيود النظام ذات `is_auto_posted=0` لا تُقرّ أبداً، فتتحول إلى قيود يدوية تُحسب أو تتكرر.
- **الإصلاح:** اجعل هوية الإعادة هي `globalId` وحده (المسار في [api_data_accounting.dart:216-233](<lib/services/api/data/api_data_accounting.dart#L216-L233>) يكفي)، واحذف الإقرار بالمصدر والسطور. وإن احتيج إليه فحلّ المصدر بـ`globalId` المستند لا بمعرّفه الرقمي، وقارن بوحدات صغرى عبر `FinancialUtils.toMinorUnits`.

### F4 — S2 — إعادة عدّ تاريخية مفاجئة عند الترقية
- **الدليل:** في [trial_usage_dao.dart:14-18](<lib/data/database/daos/trial_usage_dao.dart#L14-L18>) صار العدّ يشمل كل الصفوف القديمة ذات `daily/adjustment/salary`، ويشمل على الخادم صفوفاً دفعها العملاء قبل الإصلاح بهذه التسميات.
- **الأثر:** تثبيت تجريبي قائم قد يجد نفسه فوق 50 فوراً بعد الترقية، فتُحجب كل القيود اليدوية دون تحذير. هذا مقصود وفق السياسة في [trial_limits.md:7](<.agents/qa/trial_limits.md#L7>)، لكنه غير موثَّق كأثر ترقية.
- **الإصلاح:** وثّقه في ملاحظات الإصدار وفي [trial_limits.md](<.agents/qa/trial_limits.md>)، أو قرار مالك: عدّ هذه التسميات فقط للصفوف المُنشأة بعد تاريخ الترقية.

### F5 — S3 — جسم 402 في المستودع يُفسد الحقل `error`
- **الدليل:** `errorResponse` تبني `{'error': e.code, ...e.details}` ([wh_http.dart:75](<lib/services/api/m1_wh/wh_http.dart#L75>))، و`details = error.toJson()` يحوي `'error': message` ([wh_error_classifier.dart:40-42](<lib/services/api/m1_wh/wh_error_classifier.dart#L40-L42>)، [trial_limits.dart:79-85](<lib/core/trial/trial_limits.dart#L79-L85>)). النتيجة أن `error` تصبح النص العربي. العميل يقرأ `code` من `decoded['error']` ([api_error.dart:94-103](<packages/picpos_api_client/lib/src/api_error.dart#L94-L103>))، فيكون الرمز في الهاتف هو الرسالة لا `trial_limit_reached`. الاختبار يفحص `body['code']` فقط ([trial_gaps_test.dart:76-84](<test/qa_e2e/trial_gaps_test.dart#L76-L84>))، فلا يكشف المشكلة. المشكلة نفسها في `ApiErrors.trialLimit` ([api_errors.dart:75](<lib/services/api/api_errors.dart#L75>)) خارج هذا الفرق.
- **الإصلاح:** `WhError(TrialLimitException.code, 402, {...error.toJson()}..remove('error'))`، أو ضع `...e.details` قبل `'error'` في `errorResponse`. أضف إلى الاختبار `expect(body['error'], 'trial_limit_reached')`. واختياري: أضف `402 => ApiErrorKind.rejected` إلى `_kind`. و`mobile_warehouse` لا يترجم `trial_limit_reached` أصلاً.

### F6 — S2 (موروث) — العدّ ثم الإدراج غير آمن بين عمليات PostgreSQL متعددة
- **الدليل:** [trial_limits.dart:127-128](<lib/core/trial/trial_limits.dart#L127-L128>) يعدّ ثم يقارن، بلا قفل، تحت READ COMMITTED. وبحث `pg_advisory|SERIALIZABLE|LOCK TABLE` في `lib/` لا يجد أي قفل.
- **الإصلاح:** على PostgreSQL، نفّذ `SELECT pg_advisory_xact_lock(hashtext('trial_' || kind))` داخل `enforceTrialLimit` قبل العدّ. وعلى SQLite لا حاجة لذلك.

### F7 — S2 (سياسة) — قيد يدوي مكافئ دون عدّ عبر سند التحويل المحاسبي
- **الدليل:** `mode == 'transfer'` في [api_voucher_handler.dart:187-208](<lib/services/api/api_voucher_handler.dart#L187-L208>) يُنشئ قيداً بين حساب خزينة يختاره العميل وحساب مستفيد، ويُصنَّف «سند» فلا يُحسب. لم أتحقق مما إذا كان `createAccountTransferVoucher` يقيّد نوع حساب الخزينة.
- **الإصلاح:** قرار مالك: إمّا عدّ `transfer_receipt/transfer_payment` ضمن اليدوي، أو تقييد `treasuryAccount` بحسابات النقد والبنك فقط. ووثّق القرار في [trial_limits.md](<.agents/qa/trial_limits.md>).

### F8 — S3 — تكرار معرفة وضجيج في الفرق
- **الدليل:** قائمة `['daily','adjustment','salary']` في [manual_journal_source.dart:3](<lib/core/trial/manual_journal_source.dart#L3>) مكررة حرفياً في قوائم الاختيار الثلاث ([journal_voucher_picpos_screen.dart:104-106](<lib/presentation/accounting_picpos/journal_voucher_picpos_screen.dart#L104-L106>)، [journal_entries_picpos_create_dialog.dart:108-110](<lib/presentation/accounting_picpos/journal_entries_picpos_create_dialog.dart#L108-L110>)، [journal_entry_create_dialog.dart:93-95](<lib/presentation/screens/journal_entry_create_dialog.dart#L93-L95>)). نوع يدوي رابع يُضاف في الواجهة سيفلت من العدّ بصمت. وأغلب فرق [trial_limits.dart](<lib/core/trial/trial_limits.dart>) إعادة تنسيق `dart format` لا علاقة لها بالسلوك.
- **الإصلاح:** ابنِ القوائم الثلاث من `manualJournalReferenceTypes` أو أضف اختباراً يطابقها، وافصل إعادة التنسيق في commit مستقل.

---

## ما هو سليم
- DEFECT-080: البديل التلقائي يمرّ الآن على `insertProduct` ([api_handler_base.dart:619](<lib/services/api/api_handler_base.dart#L619>)). في التثبيت المُفعَّل الفرق الوحيد هو `searchName` وإبطال الذاكرة المؤقتة وفحص الأسعار السالبة غير المضبوطة هنا، وكلها غير ضارة.
- DEFECT-083: الحارس في المعاملة والعدّ يستعملان الدالة والقائمة نفسيهما ([accounting_dao_writes.dart:110](<lib/data/database/daos/accounting_dao_writes.dart#L110>)، [trial_usage_dao.dart:14-18](<lib/data/database/daos/trial_usage_dao.dart#L14-L18>)).
- DEFECT-082: 402 نهائية في الهاتف (ما عدا الرمز، F5).

## الخطوة التالية الأصغر
1. طبّق F1 وF2: احفظ حقول التصنيف، واحسم العدّ بعلم من الخادم أو بحارس صريح، وأضف اختبار تثبيت مُفعَّل يدفع قيداً آلياً.
2. احذف إقرار المصدر والسطور أو قيّده بـ globalId (F3).
3. صحّح جسم 402 (F5).
4. ثم أعد تشغيل `& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/trial_gaps_test.dart -r expanded`.
