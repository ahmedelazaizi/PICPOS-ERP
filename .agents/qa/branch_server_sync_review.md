# مراجعة مزامنة خوادم الفروع مع المركز — قبل التوليد الواحد لمخطط 202

المنفِّذ: Avalon. النوع: تصميم وتحليل قراءة فقط (لا تعديل كود، ولا تشغيل بناء أو توليد أو اختبار أو قاعدة بيانات).

> الحالة: مكتملة. التاريخ: بعد ردود 05-12-2026. الأساس: [schema_202_design_v8.md](<.agents/qa/schema_202_design_v8.md>) و[schema_202_v8_addendum_branches.md](<.agents/qa/schema_202_v8_addendum_branches.md>) و`D:\qa\replies_05_12\branches_answers.txt`.

## 0. الخلاصة والحكم

1. **هل يكفي الكود اليوم لـف-3؟ لا.** المبني طبقة واحدة: أجهزة بقاعدة محلية وطابور، ومضيف واحد هو الحَكَم. والمضيف لا يدفع إلى أي مضيف أعلى ([offline_sync_worker.dart:253-257](<lib/services/offline_sync_worker.dart#L253-L257>)). فلا «خادم فرع يزامن مع مركز» في الكود (§3-أ).
2. **المسارات الصاعدة القائمة الثلاثة لا تصلح لتعدد الفروع.** احتياط PostgreSQL يرفع بـ`ON CONFLICT (id)` على المعرّف المحلي فيكتب فوق صفوف فروع أخرى ([offline_fallback_sync_service.dart:394-396](<lib/services/offline_fallback_sync_service.dart#L394-L396>)). ومسار Supabase يحدّث بالمعرّف المحلي. وخادم `server/` السحابي يستقبل بيانات رئيسية ولقطات فقط (§3-ب).
3. **الأساس سليم لما يلزم بناؤه.** كل مستند أصلي يحمل `global_id` يُملأ وقت الإنشاء. ومنع التكرار عند الإعادة قائم بلا انتهاء. والقيد الآلي بهوية حتمية من مستنده. والجداول بلا هوية عامة كلها مشتقة أو محلية للموقع أو أبناء تعبر مع رأسها (§4).
4. **`journal_entry_lines`:** يُزامَن مع رأسه فقط، ويُعرَّف بهوية الرأس ويُستبدل جملةً. والعمود الجديد `branch_id` يسافر تلقائياً، والعميل 201 يتحمله، فيُغلق «لم أتحقق» الملحق ([الملحق:199](<.agents/qa/schema_202_v8_addendum_branches.md#L199>)). أثره الوحيد فجوة ترشيح تُعالج بالكود. وفي إعادة الأسطر خطر تصادم معرّفات على خادم الفرع، يُعالج بالكود أيضاً (§5).
5. **DEFECT-222: الاختبار قديم وليس عيباً في الترقيم.** الطلب بلا أسطر ومجموعه 10، فيرفضه حارس المجاميع (أُضيف بعد الاختبار) بـ422 `totals_mismatch` قبل الوصول إلى الترقيم. والترقيم نفسه لا يخزّن تكراراً (§6).
6. **الحكم على المخطط: لا عمود ولا جدول Drift جديد. يبقى 15 جدولاً و275 عموداً، و`columnsAddedAt[202]` = 24، وترحيل 201←202 بلا تغيير** (§8-أ).
   - الشرط: نموذج «المستند المُعاد معالجته» (س-ز-1)، والصمت = إقراره. ونسخ الصفوف مرفوض لأنه يستدعي ≈25–29 عموداً ولا يمنع الكتابة العابرة (§8-ج).
   - على الخام فقط: `host_sync_conflicts` +`branch_id`، وفهرس فريد على `branches(code)` (§8-هـ).
7. **فجوات السلوك:** 12 بنداً، ≈21.5–37 جلسة (§9). أخطرها في الحال الراهن:
   - بيع دون اتصال يرفضه المضيف لنقص المخزون **يُميَّت ولا يصل إلى المضيف**، وهذا يخالف ف-5 وف-6 (§7-أ).
   - مستند أقدم من 7 أيام غير معلَّم «مصطفّاً» **يُعاد تأريخه إلى يوم وصوله** (§7-و).
8. **ما يحجب التوليد:** لا شيء من أسئلة الشركة. ومن القرارات: الحاجب السابق (قبول v8 + س-م-1)، ويُضاف س-ز-1 بصمت يساوي التوصية (§10-ج).

## 1. المصادر وحدود التحقق

**الوسوم:** [قرأت] = فتحت الأسطر بنفسي في هذه المهمة. [ثانوي] = نتيجة فحص بحثي للقراءة فقط في هذه المهمة، لم أُعِد فتح سطره بنفسي. [منقول] = من وثيقة سابقة في `.agents/qa/`. [استنتجت] = استنتاج من أدلة مذكورة. [لم أتحقق] = لم أتحقق منه.

- **قرأت كاملاً:** `D:\qa\replies_05_12\branches_answers.txt` (ف-1..ف-17)، [sync_tables.dart](<lib/data/database/tables/sync_tables.dart>)، [document_sequence_allocator.dart](<lib/data/database/document_sequence_allocator.dart>)، [server_invoice_number.dart](<lib/services/api/server_invoice_number.dart>)، [client_instant.dart](<lib/services/clock/client_instant.dart>).
- **قرأت جزئياً:** [api_get_sync_pull.dart:170-379](<lib/services/api/routes/api_get_sync_pull.dart#L170-L379>)، [delta_pull_service.dart:30-45,895-1240](<lib/services/delta_pull_service.dart#L895-L1240>)، [delta_pull_journal_soft_delete.dart:117-149](<lib/services/delta_pull_journal_soft_delete.dart#L117-L149>)، [offline_fallback_sync_service.dart:61-120,282-441](<lib/services/offline_fallback_sync_service.dart#L282-L441>)، [db_connection_strategy.dart:55-154](<lib/data/database/db_connection_strategy.dart#L55-L154>)، [conflict_resolution_service.dart:45-76](<lib/services/conflict_resolution_service.dart#L45-L76>)، [offline_sync_worker.dart:40-174,245-309](<lib/services/offline_sync_worker.dart#L40-L309>)، [offline_sync_worker_drain.dart:245-359](<lib/services/offline_sync_worker/offline_sync_worker_drain.dart#L245-L359>)، [api_sales_post_support.dart:105-264](<lib/services/api/api_sales_post_support.dart#L105-L264>)، [api_sync_pull_tables.dart:1-130](<lib/services/api/routes/api_sync_pull_tables.dart#L1-L130>)، [id_namespace_service.dart:1-150](<lib/services/id_namespace_service.dart#L1-L150>)، [inventory_tables.dart:21-135](<lib/data/database/tables/inventory_tables.dart#L21-L135>)، [setting_sync_strategy.dart:1-90](<lib/services/sync/strategies/setting_sync_strategy.dart#L1-L90>)، [fixes_2026_10_30_pg_test.dart:398-469](<test/integration_pg/fixes_2026_10_30_pg_test.dart#L398-L469>)، و[الملحق](<.agents/qa/schema_202_v8_addendum_branches.md>) الأسطر 1-70 و180-209 و290-304 و400-424، و[v8](<.agents/qa/schema_202_design_v8.md>) الأسطر 228-277، و[v7](<.agents/qa/schema_202_design_v7.md>) الأسطر 330-369، و[v6](<.agents/qa/schema_202_design_v6.md>) الأسطر 344-358 و418-457، و[defects_register.md:1357-1360](<.agents/qa/defects_register.md#L1357-L1360>).
- **سكربت مرفق (قراءة فقط):** `D:\qa\coord\scripts\sync_cols_matrix.ps1` يمسح أصناف جداول Drift في `lib/data/database/tables` ويطبع وجود `globalId`/`originClientId`/`rowVersion`/`deletedAt`/`isDeleted`/`lastModifiedAt`/`updatedAt`/`idempotencyKey` لكل جدول. نتائجه مستعملة في §4.
- **أوامر أخرى:** `git log` لتاريخ ملفين (§6)، وبحث نصي. **لم يُشغَّل أي أمر بناء أو توليد أو اختبار أو قاعدة بيانات أو هاتف**، ولم أكتب في أي شجرة غير هذا الملف والسكربت المؤقت. لا commit ولا push.

## 2. ما أقرّته الشركة (ف-1..ف-17) وما يعنيه للمزامنة

| البند | نص الشركة باختصار | المعنى للمزامنة |
|---|---|---|
| ف-1 | محلي أو خادم في مقر العميل أو سحابي؛ إضافة فروع بلا تعديل برمجي ولا إعادة تصميم قاعدة البيانات (`branches_answers.txt:12`) | المخطط يجب ألا يفترض عدد فروع ولا موقع المركز |
| ف-2 | مزامنة البيانات المتغيرة فقط، ومراقبة وتنبيهات (`:14`) | سحب تفاضلي (القائم) + مراقبة لكل فرع |
| **ف-3** | **لكل فرع خادم وقاعدة محلية مستقلان تشغيلياً**؛ مزامنة تلقائية عند العودة **دون فقد أو تكرار**؛ جهاز الكاشير خادماً للفروع الصغيرة (`:16`) | **طبقتان:** أجهزة ← خادم الفرع ← المركز. وهذا جوهر هذه الوثيقة |
| مقدمة الانقطاع | «دون فقد ودون تكرار ودون كتابة فوق حركات فروع أخرى» (`:18`) | هوية عامة لكل مستند، وملكية فرعية تمنع الكتابة العابرة |
| ف-4 | لا حد أقصى للانقطاع ولا تقييد (`:22`) | لا انتهاء صلاحية لسجل التغييرات ولا لمفاتيح منع التكرار |
| ف-5 | السقف بآخر رصيد مع الحركات المحلية؛ السالب بإعداد؛ مراجعة التجاوزات **دون إلغاء الفواتير** (`:24`) | المركز لا يرفض مستند فرع بسبب المخزون؛ يقبله ويسجل للمراجعة |
| ف-6 | **لكل فرع مستودعاته ولا يبيع من غيرها**؛ النقل بسند وتتاح الكمية بعد تأكيد الاستلام؛ منع الحركات المكررة؛ إشعار بالتعارض الفعلي **دون حذف المستندات أو إيقاف مزامنة الحركات السليمة** (`:26`) | ملكية المستودع تزيل تعارض المخزون بين الفروع بنيوياً؛ والتعارض لا يوقف الطابور |
| ف-7 | لا إقفال نهائي قبل اكتمال مزامنة الفروع المشمولة؛ المركز يستدعي كل 24 ساعة كحد أقصى (`:28`) | قياس اكتمال لكل خادم فرع |
| ف-8 | دليل لكل شركة، وتحديد الشركة والفرع في الحركات (`:33`) | الفرع على الحركة والقيد (ومنه `journal_entry_lines.branch_id`) |
| ف-9، ف-10 | صناديق لكل فرع؛ سند تحويل واحد يخصم عند الإرسال ويضيف عند الاستلام؛ الوسيط اختياري (`:35,37`) | التحويل بين خادمين يعبر المركز بحالة «قيد الطريق» |
| ف-12 | إقفال مرن لفرع أو مجموعة مع فحص اكتمال المزامنة (`:41`) | `period_locks` الخام بفرع (الملحق §1) |
| ف-14، ف-15، ف-17 | الإعدادات من المركز بصلاحيات؛ تسري عند المزامنة؛ الفرع المنقطع يعمل بآخر إعدادات؛ تدقيق بالقيم السابقة والجديدة (`:49,51,55`) | المركز هو الحَكَم في الإعدادات |
| ف-16 | أنظمة مختلفة للفروع مستقبلاً دون إعادة هيكلة (`:53`) | لا أثر على المزامنة الآن |
| رأس الوثيقة | «والخادم هو الحَكَم عند كل عملية مهما كان الجهاز أو الفرع» (`:7`) | سياسة «المركز يكسب» للبيانات المرجعية |

## 3. البنية الحالية للمزامنة في الكود

### 3-أ الطوبولوجيا: طبقة واحدة (أجهزة ← مضيف واحد)

| البند | القائم | الدليل |
|---|---|---|
| الأوضاع | أربعة: `standalone`، و`server` (يستضيف البيانات)، و`client`، و`mirror` (حاسوب إدارة كواجهة مركز بعيدة فوق وضع العميل) | [network_service.dart:44-53](<lib/services/network_service.dart#L44-L53>) [قرأت] |
| من يدفع | **العميل وحده.** تفريغ الطابور مشروط بـ`isClient`، ووضع `server` «يجب ألا يحاول المزامنة مع خادم بعيد» | [offline_sync_worker.dart:253-257](<lib/services/offline_sync_worker.dart#L253-L257>) [قرأت] |
| طابور على غير عميل | يُفرز ولا يُرسل (`StrandedOutboxTriage`) | [offline_sync_worker.dart:294-301](<lib/services/offline_sync_worker.dart#L294-L301>) [قرأت] |
| مضيف عميل لمضيف آخر | **غير موجود.** لا مسار يجعل مضيفاً في وضع `server` عميلاً لمضيف أعلى | [استنتجت] من السطرين أعلاه؛ والبحث عن مسار مضيف إلى مضيف لم يجد شيئاً [ثانوي] |
| الكتابة على العميل | المحاولة المباشرة على المضيف أولاً بمفتاح UUIDv7، والطابور عند الفشل وحده | `cwi_core_support.dart:268-303` [ثانوي] |

**الخلاصة:** ما يطلبه ف-3 (خادم فرع مستقل يزامن مع مركز) **ليس مبنياً اليوم**. المبني طبقة واحدة: أجهزة كاشير بقاعدة SQLite محلية وطابور، ومضيف واحد هو الحَكَم. فإن كانت الفروع كلها عملاء لمضيف المركز عبر الإنترنت فكل جهاز يواصل البيع وحده عند الانقطاع، لكن أجهزة الفرع الواحد لا ترى بعضها (لا خادم محلي بينها).

### 3-ب ثلاثة مسارات «صاعدة» قائمة، ولا يصلح أي منها لخادم فرع

| المسار | ما يفعله | لماذا لا يكفي ف-3 | الدليل |
|---|---|---|---|
| **(1) طابور العميل** `sync_outbox` ← نقاط المضيف | يعيد تشغيل كل عملية على نقطتها (`/api/sales`…) بمفتاح التكرار نفسه؛ المضيف يمنع التكرار بـ`globalId` للمبيعات وبـ`processed_messages` لغيرها | **سليم للتكرار**، لكنه للعميل وحده (3-أ)، ولا يلتقط كتابات المضيف نفسه | [sync_tables.dart:5-41,97-111](<lib/data/database/tables/sync_tables.dart#L5-L111>) [قرأت]؛ `api_sales_handler.dart:136-160` [ثانوي] |
| **(2) احتياط PostgreSQL** | مضيف موصول بـPG بعيد يسقط إلى SQLite محلي إن تعذّر الوصول، ثم يرفع ما أُنشئ بعد بدء الانقطاع | **يكتب فوق صفوف غيره:** الرفع بـ`ON CONFLICT (id) DO UPDATE` على **المعرّف الرقمي المحلي**، فصف أنشأه فرع آخر في المركز بالرقم نفسه يُستبدل. والأخطاء تُبلع لكل صف. و`inventory_balances` ضمن القائمة فيُكتب الرصيد المطلق فوق رصيد المركز | [db_connection_strategy.dart:146-153](<lib/data/database/db_connection_strategy.dart#L146-L153>)؛ [offline_fallback_sync_service.dart:76,311-342,394-396,437-439](<lib/services/offline_fallback_sync_service.dart#L394-L396>) [قرأت] |
| **(3) `SyncWorker` إلى Supabase** | ينسخ `sync_outbox` إلى جداول Supabase | التحديث والحذف بـ`.eq('id', recordId)` المحلي، و`upsert` بلا `onConflict`، ولا مفتاح شركة | `sync_worker.dart:172-183` [ثانوي] |

**وخادم `server/` السحابي** (Dart على PostgreSQL، متعدد الشركات بـ`company_id`) يستقبل من سطح المكتب **بيانات رئيسية ولقطات لوحة الإدارة فقط**، ولا نقطة فيه لمبيعات سطح المكتب أو مشترياته أو قيوده، ولا ترحيل لبيانات فرع إلى فرع (`desktop_service.dart:147-186`، `admin_routes.dart:153-162` [ثانوي]). ومستندات الهاتف فيه تُمنع من التكرار بجدول `sync_idempotency` على `(company_id, global_id)` (`sync_service.dart:570-573` [ثانوي])، وهو نمط صحيح يمكن محاكاته لا مسار قائم لخوادم الفروع.

### 3-ج السحب (المضيف ← الأجهزة)

| البند | القائم | الدليل |
|---|---|---|
| المؤشر | علامة مائية **لكل جدول** بالثواني، والشرط `last_modified_at >= since` شاملاً، ومؤشر صفحات `(last_modified_at, id)` | [api_get_sync_pull.dart:177-221](<lib/services/api/routes/api_get_sync_pull.dart#L177-L221>) [قرأت]؛ `delta_pull_service.dart:1345-1356` [ثانوي] |
| ساعة العلامة | تُقرأ قبل الاستعلام، وعلى PG تُخفَّض إلى أقدم معاملة مفتوحة | [api_get_sync_pull.dart:223-228](<lib/services/api/routes/api_get_sync_pull.dart#L223-L228>) [قرأت] |
| نطاق الفرع | جداول الرؤوس مرشّحة بـ`branch_id IN (...) OR IS NULL`؛ والأسطر والبنود وحركات الخزنة **غير مرشّحة** | [api_get_sync_pull.dart:181-188](<lib/services/api/routes/api_get_sync_pull.dart#L181-L188>)؛ [api_sync_pull_tables.dart:124-129](<lib/services/api/routes/api_sync_pull_tables.dart#L124-L129>) [قرأت] |
| الحذف | الحذف الناعم (`deleted_at`) وحده ينتقل؛ الحذف الفعلي لا ينتقل | [delta_pull_service.dart:1087-1095](<lib/services/delta_pull_service.dart#L1087-L1095>) [قرأت] |
| مطابقة الصف | بـ`global_id` أولاً، ثم مفتاح طبيعي لبعض الجداول، ثم إعادة ترقيم الصف المحلي المتصادم إلى نطاق ≥ مليار | [delta_pull_service.dart:922-1059,1181-1207](<lib/services/delta_pull_service.dart#L922-L1207>) [قرأت] |
| فصل نطاق المعرّفات | العميل يبدأ معرّفاته من مليار، والمضيف تحتها | [id_namespace_service.dart:16-17,39](<lib/services/id_namespace_service.dart#L16-L39>) [قرأت] |
| بلا سجل تغييرات | السحب من الجداول الحية مباشرة، فلا شيء ينتهي بطول الانقطاع | [api_get_sync_pull.dart:220](<lib/services/api/routes/api_get_sync_pull.dart#L220>) [قرأت] |

### 3-د التعارض

| البند | القائم | الدليل |
|---|---|---|
| السياسة الفعلية على مسار السحب | «الخادم يكسب» لكل جدول عدا `parties` و`shifts` (الأحدث يكسب: `row_version` ثم `last_modified_at` بسماح 120 ثانية ثم `origin_client_id`) | [conflict_resolution_service.dart:52,67-74](<lib/services/conflict_resolution_service.dart#L52-L74>) [قرأت] |
| الجداول المالية | إن كان للصف تعديل محلي معلّق في الطابور لا يُطبَّق صف الخادم، ويُسجَّل `pending_review` | [delta_pull_service.dart:37-45,1061-1073](<lib/services/delta_pull_service.dart#L1061-L1073>) [قرأت] |
| تعارض عند الدفع | 409 أو «duplicate» يُعدّ مطبَّقاً، وللجداول المالية يُسجَّل `pending_review`؛ والتعارض التجاري (رقم لسجل آخر، فاتورة مقفلة…) يُميَّت ظاهراً | [offline_sync_worker_drain.dart:255-283](<lib/services/offline_sync_worker/offline_sync_worker_drain.dart#L255-L283>)؛ [offline_sync_worker.dart:51-68](<lib/services/offline_sync_worker.dart#L51-L68>) [قرأت] |
| رفض دائم | `INSUFFICIENT_STOCK` و`ZERO_COST_BLOCKED` وكل 4xx نهائي ⇒ **يُميَّت فوراً** | [offline_sync_worker.dart:72-77](<lib/services/offline_sync_worker.dart#L72-L77>)؛ [offline_sync_worker_drain.dart:337-359](<lib/services/offline_sync_worker/offline_sync_worker_drain.dart#L337-L359>) [قرأت] |
| أين يُسجَّل التعارض | `sync_conflict_log` **محلي على الجهاز** ولا يصل إلى المضيف | [sync_tables.dart:46-73](<lib/data/database/tables/sync_tables.dart#L46-L73>) [قرأت]؛ `schema_202_design_v4.md:512` [منقول] |
| `host_sync_conflicts` | **غير موجود في الكود** (البحث في الشجرة خارج `.agents` = صفر). هو تصميم خام من 13 عموداً على المضيف | [schema_202_design_v4.md:513](<.agents/qa/schema_202_design_v4.md#L513>) [منقول]؛ البحث [قرأت] |
| `SyncEventBus` | أحداث للواجهة فقط (`PullStarted`، `TablePulled`، `PullCompleted`، `ConflictDetected`) | `sync_event_bus.dart:4-67` [ثانوي] |

## 4. جدول الجداول المالية/المخزنية/المستندات

**مفتاح الأعمدة:** «الخمسة» = `global_id` و`origin_client_id` و`row_version` و`deleted_at` و`last_modified_at` (وجودها من السكربت المرفق). و`global_id` في كل الجداول `text().nullable().unique()` **بلا قيمة افتراضية**، فكل مسار إدراج يجب أن يملأه ([inventory_tables.dart:33,107](<lib/data/database/tables/inventory_tables.dart#L107>) [قرأت]؛ وغياب `clientDefault` [ثانوي]). «السحب» = في قائمة `_syncPullTables` ([api_sync_pull_tables.dart:17-110](<lib/services/api/routes/api_sync_pull_tables.dart#L17-L110>) [قرأت]). «الدفع» = مسار الطابور إلى نقطة المضيف.

| الجدول | هوية عامة وقت الإنشاء | سحب | دفع | التعارض والاستقبال | ملاحظة لطبقتين |
|---|---|---|---|---|---|
| `sales_invoices` (والمرتجع صف فيه بـ`sale_type='return'`) | الخمسة + `idempotency_key`. UUIDv7 في `sales_mutations_dao.dart:716-718` وفي المنسّق `:1177` [ثانوي] | نعم، مرشّح بالفرع | `/api/sales`؛ منع التكرار بـ`globalId` | الخادم يكسب؛ و`pending_review` إن عُلّق محلياً. الرقم المكرر يُعاد ترقيمه (§6) | صالح |
| `sales_invoice_items` | الخمسة | نعم، **غير مرشّح** | ضمن حمولة الفاتورة | مفتاح طبيعي توأم ([delta_pull_service.dart:1032-1033](<lib/services/delta_pull_service.dart#L1032-L1033>) [قرأت]) | صالح |
| `purchase_invoices` / `_items` | الخمسة (+ `idempotency_key` للرأس) | نعم | نقطة الشراء + `processed_messages` (`api_purchase_handler.dart:345-348` [ثانوي]) | فريد `(invoice_number, supplier_id)` حيّاً (`invoice_number_unique_index.dart:46-48` [ثانوي]) | صالح |
| `purchase_returns` | الخمسة | نعم (`:63`) | [لم أتحقق من نقطته] | الخادم يكسب | صالح للهوية |
| `journal_entries` | الخمسة + `idempotency_key`. الآلي بهوية **حتمية** `je-<sourceType>-<sourceGid>-<verb>` (`journal_entry_gid.dart:10-12` [ثانوي])، واليدوي UUIDv7 (`accounting_dao_writes.dart:100,535` [ثانوي]) | نعم، مرشّح بفرع الرأس | يشتقها المضيف من المستند؛ والقيد اليدوي [لم أتحقق من نقطته] | الخادم يكسب؛ `pending_review` | **الحتمية تجعل القيد المشتق في الفرع والمركز بالهوية نفسها** [استنتجت] |
| `journal_entry_lines` | **لا شيء من الخمسة** ([accounting_tables.dart:102-111](<lib/data/database/tables/accounting_tables.dart#L102-L111>)؛ السكربت) | **محمول مع رأسه** | مع رأسه | حذف ثم `INSERT OR REPLACE` بمعرّفات الخادم (§5) | §5 |
| `payments` | الخمسة + `idempotency_key` | نعم، **بلا عمود فرع** | `idempotencyKey` | الخادم يكسب | الفرع مشتق من الصندوق [استنتجت] |
| `payment_allocations` | الخمسة | نعم | ضمن الدفعة | الخادم يكسب | صالح |
| `safe_transactions` (السندات) | الخمسة. UUIDv7 في `treasury_voucher_dao.dart:217,233` [ثانوي] | نعم، **غير مرشّح** (فرعه من `safes.branch_id`) | نقاط الخزنة | الخادم يكسب؛ `pending_review` | صالح |
| `stock_movements` | الخمسة + `idempotency_key`. UUIDv7 إن غاب (`inventory_dao.dart:68-70` [ثانوي]) | نعم، مرشّح بالفرع | يشتقها المضيف من المستند | الخادم يكسب | **`reference_id` رقم محلي** ([inventory_tables.dart:96-98](<lib/data/database/tables/inventory_tables.dart#L96-L98>) [قرأت])؛ فلا تُنسخ صفاً بين قاعدتين بل تُشتق في كل قاعدة [استنتجت] |
| `inventory_balances` | **لا شيء** ([inventory_tables.dart:121-134](<lib/data/database/tables/inventory_tables.dart#L121-L134>) [قرأت]) | **لا** | لا | فريد `(product_id, warehouse_id)`؛ والاستراتيجية الميتة تكتب الرصيد المطلق (`inventory_balance_sync_strategy.dart:88-98` [ثانوي]) | **مشتق** يُعاد حسابه في كل قاعدة؛ لا يُزامَن |
| `safes` | الخمسة | نعم، مرشّح | نقاط الإعداد | الخادم يكسب، والاستراتيجية تكتب الرصيد (`safe_sync_strategy.dart:95` [ثانوي]) | الرصيد مشتق من الحركات (`safe_transaction_sync_strategy.dart:246-267` [ثانوي]) |
| `commercial_papers` (الشيكات والأوراق) | الخمسة | نعم | نقاط الأوراق | الخادم يكسب؛ `pending_review` | صالح |
| `paper_status_history` | **لا شيء** (السكربت) | **لا** (غائب عن القائمة) | — | يُدرج مع الورقة أول مرة فقط (`commercial_paper_sync_strategy.dart:107-123` [ثانوي]) | مشتق من حالة الورقة؛ وفي 202 يحل `paper_movements` الجديد بأعمدة المزامنة |
| `inventory_bonds` (تحويل سطح المكتب `type='transfer'`) | `global_id` **وحده**، بلا `last_modified_at` (السكربت) | **لا** | `/api/inventory/transfer` بمنع تكرار بـ`globalId` ([offline_sync_worker.dart:140-157](<lib/services/offline_sync_worker.dart#L140-L157>) [قرأت]) | — | يعبر كمستند لا صفاً |
| `inventory_bond_items` | **لا شيء** | لا | ضمن السند | — | كذلك |
| `wh_mobile_docs` / `_lines` (التحويل المرحلي، خام) | `global_id NOT NULL UNIQUE` و`line_global_id NOT NULL UNIQUE` | **لا** | مسار المستودع المحمول | — | **الهوية كافية للعبور بين خادمين** ([wh_mobile_docs_schema.dart:40,50](<lib/data/database/wh_mobile_docs_schema.dart#L40-L50>) [قرأت]) |
| `fixed_assets` / `asset_depreciations` | الخمسة | نعم (`:49,51`) | [لم أتحقق] | الخادم يكسب | صالح |
| `salary_payments` / `employee_transactions` (الرواتب القديمة) | **لا شيء** (السكربت) | **لا** | لا | منع تكرار بمفتاح طبيعي `(employee_id, period, type)` ([hr_extensions.dart:535-552](<lib/data/database/extensions/hr_extensions.dart#L535-L552>) [قرأت])، والصرف يُنشئ حركة خزنة | المفتاح الطبيعي + حركة الخزنة (لها هوية) يكفيان إن بقي الصرف مركزياً؛ وجداول `hr_payroll_*` الخام مسحوبة (`:92`) [لم أتحقق من أعمدتها] |
| `parties` (العملاء والموردون) | الخمسة | نعم برؤية `is_global`/`branch_ids` | نقاط الأطراف | **الأحدث يكسب** | صالح؛ تعديل الطرف نفسه من فرعين يحسمه `row_version` |
| `shifts` | الخمسة | نعم | نقاط الورديات | الأحدث يكسب | صالح |
| `document_sequences` | **لا شيء**؛ المفتاح `prefix` | **لا** | لا | الاحتياط يرفع بـ`GREATEST` ([offline_fallback_sync_service.dart:387-389](<lib/services/offline_fallback_sync_service.dart#L387-L389>) [قرأت]) | **عدّاد محلي لكل موقع**؛ لا يُزامَن إن حملت البادئة رمز الفرع (§6) |
| `settings` | `key`/`value` فقط ([treasury_settings_tables.dart:122-128](<lib/data/database/tables/treasury_settings_tables.dart#L122-L128>) [قرأت]) | بنقطة `/api/settings` | `POST /api/settings` | **المضيف يكتب فوق المحلي** عدا مفاتيح الجهاز والمفاتيح المملوكة للمضيف ([setting_sync_strategy.dart:22-26](<lib/services/sync/strategies/setting_sync_strategy.dart#L22-L26>) [قرأت]) | المركز يكسب، يطابق ف-17 (§7-ج) |
| `accounting_periods` | الخمسة | نعم | — | يكتب `is_closed` من المضيف (`accounting_period_sync_strategy.dart:67` [ثانوي]) | الإقفال لكل فرع في `period_locks` الخام (الملحق §1) |
| `branches` / `warehouses` | الخمسة | نعم | — | جداول «معرّف مشترك» تتبنّى معرّف الخادم ([conflict_resolution_service.dart:57-65](<lib/services/conflict_resolution_service.dart#L57-L65>) [قرأت]) | تُنشأ في المركز وحده، فيتطابق `branch_id` في كل القواعد [استنتجت] |

**الحكم على §4:** كل **مستند أصلي** (فاتورة، مرتجع، سند، دفعة، ورقة، أصل، تحويل، وردية، طرف) يحمل `global_id` يُملأ وقت الإنشاء. والجداول بلا هوية عامة هي إما **مشتقة** تُعاد في كل قاعدة (`inventory_balances`، `stock_movements` عملياً، أسطر القيد، `paper_status_history`)، وإما **محلية للموقع** (`document_sequences`، مفاتيح الجهاز في `settings`)، وإما **أبناء تعبر مع رأسها** (`inventory_bond_items`، `journal_entry_lines`)، وإما بمفتاح طبيعي (`salary_payments`). ولا يحتاج أي منها هوية عامة **بشرط** أن تعبر البيانات بين خادم الفرع والمركز **مستنداتٍ تُعاد معالجتها** لا صفوفاً تُنسخ (§8).

## 5. `journal_entry_lines` وأثر `branch_id`

### 5-أ كيف يُزامَن السطر اليوم

1. **على المضيف:** السطر بلا `last_modified_at` فلا يركب السحب العام؛ فإذا سُحب رأس من `journal_entries` تُضمَّن أسطره كلها تحت المفتاح `lines` بـ`SELECT * … WHERE entry_id IN (...) ORDER BY id` ([api_get_sync_pull.dart:350-379](<lib/services/api/routes/api_get_sync_pull.dart#L350-L379>) [قرأت]).
2. **على العميل:** تُنتزع `lines` قبل كتابة الرأس ([delta_pull_service.dart:909-912](<lib/services/delta_pull_service.dart#L909-L912>) [قرأت])، ثم بعد كتابته: **`DELETE FROM journal_entry_lines WHERE entry_id = ?` ثم `INSERT OR REPLACE` لكل سطر بأعمدته كما جاءت، ومنها `id` الخادم** ([delta_pull_journal_soft_delete.dart:126-135](<lib/services/delta_pull_journal_soft_delete.dart#L126-L135>) [قرأت]).
3. **تعريف السطر عند الاستقبال:** لا هوية للسطر؛ **الهوية هي هوية الرأس**، والأسطر تُستبدل جملةً. والسطر يُكتب بمعرّف الخادم الرقمي.
4. **رأس أنشأه الجهاز نفسه** (وُجد بـ`global_id` بمعرّف محلي مختلف): يُحدَّث الرأس في مكانه ويُرجَع **قبل** إعادة الأسطر ([delta_pull_service.dart:1160-1178](<lib/services/delta_pull_service.dart#L1160-L1178>) [قرأت])، فتبقى أسطره المحلية.

### 5-ب أربع ملاحظات سلوك (لا مخطط)

| # | الملاحظة | الدليل | الأثر |
|---|---|---|---|
| س1 | `journal_entry_lines` **ليس** في قائمة الجداول ذات أرضية المليار، و`INSERT OR REPLACE` بمعرّف الخادم **بلا حارس تصادم** (حارس `renumberLocalRow` يعمل على الرأس وحده) | [id_namespace_service.dart:48-144](<lib/services/id_namespace_service.dart#L48-L144>)؛ [delta_pull_service.dart:1187-1207,1237-1238](<lib/services/delta_pull_service.dart#L1187-L1238>) [قرأت] | سطر محلي بالمعرّف نفسه لقيد آخر **يُستبدل**. على العميل اليوم يتوقف على أن العميل يكتب أسطراً محلية أصلاً [لم أتحقق]. **وعلى خادم فرع مؤكد** لأنه ينشئ قيوده بنفسه [استنتجت] |
| س2 | فشل إعادة الأسطر بعد الحذف يُبلع (`debugPrint`) والعلامة المائية تتقدم | [delta_pull_journal_soft_delete.dart:143-147](<lib/services/delta_pull_journal_soft_delete.dart#L143-L147>) [قرأت] | قيد بلا أسطر حتى يتغير رأسه |
| س3 | تغيير سطر وحده لا يرفع `last_modified_at` الرأس | الجدول بلا عمود وقت ([accounting_tables.dart:102-111](<lib/data/database/tables/accounting_tables.dart#L102-L111>)) [قرأت] | كل كتابة على السطر يجب أن تلمس رأسه (قاعدة كود) |
| س4 | مرجع رقمي إلى السطر من جدول مسحوب: `bank_statement_lines.matched_journal_line_id` (فريد) | `database_startup.dart:549-559`؛ `bank_reconciliation_dao.dart:165-170` [قرأت بالبحث]؛ والجدول في قائمة السحب ([api_sync_pull_tables.dart:102](<lib/services/api/routes/api_sync_pull_tables.dart#L102>)) | يصح في طبقة واحدة لأن العميل يأخذ معرّفات أسطر المضيف حرفياً؛ وبين قاعدتين مستقلتين لا يصح نقل الرقم (§8-ب) |

### 5-ج أثر العمود الجديد `journal_entry_lines.branch_id` (الملحق: nullable، NULL = فرع الرأس)

| الجانب | الأثر | الدليل |
|---|---|---|
| النقل من المضيف | **يُنقل تلقائياً:** السطر يُنسخ بكل أعمدته | [api_get_sync_pull.dart:371-378](<lib/services/api/routes/api_get_sync_pull.dart#L371-L378>) [قرأت] |
| حارس المصافحة | مجموعة الأعمدة الممنوعة (ومنها `ClientSchemaGate.columnsToStrip`) **تُطبَّق على صفوف الرأس فقط** لا على الأسطر المضمَّنة | [api_get_sync_pull.dart:301-306,329-330](<lib/services/api/routes/api_get_sync_pull.dart#L301-L330>) [قرأت] |
| عميل 201 | **يتحمّله:** مرشّح الأعمدة على العميل يُسقط العمود المجهول مع تسجيل؛ وإعادة الأسطر تمر به | `delta_pull_column_filter.dart:58-64` [قرأت بالبحث]؛ [delta_pull_journal_soft_delete.dart:129](<lib/services/delta_pull_journal_soft_delete.dart#L129>) [قرأت] |
| وهذا يُغلق «لم أتحقق» | سؤال الملحق (`_upsertRow` يقبل المفتاح الإضافي؟) **جوابه نعم** | [الملحق:199,417](<.agents/qa/schema_202_v8_addendum_branches.md#L199>) [قرأت] |
| `columnsAddedAt[202]` | إدراجه **توثيقي لا وظيفي**: لا أثر له على الأسطر المضمَّنة (البند الثاني أعلاه)، والعميل القديم محمي بالمرشّح. أوصي بإدراجه للاتساق (= 24) مع العلم أنه لا يُنفَّذ إلا إن مُدّ الحارس إلى الأسطر | [استنتجت] من الأدلة أعلاه |
| نطاق السحب لكل فرع | **فجوة:** الترشيح بفرع **الرأس** وحده. قيد واحد بسطر في فرع آخر (وهو سبب العمود: «الوسيط اختياري») **لا يصل إلى خادم الفرع الآخر**، فقائمته المنفصلة (ف-11) تنقص في قاعدته المحلية | [api_get_sync_pull.dart:181-188](<lib/services/api/routes/api_get_sync_pull.dart#L181-L188>) [قرأت]؛ [استنتجت] |
| علاج الفجوة | كود: ترشيح `journal_entries` بـ«فرع الرأس ضمن النطاق **أو** يوجد سطر بفرع ضمن النطاق». **بلا عمود** | [استنتجت] |
| الترحيل 201←202 | دلالة NULL = فرع الرأس تُغني عن ملء العمود في الترحيل، فلا تُلمس رؤوس ولا يحدث سحب جماعي | [الملحق:194](<.agents/qa/schema_202_v8_addendum_branches.md#L194>) [قرأت]؛ [استنتجت] |
| بين خادم الفرع والمركز | القيد الآلي يُشتق في المركز من المستند بالهوية الحتمية نفسها، فيحسب المركز فرع السطر بالكود نفسه؛ ولا يلزم نقل السطر صفاً | [استنتجت] من §4 |

**الجواب المختصر:** نعم، السطر يُزامَن مع رأسه فقط، ويُعرَّف بهوية الرأس ويُستبدل جملةً. والعمود الجديد يسافر معه دون عمل إضافي، والعميل القديم يتحمله. والأثر الوحيد على الاستراتيجية **فجوة ترشيح** تُعالج بالكود.

## 6. DEFECT-222: ترقيم POS من محطتين

**الحكم: الاختبار قديم، وليس عيباً في الترقيم.** سبب 422 هو حارس المجاميع لا الرقم. [استنتجت من القراءة؛ لم يُشغَّل الاختبار]

| الخطوة | الدليل |
|---|---|
| الحالة 6 ترسل `subtotal: 10.0` و`total: 10.0` مع **`items: []`** | [fixes_2026_10_30_pg_test.dart:414-434](<test/integration_pg/fixes_2026_10_30_pg_test.dart#L414-L434>) [قرأت] |
| `postSale` يستدعي `_verifySaleTotals` **قبل** الإدراج وقبل حل الرقم | `api_sales_handler.dart:211` ثم `:290` [قرأت بالبحث] |
| المجاميع تُحسب من الأسطر المحلولة؛ بلا أسطر = 0، و`total` يُقارن دائماً و`subtotal` إن أُرسل؛ الفرق > 0.005 ⇒ رفض | [api_sales_post_support.dart:195-225,256-258](<lib/services/api/api_sales_post_support.dart#L195-L258>) [قرأت] |
| الرفض = **422 `totals_mismatch`** | `server_totals_guard.dart:24,39-41` [قرأت بالبحث] |
| التسلسل الزمني: الاختبار أُضيف في `3e9382e7` بتاريخ 2026-11-01، وملف الحارس أُضيف في `37d40eb9` بتاريخ 2026-11-15 | `git log` [قرأت] |
| الرفض الآخر بـ422 في `postSale` (مخزون، كلفة صفرية، ولاء) يقع **بعد** فشل الإدراج، فلا يصل إليه الطلب | `api_sales_handler.dart:450` [قرأت بالبحث] |

**هل في ترقيم المستندات تحت تعدد المحطات عيب حقيقي؟**

| السؤال | الجواب | الدليل |
|---|---|---|
| رقمان متطابقان من محطتين بلا `terminalId` | الجهاز يطبع `BR-POS-1` على المحطتين؛ والمضيف يُعطي المتأخر `MAX+1` داخل معاملة الإدراج ويسجّل `invoice_number_reassigned`. **فلا تكرار مخزَّن، لكن الرقم المطبوع قد يخالف المخزَّن** (مقبول بالتصميم) | [server_invoice_number.dart:29-67](<lib/services/api/server_invoice_number.dart#L29-L67>) [قرأت]؛ `lib/core/utils/client_invoice_number.dart:8-10` [ثانوي] |
| مع محطة مسجّلة | الرقم `BR-T7-POS-1` فلا تصادم بين محطتين أصلاً | [server_invoice_number.dart:3-4](<lib/services/api/server_invoice_number.dart#L3-L4>) [قرأت] |
| إعادة الإرسال | الهوية نفسها ⇒ الصف القائم بـ`duplicate: true`؛ ولا منع تكرار بالرقم | `api_sales_handler.dart:128-160` [ثانوي] |
| الفهرس الفريد | `uq_sales_invoices_number_live` على `invoice_number` **عام لا لكل فرع**، حيّ، بلا المرتجع؛ ويُنشأ عند الإقلاع **فقط إن لم توجد تكرارات** | `invoice_number_unique_index.dart:4-9,33-43` [ثانوي]. وتعليق [server_invoice_number.dart:5](<lib/services/api/server_invoice_number.dart#L5>) «لا فهرس فريد» **قديم** [قرأت] |
| سباق متزامن على PG | معاملتان تختاران `MAX+1` نفسه ⇒ الفهرس (إن وُجد) يرفض الثانية بـ23505؛ ولأن الهويتين مختلفتان لا يُطابَق «تكرار بعد سباق»، فيعود 500 ويعيد الطابور المحاولة فتأخذ رقماً جديداً | [ثانوي]؛ [استنتجت]. **لا فقد، تأخير فقط** |
| المستندات غير الفواتير (NUM-*) | عدّاد `document_sequences` داخل معاملة، و`FOR UPDATE` على PG، وتخطّي الرقم المأخوذ | [document_sequence_allocator.dart:38-80](<lib/data/database/document_sequence_allocator.dart#L38-L80>) [قرأت] |
| بادئة بلا رمز فرع | التراجع إلى `CLT{ip}` **عرضة للتصادم** بين فروع، ومسجَّل تحذيراً فقط ووُعد برفعه إلى 400 | [api_sales_post_support.dart:106-138](<lib/services/api/api_sales_post_support.dart#L106-L138>) [قرأت] |
| رمز الفرع فريد؟ | **لا:** `Branches.code` nullable بلا `unique()` | [inventory_tables.dart:28](<lib/data/database/tables/inventory_tables.dart#L28>) [قرأت] |

**أثره على خوادم الفروع:** البادئة برمز الفرع تجعل أرقام كل خادم فرع منفصلة عن غيره عند المركز، فالفهرس الفريد العام كافٍ. **الشرطان:** رمز فرع إلزامي وفريد (فهرس خام `UNIQUE` على `branches(code)` أو فحص في الكود، **بلا Drift**)، وعدّادات `document_sequences` محلية لكل موقع لا تُزامَن. **العلاج المقترح لـDEFECT-222:** يُصلَّح الاختبار (أسطر بمجاميع مطابقة، أو بلا `subtotal` مع `total: 0`) ثم تُراجع توقعاته على منطق `MAX+1` الحالي. تقدير 0.5 جلسة.

## 7. السيناريوهات على الورق

لكل سيناريو: ما يفعله الكود اليوم (طبقة واحدة)، وما يلزم لخوادم الفروع، وهل يمس المخطط.

### 7-أ بيع الكمية نفسها من فرعين أثناء الانقطاع

- **اليوم:** كل جهاز يبيع من لقطته المحلية ويضع العملية في الطابور. وعند العودة يعيد المضيف فحص المخزون، فإن رفض بـ`INSUFFICIENT_STOCK` **تُميَّت الفاتورة فوراً على الجهاز ولا تُسجَّل على المضيف** ([offline_sync_worker.dart:72-77](<lib/services/offline_sync_worker.dart#L72-L77>)؛ [offline_sync_worker_drain.dart:337-342](<lib/services/offline_sync_worker/offline_sync_worker_drain.dart#L337-L342>) [قرأت]). **من يحسم: المضيف بالرفض. وأين يُسجَّل: دفتر الطابور الميت على الجهاز و`sync_conflict_log` المحلي**، ولا أثر في المركز.
- **يخالف ف-5 وف-6** («دون إلغاء الفواتير تلقائياً»، «دون حذف المستندات»).
- **بالنص المعتمد يزول التعارض بين الفروع بنيوياً:** «لكل فرع مستودع أو مجموعة مستودعات… ولا يبيع من مستودعات غيره» (`branches_answers.txt:26`). فالكمية نفسها لا يبيعها فرعان. والتعارض الممكن **داخل الفرع** بين أجهزته، وخادم الفرع هو حَكَمه محلياً.
- **المطلوب:** المركز **لا يرفض** مستنداً مرحَّلاً في خادم فرع بسبب المخزون؛ يقبله ويسجل صفاً في `host_sync_conflicts` بسبب `negative_stock_override` (تصميم الملحق، [الملحق:264](<.agents/qa/schema_202_v8_addendum_branches.md#L264>) [منقول]). و`inventory_balances` يُعاد حسابه في المركز من الحركات.
- **مخطط:** لا. `host_sync_conflicts` خام.

### 7-ب ترقيم فاتورة من محطتين بالرقم نفسه (DEFECT-222)

- **اليوم:** إعادة ترقيم `MAX+1` على المضيف وعدم تخزين أي تكرار، والاختبار قديم (§6).
- **بخوادم الفروع:** الرقم يُختم في خادم الفرع ببادئة رمز الفرع. وتصادم الأرقام بين فرعين مستحيل ما دام الرمز فريداً، فلا يُعاد ترقيم أي فاتورة في المركز.
- **مخطط:** لا (فريد خام على `branches(code)` أو فحص كود).

### 7-ج تعديل إعداد في المركز أثناء انقطاع فرع

- **اليوم:** الفرع يعمل بآخر نسخة. وعند العودة يكتب المضيف كل مفتاح غير محلي للجهاز وغير مملوك للمضيف فوق النسخة المحلية ([setting_sync_strategy.dart:22-26](<lib/services/sync/strategies/setting_sync_strategy.dart#L22-L26>) [قرأت]). **وهذا يطابق ف-17 حرفياً** («تسري عند مزامنتها… أثناء الانقطاع يستمر الفرع بآخر إعدادات… بلا أثر رجعي»).
- **الخطر:** مدير فرع غيّر إعداداً لفرعه على خادم الفرع أثناء الانقطاع، وغيّره المركز أيضاً. الكتابة الهابطة تمحو تعديل الفرع **بصمت**، لأن `settings` بلا وقت ولا إصدار.
- **العلاج بلا عمود:** التعديل المحلي يُرسل إلى المركز ومعه **القيمة السابقة**، وهي محفوظة أصلاً للتدقيق بنص ف-17. فإن كانت قيمة المركز الحالية = القيمة السابقة يُطبَّق التعديل، وإلا يُسجَّل تعارض للمخوَّل (مقارنة ثم كتابة).
- **مخطط:** لا.

### 7-د الحذف الناعم

- **اليوم:** `deleted_at` ينتقل هابطاً ([delta_pull_service.dart:1087-1095](<lib/services/delta_pull_service.dart#L1087-L1095>) [قرأت]). وفحص التعديل المالي المعلّق يسبقه، فلا يمحو الحذفُ تعديلاً محلياً لم يُرسَل ([delta_pull_service.dart:1061-1076](<lib/services/delta_pull_service.dart#L1061-L1076>) [قرأت]). والإلغاء الصاعد يمر بنقاط المضيف، ورفضه الدائم (فاتورة لها مرتجع، شيك) يُميَّت ظاهراً ([offline_sync_worker.dart:48-68](<lib/services/offline_sync_worker.dart#L48-L68>) [قرأت]). وأسطر القيد تُحذف باستبدالها جملةً.
- **فجوة:** الحذف الفعلي لا ينتقل (§3-ج). والقاعدة القائمة أن المالي لا يُحذف فعلياً، فلا أثر إلا على جداول خارج النطاق [لم أتحقق من شمولها].
- **مخطط:** لا. الأعمدة (`deleted_at`، و`is_deleted` على الرؤوس الرئيسية) قائمة (§4).

### 7-هـ إعادة تشغيل منتصف المزامنة

- **الدفع:** الطابور في القاعدة المحلية، وكل عنصر يُعلَّم بعد نجاحه وحده، والإعادة بالمفتاح نفسه، والمضيف يمنع التكرار بالهوية ([sync_tables.dart:5-41,97-111](<lib/data/database/tables/sync_tables.dart#L5-L111>) [قرأت]؛ `offline_sync_worker.dart:363-369` [ثانوي]). **لا فقد ولا تكرار.**
- **السحب:** العلامة المائية لا تتقدم إلا بعد آخر صفحة، والشرط `>=` شامل، والتطبيق تحديث أو إدراج غير ضار عند التكرار ([api_get_sync_pull.dart:170-180](<lib/services/api/routes/api_get_sync_pull.dart#L170-L180>) [قرأت]؛ `delta_pull_service.dart:690-755` [ثانوي]). فالانقطاع يُعاد سحبه.
- **الاستثناء:** أسطر القيد تُحذف ثم تُدرج، والفشل بينهما يُبلع (§5-ب س2). [لم أتحقق هل `_upsertRow` داخل معاملة واحدة].
- **مخطط:** لا.

### 7-و فرع يعيد الاتصال بعد أسبوع

- **السحب:** لا سجل تغييرات ينتهي (§3-ج)؛ يُسحب المتراكم صفحات (500، وحتى 200 صفحة لكل جدول في الدورة، `delta_pull_service.dart:798-810` [ثانوي]).
- **منع التكرار:** لا يعتمد على مدة. المبيعات بالهوية، و`processed_messages` بلا كود حذف دوري؛ عبارة «7 أيام» تعليق فقط ([sync_tables.dart:107](<lib/data/database/tables/sync_tables.dart#L107>) [قرأت]؛ والبحث لم يجد حذفاً دورياً، والحذف الوحيد في `api_handler_base.dart:107` لذاكرة بائتة [قرأت بالبحث]).
- **🔴 تاريخ المستند:** المضيف **يثبّت لحظة المستند على ساعته** إن كانت أقدم من 7 أيام، **إلا** إذا عُلِّم المستند «مصطفّاً دون اتصال» ([client_instant.dart:13,62-63,81-82](<lib/services/clock/client_instant.dart#L81-L82>) [قرأت]). فخادم فرع يُرسل مبيعات أسبوع دون هذه العلامة **يُعيد تأريخها إلى يوم الوصول**، فتنتقل إلى فترة أخرى. [لم أتحقق من اسم الحقل الذي يضبط `offlineQueued` في نقطة البيع.]
- **مخطط:** لا. الأوقات الأصلية والوصول مصمَّمة في `document_arrivals` الخام ([v6:444-450](<.agents/qa/schema_202_design_v6.md#L444-L450>) [قرأت]).

### 7-ز تحويل مخزني مُرسَل ولم يُستلَم عند انقطاع المستلِم

- **المسار المرحلي القائم:** الإرسال يخصم من المصدر ويقيّد «بضاعة بالطريق»، والكمية تبقى `in_transit` حتى الاستلام ([in_transit_stock_repository.dart:3-9](<lib/data/repositories/in_transit_stock_repository.dart#L3-L9>) [قرأت]). وهذا يطابق ف-10 («يخصم عند الإرسال ويضاف عند تأكيد الاستلام»).
- **مسار سطح المكتب:** يخصم ويضيف معاً ([الملحق:12](<.agents/qa/schema_202_v8_addendum_branches.md#L12>) [منقول]).
- **بخادمين مستقلين:** المستند يجب أن يعبر من المصدر إلى المركز ثم إلى المستلِم. و`wh_mobile_docs` **ليس في قائمة السحب** (§4)، فلا يصل إلى خادم المستلِم اليوم.
- **السلوك المطلوب:** يبقى «قيد الطريق» في المصدر والمركز حتى يتصل المستلِم ويؤكد. والتأكيد مستند صاعد بالهوية نفسها. ولا استلام آلي.
- **مخطط:** لا. `global_id` و`line_global_id` قائمان ([wh_mobile_docs_schema.dart:40,50](<lib/data/database/wh_mobile_docs_schema.dart#L40-L50>) [قرأت]).

### 7-ح إقفال فترة وفيها فرع لم تصل حركاته (الإقفال المرن ف-12)

- **اليوم:** لا فحص اكتمال عند الإقفال، و`validateFinancialPeriod` بلا فرع ([الملحق:30-31](<.agents/qa/schema_202_v8_addendum_branches.md#L30-L31>) [منقول]).
- **التصميم:** `period_locks` الخام بـ`branch_id` و`lock_batch_id`، وفحص اكتمال مرشَّح بالفرع ([الملحق:51-59](<.agents/qa/schema_202_v8_addendum_branches.md#L51-L59>) [قرأت]). وللجدول «الخمسة» ويُسحب للقراءة ([v7:333-350,365](<.agents/qa/schema_202_design_v7.md#L333-L365>) [قرأت])، فيرفض خادم الفرع المنقطع محلياً ما يقع في مدى مقفل له.
- **ما يضيفه ف-3:** «الاكتمال» يُقاس على **خادم الفرع** لا على أجهزته. يرسل خادم الفرع في نبضه: آخر دفع ناجح، وعدد الصاعد المعلّق، وأقدم تاريخ معلّق. ولا يُقفل المركز فرعاً حتى يصير المعلّق صفراً وآخر ظهور بعد تاريخ الإقفال.
- **المستند الواصل متأخراً** بتاريخ مقفل للفرع يُعلَّق في `held_documents` بسبب `branch_period_locked` ولا يُرفض ([الملحق:59](<.agents/qa/schema_202_v8_addendum_branches.md#L59>) [قرأت]).
- **مخطط:** لا. خام وكود. و`lan_paired_devices` (فيه `branch_id` و`last_seen_at`) يصلح لتسجيل خادم الفرع جهازاً عند المركز ([الملحق:34](<.agents/qa/schema_202_v8_addendum_branches.md#L34>) [منقول]).

## 8. الحكم الصريح على مخطط 202

### 8-أ الحكم

**لا يلزم أي عمود Drift جديد ولا جدول Drift جديد في 202 بسبب ف-3.** يبقى العدّ كما في الملحق: **15 جدولاً و275 عموداً** (250 + 25، منها 274 جديدة فعلاً)، و`columnsAddedAt[202]` = **24** بالتوصية (23 + `journal_entry_lines.branch_id` توثيقياً، §5-ج)، وترحيل 201←202 كما في v8 §5 والملحق دون تغيير. **الكود والإعداد والجداول الخام تكفي.**

**وهذا الحكم مشروط بقرار تصميم واحد** (§8-ب)، أطلب من المالك إقراره قبل النافذة، والصمت = إقراره:

> **س-ز-1: تعبر البيانات بين خادم الفرع والمركز «مستنداتٍ تُعاد معالجتها» عبر نقاط المضيف القائمة (نموذج الطابور الحالي نفسه، بخادم الفرع عميلاً للمركز)، لا «صفوفاً تُنسخ» جدولاً جدولاً.**

### 8-ب لماذا يكفي نموذج «المستند المُعاد معالجته» بلا أعمدة

| الشرط | المتحقق في الكود | الدليل |
|---|---|---|
| هوية عامة لكل مستند أصلي تُملأ وقت الإنشاء | نعم لكل مستند في §4 | §4 |
| منع تكرار عند الإعادة | بالهوية للمبيعات والتحويل، وبـ`processed_messages` لغيرها، وبلا انتهاء | [sync_tables.dart:97-111](<lib/data/database/tables/sync_tables.dart#L97-L111>) [قرأت]؛ [offline_sync_worker.dart:140-157](<lib/services/offline_sync_worker.dart#L140-L157>) [قرأت] |
| القيد المشتق بالهوية نفسها في الطرفين | الهوية الحتمية `je-<src>-<gid>-<verb>` | `journal_entry_gid.dart:10-12` [ثانوي] |
| ربط المعرّف المحلي بالبعيد | `remote_id_mappings` قائم بفهارسه الثلاثة | [sync_tables.dart:75-92](<lib/data/database/tables/sync_tables.dart#L75-L92>) [قرأت] |
| ملكية الفرع لمنع الكتابة العابرة | `branch_id` على الرؤوس الرئيسية (فواتير البيع والشراء والمرتجع، القيد، الحركة، الصندوق، الورقة، الوردية، المستودع)، والباقي مشتق من الأب | §4؛ `sales_purchase_tables.dart:130,294,710` [ثانوي]؛ [inventory_tables.dart:48,100](<lib/data/database/tables/inventory_tables.dart#L100>) [قرأت] |
| الأصل (أي جهاز أنشأ) | `origin_client_id` على كل الرؤوس والبنود ذات الخمسة | السكربت |
| معرّفات الفروع موحدة | الفروع والمستودعات تُنشأ في المركز ويتبنّى الجميع معرّفها | [conflict_resolution_service.dart:57-65](<lib/services/conflict_resolution_service.dart#L57-L65>) [قرأت] |
| تعريف خادم الفرع عند المركز | `pos_terminals` (`branch_id` إلزامي، `device_id` فريد) أو `lan_paired_devices` الخام | `treasury_settings_tables.dart:203-211` [ثانوي]؛ [الملحق:34](<.agents/qa/schema_202_v8_addendum_branches.md#L34>) [منقول] |
| طابور صاعد على خادم الفرع | `sync_outbox` نفسه (الخادم لا يستعمله لغير ذلك اليوم) | [offline_sync_worker.dart:253-257](<lib/services/offline_sync_worker.dart#L253-L257>) [قرأت] |
| سجل التعارض في المركز | `host_sync_conflicts` الخام المصمَّم | [schema_202_design_v4.md:513](<.agents/qa/schema_202_design_v4.md#L513>) [منقول] |

### 8-ج البديل المرفوض: نسخ الصفوف بين القواعد

نسخ كل جدول صفاً بصف (كما يفعل الاحتياط اليوم بالمعرّف) **يستدعي أعمدة Drift** [استنتجت من السكربت]: `journal_entry_lines` (هوية للسطر على الأقل، +1، أو الخمسة +5)، و`inventory_bonds` (+4: ينقصه `origin_client_id` و`row_version` و`deleted_at` و`last_modified_at`)، و`inventory_bond_items` (+5)، و`paper_status_history` (+5)، و`salary_payments` (+5)، و`employee_transactions` (+5). أي **≈25–29 عموداً على 6 جداول**. ويبقى بعدها `reference_id` الرقمي على `stock_movements` و`matched_journal_line_id` بلا معنى بين قاعدتين، و`inventory_balances` يُكتب مطلقاً فوق غيره. **ولا يحقق «دون كتابة فوق حركات فروع أخرى»** إلا بإعادة اشتقاق في المركز، وهي ما يفعله النموذج المختار أصلاً. **فالتوصية رفضه.** وإن اختاره المالك فهو **يحجب التوليد** حتى تُضاف تلك الأعمدة.

### 8-د العمود «التأميني» `journal_entry_lines.global_id`: هل يُضاف الآن؟

| مع | ضد |
|---|---|
| إضافته بعد التوليد تعني دورة ثانية | السطر يُستبدل جملةً بهوية رأسه (§5-أ)، ولا يُعدَّل مستقلاً |
| يجعل `matched_journal_line_id` قابلاً للترجمة بين قاعدتين | الترجمة ممكنة بلا عمود: «هوية القيد + ترتيب السطر»، لأن الأسطر تُرسل مرتبة بـ`id` ([api_get_sync_pull.dart:365](<lib/services/api/routes/api_get_sync_pull.dart#L365>) [قرأت])، والقيد المشتق يُولَّد بالكود نفسه في الطرفين [استنتجت] |
| يحل تصادم المعرّف (§5-ب س1) | التصادم يُحل بالكود: إعادة الأسطر **بلا `id`** على خادم الفرع، أو أرضية معرّفات لكل موقع |

**التوصية: لا يُضاف.** فإن أراده المالك تأميناً فالأثر بدقة: `journal_entry_lines.global_id TEXT NULL` ⇒ **15 جدولاً و276 عموداً** (275 جديدة فعلاً)، و`columnsAddedAt[202]` = 25 (توثيقياً كـ`branch_id`)، والترحيل `ALTER TABLE journal_entry_lines ADD COLUMN global_id TEXT` بلا إعادة بناء وبلا ملء (القديم يبقى NULL)، وفهرس فريد جزئي خام `WHERE global_id IS NOT NULL` على نمط الجداول الأخرى (`epoch_3_v119_v133.dart:26` [ثانوي]). **ولا يحجب:** عدم إضافته هو التوصية، والصمت = عدم الإضافة.

### 8-هـ تعديلات خام (بلا توليد، لا تحجب)

| الجدول الخام | التعديل | السبب |
|---|---|---|
| `host_sync_conflicts` (13، تصميم) | **+`branch_id`** (14) | لوحة المركز تُرشَّح بالفرع؛ و`device_id` وحده يشير إلى خادم الفرع لا إلى الفرع إن شغّل خادم واحد أكثر من فرع [استنتجت] |
| `branches` (Drift قائم) | **فهرس خام** `UNIQUE (code) WHERE code IS NOT NULL` بعد فحص التكرار (على نمط فهرس رقم الفاتورة المؤجل) | البادئة هي ما يفصل أرقام الفروع (§6) |
| `period_locks`، `held_documents`، `document_arrivals` | كما في الملحق وv6 بلا تغيير | §7-ح، §7-و |

### 8-و الأثر على العدّ والترحيل و`columnsAddedAt`

| البند | قبل هذه الوثيقة (الملحق) | بعدها |
|---|---|---|
| جداول Drift الجديدة | 15 | **15** |
| أعمدة Drift المصرَّح بها | 275 | **275** |
| الجديد فعلاً | 274 | **274** |
| `columnsAddedAt[202]` | 23 أو 24 | **24** (قرار توثيقي، §5-ج) |
| ترحيل 201←202 | `ALTER … ADD COLUMN branch_id` على الأسطر | **بلا تغيير**، وبلا ملء للعمود (NULL = فرع الرأس) |
| الخام | `period_locks` 22←24 | + `host_sync_conflicts` 13←14، + فهرس `branches(code)` |

## 9. فجوات السلوك (لا مخطط) مع التقدير والترتيب

التقدير بالجلسات (أدنى–أعلى) [استنتجت]. والترتيب بالاعتماد: لا يُبنى ما بعده قبله.

| الترتيب | الفجوة | ما يُبنى | الدليل على الفجوة | جلسات |
|---|---|---|---|---|
| 1 | **إيقاف المسارين غير الآمنين لتعدد الفروع** | منع احتياط PG (`ON CONFLICT (id)`) و`SyncWorker` إلى Supabase متى وُجد أكثر من فرع، أو إعادة بنائهما على `global_id` | [offline_fallback_sync_service.dart:394-396](<lib/services/offline_fallback_sync_service.dart#L394-L396>) [قرأت]؛ `sync_worker.dart:172-183` [ثانوي] | 1–2 |
| 2 | **وضع «خادم فرع»** = مضيف لأجهزته + عميل للمركز | إذن التفريغ لغير العميل حين يكون للخادم مركز أعلى؛ اعتماد خادم الفرع عند المركز بجهاز مقترن مرتبط بفرع؛ نطاق المعرّفات لكل موقع | [offline_sync_worker.dart:253-257](<lib/services/offline_sync_worker.dart#L253-L257>)؛ [id_namespace_service.dart:39](<lib/services/id_namespace_service.dart#L39>) [قرأت] | 3–5 |
| 3 | **التقاط كتابات خادم الفرع نفسه** للطابور الصاعد | كل مستند يُنشأ أو يُلغى على خادم الفرع (من شاشاته أو من أجهزته) يُوضع في `sync_outbox` بحمولة نقطة المركز وبالهوية نفسها | الطابور يُملأ اليوم من معترض العميل فقط (`cwi_core_support.dart:291-303` [ثانوي]) | 3–5 |
| 4 | **السحب الهابط إلى خادم الفرع** | تشغيل السحب التفاضلي في وضع خادم الفرع؛ إعادة أسطر القيد بلا `id`؛ ترشيح القيد بفروع أسطره؛ عدم سحب الحركات والأرصدة المشتقة؛ واستثناء المستندات التي يملكها الفرع من «المركز يكسب» | §5-ب س1، §5-ج | 2–4 |
| 5 | **قبول المركز لمستند الفرع دون رفض تجاري** | مستند مرحَّل في خادم فرع لا يُرفض في المركز بسبب المخزون أو السقف؛ يُقبل ويُسجَّل في `host_sync_conflicts`؛ والعلامة «مصطفّ دون اتصال» تحفظ تاريخه (§7-و) | [offline_sync_worker.dart:72-77](<lib/services/offline_sync_worker.dart#L72-L77>)؛ [client_instant.dart:81-82](<lib/services/clock/client_instant.dart#L81-L82>) [قرأت] | 2–3 |
| 6 | **`host_sync_conflicts` ولوحة المركز** | الجدول الخام، وإرسال تعارضات الأجهزة وخوادم الفروع إليه، والشاشة والإشعار للمخوَّل (يتقاطع مع موجة LD-1 في v4) | غير موجود في الكود (§3-د) | 2–3 |
| 7 | **الترقيم** | رمز فرع إلزامي وفريد (رفع التحذير إلى رفض)، وبادئة الفرع لكل مستند تسلسلي، وعدّادات محلية لا تُزامَن، وإصلاح اختبار DEFECT-222 | [api_sales_post_support.dart:106-113](<lib/services/api/api_sales_post_support.dart#L106-L113>)؛ [inventory_tables.dart:28](<lib/data/database/tables/inventory_tables.dart#L28>) [قرأت] | 1–2 |
| 8 | **التحويل بين خادمين** | عبور `wh_mobile_docs` من المصدر إلى المركز إلى المستلِم، وتأكيد الاستلام صاعداً، و«قيد الطريق» في تقارير المركز | §7-ز | 2–4 |
| 9 | **اكتمال المزامنة لكل خادم فرع والإقفال المرن** | نبض خادم الفرع (آخر دفع، المعلّق، أقدم تاريخ)، وطلب «مزامنة كاملة» من المركز، وربطه بفحص `period_locks` لكل فرع | §7-ح | 2–3 |
| 10 | **الإعدادات بالمقارنة ثم الكتابة** | التعديل المحلي يحمل القيمة السابقة، والمركز يطبّق أو يسجّل تعارضاً | §7-ج | 1–2 |
| 11 | **صلابة إعادة أسطر القيد** | الحذف والإدراج في معاملة واحدة، أو عدم تقدم العلامة عند الفشل | §5-ب س2 | 0.5–1 |
| 12 | **اختبار طرفي لطبقتين** | خادما فرع ومركز على قواعد مستقلة: انقطاع، وإعادة بعد أسبوع، وإعادة تشغيل منتصف الدفع، وتحويل معلّق، وإقفال فرع | — | 2–3 |
| | **المجموع** | | | **≈21.5–37** |

**ملاحظة على الحجم:** التقدير لا يشمل واجهة مؤشر الاتصال وتنبيه ف-4 (مقدّرة في الملحق)، ولا الاستضافة والتشفير (ف-2). وأول ثلاثة بنود (1–3) هي الحد الأدنى لجملة «لكل فرع خادم يعمل منفرداً ثم يزامن دون فقد ولا تكرار».

## 10. أسئلة للشركة وما يحجب التوليد

### 10-أ للشركة (لا يحجب أي منها التوليد)

| # | السؤال | التوصية | يحجب؟ |
|---|---|---|---|
| س-خ-1 | في الفرع الصغير الذي يكون فيه جهاز الكاشير خادماً: هل فيه جهاز واحد، أم أجهزة أخرى تتصل بهذا الجهاز داخل الفرع؟ | الجهاز الخادم يعمل بوضع «خادم فرع» ويخدم الأجهزة الأخرى محلياً، وهو وحده يتصل بالمركز | لا |
| س-خ-2 | مستند وصل من فرع إلى المركز وفيه بيع بالسالب أو تجاوز للسقف: هل يُقبل ويُرفع للمراجعة دائماً، حتى لو كان إعداد المركز «منع»؟ | نعم: يُقبل لأنه رُحِّل في الفرع بإعداد الفرع وصلاحيته، ويُرفع للمخوَّل (ف-5، ف-6) | لا |
| س-خ-3 | هل يعدّل المركز مستندات فرع بعد ترحيلها (فاتورة، سند)؟ | لا: المستند يملكه فرعه، والمركز يصحّح بمستند جديد (مرتجع، قيد تسوية) | لا |
| س-خ-4 | أين تُجرى المطابقة البنكية وصرف الرواتب: في المركز أم في الفرع أثناء الانقطاع؟ | في المركز. والصرف النقدي من صندوق فرع يمر حركةَ خزنة عادية | لا |
| س-خ-5 | تحويل أُرسل لفرع منقطع: هل يبقى «قيد الطريق» حتى يتصل ويؤكد، دون استلام آلي بعد مدة؟ | نعم، مع تنبيه للإدارة بعد مدة قابلة للتخصيص | لا |
| س-خ-6 | إن عدّل مدير فرع إعداداً لفرعه أثناء الانقطاع وعدّله المركز أيضاً، فمن يكسب؟ | المركز، ويُرفع تعديل الفرع للمخوَّل بقيمتيه (§7-ج) | لا |
| س-خ-7 | رمز الفرع على الفواتير: هل يُعتمد إلزامياً وفريداً لكل فرع؟ | نعم: هو ما يضمن ألا يتكرر رقم فاتورة بين الفروع | لا |

### 10-ب للمالك

| # | القرار | التوصية | يحجب؟ |
|---|---|---|---|
| **س-ز-1** | نموذج العبور بين خادم الفرع والمركز: **«مستندات تُعاد معالجتها» عبر نقاط المضيف** لا «صفوف تُنسخ» (§8-أ، §8-ج) | نعم | **يحجب بالاسم فقط إن اختار المالك نسخ الصفوف** (يستدعي ≈25–29 عموداً). والصمت = التوصية = لا حجب |
| س-ز-2 | `journal_entry_lines.global_id` تأميناً (§8-د) | لا | لا (والصمت = لا) |
| س-ز-3 | `host_sync_conflicts` +`branch_id`، وفهرس خام فريد على `branches(code)` (§8-هـ) | نعم | لا (خام) |

### 10-ج الحاجب بالاسم

**من أسئلة الشركة: لا شيء يحجب التوليد.**
**ومن القرارات:** يبقى الحاجب كما في الملحق (قبول v8 + **س-م-1** على `journal_entry_lines.branch_id`)، **ويُضاف س-ز-1** شرطاً للحكم «لا عمود جديد»، والصمت عليه = التوصية = لا حجب.

## 11. ما لم أتحقق منه

- لم يُشغَّل أي أمر بناء أو توليد أو اختبار أو قاعدة بيانات؛ فحكم DEFECT-222 من القراءة وتاريخ الملفات وحده.
- هل يكتب العميل اليوم أسطر قيود محلية أثناء الانقطاع (فيقع عليه تصادم §5-ب س1)؟
- هل `_upsertRow` وإعادة الأسطر داخل معاملة واحدة؟
- اسم الحقل الذي يضبط `offlineQueued` في نقطة البيع، وهل يُرسله الطابور اليوم.
- نقاط الدفع لـ`purchase_returns` و`fixed_assets` والقيد اليدوي.
- أعمدة جداول `hr_payroll_*` الخام.
- هل يحوّل محرك PostgreSQL أعمدة المعرّف إلى `bigint`، وهو ما يحدد هل تتسع أرضية معرّفات لكل خادم فرع (أرضية المليار الحالية تفترض موقعين).
- ما وُسم [ثانوي] أعلاه لم أُعِد فتح سطره بنفسي.
