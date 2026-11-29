# تقرير موجة الاسترداد (د) — سند «استرداد عميل» (م7/م11/م12)

> الحالة: **قيد التنفيذ — يُحدَّث تدريجياً.** البداية: commit 9631c0d7.

## 0. ما قُرئ وخلاصة التصميم

- `PartyBalanceBreakdown` (`lib/domain/models/party_balance_breakdown.dart`) **لم يُعدَّل**: المتاح للاسترداد = `max(0, الدائن − غير المحصَّل)` بأعدادٍ صحيحة من الألف؛ حالات غير المحصَّل `kUncollectedChequeStatuses` (pending, in_portfolio, deposited, deposited_for_collection, endorsed, partially_cashed).
- مستوى الشركة: `parties.balance` عمودٌ واحد للشركة، والأوراق بلا تصفية فرع (نفس `getPartyReceivedPapers` في `party_profile_dao.dart:388`).
- **ثلاثة مسارات تكتب سند الصرف وكلها تمرّ بـ`AppDatabase.createPaymentVoucher`:** (أ) المستودع المحلي `TreasuryRepositoryImpl.createPaymentVoucher` (جهاز مستقل/واجهة المضيف)، (ب) `POST /api/vouchers/payment` (`api_voucher_handler.dart`)، (ج) `POST /api/expenses` (`api_data_expenses.dart:129`). لذلك الإنفاذ في **الـDAO** (يغطي الثلاثة) + بوابة صلاحية إضافية بفرع المستند في (ب).
- الفئة الجديدة: `customer_refund` = قيمة نصية في `safe_transactions.category` (لا جدول ولا عمود ولا ترحيل).
- مكان المنطق: ملف جديد `lib/services/customer_refund_service.dart` (extension على `AppDatabase`، مُصدَّر من `permission_enforcer.dart` ليصل أجزاء `database.dart` بلا import جديد فيه).

## 1. ما نُفِّذ بنداً بنداً

### (1) فئة «استرداد عميل»
- `createPaymentVoucher` (`treasury_voucher_dao.dart:326`) كما هو يكتب القيد والرصيد؛ أُضيف له `reason` ونداء البوابة `guardCustomerRefund` (`treasury_voucher_dao.dart` ~:362) في أول المعاملة بعد فحص الفترة، ونداء `refund?.audit(txId)` قبل الإرجاع.
- **القيد المكتوب بالضبط** (حسب `_createVoucherJournalEntry`، مُثبَت باختبار): مدين حساب العميل الفرعي (`parties.account_id`) = المبلغ / دائن حساب الخزنة المختارة (`safes.linked_account_id` أو حساب نوع الخزنة 1111/…) = المبلغ، `reference_type='payment_voucher'`. رصيد العميل `parties.balance += المبلغ` **مرة واحدة** (عميل خالص ⇒ `+(amount+discount)`)، الخزنة `−المبلغ`، صف `safe_transactions` (`transaction_type='payment'`, `category='customer_refund'`)، ويظهر في كشف الحساب مديناً (`entryType='payment'`).
- مثال مقيس: دائن 1000 + شيك غير محصل 400، استرداد 600 ⇒ الرصيد −1000 → −400.000، الخزنة −600.000، قيد من سطرين متوازن.

### (2) الإنفاذ على الخادم/الـDAO
`lib/services/customer_refund_service.dart` (`guardCustomerRefund`):
- **(أ) الصلاحية** `customer_refund` **بفرع المستند** (`operatingBranchId` ثم فرع الخزنة) عبر `userHasPermission(userId, code, branchId:)` في الـDAO (يغطي الجهاز المستقل)، **بلا موافقة بديلة** (لا `approverUserId` ولا `ManagerApprovalLedger` ولا إثبات `X-Approval-Proof`)، ورسالة `permission_denied:customer_refund — …` بنفس شكل `requireCode`. وفي المضيف `api_voucher_handler.dart` (داخل `_post`): `ApiUserCtx.requirePermission(..., documentBranchId: …)` (نفس `_chequeDocumentBranch`) حين `category == 'customer_refund'` فقط، ثم يعيد الـDAO الفحص بلا بديل.
- **(ب) السبب إلزامي** (`reason` غير فارغ بعد القص) ويُكتب في `field_audit_logs` (`entityType='customer_refund'`, `entityId=رقم السند`، حقول `reason`/`amount`/`party_id`، `changeReason=السبب`، `changedBy=المنفِّذ`) بنفس `logBatchFieldChanges` الذي استعمله تصحيح الدفع؛ حقل `amount` يحمل المتاح لحظة الصرف في `oldValue`.
- **(ج) السقف** = `availableForRefund` على مستوى الشركة لحظة التنفيذ (تحت القفل): المبلغ > السقف (بالمليم) ⇒ `CustomerRefundException('refund_exceeds_available')` برسالة عربية: «مبلغ الاسترداد المطلوب 700.000 يتجاوز المتاح للاسترداد 600.000 (الرصيد الدائن 1000.000 ناقص الشيكات غير المحصَّلة 400.000). لا يجوز التجاوز حتى بموافقة المدير.» — **لا استثناء لمدير النظام** (مُثبَت بمستخدم دوره «مدير النظام» النظامي). مبلغ ≤ 0 أو NaN مرفوض. **العملة الأساسية فقط**: `foreignAmount ≠ 0` أو عملة غير افتراضية مرفوض. لا خصم. عميل خالص فقط (المورد والمزدوج مرفوضان؛ اختيار الصفة للمزدوج مؤجل لموجة «ح»).
- **(د) «لا صرف نقدي مقابل شيك غير محصل»**: السقف يطرح غير المحصَّل (المظهَّر منه كذلك، مُثبَت بالاختبار)؛ وسند «شيك» بهذه الفئة (`skipSafeTransaction`) مرفوض `refund_no_cheque`. أرقام مقيسة: دائن 1000 منها غير محصل 400 ⇒ سقف 600 (700 مرفوض، 600.001 مرفوض، 600.000 يمرّ)؛ طرف مدين 300 ⇒ سقف 0؛ رصيد صفر ⇒ 0؛ دائن 300 وغير محصل 400 ⇒ 0 (لا سالب)؛ شيكات `cashed`/`bounced`/`cancelled`/المحذوفة لا تحجز.

### (3) منع التجاوز المتزامن بين الفروع
- القفل: `SELECT id FROM parties WHERE id = ? FOR UPDATE` (على PG فقط؛ SQLite تسلسلية) داخل معاملة الصرف **قبل حساب السقف** (`customer_refund_service.dart`، نفس نمط `customSelect(... FOR UPDATE)` في `delivery_note_service.dart:562` و`sales_orders_dao.dart:295`). هذا **أول قفل صف على `parties`** في المشروع.
- **ترتيب الأقفال (موثَّق في رأس الملف):** ١) صف الطرف ← ٢) عدّاد الترقيم `document_sequences` (`generateInvoiceNumber('PV')`، `FOR UPDATE` في `database_numbering.dart:93`) ← ٣) صف الخزنة (`adjustSafeBalance` = `UPDATE safes SET balance = balance + ?` يقفل الصف، `treasury_dao.dart:191`) ← ٤) `UPDATE parties` (على الصف المقفل سلفاً). السبب: معاملتا استرداد تتسلسلان عند (١) قبل أن تمسّا الخزنة، فلا يحمل أحدهما قفل الخزنة وهو ينتظر الطرف. **تحذير (لم يُصلَح، خارج النطاق):** `createReceiptVoucher` و`createPaymentVoucher` العاديان يأخذان الخزنة ثم الطرف (عكس الترتيب)؛ فسند قبض متزامن على **الخزنة نفسها والعميل نفسه** مع استرداد قد يكوّن دورة؛ PG تكشفها (`40P01`) وتجهض إحداهما ولا تعلّقهما — مسجَّل كعيب (DEFECT-159).

#### اختبار التزامن على PostgreSQL — الأرقام (127.0.0.1:55432، `picpos_qa_ordno_<stamp>`، اتصالان مستقلان)
`test/pg_e2e/customer_refund_concurrency_pg_test.dart` (يُشغَّل بـ`run_pg_order_number.ps1 -TestFile …`):

| السيناريو | **بلا القفل** (قبل) | **بالقفل** (بعد) |
|---|---|---|
| معاملتان متداخلتان 600 + 600 على سقف 600 | **المنفَّذ 1200.0** (B لم ينتظر قفل الطرف، `bError=null`) | **المنفَّذ 600.0**، B يُرفض: «يتجاوز المتاح 0.000» |
| اتصالان × عميلان × 6 طلبات × 200 (سقف 600 لكلٍّ) | **800.0 و800.0** (ok=8)، تجاوز | **600.0 و600.0** (ok=6، مرفوض=18)، جمود=0 |

(النتيجة «قبل» حُصل عليها بتعطيل سطر `FOR UPDATE` مؤقتاً ثم أُعيد؛ الملف النهائي فيه القفل.)

⚠️ **ملاحظة مهمة:** اختبار HTTP على PG `test/http_e2e/j24_customer_refund_http_test.dart` (مضيف واحد فوق اتصال PG واحد، طلبات HTTP متوازية من جهازين وفرعين وعميلين) **ينجح حتى بلا القفل** (statuses 200/422، المنفَّذ 600 لكلٍّ): لأن `AppDatabase` الواحد فوق اتصال واحد يُسلسل معاملات drift، فمضيفٌ واحد لا يُظهر السباق؛ السباق يظهر بين **عمليتين/اتصالين** على القاعدة نفسها (مضيفان، أو مضيف + عملية صيانة)، وهو ما يغطيه اختبار `pg_e2e` أعلاه. J24 يثبت المسار الكامل (HTTP + صلاحية + قيد) على PG وأن مجموع المنفَّذ ≤ السقف.

### (4) الواجهة
- `lib/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart`: بند فئة «استرداد عميل» في قائمة فئات سند الصرف؛ عند اختياره يظهر `CustomerRefundSectionPicpos` (ملف جديد `customer_refund_section_picpos.dart`): بحث العملاء (عميل خالص فقط)، عرض «الرصيد الدائن / منها غير محصَّل / **المتاح للاسترداد**» بالأرقام الثلاثة (مستوى الشركة، `partyBalanceBreakdown`)، تحذير أحمر إن تجاوز المبلغ المتاح، **حقل «سبب الاسترداد *» إلزامي**، وزرّا الحفظ والحفظ+حراري **معطَّلان** (`onPressed: null`) ما لم: المتاح معروف، السبب غير فارغ، 0 < المبلغ ≤ المتاح (`customerRefundBlocked`). زر «شيك» مخفي لهذه الفئة، وحقول العملة الأجنبية مخفية.
- **الخطأ الحقيقي**: الاستثناء (`CustomerRefundException`/`PermissionDeniedException`) يُعرض في toast «خطأ في الحفظ: {الرسالة}» ولا يُغلق الحوار ولا يُعرض «نجاح» (الـcatch القائم). رفض المضيف (422/403) يُحوَّل في `ClientVoucherInterceptor.submit` إلى `CustomerRefundException(code, message)` برسالة الخادم نفسها.
- **حجم الملفات**: `payment_voucher_dialog_picpos.dart` على سقفه (51034 في الأساس): قُلّصت تعليقات قديمة لإبقائه ≤ الأساس. (الحجم النهائي في قسم البوابات.)

### (5) عميل الشبكة
- `ClientVoucherInterceptor.submit` (`cwi_vouchers.dart`) يمرّر `reason` في الحمولة، والمسار `POST /api/vouchers/payment` نفسه. **لا يُصَفّ في الصندوق الصادر**: انقطاع الشبكة لهذه الفئة يرمي «استرداد العميل يتطلب الاتصال بالخادم لفحص المتاح للاسترداد» لأن السقف يُفحص لحظة التنفيذ على المضيف.
- **التمييز**: المضيف يفحص فقط حين `data['category'] == 'customer_refund'`. عميل 200/201 القديم لا يعرف الفئة ويرسل فئاته (`other`/`supplier_payment`/…) فيمرّ كما كان بلا سبب ولا سقف (مُثبَت باختبار HTTP: صرف 800 بفئة `other` لعميل دائن 1000 غير محصل 400 يمرّ). ⚠️ **أثر جانبي مقصود بالمواصفة وغير مُنفَّذ ضده**: عميل قديم يستطيع صرف نقد لعميل بفئة أخرى متجاوزاً السقف؛ الإنفاذ قائم على الفئة الجديدة فقط (طلب البند 5).

### (6) المسجَّل ولا يُصلَح (`.agents/qa/defects_register.md`)
- **DEFECT-160**: `voucher_account_transfer_dao.dart:171-174` `adjustPartyBalance(partyId, -(amount+discount))` بلا تمييز قبض/صرف ولا عميل/مورد ⇒ سند صرف تحويلي لعميل **يطرح** من رصيده (يضاعف دائنه). **قرار: لم يُصلَح** (يحتاج تعريف طبيعة كل حركة واعتماد المحاسب؛ مسار غير مغطّى بالموجة).
- **DEFECT-161**: `deleteExpenseTransaction` (`treasury_reports_dao.dart:331-447`) يعكس الخزنة والقيد ولا يعكس `parties.balance`. **قرار: صُغّر فقط** — سند `customer_refund` يُرفض حذفه (`StateError` عربي، 5 أسطر؛ لأنه من نوع `payment` فيظهر في حوار «مصروفات سابقة» ولو حُذف لعاد النقد للخزنة وبقي دائن العميل مُسقَطاً) — باختبار؛ العيب العام لباقي الفئات مفتوح (م7: عكس بقيد مرتبط).
- **DEFECT-159**: ترتيب أقفال معكوس بين الاسترداد (طرف ثم خزنة) والسندات العادية (خزنة ثم طرف).
- **DEFECT-162**: صرف نقد لعميل بفئة غير الاسترداد (عميل قديم أو `/api/expenses`) يتجاوز كل الضوابط — مقصود بالبند 5 لكنه ثغرة سياسية.
- (لم أجد خطأً في `PartyBalanceBreakdown` ولم أعدّله.)

### الصلاحية وسجلات التكافؤ
- `customer_refund` أُزيل من `kV201UnenforcedPermissionCodes` (`permission_master_entries_v201.dart`) لأنه صار مفروضاً بمرجع `PermissionCodes.customerRefund` في `customer_refund_service.dart`؛ وحُدِّث `permission_nontoggleable_registry_test.dart` (المتوقَّع من 9 إلى 8 أكواد). `permission_enforcement_coverage_test` و`picpos_permission_parity_test` خضراء. المنح الافتراضي (`role_grant_matrix_v201.dart:30`) **لمدير النظام وحده** — أمين الصندوق المخوَّل يُمنح يدوياً.
- فاكا الاختبار `_FakeTreasuryRepo`/`_CountingTreasuryRepo` (`test/widget/payment_voucher_draws_from_book_test.dart` و`voucher_screen_finishes_its_save_test.dart`) أُضيف لهما `String? reason` فقط (تواقيع الواجهة) بلا تغيير منطقهما.

## 2. حدّ الصرف للمستخدم (م12: «حد الصرف دون موافقة إضافية حسب صلاحيات المستخدم») — **غير منفَّذ، سؤال مفتوح**
نُفِّذت الموجة بكودٍ واحد `customer_refund` وسقف المتاح فقط، ولم تُخترع أسماء.
**اقتراح** (مستويات أكواد بلا عمود): `customer_refund_tier1` (حتى 100.000)، `customer_refund_tier2` (حتى 500.000)، `customer_refund_tier3` (بلا حد إلا سقف المتاح)، يفحص الـDAO أعلى مستوى يملكه المنفِّذ، وما فوقه يتطلب موافقة (`ManagerApprovalLedger`)… **مع بقاء سقف المتاح غير قابل للتجاوز بأي موافقة**.
**أسئلة للمحاسب والمالك:** (١) أي المبالغ تحدّد المستويات (ثوابت أم من الإعدادات)؟ (٢) هل موافقة المدير فوق حد المستخدم مقبولة مع أن م12 تمنعها فقط لتجاوز *المتاح*؟ (٣) هل يُمنح `customer_refund` للمحاسب وأمين الصندوق افتراضياً أم يبقى لمدير النظام ويُمنح يدوياً؟ (٤) هل يُحجب الاسترداد عن العميل المزدوج نهائياً أم تُضاف اختيار الصفة (موجة ح)؟

## 3. نتائج البوابات
- **الطريقة:** البوابة الرسمية `run_full_gate.ps1` تقبل مساراً واحداً فقط، فاستعملت نسخة مؤقتة خارج المستودع (`D:\qa\tools\refund_gate_multi.ps1`) بنفس البيئة والقفل وغلاف SQLCipher لكن بعدة مسارات في تشغيلة واحدة (74 هدفاً: 69 ملف سندات/خزنة/أطراف/أرصدة/كشف/صلاحيات + `test/qa_e2e` كاملاً + `test/structural` كاملاً + `older_client_200_compat_test` + `api_handler_perm_gate_grep_test` + `client_voucher_server_endpoint_test` + `customer_payment_voucher_defect_test` + `cheque_receipt_host_test` + `i18n_catalog_quality_test`).
- **`-Brand picpos`** (التشغيلة النهائية بعد تقليص الحوار): **+2339 ~13 ناجحة، exit 0**. **`-Brand default`**: **+2339 ~13، exit 0**. (التشغيلة الأولى لـpicpos فشلت في اختبارين: `file_size_ratchet` لأن حوار الصرف بلغ 52578 > 51034 فقُلِّصت تعليقاته إلى 49476؛ و`p0b_flows SAL-020` اختبار زمني (<3 ثوانٍ، 3684ms تحت الحمل) نجح منفرداً ونجح في التشغيلتين اللاحقتين.)
- اختباراتي: `customer_refund_voucher_test.dart` (21 اختباراً) و`customer_refund_host_test.dart` (10) ضمن المجموعتين.
- **`run_http_e2e.ps1`** كاملاً على PG 127.0.0.1:55432: **+67 ناجحة** (يشمل J24 الثلاثة؛ J11.2 لم يتذبذب هذه المرة).
- **اختبار التزامن `pg_e2e/customer_refund_concurrency_pg_test.dart`**: +2 ناجح بالقفل (أرقامه في §1-3)، وفشل بلا القفل (1200 و800/800).
- `dart analyze lib`: 0 أخطاء (3 info قديمة لا تخص الموجة)؛ `dart analyze test`: 0 أخطاء.
- **ملفات الحجم**: `treasury_voucher_dao.dart` 38784 (≤38847)، `treasury_reports_dao.dart` 30818 (≤31028)، حوار الصرف 49476 (≤51034)، `api_data_documents.dart` لم يُلمس.

## 4. ما لم يتحقق بصراحة
- **لقطات الشاشة**: لم تُنتَج (لا آلية لقطات قائمة وجدتها في الشيفرة)؛ الحوار مُغطّى بالتحليل وبحزمة اختبارات الودجت القائمة فقط، **ولا يوجد اختبار ودجت جديد** للقسم (تعطيل الحفظ/عرض المتاح) — فجوة.
- **حدّ الصرف حسب المستخدم**: غير منفَّذ (§2).
- سباق PG الحقيقي يظهر باتصالين فقط؛ J24 (مضيف واحد) لا يفشل بلا القفل.
- لم أقِس الجمود المحتمل بين قبض/صرف عادي واسترداد (DEFECT-159).
- مسار `POST /api/expenses` برفض الاسترداد يعيد 500 برسالة مغلَّفة (`Failed to record expense: …`) لا 422.
- الطباعة بعد الاسترداد غير مُختبَرة.
- لم أُجرِ commit ولا push.
