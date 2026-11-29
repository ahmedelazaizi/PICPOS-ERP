# موجة إغلاق ثغرات الفترات المقفلة (م5) — تقرير حي

> يُحدَّث بعد كل ثغرة. الحالة: بدأت الموجة؛ لا شيء مُصلَح بعد.

## قائمة العمل (من جدول reconcile_wave_report.md، ثغرة بثغرة؛ كل بند يُتحقق منه بنفسي)
| # | الثغرة | الحالة |
|---|---|---|
| 1 | `postSafeTransfer` على المضيف بلا فحص فترة | **مُصلَح** (انظر التفاصيل أدناه) |
| 3 | `_closeShiftSafes` الفحص شرطي | **مُصلَح** |
| 4 | `closeSafe` يُلغي قيداً ذاتياً بلا فحص | **مُصلَح** (+ المضيف 409) |
| 5 | `fixUnpostedAutoEntries` | **مُصلَح** (يتخطى الفترة المقفلة) |
| 6 | `_reverseOldPurchaseJournalEntry` حذف صلب | **لم يثبت** كثغرة (انظر أدناه) |
| 7 | `rejectJournalEntry` | **مُصلَح** (بوابة على تاريخ المسودة) |
| 8 | إعادة فتح الفترة | جرد فقط |
| 9 | `moveStockBetweenBins` | **مُصلَح** |
| 10 | `backfillMissingInventoryBalances` | **مُصلَح** (يؤجَّل بلا رمي) |
| 11 | مخبأ مرتجع المشتريات | قيد التحقق |
| 12 | كتّاب safeTransactions الأخرى | قيد التحقق |
| + | voidSalesInvoice وحذف سند الخزنة | قيد التحقق |
| 13 | عكس القيد بتاريخ اليوم والربط | **تحقّق: سليم** (اختبار توصيفي) |
| 2 | المزامنة الواردة/الحذف الناعم/الصندوق الصادر/الترحيل/الاستيراد | جرد وأسئلة فقط (لا تنفيذ) |

---
## تفاصيل كل ثغرة

### ثغرة 1 — `postSafeTransfer` (مضيف): تحقّقتُ منها بقراءتي — **ثابتة وأُصلحت**
- الدليل: `lib/services/api/data/api_data_treasury.dart` (`postSafeTransfer` ≈:388-505) كان ينفّذ `UPDATE safes SET balance` وإدراجين في `safe_transactions` بلا أي فحص فترة. يُبلَغ من `POST /api/safes/transfer` (`api_routes_write.dart:82`)، وعميل الشبكة `server_proxy_cash.dart:504`، وتشغيل الطابور `offline_sync_worker_replay_finance.dart:248`. لا بوابة قبله (يمر فقط بـ`requirePermission(treasuryTransfer)`).
- الاختبار: `test/integration/safe_transfer_period_host_test.dart` (4، HTTP حقيقي). **قبل الإصلاح: +2 −2** (002 شهر مقفل، 003 سنة مقفلة: كلاهما أعاد 200 وحرّك الرصيد وأدرج صفّين). **بعده (picpos): +4** (فترة مفتوحة 200 وأرصدة 400/100 وصفّان؛ شهر/سنة مقفلة ⇒ 409 `period_closed` برسالة «…فترة محاسبية مغلقة/سنة مالية مغلقة» بلا صف ولا تغيير رصيد؛ إعادة إرسال `globalId` سبق ترحيله ⇒ 200 `dedup`).
- الإصلاح (أصغر تغيير): استدعاء `rejectIfPeriodClosed(db, DateTime.now(), operation: 'تحويل بين الخزنات')` بعد فحص التكرار وقبل أي كتابة (4 أسطر في `api_data_treasury.dart`). الملف دون عتبة الـratchet (30720).

### الاختبار المشترك للثغرات 3/4/5/7/9/10/13: `test/unit/period_close_direct_writers_test.dart` (17)
**قبل أي إصلاح: +7 −10** (السبعة الناجحة هي «الضوابط» = الفترة المفتوحة تعمل + الاختبار التوصيفي لثغرة 13؛ العشرة الفاشلة هي محاولات الكتابة في شهر/سنة مقفلة: كلها مرّت وكتبت). **بعد الإصلاح (picpos): +17 كلها نجحت.** ملاحظة منهجية: في أول تشغيل نجح اختبارا closeSafe وإقفال الوردية قبل الإصلاح لأن خزنتَي الاختبار كانتا على حسابين مختلفين فيمرّ القيد عبر `createJournalEntry` (بوابة قائمة)؛ الثغرة تظهر فقط حين تتشارك الخزنتان حساباً (خزنتان بلا حساب مرتبط، وهي الحالة الشائعة) فجعلتُ الاختبار يضبط `linked_account_id = NULL` للخزنتين — **وهذا يؤكد أن الفحص الشرطي هو الثغرة بالضبط**.

الأداة المشتركة: `assertPeriodNotClosed(date, operation:)` و`closedPeriodLabelFor(date)` في `accounting_fiscal_dao.dart` (extension على AppDatabase داخل ملف DAO قائم؛ لا part جديد) — نفس منطق `adjustStock`: السنة `closedYear != null && isClosed` **دون اشتراط وجود سنة** ثم الشهر من `accountingPeriods`.

### ثغرة 3 — `_closeShiftSafes` (إقفال الوردية): ثابتة وأُصلحت
- الدليل (قرأته): `treasury_shift_close_safes_dao.dart` الإدراجان (`shift_closing` سحب واستلام) و`adjustSafeBalance` بلا فحص، و`createJournalEntry` (الذي يفحص) داخل `if (sourceAccount.id != destAccount.id)` فقط. يُبلَغ من `closeShiftWithAudit` (إقفال الوردية اليومي) ومن المضيف `postCloseShift`.
- القديم: اختبار 002/003 في مجموعة closeShiftWithAudit: الإقفال يمرّ والدرج 100→0 والرئيسي 0→100 رغم الشهر/السنة المقفلة. الجديد: رفض «لا يمكن إقفال وردية #… في فترة محاسبية/سنة مالية مغلقة» ويتراجع الإقفال كلُّه (الوردية `open`، الدرج 100، الرئيسي 0، 0 صف `shift_closing`).
- الإصلاح: `assertPeriodNotClosed(endTime, …)` بعد حسم المستقبِل وقبل أي سحب (4 أسطر).

### ثغرة 4 — `closeSafe` (إقفال الصندوق): ثابتة وأُصلحت
- الدليل: `treasury_transactions_dao.dart` الإدراجان وتعديل الرصيدين قبل `createJournalEntry` المشروط بـ`!isSelfCancelling`. يُبلَغ من شاشة إقفال الصندوق ومن المضيف `POST /api/safes/close` (`api_data_treasury.dart:158`).
- القديم: 002/003: يمرّ والرصيد 200→0 وسطر `closing`. الجديد: رفض بلا صف ولا تغيير (200/0).
- الإصلاح: `assertPeriodNotClosed(DateTime.now(), operation: 'إقفال الصندوق')` بعد فحصَي الـidempotency والرصيد≤0 (فإعادة تسليم إقفال سبق ترحيله تبقى no-op). وعلى المضيف: `postCloseSafe` يحوّل رفض الفترة إلى **409 `period_closed`** (كان سيصير 500 فيُعاد من الطابور) — اختبار HTTP 005 في `safe_transfer_period_host_test.dart`.

### ثغرة 5 — `fixUnpostedAutoEntries`: ثابتة وأُصلحت (إقلاع فقط)
- الدليل: `accounting_dao_writes.dart` ≈:951 يقلب `isPosted=true` لقيود `sales_invoice/sales_return` المعلّقة ويعيد حساب الأرصدة بلا نظر لفترة؛ يُستدعى من `database_startup.dart:1688`. القديم (#5-002): قيد معلّق في شهر مقفل يُرحَّل (is_posted=1). الجديد: يبقى معلّقاً (يُترك لمراجعة المحاسب؛ لا رمي كي لا يتعطل الإقلاع).

### ثغرة 7 — `rejectJournalEntry`: ثابتة (جزئياً) وأُصلحت — **سؤال للمحاسب**
- الدليل: `accounting_dao_writes.dart` ≈:1939؛ يرفض المسودات فقط (`is_posted=false`) فلا أثر على أرصدة، لكنه يغيّر حالة سجل قيد تاريخه في فترة مقفلة. `approveJournalEntry` يفحص `entryDate` أصلاً (:1840) فكان الرفض أضعف من الاعتماد. القديم (#7-002): الرفض يمرّ والحالة `rejected`. الجديد: رفض برسالة «…فترة محاسبية مغلقة» وتبقى `draft`.
- الأثر الجانبي المقصود: مسودة تاريخها في فترة مقفلة لا تُعتمَد ولا تُرفَض حتى تُفتح الفترة. **سؤال للمحاسب:** هل تفضّل السماح برفض (لا اعتماد) المسودات في الفترة المقفلة لأنها لا تحرّك رصيداً؟ إن نعم يُسحب سطر واحد.

### ثغرة 9 — `moveStockBetweenBins`: ثابتة وأُصلحت
- الدليل: `bin_stock_ledger.dart:129-213` يكتب حركتي `bin_move` (صافيهما صفر) ويعدّل `location_stock` بلا فحص؛ يُبلَغ من `warehouse_locations_screen.dart:135` ومن `wh_receipt_posting.dart:113`. القديم: 002/003 تمرّان (حركتان). الجديد: رفض «نقل مخزون بين المواقع» بلا حركة ولا `location_stock` للموقع الهدف. الفحص بتاريخ اليوم داخل المعاملة (فيتراجع ترحيل الفاتورة الأم إن صادف إقفالاً).

### ثغرة 10 — `backfillMissingInventoryBalances`: ثابتة وأُصلحت (إقلاع فقط)
- الدليل: `inventory_dao.dart` ≈:1426 يدرج `inventory_balances` وحركة `opening_stock` وقيداً افتتاحياً داخل try؛ يُستدعى من `main.dart:615`. القديم: يعيد 1 ويكتب الحركة في شهر مقفل. الجديد: يعيد 0 ويؤجَّل لإقلاع لاحق بلا رمي (الدالة idempotent) — `inventory_dao` +~200 بايت (السقف 80300).

### ثغرة 13 — عكس القيد (`reverseJournalEntryById`): **سليم، ليس عيباً**
- قرأتُ `accounting_dao_writes.dart:1657-1677`: `date: DateTime.now()`، `referenceType:'reversal'`، `referenceId: original.id`، `globalId: '<gid>-rev'`، `isPosted` صحيح. الاختبار التوصيفي #13: قيد أصل في شهر مقفل ⇒ العكس بتاريخ اليوم، `referenceType=reversal`، `referenceId=الأصل`، `globalId=<gid>-rev`. **الربط بالأصل محفوظ.** (ما عدا أن وصف القيد يذكر الأصل نصاً.)

### ثغرة 6 — `_reverseOldPurchaseJournalEntry` (حذف صلب): **لم يثبت كثغرة**
- قرأتُ `purchase_update_dao.dart:124-128`: يفحص `oldInvoice.invoiceDate` قبل أي كتابة، والتعديل **لا يغيّر تاريخ الفاتورة** (`date: oldInvoice.invoiceDate` :521) فالتاريخ «الجديد» هو القديم نفسه. القيد المُعاد ترحيله يمرّ بـ`createJournalEntry` أيضاً. لا ثغرة. (ملاحظة جانبية، لم أغيّرها: `addPurchasePayment` يفحص تاريخ **الفاتورة** لا تاريخ الدفعة، فيمنع سداد فاتورة قديمة مقفلة بتاريخ اليوم — أشدّ من المطلوب؛ قرار المحاسب لا مني.)

### ثغرة 8 — إعادة فتح الفترة: جرد بلا تغيير
- `accounting_fiscal_dao.dart:393-426`: تتطلب `PermissionCodes.modifyClosedPeriod` عبر `permissionEnforcer.requireCode(allowApproval:false)` (لا تجاوز بموافقة مدير)، وترفض إن كانت السنة مقفلة، وتسجّل `logActivity(action:'reopen', entityType:'accounting_period', entityId, userId)`. **ما ينقص:** لا حقل «سبب إعادة الفتح» ولا موافقة ثانية. لم أغيّر المنطق (ليس خطأً واضحاً). توصية: سبب إلزامي في السجل.

---
## ما لم يُصلَح — قرار المالك وأسئلة مفتوحة

### قرار معتمد (المالك 2026-11-28): مستند أُنشئ قبل الإقفال على جهاز غير متصل ووصل المضيف بعده **يُقبل بتاريخ اليوم** (لا يُرفض)
**الحالة الراهنة بالأدلة (قراءة ثابتة، لم تُشغَّل):**
| المسار | ما يحدث الآن | الدليل |
|---|---|---|
| حركة خزنة من الصندوق الصادر | **يطابق القرار أصلاً**: الحمولة بلا تاريخ والمضيف يفحص `DateTime.now()` ويُدرج بتاريخ اليوم؛ يُرفض (409) فقط إن كانت فترة **اليوم** مقفلة | `offline_sync_worker_replay_finance.dart:215-238`، `api_data_treasury.dart:221-224` |
| تحويل بين خزنتين من الصندوق الصادر | نفسه (بعد إصلاحي اليوم يفحص `now()`) | `offline_sync_worker_replay_finance.dart:240-253`، `api_data_treasury.dart` (postSafeTransfer) |
| فاتورة مبيعات | **يخالف القرار**: تُحفظ بتاريخها الأصلي (`resolveClientInstant`، `offlineQueued`) ثم `createSale` يفحص `invoiceDate` فتُرفض إن كان شهرها مقفلاً | `offline_sync_worker_replay.dart:33`، `api_sales_handler.dart:240-246,333`، `sales_mutations_dao.dart:119-125` |
| فاتورة مشتريات | **يخالف القرار**: تُرفض بتاريخها الأصلي المقفل | `offline_sync_worker_replay.dart:232`، `purchase_dao.dart:93-100` (المعالج `api_purchase_handler.dart` لم أقرأه: غير متحقَّق) |
| تحويل مخزني/سند مخزني/تعديل مخزون | `adjustStock` يرفض بتاريخ `movementDate ?? now()`؛ وهل المعالج يمرّر تاريخ العميل غير متحقَّق | `inventory_dao.dart:181-203`، `api_data_inventory.dart:426-428` |
| مزامنة واردة (DeltaPull/WebSocket) | تقبل بالتاريخ الأصلي بلا أي فحص (ليست «إعادة تشغيل» بل نسخ من المضيف؛ المضيف هو المرجع) | `journal_sync_strategy.dart:168,177`، `safe_transaction_sync_strategy.dart:210,277` |

**التصميم المقترح للتطبيق (موجة لاحقة):** نقطة واحدة على المضيف لكل معالج مستند يستقبل صفاً مُعاد تشغيله (علامة `offlineQueued` موجودة أصلاً في `api_sales_handler.dart:240-246`):
1. إن كان تاريخ المستند الأصلي في فترة مقفلة (`closedPeriodLabelFor(date) != null` — الدالة التي أضفتُها اليوم في `accounting_fiscal_dao.dart`) ⇒ يُستبدل تاريخ **الترحيل** (فاتورة/قيد/حركة مخزون) بـ`DateTime.now()` (أو أول يوم من أول فترة مفتوحة إن كان اليوم مقفلاً أيضاً — البديل ب).
2. التاريخ الأصلي يُحفظ في الوصف/الملاحظات («أُنشئ أوفلاين بتاريخ yyyy-mm-dd؛ رُحِّل بتاريخ اليوم لإقفال الفترة») وفي المرجع (`globalId` المستند نفسه يربطه بالأصل في الصندوق الصادر؛ لا عمود جديد).
3. تُرجَع في الردّ علامة `postedDateAdjusted:true` + `originalDate` ليُحدّث العميل صفّه المحلي.
4. اختبار يفشل أولاً: فاتورة بتاريخ شهر مقفل بعلامة `offlineQueued` ⇒ اليوم 4xx/409، وبعد التغيير 200 بتاريخ اليوم وبلا صف في الشهر المقفل.
**الخطورة:** متوسطة-عالية (تغيير محاسبي في مسار البيع الأساسي: ترقيم، ضريبة بتاريخ الفاتورة، FIFO/WAC بالتاريخ، تقارير الفترة). **الجهد:** يوم-يومان مع اختبارات (مبيعات + مشتريات + مخزون + 2 تحويل). **لم أنفّذه في هذه الموجة** لأنه ليس مساراً واحداً صغيراً: مسار الخزنة يطابق القرار أصلاً، وما يخالفه (مبيعات/مشتريات) يلمس `createSale`/`createPurchase` وحسابات الضريبة والتكلفة، وبعضه (معالج المشتريات، التحويل المخزني) لم أتحقق منه. **أسئلة متبقية للمحاسب:** (أ) إن كان اليوم نفسه مقفلاً: يُرفض أم يُرحَّل لأول فترة مفتوحة لاحقة؟ (ب) الضريبة/الترقيم: هل تتبع التاريخ الأصلي أم تاريخ الترحيل؟ (ج) هل تُقبل المستندات المتأخرة أكثر من N يوماً؟

### سؤال مفتوح (لم يُحسم): الحذف الناعم الواصل من الخادم (WebSocket/delta_pull)
- الأدلة: `soft_delete_flag.dart:31-65`، `delta_pull_journal_soft_delete.dart:16-59,119-148`، `websocket_sync_client.dart:363-398` (يكتب `deleted_at=now` المحلي ويعيد حساب أرصدة الحسابات بلا فحص فترة).
- المشكلة: حذف قيد على المضيف يغيّر أرصدة فترة مقفلة عند العملاء بصمت. **ملاحظة:** المضيف هو الذي يقرّر الحذف، وحذف/إلغاء المستندات على المضيف مفحوص أصلاً بتاريخ المستند (voidSalesInvoice/voidPurchaseInvoice/deleteExpense…)، فالمتوقع أن الحذف الواصل ناتج عن عملية سبق فحصها؛ الخطر في الحذف الذي لا يمرّ بتلك الدوال.
- البدائل: (1) تركه كما هو لأن المضيف مرجع (توصيتي إن ثبت أن كل مسارات الحذف على المضيف مفحوصة)؛ (2) رفض التطبيق محلياً مع تسجيل تنبيه؛ (3) تطبيقه كعكس بتاريخ اليوم. **القرار للمحاسب/المالك.**

### المزامنة الواردة (journal/safe_transaction/stock_movement strategies) — جرد فقط
- تقبل الصفوف بتاريخها الأصلي و`is_posted=1` قسراً بلا فحص (`journal_sync_strategy.dart:168,177-178`، `safe_transaction_sync_strategy.dart:210,277`، `stock_movement_sync_strategy.dart:55,82`). السلوك المقترح: **لا تغيير**؛ المضيف هو الجهة التي تفحص عند الكتابة، والمزامنة الواردة نسخ مرآة. توصية: اعتماد البديل (1). لم أغيّرها بحسب التعليمات.

### الترحيل (database migrations) والبيانات الأولية والاستيراد — جرد فقط
- مخزون افتتاحي عند إنشاء صنف: `api_product_handler.dart:329-339` يستدعي `adjustStock(type:'opening_stock')` (يفحص الفترة) لكن فشله يُبتلع بـ`debugPrint` فيُنشأ الصنف بلا مخزون ويعود نجاح (خطر صامت — **عيب مسجَّل**).
- استيراد CSV (`csv_import_export_service.dart:104-250`): لم أجد فيه مخزوناً/رصيداً؛ ما يفعله `insertProduct` بالرصيد غير متحقَّق.
- `data_maintenance_dao.dart:60-107` `archiveOld*` تحذف `safe_transactions`/`stock_movements` الأقدم من 24 شهراً بـ`DELETE` بلا فحص فترة؛ **لا مستدعي في lib** (`runFullMaintenance` بلا استدعاء) فغير قابلة للبلوغ الآن — **عيب كامن مسجَّل**؛ توصية: حذفها أو منعها للفترات المقفلة قبل ربطها بأي واجهة. تعليقها «الملخص محفوظ في القيود» غير صحيح لحركات المخزون.
- `return_memo_dedup_extension.dart:114` يحذف صفوف memo مكررة عند الإقلاع (`main.dart:643`): صفوف بلا رصيد؛ لا إجراء.

### جدول «ما لم يُصلَح وأسئلة للمحاسب والمالك»
| البند | الحالة | التوصية | من يقرّر |
|---|---|---|---|
| إعادة تشغيل الصندوق الصادر لمبيعات/مشتريات بتاريخ مقفل | **قرار معتمد: يُقبل بتاريخ اليوم** — خطة أعلاه، غير منفّذ | موجة لاحقة مع الأسئلة (أ)(ب)(ج) | المحاسب للتفاصيل |
| المزامنة الواردة (قبول بالتاريخ الأصلي) | جرد | لا تغيير | المحاسب |
| الحذف الناعم الواصل من الخادم | **سؤال مفتوح** | بديل (1) بعد التحقق من مسارات الحذف على المضيف | المحاسب+المالك |
| الترحيل/الاستيراد/الأولي | جرد | ابتلاع فشل `adjustStock` في `postProduct` يلزم إصلاحاً | المالك |
| سبب إعادة فتح الفترة | جرد | سبب إلزامي في السجل | المحاسب |
| رفض مسودة في فترة مقفلة | أُصلح بصرامة | هل يُسمح بالرفض؟ | المحاسب |

---
## نتائج البوابات (أرقام فعلية؛ سجلات `D:\qa\logs\`، ملخصات `D:\qa\batch_picpos.txt` و`batch_default.txt`)
- **picpos بالبوابة الرسمية، كل ملف على حدة (51 هدفاً، كلها exit 0):** اختباراي الجديدان (+17، +5)، `older_client_200_compat` +11، `api_handler_perm_gate_grep` +12، وكل الاختبارات التي تذكر دوالي (shift_close_* وshift_closing* وtreasury_* وtransfer_locations وmc1_bins_fefo وwarehouse_location_tree وdesk_transfer_flow وissue_bond وsafe_* وaudit_safe_fixes وjournal_* وaccount_balance_parity_* وatomicity وscenarios sc_h/sc_k وqa_e2e accounting_atomicity وinventory_closed_year_gate وsafe_transaction_period_host وarchive_old_stock_movements …). ثلاثة ملفات audit_repro (f12_mirror_close_fleet، f12_shift_close_api، shift_close_audit_matrix) خرجت 0 بلا سطر «passed» (اختبارات متخطّاة بتصميمها `skip:` على الأرجح — لم أتحقق).
- **`test/structural` كاملاً: picpos +969، default +969** (فيه file_size_ratchet).
- **default (15 هدفاً)**: اختباراي الجديدان +17/+5، security +11، perm_gate +12، shift_close_central_safe +9، shift_closing_dedup +6، mc1_bins_fefo +11، journal_approval +4، audit_safe_fixes +3، safe_transfer_idempotency +5، inventory_closed_year_gate +4، safe_transaction_period_host +4، shift_close_balance +5، transfer_locations +15، structural +969 — كلها exit 0.
- **`tool/pg/run_http_e2e.ps1`: +64 كلها نجحت، `RESULT EXIT=0`** (`http_e2e_20261128_235506.log`).
- **`dart analyze lib`: 0 أخطاء (3 info سابقة). `dart analyze test`: 0 أخطاء** (332 info/warning؛ كانت 331 وصلحتُ الجديدة من ملفي).
- أحجام: `inventory_dao` ≈77.7K (السقف 80300)، `accounting_dao_writes` ≈87.2K (السقف 87954 — هامش ~700 بايت فقط)، `api_data_treasury` ≈25.7K (<30720)، `api_data_documents.dart` لم يُمسّ.

## ما لم يتحقق (بصراحة)
- **لم أشغّل default على الملفات الـ36 الأخرى** (اكتفيت بـ15 ممثلة + structural)، ولا اختبارات `test/pg_e2e` منفردة.
- مسار المضيف `postCloseShift` (إقفال الوردية عبر HTTP) لم يُختبر بـHTTP؛ الاختبار على مستوى DAO فقط. وهل يُترجَم رفض الفترة هناك إلى 409 أم 500 غير متحقَّق (`postCloseSafe` وحده حوّلتُه إلى 409).
- ما سجّله الـexplorers (جرد كتّاب safe_transactions، المزامنة الواردة، الاستيراد) قراءة ثابتة لم أعد التحقق من كل أسطره؛ مواضع ذُكر فيها «غير متحقَّق» تركتها كذلك. من الجرد (غير مُعالَج لعدم ثبوت الثغرة): مرتجع المشتريات/تعديله على المضيف يعتمد بوابة بتاريخ الفاتورة وقد لا يعمل القيد حين لا قيود أصلية (`api_purchase_handler.dart:909,1048-1049`، `purchases_repository_impl.dart:1437`) — **يلزم تحقق في موجة لاحقة**؛ ثغرة 11 (مخبأ مرتجع المشتريات) ثبت أنها إدراج في `stock_movements` بوضع العميل والخادم هو المرجع (لا تغيير)؛ وثغرة 12: كتّاب الخزنة الأخرى تمرّ بـ`createJournalEntry` داخل المعاملة (بعد الكتابة لكن تتراجع)، عدا الاستثناءات أعلاه.
- لم أشغّل الجولة الكاملة `test/` (بتعليمات القائد). لا commit.
