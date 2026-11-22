# تحليل نموّ زمن حفظ فاتورة البيع مع حجم القاعدة (O(N) لكل بيعة)

> تحليل قراءة فقط: لم يُعدَّل كود، ولم يُشغَّل Flutter ولا PG ولا الهاتف، ولم تُفتح القاعدة المشفّرة.
> الوسوم: **[قرأته]** = قرأتُ السطر بنفسي. **[قارئ]** = نقله قارئ مساعد ولم أُعِد قراءته. **[استنتاج]** = استدلال لم يُقَس.

## 0. الخلاصة

في كل بيعة على المسار المستقل تقع **أربع عمليات O(N)**، وكلها مؤكَّدة من الكود:

- **A.** إعادة حساب رصيد كل حساب يمسّه القيد، بـ`SUM` على كامل تاريخ `journal_entry_lines`.
- **B.** فحص «هل رقم القيد محجوز؟» على `journal_entries.entry_number`، وهو عمود بلا أي فهرس، فيُمسح الجدول كاملاً.
- **C.** فحص «هل رقم الفاتورة مستعمل؟» على `sales_invoices.invoice_number`. فهرسه الوحيد فريد جزئي لا يُنشأ إلا إذا كان الإعداد `enforce_unique_invoice_numbers` = `'true'`.
- **D.** حساب `MAX(order_number)` لرقم الطلب اليومي بشرط `created_at >= ?`، ولا يوجد فهرس على `sales_invoices.created_at`.

النتيجة ثلاث قراءات كاملة لجداول تكبر (`sales_invoices` مرتان و`journal_entries` مرة)، ومعها قراءة كل سطور الحسابات الساخنة (المبيعات، الضريبة، التكلفة، المخزون، النقدية).

**شكل المنحنى ليس خطياً خالصاً بل له «ركبة»** (انظر §1). حتى نحو 9.7 ألف فاتورة يرتفع الزمن ببطء (≈ +4 مللي ث لكل ألف فاتورة). بعدها يرتفع بحدّة (≈ +130 مللي ث لكل ألف). [استنتاج] التفسير الأرجح: مجموع صفحات الجداول المقروءة بالكامل في كل بيعة تجاوز ذاكرة الصفحات `PRAGMA cache_size = -16000` (≈ 16MB، [connection_io.dart](<lib/data/database/connection_io.dart#L105>)). عندها يصير كل مسح متتابع إخفاقاً كاملاً في الذاكرة، وكل صفحة تُقرأ من الملف وتُفكّ بـSQLCipher (AES مع HMAC لكل صفحة). فالمشكلة خطية في الأصل، وتتضخّم بعامل كبير بعد الركبة. عند 40 ألف فاتورة يُتوقَّع أكثر من 2–3 ث للفاتورة.

**الإصلاح لا يحتاج تغيير أعمدة**:

- B وC وD تُحلّ بثلاثة فهارس خام عبر `customStatement`، بلا أي أثر مالي.
- A تحتاج تحويل إعادة الحساب الكاملة إلى تحديث تراكمي (delta)، مع حارس تسوية دوري. هذا هو الإصلاح الوحيد الذي يحمل خطراً محاسبياً، ويجب ضبطه باختبار تكافؤ (§4).

---

## 1. القياس من السجل `D:\qa\logs\synth_large_l2.log`

السجل 29 سطراً وتوقّف عند اليوم 331/750 بلا علامة انتهاء. الأرقام تراكمية، فالفروق أدناه محسوبة بين سطرين متتاليين ([sd_run.dart:99-101](<tool/synthetic_db/sd_run.dart#L99-L101>)). المرحلة `sales` تشمل الإلغاءات والمرتجعات وفتح وإغلاق الورديات. أما `issue` فهو زمن `completeSalesTransaction` وحده ([sd_run.dart:128-130](<tool/synthetic_db/sd_run.dart#L128-L130>)).

| الفترة (يوم) | الفواتير في نهايتها | Δفواتير | Δsales ث/فاتورة | Δissue ث/فاتورة |
|---|---|---|---|---|
| 1→16 | 722 | 659 | 0.111 | 0.080 |
| 181→196 | 9,694 | 712 | 0.157 | 0.117 |
| 196→211 | 10,455 | 761 | 0.213 | 0.173 |
| 211→226 | 11,130 | 675 | 0.317 | 0.258 |
| 241→256 | 12,456 | 658 | 0.301 | 0.240 |
| 256→271 | 13,119 | 663 | 0.425 | 0.362 |
| 271→286 | 13,871 | 752 | 0.589 | 0.521 |
| 286→301 | 14,615 | 744 | 0.714 | 0.644 |
| 301→316 | 15,420 | 805 | 0.940 | 0.850 |
| 316→331 | 16,186 | 766 | 0.871 | 0.778 |

- المشتريات تنمو كذلك: Δpurch/Δفواتير شراء ≈ 0.18 ث (أيام 1→16) ثم ≈ 0.48 ث (316→331). الخزينة تنمو قليلاً. هذا متّسق مع أن A وB مشتركتان بين كل القيود (§5).
- المولّد يعمل في الوضع المستقل: لا شيء في `tool/synthetic_db` يضبط وضع العميل [قارئ]. يمرّ عبر `SalesTransactionOrchestrator` الحقيقي ([sd_sales.dart:247](<tool/synthetic_db/sd_sales.dart#L247>)) على ملف SQLCipher حقيقي، مع `synchronous=OFF` [قارئ: sd_world.dart:63-66].
- حدود الثقة (`TrialState.enforcementEnabled=false` افتراضياً، [trial_state.dart:17](<lib/core/trial/trial_state.dart#L17>)) لا تُفرض في المولّد. فعدّادات `COUNT(*)` التجريبية لا تظهر هنا (انظر R5).
- `[GEN_INV_DEBUG]` مجرد `debugPrint` ([database_numbering.dart:43-45](<lib/data/database/database_numbering.dart#L43-L45>))، وهو مكتوم في المولّد [قارئ: sd_generate.dart:51-61]. كلفته ثابتة وليس سبب النمو.

---

## 2. المسار الفعلي لبيعة مستقلة (نقدية/آجلة) وجدول استعلاماته

### 2.1 التسلسل [قرأته]

1. يبدأ المسار في `completeSalesTransaction` ([sales_transaction_orchestrator.dart:639](<lib/data/repositories/sales_transaction_orchestrator.dart#L639>)). يمرّ أولاً بالبوابات: الصلاحيات (:642)، `_preflightSaleParity` (:658، لا تعمل في الوضع المستقل)، الأصناف المعفاة (:672)، الولاء (:694)، الإعداد `pos_total_rounding` (:775)، `SaleCreditPartyGuard` (:793)، و`getPartyById` مع `enforceCreditLimit` المبكر (:799، :826)، ثم `resolveOpenShiftForDrawer` (:921).
2. الفرع المستقل ينادي `createSalesInvoice` الخاص بالمنسّق (:1226)، أي [sales_transaction_orchestrator.dart:108](<lib/data/repositories/sales_transaction_orchestrator.dart#L108>). هذا بدوره يستدعي `resolveOpenShiftForDrawer` مرة ثانية (:199)، ثم يفتح المعاملة (:203) ويستدعي داخلها:
   - `generateInvoiceNumber('INV')` (:209)، وهي تُطبَّع إلى `SINV` ([database.dart:927](<lib/data/database/database.dart#L927>)).
   - `getWarehouseById`، و`StockShortagePolicyService` (إعدادات).
   - `_db.createSalesInvoice(..., deferAutoPost: true)` (:279، :312).
   - إعادة قراءة الفاتورة وسطورها (:323، :344).
   - الفرع والمنطقة (:351-362).
   - `applyAutoDepleteForSale` (:407).
   - **`generateSalesAccountingEntry`** (:462).
3. داخل DAO، أي `SalesMutationsDao.createSalesInvoice` ([sales_mutations_dao.dart:12](<lib/data/database/daos/sales_mutations_dao.dart#L12>)):
   - حدود الثقة (:108).
   - `validateFinancialPeriod` (:118).
   - **`getNextDailyOrderNumber`** (:137).
   - `enforceCreditLimit` (:152).
   - فحص الصلاحية لكل سطر (:163-193).
   - المخزن والمستخدم (:206-223).
   - `resolveInvoiceDueDate` (:277)، ثم INSERT الفاتورة (:282).
   - `stampDocumentRep` و`stampSalesInvoiceRepFromUser` (:334، :341).
   - لكل سطر: المنتج، `SaleCostResolver`، INSERT السطر، `adjustStock` (:343-468).
   - `adjustPartyBalance` (:489).
   - `_recordSalesReceipt` (:509-596).
   - `resignSalesInvoice` (:599). التعليق (:598) يذكر أن الـoutbox أُزيل.
   - الولاء (:602، :678).
   - في الوضع المستقل **لا** يُرحَّل `autoPostCashSale` لأن `deferAutoPost=true` (:620).
4. يبني `generateSalesAccountingEntry` ([journal_entry_factory.dart:259](<lib/services/journal_entry_factory.dart#L259>)) سطور القيد ويحلّ الحسابات (:395، :400، :414، :433، :451-454). ثم `_validateAndCreateEntry` (:619 ← :181) ينادي `_checkPeriodLock` (:240)، ثم `IAccountingRepository.createJournalEntry` ([drift_accounting_repository.dart:124](<lib/data/repositories/drift_accounting_repository.dart#L124>))، ومنه **`AppDatabase.createJournalEntry`** ([accounting_dao_writes.dart:53](<lib/data/database/daos/accounting_dao_writes.dart#L53>)).
5. بعد المعاملة: `requestSaleApprovalNonFatal` ([sales_mutations_dao.dart:686](<lib/data/database/daos/sales_mutations_dao.dart#L686>))، وقراءة الفاتورة، و`logActivity` (orchestrator:1274، :1288)، وهو INSERT فقط [قارئ: activity_logs_dao.dart:25].

### 2.2 الاستعلامات المهمة لكل بيعة

| # | الموضع | الجدول / شرط WHERE | الفهرس | التعقيد | المصدر |
|---|---|---|---|---|---|
| **A** | [accounting_dao_writes.dart:563-575](<lib/data/database/daos/accounting_dao_writes.dart#L563-L575>) | `journal_entry_lines` ⨝ `journal_entries` بشرط `account_id IN (الحسابات الممسوسة) AND je.is_posted AND NOT je.is_deleted GROUP BY account_id` ثم batch UPDATE `accounts.balance` (:583-591) | `idx_journal_entry_lines_composite (account_id, entry_id)` ([database.g.dart:136970](<lib/data/database/database.g.dart#L136970>)) و`je` بالمفتاح الأساسي | **O(عدد سطور تلك الحسابات في كل التاريخ) ≈ k·N**. حسابات المبيعات والضريبة والتكلفة والمخزون والنقدية تأخذ سطراً في كل بيعة تقريباً | قرأته |
| **B** | [document_sequence_allocator.dart:110-113](<lib/data/database/document_sequence_allocator.dart#L110-L113>) عبر `isTaken` (:138، :70) من [accounting_dao_reads.dart:151-158](<lib/data/database/daos/accounting_dao_reads.dart#L151-L158>) | `SELECT 1 FROM journal_entries WHERE entry_number = ? LIMIT 1` (الرقم جديد فلا تطابق، فيُقرأ الجدول كله) | **لا يوجد**: العمود `text()` بلا `.unique()` ([accounting_tables.dart:49](<lib/data/database/tables/accounting_tables.dart#L49>))، وفهارس الجدول ([accounting_tables.dart:36-46](<lib/data/database/tables/accounting_tables.dart#L36-L46>)، [database.g.dart:136934-136958](<lib/data/database/database.g.dart#L136934-L136958>)) لا تشمله، ولا يوجد `CREATE INDEX … (entry_number` في `lib` | **O(N) مسح كامل لكل قيد** | قرأته |
| **C** | [database_numbering.dart:199-205](<lib/data/database/database_numbering.dart#L199-L205>) ثم [invoice_number_unique_index.dart:134-135](<lib/data/database/migrations/invoice_number_unique_index.dart#L134-L135>) | `SELECT 1 FROM sales_invoices WHERE invoice_number = ? AND NOT is_deleted AND deleted_at IS NULL AND sale_type <> 'return' LIMIT 1` | فقط `uq_sales_invoices_number_live` الجزئي (:41-43). يُنشأ في المرحلة المؤجّلة **وبشرط** الإعداد ([database_startup.dart:1766-1767](<lib/data/database/database_startup.dart#L1766-L1767>)). لا فهرس عادي على `invoice_number` ([database.g.dart:136834-136866](<lib/data/database/database.g.dart#L136834-L136866>)) | **O(N) مسح كامل** ما دام الإعداد مطفأً. المولّد لا يضبطه [قارئ] | قرأته |
| **D** | [sales_dao.dart:950-955](<lib/data/database/daos/sales_dao.dart#L950-L955>) | `SELECT MAX(order_number) FROM sales_invoices WHERE created_at >= ?` | لا فهرس على `sales_invoices.created_at` ولا على `order_number` (القائمة نفسها في database.g.dart) | **O(N) مسح كامل** | قرأته |
| e | [accounting_dao_writes.dart:147-156](<lib/data/database/daos/accounting_dao_writes.dart#L147-L156>) | `journal_entries` بشرط `reference_type=? AND reference_id=? AND is_auto_posted` (مرتان: `sale` و`sales_invoice`) | `idx_journal_entries_reference` | O(log N) | قرأته |
| f | [accounting_dao_writes.dart:603-608](<lib/data/database/daos/accounting_dao_writes.dart#L603-L608>) | سلسلة الهاش: `journal_entries` بشرط `id < ? ORDER BY id DESC LIMIT 1` | المفتاح الأساسي | O(log N) | قرأته |
| g | [document_sequence_allocator.dart:47](<lib/data/database/document_sequence_allocator.dart#L47>)، [database_numbering.dart:100-103](<lib/data/database/database_numbering.dart#L100-L103>) | `document_sequences` بشرط `prefix=?` | المفتاح الأساسي | O(1) | قرأته |
| g′ | [document_sequence_allocator.dart:90-93](<lib/data/database/document_sequence_allocator.dart#L90-L93>)، [database_numbering.dart:105-149](<lib/data/database/database_numbering.dart#L105-L149>) | `LIKE 'JE-YYYY-%'` و`LIKE 'SINV-%'` | لا فهرس | O(N) لكن **مرة واحدة لكل مفتاح/سنة** (فقط عند غياب صف العدّاد) | قرأته |
| h | [journal_entry_factory.dart:395](<lib/services/journal_entry_factory.dart#L395>) | `safe_transactions` بشرط `reference_type, reference_id` | `idx_safe_transactions_reference` | O(log N) | قرأته الاستدعاء، والفهرس [قارئ] |
| i | `adjustStock` [قارئ: inventory_dao.dart:123-578] | `inventory_balances` بالمفتاح المركّب، `products` بالمعرّف، INSERT `stock_movements`، UPDATE بشرط `global_id` (:322، :349) | فهرس فريد مركّب، و`global_id` فريد ([inventory_tables.dart](<lib/data/database/tables/inventory_tables.dart#L14>)) | O(log N) | جزئياً قرأته |
| j | `adjustPartyBalance` [قارئ: party_balances_dao.dart:17-30] و`UPDATE safes SET balance = balance + ?` [قارئ: treasury_dao.dart:192] | تحديث تراكمي | — | O(1) | قارئ |
| k | `enforceCreditLimit` [قارئ: credit_limit_guard.dart:77، :87] | يقرأ `parties.balance` المخزَّن، **بلا SUM على الفواتير** | — | O(1) | قارئ |
| l | `getNextDailyOrderNumber` [قرأته: sales_dao.dart:927-939] | `shifts` بشرط `status='open' ORDER BY start_time DESC LIMIT 1` | `idx_shifts_start_time` ([database.g.dart:137070](<lib/data/database/database.g.dart#L137070>)) | ~O(1) | قرأته |
| m | `resolveOpenShiftForDrawer` ×2 [قارئ: treasury_shift_dao.dart:11-27] | `shifts` بالمستخدم والحالة، ثم ورديات الفرع المفتوحة | `idx_shifts_user_status` | صغير (يكبر بعدد الورديات المفتوحة) | قارئ |
| n | `stampDocumentRep`، `currentRouteOfCustomer` [قارئ: distribution_model_schema.dart:435-456] | يحمّل كل صفوف `route_customers` المفتوحة | — | O(عدد العملاء) لا O(الفواتير) | قارئ |
| o | ما تبقى (`accounts`/`account_mappings`/`settings`/`branches`/`cost_centers`/`fiscal_years`/`accounting_periods`/`warehouses`/`users`) | جداول صغيرة ثابتة الحجم | المفاتيح | O(1) لكن **عشرات الرحلات** | قرأت أكثرها |

[قارئ] برنامج الولاء قد يصدر قيد كسب مستقلاً (`awardLoyaltyForSale`، loyalty_flow_dao.dart:162-213). إن صحّ ذلك تتكرّر A وB مرتين في البيعة المؤهَّلة.

### 2.3 ما فُحص واستُبعد

- **`recalculateProductWAC`** لا يُنادى في البيع. `adjustStock(type:'sale')` لا يمسّ المتوسط [قارئ: inventory_dao.dart:580]. نداءاته في عكس المشتريات وتعديلها وإلغائها ([purchases_repository_impl.dart:1299](<lib/data/repositories/purchases_repository_impl.dart#L1299>)، [api_purchase_handler.dart:805](<lib/services/api/api_purchase_handler.dart#L805>)). تعقيده O(حركات الصنف) ([inventory_dao.dart:894-900](<lib/data/database/daos/inventory_dao.dart#L894-L900>)) [قرأته].
- رصيد الخزنة والطرف وحد الائتمان كلها تراكمية أو مخزّنة، فلا تعيد الجمع (j، k).
- التكرار بـ`global_id` أو `idempotency` تخدمه فهارس (`globalId … .unique()` و`idx_*_idempotency`).
- لا triggers تكتب في outbox. المشغّلات الموجودة تحدّث `last_modified_at` بالمفتاح فقط [قارئ: sqlite_sync_triggers.dart:107-138].
- لا `DELETE` في المسار الساخن. التنظيف الوحيد لسجل النشاط مهمة صيانة [قارئ: data_maintenance_dao.dart:25].

---

## 3. ترتيب المرشّحين بالاحتمال

النسب تقدير لحصة كل مرشّح من النمو [استنتاج]، ويحسمها القياس في §4.

| الرتبة | المرشّح | الدليل | لماذا هذا الترتيب |
|---|---|---|---|
| 1 | **A: إعادة حساب الأرصدة بـSUM** (≈40%) | [accounting_dao_writes.dart:560-592](<lib/data/database/daos/accounting_dao_writes.dart#L560-L592>) [قرأته] | يلمس كل سطور 4–6 حسابات ساخنة. لكل سطر قراءة صف من `jel` (بحثاً عن debit/credit، فالفهرس غير مغطٍّ) ثم بحث في `je` بالمفتاح. عملياً يقرأ كل صفحات `jel` و`je` المتعلقة. **ولن يظهر في EXPLAIN كـSCAN**، بل كـ`SEARCH … USING INDEX`، مع أنه O(N) |
| 2 | **B: `entry_number` بلا فهرس** (≈25%) | [document_sequence_allocator.dart:110-113](<lib/data/database/document_sequence_allocator.dart#L110-L113>)، [accounting_tables.dart:49](<lib/data/database/tables/accounting_tables.dart#L49>) [قرأته] | مسح كامل لـ`journal_entries`، وصفوفه عريضة (الوصف يحمل `[HASH:…]`، [accounting_dao_writes.dart:613](<lib/data/database/daos/accounting_dao_writes.dart#L613>)). يتكرّر لكل قيد في كل العمليات |
| 3 | **C: `invoiceNumberInUse`** (≈17%) | [database_numbering.dart:199-205](<lib/data/database/database_numbering.dart#L199-L205>)، [invoice_number_unique_index.dart:128-145](<lib/data/database/migrations/invoice_number_unique_index.dart#L128-L145>)، [database_startup.dart:1766](<lib/data/database/database_startup.dart#L1766>) [قرأته] | مسح كامل لـ`sales_invoices` (نحو 60 عموداً) ما لم يوجد الفهرس الجزئي. **يتوقّف على حالة القاعدة: أكِّده بـ`sqlite_master`** |
| 4 | **D: `MAX(order_number)`** (≈17%) | [sales_dao.dart:950-955](<lib/data/database/daos/sales_dao.dart#L950-L955>) [قرأته] | مسح كامل ثانٍ لـ`sales_invoices`. وعلى PG يقع تحت `pg_advisory_xact_lock` (:923-926)، فيسلسل كل البيع |
| 5 | حدود النسخة التجريبية (إنتاج فقط) | `enforceTrialLimit` ([sales_mutations_dao.dart:108](<lib/data/database/daos/sales_mutations_dao.dart#L108>)) ← `COUNT(*)` على `journal_entries` و`sales_invoices` و`purchase_invoices` [قارئ: trial_usage_dao.dart:11-31] | غائب عن المولّد، لكنه O(N) لكل بيعة في نسخ التجربة المسلَّمة |
| 6 | (خادم فقط) `resolveServerInvoiceNumber` | [server_invoice_number.dart:38-40](<lib/services/api/server_invoice_number.dart#L38-L40>) [قرأته] | يحمّل **كل صفوف** الفواتير ذات البادئة بكامل أعمدتها إلى Dart في كل بيعة واردة |

**الركبة عند نحو 10 آلاف [استنتاج]:** A وB وC وD معاً تقرأ في كل بيعة ما يقارب حجم `sales_invoices` ×2، و`journal_entries` ×2، والجزء الساخن من `journal_entry_lines`. ما دام المجموع دون 16MB تبقى الصفحات في الذاكرة ويكون النمو بطيئاً (CPU فقط). فوقه يطرد المسحُ المتتابع صفحاته قبل إعادة استعمالها، فيتحوّل كل وصول إلى قراءة مع فكّ تشفير. هذا يفسّر تضاعف الميل نحو 30 مرة. القياس Q4 في §4 يتحقّق من أحجام الجداول عند الركبة.

---

## 4. قياس حاسم بلا Flutter

### 4.1 تجهيز (يشغّله القائد)

- تأكّد أولاً أن مولّد l2 لا يكتب الآن: لا عملية `flutter test` لـ`generate_synthetic_db_test`. `inspect_readonly` ينسخ الملف مع `-wal` و`-shm` إلى مجلد مؤقت ([inspect_readonly.dart:44-52](<tool/owner_db/inspect_readonly.dart#L44-L52>))، وأي كتابة جارية قد تُفسد النسخة. يحتاج نحو 140MB مساحة حرة.
- المفتاح يؤخذ بالطريقة نفسها التي يستعملها [generate_synthetic_db.ps1:59-62](<tool/synthetic_db/generate_synthetic_db.ps1#L59-L62>):

```powershell
$sec = Get-Content -Raw -LiteralPath D:\qa\synthetic_db\l2\support\secure_storage.json | ConvertFrom-Json
$env:QA_SQLCIPHER_KEY = 'raw:' + $sec.'db_key_v2__picpos_unified.db'
& D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\inspect_readonly.ps1 `
    -DbFile D:\qa\synthetic_db\l2\picpos_unified.db -SqlFile D:\qa\sql\sale_scaling_a.sql
Remove-Item Env:\QA_SQLCIPHER_KEY
```

- الأداة ترفض أي استعلام لا يبدأ بـ`select` أو `with` ([inspect_readonly.dart:38-43](<tool/owner_db/inspect_readonly.dart#L38-L43>)). الملف أدناه يعمل **اليوم بلا تعديل**. الاستعلامات يفصلها سطر فارغ. الخطأ يُطبع ولا يوقف الباقي (:63).

### 4.2 ملف `D:\qa\sql\sale_scaling_a.sql`: حقائق بلا تعديل أدوات

```sql
SELECT tbl_name, name, sql FROM sqlite_master WHERE type = 'index' AND tbl_name IN ('sales_invoices','journal_entries','journal_entry_lines','purchase_invoices') ORDER BY tbl_name, name

SELECT (SELECT COUNT(*) FROM sales_invoices) AS si, (SELECT COUNT(*) FROM journal_entries) AS je, (SELECT COUNT(*) FROM journal_entry_lines) AS jel, (SELECT COUNT(*) FROM stock_movements) AS sm, (SELECT COUNT(*) FROM safe_transactions) AS st

SELECT * FROM pragma_page_size(), pragma_page_count()

SELECT name, COUNT(*) AS pages, SUM(pgsize) AS bytes FROM dbstat GROUP BY name ORDER BY bytes DESC LIMIT 30

SELECT jel.account_id, a.code, COUNT(*) AS n FROM journal_entry_lines jel JOIN accounts a ON a.id = jel.account_id GROUP BY jel.account_id ORDER BY n DESC LIMIT 12

SELECT key, value FROM settings WHERE key IN ('enforce_unique_invoice_numbers','pos_total_rounding','zero_cost_policy')
```

قراءة النتائج:

- Q1 يحسم C: إن لم يظهر `uq_sales_invoices_number_live` فـC مسح كامل مؤكَّد. ويؤكّد غياب أي فهرس على `entry_number` و`created_at` و`order_number`.
- Q4 قد يفشل بـ`no such table: dbstat` إن لم يُبنَ SQLCipher بـ`SQLITE_ENABLE_DBSTAT_VTAB`. حينها يكفي Q2 مع Q3 للتقدير.
- Q5 يعطي N الفعلي الذي يقرؤه A في كل بيعة: مجموع `n` لأعلى 5–6 حسابات.

### 4.3 EXPLAIN QUERY PLAN: يحتاج سماحاً من سطر واحد

اقتراح للقائد: أن يقبل [inspect_readonly.dart:40](<tool/owner_db/inspect_readonly.dart#L40>) بادئة `explain query plan` أيضاً. هذا آمن لأن الاتصال `query_only = ON` ([owner_db_key.dart:158](<tool/owner_db/owner_db_key.dart#L158>)). البديل أداة شقيقة `tool/perf/explain_sale_queries.dart` تعيد استعمال `openOwnerDb`، وتطبع الخطة، وتقيس متوسط 10 تكرارات لكل استعلام بـ`Stopwatch`. بعدها يُشغَّل الملف `sale_scaling_b.sql`. القيم الحرفية تكفي للخطة، وقيمة `created_at` بالثواني لأن drift يخزّن التاريخ عدداً صحيحاً افتراضياً (لا `store_date_time_values_as_text` في `build.yaml`):

```sql
explain query plan SELECT jel.account_id, COALESCE(SUM(jel.debit),0.0) - COALESCE(SUM(jel.credit),0.0) FROM journal_entry_lines jel INNER JOIN journal_entries je ON je.id = jel.entry_id WHERE jel.account_id IN (1,2,3,4,5) AND je.is_posted = 1 AND je.is_deleted = 0 GROUP BY jel.account_id

explain query plan SELECT 1 AS x FROM journal_entries WHERE entry_number = 'JE-2025-99999' LIMIT 1

explain query plan SELECT 1 AS x FROM sales_invoices WHERE invoice_number = 'SINV-99999999' AND NOT is_deleted AND deleted_at IS NULL AND sale_type <> 'return' LIMIT 1

explain query plan SELECT MAX(order_number) FROM sales_invoices WHERE created_at >= 1756000000

explain query plan SELECT * FROM journal_entries WHERE reference_type = 'sales_invoice' AND reference_id = 1 AND is_auto_posted = 1 LIMIT 1

explain query plan SELECT * FROM journal_entries WHERE id < 999999999 ORDER BY id DESC LIMIT 1

explain query plan SELECT * FROM sales_invoices WHERE invoice_number LIKE 'BR-T7-POS-%'

explain query plan SELECT COALESCE(SUM(quantity * unit_cost), 0) FROM stock_movements WHERE product_id = 1 AND deleted_at IS NULL
```

المتوقّع [استنتاج]:

- B وC وD والسطر السابع (`LIKE`) تُظهر `SCAN journal_entries` أو `SCAN sales_invoices`.
- الخامس والسادس والثامن تُظهر `SEARCH … USING INDEX` أو `INTEGER PRIMARY KEY`.
- الأول (A) يُظهر `SEARCH jel USING INDEX idx_journal_entry_lines_composite (account_id=?)`، أي أن **الخطة لا تكشفه**. حجمه يُقاس بـQ5 وبالزمن.

### 4.4 قياس زمني بلا أي تعديل (تقريبي)

تُكرَّر كل جملة SELECT مرشّحة (الصيغ أعلاه بلا `explain query plan`) 20 مرة في ملف واحد، مع ملف أساس فيه `SELECT 1` ×20. يُقاس كل ملف بـ`Measure-Command { … inspect_readonly.ps1 … }`. عندها (زمن الملف − زمن الأساس) ÷ 20 يقرّب كلفة الاستعلام الواحد. ذاكرة صفحات اتصال الأداة هي الافتراضية (نحو 2MB)، فالقياس يحاكي حالة ما بعد الركبة، وهذا مقصود.

### 4.5 اختبار انحدار يفشل أولاً

مقترح بلا تنفيذ، يُشغَّل بوسم `perf` عبر [run_perf.dart](<tool/perf/run_perf.dart>):

1. **اختبار حتمي (البوابة الأساسية، بلا ضوضاء):** `test/perf/sale_query_plan_guard_test.dart`.
   - قاعدة مؤقتة صغيرة (عشرات الفواتير تكفي) ومنسّق حقيقي، يُبنى `AccountingService` عبر `ProviderContainer` كما في `sd_world.dart:68-81` [قارئ].
   - تُلفّ وحدة التنفيذ بـ`QueryInterceptor` من drift (الإصدار 2.32.1 في [pubspec.yaml:37](<pubspec.yaml#L37>) يدعمه)، فتُسجَّل كل جمل SELECT في بيعة نقدية واحدة وأخرى آجلة.
   - لكل جملة يُنفَّذ `EXPLAIN QUERY PLAN` بنمط [erp_load_bench_test.dart:535-554](<test/perf/erp_load_bench_test.dart#L535-L554>). **يفشل** إن ظهر `SCAN sales_invoices|journal_entries|journal_entry_lines|stock_movements|safe_transactions` بلا `USING (COVERING )?INDEX`.
   - **ويفشل كذلك** إن ظهرت جملة تجميع على `journal_entry_lines` لا تتقيّد بـ`entry_id = ?`. هذا يكشف A، الذي لا تكشفه الخطة.
   - اليوم يفشل على A وB وD، وعلى C ما دام الإعداد مطفأً.
2. **اختبار زمني (بالنسبة المطلوبة 2×):** `test/perf/sale_scaling_regression_test.dart`.
   - بذر جماعي بـCTE كما في [erp_load_bench_test.dart](<test/perf/erp_load_bench_test.dart>) (:173-358 [قارئ]). يُبذر 2000 فاتورة، ولكل فاتورة قيد بـ5 سطور على **الحسابات المربوطة الفعلية**: المبيعات والضريبة والتكلفة والمخزون والنقدية. يُضبط `document_sequences` لـ`SINV` و`JE-YYYY` على التالي، وتُملأ `created_at` و`order_number`.
   - يُقاس الوسيط لـ25 بيعة عبر `completeSalesTransaction` بعد 5 بيعات إحماء. ثم يُبذر 8000 أخرى ويُقاس مجدداً.
   - يفشل إن كان وسيط 10k ÷ وسيط 2k > 2.0.
   - **ضبط الضوضاء:** عملية واحدة وملف واحد، `PRAGMA cache_size=-2000` مصرَّح به في الاختبار لنقل الركبة إلى ما دون 10k (وإلا فالنسبة قبل الركبة ≈ 1.5 في السجل ولن يفشل). عند الفشل تُعاد محاولة واحدة ويؤخذ الأدنى من الوسيطين. يُستبعد من البوابة الافتراضية. يُطبع أيضاً الميل (مللي ث لكل ألف فاتورة) عند 2k و4k و6k و8k و10k للتتبّع.
   - تحذير: البذر الجماعي قد لا يحاكي كل ما يقرؤه المنسّق. البذر عبر المنسّق نفسه أوفى (≈ 80 مللي ث للفاتورة، أي ≈ 13 دقيقة لـ10k).

---

## 5. الإصلاحات المقترحة

لا تغيير أعمدة، ولا build_runner. الفهارس الثلاثة تُضاف بـ`CREATE INDEX IF NOT EXISTS` في **المرحلة الحاجبة** بجوار `idx_stock_movements_returns_lookup` ([database_startup.dart:1743-1751](<lib/data/database/database_startup.dart#L1743-L1751>)). تلك المرحلة تعمل على المحرّكين وعلى القواعد الجديدة، **لا** في المرحلة المؤجَّلة. إنشاء الفهرس عند أول إقلاع على 40k صف يستغرق أقل من ثانية [استنتاج].

| الإصلاح | يعالج | خطر على الأرقام المالية | ملاحظات |
|---|---|---|---|
| **F-B** `CREATE INDEX IF NOT EXISTS idx_journal_entries_entry_number ON journal_entries(entry_number)` (غير فريد عمداً، فقد توجد تكرارات قديمة) | B | **لا شيء**: يغيّر الخطة فقط، ونتيجة `documentNumberExists` كما هي | المسح يصير O(log N) |
| **F-C** `CREATE INDEX IF NOT EXISTS idx_sales_invoices_invoice_number ON sales_invoices(invoice_number)`، والمثل لـ`purchase_invoices(invoice_number)` | C (ويخدم المساواة في F-E) | **لا شيء**، وهو مستقل عن الفهرس الفريد المشروط فلا يمسّ قرار التفرّد | يمكن أن يبقى `uq_*` كما هو |
| **F-D** `CREATE INDEX IF NOT EXISTS idx_sales_invoices_created_order ON sales_invoices(created_at, order_number)` | D | **لا شيء**: `MAX` نفسه، لكن على صفوف الوردية فقط | على PG يقصر زمن القفل الاستشاري جداً |
| **F-E** (خادم) في `resolveServerInvoiceNumber` يُفحص `invoice_number = desired` أولاً بالفهرس، ولا يُحسب `MAX` بالبادئة إلا عند التصادم (نادر). أو تُختار عمودان فقط بدل الصف كاملاً | الصف 6 | **لا شيء**: الدالة لا تستعمل `max` إلا حين `taken` ([server_invoice_number.dart:49-51](<lib/services/api/server_invoice_number.dart#L49-L51>))، فالنتيجة متطابقة | تغيير كود صغير |
| **F-A** في [accounting_dao_writes.dart:560-592](<lib/data/database/daos/accounting_dao_writes.dart#L560-L592>) يُستبدل الـSUM التاريخي بـ`UPDATE accounts SET balance = balance + ? WHERE id = ?`، حيث القيمة Σ(debit−credit) لسطور **هذا القيد** على الحساب، وتُحسب في Dart من `roundedLines` | A (الأثقل) | **الوحيد ذو الخطر**، انظر أدناه | O(سطور القيد) |
| F-T (إنتاج تجريبي) تخزين مؤقت لعدّادات `trialUsage` داخل العملية، تُزاد مع كل إنشاء، أو `COUNT` محدود بـ`LIMIT حد+1` | الصف 5 | لا أثر مالي | ثانوي |

### مخاطر F-A وضوابطها

1. **فقدان «الشفاء الذاتي».** اليوم كل ترحيل يعيد كتابة الرصيد المطلق، فيصحّح ضمناً أي انحراف سبّبه مسار آخر. يوجد كتّاب آخرون يكتبون الرصيد المطلق ويبقون كما هم:
   - [accounting_dao_writes.dart:902](<lib/data/database/daos/accounting_dao_writes.dart#L902>) و:938 و:1807
   - [drift_accounting_repository.dart:770](<lib/data/repositories/drift_accounting_repository.dart#L770>)
   - [journal_sync_strategy.dart:349-367](<lib/services/sync/strategies/journal_sync_strategy.dart#L349-L367>)
   - [party_coa_repair_dao.dart:311](<lib/data/database/daos/party_coa_repair_dao.dart#L311>)
   - [purchase_payments_dao.dart:67](<lib/data/database/daos/purchase_payments_dao.dart#L67>)

   مع التحديث التراكمي، أي مسار يغيّر السطور أو `is_posted`/`is_deleted` **بلا** تحديث سيترك انحرافاً دائماً. المطلوب قبل الدمج: جرد كل كاتب لـ`journal_entry_lines` و`is_posted` و`is_deleted`، والتأكّد أن كلاً منها يعيد الحساب أو يطبّق الفرق.
2. **حارس:** `BalanceReconciliationService.reconcile(autoCorrect: true)` موجود ومصمَّم للخلفية ([balance_reconciliation_service.dart:42-58](<lib/services/balance_reconciliation_service.dart#L42-L58>)). يُشغَّل عند إغلاق الوردية أو ليلاً أو في المرحلة المؤجّلة، ويسجّل أي تصحيح كعيب لا كأمر صامت.
3. **دقة الفاصلة العائمة:** مجموع الفروق قد يختلف عن `SUM` التاريخي في آخر خانة ثنائية (~1e-10)، دون أي فرق عند 3 خانات عشرية. يجب الاتفاق على معيار «لا يتغيّر رقم مالي» بأنه التساوي عند `AppConstants.decimalPlaces`، أو تخزين `ROUND(balance + ?, 3)`. **اختبار تكافؤ إلزامي:** تسلسلات عشوائية من ترحيل وعكس وحذف وتعديل، يُقارَن فيها الرصيد التراكمي بالـSUM الكامل، ثم INV-07 («رصيد الحساب المخزَّن = مجموع قيوده»، [synthetic_db_howto.md:54](<.agents/qa/synthetic_db_howto.md>)) على قاعدة m2 أو l2 بعد التوليد.
4. **PG:** `balance = balance + ?` ذرّي بقفل الصف، وهو أسلم من الحساب ثم الكتابة الحاليين تحت التزامن.
5. بديل أقل كسباً بلا خطر: فهرس مغطٍّ `journal_entry_lines(account_id, entry_id, debit, credit)` يلغي قراءة صفوف `jel` لكنه يُبقي O(N). لا يُنصح به إلا كخطوة مؤقتة.

**الترتيب المقترح:** F-B وF-C وF-D أولاً (بلا خطر، ويُتوقَّع أن تزيل جزءاً كبيراً من الركبة لأنها تزيل ثلاث قراءات كاملة). ثم يُعاد قياس l2 ويُقرَّر حجم الحاجة إلى F-A.

---

## 6. هل المشكلة نفسها في المسارات الأخرى؟

| المسار | A | B | C | D | أخرى | الدليل |
|---|---|---|---|---|---|---|
| **الخادم `api_sales_handler`** (SQLite أو PG) | ✔ (عبر `autoPostCashSale` لأن `deferAutoPost` افتراضيه false) | ✔ | ✘ (الرقم يصل من العميل) | ✔، وعلى PG تحت قفل استشاري يسلسل كل الأجهزة | ✔ F-E: تحميل كل فواتير البادئة | [api_sales_handler.dart:287-297](<lib/services/api/api_sales_handler.dart#L287-L297>)، [sales_mutations_dao.dart:620-671](<lib/data/database/daos/sales_mutations_dao.dart#L620-L671>)، [sales_dao.dart:923-926](<lib/data/database/daos/sales_dao.dart#L923-L926>)، [server_invoice_number.dart:38-40](<lib/services/api/server_invoice_number.dart#L38-L40>) [قرأته] |
| **الهاتف / العميل** (وضع العميل) | ✘ محلياً (القيد على الخادم) | ✘ محلياً | ✔ على الذاكرة المحلية (`generateInvoiceNumber('Receipt')` ثم فحص `POS`) | ✘ (`insertSalesInvoiceWithoutStock`) | كل كلفة الخادم في العمود السابق تُدفع على الخادم | [orchestrator:950-954](<lib/data/repositories/sales_transaction_orchestrator.dart#L950-L954>)، [:1173](<lib/data/repositories/sales_transaction_orchestrator.dart#L1173>) [قرأته] |
| **مستندات الحقل السحابية** | كالمستقل | ✔ | ✔ | ✔ | — | [cloud_document_poster.dart:172](<lib/services/cloud_sync/cloud_document_poster.dart#L172>) |
| **الشراء** | ✔ (`generatePurchaseAccountingEntry` ثم `createJournalEntry`) | ✔ | ✔ لكن على `purchase_invoices` الأصغر (`PINV`) | ✘ | في التعديل والإلغاء والمرتجع `recalculateProductWAC` = O(حركات الصنف) | [journal_entry_factory.dart:638](<lib/services/journal_entry_factory.dart#L638>)، [invoice_number_unique_index.dart:136-138](<lib/data/database/migrations/invoice_number_unique_index.dart#L136-L138>). السجل يُظهر ≈0.18 ث ثم ≈0.48 ث لفاتورة الشراء |
| **مرتجع البيع** | ✔ (`autoPostSalesReturn`) | ✔ | ✘ (`SRET` يعيد false) | ✔ (المرتجع السريع يمرّ بالـDAO نفسه) | — | [sales_mutations_dao.dart:137](<lib/data/database/daos/sales_mutations_dao.dart#L137>)، :648، [invoice_number_unique_index.dart:139-140](<lib/data/database/migrations/invoice_number_unique_index.dart#L139-L140>) |
| **السندات والخزينة والإلغاء** | ✔ | ✔ | ✘ | ✘ | — | كل قيد يمرّ بـ`createJournalEntry` |
| **التقارير** | ليست جزءاً من حفظ البيعة. شجرة الحسابات تقرأ `accounts.balance` المخزَّن (O(1)). كشوف الأستاذ وميزان المراجعة تجمع السطور بطبيعتها، وهذا خارج النطاق | | | | | — |
| **سحب المزامنة** [استنتاج] | `_recalculateAccountBalance` لكل حساب في كل قيد مسحوب، فقد يصير O(N²) عند مزامنة مرآة أولى | | | | | [journal_sync_strategy.dart:35](<lib/services/sync/strategies/journal_sync_strategy.dart#L35>)، :343، :349-367 (رأيت مواضع الاستدعاء بالبحث ولم أقرأ الدالة كاملة) |

---

## 7. حدود هذا التحليل والخطوة التالية

- لم يُشغَّل أي قياس. ترتيب الحصص في §3 وتفسير الركبة استنتاجيان.
- وجود `uq_sales_invoices_number_live` في l2 غير محسوم (C). Q1 يحسمه.
- لم أُعِد قراءة بنود [قارئ] كلها: `adjustStock` التفصيلي، الولاء، الورديات، triggers، `trial_usage_dao`، `party_balances_dao`، `treasury_dao`.
- **أصغر خطوة مفيدة:** تشغيل `sale_scaling_a.sql` (§4.2) على l2 الآن بلا أي تعديل. ثم إضافة سماح `explain query plan` وتشغيل `sale_scaling_b.sql`. ثم تطبيق F-B وF-C وF-D مع الاختبار الحتمي §4.5-1، وإعادة توليد medium أو large لمقارنة الميل.


---

## 8. القياس (نُفِّذ 2026-11-22 على نسخة `D:\qa\synthetic_db\l2_probe`؛ الأصل `l2` لم يُمَس)

> كل ما في هذا القسم **مقاس** إلا ما وُسم «استنتاج». المفتاح لم يُطبع (يُقرأ من `support\secure_storage.json` للنسخة ويمرّ بمتغير `QA_SQLCIPHER_KEY` في الجلسة فقط). الأدوات: `tool/owner_db/inspect_readonly.ps1` (صار يقبل بادئة `explain query plan`، اختبار `test/tool/inspect_readonly_query_filter_test.dart`) و`tool/perf/sale_latency_probe.ps1`. ملفا الاستعلام: `D:\qa\sql\sale_scaling_a.sql` و`sale_scaling_b.sql`؛ المخرجات: `D:\qa\logs\explain_before.txt`، `explain_after.txt`، `inspect_after_a.txt`.

### 8.1 الأحجام (النسخة، قبل أي فهرس جديد)

| الجدول | الصفوف | الحجم على القرص |
|---|---|---|
| `sales_invoices` | 16,530 | 4.7 MB (1,161 صفحة) |
| `journal_entries` | 32,477 | 9.9 MB (2,427 صفحة) |
| `journal_entry_lines` | 131,768 | 10.2 MB (2,502 صفحة) |
| `stock_movements` | 126,287 | 21.3 MB |
| `safe_transactions` | 26,985 | 4.9 MB |
| الملف كله | حجم الصفحة 4096 × 35,675 صفحة | ≈ 139 MB |

سطور الحسابات الساخنة في `journal_entry_lines` (هي ما يقرؤه A في كل بيعة): `1136` = 18,668، `5211` = 17,087، `4121` = 16,630، `2121` = 16,612، ثم `2136` = 6,847، `111-00001` = 6,840، `4213` = 6,699. مجموع أعلى خمسة حسابات (التي استعملها القياس أدناه) = **75,844 سطراً ≈ 58% من الجدول**.

حقائق C: لا يوجد `uq_sales_invoices_number_live` في النسخة، والإعداد `enforce_unique_invoice_numbers` غير موجود في `settings` ⇒ كان `invoiceNumberInUse` مسحاً كاملاً (مؤكَّد بالخطة أدناه). فهارس `journal_entries` و`sales_invoices` القائمة لا تشمل `entry_number` ولا `invoice_number` ولا `created_at` ولا `order_number`.

### 8.2 EXPLAIN QUERY PLAN قبل الفهارس وبعدها

«قبل» = `l2_probe` كما هي. «بعد» = نسخة منها فُتحت بالإقلاع الجديد (أُنشئت الفهارس الخام الثلاثة) ثم أُجري عليها 100 بيعة؛ والخطة لا تتأثر بالبيعات.

| الاستعلام | قبل | بعد |
|---|---|---|
| A: SUM الرصيد (`journal_entry_lines` ⨝ `journal_entries` بحسابات محدّدة) | `SEARCH jel USING INDEX idx_journal_entry_lines_account (account_id=?)` + `SEARCH je USING INTEGER PRIMARY KEY` | **لم يتغيّر** (ولا يكشفه الـEXPLAIN، انظر 8.4) |
| B: `journal_entries WHERE entry_number = ?` | **`SCAN journal_entries`** | `SEARCH journal_entries USING COVERING INDEX idx_journal_entries_entry_number (entry_number=?)` |
| C: `sales_invoices WHERE invoice_number = ? AND …` | **`SCAN sales_invoices`** | `SEARCH sales_invoices USING INDEX idx_sales_invoices_invoice_number (invoice_number=?)` |
| D: `MAX(order_number) WHERE created_at >= ?` | `SEARCH sales_invoices` (نص الخطة بلا اسم فهرس في بناء SQLCipher هذا؛ لم أفسّره، والزمن المقاس في 8.4 يؤكد أنه مسح فعلي: 4.0 مللي ث) | `SEARCH sales_invoices USING COVERING INDEX idx_sales_invoices_created_order (created_at>?)` |
| `journal_entries` بـ`reference_type, reference_id` (سطر e) | `SEARCH … USING INDEX idx_journal_entries_reference` | كما هو |
| `sales_invoices WHERE invoice_number LIKE 'BR-T7-POS-%'` (حلقة الخادم القديمة) | `SCAN sales_invoices` | `SCAN sales_invoices` (LIKE غير حساسة لحالة الأحرف فلا يستعمل الفهرس العادي؛ لذلك أُعيدت كتابة حلقة الخادم بالمساواة، §8.5) |

بناء الفهارس على هذه القاعدة (16,530 فاتورة، 32,477 قيداً)، بمتوسط تشغيلين: `idx_journal_entries_entry_number` ≈ 70–95 مللي ث، `idx_sales_invoices_invoice_number` ≈ 36–50 مللي ث، `idx_sales_invoices_created_order` ≈ 12–17 مللي ث؛ **المجموع ≈ 0.12–0.16 ث** (مرة واحدة عند أول إقلاع بعد الترقية، ثم `IF NOT EXISTS` بلا كلفة). زمن `open + startup` كاملاً للنسخة ≈ 2.3–2.4 ث بعد وبقبل الإنشاء (الفرق لا يُرى فوق الضوضاء).

### 8.3 زمن بيعة نقدية واحدة عبر المسار الحقيقي (100 فاتورة لكل تشغيل)

`SalesTransactionOrchestrator.completeSalesTransaction` عبر `issueSale(forceKind:'cash')` على نسخة مؤقتة من `l2_probe` (تُحذف بعد القياس)، في وردية جديدة، على الجهاز نفسه وبقفل Flutter. «قبل» = الإقلاع الجديد ثم إسقاط الفهارس الثلاثة قبل البيع؛ «بعد» = كما أنشأها الإقلاع. تشغيلان لكل حالة (ترتيب الحالتين معكوس في التشغيل الثاني لكشف أثر التسخين).

| التشغيل | متوسط | p50 | p95 | min | max |
|---|---|---|---|---|---|
| قبل #1 | 782.1 ms | 752.2 | 1045.2 | 602.0 | 1305.2 |
| بعد #1 | 704.4 ms | 693.6 | 896.1 | 532.5 | 1178.8 |
| بعد #2 | 696.5 ms | 673.5 | 915.3 | 536.5 | 1181.4 |
| قبل #2 | 769.4 ms | 749.8 | 953.4 | 599.4 | 1326.3 |

⇒ **المتوسط ≈ 776 ms قبل ≈ 700 ms بعد: تحسّن ≈ 76 ms (≈ 10%)**، وp95 من ≈ 1000 إلى ≈ 905 ms. التحسّن ثابت الاتجاه في التشغيلين رغم عكس الترتيب. (الزمن الأعلى من 0.17 ث للفواتير الأولى في السجل الأصلي طبيعي: هذه قاعدة 16.5 ألف فاتورة، وقياس السجل كان 0.78–0.87 ث عند هذا الحجم، متّسق.)

### 8.4 من هو عنق الزجاجة الآن؟ كلفة كل استعلام منفرداً (متوسط 10 تكرارات على النسخة نفسها)

| الاستعلام | قبل الفهارس | بعد الفهارس |
|---|---|---|
| **A** SUM الرصيد لأعلى 5 حسابات | **498.9 ms** | **484.3 ms** |
| B فحص رقم القيد | 3.6 ms | 0.2 ms |
| C فحص رقم الفاتورة | 1.9 ms | 0.2 ms |
| D `MAX(order_number)` | 4.0 ms | 0.2 ms |

**A وحده ≈ 485 ms من ≈ 700 ms (≈ 70%) من زمن البيعة بعد الفهارس.** B وC وD مجتمعة ≈ 10 ms للنداء الواحد قبل الفهارس؛ والفرق الكلي 76 ms يعكس تكرارها (أكثر من قيد/فحص في البيعة الواحدة: البيع + قيود الولاء والتكلفة، إلخ) وأثر ذاكرة الصفحات (المسح الكامل يطرد صفحات A المخزّنة). الخلاصة: **الفهارس الثلاثة تعمل كما صُمّمت ولا خطر فيها، لكنها لا تكفي؛ A تبقى عنق الزجاجة الرئيسي وتنمو خطياً مع `journal_entry_lines`** (استنتاج للنمو؛ القياس أعلاه عند نقطة واحدة، 131 ألف سطر).

### 8.5 ما نُفِّذ في المرحلة 1 (بلا أي أثر مالي)

- `lib/data/database/migrations/hot_indexes.dart` (ملف جديد 2.2KB): `CREATE INDEX IF NOT EXISTS` عادية غير فريدة للفهارس الثلاثة + نقل `idx_stock_movements_returns_lookup` (بنصّه) إليه، تُستدعى من مرحلة الإقلاع **الحاجبة** (`_runStartupPatches`) على المحرّكين، لا تُرمي أي استثناء. لا تغيير في تعريفات Drift ولا `schemaVersion` ولا build_runner.
- `database_startup.dart` **انكمش** (89,352 → 88,812 بايت LF؛ السقف 90,430) لأن كتلة فهرس المرتجعات انتقلت؛ `database.dart` سطر `import` واحد (40,418 → 40,456؛ السقف 40,457 — هامش بايت واحد، لا تُضِف إليه شيئاً قبل نقل مزيد منه).
- فهرس `invoice_number` عادي (لا فريد، ولا جزئي): يخدم `invoiceNumberInUse` سواء وُجد `uq_sales_invoices_number_live` أم لا، ولا يكسر بيانات فيها تكرار. اختبار الاستعلام يتحقق من استعماله.
- `resolveServerInvoiceNumber` (`lib/services/api/server_invoice_number.dart`): مسار ساخن = مساواة مفهرسة بعمود واحد (`global_id`)؛ الحلقة على كل فواتير البادئة لا تعمل إلا عند التصادم الحقيقي وبعمود `invoice_number` وحده. اختبار تكافؤ `test/unit/server_invoice_number_equivalence_test.dart` (نسخة قديمة حرفية مقابل الجديدة: بادئات متعددة، فجوات، حروف صغيرة/كبيرة، `_` في البادئة، ذيل غير رقمي، أصفار بادئة، صفوف محذوفة، `globalId` فارغ، و400 مقارنة عشوائية بذرة ثابتة).
- حارس انحدار حتمي `test/unit/sale_hot_path_query_plan_guard_test.dart`: يلتقط جمل SELECT الفعلية (`QueryInterceptor`) لـ`generateInvoiceNumber` وتخصيص رقم القيد و`getNextDailyOrderNumber` على قاعدة فيها 4000 قيد و4000 فاتورة ويفشل عند أي `SCAN` على `journal_entries`/`sales_invoices`؛ واختبار ثانٍ يُسقط الفهارس ويتحقق أن الحارس **يرى** `SCAN` (إثبات أنه يفشل بغيابها). ملاحظة صدق: لم أُشغّل الحارس على المصدر السابق للفهارس حرفياً، بل أثبتّ قدرته على الفشل بإسقاط الفهارس داخل الاختبار.
- `tool/perf/sale_latency_probe_test.dart` + `.ps1`: أداة 8.3/8.4 (تُتخطّى في أي تشغيل لا يضبط `PROBE_SRC`).

---

## 9. هل تبقى A عنق الزجاجة؟ وخطة معالجتها (لم تُنفَّذ بقرار الجلسة)

**نعم.** بعد الفهارس ≈ 70% من زمن البيعة هو A (≈ 485 مللي ث لخمسة حسابات، يقرأ ≈ 76 ألف سطر)، وهو O(سطور الحسابات الساخنة) أي خطي في عدد الفواتير. استمرار النمو إلى 40 ألف فاتورة يعني ≈ 3× سطور (استنتاج) ⇒ ما يقارب 1.5 ث للبيعة من A وحدها.

### 9.1 جرد كتّاب `journal_entry_lines` وحالة القيد وأرصدة `accounts` (من قراءة الكود؛ قارئ مساعد وقرأتُ أهم مواضعه)

كل إعادة حساب موجودة اليوم **مطلقة** (SUM على السطور المرحَّلة وغير المحذوفة)؛ لا توجد كتابة تراكمية على `accounts.balance`.

| الموضع | الدالة | ماذا يكتب | يعيد حساب الرصيد؟ |
|---|---|---|---|
| accounting_dao_writes.dart:509-591 | `createJournalEntry` | رأس + سطور القيد، ويُرحَّل إن لم يكن مسودة | نعم: SUM مطلق للحسابات الممسوسة (:563-591) ← **موضع A** |
| accounting_dao_writes.dart:~870-906 | إصلاح ترحيل قيود بيع/مرتجع غير مرحَّلة | `is_posted = true` | نعم (SUM مطلق) |
| accounting_dao_writes.dart:~1771-1812 | `approveJournalEntry` | `is_posted = true` | نعم (SUM مطلق) |
| accounting_dao_writes.dart:~1906 | `rejectJournalEntry` | `status='rejected'` (لم يُرحَّل أصلاً) | غير لازم |
| accounting_dao_writes.dart:~919-940 | `_updateAccountBalance` | رصيد مطلق | **كود ميّت** (`unused_element`)، وفلتره يُهمل `is_deleted` |
| accounting_dao_writes.dart:1403 / 1491 | `reverseReturnAccountingEntry` / `reverseJournalEntryById` | قيد معاكس عبر `createJournalEntry` (الأصل لا يُعدَّل) | نعم عبر :563 |
| purchase_payments_dao.dart:47-68 | `_reverseOldPurchaseJournalEntry` | **حذف فعلي** للسطور والرأس عند تعديل فاتورة شراء | نعم (SUM مطلق لكل حساب) |
| party_coa_repair_dao.dart:~287-322 | إعادة ربط سطور الطرف بحساب فرعي | `UPDATE journal_entry_lines SET account_id` | نعم، لكل الحسابات التي لها سطور (إن `linesMoved>0`) |
| journal_sync_strategy.dart:170-214, 341-372 | مزامنة قيود (`_syncSingleEntry`) | رأس وسطور (upsert) | نعم: `_recalculateAccountBalance` لكل حساب في كل قيد (SUM مطلق؛ O(N²) عند أول مزامنة مرآة) |
| delta_pull_journal_soft_delete.dart:16-58 | حذف ناعم لقيد مسحوب | `is_deleted = true` | نعم |
| **delta_pull_service.dart:~1195-1236** | upsert عام + إعادة بناء سطور القيد المسحوبة (`DELETE` ثم `INSERT OR REPLACE`) | سطور وأعلام `is_posted/is_deleted` كما وردت | **لا** — فجوة قائمة (انحراف محتمل اليوم أيضاً) |
| **commercial_papers_dao.dart:~676-690** | إحياء قيد محذوف ناعماً (`is_deleted=false`) | حالة القيد | **لا** — فجوة |
| **data_wipe_service.dart:~298-433** | تفريغ فواتير/قيود | حذف جماعي للسطور والرؤوس | **لا** يعاد حساب الأرصدة في ما قرأتُ — يلزم التحقق |
| balance_reconciliation_service.dart:42-137 | `BalanceReconciliationService.reconcile(autoCorrect)` | كتابة مطلقة للأرصدة | **غير مُجدوَل ولا مستدعى من أي مكان** (مؤكّد بالبحث): التعليق يقول «مصمَّم لمهمة خلفية» لكنها غير موجودة. المستدعى فعلاً: `ReconciliationService` يدوياً من شاشات الخزينة |
| drift_accounting_repository.dart:754-771 | `updateAccountBalance` | كتابة مطلقة بقيمة محسوبة | نفسه (من `ReconciliationService.fixDiscrepancies` فقط) |

### 9.2 الخطة المقترحة (بالترتيب، كل خطوة تُدمج وحدها)

1. **خطوة صفرية بلا خطر (قياس لا تغيير):** فهرس مغطٍّ `journal_entry_lines(account_id, entry_id, debit, credit)`. يلغي قراءة صفوف `jel` ويُبقي O(N)؛ **لم يُقَس** هنا. قد يُنقص A إلى ثلث أو أقل (استنتاج)، لكنه يبقى خطياً. يُقاس بالأداة الجاهزة قبل أي قرار؛ لا يكلّف الذاكرة كثيراً (≈ 131 ألف سطر × ~40 بايت).
2. **التحديث التراكمي في `createJournalEntry` فقط (إن بقيت الحاجة):** عند `shouldPost` يُستبدل SUM بـ`UPDATE accounts SET balance = ROUND(balance + ?, N) WHERE id = ?` حيث القيمة Σ(debit−credit) لسطور هذا القيد على الحساب (تُحسب في Dart من `roundedLines`، N = `AppConstants.decimalPlaces`). باقي الكتّاب (الموافقة، الإصلاح، المزامنة...) تبقى مطلقة فتبقى «شافية ذاتياً» لما تمسّه.
3. **سدّ الفجوات الثلاث قبل الدمج:** `delta_pull_service` (إعادة بناء السطور) و`commercial_papers_dao` (الإحياء) و`data_wipe_service` يجب أن تنادي إعادة الحساب المطلق للحسابات الممسوسة؛ وإلا يتحوّل انحراف الصامت اليوم إلى دائم بعد التراكمي. جرد الكتّاب أعلاه هو القائمة المرجعية، ويُحوَّل إلى **حارس بنيوي** (بحث في المصدر عن كتابة `journalEntryLines` خارج قائمة بيضاء) كي لا يُضاف كاتب جديد بلا إعادة حساب.
4. **حارس تسوية:** جدولة `BalanceReconciliationService.reconcile(autoCorrect: false)` عند إغلاق الوردية وفي المرحلة المؤجلة (O(N) مرة لا لكل بيعة)، وتسجيل أي فرق كعيب (`DiagnosticLogger`)؛ `autoCorrect: true` فقط بعد فترة مراقبة. يُحوَّل INV-07 («الرصيد المخزَّن = مجموع القيود») إلى فحص إقلاع اختياري.
5. **اختبار تكافؤ إلزامي قبل أي دمج:** تسلسلات عشوائية بذرة ثابتة من: ترحيل، مسودة ثم موافقة، عكس، حذف شراء فعلي، إعادة ربط طرف، مزامنة قيد، حذف ناعم وإحياء؛ بعد كل خطوة يُقارَن `accounts.balance` بالـSUM الكامل عند `decimalPlaces` (لا تساوي ثنائي)، ثم يُشغَّل فحص INV-07 على `m2` و`l2` بعد التوليد، وتُقارَن بيعات `sale_latency_probe` قبل/بعد.
6. على PG: `balance = balance + ?` ذرّي بقفل الصف وأسلم من «اقرأ ثم اكتب» الحالي تحت التزامن.

### 9.3 ما لم يُحسم

- لم أقِس الفهرس المغطّي (الخطوة 1)، فتقديره استنتاج.
- نمو A مع الحجم مقاس عند نقطة واحدة (131 ألف سطر)؛ المنحنى الكامل يحتاج قاعدة l2 كاملة (المولّد متوقف).
- لا بيانات هنا عن PG (القياس كله SQLite/SQLCipher).
