# سجل العيوب — PicPos ERP

> المرجع: `qa_master_plan.md` §6. يُقرأ آلياً بواسطة `tool/qa_report.dart` (صفوف الجدول الأول `| DEFECT-NNN | … |`).
> الترقيم هنا `DEFECT-NNN` (يقابل `DEF-XXXX` في الخطة)؛ كل عيب مفتوح له اختبار `skip: 'DEFECT-NNN: …'` في `test/qa_e2e/` يحمل **التأكيد الصحيح غير المخفَّف** — يُفعَّل (يُزال `skip`) عند الإصلاح ويصبح اختبار الانحدار.
> **التحقق من الفشل:** كل حالة skip شُغّلت بـlutter test test/qa_e2e/mst_retail_chain_test.dart --run-skipped وفشلت بالرسالة المذكورة (001 · 002 · 003 · 004 · 005 · 006 · 007). لا تستعمل --plain-name مع حالات السلسلة (تعتمد على خطواتها السابقة)؛ 001/002/006/007 مستقلة (عالم جديد لكل حالة) فيصح تشغيلها منفردة.
> وجده: «آلي — QA harness» عند `HEAD 1178a476` (فرع `feat/invoice-designer-phase1-20261108`)، وضع S (standalone)، قاعدة في الذاكرة بالخدمات الحقيقية.

## الملخص (يقرؤه السكربت)

| ID | القسم | الخطورة | الحالة | العنوان | الاختبار |
|---|---|---|---|---|---|
| DEFECT-127 | STATEMENT-CHEQUE-TEXT-INVERTED | S3 | مُصلَح في موضعين (P4-أ) — الموضع الثالث مفتوح | نصّا كشف الحساب (`party_statement_tabs_picpos.dart` ملاحظة تبويبة الأوراق، و`party_statement_profile_picpos.dart` عنوان جدول الأوراق) قالا «الشيك لا يُنقص الذمة إلا عند التحصيل» وهو **عكس** النظام (`_cpApplyBalanceSideEffects`: الاستلام `adjustPartyBalance(−amount)` والارتداد `+amount`) وعكس قرار الشركة و-5؛ صُحّحا إلى «الشيك يُخفض الرصيد عند الاستلام ويُعاد عند الارتداد؛ والتحصيل يحرّك الخزنة فقط». **مفتوح:** `lib/presentation/settings_picpos/screens/cheques_picpos_create_dialog.dart:346` يقول «استلام الشيك لا يُنقص ذمة العميل — الذمة تُنقص عند التحصيل الفعلي…» (نفس الخطأ، خارج نطاق P4-أ ولم يُمسّ) ومعه كتالوجات مولَّدة قديمة (`assets/i18n/catalog_ar.json`، `docs/i18n/translation_review.csv`، ومفتاحان قديمان غير مستعملين في `en.json`) | test/structural/statement_cheque_text_matches_system_test.dart · test/widget/party_statement_uncollected_picpos_test.dart |
| DEFECT-128 | STATEMENT-CLOSING-LABEL-IGNORES-SIGN | S4 | مُصلَح (P4-أ) | مؤشر «الرصيد الختامي» كان يكتب «مدين على العميل» لأي رصيد غير صفري ولو دائناً؛ صار يطابق الإشارة (عميل: مدين/دائن للعميل؛ مورد: دائن لصالح المورد/مدين على المورد) | test/widget/party_statement_uncollected_picpos_test.dart (العيب 11) |
| DEFECT-129 | PAPERS-TAB-CASHED-KPI-DROPS-COLLECTED | S4 | مُصلَح (P4-أ) | مؤشر «محصَّلة/مخصومة» في تبويبة الأوراق كان يعدّ `cashed` فقط ويُسقط `collected` (حالتان مترادفتان في `commercial_papers_dao`) | test/widget/party_statement_uncollected_picpos_test.dart (العيب 13) |
| DEFECT-130 | STATEMENT-PAPER-ROWS-INCLUDE-DELETED-AND-ALL-BRANCHES | S3 | مفتوح (ب-1) — بانتظار قرار | `getPartyStatement` (`party_transactions_dao.dart` استعلام `commercialPapers` بـ`partyId` فقط) لا يستبعد الأوراق المحذوفة (`deletedAt`) ولا يصفّيها بالفرع، فسطور الكشف قد تعرض ورقة محذوفة أو من فرع آخر. أمّا قسم «الشيكات غير المحصَّلة» الجديد فيستبعد المحذوفة ولا يصفّي بالفرع (مستوى الشركة منذ 2026-11-27، `getPartyReceivedPapers`) — فقد يختلف عن سطور الكشف حتى يُصلَح الأصل. لم يُمسّ (قراءة فقط في P4-أ) | test/unit/party_received_papers_test.dart (للاستعلام الجديد فقط) |
| DEFECT-131 | SALES-ORDERS-SCREEN-DEAD-ACTION-BRANCHES | S4 | مُصلَح (P4-أ) | `_handleAction` في `sales_orders_screen.dart` كان فيه فرعا `'send'` و`'deliver'` لا يرسلهما أي `PopupMenuItem`؛ و`'deliver'` ينادي `convertSOToInvoice` بلا فحص «اعتمد الطلب أولاً» (فخّ مستقبلي). حُذفا وأُضيف حارس | test/structural/sales_orders_screen_actions_match_menu_test.dart |
| DEFECT-132 | PARTY-IMPORT-SILENT-MERGE-BY-NAME | S3 | مُصلَح (P4-و) | `ExcelService.importParties` كان يطابق بالاسم الحرفي فقط ويحدّث الطرف القائم بصمت (هاتفه وعنوانه) فيدمج شخصين متشابهي الاسم. صار يطابق بالاسم المطبَّع + الصفة + الهاتف معاً للتحديث (حماية التكرار الحرفي)، وأي تطابق اسم آخر يُنشئ طرفاً جديداً ويُسجَّل «تحذير» في `ImportResult.warnings` (`party_import_matcher.dart`) | test/unit/party_import_balance_test.dart |
| DEFECT-133 | PARTY-CREATABLE-AS-CUSTOMER-AND-SUPPLIER | S3 | مُصلَح (P4-و) | `insertParty` كان يقبل صفّاً واحداً بالصفتين (ومنها افتراض عمود `isCustomer=true` مع `isSupplier`) فتُختلط أرصدة الذمم والدائنين تحت حساب واحد. صار مرفوضاً في DAO ومسار المضيف (يبقى `updateParty` للمزدوج القائم)؛ الإنشاء بصفّين. الأطراف المزدوجة القائمة لم تُمسّ وتظهر في «تقرير الأسماء المكررة» | test/integration/p4f_party_roles_test.dart · test/integration/p4f_party_api_test.dart |
| DEFECT-134 | PURCHASE-IMPORT-AUTO-CREATES-SUPPLIER-BY-EXACT-NAME | S4 | مفتوح | استيراد فواتير الشراء من Excel (`excel_service.dart` ~943) يطابق المورد بالاسم الحرفي (`getPartyByName`) وينشئ مورداً جديداً إن لم يجده، بلا تطبيع ولا تحذير؛ نطاق و-4 اقتصر على استيراد الأطراف فلم يُمسّ. وحوار نتائج الاستيراد المشترك (`import_result_feedback.dart`) عنوانه «الأصناف» فلا يُستعمل لتحذيرات الأطراف (يظهر عدد التحذيرات في رسالة الإشعار فقط) | — |
| DEFECT-135 | STATEMENT-TRIO-WRONG-SCOPE-BRANCH-AND-RANGE | S3 | مُصلَح (P4-أ2) | في P4-أ كانت «الأرقام الثلاثة» (الرصيد · غير المحصَّل · المتاح للاسترداد) وقسم الشيكات تتبع الفرع المختار والمدى: الرصيد = رصيد الكشف الختامي والأوراق مصفّاة بالفرع، فتعرض شيكاً واحداً (250) بدل اثنين (400) وتقارن رصيد نهاية مدى قديم بغير المحصَّل الحالي. صُحّحت إلى مستوى الشركة بقرار المالك 2026-11-27: `getPartyReceivedPapers` بلا معامل فرع، والرصيد `parties.balance` الحيّ؛ وتبقى حركة الكشف ومؤشراته الخمسة بالفرع والمدى. وكذلك صار الكشف الفارغ لمدى بلا حركة يعرض الأرقام والقسم | test/unit/party_received_papers_test.dart · test/widget/party_statement_uncollected_picpos_test.dart |
| DEFECT-136 | CHEQUE-CANCEL-DOES-NOT-REVERSE-RECEIPT | S1 | مُصلَح للأمام (P4-ب1أ) | إلغاء شيك مستلم من `pending/in_portfolio/deposited/deposited_for_collection` لم يكن يعكس شيئاً: أوراق القبض تبقى مدينة والعميل دائناً بمبلغ ورقة ملغاة (شيك 400 ملغى ⇒ `parties.balance` = −400 بدل 0) والكشف يعرضها دائنة. صار الإلغاء يقيّد مدين حساب العميل / دائن أوراق القبض بمبلغ الورقة بفعل حتمي `cancelled` و`adjustPartyBalance(+مبلغ)` مرة واحدة في معاملة الانتقال، ويعرض الكشف حركة مدينة بتاريخ الإلغاء. **لم تُصحَّح الصفوف القائمة** (أوراق ملغاة قبل الإصلاح تبقى بأثرها القديم، ولا يعرض الكشف لها حركة عكسية حتى يتفق مع رصيدها) — تقرير ب-2 والتصحيح باعتماد المحاسب. الإلغاء من `endorsed` لم يُمسّ (ب-1ب) | test/unit/commercial_paper_p4b1a_test.dart (د-1) |
| DEFECT-137 | CHEQUE-REDEPOSIT-AFTER-BOUNCE-CUSTOMER-STAYS-DEBTOR | S1 | مُصلَح للأمام (P4-ب1أ) | `bounced→deposited` لم يكن يكتب قيداً ولا يمس الرصيد، فبعد استلام→ارتداد→إعادة إيداع→تحصيل يبقى `parties.balance` = 0 (العميل مدين بشيك محصَّل؛ المتوقع −500)، والارتداد الثاني بعد إعادة الإيداع يُتخطى بالمعرّف الحتمي (قيد واحد لارتدادين). صارت إعادة الإيداع تقيّد مدين أوراق القبض / دائن العميل (`adjustPartyBalance(−مبلغ)`) بفعل `redeposit_<n>`، وصار الارتداد/التحصيل اللاحق مرقَّماً بالدورة (`bounced_c<k>`، `collected_c<k>`؛ الدورة الأولى بمعرّفاتها القائمة). ملاحظة: الشرطة `-` ممنوعة في فعل `JournalEntryGid.compute` فاستُعملت `_` بدل `redeposit-<n>`. إعادة إيداع ورقة مظهَّرة سابقاً (`endorsedToPartyId != null`) خارج النطاق (ب-1ب) | test/unit/commercial_paper_p4b1a_test.dart (د-3) |
| DEFECT-138 | CHEQUE-PARTIAL-COLLECTION-BROKEN-DISABLED | S2 | معطَّل مؤقتاً بقرار المالك (2026-11-27) — العيب قائم في الكود المحفوظ | `partialCollection` يكتب فوق `amount` فيضيع الأصل، يقيّد النقد دائماً ولو أُودعت بالبنك، بلا `adjustSafeBalance`، بلا `globalId` حتمي، ويقبل `collected/bounced/endorsed`؛ والكشف يعرض الإنشاء بالمبلغ الحالي فيفترق عن `parties.balance`. لم يُصلَح: عُطّل بأول سطر (`kPartialCollectionDisabledMessage`) والتنفيذ القديم محفوظ في `_cpPartialCollectionLegacy` ليعود في 202 بعمود `collected_amount` (عيبا 3 و4 يُعالَجان حينها). تُخفى أزرار الشاشة القديمة، ومسار المضيف يعيد 409 برسالة عربية | test/unit/commercial_paper_p4b1a_test.dart (د-2) · test/unit/commercial_papers_state_machine_test.dart · test/unit/commercial_papers_repository_test.dart |
| DEFECT-139 | CHEQUE-ANALYSIS-CASE-B-UNREACHABLE-AND-DEAD-BOUNCE-AFTER-COLLECT | S4 | مفتوح (ملاحظة، لا يُصلَح الآن) | تحليل P4 §2-د-3 «الحالة ب» (تحصيل ثم ارتداد) لا يمكن بلوغها عبر `changePaperStatus`: خريطة الانتقالات (`commercial_papers_dao.dart:208-217`) بلا مفتاح للمصدر `collected` ولا `cashed` (الحالتان نهائيتان). وفرع `bounced` في `_cpApplyBalanceSideEffects` بشرط `oldStatus == cashed/collected` غير قابل للبلوغ اليوم. **لو فُتح الانتقال مستقبلاً** فالقيد الحالي للارتداد (مدين العميل / دائن أوراق القبض) يخصم أوراق القبض مرة ثانية ولا يعكس البنك، وقناة عكس الخزنة تعتمد `paper.safeId != null` (تحصيل بنكي بلا `safeId` يعكس الصندوق النقدي). لم يُغيَّر شيء؛ الاختبار يثبت الرفض | test/unit/commercial_paper_p4b1a_test.dart (الحالة ب غير قابلة للبلوغ) |
| DEFECT-140 | CHEQUE-QUEUED-PARTIAL-COLLECT-REPLAY-WILL-FAIL | S4 | مُصلَح (موجة التوفيق 2026-11-28: التحصيل الجزئي حُذف نهائياً؛ الصف القديم يُرفض نهائياً ويدخل dead-letter فوراً بسببه) | عمليات `partial_collect` المخزَّنة في طابور العميل غير المتصل (`offline_sync_worker_replay_finance.dart:49`) ستُرفض الآن من المضيف بـ409 «التحصيل الجزئي للشيك غير مفعَّل حالياً»؛ لم أتحقق من سلوك الطابور عند رفض 4xx (هل يُعاد المحاولة للأبد أم يُسقَط) ولم أغيّر الطابور | — |
| DEFECT-141 | CHEQUE-RECEIPT-DISCOUNT-INVISIBLE-IN-PARTY-STATEMENT | S3 | مفتوح (مُثبَت، لا يُصلَح الآن — تحليل P4 §5 العيب 9) | خصمُ سند القبض بشيك (قيدُ `receipt_voucher_discount` + `adjustPartyBalance(−خصم)`) **لا يظهر في كشف الحساب**: `getPartyStatement` يستثني صفَّ `cheque_voucher` بنوعه (`party_transactions_dao.dart:137-140`) فيسقط معه سطرُ «خصم مسموح به» الذي يُولَّد من `t.discount` (والصفُّ المستنديُّ أصلاً لا يحمل الخصم: `_writeChequeVoucherRow` بلا `discount`). المقيس: عميلٌ برصيد 1000، شيكان 400+350، خصم 50 ⇒ الرصيد = الأستاذ = 200 (حركة −800) بينما صافي الكشف −750. يتّفق الثلاثةُ حين لا خصم (−750). الاختبار يثبّت الفجوةَ ويُقلَب عمداً عند الإصلاح | test/unit/cheque_receipt_atomic_test.dart (الرصيد = الأستاذ، الكشف −750) |
| DEFECT-142 | RECEIPT-DIALOG-CHEQUE-ALLOWED-WITHOUT-PARTY-SENT-PARTY-ZERO | S2 | مُصلَح في مسار الحوار (P4-ج) — الأصل في الشاشات الأخرى مفتوح | حوارُ سند القبض (PicPos) لا يشترط عميلاً إلا لفئة «تحصيل من عميل» (`category == 'customer_payment'`)؛ فشيكٌ بفئة «مبيعات/أخرى» بلا عميلٍ كان يُرسَل `partyId ?? 0` إلى `createPaper` (FK فاشل أو ورقةٌ بطرفٍ وهميّ) بعد أن كُتب السندُ، ثمّ يُعرَض «نجاح». الآن `createChequeReceipt` ترفض الغائبَ/الصفرَ برسالة عربية بلا أثر (الحوارُ نفسُه يمنع فئة تحصيل العميل). **ويبقى `?? 0` في:** `receipt_voucher_dialog.dart` (القديم) و`receipt_voucher_picpos_screen.dart:397` و`payment_voucher_dialog*` (انظر 143) | test/widget/receipt_voucher_dialog_cheque_atomic_test.dart · test/unit/cheque_receipt_atomic_test.dart (د) |
| DEFECT-143 | CHEQUE-VOUCHER-SPLIT-WRITE-STILL-IN-OTHER-SCREENS | S1 | مفتوح (لم يُمَسّ — خارج نطاق P4-ج) | نفسُ العيب 8 (سندٌ ثمّ أوراقٌ في try/catch منفصل ثمّ «نجاح») باقٍ في: `lib/presentation/treasury/widgets/receipt_voucher_dialog.dart` (~1094-1200)، و`treasury_picpos/screens/receipt_voucher_picpos_screen.dart` (~304-400)، و`payment_voucher_dialog_picpos.dart` (~1016) و`payment_voucher_picpos_screen.dart` (~389)، وقد يبقى للمسار الصرف نظيرُه. لم تُنقَل إلى `createChequeReceipt` (قبضٌ فقط، وحوارُ PicPos وحدَه) | — |
| DEFECT-144 | QUOTATION-DELETE-NO-STATUS-CHECK | S2 | مفتوح (مُثبَت، لا يُصلَح — القرار للمالك، P5-أ) | حذف العرض **ماديٌّ بلا أي فحص حالة** فيحذف المعتمد والمحوَّل: المضيف `DELETE /api/quotations/<id>` (`lib/services/api/data/api_data_documents.dart:522-539`: يحذف `quotation_items` ثم `quotations` بصلاحية `sales_delete` فقط، الأسطر 530-531)، والـDAO المحلي `deleteQuotation` (`quotations_dao.dart:125-130`) و`deleteQuotationAndItems` (`:132-139`). الأثر: عرضٌ محوَّل إلى فاتورة يضيع رابطُه (`quotations.converted_to_invoice_id`)، وعرضٌ محوَّل جزئياً يُحذف مع `quotation_items.converted_qty` فتُترك طلباتُ البيع المشتقة بـ`sales_orders.quotation_id` (عمودٌ بلا FK عمداً: `sales_order_tables.dart:73`) يتيمةً، وحذفُ مسودة طلبٍ مشتقٍّ من عرضٍ محذوف يتخطّى إعادةَ العرض إلى «معتمد» بصمت (`sales_orders_dao.dart:334-341`، الحارس `q != null`). على عكس حذف الطلب الذي صار للمسودة وحدها (DEFECT-124). **لم يُغيَّر سلوكُه** (قرار المالك) | — |
| DEFECT-145 | QUOTATION-STATUS-WRITABLE-VIA-CREATE-AND-FULL-UPDATE | S2 | مُصلَح (P5-أ تصحيح) — بانتظار مراجعة القائد | بقي بابان خلفيان يكتبان `quotations.status` بلا خريطة انتقال ولا `quotes_manage`: `POST /api/quotations` (`api_data_documents.dart:370` `status: Value(data['status'] as String? ?? 'draft')` بصلاحية `sales_create`) و`PUT /api/quotations/<id>` (`:475-476` يكتب `status` من الجسم إن وُجد بصلاحية `sales_edit`، ويرفض المحوَّل وحده :434). فمن يملك `sales_create`/`sales_edit` ينشئ أو يعدّل عرضاً **معتمداً** دون `quotes_manage`، ومنه يُحوَّل جزئياً. لم أُغلقهما لأن «حفظ واعتماد» (`QuotationFormRepository.saveAndApprove`) هو المسار المتوقَّع لكتابة `approved` عند الإنشاء (لا تنفيذ حقيقيّ له في lib بعد؛ الحاضر في الاختبارات فقط)، فالعلاج يتطلب قراراً: رفضُ `approved` عند الإنشاء/التعديل لمن لا يملك `quotes_manage`. **الإصلاح (بالدليل):** عميل 200 يرسل `draft` دائماً عند الإنشاء (`drift_quotations_repository.dart:114` `status: const Value('draft')`) وفي التعديل يرسل حالةَ العرض الحالية نفسها (`:211` ثم `quotations_dao.dart:162`)، ولا مسارَ حقيقياً ينشئ بغير draft (لا تنفيذ لـ`saveAndApprove` في lib). فـ`POST /api/quotations` يقبل `draft` أو غيابها فقط وإلا 409 `invalid_initial_status`، و`PUT /api/quotations/<id>` **يتجاهل `status`** (لا رفض كي لا يتعطّل طابورُ عميلٍ أرسل حالةً قديمة)؛ وتغيير الحالة بمسار `/status` وحده (خريطة + `quotes_manage`) | test/integration/quotation_status_host_test.dart (016-020؛ بالطفرة 16 نجح/4 فشل) |
| DEFECT-146 | SO-SELF-APPROVAL-CLIENT-MODE-REASON-NOT-TRANSPORTED | S3 | ملغى بقرار الشركة (م-14: منع الاعتماد الذاتي فقط حين المحرك مفعَّلاً؛ المحرك غير موجود فأُزيل المنع كلّه ولا حاجة لتمرير السبب) | استثناء مدير النظام (الاعتماد الذاتي بسبب) يعمل على المضيف وفي DAO المحلي (الجهاز المستقل)، لكن **في وضع العميل** لا يصل السببُ المضيفَ: `ServerProxyTradingWrites.salesOrderStatusBody` يحمل `reason` للإلغاء فقط وتثبّت ذلك `test/unit/sales_order_cancel_reason_chain_test.dart:112-113` (`('confirmed','ignored') ⇒ {'status':'confirmed'}`) فلم أغيّره. فمديرُ نظامٍ على عميل شبكة يعتمد طلباً أنشأه هو يتلقّى 409 `self_approval_forbidden` (reason_required) من المضيف ولا يملك طريقاً لإرسال السبب. العلاج: حمل `reason` للحالة `confirmed` عبر `SyncInterceptor`/الطابور/الوكيل وتعديل ذلك الاختبار بقرار | — |
| DEFECT-147 | STOCK-ADJUST-IGNORES-CLOSED-FISCAL-YEAR | S2 | مُصلَح (موجة التوفيق، م5) | `adjustStock` كان يفحص الشهر المقفل وحده فتمرّ حركة مخزون في سنة مالية مقفلة إن لم يُقفل الشهر. الآن يفحص `fiscal_years.is_closed` أيضاً (`inventory_dao.dart` ~:184-193) دون اشتراط وجود سنة. | test/unit/inventory_closed_year_gate_test.dart (قبل الإصلاح +3 −1) |
| DEFECT-148 | HOST-SAFE-TRANSACTION-NO-PERIOD-GATE | S2 | مُصلَح (موجة التوفيق، م5) | `POST /api/safes/transaction` (`api_data_treasury.dart` postSafeTransaction) يحدّث رصيد الخزنة ويُدرج في safe_transactions بلا فحص فترة. الآن 409 `period_closed` عبر `api_period_guard.dart` بعد فحص globalId المكرر. | test/integration/safe_transaction_period_host_test.dart (قبل الإصلاح +2 −2) |
| DEFECT-149 | HOST-SAFE-TRANSFER-NO-PERIOD-GATE | S2 | مفتوح (مُثبَت بالقراءة، لم يُصلَح — خارج الموجة) | `POST /api/safes/transfer` (`postSafeTransfer`، `api_data_treasury.dart` ~:388-496) يعدّل الأرصدة ويُدرج حركتين بلا `validateFinancialPeriod` ولا قيد. الإصلاح المقترح: `rejectIfPeriodClosed` في أوله (سطران). | — |
| DEFECT-150 | INBOUND-SYNC-AND-SOFT-DELETE-NO-PERIOD-CHECK | S2 | مفتوح (جرد بالقراءة، لم يُتحقق بالتشغيل) | `journal_sync_strategy.dart:168,177` و`safe_transaction_sync_strategy.dart:210,277` و`soft_delete_flag.dart:31-65` تكتب/تحذف ناعماً قيوداً وحركات واردة بلا فحص فترة؛ تتجاوز م5 للأجهزة الأخرى. القرار للمالك والمحاسب. | — |
| DEFECT-151 | SHIFT-CLOSE-SAFES-PERIOD-CHECK-CONDITIONAL | S3 | مفتوح (تحققتُ من الشرط بالقراءة) | `treasury_shift_close_safes_dao.dart:256,295` تُدرج حركتي تحويل الخزنة، و`createJournalEntry` (:383) داخل `if (sourceAccount.id != destAccount.id)` (:351) فلا فحص فترة حين الحسابان واحد (الشائع)؛ ونظيره `treasury_transactions_dao.dart:234,257` عند إلغاء القيد الذاتي. | — |
| DEFECT-152 | PAYMENT-CORRECTION-UNPOSTED-INVOICE-NO-ADJUSTMENT-JE | S4 | مفتوح (لم يُتحقق بالتشغيل) | تصحيح طريقة دفع فاتورة بلا قيد بيع مرحَّل لا يكتب قيد تسوية (لا شيء يُسوّى)؛ وحركات `payment_adjustment` من نوع `receipt` بمرجع `sales_invoice` قد تُقرأ عند الترحيل اللاحق في `receivingSafeAccounts` (`sale_receiving_safe_accounts.dart:8-31`) فتُشتق حسابات الساقين من الخزنة الأولى. سلوك قائم قبل الموجة. وتصنيف نوع المرجع الجديد في قائمة التدفقات النقدية لم يُفحص. | — |
| DEFECT-153 | HOST-SAFE-TRANSFER-NO-PERIOD-GATE | S2 | مُصلَح (اختبار +4/−2 قبل) | `postSafeTransfer` على المضيف ينقل الرصيد ويُدرج صفّين بلا فحص فترة؛ أُضيف `rejectIfPeriodClosed` ⇒ 409 `period_closed` (`api_data_treasury.dart`، `test/integration/safe_transfer_period_host_test.dart`). | period_close_wave_report |
| DEFECT-154 | CLOSE-SAFE-AND-SHIFT-SELF-CANCEL-NO-PERIOD-GATE | S2 | مُصلَح (+7/−10 قبل) | `closeSafe` و`_closeShiftSafes` يحرّكان الخزنتين بلا فحص فترة حين يُلغي القيد نفسه (خزنتان على حساب واحد)؛ أُضيف `assertPeriodNotClosed`؛ `postCloseSafe` يردّ 409. `test/unit/period_close_direct_writers_test.dart`. | period_close_wave_report |
| DEFECT-155 | BIN-MOVE-BACKFILL-REJECT-FIXUNPOSTED-PERIOD | S3 | مُصلَح | `moveStockBetweenBins` وbackfill الرصيد الافتتاحي ورفض مسودة قيد وإقلاع `fixUnpostedAutoEntries` كانت تكتب في فترة مقفلة؛ كلٌّ بوابة (الأخيران يتخطّيان بلا رمي). | period_close_wave_report |
| DEFECT-156 | OFFLINE-REPLAY-SALES-PURCHASE-REJECT-CLOSED-DATE | S3 | مفتوح (قرار مالك: يُقبل بتاريخ اليوم؛ غير منفّذ) | إعادة تشغيل فاتورة مبيعات/مشتريات أوفلاين بتاريخ في فترة مقفلة تُرفض (`sales_mutations_dao.dart:119-125`، `purchase_dao.dart:93-100`) بخلاف قرار المالك؛ الخطة في التقرير. | — |
| DEFECT-157 | POSTPRODUCT-OPENING-STOCK-FAILURE-SWALLOWED | S3 | مفتوح (لم يُتحقق بالتشغيل) | `api_product_handler.dart:329-339` يبتلع فشل `adjustStock(opening_stock)` (منه فترة مقفلة) ويعيد نجاحاً بلا مخزون. | — |
| DEFECT-158 | DATA-MAINTENANCE-ARCHIVE-DELETES-WITHOUT-PERIOD | S4 | مفتوح (كامن، بلا مستدعٍ) | `archiveOldSafeTransactions/StockMovements` (`data_maintenance_dao.dart:60-107`) تحذف حركات بلا فحص فترة؛ `runFullMaintenance` بلا مستدعٍ. | — |
| DEFECT-159 | VOUCHER-LOCK-ORDER-SAFE-THEN-PARTY | S3 | مفتوح (موثَّق؛ لم يُصلَح: خارج نطاق الموجة) | `createReceiptVoucher`/`createPaymentVoucher` العاديان يأخذان قفل الخزنة (`adjustSafeBalance`) ثم الطرف (`adjustPartyBalance`)، وسند «استرداد عميل» يأخذ **الطرف ثم الخزنة** (قفل `FOR UPDATE` على `parties` أولاً)؛ سندا قبض واسترداد متزامنان على الخزنة والعميل نفسيهما قد يكوّنان دورة ⇒ PG تُجهض أحدهما بـ`40P01`. | — |
| DEFECT-160 | ACCOUNT-TRANSFER-VOUCHER-SUBTRACTS-CUSTOMER-BALANCE | S2 | مفتوح (م7: «إصلاح اتجاه التحويل حسب طبيعة الحركة»؛ لم يُصلَح) | `voucher_account_transfer_dao.dart:171-174` يستدعي `adjustPartyBalance(partyId, -(amount + discount))` **دون تمييز** بين القبض والصرف ولا بين العميل والمورد: سند صرف تحويلي لعميل يطرح من رصيده بدل أن يُسقط دائنه (عكس `createPaymentVoucher` المصحَّح). | — |
| DEFECT-161 | DELETE-VOUCHER-DOES-NOT-REVERSE-PARTY-BALANCE | S2 | مُصلَح جزئياً في فئة الاسترداد فقط؛ العيب العام مفتوح | `deleteExpenseTransaction` (`treasury_reports_dao.dart:331-447`) يعكس الخزنة والقيد ولا يعكس `parties.balance`، فحذفُ أيّ سند صرف/قبض بطرف يُفرِّق رصيد الطرف عن الأستاذ (م7: «عكس السند المرحّل بقيد مرتبط بدلاً من حذفه»). **صُغّر**: سند `customer_refund` يُرفض حذفُه (`StateError`) لأنه يظهر في حوار «مصروفات سابقة»؛ العيب العام لباقي الفئات لم يُصلَح. | test/integration/customer_refund_voucher_test.dart (م7) |
| DEFECT-162 | LEGACY-CLIENT-CUSTOMER-CASH-OUT-BYPASSES-REFUND-CAP | S3 | مفتوح (مقصود بالمواصفة: الإنفاذ على الفئة الجديدة فقط) | عميلٌ شبكي ٢٠٠/٢٠١ قديم، أو أيّ سند صرف بفئةٍ غير `customer_refund` بطرفٍ عميل (`POST /api/vouchers/payment` أو `/api/expenses` أو `createPaymentVoucher` بفئة `customers`/`other`)، يُخرج نقداً لعميل بلا صلاحية ولا سبب ولا سقف م11. مُثبَت: صرف 800 بفئة `other` لعميل دائن 1000 غير محصَّل 400 يمرّ. العلاج لاحقاً: منع الصرف النقدي لطرف عميل بفئة غير الاسترداد أو توجيهه إلى فئة الاسترداد. | test/integration/customer_refund_host_test.dart (عميلٌ قديم) |
| DEFECT-124 | SO-HOST-DELETE-NO-STATUS-CHECK | S2 | مُصلَح (P3-ج2) — بانتظار مراجعة القائد | `DELETE /api/sales-orders/<id>` كان يحذف الطلب وأسطره مادياً **بلا فحص حالة** (يحذف المعتمد والمفوتر والملغى) ولا يخفّض `converted_qty` للعرض المصدر | test/unit/sales_conversion_routes_test.dart (005) |
| DEFECT-125 | CLIENT-MODE-CANCEL-REASON-NOT-TRANSPORTED | S3 | مُصلَح (تصحيح P3-ج2) — بانتظار مراجعة القائد | الإلغاء بسبب إلزامي على المضيف لكن ممرّ عميل الشبكة لم يحمل السبب. الإصلاح: معامل مسمّى اختياري `{String? reason}` في `SyncInterceptor.updateSalesOrderStatus` ← `ClientWriteInterceptor`/`_CwiSyncOrders` ← `ServerProxy` (حمولة `{status, reason}` للإلغاء) ← إعادة تشغيل الصندوق الصادر؛ و`ISalesOrdersRepository.updateSalesOrderStatus(...,{reason,userId})`؛ والـDAO يوجّه الإلغاء إلى `cancelSalesOrder` فيُرفض بلا سبب برسالة عربية على العميل قبل الإرسال | test/unit/sales_order_cancel_reason_chain_test.dart |
| DEFECT-126 | PUT-QUOTATION-STATUS-UNVALIDATED | S3 | مُصلَح جزئياً (P3-ج2) | `PUT /api/quotations/<id>/status` يكتب أي قيمة `status` بلا فحص: قيمة `cancelled` صارت تمرّ بسبب إلزامي وصلاحية `quotes_manage` وختم cancelled_at/by؛ وتبقى القيم الأخرى (`converted` من عميل الشبكة) بلا تحقق انتقال | test/unit/sales_conversion_routes_test.dart |
| DEFECT-120 | SELF-ESCALATION-USERS-ROLES-ROUTES | S2 | مُصلَح آلياً (P3-ب1) — بانتظار مراجعة القائد | `POST /api/roles/<id>/permissions` و`PUT/POST /api/users` بصلاحية `rolesManage`/`usersManage` وحدها تسمح لأي حامل لها بمنح نفسه (أو غيره) أي دور/صلاحية لا يملكها، وبتعديل دوره هو | test/unit/api_branch_permission_test.dart |
| DEFECT-121 | USER-BRANCH-ACCESS-ROLE-NOT-SYNCED | S3 | مُصلَح (P3-ج2) — بانتظار مراجعة القائد | `GET /api/user-branch-access` واستراتيجية لقطة `user_branch_access` لا تحملان `role_id`/`roleName` (§3-ج): مجموعة الفرع تُكتب على المضيف فقط ولا تصل قاعدة العميل المحلية، فحساب الصلاحية المحلي على العميل يتجاهلها (المضيف هو الحكَم، وشاشة الإدارة تقرؤها من المضيف مباشرة) | test/unit/user_branch_access_role_sync_test.dart |
| DEFECT-122 | UNTRACKED-PRODUCT-RETURN-INVISIBLE-TO-CAPS | S3 | مفتوح (P3-ج1) — بانتظار قرار | المرتجع يُحسب من `stock_movements` (`sales_return_cap_dao.dart:7-46`)؛ صنفٌ `track_inventory=false` لا حركةَ له فلا يظهر مرتجعُه، فلا ينقص «المطلوب» في إذن التسليم (ولا سقفُ المرتجع القائم). |
| DEFECT-123 | INVOICE-HAS-NO-REP-STAMP | S3 | مفتوح (P3-ج1) — بانتظار قرار | §2-أ يقول مندوب الإذن لقطة من ختم الفاتورة (`rep_employee_id` «القائم») لكن `sales_invoices` بلا هذا العمود (موجود في `quotations` و`sales_orders` فقط)؛ اشتُقّ مؤقتاً من طلب البيع المصدر (`sales_order_id`) وإلا `NULL`. |
| DEFECT-119 | M3-FINANCE-MANAGER-DIALOG-NO-ROWS | S3 | مُصلَح (P3-ب2) — بانتظار مراجعة القائد | بعد م-3 كان `fullBranchAccessRoleNames` ({مدير النظام، مدير مالي}) في حوار «إضافة مستخدم» فيُنشأ «مدير مالي» على «كل الفروع» بلا صفوف `user_branch_access` فيفشل مغلقاً ولا يرى شيئاً | test/unit/branch_assignment_blocker_test.dart |
| DEFECT-118 | M1-RETURN-INVOICE-DISCOUNT-CAP | S2 | مُصلح | مرتجع M1 لفاتورة بخصم رأس كان يُحسب بصافي السطور دون توزيع خصم الفاتورة (يُرجع أكثر مما دفع العميل ويُرفض بالسقف) | test/integration/return_value_cap_real_payload_test.dart |
| DEFECT-117 | RETURN-VALUE-CAP-MISSING | S3 | مُصلَح آلياً (P3-أ) — بانتظار مراجعة القائد | `POST /api/sales/return` يسقّف الكمية والسعر ولا يسقّف **قيمة** المردود بالمتبقي من قيمة الفاتورة بعد المردودات السابقة (fin.txt:28) | test/integration/invoice_edit_policy_api_p3a_test.dart |
| DEFECT-116 | HOST-NO-PUT-SALES-ROUTE | S3 | موثَّق (P3-أ) — السلوك تحت open دون تغيير | عميل الشبكة يرسل `PUT /api/sales/<id>` (الصندوق الصادر `sales/update`) ولا مسار له على المضيف (404 بلا معالجة صريحة) | test/integration/invoice_edit_policy_api_p3a_test.dart |
| DEFECT-115 | PAYMENT-CORRECTION-SILENT-SKIP | S2 | مُصلَح آلياً (P3-أ) — بانتظار مراجعة القائد | `updateSalesInvoicePayment` يتخطّى صامتاً ساقَ الخزنة عند غياب خزنة افتراضية، ويحرّك الافتراضية لا الأصلية، ولا يتحقق من مجموع السيقان ولا يطلب سبباً ولا صلاحية ولا يسجّل رقابة | test/scenarios/p3a_invoice_lock_and_payment_test.dart |
| DEFECT-114 | SYNC-PULL-RETIRED-TABLES | S3 | مُصلَح آلياً — بانتظار مراجعة القائد | `/api/sync/pull` على مضيف 201 جديد يفشل بـ«relation "booking_services" does not exist» لكل جدول من الحجوزات الخمسة المتقاعدة (680 `Failed to fetch delta` في سجل e2e) | test/security/older_client_200_compat_test.dart · test/structural/retired_sync_tables_guard_test.dart |
| DEFECT-113 | ACCOUNTS-DELTA-CODE-COLLISION | S3 | مُصلَح آلياً — بانتظار مراجعة القائد | سحب الحسابات التفاضلي `INSERT OR REPLACE` بالمعرّف بلا مطابقة بالرمز: جهاز بذر دليله محلياً (1111) يفشل سحب حساب 1111 من المضيف بـ`ux_accounts_code` (أو يكرّر الرمز بلا الفهرس) | test/integration/delta_pull_accounts_twin_test.dart |
| DEFECT-112 | CUSTOMER-PAYMENT-SIGN | S2 | إصلاح أولي — التحقق غير مكتمل | سند صرف العميل يخفض رصيده بدل زيادته ويظهر دائناً في الكشف | test/integration/customer_payment_voucher_defect_test.dart |
| DEFECT-111 | SO-HOST-APPROVE-NO-RESERVE | S2 | مُصلَح آلياً — بانتظار مراجعة القائد | الخادم يعتمد طلب البيع بلا حجز وبصلاحية تعديل (الصلاحية نفسها باقية `sales_edit` حتى يُعرَّف `sales_orders_approve`) | test/integration/sales_order_status_host_test.dart · test/unit/sales_order_approve_permission_guard_test.dart |
| DEFECT-110 | SO-CONVERT-RELEASE-ORDER | S2 | مُصلَح آلياً — بانتظار مراجعة القائد | تحويل طلب البيع يخصم المخزون قبل تحرير الحجز (طلب حجز كل المتاح يفشل تحويله) | test/scenarios/sales_order_reservation_convert_test.dart |
| DEFECT-109 | STARTUP-LOG | S4 | مُصلَح — نجحت اختبارات الانحدار | سجل الإقلاع: defaultVerifies كاذب وعبارة preservation مضلِّلة وطباعة بادئة الملح | test/integration/admin_startup_log_test.dart · test/structural/admin_startup_secret_log_guard_test.dart |
| DEFECT-001 | SAL-014 | S2 | مُصلَح — بانتظار إعادة اختبار | خصم كاشير بلا `pos_discount` لا يُرفض في طبقة البيع | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-001]` |
| DEFECT-002 | SAL-014 | S2 | مُصلَح — بانتظار إعادة اختبار | تعديل سعر بلا `pos_price_edit` لا يُرفض في طبقة البيع | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-002]` |
| DEFECT-003 | RPT-001 | S2 | مُصلَح — بانتظار إعادة اختبار | تقرير المبيعات يستبعد الفاتورة المرتجعة كلياً بينما تقرير المرتجعات يحتسب مرتجعها ⇒ طرحٌ مزدوج | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-003]` |
| DEFECT-004 | RPT-001 | S3 | مُصلَح — بانتظار إعادة اختبار | ربح/تكلفة تقرير المبيعات لا يطرحان المرتجعات (الجزئية والمعيبة) فيخالفان ربح الأستاذ | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-004]` |
| DEFECT-005 | SHF-001 | S3 | مُصلَح — بانتظار إعادة اختبار | فتح الوردية لا يُسجَّل في سجل النشاط إطلاقاً، وإغلاقها يُسجَّل من الواجهة فقط | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-005]` |
| DEFECT-006 | SAL-014 / RET | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع بعد سحب `pos_return` ينفَّذ في طبقة الخدمة | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-006]` |
| DEFECT-007 | SAL-014 / RET | S2 | مُصلَح — بانتظار إعادة اختبار | استبدال بعد سحب `pos_exchange` ينفَّذ في طبقة الخدمة | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-007]` |
| DEFECT-008 | PRN-LBL | S3 | مُصلَح — بانتظار إعادة اختبار | معاينة ملصق الباركود تعرض السعر/الإجمالي بخانتين (12.50) بينما الورقة المطبوعة بدقّة العملة (JOD: 12.500) — `label_item_sample.dart` كان يترك `decimals=2` | test/unit/label_template_page_and_preview_test.dart |
| DEFECT-009 | UX-A11Y | S4 | مُصلَح — بانتظار إعادة اختبار | زر «العرض» في شاشة POS بتباين 4.49:1 (< AA 4.5) في الوضع الفاتح — `picpos_display_settings.dart:53` | test/widget/screens_contrast_audit_test.dart — إعدادات العرض (حوار) |
| DEFECT-010 | SAL-004 | S2 | مُصلَح — بانتظار إعادة اختبار | فاتورة بيع بلا عميل بدفع ناقص (مختلط) أو آجلة تُحفظ وتُنشئ مديونية `1121` بلا طرف (لا ذمة في كشف أي عميل) | test/qa_e2e/p0b_money_stock_test.dart:76,87 — `[DEFECT-010]` |
| DEFECT-011 | QUO-001 | S3 | مُصلَح — بانتظار إعادة اختبار | ترقيم عرض السعر `count+1` يكرّر رقماً قائماً بعد حذف عرض قديم (لا فهرس فريد) | test/qa_e2e/p0b_flows_test.dart:76 — `[DEFECT-011]` |
| DEFECT-012 | TRS-008 / RET-011 | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع فاتورة بطاقة/مختلطة يُقيَّد الجزء البنكي على الحساب المعيَّن `1113` لا على حساب خزنة البنك المرتبطة ⇒ رصيد خزنة البنك ≠ حسابها في الأستاذ | test/qa_e2e/p0b_flows_test.dart:220 · test/qa_e2e/p0b_hunt_test.dart:104 — `[DEFECT-012]` |
| DEFECT-013 | PUR-005 | S3 | 013a مُصلَح — بانتظار إعادة اختبار؛ 013b (تكلفة صفر) مغلق بقرار المحاسب: مسموح، يخفض المتوسط المرجح | شراء بكمية صفر (فاتورة فارغة) أو بتكلفة وحدة صفر (يخفض WAC 60→49.83) يُقبل في طبقة المستودع؛ الرفض 422 على API فقط | test/qa_e2e/p0b_flows_test.dart:278,291 — `[DEFECT-013]` |
| DEFECT-014 | POST-R1 | S1 | مُصلَح — بانتظار إعادة اختبار | بيع وجبة بمعادلة (نقدي/آجل/استبدال) على مسار الخادم يُقيَّد بلا تكلفة خاماتها (COGS ناقص، مخزون الأستاذ أعلى من الفعلي)؛ والآجل لا يقرأ `sale_bom_consumptions` أصلاً | test/qa_e2e/posting_patch_regression_test.dart — `R1: server path books recipe materials COGS once` |
| DEFECT-015 | POST-R2 | S1 | مُصلَح — بانتظار إعادة اختبار | صنف معادلة بتعقّب مخزون يُخصم هو **ومكوّناته** معاً (خصم مزدوج)، والمرتجع يعيد الاثنين | test/qa_e2e/posting_patch_regression_test.dart — `R2: a recipe item deducts only its components` |
| DEFECT-016 | POST-N1 | S1 | مُصلَح — بانتظار إعادة اختبار | مرتجع مختلط (صنف عادي + وجبة) يستبدل عكس تكلفة السطور العادية بتكلفة الخامات بدلاً من جمعهما | test/qa_e2e/posting_patch_regression_test.dart — `N1: mixed return = ordinary lines + materials` |
| DEFECT-017 | POST-N3 | S2 | مُصلَح — بانتظار إعادة اختبار | `deferAutoPost: true` يتخطى طلب الاعتماد (Phase 8.5) فتضيع موافقة فواتير البيع | test/qa_e2e/posting_patch_regression_test.dart — `N3: deferred posting still requests approval` |
| DEFECT-019 | POST-R5 | S1 | مُصلَح — بانتظار إعادة اختبار | فشل قيد البيع/المرتجع/إقفال الوردية يُبتلع ⇒ مستند بلا قيد | test/qa_e2e/accounting_atomicity_test.dart |
| DEFECT-020 | POST-WP8 | S2 | مُصلَح — بانتظار إعادة اختبار | معرّفات قيود المرتجعات من `String.hashCode` | test/unit/journal_entry_gid_stable_test.dart |
| DEFECT-021 | POST-N2 | S3 | مُصلَح — بانتظار إعادة اختبار | ثلاث قواعد لاختيار نقدي/آجل للفاتورة نفسها | test/unit/sale_settlement_kind_test.dart |
| DEFECT-018 | POST-R4 | S2 | مُصلَح — بانتظار إعادة اختبار (WP3b؛ المتبقي جانب المبيعات WP4/5) | نموذج أغراض الحسابات غير متّسق: أغراض مكرّرة على حساب واحد (4 أزواج)، سقوط صامت للرمز الافتراضي، إعادة توجيه صامتة من حساب تجميعي، تناقض نوع 4211/4212 | test/unit/account_purpose_audit_test.dart |
| DEFECT-026 | SEC-004 | S2 | مُصلَح — بانتظار إعادة اختبار | الأكواد المالية «واجهة فقط» (pos_payment_credit/card/multiple، modify_closed_period…) لا تُفرض على الخادم/الخدمة: POST /api/sales يقبل آجل/بطاقة/مختلط من مستخدم بلا الكود (200)، وeopenAccountingPeriodWithAudit تعيد فتح فترة مقفلة بلا فحص | test/qa_e2e/p0c_p0_gaps_test.dart:326-360 — [DEFECT-026] (4 حالات) |
| DEFECT-027 | SHF-002 | S3 | مُصلَح — بانتظار إعادة اختبار | حوار إغلاق الوردية يعرض «المتوقع» بنطاق المستخدم (includeAllUsers=false) بينما التسوية تخزّنه بنطاق الدرج كله: إن صرف/قبض مستخدم آخر من الدرج نفسه ظهر للكاشير فرق وهمي (المعروض 200 مقابل المخزَّن 100) | test/qa_e2e/consistency_invariants_test.dart:739 — [DEFECT-027] |
| DEFECT-028 | INV-009 | S3 | مُصلَح آلياً (المرحلة A) — بانتظار مراجعة القائد؛ B وC منفَّذتان (C: التشفية وتكلفة الجرد)؛ D متبقية = DEFECT-096 | سند الإخراج يقيّم الوحدة بـinventory_balances.average_cost للمستودع بينما البيع/المتوسط العام بـproducts.cost_price؛ بعد تحويل بين مستودعات ثم شراء يتباعد الاثنان (61.215 مقابل 61.250) فتُقيَّد الوحدة نفسها بتكلفتين مختلفتين | test/qa_e2e/cost_basis_outbound_test.dart؛ test/qa_e2e/consistency_invariants_test.dart — [DEFECT-028] |
| DEFECT-029 | PUR-006 | S3 | مُصلَح — بانتظار إعادة اختبار | تجاوز حد ائتمان المورد بـoverride_credit_limit لا يعمل في فاتورة الشراء (المسار المحلي): PurchasesRepositoryImpl.createInvoice لا يمرّر userId إلى createPurchaseInvoice فيرى الحارس `null` ويرفض حامل الصلاحية ولا يُسجَّل التجاوز | test/qa_e2e/p0c_p1_test.dart — [DEFECT-029] |
| DEFECT-030 | SYNC-REJ | S2 | مُصلَح — بانتظار إعادة اختبار | وضع العميل: `tryOrQueue` يعامل أي استثناء من الخادم «خادم غير متاح» ويصفّ الكتابة في صندوق الصادر حتى لو كان **رفضاً نهائياً** (403 permission_denied، 422 محاسبي/تحقق، 409، 400) ⇒ لا يُخبَر الكاشير، والبيع/السند يبقى محلياً كأنه مقبول، والصندوق يعيد المحاولة 10 مرات ثم dead-letter | test/unit/server_rejection_queue_test.dart · test/e2e_fleet/f12_server_rejection_test.dart — `[DEFECT-030]` |
| DEFECT-031 | SYNC-PAY | S2 | مُصلَح — بانتظار إعادة اختبار | `POST /api/sales/payment`: إعادة إرسال تحصيل **طُبِّق فعلاً** (ضاع الجواب أو أعاده الصندوق) تُرفض 422 `PAYMENT_EXCEEDS_REMAINING` لأن فحص المتبقي يسبق فحص التكرار بـ`globalId` (الفاتورة صارت مسدَّدة) — كان الخطأ مخفياً لأن `tryOrQueue` يصفّ الرفض؛ وبعد إصلاح DEFECT-030 ظهر في F2.1 | test/e2e_fleet/f02_data_flow_test.dart — F2.1 (التحصيل المكرر) |
| DEFECT-022 | POST-L1 | S1 | مُصلَح — بانتظار إعادة اختبار | قيد مرتجع الوجبة على مسار الخادم (`POST /api/sales/return` وشق المردود في الاستبدال) يُبنى بتكلفة السطر لا بصفوف الاستهلاك، ويُعيد وحدة الوجبة الجاهزة للرف | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-023 | POST-L2 | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع تالف لوجبة يُعيد الخامات ولا يسجّل خسارة | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-024 | POST-L3 | S1 | مُصلَح — بانتظار إعادة اختبار | تحويل أمر البيع إلى فاتورة لا يستهلك مكوّنات الوصفة (يخصم الوجبة الجاهزة بدلها) | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-025 | POST-L4 | S2 | مُصلَح — بانتظار إعادة اختبار (جزئي — انظر المتبقي) | وضع العميل: فاتورة غير-POS تخصم الوجبة الجاهزة محلياً بينما الخادم يستهلك مكوّناتها | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-068 | SERVER-TRUST-PURCHASE-RETURN | S1 | مُصلَح — بانتظار إعادة اختبار | مرتجع المشتريات يثق بتكلفة الوحدة وإجمالي الرد المالي من العميل | test/qa_e2e/server_trust_test.dart |
| DEFECT-069 | SERVER-TRUST-PARTY-BALANCE | S1 | مُصلَح — بانتظار إعادة اختبار | إنشاء/تعديل الطرف يكتب `parties.balance` من الطلب بلا قيد محاسبي | test/qa_e2e/server_trust_test.dart |
| DEFECT-070 | SERVER-TRUST-WH-TAX | S2 | مُصلَح — بانتظار إعادة اختبار | ضريبة فاتورة شراء هاتف المستودع تتجاهل إعفاء الصنف وتُحسب قبل الخصم | test/qa_e2e/server_trust_test.dart |

| DEFECT-072 | TRIAL-NOT-ENFORCED | S1 | مُصلَح — بانتظار إعادة اختبار | نسخ التسليم لم تكن «تجريبية» فعلاً: الحدود خلف `AppConfig.isDemo` (IS_DEMO لا يمرّره أي سكربت)، وحدّ الفواتير 200 ولا حدّ للقيود ولا فرض في البيع/الشراء/القيد/API | test/unit/trial_limits_test.dart |
| DEFECT-073 | RETURN-GRANT-BASIC-CASHIER | S3 | مُصلَح — بانتظار إعادة اختبار | `sales_return_create` كان منحة افتراضية للكاشير الأساسي (قرار المالك: يطلب موافقة مدير) | test/unit/role_grant_matrix_test.dart, test/unit/api_sales_handler_perm_gates_test.dart |
| DEFECT-061 | PHONE-PAYMENT-CAPABILITY | S2 | مُصلَح — تأكّد على الهاتف | وسائل الدفع الست وموافقة المدير في هاتف الكاشير | test/http_e2e/j13_phone_payments_http_test.dart |
| DEFECT-062 | PHONE-RETURN-CAPABILITY | S2 | مُصلَح — تأكّد على الهاتف | البحث عن فاتورة واختيار كميات وسبب ورد نقدي/ذمة وموافقة المدير | mobile_pos/test/returns_page_test.dart |
| DEFECT-064 | PHONE-NUM-FORMAT | S3 | مُصلَح — تأكّد على الهاتف | رقم الفرع والطرفية والعداد الدائم بدلاً من LOCAL | mobile_pos/test/device_invoice_number_test.dart |
| DEFECT-074 | SALE-RECEIVING-SAFE-ACCOUNT | S1 | مُصلَح — بانتظار إعادة اختبار | قيد Click في خزنة بنك كان يُدين حساب Click الافتراضي لا حساب الخزنة | test/qa_e2e/sale_receiving_safe_account_test.dart |
| DEFECT-075 | PHONE-WH-ARABIC-CATALOG | S2 | مُصلَح — بانتظار إعادة اختبار | بحث المستودع العربي عن أصناف غير محملة لا يطبّع النص ولا يحمل كتالوجاً كاملاً | test/qa_e2e/warehouse_item_catalog_test.dart, mobile_warehouse/test/wh_item_catalog_test.dart |
| DEFECT-076 | PHONE-QTY-PRICE-GUARD | S2 | مُصلَح — تأكّد على الهاتف | الهاتف يرسل كمية السطر مكان معامل الوحدة فيرفض سعر الكتالوج ويضاعف خصم المخزون | test/qa_e2e/phone_sale_quantity_test.dart, test/http_e2e/j15_phone_quantity_http_test.dart, mobile_pos/test/phone_round3_regression_test.dart |
| DEFECT-077 | PHONE-SALE-FONT-OVERFLOW | S3 | مُصلَح — بانتظار إعادة اختبار | رسالة رفض طويلة ولوحة المفاتيح تتجاوزان تخطيط بيع الهاتف | mobile_pos/test/phone_round3_regression_test.dart, mobile_pos/test/phone_payment_return_keyboard_test.dart, mobile/test/phone_keyboard_layout_test.dart, mobile_warehouse/test/phone_keyboard_forms_test.dart |
| DEFECT-078 | PHONE-SALE-SEARCH-IME | S2 | قيد التحقق — الكاشير والماسح متحققان؛ المندوب على الهاتف معلّق | حقل بحث شاشة البيع (كاشير والمندوب) وحقل الباركود اليدوي لا يقبلان الإدخال بلوحة المفاتيح الفعلية؛ التطبيق يخفي IME بعد ~320ms | mobile_pos/lib/screens/sale_phone_layout.dart:19, mobile/lib/screens/phone_sale_workspace.dart:11 |
| DEFECT-080 | TRIAL-PLACEHOLDER-PRODUCT | S1 | مُصلَح — بانتظار إعادة اختبار | الصنف البديل التلقائي في API يتجاوز حصة 50 صنفاً بإدراج خام | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-081 | TRIAL-JOURNAL-SOURCE-TRUST | S1 | تصحيح بعد رفض المراجعة — بانتظار القائد | تزوير علم القيد الآلي أو مصدره يتجاوز حصة القيود عبر API وإعادة طابور الأوفلاين | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-082 | TRIAL-WAREHOUSE-REJECTION | S2 | تصحيح بعد رفض المراجعة — بانتظار القائد | رفض حصة الفواتير في مسارات المستودع يتحول من 402 نهائي إلى 500 قابل لإعادة المحاولة | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-083 | TRIAL-DESKTOP-MANUAL-SOURCES | S1 | تصحيح بعد رفض المراجعة — بانتظار القائد | أنواع سند القيد اليدوي في المكتب daily/adjustment/salary لا تُعدّ ولا يحرسها حد 50 | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-084 | TRIAL-TRANSFER-VOUCHERS | S2 | مُصلَح — بانتظار إعادة اختبار | سند التحويل المحاسبي يتجاوز حصة 50 قيداً يدوياً عبر DAO وAPI وإعادة صندوق الصادر | [trial_transfer_vouchers_test.dart](<test/qa_e2e/trial_transfer_vouchers_test.dart>) |
| DEFECT-085 | PHONE-SALE-STALE-SHIFT | S3 | مُصلَح — تأكّد على الهاتف | العودة من تبويب الوردية إلى البيع لا تحدث حالة الوردية فيبقى تنبيه checkout قديماً | [sale_shift_visibility_test.dart](<mobile_pos/test/sale_shift_visibility_test.dart>) |
| DEFECT-086 | PHONE-REPAIR-SHIFT-RECOVERY | S2 | مُصلَح آلياً — بانتظار إعادة اختبار الهاتف | تعافٍ بإغلاق مدير الفرع من سطح المكتب بصلاحية وعدّ نقدي وسبب؛ لا استعادة أو تبنٍّ ذاتي | [PG: إقران/عجز/زيادة/صلاحية/تنظيف وفتح لاحق](<test/http_e2e/j22_repaired_shift_recovery_http_test.dart>)؛ [الهاتف البرمجي](<mobile_pos/test/shift_flow_test.dart>)؛ لا هاتف فعلي. مراجعة/تحقق (D:\qa\logs\086_*): الاختبارات المتأثرة ملفاً ملفاً 17/17 خضراء، structural 927، analyze lib ملاحظتان معروفتان فقط، mobile_pos 409 + analyze نظيف، HTTP/PG 61 ناجحاً وفشل واحد غير مرتبط (J11.2 «صنف أ غير متوفر في أي مستودع»؛ نجح 5/5 عند إعادته منفرداً — تذبذب) ؛ اختبار j22 بما فيه إعادة /api/shifts/close المكرر أخضر. انحدار أُصلح لاحقاً (المجموعة الكاملة 20261119a): إغلاق المدير العام (hasSystemAdminBypass) وردية كاشير من سطح المكتب عبر posClosingControllerProvider توقف (resolvedShiftId=null → test/integration/shift_close_variance_never_blocked_test.dart 4 حالات) لأن استبدال شرط isOriginallyAdmin بفحص pos_shift_force_close وحده أسقط bypass المدير العام، ولأن recoverableShiftsProvider (autoDispose) كان يُتلَف أثناء الانتظار حين يُقرأ بلا مستمع؛ أُصلح بـcanSelectOthersShiftProvider (bypass أو الصلاحية) وkeepAlive أثناء الحساب، وبقي الإغلاق الاعتيادي ممنوعاً للوردية المقترنة بـM1 ولوردية غير مملوكة لمن لا يملك الصلاحية؛ اختبار جديد test/integration/shift_close_ownership_test.dart |
| DEFECT-087 | PHONE-QUICK-SALE-CHECKOUT-LABEL | S3 | مفتوح — مثبت على vivo | عند خط1.3 يُقص السطر الثاني من زر «معاينة السعر» مع اللوحة وبدونها | [دليل الجولة11](<D:/qa/phone_round11/manual/001_pos_gboard_settled.png>)؛ لا إصلاح |
| DEFECT-093 | PHONE-LINE-DISCOUNT | S3 | متحقق بطلب من HONOR عبر curl؛ واجهة الخصم غير متاحة | خصم السطر يُحتسب مرتين في _m1PosSale ← 422 totals_mismatch | [جولة13](<.agents/qa/phone_e2e_report.md>)؛ [عقد M1](<test/integration_devices/m1_pos_line_discount_contract_test.dart>)؛ [HTTP/PG j16](<test/http_e2e/j16_phone_line_price_discount_http_test.dart>) |
| DEFECT-094 | M1-WAREHOUSE-SCOPE-500 | S3 | مُصلَح آلياً — بانتظار إعادة اختبار الهاتف | اختيار أول مستودع بلا ترتيب؛ معاينة ناجحة ثم إنشاء 500 عند وجود الصنف في مستودع آخر مسموح | [طلب الإنشاء](<D:/qa/phone_round13/attempt2-discount-create-request.json>)؛ [الرفض500](<D:/qa/phone_round13/attempt2-discount-create-response.json>) |
| DEFECT-095 | UPGRADE-GID-ACCOUNT | S4 | مفتوح — للقائد (لم يُصلَح) | ترقية 196→200 على نسخة المالك: حساب «بضاعة بالطريق» (1138) يُنشأ عند الإقلاع بلا `global_id` فيخالف ثابت I9 (عدد الحسابات بلا global_id يزيد 180→181) | [tool/owner_db/run_upgrade_headless.ps1](<../../tool/owner_db/run_upgrade_headless.ps1>) — نتائج تحت `D:\qa\owner_db_copy\20261120-063449\results\` |
| DEFECT-096 | COGS-CREDITS-GENERIC-INVENTORY | S3 | مُصلَح آلياً (المرحلة B) — بانتظار مراجعة القائد؛ C/D والتكلفة المحمّلة مفتوحة | قيد تكلفة المبيعات (بيع/مرتجع بيع، عميل وخادم) يدائن/يمدّن حساب المخزون العام 1136 لكل أنواع الأصناف بدل حساب نوع الصنف الذي قُيِّد عليه الشراء (1131 خام / 1134 تام): يتضخّم 1134 ويصير 1136 سالباً رغم صحة المجموع | [defect_028_design.md §2-4](<defect_028_design.md>)؛ test/integration/cogs_by_inventory_type_test.dart؛ test/integration/inventory_reclassification_test.dart |
| DEFECT-101 | PURCHASE-FACTORY-GENERIC-INVENTORY | S4 | مفتوح — اكتُشف أثناء DEFECT-096 | JournalEntryFactory.generatePurchaseAccountingEntry يقيّد كل مدين المخزون على inventory (1136) لكل الأنواع بخلاف purchase_dao الذي يقيّد بالنوع؛ لا مستدعي له في lib/ سوى الاختبارات (عبر AccountingService) فأثره الفعلي معدوم اليوم | [journal_entry_factory.dart](<../../lib/services/journal_entry_factory.dart>) |
| DEFECT-102 | SYNC-FY-GID | S2 | مُصلَح — بانتظار إعادة اختبار | سنة مالية محلية باقية بمعرّف مختلف عن الخادم: الفترات تفشل (FK 787) أو تُربط بسنة خاطئة؛ الخادم صار يرسل globalId للسنة وfiscalYearGlobalId للفترة والعميل يحوّلهما (اختبار f14) |
| DEFECT-103 | PERF-SALE-SCALING | S2 | مُصلَح جزئياً (المرحلة 1: B وC وD وحلقة الخادم؛ المرحلة 2 (أ٢): A بفهرس مغطٍّ — البيعة 579→114 ms؛ الخطوتان 2–3 2026-11-22: سدّ فجوات G1–G3 + توحيد تعريف الرصيد + حارس تسوية مدمج) — المتبقي: (ب) التراكمي اختياري، وبانتظار قرار القائد/إعادة اختبار | زمن حفظ فاتورة البيع يزداد خطياً مع حجم القاعدة (0.17 ث عند 8 آلاف فاتورة ← ≈1 ث عند 15 ألفاً): مسوح كاملة لـ`journal_entries.entry_number` و`sales_invoices.invoice_number` و`MAX(order_number) WHERE created_at` وإعادة SUM لكل رصيد حساب ساخن | test/unit/sale_hot_path_query_plan_guard_test.dart · test/unit/server_invoice_number_equivalence_test.dart · tool/perf/sale_latency_probe.ps1 |
| DEFECT-104 | WS-JOURNAL-DELETE-FLAG | S3 | مُصلَح آلياً — بانتظار مراجعة القائد | كان حدث الحذف المدفوع عبر WebSocket يكتب deleted_at وحده (UPDATE عام لأي جدول) فيبقى القيد is_deleted = false ومحتسَباً في الأرصدة. الآن يُكتب deleted_at وis_deleted معاً وتُعاد أرصدة الحسابات بالدالة المشتركة، وكذلك sales_invoices/purchase_invoices/payments/purchase_returns، ومسار delta_pull العام. التفاصيل في قسم DEFECT-104 أسفل الملف | [soft_delete_flag.dart](<../../lib/services/soft_delete_flag.dart>)؛ [ws_record_deleted_flag_test.dart](<../../test/unit/ws_record_deleted_flag_test.dart>)؛ [soft_delete_flag_pair_test.dart](<../../test/structural/soft_delete_flag_pair_test.dart>) |
| DEFECT-105 | INV-03-PARTY-SIGN-ANY | S4 | مُصلَح آلياً — بانتظار مراجعة القائد | كان INV-03 في المولّد الاصطناعي يقبل أي إشارة (+g) وبسماحية 0.01 فيمرّ رصيد طرف معكوس. صار بالإشارة (عميل +gl، مورد −gl) وبسماحية 0.001 من دالة واحدة؛ لم يظهر انحراف حقيقي في المولّد (small: 38 طرفاً، 0 انحراف) | [sd_invariants.dart](<../../tool/synthetic_db/sd_invariants.dart>)؛ [party_invariant_sign_test.dart](<../../test/tool/party_invariant_sign_test.dart>) |
| DEFECT-106 | STOCK-ADJ-JE-SWALLOW-AND-TYPE | S3 | مُصلَح آلياً — بانتظار مراجعة القائد | `applyStockAdjustment` (تسوية جرد بكميات فعلية) كان يرحّل قيده بمفتاح (inventory_audit، warehouseId) فيبتلع حارس التكرار كل تسوية ثانية على المستودع نفسه (المخزون يتغيّر بلا قيد)، ويقيّد كل الأنواع على 1136 بدل حساب نوع الصنف (الثابت R11). كشفه فشل synthetic_db_test بعد منتصف الليل (INV-11 على 1131) — والمولّد أيضاً أسقط productType من كيان المرتجع. التفاصيل أسفل الملف | [operational_expenses_dao.dart](<../../lib/data/database/daos/operational_expenses_dao.dart>)؛ [inventory_account_resolver.dart](<../../lib/data/database/account_purposes/inventory_account_resolver.dart>)؛ [stock_adjustment_by_type_test.dart](<../../test/unit/stock_adjustment_by_type_test.dart>)؛ [synthetic_db_dates_test.dart](<../../test/tool/synthetic_db_dates_test.dart>) |
| DEFECT-107 | STARTUP-JE-REPAIR-QUADRATIC | S1 | مُصلَح آلياً — بانتظار مراجعة القائد | `repairAllMissingInvoiceJEs` و`repairFailedDeliveryAutoposts` (إقلاع، خطوة 6/6b بعد «Fiscal year OK») كانتا `NOT EXISTS` مترابطاً على journal_entries؛ وبعد فهرس `idx_journal_entries_is_deleted` (أ٢) يختاره المخطِّط (بلا ANALYZE) فيمسح ~كل القيود لكل فاتورة: O(N×M). على 39,911 فاتورة/77,883 قيداً علق الإقلاع >30 دقيقة (إنتاجي: يصيب أي عميل كبير). صارت `NOT IN` غير مترابط: 244ms، والترقية الكاملة 57s. |
| DEFECT-097 | PICPOS-A4-DISPLAYED-TOTAL | S2 | مُصلَح آلياً (مبيعات + مشتريات + شاملة الضريبة + سطر مُطفأ — قرارات المالك 2026-11-20) | إجمالي شاشة A4 ومعاينتها يطرح خصم الفاتورة بعد الضريبة والمحرك قبلها (104 ≠ 102.600) | [القسم](<#defect-097--إجمالي-شاشة-فاتورة-مبيعات-a4-ومعاينتها--الإجمالي-المحفوظ-حين-يجتمع-خصم-فاتورة-وضريبة-s2--مالي--مصلح-آليا-للمبيعات>)؛ [الاختبار](<test/integration/picpos_invoice_displayed_total_matches_saved_test.dart>) |
| DEFECT-098 | PICPOS-A4-PRINT-PHONE | S4 | مُصلَح آلياً | طباعة A4 المحفوظة لا تمرّر هاتف العميل | [الحارس](<test/structural/sales_invoice_a4_print_passes_customer_phone_test.dart>) |

## ملاحظات ليست عيوباً (انحراف كتالوج / قرار مالك)

| المرجع | ما وُجد | الحكم |
|---|---|---|
| MST-010 | الكتالوج: «`pos_exchange` غير ممنوحة للكاشير فيُطلب اعتماد مدير». الفعلي: البذر يمنحها للكاشير الأساسي (`database_seeder_permissions.dart:801`، قرار 2026-08-19، رغم غيابها من `RoleGrantMatrix['كاشير']`) | الكتالوج متقادم — حدِّث الكتالوج؛ الاختبار يثبّت السلوك الفعلي. (تباين بين البذر والمصفوفة: يُنصح بتوحيدهما) |
| MST-003 | الكتالوج: «مقابل 4,500 دائن `313`». الفعلي: سند الافتتاحي يُدائن حساب `capital` (`inventory_service.dart:32`) | مقصود (كُتب بقرار حقوق ملكية) — حدِّث الكتالوج |
| MST-014 | الكتالوج: «إجمالي مبيعات 760». كان الفعلي 560 (الفاتورة المرتجعة كلياً مستبعدة) | أُصلح (DEFECT-003): تقرير المبيعات الآن 760/3 فواتير، مرتجعات 380، صافٍ 380 = الأستاذ؛ ربح التقرير 100 = ربح الأستاذ (DEFECT-004) |
| MST-012 | الملخص مطابق للكتالوج (مبيعات نقدية 560، مرتجعات نقدية 180، آجل 200، مرتجع آجل 200، متوقع 880) | مطابق ✔ |

---

## تفاصيل العيوب

### DEFECT-001 — خصم بلا `pos_discount` (S2 · SAL-014 · P0)
- **الوضع/البيئة:** S · `QaWorld` على `AppDatabase.forTesting` · HEAD `1178a476`. أثرُه على H+C: `api_sales_handler.dart:53` يفحص `sales_create` فقط (لا `pos_discount`) — **لم يُختبر عبر HTTP هنا**.
- **الخطوات:** 1) مستخدم بدور «كاشير» (لا يملك `pos_discount` — مؤكَّد في `[MST-004]`). 2) فتح وردية. 3) `SalesTransactionOrchestrator.completeSalesTransaction(SaleRequest(items:[A×1 @100, discountPercent: 50], userId: cashier))`.
- **المتوقع:** رفض (`SaleResult.failure` أو استثناء صلاحية) بلا أي أثر على المخزون/القيود/الخزنة.
- **الفعلي:** تُقبل الفاتورة بخصم 50% (لا فحص). الحارس موجود في الواجهة فقط (`lib/presentation/pos/widgets/cart_view.dart:449`، `picpos_cart_permissions.dart`).
- **الدليل:** `test/qa_e2e/mst_retail_chain_test.dart` — الحالة `[DEFECT-001]` داخل المجموعة `[MST-011]` (skip).
- **السبب الجذري (فرضية):** `lib/data/repositories/sales_transaction_orchestrator.dart:627` (`completeSalesTransaction`) لا تستعمل `permissionEnforcer`/`userHasPermission` أبداً؛ المسار نفسه تستدعيه الواجهة والـAPI والهاتف، فأي عميل بلا الواجهة يتجاوز الحارس.
- **مسارات مرتبطة للتدقيق (S2):** POS سطح المكتب، فاتورة A4، `api_sales_handler.dart` (H+C/الهاتف)، كاشير الهاتف، طلب البيع، الطاولات.

### DEFECT-002 — تعديل السعر بلا `pos_price_edit` (S2 · SAL-014 · P0)
- نفس المسار والسبب الجذري. الخطوات: سطر بـ`customPrice: 10` لصنف سعره 100 من كاشير بلا `pos_price_edit`. المتوقع رفض؛ الفعلي مقبول (فُحصت الواجهة فقط: `cart_item_tile.dart:453`، `picpos_cart_permissions.dart:46`).
- **الدليل:** الحالة `[DEFECT-002]` في `[MST-011]` (skip). **سبب جذري (فرضية):** `sales_transaction_orchestrator.dart:669-677` تقرأ `customPrice` دون فحص صلاحية.

### DEFECT-003 — تقرير المبيعات يطرح الفاتورة المرتجعة كلياً مرتين (S2 · RPT-001 · P0)
- **الخطوات (سلسلة MST):** بيع نقدي 460 (جزئي الإرجاع 100)، بيع آجل 200 ثم مرتجع كامل له، استبدال (بيع 100 + مرتجع 80).
- **المتوقع:** مبيعات − مرتجعات = صافي الإيراد في الأستاذ (380): إمّا (760 − 380) أو صافٍ متسق.
- **الفعلي:** `getSalesAnalytics.totalSales = 560` (الفاتورة 200 المرتجعة كلياً مستبعدة) و`getSalesReturnsAnalytics.total = 380` (تشمل مرتجعها 200) ⇒ 560 − 380 = 180 ≠ 380 في الأستاذ. الفاتورة الجزئية 460 تُحتسب كاملة ثم يُطرح المرتجع (سليم)، أما الكلية فمستبعدة ثم تُطرح مرة ثانية.
- **الدليل:** `[DEFECT-003]` في `mst_retail_chain_test.dart` (skip) + سطر الطباعة `[MST-014] sales=560.0/2 … returns=380.0/2 … netRev=380.0` في `[MST-014]` (يُظهر الأرقام الفعلية).
- **السبب الجذري (فرضية):** `lib/data/database/daos/sales_analytics_dao.dart:119-122` (`_voidedOrFullyReturnedExclusion` تستبعد `status='returned'`) مع `:1039-1105` (`getSalesReturnsAnalytics` من `safe_transactions` تعدّ مرتجع تلك الفاتورة). التعليق في `:114-115` يبرّر عدم استبعاد `partial_return` لكنه لا يعالج أن المرتجع الكلي يبقى في تقرير المرتجعات.
- **مسارات مرتبطة:** لوحة المبيعات/KPI، تقرير المبيعات اليومي (`getDailySalesForRange`)، تقرير المبيعات بالتصنيف (`getSalesBySaleType`).

### DEFECT-004 — ربح تقرير المبيعات لا يطرح المرتجعات (S3 · RPT-001 · P0)
- **الفعلي (السلسلة):** `totalCOGS = 340`، `totalGrossProfit = 220` بينما ربح الأستاذ (قائمة الدخل) = 100 (إيراد صافٍ 380 − تكلفة صافية 230 − تالف 50). المرتجعات الجزئية ومرتجع الاستبدال المعيب لا تدخل تكلفة/ربح تقرير المبيعات.
- **الدليل:** `[DEFECT-004]` (skip) + سطر `[MST-014] … cogs=340.0 gp=220.0 … netProfit=100.0`.
- **السبب الجذري (فرضية):** `sales_analytics_dao.dart:866-1025` (`getSalesAnalytics`) يجمّع من `sales_invoices`/`sales_invoice_items` للفواتير غير المستبعدة ولا يعكس المرتجعات.

### DEFECT-005 — لا سجل نشاط لفتح الوردية (S3 · SHF-001 · P0)
- **المتوقع (MST-005/016):** سجل نشاط لفتح وإغلاق الوردية باسم الكاشير. **الفعلي:** بعد `openShift` ثم `closeShiftWithAudit` لا توجد أي سطور `shift_open`/`shift_close` في `activity_logs`؛ ولا يوجد في الكود إجراء `shift_open` أصلاً (فقط `shift_open_override` عند فتح بإذن مدير: `picpos_pos_checkout_support.dart:185`). تسجيل الإغلاق في الواجهة وحدها (`pos_closing_controller.dart:758` → `log_sales.dart:53`)، فإغلاق عبر الخادم/الهاتف (`api_data_m1_pos_shifts.dart`) قد لا يُسجَّل — **لم يُتحقق منه**.
- **الدليل:** `[DEFECT-005]` (skip). **السبب الجذري (فرضية):** `treasury_shift_dao.dart:40` و`:134` لا يستدعيان `logActivity`.

### DEFECT-006 — المرتجع بلا فحص `pos_return` في الخدمة (S2 · SAL-014/RET · P0)
- **الخطوات:** كاشير باع 2A ثم سُحبت `pos_return` من دوره (تسري فوراً — مؤكَّد في الاختبار) ثم `processSalesReturn` لـ1A.
- **المتوقع:** رفض بلا أثر. **الفعلي:** `true` (مرتجع نُفِّذ). **الدليل:** `[DEFECT-006]` (skip) — تم التحقق بـ`--run-skipped`: يفشل بـ«مرتجع بلا pos_return نفّذ: true».
- **السبب الجذري (فرضية):** `lib/data/repositories/returns_repository_impl.dart:138` بلا `userHasPermission`؛ الـAPI يفحص `sales_return_create` (`api_sales_handler.dart:485`) لا `pos_return`.

### DEFECT-007 — الاستبدال بلا فحص `pos_exchange` في الخدمة (S2 · SAL-014/RET · P0)
- نفس المنهج مع `processExchange`. **الدليل:** `[DEFECT-007]` (skip) — تم التحقق بـ`--run-skipped`: يفشل بـ«استبدال بلا pos_exchange نفّذ: Instance of 'ExchangeResult'».. **السبب الجذري (فرضية):** `lib/data/repositories/exchange_repository_impl.dart:192` بلا فحص صلاحية (يستدعي `processSalesReturn` و`completeSalesTransaction` وكلاهما بلا فحص).

### DEFECT-010 — بيع بلا عميل بدفع ناقص/آجل يُنشئ مديونية بلا طرف (S2 · SAL-004 · P0)
- **الخطوات:** كاشير بوردية مفتوحة، `SalesTransactionOrchestrator.completeSalesTransaction` بلا `customerId`: (أ) `paymentMethod: mixed`، إجمالي 200، `cash:100 bank:50 paid:150`؛ (ب) `paymentMethod: credit`، `paid:0`.
- **المتوقع:** رفض بلا أثر (لا ذمة بلا طرف؛ «آجل» يستلزم عميلاً). **الفعلي:** تُقبل الفاتورة (`status=pending`, `paid=150`)، والقيد يُدين `1121` بالمتبقي (50 / 100) بلا `party`؛ `getPartyBalanceMismatches()` فارغ لأن لا طرف، فيصير `1121` في الأستاذ > مجموع أرصدة العملاء ولا كشف يظهر فيه المبلغ (ذمة لا يمكن تحصيلها من أي عميل).
- **الدليل:** `test/qa_e2e/p0b_money_stock_test.dart:76` و`:87` (skip، فُحص بـ`--run-skipped` فيفشل بـ«Expected: true Actual: false»).
- **السبب الجذري (فرضية):** `lib/data/repositories/sales_transaction_orchestrator.dart:778` فحص الحد الائتماني يقتصر على `customerId != null`، ولا فحص يشترط عميلاً عند `paidAmount < total`/`credit` (الواجهة وحدها تمنع؛ API الخادم/الهاتف يصلان لنفس الخدمة).

### DEFECT-011 — أرقام عروض الأسعار تتكرر بعد حذف عرض (S3 · QUO-001 · P0)
- **الخطوات:** حفظ 3 عروض (`Q-<date>-1..3`)، حذف الأول (`deleteQuotationAndItems`)، حفظ عرض رابع.
- **المتوقع:** رقم فريد (`Q-<date>-4`). **الفعلي:** `Q-<date>-3` مكرر (الأرقام: `[…-2, …-3, …-3]`) — رقمان متطابقان في القائمة/الرسالة/الطباعة (مصدر شكوى «الرقمان المختلفان» T02 وعكسها: الرقم الواحد لمستندين).
- **الدليل:** `test/qa_e2e/p0b_flows_test.dart:76` (skip، فُحص بـ`--run-skipped`).
- **السبب الجذري (فرضية):** `lib/data/repositories/drift_quotations_repository.dart:58-63` يولّد الرقم من `count(*)+1` (التعليق في الكود نفسه: «better to use a sequence»)، و`lib/data/database/tables/quotation_tables.dart:8` بلا `unique()` على `quotation_number` فلا يفشل الإدخال المكرر.

### DEFECT-012 — مرتجع بطاقة/مختلط يخالف خزنة البنك الأستاذ (S2 · TRS-008 / RET-011 · P0)
- **الخطوات:** بيع 2A مختلط (نقد 120 + بنك 80) ثم `processSalesReturn` لـ1A (100)؛ أو بيع بطاقة 300 ثم مرتجع 1A (100).
- **المتوقع:** الاسترداد يخرج من خزنة البنك **ويُقيَّد على حساب تلك الخزنة** (`111-0000N`) فيتطابق رصيدها مع حسابها. **الفعلي:** رصيد خزنة البنك ينقص (80→40) لكن القيد يُدائن `1113` (الحساب المعيَّن «bank») فتبقى حركة حساب الخزنة في الأستاذ 80 (والبطاقة: خزنة −100 مقابل أستاذ 0) — فرق دائم بين الخزنة والأستاذ وفي مراجعة الأرصدة TRS-008؛ والبيع نفسه يُقيَّد على حساب الخزنة فالمعاملة غير متناظرة.
- **الدليل:** `test/qa_e2e/p0b_flows_test.dart:220` و`test/qa_e2e/p0b_hunt_test.dart:104` (skip، فُحصا بـ`--run-skipped`: «differs by 40 / 100»). أسطر قيد المرتجع المشاهدة: `4211 مدين 100 · 111-00001 دائن 60 · 1113 دائن 40`.
- **السبب الجذري (فرضية):** `lib/data/database/daos/accounting_autopost_sales_return_dao.dart:199-204` يحلّ `bankAccount` من الربط العام `bank` (`1113`) بينما النقد يمرّ عبر `_resolveReturnCashSafeAccount` (:188-198) الذي يحلّ حساب الخزنة الفعلية؛ لا نظير له للبنك.

### DEFECT-013 — شراء بكمية صفر أو بتكلفة صفر يُقبل في الخدمة (S3 · PUR-005 · P0)
- **الخطوات:** محاسب (بمنح `purchases_cost_edit`) `PurchasesRepository.createInvoice` بصنف كمية 0 / أو كمية 10 بتكلفة 0 (صنف رصيده 50 بتكلفة 60).
- **المتوقع:** رفض بلا أثر (كما يفعل API: 422). **الفعلي:** (أ) كمية 0 ⇒ فاتورة فارغة تُنشأ (`id=1`)؛ (ب) تكلفة 0 ⇒ تُقبل وتهبط التكلفة المتوسطة من 60 إلى 49.83 (المتوسط المرجّح على 60 وحدة). الكمية السالبة تُرفض عرَضاً برسالة «الخصم أكبر من إجمالي الفاتورة».
- **الدليل:** `test/qa_e2e/p0b_flows_test.dart:278` و`:291` (skip، فُحصا بـ`--run-skipped`). **ملاحظة:** البضاعة المجانية قد تكون حالة عمل مشروعة — قرار المالك؛ الكتالوج PUR-005 يقول «رفض 422».
- **السبب الجذري (فرضية):** `lib/data/repositories/purchases_repository_impl.dart:41` (`createInvoice`) بلا تحقق `quantity > 0`/`unitCost > 0` الموجود في معالج API (`api_purchase_handler`).

---

## الإصلاح (2026-11-13) — بانتظار إعادة اختبار المختبِر

الاختبارات: كل حالات `skip` السبع أُزيل عنها `skip` في `test/qa_e2e/mst_retail_chain_test.dart` وصارت اختبارات انحدار (40 حالة خضراء)، + `test/qa_e2e/service_permission_enforcement_test.dart` (12 حالة: مرفوض/مسموح/بموافقة مسؤول/مدير النظام/خصم عرض تلقائي).

### DEFECT-001 / 002 — إنفاذ `pos_discount` / `pos_price_edit` في الخدمة
- **الجذر:** الحارس في الواجهة وحدها؛ `completeSalesTransaction` (القمع الواحد) بلا فحص.
- **الإصلاح:** `lib/data/repositories/sale_permission_gate.dart` (`SalePermissionGate`) تُنادى أول `completeSalesTransaction`: خصم سطر/نسبة فاتورة/مبلغ فاتورة ⇒ `pos_discount`؛ سعر خارج الكتالوج (أي مستوى سعر أو سعر وحدة للصنف، مرجعه قاعدة البيانات لا الطلب) ⇒ `pos_price_edit`؛ مرتجع سريع بلا فاتورة ⇒ `pos_return` أو `pos_exchange`. الرفض = `SaleResult.failure('permission_denied:<code> — …')` بلا أثر. مدير النظام يتجاوز عبر `userHasPermission`.
- **موافقة المسؤول:** `SaleRequest.approverUserId` (يُتحقق أنه غير الطالب ويملك الكود) أو `ManagerApprovalLedger` (`lib/services/manager_approval_ledger.dart`) الذي يملؤه `ManagerApprovalDialog` عند نجاح الموافقة (مربوط بالطالب، 30 دقيقة، يُمسح عند الخروج). `SaleRequest.permissionsPreVerified` لمستندات المندوب من السحابة (`cloud_document_poster`).
- **غير مُحجوب:** سطر عرض تلقائي (ملاحظة «عرض:»)، سعر العرض المجاني، إضافات المعدِّلات، أسعار عرض السعر المحوَّل وخصوماته ما لم تتجاوزه.
- **مسار API/الهاتف:** `server_price_discount_guard.dart`: أي خصم بلا `pos_discount` ⇒ 403 (`discountNotPermitted`)، وسعر أقل من كل مستويات الكتالوج بلا `pos_price_edit` ⇒ 403 (`priceBelowCatalog`) إلا سطر عرض تلقائي؛ ويُمرَّر `X-Approval-Proof` كما كان.
- **الواجهة:** نموذج فاتورة A4 (PicPos) يعرض حوار موافقة المسؤول ثم يعيد الطلب (`sale_approval_retry.dart`).

### DEFECT-006 / 007 — `pos_return` / `pos_exchange` في الخدمة
- `ReturnsRepositoryImpl.processSalesReturn` يرمي `PermissionDeniedException('pos_return')` (شقّ مردود الاستبدال يقبل `pos_exchange`)؛ `ExchangeRepositoryImpl.processExchange` يرمي `PermissionDeniedException('pos_exchange')` قبل أي قراءة/كتابة. `approverUserId` / الدفتر كما أعلاه؛ مساراتا السحابة وأوامر الإدارة تمرّران `permissionsPreVerified`. الافتراضات في البذر لم تتغير.

### DEFECT-003 — قاعدة موحّدة للمبيعات/المرتجعات
- **القاعدة:** المبيعات (GROSS) = كل الفواتير غير الملغاة/المعدومة **بما فيها المرتجعة كلياً**؛ المرتجعات = مرتجعات الفترة بتاريخ المرتجع؛ الصافي = المبيعات − المرتجعات = صافي إيراد الأستاذ؛ الملغى خارج الطرفين.
- **الإصلاح:** `sales_analytics_dao.dart` الدالة `_voidedExclusion` (كانت `_voidedOrFullyReturnedExclusion`) لا تستبعد `returned` — تشمل كل تقارير المبيعات (التحليلات، اليومي، حسب النوع، KPI، الورديات…)؛ و`sales_dao.getSalesByDateRange(revenueOnly)` يضم المرتجعة كلياً فيبقى طرح المردود لكل فاتورة معروضة (`clampedReturnedTotal`) مرة واحدة.
### DEFECT-004 — ربح/تكلفة التقرير صافيان من المرتجعات
- `getSalesAnalytics(profitNetOfReturns: true)` يطرح مرتجعات الفترة من الإيراد ومن التكلفة بقيمتها المجمّدة من قيود `sales_return`، ويضيف عجز المرتجع التالف (`sales_return_damaged`) إلى التكلفة (`getReturnsLedgerForPeriod` في `sales_returns_ledger_dao.dart`). شاشة تقرير المبيعات التفصيلي تمرّر `false` لأنها تحسم لكل فاتورة معروضة.
### DEFECT-005 — سجل نشاط الوردية من الخدمة
- `treasury_shift_dao.dart`: `openShift` يكتب `shift_open`، و`closeShiftWithAudit` يكتب `shift_close` (مستخدم، رقم الوردية، فرع، رصيد افتتاحي / متوقَّع / فعلي / فرق) مرة واحدة؛ وأُزيل تسجيل الواجهة المكرر (`pos_closing_controller.dart`). كل مداخل الخادم/API/الهاتف تمرّ بهذه الدوال.

### إصلاحات الدفعة 2 (بانتظار إعادة اختبار)
- **DEFECT-010:** حارس واحد `lib/data/repositories/sale_credit_party_guard.dart` يُنادى من `SalesTransactionOrchestrator.completeSalesTransaction` (POS، A4، المندوب، الطاولات، شق البيع في الاستبدال، تحويل العرض) ومن `POST /api/sales` و`_applyExchangeSale` (وكاشير الهاتف عبره) ومن `convertSOToInvoice`: أي باقٍ غير مسدَّد > 0 بلا عميل حقيقي (أو العميل النقدي) ⇒ رفض `customer_required_for_credit` بلا أثر (422 على API).
- **DEFECT-011:** ترقيم بأكبر لاحقة رقمية + 1 (`lib/core/utils/document_number_utils.dart`) داخل معاملة المستودع مع إعادة ترقيم عند التصادم، ويُفرض في معالج الخادم؛ ويشمل أوامر البيع/الشراء. بلا فهرس فريد (لا تغيير مخطّط). متبقٍّ بنمط count+1: MFG (manufacturing_dao:317) وBUT (manufacturing_v180_dao:224) وأوامر المطبخ (kitchen_dao:70) وكود المنتج (product_crud_dao:311).
- **DEFECT-012:** الجزء البنكي من مرتجع المبيعات يُقيَّد على حساب خزنة البنك الفعلية (`accounting_autopost_sales_return_dao.dart`)؛ وبالتدقيق: استرداد مرتجع المشتريات (نقدي/بنكي) صار على حساب الخزنة المستلِمة (`accounting_autopost_purchase_return_dao.dart`).
- **DEFECT-013a:** رفض كمية ≤ 0 في `PurchasesRepositoryImpl.createInvoice`. **013b (تكلفة صفر): مغلق بقرار المحاسب: مسموح، يخفض المتوسط المرجح** (2026-11-14، قرار 22) — انظر القسم «قرارا المحاسب 22 و27» أدناه؛ أُعيدت كتابة الاختبار `p0b_flows_test.dart` [PUR-005] وأُزيل `skip`.

---

## ترقيع الترحيل (WP2 / WP2b) — بانتظار إعادة اختبار المختبِر

التصميم: `.agents/qa/posting_engine_design.md` (A.1، A.2). الاختبارات: `test/qa_e2e/posting_patch_regression_test.dart` (فشل 8 منها على الكود القديم، ونجحت كلها بعد الإصلاح؛ والذهبيات للصنف العادي تمرّ قبل الإصلاح وبعده عمداً).

### DEFECT-014 — قيد بيع الوجبة على مسار الخادم بلا تكلفة الخامات (S1 · R1)
- **الخطوات:** `POST /api/sales` (أو شق البيع في `POST /api/sales/exchange`) لـ12 وجبة بمعادلة `always_auto_deplete` بسعر 50 (تكلفة دفترية للوجبة 20، خامتها 11.02)، نقداً ثم آجلاً.
- **المتوقع:** قيد واحد: مدين التكلفة = دائن المخزون = Σ تكلفة الخامات المجمّدة (132.24)، والمدين = الدائن.
- **الفعلي:** القيد يُكتب داخل `createSalesInvoice` (Phase 8) قبل صرف الخامات فيخرج بلا تكلفة الخامات (أو بتكلفة التام 240)، ثم يتخطى `autoPostCashSale` اللاحق بحارس الازدواج. والآجل لا يقرأ الاستهلاك أبداً.
- **الجذر:** `lib/services/api/api_sales_handler.dart:276` (postSale) و`:1131` (شق البيع في الاستبدال) بلا `deferAutoPost`؛ `lib/data/database/daos/accounting_autopost_documents_dao.dart:218-226` (الآجل يحسب من سطور الفاتورة وحدها).
- **الإصلاح:** `deferAutoPost: true` في الموضعين + `_postSaleJournalAfterConsumption` (`api_sales_post_support.dart`) تنادي `dispatchSaleAutoPost` (في `lib/data/database/daos/accounting_autopost_cash_sale_dao.dart` آخر الملف، نفس منطق Phase 8: آجل حين لا مدفوع وإلا نقدي) بعد الاستهلاك؛ و`autoPostCreditSale` يستعمل `saleCogsAmounts` (سطور عادية بلا المغطّاة + الخامات). مركز التكلفة يُمرَّر الآن للقيد (كان يُسقَط على هذا المسار).
- **الاختبار:** `posting_patch_regression_test.dart` — R1 (نقدي، آجل، إعادة المحاولة بنفس `globalId`، الاستبدال).

### DEFECT-015 — خصم مزدوج لصنف المعادلة (S1 · R2)
- **الخطوات:** بيع وجبة `trackInventory=true` بسياسة `always_auto_deplete`.
- **المتوقع:** تُخصم مكوّناتها فقط؛ رصيد الوجبة لا يتغير؛ تقييم المخزون = الأستاذ.
- **الفعلي:** تُخصم الوجبة نفسها (بلا دائن لقيمتها) وتُخصم مكوّناتها أيضاً؛ والمرتجع يعيد الاثنين.
- **الجذر:** `lib/data/database/daos/sales_mutations_dao.dart:409-441` (`adjustStock` للتام) + `manufacturing_dao.dart:1210-1211` (استهلاك المكوّنات كاملاً).
- **الإصلاح (بلا مخطط):** معامل جديد `recipeComponentsOnly` في `createSalesInvoice` (يمرّره المنسّق المستقل، و`postSale`، وشق البيع في الاستبدال حيث سيجري الاستهلاك) يتخطى خصم التام لصنف له BOM فعّال `autoDepleteOnSale` وسياسة `always_auto_deplete` (`isRecipeComponentsOnly`). المرتجع (`returns_repository_impl.dart`) لا يعيد التام ولا يُتلف منه لسطر له صفوف استهلاك بتلك السياسة، وشق المردود في الاستبدال عبر `returnSkipStockProductIds`. سياسة `prefer_finished_stock` لم تتغير.
- **الاختبار:** `posting_patch_regression_test.dart` — R2.

### DEFECT-016 — مرتجع مختلط يُسقط عكس تكلفة السطور العادية (S1 · N1)
- **الخطوات:** فاتورة (صنف عادي ×2 بتكلفة 10 + وجبة ×3) ثم مرتجع جزئي (1 + 1) ثم الباقي.
- **المتوقع:** مدين المخزون = 10 + 11.02 للمرتجع الأول، والمجموع يعادل دائن البيع (53.06).
- **الفعلي:** 11.02 فقط (الصنف العادي عاد إلى الرف بلا قيد).
- **الجذر:** `lib/data/database/daos/accounting_autopost_sales_return_dao.dart:328-330` (استبدال لا جمع).
- **الإصلاح:** `effectiveCogs = cogsAmount + Σ reversalCogs`؛ و`returns_repository_impl.dart` يحسب `totalCogsReturn` (والتالف) لسطور بلا صفوف استهلاك فقط.
- **الاختبار:** `posting_patch_regression_test.dart` — N1.

### DEFECT-017 — `deferAutoPost` يتخطى طلب الاعتماد (S2 · N3)
- **الخطوات:** سير عمل اعتماد فعّال لـ`sales_invoice`، ثم بيع عبر المنسّق المستقل (يمرّر `deferAutoPost`) أو عبر `postSale` بعد الإصلاح.
- **المتوقع:** طلب اعتماد واحد للفاتورة.
- **الفعلي:** `createSalesInvoice` يعود عند `deferAutoPost` قبل Phase 8.5 فلا طلب (يظهر اليوم على المنسّق المستقل؛ وكان سيظهر على `postSale` بعد تمرير العلامة).
- **الجذر:** `lib/data/database/daos/sales_mutations_dao.dart:583-588`.
- **الإصلاح:** فرع التأجيل ينادي `requestSaleApprovalNonFatal` (استُخرجت من Phase 8.5 ويستعملها الاثنان). أثر جانبي مقصود: المنسّق المستقل يسترجع طلب الاعتماد الذي فقده.
- **الاختبار:** `posting_patch_regression_test.dart` — N3.

### DEFECT-018 — نموذج أغراض الحسابات غير متّسق (S2 · R4)
- **الحالة:** مُصلَح — بانتظار إعادة اختبار (WP3b). **المتبقي:** جانب المبيعات (COGS/مرتجع المبيعات/الاستهلاك عند البيع) ما زال يستعمل الغرض inventory/1136 لكل الأنواع (WP4/5)؛ مرتجع الشراء وتكاليف الاستيراد (landed cost) ما زالا على inventory بمبلغ إجمالي؛ الوضع الصارم ccount_config_strict مطفأ افتراضياً ولا يمنع العمليات بعد (WP4).
- **ما نُفّذ (WP3b):**
  - حُذفت الأغراض المكرّرة purchases وdiscount_received (← purchase_discount) وop_expenses (← misc_expense)؛ opening_equity حساب مستقل 318؛ 4211/4212 contra_revenue (بذرة + إصلاح)؛ أُنشئت 1139 (نصف مصنّع) و318 و2136 (التزام الولاء — غير مستعمل في أي ترحيل)؛ x_gain_loss غرض يقرؤه x_revaluation_dao بدل 6313 الثابت. ربط packaging/inished_goods/semi_finished.
  - إصلاح إقلاع idempotent ensureAccountPurposeConfiguration (بعد ensureStagedTransferAccounts كي يبقى 1138 للعابر): لا يحذف حساباً، ولا يعيد توجيه ربط على حساب عليه قيود (يتركه ويحذّر التدقيق)، ينقل تخصيص op_expenses اليدوي إلى misc_expense، ويحذف صفوف الأغراض المحذوفة.
  - المحلّل الوحيد inventoryPurposeKeyForProductType (+inventoryPurposeForPosting، InventoryAccountResolver): الشراء وإعادة ترحيله (utoPostPurchase)، صرف/عكس/إتمام التصنيع، سندات المخزون (إدخال/إخراج/افتتاحي ← 318)، تسوية المخزون والافتتاحي والجرد والجرد الدوري، التحويل المباشر والمرحلي (wh_transfer_service).
  - الوضع الصارم: ccount_config_strict (افتراضي مطفأ)؛ getAccountByPurpose يحذّر مرة لكل غرض عند السقوط الصامت ويرمي AccountPurposeNotMappedException فقط في الوضع الصارم؛ الإقلاع يسجّل ERROR ويضبط AccountConfigGate.commercialOperationBlocked.
  - نتيجة التدقيق على قاعدة جديدة: 55 غرضاً، 14 إلزامياً، errors=0 warnings=0 (كان 58/14/errors=4 warnings=6).
- **الاختبار:** `test/unit/wp3b_account_purposes_test.dart وccount_purpose_audit_test.dart (الأرقام المثبّتة تغيّرت عمداً).
- **الخطوات:** قاعدة جديدة ← إقلاع ← `[ACCOUNT-AUDIT]` في السجلّ، أو `AccountPurposeAudit.run(db)`.
- **المتوقع:** غرض واحد ↔ حساب واحد، لا سقوط صامت، ولا ربط بحساب تجميعي.
- **الفعلي (قاعدة جديدة، 58 غرضاً في السجلّ، 14 إلزامياً):** `errors=4 warnings=6`.
  - **أغراض مشتركة على حساب واحد (4 أزواج):** `opening_equity`+`retained_earnings`=313؛ `cogs`+`purchases`=5211؛ `purchase_discount`+`discount_received`=4316؛ `op_expenses`+`misc_expense`=6214.
  - **تناقض النوع:** `sales_return` (4211) و`sales_discount` (4212) نوعهما `revenue` في البذرة والمتوقع `contra_revenue` (`syncDefaultAccounts` يعدّهما contra لكن لا يغيّر صفاً قائماً).
  - **سقوط صامت:** `getAccountByPurpose` يسقط إلى `accountPurposes[purpose]` إن غاب الربط (`accounting_dao_reads.dart:1004-1008`)، ثم `getMappedAccountCode` إلى الرمز نفسه؛ الفاحص يعلّم `unmapped` (لا حالات على قاعدة جديدة).
  - **إعادة توجيه صامتة:** `getLeafAccountByPurpose` يحوّل ربطاً بحساب `view` إلى أول ورقة بسطر سجلّ فقط (`:1076-1093`)؛ الفاحص يعلّم `summaryAccount` مع وجهة التحويل.
  - **أغراض ناقصة:** `packaging`(1132) و`finished_goods`(1134) مزروعان بلا غرض مربوط؛ `semi_finished` و`loyalty_liability` بلا حساب؛ `fx_gain_loss` مكتوب ثابتاً 6313 في `fx_revaluation_dao.dart:33`.
- **التوصية (WP3b، موثّقة في `recommendedCode`/`mergeInto` بالسجلّ):** حساب `opening_equity` منفصل (318)؛ حذف الأغراض المكرّرة `purchases`→`cogs`، `discount_received`→`purchase_discount`، `op_expenses`→`misc_expense`؛ توحيد 4211/4212 على `contra_revenue` في البذرة؛ إنشاء 1139 نصف مصنّع و2136 التزام الولاء؛ ربط غرض فروق العملة؛ ثم تفعيل المنع عند الإقلاع (`isConfigurationValid`).
- **الاختبار:** `test/unit/account_purpose_audit_test.dart` (يثبّت القائمة أعلاه؛ تغييرها في WP3b مقصود).

### DEFECT-019 — ابتلاع فشل قيد البيع/المرتجع/إقفال الوردية ⇒ مستند بلا قيد (S1 · R5)
- **الخطوات:** فشل كتابة القيد (حساب مربوط صار `view`، فترة مقفلة…) أثناء `createSalesInvoice(deferAutoPost:false)`، أو مرتجع، أو إقفال وردية بفرق.
- **المتوقع:** المستند وقيده وحدة واحدة: يفشل الكل بخطأ واضح `accounting_post_failed` بلا أي أثر (فاتورة/مخزون/خزنة/حركات/قيد).
- **الفعلي:** Phase 8 كان يلتقط ويبتلع ⇒ فاتورة بلا قيد + صف `failed_autoposts`؛ وإعادة المحاولة `unawaited(Future.delayed(150ms))` تعمل بعد إغلاق المعاملة فتفشل صامتة (مقيس: `tx_semantics_test` c6/c7 القديمان). وإقفال الوردية: خمس معاملات منفصلة، فشل حركة الفرق في الدرج يُبتلع، وفشل لاحق يُعالَج بإعادة فتح الوردية.
- **الجذر:** `sales_mutations_dao.dart:611-738` (قبل الإصلاح)؛ `treasury_shift_dao.dart:201-331` (قبل الإصلاح)؛ ومبرّر «التداخل = deadlock/517» غير صحيح (SAVEPOINT على الاتصال نفسه).
- **الإصلاح:** القيد داخل معاملة الفاتورة بلا ابتلاع ويتصاعد `AccountingPostFailedException` (`lib/core/utils/accounting_post_failure.dart`)؛ حُذفت إعادة المحاولة الخلفية؛ المنسّق وواجهة `postSale` والاستبدال ترجع فشلاً واضحاً (`accounting_post_failed`)؛ إقفال الوردية معاملة واحدة (التسوية + حركة الفرق + القيد + إقفال الخزائن + الحالة) ودفع القيد للخادم بعد COMMIT (`PostCommitQueue`).
- **الحالة:** مُصلَح — بانتظار إعادة اختبار.
- **الاختبار:** `test/qa_e2e/accounting_atomicity_test.dart`، `tx_semantics_test.dart` (c6/c7/c8 بالسلوك الجديد).

### DEFECT-020 — معرّفات المستندات من `String.hashCode` (S2 · WP8)
- **الجذر:** `accounting_autopost_sales_return_dao.dart:157` و`accounting_autopost_purchase_return_dao.dart:190`: `'${id}_$event'.hashCode.abs()` — ليست عقداً ثابتاً بين المنصّات/الإصدارات، تصطدم أسهل، و`abs()` يدمج إشارتين.
- **الإصلاح:** `JournalEntryGid.stableKey(documentType, documentGlobalId, role)` = أول 16 hex من SHA-256 (حقول مسبوقة بالطول)، المسار نفسه للجهاز والخادم. ملاحظة: مرتجعات رُحّلت قبل الإصلاح تحمل معرّفاً قديماً؛ حارس (referenceType, referenceId) يمنع تكرار ترحيلها.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار.
- **الاختبار:** `test/unit/journal_entry_gid_stable_test.dart` (متجه ثابت، عبر isolates، 10 آلاف عينة بلا تصادم).

### DEFECT-021 — ثلاث قواعد مختلفة لاختيار نقدي/آجل (S3 · N2)
- **الجذر:** الإنشاء (`dispatchSaleAutoPost`: لا مدفوع أو `credit`)، الإصلاح (`autopost_repair_dao`: أي باقٍ ⇒ آجل)، والتعديل (`sales_repository_impl`: `paymentMethod=='cash'`؛ `sales_invoice_edit_dao`/`updateSalesInvoicePayment`: `=='credit'`). بيعة 100 مدفوع 40 كانت تُعاد بمُرحِّل مختلف فتقع الـ40 على حساب مختلف.
- **الإصلاح:** دالة واحدة `classifySettlement` (`lib/core/utils/sale_settlement_kind.dart`) يستعملها الأربعة.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار.
- **الاختبار:** `test/unit/sale_settlement_kind_test.dart`؛ `accounting_atomicity_test.dart` `[ATOM-N2]`.

### DEFECT-022 — مرتجع الوجبة على مسار الخادم يُقيَّد بتكلفة السطر (S1 · L1)
- **الخطوات:** بيع 3 وجبات (معادلة `always_auto_deplete`، تكلفة دفترية 20، خامة 11.02) عبر `POST /api/sales` ثم `POST /api/sales/return` لوجبة، أو شق مردود في `POST /api/sales/exchange`.
- **المتوقع:** مدين المخزون = دائن التكلفة = 11.02 (تكلفة الخامات المجمّدة)، رصيد الوجبة الجاهزة لا يتغير، الخامة تعود 1.
- **الفعلي:** القيد 20 (تكلفة السطر) ورصيد الوجبة +1 (وحدة لم تغادر قط).
- **الجذر:** `createSalesInvoice` (Phase 8) يرحّل قيد المرتجع قبل `reverseSaleConsumption`؛ و`postSalesReturn` لم يمرّر `returnSkipStockProductIds` (`lib/services/api/api_sales_handler.dart`، استدعاءا `createSalesInvoice` لمرتجع الـAPI وشق مردود الاستبدال).
- **الإصلاح:** الشقان يمرّران `deferAutoPost: true` ثم `db.reverseAndPostReturnLeg` (ملف جديد `lib/data/database/daos/sales_return_leg_posting.dart`): يعكس صفوف الاستهلاك ثم يرحّل القيد الواحد (سطور مغطّاة بالصفوف = تكلفة الخامات؛ السطور العادية = تكلفة سطرها المجمّدة؛ تُجمع ولا يُستبدل أحدها بالآخر — N1). `postSalesReturn` صار ذرياً (إنشاء + عكس + قيد في معاملة واحدة)، وعكس الاستهلاك فيه لم يعد «غير قاتل» (كان يُبتلع) — مثل الاستبدال. الربط بالمنتج يستعمل منتجات فاتورة المرتجع المحفوظة لا معرّف العميل الخام.
- **لم يتغيّر:** المرتجع السريع بلا فاتورة أصلية (لا صفوف استهلاك له) ومسار `processSalesReturn` (يعكس قبل الترحيل أصلاً).
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-022 (مرتجع وجبة، مردود الاستبدال، سطر عادي).

### DEFECT-023 — مرتجع تالف لوجبة (S2 · L2)
- **القاعدة المعتمدة (معايير المحاسبة):** وجبة محضّرة تالفة لا تُعاد خاماتها للمخزون؛ تكلفة الخامات المجمّدة تُحمَّل خسارة على حساب `inventory_shrinkage` نفسه المستعمل لتلف الأصناف العادية (لا حساب جديد).
- **الفعلي سابقاً:** `reverseSaleConsumption` يُعيد الخامات دائماً ولا قيد هالك.
- **الإصلاح:** عند `isDamaged` يستدعي `processSalesReturn` (`returns_repository_impl.dart`) الدالة الجديدة `writeOffSaleConsumption` بدل العكس: لا حركة مخزون، تُغلق صفوف الاستهلاك عند الإرجاع الكامل (فلا يستعيدها إلغاء/مرتجع لاحق)، وتكلفتها المجمّدة تدخل `reversalCogs` (قيد المرتجع يعكس ما رحّله البيع) و`totalDamagedCogs` (قيد `sales_return_damaged`: مدين الهالك / دائن المخزون). النتيجة: المخزون في الأستاذ = الرف، والتكلفة تنتقل من COGS إلى الهالك.
- **غير التالف:** السلوك الحالي محفوظ (الخامات تعود بالتكلفة المجمّدة) — **قرار مواصفة الوصفات §12 معلّق** ولم يُغيَّر؛ والاختبار يثبّته.
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-023 (كامل، جزئي ثم عادي، سطر عادي تالف، غير تالف).

### DEFECT-024 — تحويل أمر البيع إلى فاتورة لا يستهلك المكوّنات (S1 · L3)
- **الجذر:** `lib/data/database/daos/sales_orders_dao.dart` `convertSOToInvoice` يستدعي `createSalesInvoice` العادي: يخصم الوجبة الجاهزة (48 بدل 50 في الاختبار) ولا يستهلك الخامات ولا يكتب صفوف استهلاك.
- **الإصلاح:** `deferAutoPost: true` + `recipeComponentsOnly: true` ثم `consumeRecipeAndPostSale` (في نفس الملف): `applyAutoDepleteForSale` ثم `dispatchSaleAutoPost` (قيد واحد بعد الاستهلاك، سياسة النقص كمسار الخادم). الصنف العادي يبقى كما كان.
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-024 (أمر فيه وجبة وصنف عادي؛ تكرار التحويل لا يستهلك ثانية).

### DEFECT-025 — وضع العميل: خصم محلي مزدوج لوجبة (S2 · L4)
- **التدقيق:** مسار POS في وضع العميل (`completeSalesTransaction`) يرسل للخادم ثم يكتب `insertSalesInvoiceWithoutStock` — لا خصم محلياً، فلا ازدواج. المسار غير-POS (`SalesTransactionOrchestrator.createSalesInvoice`، يُنادى من `SalesRepositoryImpl`) كان يستدعي `createSalesInvoice` المحلي بخصم مخزون كامل (`recipeComponentsOnly: … && !isClientMode`) ثم يدفع الفاتورة للخادم الذي يستهلك المكوّنات ولا يخصم الوجبة ⇒ وجبة مخصومة محلياً لا يخصمها الخادم، وقيد محلي بتكلفة السطر بنفس `globalId` قيد الخادم.
- **الإصلاح:** في وضع العميل وبوجود سطر وصفة (`anyRecipeComponentsOnly`) يمرّر المنسّق `recipeComponentsOnly` و`deferAutoPost` فلا خصم محلي للوجبة ولا قيد محلي (الخادم يقيّد القيد الوحيد وتصل أرصدة الخامات بالسحب). الصنف العادي: لا تغيير.
- **المتبقي/غير محقَّق:** (أ) السطور العادية في هذا المسار ما زالت تُخصم محلياً ثم على الخادم — لم يُتحقق هل مزامنة المخزون لقطة (فتُصحَّح بالسحب) أم تراكمية؛ مخطط اختبار: فاتورة غير-POS لصنف عادي في وضع العميل ثم سحب دلتا، ومقارنة `current_stock` المحلي بالخادم. (ب) علم `isDamaged` لا يُرسل من وضع العميل ولا يعالجه `postSalesReturn`/شق مردود `postSalesExchange` على الخادم ⇒ تلف وجبة (أو صنف) في وضع العميل يُعامَل كمرتجع عادي؛ مخطط: إضافة `isDamaged` للحمولة واستدعاء `writeOffSaleConsumption` + `postSalesReturnDamagedJournal` من `reverseAndPostReturnLeg`. (ج) لم يُجرَّب مع خادم وعميل حقيقيين عبر الشبكة.
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-025 (وجبة؛ صنف عادي دون تغيير).


### DEFECT-026 — الأكواد المالية «واجهة فقط» لا تُفرض خارج الواجهة (S2 · SEC-004 · P0)
- **الخطوات:** كاشير مسحوب منه pos_payment_credit (أو pos_payment_card/pos_payment_multiple) بصلاحية sales_create فقط ← POST /api/sales (ApiSalesHandler.postSale) ببيع آجل/بطاقة/مختلط. وفي الخدمة: مستخدم بلا modify_closed_period ينادي eopenAccountingPeriodWithAudit على فترة مقفلة.
- **المتوقع:** 403 (والفترة تبقى مقفلة) — القرار 7 (decisions_memo.md): فئة «أ» تُفرض على الخادم والخدمة.
- **الفعلي:** 200 وفاتورة مرحّلة؛ والفترة تُعاد فتحها. الأكواد مفحوصة في `lib/presentation/**` فقط (payment_sheet.dart:239-249، iscal_year_screen.dart:26).
- **الدليل:** test/qa_e2e/p0c_p0_gaps_test.dart — حالات [SEC-004] [DEFECT-026] الأربع (skip). حالة الضبط «الأكواد المحروسة فعلاً» (sales_create) تمرّ.
- **السبب الجذري (فرضية):** lib/services/api/api_sales_handler.dart:53-58 تفحص sales_create فقط، وenforceSalePriceDiscountPolicy (server_price_discount_guard.dart:285) تغطي الخصم/السعر فقط؛ وlib/data/database/daos/accounting_dao_reads.dart:1113 بلا فحص صلاحية. باقي أكواد الفئة «أ» (21 كوداً) لم تُختبر بعد — يُوسَّع الجدول مع إنفاذها.
- **الإصلاح (2026-11-14):** بوابة خدمة موحَّدة `PermissionEnforcer.requireCode/requireAmbient` (تقبل موافقة المدير عبر `ManagerApprovalLedger`، ولا تقبلها لـmodify_closed_period) تُرجع `permission_denied:<code>` قبل أي كتابة. POST /api/sales وشقّ بيع الاستبدال: `server_payment_permission_guard.dart` (نفس أكواد الواجهة + المتبقي غير المسدَّد يُعدّ آجلاً). إعادة فتح الفترة: `reopenAccountingPeriod` و`reopenAccountingPeriodWithAudit`. أُنفذ 22 كوداً من الفئة أ (بقي settings_pos_edit: كتلة إعدادات عامة بلا نقطة خنق لكل مفتاح). اختبارات: test/qa_e2e/defect_026_service_enforcement_test.dart + الحالات الأربع المفعَّلة في p0c_p0_gaps_test.dart.

### DEFECT-027 — «المتوقع» في إغلاق الوردية بنطاقين مختلفين (S3 · SHF-002)
- **الخطوات:** كاشير يبيع نقداً 200 ← محاسب يدفع 100 نقداً لمورد من الدرج نفسه ← الكاشير يفتح حوار الإغلاق.
- **المتوقع:** المتوقع المعروض = المتوقع المخزَّن في الوردية (محتوى الدرج الفعلي = 100).
- **الفعلي:** المعروض 200 (getShiftClosingAggregates(includeAllUsers:false) يفلتر بـuser_id) والمخزَّن 100 (_settleShift يحسب drawerTxs بلا فلتر مستخدم). الكاشير الذي يعدّ الدرج (100) يرى عجزاً وهمياً 100 في الحوار بينما المسجَّل فرق صفر.
- **الدليل:** test/qa_e2e/consistency_invariants_test.dart — [SHF-002] [DEFECT-027] (skip). **السبب:** pos_closing_controller.dart:259 (includeAllUsers = false ثابتة) مقابل treasury_shift_settlement_dao.dart:69-79.
- **الإصلاح (2026-11-14):** دالة واحدة `computeShiftDrawerScope` (treasury_shift_settlement_dao.dart) يستعملها التخزين (`_settleShift`) وحوار الإغلاق (`getShiftClosingAggregates(shiftId:)` ⇒ `systemCash` = متوقع الدرج، مع `userScopeSystemCash`/`otherUsersCashNet` للمعلومة) وإغلاق الهاتف (`_m1ShiftExpectedCash`).

### DEFECT-028 — سند الإخراج بتكلفة مستودع لا بتكلفة الصنف (S3 · INV-009)
- **الخطوات:** A: 50@60 ← شراء 10@70 ← تحويل 5 إلى مستودع 2 ← شراء 4@55 في المستودع 1 ← سند إخراج 1 من المستودع 1.
- **المتوقع:** تكلفة وحدة الإخراج = products.cost_price (61.2500، المستعمل في البيع).
- **الفعلي:** 61.2147 (verage_cost للمستودع) ⇒ تُقيَّد الوحدة نفسها بتكلفة مختلفة حسب المسار؛ ظهر كانحراف في مجموعة الاتساق (بذور 23/37/59) ويُحتسب فيها ضمن صيغة الانحراف المعروفة.
- **الدليل:** consistency_invariants_test.dart — [INV-009] [DEFECT-028] (skip). **السبب:** lib/services/inventory_service.dart:345-347.
- **الإصلاح (المرحلة A — مُصلَح آلياً، بانتظار مراجعة القائد):** مُحلِّل واحد `CostBasisResolver` ([cost_basis_resolver.dart](<lib/data/database/cost_basis_resolver.dart>)) تمرّ به سندات الإخراج (`createIssueBond`، ويشمل مسار الخادم `POST /api/inventory/bond` type=out) وقسيمة الإخراج/التالف من هاتف المستودع (`WhVoucherService.approve`): `cost_price` ← متوسط المستودع (حارس لـ`cost_price=0` فقط) ← متوسط الشراء ← `zero_cost_policy`. قرار المالك: صرف صنف بتكلفة صفرية يُمنع (حتى إدخال فاتورة شراء أو تسوية جردية) إلا بإعداد السماح (`zero_cost_policy`: `block` يرفض برسالة عربية/422 `cost_required`، `warn` الافتراضي القائم يحفظ بصفر مع سجل `ZERO-COST`، `allow` صامت). أُصلح مقام `SaleCostResolver.purchaseAverageCost` (`SUM(quantity)`: الكمية مخزّنة بوحدة الأساس في كل مسارات الإدراج). مرتجع الشراء يبقى يعكس المتوسط (قرار المحاسب) بإثبات اختباري. الأرقام قبل/بعد (المثال): 61.215 → 61.250 للوحدة؛ فرق الأستاذ 0.035 → 0؛ `recalculateProductWAC` بعد إخراج 20: 61.266 → 61.250؛ متوسط الشراء لكرتونتين: 0.042 → 0.500. اختبارات: [cost_basis_outbound_test.dart](<test/qa_e2e/cost_basis_outbound_test.dart>)، [wh_voucher_cost_basis_test.dart](<test/integration/wh_voucher_cost_basis_test.dart>)، رفع skip عن [INV-009] في consistency_invariants_test وحذف `bond_out` من الانحرافات المسموحة. اختبارات الانحدار للمتوسط المرجّح: 11 حالة بقسم مخصَّص في cost_basis_outbound_test (R1 وR2 وR3 وR4 ومرتجع الشراء 10@100+10@120 وR5 وR6 وR7 وR8 وR9 وR10) بلا مخطط. إثبات الأحمر أولاً: بتعطيل مؤقت (ثم أُعيد) لترتيب المُحلِّل وإعادة المقام القديم فشلت 4 اختبارات بالأرقام القديمة (61.215 بدل 61.250؛ recalculateProductWAC 61.266؛ متوسط الشراء 0.042 بدل 0.500؛ فرق الأستاذ 0.177 في R10). لم يُنفَّذ: المراحل B/C/D وR11 (يحتاج المرحلة B)، وقيد نقل الرصيد بالتكلفة المتوسطة الحالية بتاريخ اليوم (انظر DEFECT-096). خارج النطاق ولم يُصلَح: شرط `quantityInBase > 1` في purchases_repository_impl (معامل وحدة أقل من 1 لا تُقسَم تكلفته).
- **المرحلة A — قرار الافتراضي (2026-11-20، المالك والمحاسب):** `zero_cost_policy` الافتراضي = `block` (كان `warn`): لا بيع ولا صرف لصنف تكلفته صفرية حتى فاتورة شراء أو تسوية جردية، إلا بإعداد مضبوط صراحةً (`warn`/`allow` يُحترمان ولا يُكتب فوقهما). **الكود:** `kDefaultZeroCostPolicy='block'` ([sale_cost_resolver.dart](<lib/data/database/sale_cost_resolver.dart>)) يقرؤه البيع عبر `SalesMutationsDao.createSalesInvoice` (A4 والسريع والهاتف M1 والخادم) و`CostBasisResolver` (سند الإخراج وقسيمة الهاتف) ودالتا الترحيل الخادميتان؛ البذر يكتب `block` للمنشآت الجديدة ([database_seeder.dart](<lib/data/database/database_seeder.dart>))؛ `api_sales_handler` يحوّل المنع إلى 422 `ZERO_COST_BLOCKED` أيضاً عند غياب المفتاح. رسائل المنع العربية تذكر الصنف والحل (فاتورة شراء أو تسوية جردية). بيع صنف أُجريت له تسوية جردية بتكلفة (متوسط المستودع > 0، `cost_price` = 0) يمرّ تحت `block` بتلك التكلفة (`SaleCostResolver.warehouseAverageCost`، لا يغيّر `warn`/`allow`). **اختبارات:** [zero_cost_default_block_test.dart](<test/qa_e2e/zero_cost_default_block_test.dart>) (كل المسارات + warn/allow + فاتورة شراء + تسوية جردية + صنف بتكلفة + خدمة) و[j23_zero_cost_default_block_http_test.dart](<test/http_e2e/j23_zero_cost_default_block_http_test.dart>) (هاتف M1 وقسيمة المستودع عبر HTTP على PG). **تعديل تجهيز اختبارات قائمة (لا توقعاتها):** `server_sale_cost_test` (DEFECT-063 لقطة صفرية: ضبط `warn` صراحةً)، و`cost_basis_outbound_test` (حالة warn: ضبط صريح)، و`negative_sale_cost_resolution_test` وfixes_2026_10_30_pg (اختبارا «الافتراضي» نفسهما تغيّر توقعهما لأنهما يثبّتان القيمة الافتراضية). **حدود:** (1) المنشآت القائمة بُذر لها `warn` سابقاً ولا فرق في الجدول `settings` بين المبذور والمضبوط صراحةً، فبقيت `warn` (لم تُكتب فوقها)؛ تحويلها إلى `block` قرار منفصل (هجرة بمفتاح علامة بلا مخطط). (2) لا شاشة إعدادات لهذا المفتاح أصلاً (لا توجد واجهة تصفه). (3) `JournalEntryFactory` يبقى `warn` عمداً (غير مقروء من الإعدادات في الإنتاج ولا يفرّق الخدمة من الصنف المتعقَّب). (4) `tool/synthetic_db` فُحص قراءةً فقط: كل صنف مولَّد بتكلفة > 0 فلا حاجة لتعديله.

- **المرحلة C — منفَّذة (2026-11-21، بانتظار مراجعة القائد):** التشفية: الذبيحة تخرج بتكلفة `CostBasisResolver` (لا بالمكتوب؛ المكتوب احتياطٌ حين لا تُعرف تكلفة)، وبلا تكلفة تحكم `zero_cost_policy`؛ النواتج تُمزج في `cost_price` بـ`updateProductWAC` قبل الإدخال (و`reverseProductWAC` عند العكس)؛ قيد التشفية بحساب نوع كل صنف مع الهالك على عجز المخزون؛ توزيع مقرَّب لثلاث خانات يساوي مجموعه تكلفة الذبيحة. الجرد (دوري وكامل): زيادة بتكلفة وحدة (مدخلة أو من المُحلِّل تحت السياسة) تُمزج في `cost_price`. الملفات: `butchery_costing.dart`، `inventory_surplus_costing.dart`، `manufacturing_v180_dao`، `cycle_count_dao`، `inventory_dao.finalizeAudit`. اختبار: `test/integration/butchery_costing_phase_c_test.dart` (17) وثابت `INV-12`. المتبقي: المرحلة D، وواجهة تكلفة زيادة الجرد وتسمية حقل تكلفة الذبيحة.

### DEFECT-029 — تجاوز حد المورد لا يعمل في فاتورة الشراء (S3 · PUR-006)
- **الخطوات:** مورد حدّه 500 ← محاسب يملك override_credit_limit ← فاتورة شراء آجلة 600.
- **المتوقع:** تمرّ ويُسجَّل credit_limit_override (كما في البيع).  **الفعلي:** CreditLimitExceededException — حامل الصلاحية يُرفض.
- **الدليل:** test/qa_e2e/p0c_p1_test.dart — [PUR-006] [DEFECT-029] (skip). **السبب:** lib/data/repositories/purchases_repository_impl.dart:192-231 لا يمرّر userId: params.userId إلى _db.createPurchaseInvoice (الذي يمرّره للحارس في purchase_dao.dart:226)؛ مسار التعديل يمرّره (السطر 299).
- **الإصلاح (2026-11-14):** `PurchasesRepositoryImpl.createInvoice` و`ApiPurchaseHandler.postPurchase` يمرّران الفاعل إلى `createPurchaseInvoice` فيعمل التجاوز ويُسجَّل `credit_limit_override`. (تحويل أمر الشراء `convertPOToInvoice` ما زال بلا فاعل ⇒ يرفض فوق الحد دائماً.)
### DEFECT-030 — رفض الخادم النهائي يُعامَل كانقطاع ويُصَفّ (S2 · SYNC-REJ)
- **الخطوات:** كاشير (وضع عميل) بلا `pos_payment_credit` يبيع آجلاً/بدفع جزئي ← الخادم يردّ 403 `permission_denied:pos_payment_credit` (وكذا 422 `totals_mismatch`/`customer_required_for_credit` أو 409/400).
- **المتوقع:** يُرفض البيع ويُرى السبب (وإمكان موافقة مدير ثم إعادة المحاولة)، ولا شيء محلياً ولا في الصندوق.
- **الفعلي:** `tryOrQueue` يلتقط كل استثناء، يطبع «Server unreachable»، ويكتب الحمولة في `sync_outbox`؛ البيع يُحفظ محلياً (`completeSalesTransaction` يكتب بعد `dispatchWrite` الذي يبتلع الخطأ)؛ الصندوق يعيد الإرسال حتى dead-letter.
- **السبب الجذري:** lib/services/interceptor/cwi_core_support.dart `tryOrQueue` (catch ~L256) و`tryOrQueueVoid` (~L348): لا تمييز بين فشل الشبكة والرفض؛ و`ServerProxy` يرمي `Exception('Server error (4xx)…')` نصاً بلا نوع؛ و`dispatchWrite` في وضع العميل إطلاق ونسيان (cwi_core_support.dart ~L310).
- **الإصلاح (2026-11-14):** `lib/services/server_rejected_exception.dart` — `ServerRejectedException(statusCode, code, message, permission)` + `isDefinitiveRejectionStatus` (4xx عدا 401/408/425/429) + `serverRejectionOf` (نوعي أو نصي قديم). `ServerProxy` يرمي النوع الجديد (نصه القديم محفوظ). `tryOrQueue/tryOrQueueVoid`: الرفض يُرمى ولا يُصَفّ؛ الشبكة/المهلة/5xx/408/429/401 تُصَفّ كما كان. `dispatchWrite(surfaceRejection: true)` ينتظر حكم الخادم نافذةَ 3 ثوانٍ فيُجهض المستدعي قبل كتابته المحلية (وإلا يكمل في الخلفية — offline-first)؛ يُفعَّل في: بيع POS وغير-POS، مرتجع/دفعة/إلغاء مبيعات، شراء/دفعة/إلغاء/مرتجع مشتريات. المنسق يحوّل الرفض إلى `SaleResult.failure(message)` برسالة `permission_denied:<code> — …` فيعمل مسار موافقة المدير. `OfflineSyncWorker.drainOutbox`: أي 4xx نهائي (عدا 404/409) ⇒ dead-letter فوراً بسبب الخادم بدل 10 محاولات.
- **المتبقي:** الاستبدال (`exchange_*`) يكتب محلياً قبل الإرسال فالرفض لا يُصَفّ لكن الصف المحلي يبقى (يُسجَّل `SYNC-REJECT`)؛ فاتورة غير-POS (`createSalesInvoice`) محلية أولاً: يُرمى الرفض لكن الصف المحلي يبقى؛ رفض يصل بعد نافذة الـ3 ثوانٍ يُسجَّل فقط؛ مستدعو `dispatchWrite` الآخرون (مرفقات، مخطط قاعة، حجز طاولة، فتح وردية، أمر شراء) لم يُفعَّل لهم.

### DEFECT-031 — إعادة تحصيل مطبَّق تُرفض «يتجاوز المتبقي» (S2 · SYNC-PAY)
- **الخطوات:** تحصيل 30 على فاتورة متبقيها 30 (ينجح) ← إعادة إرسال التحصيل نفسه بالـ`globalId` نفسه (ضاع الجواب/أعاده الصندوق).
- **المتوقع:** نجاح idempotent (لا تغيير). **الفعلي:** 422 `PAYMENT_EXCEEDS_REMAINING` ⇒ تحصيلٌ سجّله الخادم يُرمى/يُدفن dead-letter عند الصندوق.
- **السبب:** lib/services/api/api_sales_handler.dart `postSalesPayment` (~L1500) يفحص `amount > total - paid` قبل أن تصل `addSalesPayment` إلى فحص التكرار.
- **الإصلاح:** الفحص يُتخطّى إذا كان للتحصيل `safe_transactions.global_id` مطبَّق (نفس معيار DAO). **الاختبار:** F2.1 (التحصيل الثاني المكرر).

### ما بقي (خارج هذه الحزمة)
- قرار مواصفة الوصفات §12 (هل تعود خامات وجبة غير تالفة بمرتجع؟) **معلّق**: السلوك الحالي محفوظ (تعود بالتكلفة المجمّدة).
- التلف في وضع العميل/على الخادم (علم `isDamaged` غير مُمرَّر؛ انظر DEFECT-025).
- ازدواج الخصم المحلي/الخادم للسطور العادية في فاتورة العميل غير-POS (غير محقَّق؛ انظر DEFECT-025).
- قرار المالك: لا يتغير متوسط تكلفة أي صنف بمرتجع أو إلغاء مبيعات؛ فالوحدات المرتجعة لا تُدمج في المتوسط (القيد بالتكلفة المجمّدة)، وقد يختلف qty×المتوسط عن رصيد الأستاذ بفارق المتوسط عن المجمّد.

---

## قرارا المحاسب 22 و27 (2026-11-14)

**DEFECT-013b — مغلق بقرار المحاسب: مسموح، يخفض المتوسط المرجح.** سطر شراء بتكلفة وحدة 0 (بونص/بضاعة مجانية) يُقبل: الوحدات تدخل المخزون والمتوسط = Σقيمة ÷ Σكمية (100@10 + 15@0 ⇒ 8.6957، قيمة المخزون 1000). الكمية ≤ 0 (013a) والتكلفة السالبة تبقيان مرفوضتين.
- **الإعداد:** purchase_allow_zero_cost_lines (الافتراضي مسموح؛ alse ⇒ رفض برسالة عربية، وAPI يرد 422 purchase_zero_cost_not_allowed). لا واجهة له بعد (لا بطاقة مشتريات مناسبة) — يُضبط في جدول settings. الكود: lib/data/services/purchase_zero_cost_policy.dart ويُنفَّذ من PurchaseCostPolicy.enforce (إنشاء/تعديل، مستودع وAPI).
- **فاتورة كلها صفر («بونص عيني لاحق — إشعار»):** تُقبل بلا قيد يومية (حارس journalLines.isNotEmpty في purchase_dao.dart)؛ رقمها يُستهلك وتظهر في القوائم؛ شارة «بونص عيني — بلا قيمة» في تفاصيل فاتورة PicPos (القائمة purchases_invoices_table.dart عند سقف الحجم — بلا شارة).
- **الاختبارات:** 	est/qa_e2e/pur_bonus_deposit_test.dart (PUR-BON-001..005).
- **سلوك موثَّق:** مرتجع سطر البونص يستردّ 0 وينقص المخزون **ويعكس** أثره على المتوسط (
everseProductWAC)، فيعود المتوسط 10 — لا «لا يمس المتوسط».
- **خصم فاتورة الشراء (تدقيق، بلا تغيير):** يُوزَّع على كلفة الأسطر (IAS 2.11) بلا ساق 4316 (purchase_dao.dart ح-1).

**قرار 27 (العربون):** سند قبض على حساب عميل بلا فاتورة يعمل (PTY-DEP-001): الرصيد دائن، الخزنة ↑، قيد متوازن، يظهر بكشف الحساب، لا أثر على المشتريات/المبيعات/المخزون، وفاتورة آجلة لاحقة تُقاصّ تلقائياً من الرصيد (لا تخصيص سند↔فاتورة؛ حالة الفاتورة تبقى «غير مسددة» والمقاصة على مستوى رصيد العميل). السند النقدي يتطلب وردية مفتوحة. لا عيب جديد (أعلى رقم قائم DEFECT-031).

---

## الترقيم التسلسلي — قرار المحاسب 28 (2026-11-14) — انظر numbering_audit.md

**أُصلحت بلا تغيير مخطط** (اختبارات `[NUM-001..013,020,030]` في test/qa_e2e/numbering_serial_test.dart): قيود اليومية (قفل PG + بذرة رقمية)، أوامر البيع/الشراء/التصنيع، عروض الأسعار، التحويلات `TRF-`، سندات الإدخال/الإخراج على الخادم، طلبات التوريد، تذاكر المطبخ، وختم رقم بيع العميل (المطبوع = المخزَّن).

### DEFECT-032 — فاتورة الشراء بلا رقم تسلسلي داخلي عند إدخال رقم المورد (S2 · NUM-PUR)
- **الخطوات:** إنشاء فاتورة شراء بـ`supplierInvoiceNumber = 'A-1'` ← رقم المورد كان يُحفظ في `invoice_number`.
- **المتوقع (قرار 28):** رقم تسلسلي داخلي لكل فاتورة شراء ورقم المورد في `supplier_invoice_number`.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار. الإنشاء يولّد `PINV-n` دائماً؛ رقم المورد مخزَّن منفصلاً. مرجع المورد المكرر مسموح بتحذير API.

### DEFECT-033 — رقم الجهاز ≠ رقم الخادم عند تصادم أجهزة الفرع الواحد، وفي سندات الخزينة (S2 · NUM-R6)
- **الخطوات:** جهازان عميلان غير متصلين لفرعٍ واحد يصدر كلٌّ منهما رقماً محلياً أولياً متشابهاً.
- **السبب:** لا يميّز الرقم الأصلي بين المحطتين؛ والخادم يعيد ترقيم التصادم، بينما سندات الخزينة لا ترسل رقم الجهاز.
- **الإصلاح:** كل عميل مسجّل يختم رقمه بـ`<BRANCH>-T<terminalId>-<PREFIX>-<n>` (مثال `CAI-T7-POS-1`) ويحتفظ بعدّاده المحلي؛ عميل غير مسجّل يبقي سقوط `CLT<ip>-`، والخادم/الجهاز المستقل يحتفظان بصيغتهما القديمة. ترسل سندات الخزينة رقمها ويحتفظ به الخادم ما لم يكن محجوزاً؛ وتتبنّى المزامنة أي رقم أعيد تخصيصه حتى تكون إعادة الطباعة مطابقة للمخزّن.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار. اجتاز HTTP E2E على PostgreSQL (40 اختباراً، ومنها J10.3 بجهازين منطقيين وتطابق المطبوع/المخزَّن)؛ الاختبار الواقعي على هاتفين غير متصلين لم يُنفّذ.

### DEFECT-034 — `payment_allocations.payment_number` طابع زمني (S3 · NUM-PAY)
- **الحالة:** مُصلَح — بانتظار إعادة اختبار (Sol، 2026-11-18). كان `PAY<millis>` غير تسلسلي في شاشة الصرف والحوارين؛ لا تغيير لرقم سند الخزينة `PMT-n` ولا للأرقام التاريخية.
- **الإصلاح:** [payment_numbering.dart](<../../lib/data/repositories/payment_numbering.dart>) يستعمل مُخصِّص الوثائق القائم و`document_sequences` لكل بادئة فرع/محطة (`PAY-n` أو `<BRANCH>-T<terminalId>-PAY-n`). بذرة أكبر لاحقة تسلسلية مع تجاهل الطوابع الزمنية القديمة، وحارس تصادم. تخصيص رقم التوزيع وإدراجه في معاملة واحدة في الشاشة؛ الحواران يحجزان رقم العرض/الطباعة من المصدر نفسه.
- **التحقق:** [payment_numbering_regression_test.dart](<../../test/qa_e2e/payment_numbering_regression_test.dart>) فشل أولاً مرتين على صيغة الطابع، ثم نجح الاختباران مع حارس الحجم (3/3)؛ [سجل النجاح](<D:/qa/logs/sol_payment_green2.log>). لا تغيير مخطط ولا رفع لسقف الحجم.
### DEFECT-035 — نقاط الولاء بلا قيد محاسبي ولا استبدال؛ المرتجع بعد الصرف لا يعيد النقاط (S2 · LOY-REDEEM)
- **الفعلي:** النقاط تُكسب بلا أيّ قيد (الحساب 2136 مُنشأ وغير مستعمل)، ولا استبدال في POS، وقيد المرتجع/الإلغاء لا يعرف خصم النقاط فيبقى التزام الولاء وإيراد المبيعات غير متطابقين.
- **الإصلاح (قرار المحاسب: خصم قبل الضريبة):** الاستبدال خصم فاتورة قبل الضريبة ذرّي مع الفاتورة (pplyLoyaltyRedeem)، مدينه 2136 بدل 4212 في المحرّكين؛ الكسب مدين 4213 (جديد، إيراد مؤجل) / دائن 2136؛ المرتجع يردّ المال بقدر المدفوع مالاً ويعيد حصة النقاط (
everse_redeem) مع دائن 2136 ومردودات أكبر بالقيمة نفسها؛ الإلغاء يعيد كل النقاط. اختبارات: test/qa_e2e/loyalty_redeem_test.dart.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار. **متبقٍّ (خارج النطاق):** انتهاء 12 شهراً FIFO، تعليق نقاط الآجل حتى السداد، تقارير الولاء، خصم الناقص من مبلغ الرد (1-و)، أساس الكسب (1-أ).

### DEFECT-036 — خصم قيمة عجز النقاط من الرد لا يصل مسارَي المرتجع السريع وAPI (S3 · LOY-RET-SHORT)
- **الفعلي:** `processSalesReturn` (standalone/الخادم) يخصم قيمة عجز النقاط من الرد ويقيّدها دائنةً على 4213 (المذكّرة 1-و). أمّا مرتجع العميل المُرسَل عبر `/api/sales/return` (يمرّ بـ`createSalesInvoice` بنوع `return`) والمرتجع السريع، فما زال العكسُ فيهما يُقصّ ويُسجَّل العجز في الملاحظة فقط (بلا خصم من الرد)؛ ولذلك عُطّلت المعاينة في وضع العميل عمداً حتى لا تَعِد بغير ما يُنفَّذ.
- **المقترح:** يحسب الخادم `loyaltyShortfallValue` من دفتره داخل معاملة المرتجع (لا من حمولة العميل)، ويخصمه في فرع `return` من `createSalesInvoice` (النقد ← البنك ← الذمّة) مع سطر 4213 في `autoPostSalesReturn`.
- **الحالة — استكمال Sol، 2026-11-18:** مُصلَح — بانتظار إعادة اختبار حيّ. رُفع حظر قاعدة البيانات لهذه المهمة. [created_return_loyalty.dart](<../../lib/data/database/created_return_loyalty.dart>) يحسب العجز من دفتر الخادم قبل حركة الخزنة/الذمّة داخل معاملة الإنشاء (نقد ← بنك ← ذمّة)، ويعيد النقاط المستخدمة ويعكس المكتسبة. يقرأ القيد المؤجل للـAPI العجز وقيمة النقاط المعادة من الحدث المحفوظ؛ لا يقبل عجزاً من العميل ولا يعيد حسابه بعد العكس. لا تغيير للتكلفة أو المخطط.
- **التحقق:** [return_api_loyalty_regression_test.dart](<../../test/qa_e2e/return_api_loyalty_regression_test.dart>) فشل أولاً بأربعة ردود `100` بدل `20/0`، ثم اجتازت الحسابات والمسار المباشر `/api/sales/return` مع إعادة النقاط المستخدمة ومنع تكرار الصرف. تفاصيل النقاط والإيصال فشلت أولاً أيضاً، ثم نجحت مع انحدار 037 وحارس الحجم (`11/11`، [السجل](<D:/qa/logs/sol_loyalty_receipt_green1.log>)). نتائج الفحوص الأوسع وHTTP وحدودها في [تقرير Sol](<sol_payment_loyalty_report.md>).
- **التحقق النهائي (2026-11-18، استكمال):** `tool/pg/run_http_e2e.ps1` على `127.0.0.1:55432` اجتاز كامل مجموعة `test/http_e2e/` (`+60: All tests passed`، EXIT=0، [السجل](<D:/qa/logs/http_e2e_20261118_140612.log>))، بما فيها J8.5 (ردّ 181 مطابق للإيصال بربط حدث المرتجع بالـGID لا بمعرّف الفاتورة المحلي). J11 أُعيد منفرداً عبر `run_http_file.ps1 -Name j11_delta_pull_http_test.dart`: `+5: All tests passed`، EXIT=0 ([السجل](<D:/qa/logs/http_j11_delta_pull_http_test.dart.log>)). المتأثرة + `test/structural` + حارسا الصلاحيات + `printing_characterization`: `+1035 All tests passed` ([السجل](<D:/qa/logs/cont_affected.log>)). `flutter analyze lib`: ملاحظتا `use_build_context_synchronously` المعروفتان فقط ([السجل](<D:/qa/logs/cont_analyze.log>)). لم يُجرَّب هاتف ولا طابعة فعلية.
### DEFECT-037 — إيصال المرتجع المطبوع لا يعكس خصم نقاط الولاء (S4 · LOY-RET-SHORT)
- **الحالة:** مُصلَح — بانتظار إعادة اختبار (Sol، 2026-11-18). كان `getSalesReturnPrintData` يعيد تقسيم الرد قبل خصم العجز.
- **الإصلاح:** [return_receipt_loyalty.dart](<../../lib/data/repositories/return_receipt_loyalty.dart>) يقرأ الوسم `|sf=نقاط:قيمة|` من حركة `reverse` المحفوظة لحدث المرتجع (`loy-rev-ret-<SRET>`) ويطبق `withLoyaltyShortfall` نفسها، دون إعادة حساب من الرصيد الحالي. يستخرج رقم SRET من حركة الولاء أيضاً حين يُخصم الرد كله فلا توجد حركة خزنة. استعلامات الطباعة الاختيارية محمية بـSAVEPOINT عبر `runNonFatal`.
- **التحقق:** [return_receipt_loyalty_regression_test.dart](<../../test/qa_e2e/return_receipt_loyalty_regression_test.dart>) فشل أولاً في رصيدَي 200 و0 (طبع 100 بدلاً من 20 و0) ونجحت حالة الرصيد الكافي؛ ثم نجحت الحالات الثلاث مع اختبارات الولاء والمرتجعات المتأثرة (64/64)، [السجل](<D:/qa/logs/sol_receipt_green.log>). كانت هذه نتيجة الجولة الأولى لتصحيح مبلغ الإيصال فقط. في الاستكمال أُصلح DEFECT-036 أيضاً؛ يقرأ الإيصال مبالغ مستند API المحفوظ، ويعرض نقاط الأصل المكتسبة/المستخدمة، والمعكوسة/المعادة، وقيمها وعجزها عبر ملاحظات القالب والمولّد الاحتياطي. ينتظر العميل سحب صفوف الخادم قبل الطباعة بدلاً من الاعتماد على معاينته المحلية.

## التحقق على PostgreSQL 18.4 — 2026-11-14

### DEFECT-038 — ابتلاع خطأ lookup في الولاء يسمّم معاملة PG الخارجية (S2 · PG-TX-LOYALTY · مُصلَح — بانتظار إعادة اختبار)
- **البيئة:** `AppDatabase` الحقيقي عبر `drift_postgres 1.3.1` و`postgres 3.5.9` على `PostgreSQL 18.4`, `127.0.0.1:55432`، قاعدة اختبار جديدة فقط. أعلى رقم قبل الإلحاق كان `DEFECT-037`؛ لم يُعدّل `lib/`.
- **الخطوات:** بذر الحسابات وصنف وعميل وبرنامج ولاء نشط، وحفظ بيعة حقيقية. فتح `db.transaction`، ثم حقن فشل SQL عند lookup بإعادة تسمية `loyalty_transactions` داخل المعاملة نفسها، واستدعاء `awardLoyaltyForSale`، ثم محاولة كتابة إعداد آخر. إعادة التسمية حقن اختبار داخل قاعدة مؤقتة وتُرجَع مع المعاملة، وليست ادعاءً بأن جدولاً مفقوداً يوجد في كل تنصيب سليم.
- **المتوقع:** إما حصر SQL الاختياري داخل SAVEPOINT وإكمال المعاملة الخارجية، أو تمرير الخطأ الأصلي بوضوح وإرجاع العملية؛ لا إرجاع نجاح من الدالة مع اتصال مسموم. الاختبار يثبت عقد الاستمرار الذي يفترضه الـ`catch` الحالي.
- **الفعلي:** الدالة تسجل `[LOYALTY] award failed ... 42P01: relation "loyalty_transactions" does not exist` وتعود بلا رمي، ثم تفشل الكتابة التالية بـ`25P02: current transaction is aborted, commands ignored until end of transaction block`. أثره: عملية مالية PG محيطة بكتابة الولاء قد تفشل لاحقاً بخطأ ثانوي لا بالسبب الأصلي.
- **الدليل:** [numbering_tx_pg_test.dart:306–338](<../../test/pg_e2e/numbering_tx_pg_test.dart#L306-L338>)، الاختبار `[DEFECT-038] loyalty optional lookup SQL failure must not poison enclosing application transaction`؛ [سجل الجولة الأولى:8413–8469](<D:/qa/logs/pg_needs_postgres_20261114_211538_469_readable.log#L8413-L8469>) و[إعادة التحقق النهائية:8463–8465](<D:/qa/logs/pg_needs_postgres_20261114_214248_498_readable.log#L8463-L8465>)؛ كانت نتيجة ملف المعاملات النهائي `12 passed / 1 failed`، والإخفاق هذا العيب وحده. لم يُخفّف التأكيد ولم يُضف `skip`؛ يمكن تشغيل الاختبار وإبقاء إخفاقه مرئياً.
- **السبب الجذري المرجّح:** [loyalty_flow_dao.dart:205–223](<../../lib/data/database/daos/loyalty_flow_dao.dart#L205-L223>) يجري `isCashCustomer`, `activeLoyaltyProgramOrdered`, `_loyaltyGidExists` قبل `transaction()` الداخلي؛ [السطران 248–249](<../../lib/data/database/daos/loyalty_flow_dao.dart#L248-L249>) يبتلعان كل الأخطاء. lookup الفاشل في [السطر 132–136](<../../lib/data/database/daos/loyalty_flow_dao.dart#L132-L136>) ليس محمياً بنقطة حفظ.
- **الإصلاح المقترح للمنتج خارج نطاق جلسة الرصد الأصلية:** ضم كامل مسار SQL القابل للفشل إلى SAVEPOINT، أو إعادة رمي الاستثناء الأصلي؛ إعادة اختبار المسارين: استمرار الاختياري أو فشل واضح بلا أي أثر جزئي.
- **تنفيذ الإصلاح — 2026-11-14:** كامل الكسب، بما فيه lookup، داخل [runNonFatal](<../../lib/data/database/non_fatal_transaction.dart>)؛ الالتقاط بعد الرجوع إلى SAVEPOINT. الفشل يُسجَّل بتحذير و[ملاحظة مراجعة يدوية](<../../lib/data/database/loyalty_award_repair.dart>) في `failed_autoposts` بمرجع `loyalty_earn`. الاستبدال وعكس المرتجع/الإلغاء عمليات التزام وردّ مالي، ففشلها ينتشر ويُرجع المستند؛ ونُقل خطاف الولاء إلى معاملة إنشاء الفاتورة نفسها لحماية الاستدعاء المباشر بلا معاملة من المستدعي؛ تحرير المعلّق وكتابة كل دفعة انتهاء كانا محميَّين أصلاً بمعاملة متداخلة. أُحيط مدخل الانتهاء الآمن أيضاً بمعاملة لحماية القراءات السابقة للدفعات. الاختبار الأصلي لم يُخفَّف؛ التغطية المضافة في [اختبارات PG](<../../test/pg_e2e/non_fatal_steps_pg_test.dart>) و[اختبار SQLite](<../../test/qa_e2e/non_fatal_transaction_test.dart>). النتائج وحدود التدقيق في [تقرير الإصلاح](<defect038_fix_report.md>).

### DEFECT-039 — رسالة `totals_mismatch` في API مشوّهة الترميز (S4 · API-I18N · مُصلَح — بانتظار إعادة اختبار، غير خاص بـPG)
- **الخطوات:** على `AppDatabase` PG الحقيقي، إرسال `POST /api/sales` بمصفوفة `items: []` وإجمالي موجب (`100`) إلى `ApiSalesHandler`؛ قراءة جسم الرد `422`.
- **المتوقع:** رفض `totals_mismatch` برسالة عربية مقروءة تشرح إعادة معاينة السلة. **الفعلي:** الكود والحالة صحيحان، لكن `message` يبدأ بـ`ØªØºÙŠØ±Øª Ø£Ø³Ø¹Ø§Ø±` بدلاً من العربية؛ هذا عيب نص API عام ظهر أثناء PG، لا خللاً في لهجة SQL أو في صحة رفض البيع.
- **الدليل:** [server_numbering_pg_test.dart:69–76](<../../test/pg_e2e/server_numbering_pg_test.dart#L69-L76>) يطبع الجسم الفعلي ويتحقق من كود الرفض؛ [الرد المسجل:24412](<D:/qa/logs/pg_needs_postgres_20261114_211538_469_readable.log#L24412>). ليس سبب إخفاق الترقيم في الجولة الأولى؛ ذلك الإخفاق كان تجهيز فرع/مستودع وقد صُحّح. لم يُضف `skip` أو يُعدّل `lib/`.
- **السبب الجذري المثبت:** النص الحرفي نفسه مشوّه في [api_sales_post_support.dart:203](<../../lib/services/api/api_sales_post_support.dart#L203>)، وليس charset قاعدة البيانات. صُحح المصدر العربي فقط، وأُضيف تأكيد الرسالة العربية الكاملة إلى [اختبار API القائم](<../../test/pg_e2e/server_numbering_pg_test.dart>). `json.encode` و`application/json` لم يتغيرا، والتأكيد المالي على `422 totals_mismatch` باقٍ.

## تدقيق SAVEPOINT — 2026-11-14

أعلى رقم قبل الإلحاق `DEFECT-039`. مواضع كل حالة، المخاطر والحدود في [جدول التدقيق](<defect038_fix_report.md>)؛ النسخ السابقة للتعديل تحت `D:\qa\backup-defect038`.

### DEFECT-040 — lookup الإيصال وطلب الاعتماد الاختياري قد يسمّمان معاملة المستند (S2 · PG-TX-DOCUMENT · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [lookup إيصال المرتجع](<../../lib/data/repositories/returns_repository_impl.dart>)، [طلب الاعتماد](<../../lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>)، وlookup فرع البيع في [DAO](<../../lib/data/database/daos/sales_mutations_dao.dart>) و[orchestrator](<../../lib/data/repositories/sales_transaction_orchestrator.dart>).
- **الإصلاح:** SAVEPOINT قبل SQL الاختياري والتقاط خارجه. اختبار المرتجع الجديد يخفي جدول حركة الخزينة وقت lookup الإيصال الاختياري ويؤكد استمرار الرد والمخزون والمعاملة. تدقيق hash الفواتير يستخدم `changedBy: 0` الذي يتخطى الكتابة في `logFieldChange`؛ لذلك لم تُبقَ أغلفة افتراضية لا حاجة لها حوله.

### DEFECT-041 — ابتلاع فشل قفل المستند أو تحرير حجز المخزون يتيح نجاحاً غير متكامل (S2 · DOC-STOCK-INTEGRITY · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** قفل البيع النقدي في [cash autopost](<../../lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>)، قفل البيع الآجل والشراء في [document autopost](<../../lib/data/database/daos/accounting_autopost_documents_dao.dart>)، تحرير حجز أمر البيع عند الإلغاء والتحويل في [sales_orders_dao.dart](<../../lib/data/database/daos/sales_orders_dao.dart>)، وقيد السند المخزني في [API](<../../lib/services/api/data/api_data_inventory.dart>).
- **الإصلاح:** أخطاء النزاهة تنتشر لتُرجع المعاملة؛ لا SAVEPOINT اختياري يسمح ببقاء حركة ناقصة.

### DEFECT-042 — كتابة نشاط الوردية أو sync الخزينة الاختياري داخل معاملة مالية بلا SAVEPOINT (S2 · PG-TX-TREASURY · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [نشاط الوردية والتحقق من حسابات الفتح](<../../lib/data/database/daos/treasury_shift_dao.dart>)، [sync تصفير الخزنة](<../../lib/data/database/daos/treasury_shift_close_safes_dao.dart>)، [sync سند القبض/الصرف](<../../lib/data/database/daos/treasury_voucher_dao.dart>)، وتعافي فتح الوردية في [M1 API](<../../lib/services/api/data/api_data_m1_pos_shifts.dart>).
- **الإصلاح:** نشاط/sync اختياري مع SAVEPOINT؛ فحص الحسابات الإلزامية ينتشر؛ محاولة فتح M1 داخل معاملة متداخلة قبل كتابة نتيجة الفشل. اختبار PG الجديد يحقن SQL في `activity_logs` داخل معاملة الإقفال الخارجية ويؤكد إتمامها.

### DEFECT-043 — حلقة sync/import تبتلع SQL وتستمر داخل معاملة PG مسمومة (S2 · PG-TX-SYNC · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [offline fallback](<../../lib/services/offline_fallback_sync_service.dart>)، [delta pull](<../../lib/services/delta_pull_service.dart>)، [role-permission sync](<../../lib/services/sync/strategies/role_permission_sync_strategy.dart>)، [purchase sync](<../../lib/services/sync/strategies/purchase_sync_strategy.dart>)، و[استيراد الحسابات](<../../lib/services/coa_management_service.dart>).
- **الإصلاح:** SAVEPOINT لكل صف قابل للتجاوز. في purchase sync يُعاد رمي الخطأ داخل معاملته حتى لا يثبت نصف مستند.

### DEFECT-044 — الإصلاحات الاختيارية وتهيئة التصنيع قد تترك المعاملة الأم مسمومة (S2 · PG-TX-REPAIR · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [opening stock posting](<../../lib/data/database/daos/inventory_dao.dart>)، [إنشاء/إعادة ضبط mapping الحسابات](<../../lib/data/database/daos/accounting_dao_writes.dart>)، [party COA repair](<../../lib/data/database/daos/party_coa_repair_dao.dart>)، [party COA الاختياري](<../../lib/data/database/daos/parties_dao_ext.dart>)، [FK mapping](<../../lib/data/database/daos/fk_resolver_dao.dart>)، [فحص FTS](<../../lib/data/database/daos/product_crud_dao.dart>)، [DDL التصنيع](<../../lib/data/database/daos/manufacturing_v180_dao.dart>)، و[فحص أمان remap بضاعة بالطريق](<../../lib/data/database/database_startup_data_repairs.dart>).
- **الإصلاح:** SAVEPOINT عند التجاوز؛ فحص FTS يعيد `false` مباشرةً على PG بدل استعلام `sqlite_master`. لم تتغير تعريفات الجداول أو عبارات DDL نفسها.

### DEFECT-045 — lookup فرع الشراء يبتلع SQL داخل معاملة الفاتورة (S2 · PG-TX-PURCHASE · مُصلَح — بانتظار إعادة اختبار)
- **الموضع:** [purchase_dao.dart:251–257](<../../lib/data/database/daos/purchase_dao.dart#L251-L257>)، `createPurchaseInvoice`.
- **إصلاح Sol — 2026-11-18:** الكتلة ملتزمة ونظيفة عند بدء الاستكمال؛ حُصر lookup الاختياري في `runNonFatal` (SAVEPOINT والتقاط خارجه)، مع بقاء الفرع `null` عند فشله، ودون تغيير أي عمل شراء إلزامي أو منطق المتوسط المرجّح.
- **التحقق:** [sol_purchase_seed_pg_test.dart](<../../test/pg_e2e/sol_purchase_seed_pg_test.dart>) يحقن SQL حقيقياً يفشل فقط عند lookup، لا Dart exception ولا بديل وهمي لقاعدة البيانات. أحمر بـ`25P02` ثم أخضر مع تأكيد الفاتورة والمخزون ومتوسط التكلفة ورصيد المورد واتزان القيود واستمرار كتابة المعاملة الأم؛ [الأحمر](<D:/qa/logs/sol_purchase_seed_red3.log>) و[الأخضر](<D:/qa/logs/sol_purchase_seed_green2.log>).

### DEFECT-046 — تنظيف بذور client يبتلع 11 فشلاً داخل معاملة واحدة (S3 · PG-TX-CLIENT-SEED · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [database_seeder.dart](<../../lib/data/database/database_seeder.dart>)، من [first-sync العميل](<../../lib/services/sync/client_first_sync_service.dart#L100>).
- **إصلاح Sol — 2026-11-18:** حُفظ العقد القائم المتسامح مع تبعيات FK: كل خطوة من الإحدى عشرة داخل SAVEPOINT مستقل، والناجح منها داخل المعاملة الأم نفسها. لا ادعاء تنظيف كامل عند وجود بذور محمية؛ صُححت الوثيقة ورسالة الإتمام المتناقضتان. لم تتغير شروط الحذف أو ترتيب الخطوات أو علم اكتمال المزامنة.
- **التحقق:** [sol_purchase_seed_pg_test.dart](<../../test/pg_e2e/sol_purchase_seed_pg_test.dart>) يفشل أولاً بـ`25P02` بعد حقن `23503` في حذف مبكر، ثم ينجح ببقاء الصف المحمي وحذف الفئة والإعدادات المستقلة واستمرار كتابة المعاملة الأم، مع تبعيات FK حقيقية على المخزن والفرع؛ [الأحمر](<D:/qa/logs/sol_purchase_seed_red3.log>) و[الأخضر](<D:/qa/logs/sol_purchase_seed_green2.log>). أُضيف أيضاً اختبار رجوع التنظيف الناجح عند فشل المعاملة المحيطة؛ نتيجته النهائية في [التقرير](<sol_payment_loyalty_report.md>).

### DEFECT-047 — بطاقات تحميل المنتجات تُنتج RenderFlex overflow بمقدار 3px يميناً (S4 · UI-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: `Row` بعرضَي 50+30 ثابتَين داخل بطاقة أضيق. الإصلاح: `Flexible` نسبي في `product_card_shimmer.dart`. الاختبار: `test/widget/pos_picpos/picpos_pos_real_font_layout_test.dart` (عروض 88–190 × RTL/LTR × فاتح/داكن بخط Cairo الحقيقي).
- **الموضع:** [product_card_shimmer.dart:47](<../../lib/presentation/pos/widgets/product_card_shimmer.dart#L47>) (`Row`).
- **الدليل:** يظهر في كل رحلة تفتح شاشة البيع السريع (J1–J10، ‏18–36 تقريراً لكل تشغيل عند 1600×900 و1366×768). لقطات: `D:\qa\visual\final1\J1\`. يُفشل J1 وفق شرط «أي overflow = فشل».
- **الخطر:** أشرطة تحذير في debug، وقص بصري في release لحظة التحميل.

### DEFECT-048 — صف الأزرار المصغّرة في لوحة الدفع (`_MiniAction`) يتجاوز بـ1px للأسفل (S4 · UI-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: عمود أيقونة+تسمية بارتفاع ثابت أقصر من محتوى Cairo بـ1px. الإصلاح: `FittedBox(scaleDown)` في `_MiniAction` و`_Action` (يعالج أيضاً «…استب» المقطوعة). الاختبار: نفس ملف 047 (لوحة الدفع 456/662).
- **الموضع:** [picpos_payment_panel_buttons.dart:34](<../../lib/presentation/pos_picpos/widgets/picpos_payment_panel_buttons.dart#L34>) (`Column` أيقونة فوق تسمية).
- **الدليل:** 5–10 تقارير في كل رحلة بيع عند 1600×900 و1366×768 (صف «مصاريف/الدرج/معلقة/تعليق/فواتير»).

### DEFECT-049 — نموذج فاتورة المشتريات: ست خانات رأس + حقل المورد + لوحة السداد تتجاوز (2px و7px و8px) (S3 · UI-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: خلايا ترويسة النموذج بارتفاع 64 ثابت أقصر من محتوى Cairo (حقل 2px، المورد 7px). الإصلاح: 72 في `picpos_invoice_form.dart`. الاختبار: `test/widget/picpos_invoice_form_real_font_overflow_test.dart` (مبيعات/مشتريات × 3 مقاسات × اتجاه × ثيم؛ يفشل بـ64 ويمرّ بـ72). لم يُعاد إنتاج فيض لوحة السداد 8px في الاختبار — يُراجع بالرحلة المرئية.
- **المواضع:** [picpos_invoice_form.dart:1132](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L1132>) (×6 · 2px أسفل)، [picpos_invoice_form.dart:1015](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L1015>) (7px)، [picpos_invoice_money.dart:245](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L245>) (8px).
- **الدليل:** لقطة `D:\qa\visual\probe7\J6\09_bonus_line_zero_cost.png` (أشرطة تجاوز صفراء/سوداء على خانات «الفرع/المخزن/مركز التكلفة/حساب المشتريات/التاريخ/رقم الفاتورة/المورد» وعلى أسفل لوحة السداد) عند 1600×900.

### DEFECT-050 — واجهة PicPos بالإنجليزية (LTR) عند 1366×768: تجاوز 22px وترتيب أعمدة معكوس وتسميات مقطوعة ونص غير مترجم (S3 · I18N-LAYOUT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب الجذري: `Directionality(textDirection: TextDirection.rtl)` ثابتة في شاشة البيع السريع ولوحة الدفع وحواراتها (16 موضعاً في `pos_picpos`) فتبقى الأعمدة RTL والحذف في بداية النص. الإصلاح: الاتجاه المحيط `Directionality.of(context)`؛ تسمية الترويسة مرنة؛ ترويسات الجدول `FittedBox` بسطر واحد. الاختبار: مجموعة DEFECT-050 في `picpos_pos_real_font_layout_test.dart` (ترتيب الأعمدة، «Warehouse»، لا كسر منتصف الكلمة). «المستودع»: المفتاح موجود في en.json والعرض العربي كان بسبب RTL/اللقطة — يُتحقق بالرحلة المرئية.
- **الأدلة (لقطات):** `D:\qa\visual\probe7\J10\04_en_ltr_1366x768.png` و`06_en_ltr_1920x1080.png`.
  1. زر «Bookings» في الشريط العلوي: overflow بمقدار 22px يميناً — [picpos_invoice_header.dart:112](<../../lib/presentation/pos_picpos/widgets/picpos_invoice_header.dart#L112>).
  2. جدول السلة يبقى بترتيب RTL داخل واجهة LTR (Total · Discount · Price · Quantity · Material · M من اليسار)، وترويسات تنكسر وسط الكلمة («Discou/nt»، «Quantit/y»).
  3. أزرار «Exchange / Quick Return / Previous Invoice / Save F2» مقطوعة بعلامة «…» في بدايتها.
  4. تلميحات حقول البحث والباركود تظهر بنقاط الحذف في أولها («…Search for a product») وتقطع «Enter».
  5. تسمية «المستودع» في ترويسة الفاتورة تبقى عربية داخل واجهة إنجليزية.
- **وفي العربية عند 1366×768:** أزرار «استبدال/مرتجع/الفاتورة السابقة/حفظ» مقطوعة («استب…»)، وقيمة المستودع «المخزن الرئي…» — `03_ar_rtl_1366x768.png`.

### DEFECT-051 — بطاقات مؤشرات مركز التقارير تُقرّب مبالغ الدينار الأردني إلى عدد صحيح (S3 · REPORT-NUMBER-FORMAT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: `_money` يدوّر لعدد صحيح. الإصلاح: `NumberFormat` بعدد خانات العملة (3 للدينار) في `reports_picpos_cards.dart`. الاختبار: `reports_picpos_kpi_currency_test.dart` (1,200.000).
- **الموضع:** [reports_picpos_cards.dart:347](<../../lib/presentation/reports_picpos/screens/reports_picpos_cards.dart#L347>) — `_money` = `NumberFormat('#,##0').format(v.roundToDouble())`.
- **الدليل:** بعد بيعة نقدية واحدة 3.500 د.أ تعرض البطاقة «صافي مبيعات اليوم JOD 4» والربح 1.500 يظهر «2» (لقطة `D:\qa\visual\probe9\J8\06_reports_hub_after_sale.png`). بينما كل الشاشات الأخرى تعرض ثلاث منازل (3.500). اختبار J8 يحمل هذا التأكيد ويفشل به.
- **الخطر:** فرق ظاهر بين مركز التقارير والإقفال/الفواتير لعملة بثلاث منازل (الفلس) — قد يُقرأ خطأً محاسبياً.

### DEFECT-052 — حوار إغلاق الوردية: العنوان غير مرئي والحوار أبيض داخل واجهة داكنة (S4 · UI-CONTRAST · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: `backgroundColor: AppColors.card` (أبيض ثابت) وعنوان بلا لون فيصير أبيض على أبيض في الداكن. الإصلاح: `context.picposCard`/`picposText` والاتجاه المحيط. الاختبار: `test/widget/pos_picpos/picpos_ui_fix_dialogs_format_test.dart` (تباين العنوان > 4.5 وسطح داكن × RTL/LTR).
- **الموضع:** [picpos_cashier_closing_dialog.dart](<../../lib/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart>) (الرأس عند السطر ~185).
- **الدليل:** `D:\qa\visual\probe10\J7\08_after_close.png` و`05_closing_dialog.png` — الرأس يظهر فيه التاريخ والأيقونة فقط بلا نص «إغلاق الوردية»، والحوار بخلفية بيضاء بينما بقية الواجهة داكنة، وفي لقطة 05 شريط التمرير/الأزرار متداخلان مع حدود الحوار.

### DEFECT-053 — اتساق عرض العملة والأرقام (S4 · FORMAT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: حوارات الدفع/التقبيض/الإغلاق تستعمل `AppConstants.currencySymbol` (يتبع لغة الواجهة كالسلة)؛ سعر الوحدة في جدول السلة بخانات العملة؛ كمية معاينة الإيصال `plainQuantity` (1 لا 1.0)؛ معاينة إعدادات البيع السريع بأرقام لاتينية. الاختبارات: نفس ملف 052 + `picpos_pos_real_font_layout_test.dart`. مُحدَّث: `quick_sale_policy_screen_test.dart` (500 بدل ٥٠٠).
- «JOD 4.000» في حوارَي الدفع/المقبوض مقابل «د.أ» في السلة وإيصال المعاينة (`D:\qa\visual\probe3\J2\06_cash_tendering.png` و`09_receipt_preview.png`)؛ كمية «1.0» في سطر معاينة الإيصال بدل «1»؛ أرقام هندية «٣١٥٫٠٠» في المعاينة الحية لإعدادات البيع السريع بينما بقية الشاشة لاتينية (`D:\qa\visual\probe10\J9\07_quick_sale_policy_expanded.png`).
### DEFECT-054 — أول مزامنة كاملة لجهاز مُقترَن حديثاً تفشل بـFOREIGN KEY في `user_branch_access` (S2 · HTTP-FIRST-SYNC · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** مصدر الفشل: `UserBranchAccessSyncStrategy.syncFromJson` يُدرج صفوفاً لمستخدم/فرع غير موجودَين محلياً بعد. الإصلاح: تخطّي الصفوف المعلّقة مع تحذير في السجل (يُعاد سحبها بعد الدخول عبر `_defaultFetchUserBranchAccess`). الاختبار: `test/services/sync/user_branch_access_sync_strategy_test.dart` (DEFECT-054) + `j00_first_sync_http_test.dart` (بلا shim).
- **الخطوات:** سيرفر حقيقي (PG) + `ClientLinkService.pairDevice` ثم `connectAndSync` بلا حيلة الاختبار `fleetDefectShim` (`test/http_e2e/j00_first_sync_http_test.dart`).
- **المتوقع:** المزامنة الأولى تنجح (`ClientLinkOutcome.synced`).
- **الفعلي:** `syncFailed: fullSync failed: فشلت مزامنة 1 جدولاً`؛ السطر `[Sync] Error syncing table user_branch_access: SqliteException(787): FOREIGN KEY constraint failed` — الصفوف تصل لمستخدمين لم يصلوا الجهاز بعد (المستخدمون يُسحبون بعد التحقق بالرمز فقط).
- **الدليل:** `D:\qa\logs\http_j00_first_sync_http_test.dart.log`.
- **السبب الجذري (فرضية):** `lib/services/api/routes/api_get_catalog.dart:202-209` يقيّد بالفرع فقط لا بمستخدمي الجهاز، و`user_branch_access_sync_strategy.dart` يُدرج بلا تخطٍّ عند غياب المستخدم (بخلاف `product_batches` المتخطّاة «no session token»). ملاحظة: F11.3 في الأسطول SQLite يختبر ما بعد الدخول فقط.

### DEFECT-055 — دور «مدير فرع» الافتراضي لا يملك `sales_return_create` فيُرفض مرتجعه بـ403 من الخادم (S2 · HTTP-RET-PERM · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: منح `sales_return_create` لـ«كاشير متقدم» و«مدير فرع» في `role_grant_matrix.dart` و`database_seeder_permissions.dart` و`database_seeder_postgres.dart` (الترقية عبر بصمة المصفوفة `grantMissingDefaultsOnce`)؛ الكاشير الأساسي يبقى بموافقة مسؤول (X-Approval-Proof). الاختبار: `test/unit/role_grant_matrix_test.dart` + `j06_returns_http_test.dart` J6.0.
- **الخطوات:** مدير فرع (دور افتراضي، يملك `pos_return`/`pos_exchange`) يبيع ثم `processSalesReturn` من جهازه.
- **المتوقع:** يُنفَّذ المرتجع بلا منحة إضافية.
- **الفعلي:** `ServerRejectedException 403 {"error":"User #3 lacks permission: sales_return_create"}` — لا دور افتراضي يملك `sales_return_create` (grep في `lib/` لا يجد منحة بذرية).
- **الدليل:** `test/http_e2e/j06_returns_http_test.dart` J6.0، السجل `D:\qa\logs\http_j06_returns_http_test.dart.log`. مرتبط بـDEFECT-006 (الفحص المحلي `pos_return` مقابل `sales_return_create` في `api_sales_handler.dart:485`).
- **السبب الجذري (فرضية):** غياب `sales_return_create` من `role_grant_matrix.dart`/`database_seeder_permissions.dart` للأدوار التي تحمل `pos_return`.

### DEFECT-056 — بيع بخصم استبدال نقاط ولاء أثناء انقطاع الخادم يُقبل ويُحفظ محلياً فقط: لا طابور ولا خادم (S2 · HTTP-LOY-OFFLINE · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: `submitSaleAwaitingVerdict(onlineOnly: true)` ينتظر الحكم دون نافذة الثواني الثلاث لبيع استبدال النقاط (`sale_server_verdict.dart`, `sales_transaction_orchestrator.dart`). الاختبار: `test/unit/sale_online_only_verdict_test.dart` + `j08_loyalty_http_test.dart` J8.3.
- **الخطوات:** الخادم متوقف، مدير يبيع مع `loyaltyRedeemValue=10` لعميل.
- **المتوقع:** رفض فوري `loyalty_requires_online` (لا حفظ ولا طابور).
- **الفعلي:** `SaleSuccess`، الطابور 0، فاتورة محلية جديدة، لا شيء على الخادم → فاتورة وهمية لا تصل أبداً.
- **الدليل:** `test/http_e2e/j08_loyalty_http_test.dart` J8.3، السجل `D:\qa\logs\http_j08_loyalty_http_test.dart.log`.
- **السبب الجذري (فرضية):** `lib/services/interceptor/cwi_core_support.dart:334-376` — نافذة الحكم 3 ثوانٍ؛ إعادة محاولات `ServerProxy` تتجاوزها فيمضي البيع محلياً، ثم يُبتلع استثناء `cwi_trading_sales.dart:87` (503 `loyalty_requires_online`) في `pending.catchError`.

### DEFECT-057 — نسخة الجهاز من فاتورة بيع مقبولة تحوي بنودها مضاعفة بعد delta pull، ومرتجعها يُردّ بنصف القيمة (S2 · HTTP-DUP-ITEMS · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: بند الخادم يصل بـglobal_id مختلف عن البند المحلي فيُضاف نسخة ثانية. الإصلاح: `DeltaPullReconcile.localSaleItemTwinId` + ذراع «natural-key» في `delta_pull_service._upsertRow` يتبنّى هوية الخادم على التوأم المحلي. الاختبار: `test/unit/delta_pull_reconcile_test.dart` (DEFECT-057) + J2b/J6.1.
- **الخطوات:** كاشير يبيع 2×A أونلاين ثم `deltaPull(['sales_invoices'])`.
- **المتوقع:** البنود المحلية = بنود الخادم (1).
- **الفعلي:** صفان محليان (`id=2` من الخادم + `id=1000000002` محلي) بنفس الكمية. وفي J6.1 مرتجع وحدة سعرها 100 يُخرج 50 فقط من الدرج (`safe_transactions` payment 50، قيد المرتجع 4211 مدين 50) بينما المخزون والتكلفة صحيحان.
- **الدليل:** J2b في `j01_04_sales_http_test.dart` وJ6.1 في `j06_returns_http_test.dart` (رسالة الفشل تطبع `localItems`/`serverItems`/`safe_tx`).
- **السبب الجذري (فرضية):** `lib/services/delta_pull_reconcile.dart:19-47` يعيد ربط الأب فقط (`remapParents`) ولا يدمج بند الخادم مع البند المحلي بـ`global_id` فيُضاف نسخة ثانية؛ والمرتجع يحسب على بنود مضاعفة (`returns_repository_impl.dart:175-228`).

### DEFECT-058 — بعد delta pull يبقى `getProductById` يُرجع المنتج القديم (كاش `_productByIdCache` لا يُبطَل) (S3 · HTTP-PRODUCT-CACHE · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** delta_pull_service._upsertRow يستدعي invalidateProductCache بعد تطبيق صف products (المسارَين: UPDATE في المكان وUPSERT). الاختبار: J11.3 أخضر في http_e2e.
- **الخطوات:** جهاز عدّل المنتج ب محلياً، الخادم عدّله لاحقاً، `deltaPull(['products'])`.
- **المتوقع:** `getProductById` يُرجع قيمة الخادم.
- **الفعلي:** صف SQLite الخام = «من الخادم» (نجح) لكن `getProductById` يُرجع القيمة القديمة المخبّأة.
- **الدليل:** J11.3 في `j11_delta_pull_http_test.dart` (التأكيدان منفصلان).
- **السبب الجذري (فرضية):** `product_crud_dao.dart:12,258` كاش على مستوى العملية، و`delta_pull_service.dart:1189` لا يستدعي `invalidateProductCache`. تحفظ: الكاش مشترك بين قواعد الخادم والعميل داخل عملية الاختبار الواحدة، فقد يضخّم الأثر.
### DEFECT-059 — نصوص مرئية بعلامات تنسيق خام أو اتجاه bidi خاطئ: «**مطفأ**» و«* *العميل» و«SINV-1# فاتورة» (S4 · UI-TEXT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: `boldMarkupSpans` يحوّل `**` إلى خط عريض؛ `SearchableDropdown` لا يضيف علامة إلزام ثانية وتسمية «العميل» بلا نجمة؛ `invoiceRefLtr` (يستعمل `ltrIsolate` الموجود) يعزل «#SINV-1» كوحدة LTR في معاينة الفاتورة السابقة ومحدّد/محرر المرتجع السريع. مفتاح en.json جديد: «أصنافُ الإرجاع — فاتورة {p0}». الاختبار: نفس ملف 052 + تحديث `quick_return_*_flow_test.dart`.
- **الدليل (لقطات):** (1) إعدادات البيع السريع ← الطباعة: نص تنبيه «الافتراضُ هنا **مطفأٌ**…» يظهر بنجمتين حرفيتين (D:\qa\visual\full1\J9\09_drawer_setting_off.png، مصدره حقل caveat في [quick_sale_policy.dart](<../../lib/domain/models/quick_sale_policy.dart>)). (2) حوار الدفع الآجل: تسمية «العميل» بعلامة الإلزام تظهر «* *العميل» بالنجمتين معكوستين قبل الكلمة (D:\qa\visual\full1\J4\06_credit_customer_picker.png). (3) عنوان معاينة الإيصال وحوار المرتجع: «فاتورة #SINV-1» تُعرض «SINV-1# فاتورة» لأن # في سياق RTL يلتصق بالرقم اللاتيني (D:\qa\visual\full1\J2\09_receipt_preview.png وJ5\05_return_lines_editor.png).
- **الخطر:** مظهر غير احترافي على إيصال المعاينة وشاشات الإعدادات؛ لا أثر على البيانات. يُعالَج بإزالة/تحويل علامات ** عند العرض ولف الأرقام اللاتينية بـ LRM/FSI.

### DEFECT-060 — الاستبدال على جهاز عميل يُرفض دائماً «بديل غير متوفّر» لأن الجهاز لا يعكس inventory_balances (S2 · EXCH-CLIENT-STOCK · مُصلَح — بانتظار إعادة اختبار)
- **الفعلي:** ExchangeRepositoryImpl._rejectIfReplacementUnavailable يقرأ inventory_balances المحلي؛ وضع client-isolated يتخطّى مزامنته (sync_service.dart:458) فغياب الصف = «صفر متاح» ويُرفض كل استبدال لصنف متتبَّع (وجده J6.2).
- **الإصلاح:** تخطّي الفحص المحلي في وضع العميل (الخادم مرجع المخزون) — exchange_repository_impl.dart. J6.2 أخضر؛ أُزيل شرط الاختبار المسبق الخاطئ (الجهاز يحوي inventory_balances).
- **ملاحظة:** 429 على /api/sync/pull في سجل J6.2 = حدّ 600 طلب/دقيقة لعنوان 127.0.0.1 الواحد المشترك بين كل أجهزة الحزام — أثر بيئة اختبار لا عيب منتج.
- **غير محقَّق:** أن الخادم يرفض البديل النافد في postSalesExchange.

### DEFECT-061 — تطبيق الكاشير لا يتيح البطاقة أو الآجل: مسار الدفع نقدي ثابت (S2 · PHONE-PAYMENT-CAPABILITY · مُصلَح — تأكّد على الهاتف)
- **تأكّد على الهاتف، ROUND 3 (2026-11-16، HEAD `cb34d952`):** الوسائل الست نُفّذت فعلياً؛ الكاشير الأساسي طلب اعتماد `pos_payment_credit` بالعربية ولم تُحفظ فاتورة الرفض، والمدير باع آجلاً ثم رُفض تجاوز الحد 25. Click بلا مرجع رُفض. [الإيصال](<D:/qa/phone3b/shots/click-receipt.png>)، [الرفض/الموافقة](<D:/qa/phone3b/shots/credit-basic-denied.png>)، [logcat](<D:/qa/phone3b/shots/credit-basic-denied-logcat.txt>)، [SQL النهائي](<D:/qa/phone3b/assert-sales-returns-final.txt>). قيود التغطية: الطباعة المادية واعتماد الآجل فعلياً لحساب الكاشير لم يُختبرا؛ موافقة مرتجع الكاشير نُفّذت بنجاح.
- **البيئة:** هاتف HONOR DNP-NX9، Android SDK 37، تطبيق `com.picpos.pos` debug `0.1.0+1` بُني من HEAD `fc0d059dd6ab27c1181102488604e07978ea2ca5`؛ خادم PG اختبار `127.0.0.1:55432/picpos_qa_phone`.
- **الخطوات:** إقران الكاشير والدخول بحساب `cashier`؛ فتح وردية؛ إضافة `Phone QA Milk`؛ «معاينة السعر» ثم «الدفع»؛ البحث عن اختيار بطاقة/آجل.
- **المتوقع وفق رحلة P2 المطلوبة:** اختيار وسيلة الدفع؛ الآجل للكاشير يُرفض بوضوح بـ`403 permission_denied:pos_payment_credit`، ويُتاح للمخول. **الفعلي:** «الدفع» يُكمل النقد مباشرة؛ لا اختيار للبطاقة أو العميل/الآجل؛ لم يُرسَل طلب آجل لذلك لم تُختبَر صلاحياته عبر الهاتف.
- **الدليل:** [السلة قبل الدفع](<D:/qa/phone/20261115_0947/P2-pos-cash-price-preview.png>) و[الإيصال النقدي](<D:/qa/phone/20261115_0947/P2-pos-payment-dialog.png>) و[SQL](<D:/qa/phone/20261115_0947/P3-after-drain-assertions.txt>) (`payment_method=cash`). [logcat:341](<D:/qa/phone/20261115_0947/P2-capability-logcat.txt#L341>) يثبت تشغيل `com.picpos.pos/.MainActivity`؛ لا سطر استثناء للميزة الغائبة، وليس هذا ادعاء انهيار.
- **فرضية السبب:** [sale_page.dart:982–1002](<mobile_pos/lib/screens/sale_page.dart#L982-L1002>) يبني `paid=total` و`paymentMethod='cash'` و`cashAmount=total` بلا محدد وسيلة دفع.

- **تنفيذ RC1 (2026-11-16):** [محدد الدفع](<mobile_pos/lib/screens/pos_payment_dialog.dart>) و[الحمولة](<mobile_pos/lib/sales/pos_payment.dart>) و[اعتماد المدير](<mobile_pos/lib/screens/pos_manager_approval.dart>) تدعم نقد/بطاقة/Click/تحويل/مختلط/آجل؛ غير النقدي يحتاج الخادم، والآجل عميلاً وحدّ ائتمان وموافقة عند غياب المنحة. الأجزاء البنكية تختار خزنة `bank` أو `click`. **إعادة الهاتف إلزامية:** الوسائل الست، إثبات الموافقة، المراجع، الشبكة، الإيصال وإقفال الوردية؛ لا هاتف موصول في هذه الجولة. الأدلة والحدود في [تقرير التنفيذ](<.agents/qa/phone_rc1_implementation_report.md>).

### DEFECT-062 — تبويب المرتجعات في تطبيق الكاشير واجهة معاينة فقط (S2 · PHONE-RETURN-CAPABILITY · مُصلَح — تأكّد على الهاتف)
- **تأكّد على الهاتف، ROUND 3:** الكاشير الأساسي رُفض ثم اعتمد المدير مرتجعَي 0.5 نقداً على `B1-T1-POS-1`، ورُفض التكرار بعد استنفاد الكمية؛ المدير نفّذ مرتجعاً كاملاً إلى الذمة على `B1-T1-POS-8`. ثلاث فواتير `SRET-1/2/3` فقط، تكلفة كل بند 6، وقيد عكس المخزون/COGS متوازن. [الموافقة](<D:/qa/phone3b/shots/return-basic-approval.png>)، [التكرار المرفوض](<D:/qa/phone3b/shots/return-repeated-result.png>)، [logcat](<D:/qa/phone3b/shots/return-repeated-result-logcat.txt>)، [SQL](<D:/qa/phone3b/assert-sales-returns-final.txt>). لم تُغيَّر تكلفة المنتج بين البيع والمرتجع؛ ثباتها بعد تغيّر المتوسط لم يُختبر.
- **البيئة:** نفس بناء الهاتف وPG في DEFECT-061.
- **الخطوات:** إتمام بيع نقدي حقيقي `POS-1`؛ فتح تبويب «المرتجعات» لمحاولة إرجاع البيع. **المتوقع وفق P2:** نموذج مرتجع ينفّذ الطلب للمستخدم المخول ويعكس المخزون والقيد؛ أو رفض صلاحية حقيقي لغير المخول.
- **الفعلي:** «قيد الإنشاء» و«هذه معاينة فقط؛ المرتجعات غير متاحة.»؛ لا نموذج ولا طلب مرتجع، وتغيير الدور لا يعالج شاشة placeholder ثابتة. لم يُدَّعَ اختبار مرتجع مدير على الهاتف.
- **الدليل:** [شاشة المرتجعات](<D:/qa/phone/20261115_0947/P2-pos-returns.png>)؛ [logcat:341](<D:/qa/phone/20261115_0947/P2-capability-logcat.txt#L341>) سطر تشغيل التطبيق، لا استثناء Flutter مرتبط لأن المسار غير منفذ أصلاً.
- **فرضية السبب:** [pos_shell.dart:72–79](<mobile_pos/lib/shell/pos_shell.dart#L72-L79>) يربط تبويب المرتجعات بـ`PlaceholderPage` بدلاً من مسار المرتجع الفعلي.

- **تنفيذ RC1 (2026-11-16):** [واجهة المرتجع](<mobile_pos/lib/screens/returns_page.dart>) و[مسار M1](<lib/services/api/routes/api_routes_m1_pos_returns.dart>) ينفذان البحث/الكميات/السبب والرد نقداً أو تخفيض الذمة، والخادم يحمي التكلفة والكمية. الكاشير الأساسي يحتاج موافقة مدير وفق DEFECT-073. لا رد بنكي في هذه الشاشة. **إعادة الهاتف إلزامية:** جزئي/كامل/متكرر، رفض غير المخوّل ثم الموافقة، التكلفة المجمدة والقيد والمخزون في SQL؛ لا تُعد اختبارات HTTP شهادة اختبار هاتف.

### DEFECT-063 — مبيعات هاتف الكاشير تُخزَّن بتكلفة صفر وتُرحَّل بلا COGS رغم تكلفة المخزن الموجبة (S1 · PHONE-SALE-COGS · مُصلَح — تأكّد على الهاتف)
- **البيئة:** `com.picpos.pos` debug `0.1.0+1` على HONOR SDK 37؛ APK من `fc0d059dd6ab27c1181102488604e07978ea2ca5`؛ خادم LAN الإنتاجي فوق `127.0.0.1:55432/picpos_qa_phone` داخل الحاضنة، بلا shim بيع. توجد تعديلات متزامنة من جلسات أخرى في كود الخادم، فلا يُدَّعى snapshot موحد ثابت.
- **الخطوات:** بذر `Phone QA Milk` متتبع مخزون، `products.cost_price=6`، رصيد افتتاحي 100 بتكلفة 6 عبر الخدمة؛ إقران الهاتف، دخول cashier، فتح وردية 100؛ بيع وحدة نقداً بقيمة 10 من الواجهة (`POS-1`). تكرر الأثر على `POS-2` online و`POS-3` offline ثم replay.
- **المتوقع:** تكلفة بند الفاتورة 6؛ قيد نقد/مبيعات 10، ومدين COGS 6/دائن مخزون 6 لكل بيع؛ الرصيد الكمي 97 بعد المبيعات الثلاث.
- **الفعلي:** الكمية نُقصت فعلاً إلى 97 ومتوسط تكلفة المخزن بقي 6، لكن `sales_invoice_items.cost_price=0` في الفواتير الثلاث، وكل قيد sale يحوي نقد 10/مبيعات 10 فقط. غياب COGS مقداره 18 إجمالاً يرفع الربح والمخزون الدفتري عن الصحيح. **توازن القيود نجح لكنه لا يثبت اكتمالها.**
- **الدليل:** [الإيصال](<D:/qa/phone/20261115_0947/P2-pos-payment-dialog.png>)؛ [استعلام التكلفة والقيود:1–25](<D:/qa/phone/20261115_0947/P2-cogs-investigation.txt#L1-L25>) يثبت تكلفة المنتج/المخزن 6، تكلفة البنود صفر، وعدم وجود سطور COGS/مخزون. [logcat:4](<D:/qa/phone/20261115_0947/P2-capability-logcat.txt#L4>) يثبت عملية `com.picpos.pos`؛ لا استثناء Flutter للخطأ المحاسبي الصامت.
- **فرضية السبب:** [api_sales_post_support.dart:182–195](<lib/services/api/api_sales_post_support.dart#L182-L195>) يعيّن `costPrice` من بيانات العميل أو صفر، لا من تكلفة الخادم؛ [api_routes_m1_pos.dart:287–304](<lib/services/api/routes/api_routes_m1_pos.dart#L287-L304>) يمرر `costPrice` فقط إن أرسله العميل. يلزم حل تكلفة موثوق بالخادم؛ لم يُعدل المنتج هنا.
- **الإصلاح (مُصلَح — بانتظار إعادة اختبار الهاتف):** السبب الجذري أن الخادم كان يأخذ تكلفة البند من جسم الطلب (افتراضي 0) فيعدّ `SalesMutationsDao` الصفر «تكلفة موجودة». الآن الخادم سلطة التكلفة: [server_sale_cost.dart](<lib/services/api/server_sale_cost.dart>) `serverSaleCostItems` يضبط تكلفة كل بند من بيانات الخادم (`products.cost_price` كما يفعل جانب البيع؛ 0 للخدمات/غير المتتبَّع؛ للمرتجع المرتبط بفاتورة: تكلفة البند الأصلي المجمَّدة بمتوسط مرجّح لتكرار الصنف، وإلا تكلفة المنتج) ويتجاهل `costPrice` من العميل (0/سالب/غير رقمي/فرق جوهري) مع سجل `API-SALE-COST client_cost_overridden`. مواضع الاستدعاء قبل `createSalesInvoice` مباشرة في [api_sales_handler.dart:319](<lib/services/api/api_sales_handler.dart#L319>) (POST /api/sales)، [:693](<lib/services/api/api_sales_handler.dart#L693>) (`/api/sales/return`)، [:1038](<lib/services/api/api_sales_handler.dart#L1038>) (ساق مرتجع الاستبدال)، [:1110](<lib/services/api/api_sales_handler.dart#L1110>) (ساق بيع الاستبدال)، و[api_sales_post_support.dart:189](<lib/services/api/api_sales_post_support.dart#L189>) يمرّر التكلفة المتعامَل معها لا بيانات العميل؛ والمسارات `/api/m1/pos/sales` تمرّ عبر `postSale` نفسه. [sales_mutations_dao.dart:403](<lib/data/database/daos/sales_mutations_dao.dart#L403>): المرتجع ذو اللقطة الصريحة (حتى 0) يبقى مجمَّداً ولا يُستبدل بمتوسط المنتج. اختبارات: `test/qa_e2e/server_sale_cost_test.dart` (15) وثابت COGS/المخزون `J12.6` في `test/http_e2e/j12_invariants_http_test.dart`. لم يُوحَّد التقييم (DEFECT-028 خارج النطاق).
- **تأكّد على الهاتف (الجولة 2، 2026-11-15 14:0x–14:55، HONOR، APK من HEAD `d36ce4d0`):** بيع نقدي متصل `POS-1` وبيعان offline→replay (`POS-3`، `POS-5`) وبيع متصل `POS-4`: كل `sales_invoice_items.cost_price=6`، وكل قيد sale يحوي مدين 5211 = 6 ودائن 1136 = 6 إضافة إلى نقد/مبيعات 10، ولا قيد غير متوازن، والمخزون يطابق حركات `stock_movements`. أيضاً بيعتا جهاز الحاضنة الثاني (أرسلتا `costPrice=0`) خُزّنتا بتكلفة 6. التأكيد: [assert_round2_cogs.sql](<tool/phone_e2e/assert_round2_cogs.sql>) `EXIT=0` ([الناتج](<D:/qa/phone2/assert_cogs_r2_final.txt>)). المرتجع المرتبط لم يُختبر على الهاتف (DEFECT-062).



### DEFECT-064 — مبيعات هاتف الكاشير تأخذ رقم `POS-n` من تسلسل الخادم لا `<BRANCH>-T<terminalId>-POS-n` (S3 · PHONE-NUM-FORMAT · مُصلَح — تأكّد على الهاتف)
- **تأكّد على الهاتف، ROUND 3، جهاز واحد:** الإيصالات المتصلة `B1-T1-POS-1..5`، والأوفلاين `B1-T1-POS-6` قبل الشبكة وبعد قتل التطبيق ثم التصريف، والمدير `B1-T1-POS-8` تطابق المخزن. لا `LOCAL-<hex>` ولا تكرار لفاتورة الأوفلاين؛ الرقم 7 خُصص لمحاولة الآجل المرفوضة. [إيصال الأوفلاين](<D:/qa/phone3b/shots/offline-receipt.png>)، [بعد القتل](<D:/qa/phone3b/shots/offline-after-kill.png>)، [logcat](<D:/qa/phone3b/shots/offline-after-kill-logcat.txt>)، [SQL](<D:/qa/phone3b/assert-sales-returns-final.txt>). المقارنة لشاشة الإيصال لا ورقة طابعة؛ جهازان/تصادم فعلي غير مختبرين في هذه الجولة.
- **البيئة:** `com.picpos.pos` debug من HEAD `d36ce4d0` على HONOR SDK 37؛ خادم LAN فوق `127.0.0.1:55432/picpos_qa_phone`؛ جهاز ثانٍ عبر `PgLanHost` على القاعدة نفسها.
- **الخطوات:** دخول cashier على الهاتف المقترن (branch `B1`)، فتح وردية، بيع نقدي متصل، ثم بيعان offline→replay؛ وبالتوازي جهاز الحاضنة المسجّل كطرفية (`terminalId=1`) يرسل بيعين بالرقم `B1-T1-POS-n` عبر `/api/sales`.
- **المتوقع (وفق تعليمات الجولة/NUM-R6):** رقم الفاتورة المطبوع على الهاتف = المخزَّن، بصيغة `B1-T<terminalId>-POS-n`.
- **الفعلي:** الإيصال المتصل طبع `POS-4` وPG خزّن `POS-4` (متطابقان لكن بلا رمز الفرع/الطرفية)؛ بيعا offline طبعا `LOCAL-<8 hex>` وخُزّنا بعد الـreplay `POS-3` و`POS-5` (الإيصال المحلي المؤقت ≠ المخزَّن، بالتصميم «بانتظار الإرسال»). جهاز الحاضنة خزّن `B1-T1-POS-1/2`. لا تصادم رقمي لأن السلسلتين مختلفتا البادئة، لكن الفرع الواحد فيه سلسلتان بصيغتين.
- **الدليل:** [إيصال POS-4](<D:/qa/phone2/shots/r2-n-online-sale2.png>)؛ [logcat](<D:/qa/phone2/shots/r2-n-online-sale2-logcat.txt>)؛ [إيصال LOCAL](<D:/qa/phone2/shots/r2-n-offline-final.png>)؛ استعلام `sales_invoices` في [phone_e2e_report.md](<.agents/qa/phone_e2e_report.md>) (جولة 2).
- **فرضية السبب:** [api_routes_m1_pos.dart:480](<lib/services/api/routes/api_routes_m1_pos.dart#L480>) يمرّر الجسم إلى `postSale` بلا `invoiceNumber/terminalId/clientIpSuffix` فيُعدّ البيع غير عميل في [api_sales_post_support.dart:56–61](<lib/services/api/api_sales_post_support.dart#L56-L61>) ويُولَّد الرقم الافتراضي `POS-n` من الخادم بدل `stampClientInvoiceNumber`. قرار تصميم مطلوب: هل تُرقَّم طرفيات M1 بصيغة الطرفية؟


- **تنفيذ RC1 (2026-11-16):** [عداد الهاتف](<mobile_pos/lib/store/pos_holds_store.dart>) يخصص ويحفظ `<BRANCH>-T<terminalId>-POS-n` قبل الإرسال والطباعة؛ [ترقيم العميل المشترك](<packages/picpos_api_client/lib/src/client_invoice_number.dart>) و[تهيئة M1](<lib/services/api/routes/api_routes_m1_pos.dart>) يربطان الطرفية بالجهاز. **إعادة الهاتف إلزامية:** بيع متصل ونقد أوفلاين، قتل التطبيق وإعادة تشغيله، تصريف الطلب مرة واحدة، مطابقة المطبوع بالمخزن، وجهازان. تصادم رقم قائم ما زال يخضع لإعادة ترقيم الخادم القائمة؛ لا ادعاء ضمان التطابق عند تصادم فعلي أو استعادة نسخة قديمة لعداد الجهاز.

### DEFECT-071 — فاتورة المشتريات تثق بضريبة وإجماليات السطر من العميل (S2 · SERVER-TRUST-PURCHASE · مُصلَح — بانتظار إعادة اختبار)
- **الفعلي:** `POST/PUT /api/purchases` كان يقرأ `taxRate/taxAmount/total` للسطر من الطلب فيُخزَّن ما يرسله عميل/هاتف معدَّل.
- **الإصلاح:** الخادم يشتق النسبة (`effectiveItemTaxRate`) والضريبة والإجمالي والمجاميع ويرفض المخالف بـ422 `totals_mismatch`؛ الحقول الغائبة تُحسب. بونص صفري وفواتير الصفر وخدمة وآجل وتعديل مغطّاة. [server_purchase_totals.dart](<lib/services/api/server_purchase_totals.dart>)، [api_purchase_handler.dart:189](<lib/services/api/api_purchase_handler.dart#L189>)، [:1377](<lib/services/api/api_purchase_handler.dart#L1377>). اختبار: `test/qa_e2e/server_trust_test.dart` وJ7.4/J7.5. التفاصيل: [server_trust_audit.md](<.agents/qa/server_trust_audit.md>).

### DEFECT-065 — عروض الأسعار وأوامر الشراء/البيع تثق بالضريبة والإجماليات من العميل (S2 · SERVER-TRUST-DOCS · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** [server_document_totals.dart](<lib/services/api/server_document_totals.dart>) يشتق ضريبة/إجمالي البند والترويسة (حساب المبيعات نفسه للعروض عبر [server_invoice_math.dart](<lib/services/api/server_invoice_math.dart>)) ويرفض المخالف 422؛ مواضع الاستدعاء في [api_data_documents.dart](<lib/services/api/data/api_data_documents.dart>).

### DEFECT-066 — توزيع التكاليف المحمّلة يُؤخذ من العميل (S1 · SERVER-TRUST-LANDED · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** الخادم يعيد حساب التوزيع بـ`calculateAllocations` نفسها؛ توزيع العميل المخالف → 422 ولا تبقى ورقة. [server_landed_cost_guard.dart](<lib/services/api/server_landed_cost_guard.dart>)، [api_data_operations.dart:129](<lib/services/api/data/api_data_operations.dart#L129>).

### DEFECT-067 — سند الإدخال المخزني: قيمة/تكلفة غير مفحوصة (S3 · SERVER-TRUST-BOND · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** تكلفة الإدخال منتهية وغير سالبة، و`totalValue` المرسَلة = Σ qty×cost أو 422؛ سند الإخراج يتجاهل تكلفة العميل أصلاً (اختبار يثبته). [server_inventory_bond_guard.dart](<lib/services/api/server_inventory_bond_guard.dart>).

### DEFECT-068 — مرتجع المشتريات يثق بتكلفة العميل (S1 · SERVER-TRUST-PURCHASE-RETURN)
- **الجذر:** المساران `/api/purchases/return` و`/return/edit` كانا يستخدمان `unitCost` و`totalReturn` من جسم العميل في عكس WAC/المخزون/التسوية.
- **الإصلاح:** تُثبت تكلفة الوحدة من سطر فاتورة الشراء (وعند تكرار الصنف تُطابق الأسطر بترتيبها)، ويُحسب أساس الرد Σ(الكمية×التكلفة)؛ القيم المرسلة المخالفة → 422 `totals_mismatch` قبل أي كتابة. تُولّد مذكرة edit معرّفاً فريداً جديداً لتجنّب تصادم قيد `global_id`. تبقى ضريبة المرتجع من ضريبة الفاتورة الأصلية بنسبة الكمية، وأسطر البونص ذات التكلفة صفر قابلة للرد.
- **الاختبار:** `test/qa_e2e/server_trust_test.dart` يغطي رفض التكلفة/الإجمالي دون كتابة، قبول المبالغ الصحيحة والحقول الغائبة، وبونص التكلفة الصفرية. شُغّل الملف سابقاً ومرّت 26 حالة قبل إضافة حالات هذه الجولة؛ يلزم إعادة التشغيل النهائي. لم يُشغّل HTTP E2E بعد.

### DEFECT-069 — رصيد الطرف قابل للكتابة من API (S1 · SERVER-TRUST-PARTY-BALANCE)
- **الجذر:** `postParty` و`putParty` كانا يكتبان `balance` الخام بلا قيد.
- **الإصلاح:** إنشاء طرف برصيد غير صفري يرفض 422 `party_balance_not_writable` برسالة عربية تطلب سند الرصيد الافتتاحي (لا يوجد مسار API حالي لذلك السند)؛ التعديل يحتفظ بالرصيد الحالي ويسجل الرصيد غير الصفري المرسل. واجهة سطح المكتب و`party_sync_strategy.dart` وExcel `excel_service.dart` تبقى تدفقات محلية خارج API.
- **الاختبار:** `test/qa_e2e/server_trust_test.dart` (أثبت رفض إنشاء غير صفري وبقاء الرصيد بعد التعديل مع سجل؛ 26 اختباراً مرّ في تشغيل هذا الملف). لم يُختبر مسار فتح رصيد محاسبي لأنه غير موجود في API.

### DEFECT-070 — ضريبة شراء هاتف المستودع تختلف عن المكتب (S2 · SERVER-TRUST-WH-TAX)
- **الجذر:** الحساب كان يستخدم `p.taxRate` على إجمالي السطر قبل خصمه، بلا إعفاء الصنف أو الافتراضي.
- **الإصلاح:** يستدعي المسار `deriveServerPurchaseTotals` نفسه المستخدم لـ`POST/PUT /api/purchases`؛ لا تغيير في المخطط.
- **الاختبار:** `test/integration/wh_purchase_invoice_test.dart` يثبت ضريبة خصم السطر وإعفاء الصنف عبر HTTP harness؛ التشغيل معلّق.

### DEFECT-072 — نسخ التسليم ليست تجريبية فعلاً، وحدود التجربة غير مفروضة (S1 · TRIAL-NOT-ENFORCED · مُصلَح — بانتظار إعادة اختبار)
- **الجذر (file:line قبل الإصلاح):** [product_crud_dao.dart:491](<lib/data/database/daos/product_crud_dao.dart#L491>) و[party_dao.dart:188](<lib/data/database/daos/party_dao.dart#L188>) كانا يفرضان الحدّ داخل `if (AppConfig.isDemo)`؛ و`AppConfig.isDemo` = `bool.fromEnvironment('IS_DEMO', defaultValue:false)` ([app_config.dart:30](<lib/core/config/app_config.dart#L30>)) ولا `build_picpos.bat` ولا `build_release.bat` ولا CI يمرّر `IS_DEMO` ⇒ الحدود **ميتة** في كل بناء. وتحديث التفعيل عند الإقلاع كان بنفس الشرط ([app_main_screen_lifecycle.dart:28](<lib/app_main_screen_lifecycle.dart#L28>)). وحدّ الفواتير (200) لم يُفرض في أي مسار بيع/شراء، ولا حدّ للقيود. وصف `trial_policy` كان يُقرأ من صف إعدادات قابل للتعديل ([license_service.dart:229](<lib/services/license_service.dart#L229>)) فيجمّد القيمة القديمة أو يرفعها.
- **ما لم يكن السبب:** `isActivatedCached = true` تُضبط فقط بعد التحقق بتوقيع Ed25519 ومعرّف الجهاز ([license_service.dart:155,198,205,310](<lib/services/license_service.dart#L155>)) — لا مفتاح تطوير ولا بذرة تضبطها. الخادم/وضع الخادم يستعمل نفس العملية وبقي بلا فرض لنفس السبب.
- **الإصلاح:** التجريبي هو الافتراضي؛ الخروج منه ببناء `FULL_BUILD=true` صريح (`PICPOS_FULL_BUILD=1` في سكربتات .bat) ([trial_limits.dart](<lib/core/trial/trial_limits.dart>)، [trial_bootstrap.dart](<lib/services/trial_bootstrap.dart>) يسجّل `[TRIAL] mode=trial limits=50/50/50`). الحدود 50/50/50 تُفرض بفحص واحد `enforceTrialLimit` داخل معاملة الكتابة في: `createSalesInvoice` (يغطي سطح المكتب وAPI والهاتف) و`createPurchaseInvoice` و`createJournalEntry` (اليدوي فقط) و`insertProduct` (واستيراد Excel/CSV يمرّ على المسار الفردي في التجربة)، والعدّادات من الجداول لا الذاكرة ([trial_usage_dao.dart](<lib/data/database/daos/trial_usage_dao.dart>)). API يردّ 402 `trial_limit_reached` برسالة عربية والمتبقي ([api_errors.dart](<lib/services/api/api_errors.dart>)). شريط «نسخة تجريبية — المتبقي…» وحوار الحدّ في الواجهة ([trial_usage_banner.dart](<lib/presentation/widgets/trial_usage_banner.dart>)).
- **قرارات معلنة (للمالك):** الفواتير = بيع + شراء معاً (50)، المرتجعات لا تُحتسب ولا تُحجب، والمحذوف/الملغى يبقى محسوباً؛ القيود = اليدوية فقط (`is_auto_posted=0` وبلا `reference_type`).
- **الاختبار:** `test/unit/trial_limits_test.dart`، `test/widget/trial_usage_ui_test.dart`.

### DEFECT-073 — مرتجع المبيعات منحة افتراضية للكاشير الأساسي (S3 · RETURN-GRANT-BASIC-CASHIER · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** حُذف `sales_return_create` من دور «كاشير» في [role_grant_matrix.dart](<lib/core/permissions/role_grant_matrix.dart>) و[database_seeder_permissions.dart](<lib/data/database/database_seeder_permissions.dart>) و[database_seeder_postgres.dart](<lib/data/database/database_seeder_postgres.dart>)؛ يبقى للكاشير المتقدم ومدير الفرع. هذه **منحة افتراضية فقط** ولا يُسحب شيء من قواعد قائمة (لا عملاء قائمون؛ منحة أدمن لا تُمسّ). الكاشير الأساسي يطلب موافقة مدير وAPI يقبل `X-Approval-Proof` (اختبار).
- **الاختبار:** `test/unit/role_grant_matrix_test.dart`، `test/unit/api_sales_handler_perm_gates_test.dart`، `test/qa_e2e/phone_default_grants_test.dart`.

### DEFECT-074 — قيد البيع لا يتبع حساب الخزنة المستقبلة (S1 · SALE-RECEIVING-SAFE-ACCOUNT · مُصلَح — بانتظار إعادة اختبار)
- **الجذر:** تصنيف قناة الدفع لا يساوي نوع الخزنة. كان مسار DAO يبحث عن خزنة `click` لساق Click فيسقط إلى حساب Click الافتراضي عندما يستلم بنك المال؛ كما كان الآجل الجزئي يُدين النقد دائماً.
- **الإصلاح:** [المحلل المشترك](<lib/services/sale_receiving_safe_accounts.dart>) يقرأ كل سند قبض فعلي ومبلغه وحساب خزنته المرتبط، بلا تجميع حسب القناة/نوع الخزنة. يستخدمه [DAO النقدي](<lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>) و[DAO الآجل](<lib/data/database/daos/accounting_autopost_documents_dao.dart>) و[مستودع الخزينة](<lib/data/repositories/treasury_repository_impl.dart>) و[مصنع القيد](<lib/services/journal_entry_factory.dart>). يبقى الرجوع التاريخي للأغراض عند غياب سندات القبض؛ الرابط المكسور لا يتحول إلى نجاح صامت.
- **الدليل النهائي:** 27 سيناريو محاسبي ناجح ضمن QA المتسلسل (490 ناجحاً، 1 متجاوز)، و13 حالة [j13](<test/http_e2e/j13_phone_payments_http_test.dart>) ناجحة ضمن HTTP الكامل (56/56)، ومنها Click=100 ومختلط=70 على حساب خزنة البنك. شمل الإصلاح أيضاً القنوات المدفوعة في [إيراد التوصيل المؤجل](<lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart>). البوابات الصريحة 103/103؛ التفاصيل والسجلات في [تقرير التنفيذ](<.agents/qa/phone_rc1_implementation_report.md>).
- **إعادة الهاتف إلزامية:** Click/تحويل/بطاقة إلى خزنة بنك ثم خزنة Click، مختلط بخزنتين، ونقد وآجل؛ SQL يثبت حساب الساق ومبلغ الخزنة وتساوي المدين والدائن، وليس التوازن وحده.

### DEFECT-075 — البحث العربي للمستودع لا يشمل الكتالوج غير المحمل (S2 · PHONE-WH-ARABIC-CATALOG · مُصلَح — بانتظار إعادة اختبار)
- **الجذر:** بحث SQL بـ`LIKE` خام وحد 20 بلا صفحات؛ التطبيع المحلي كان يشمل الأجوبة السابقة فقط.
- **الإصلاح:** [صفحات الهوية والبحث المطبع](<lib/services/api/m1_wh/wh_item_catalog.dart>) و[عميل الصفحات](<packages/picpos_api_client/lib/src/wh_item_catalog.dart>) و[كتالوج الهاتف](<mobile_warehouse/lib/store/wh_item_catalog.dart>) تحفظ هوية الأصناف في المخزن المشفر الموجود، بلا كميات أو تكلفة. بحث المشتريات يسترجع بيانات الضريبة/الصلاحية/التكلفة المسموح بها قبل إضافة نتيجة محلية؛ بحث المورد مطبع كذلك. لا تغييرات Drift أو مخطط محلي جديد.
- **الاختبار النهائي:** [صفحات وصلاحيات الخادم](<test/qa_e2e/warehouse_item_catalog_test.dart>) ضمن QA الناجح 490، و[الاستعادة والبحث والأوفلاين](<mobile_warehouse/test/wh_item_catalog_test.dart>) و[اختيار صنف بلا باركود في الجرد والاستلام](<mobile_warehouse/test/barcode_free_document_search_test.dart>) ضمن حزمة المستودع الناجحة 209 (1 متجاوز). النتائج المخبأة تبقى موسومة بعد الاختيار وتخفي الكميات القديمة؛ رفض الصلاحية ليس نجاحاً مخبأً. نتائج الحزم الخمس والتحليل في [تقرير التنفيذ](<.agents/qa/phone_rc1_implementation_report.md>).
- **إعادة الهاتف إلزامية:** اسم عربي لم يسبق البحث عنه، التشكيل/الهمزات/الأرقام، جزء كود وباركود، تحميل أكثر من 200 صنف ثم إعادة التشغيل دون شبكة، عدم عرض كمية مخبأة كأنها حية، الشراء والتحويل والسند والجرد، وحذف الكتالوج عند إلغاء الاقتران.
- **ROUND 3 — تحقق جزئي، لا إغلاق:** بحث متصل `ارز` و`معكرونة` و`قهوه` و`حلوي` و`123` وجد الصيغ العربية المزروعة، و`259` وجد الصنف 260. [الصفحة المتأخرة](<D:/qa/phone3b/shots/warehouse-page260-search-live.png>)، [التشكيل](<D:/qa/phone3b/shots/warehouse-diacritics.png>)، [logcat](<D:/qa/phone3b/shots/warehouse-diacritics-logcat.txt>). اختبار الاستعادة دون شبكة لم يكتمل بعد القفل المحلي؛ الشراء/التحويل/الجرد غير مختبرة.

### DEFECT-076 — كمية وحدتين بسعر الكتالوج تُرفض كبيع تحت التكلفة (S2 · PHONE-QTY-PRICE-GUARD · مُصلَح — تأكّد على الهاتف)
- **البيئة والخطوات:** ROUND 3، HONOR `A3SQUT5530001476`، APK HEAD `cb34d952`، قاعدة `127.0.0.1:55432/picpos_qa_phone4`. دخول `manager` بدور «مدير فرع» الافتراضي؛ وردية مفتوحة؛ إضافة `Phone QA Milk` مرتين (quantity=2، unitPrice=10، costPrice=6)، ثم «معاينة السعر».
- **المتوقع:** إجمالي 20، تكلفة 12، لا حاجة إلى `pos_price_edit` للبيع بسعر الكتالوج. **الفعلي:** رفض «سعر السطر أقل من التكلفة ويحتاج صلاحية pos_price_edit» قبل اختيار وسيلة الدفع. بيع وحدة واحدة من الصنف نفسه نجح؛ بعد تخفيض الكمية إلى 1 وإضافة صنف ثانٍ صار الإجمالي 20 واجتازت المعاينة ووصلت لفحص الائتمان. لم تُضف منح لتجاوز الرفض.
- **الدليل:** [الرفض](<D:/qa/phone3b/shots/credit-limit-current.png>)، [السلة بكمية 2](<D:/qa/phone3b/shots/manager-cart-expanded.png>)، [logcat](<D:/qa/phone3b/shots/credit-limit-current-logcat.txt>)، [SQL سعر/تكلفة الصنف](<D:/qa/phone3b/manager-credit-sql.txt#L19-L22>)، [سجل المضيف](<D:/qa/logs/phone3b_host.utf8.log>). logcat الملتقط لا يحوي استثناء Flutter مفسِّراً؛ الرفض ظاهر على الشاشة والخادم لا يحفظ الفاتورة.
- **الجذر المؤكد:** منتج الهاتف كان يزيد `quantityInBase` عند المسح، ويعيد ضربه في الكمية عند التعديل؛ بينما [الحارس:184–196](<lib/services/api/server_price_discount_guard.dart#L184-L196>) يعتبره معامل الوحدة، و[DAO:421–428](<lib/data/database/daos/sales_mutations_dao.dart#L421-L428>) يضربه في الكمية لخصم المخزون. لذلك quantity=2/factor=2 يجعل تكلفة وحدة البيع 12 بدلاً من 6.
- **الإصلاح:** [تعديل الكمية:1520–1531](<mobile_pos/lib/screens/sale_page.dart#L1520-L1531>) و[المسح:1570–1583](<mobile_pos/lib/screens/sale_page.dart#L1570-L1583>) يتركان المعامل ثابتاً؛ [ترحيل المسودات](<mobile_pos/lib/store/sale_draft_units.dart>) يحوّل v1 إلى معامل للوحدة دون تغيير المبيعات الموقعة/المصفوفة. [محلل الخادم](<lib/services/api/server_sale_unit_factor.dart>) يأخذ معامل `unitName` المعروف من جدول وحدات الصنف، وبلا اسم وحدة مطابق لا يقبل قيمة العميل إلا إن كانت 1 أو معاملاً موجوداً فعلاً في وحدات الصنف؛ الشكل القديم factor=quantity لصنف له وحدة أساسية يصير 1، وأي معامل مجهول يصير 1 (لا يُنقص التكلفة ولا يُثق بالعميل). يستعمله [مسار البيع](<lib/services/api/api_sales_handler.dart#L179-L189>) و[معاينة M1](<lib/services/api/routes/api_routes_m1_pos.dart#L269-L281>)؛ [إعادة بناء السطور](<lib/services/api/api_sales_post_support.dart#L153-L164>) تحتفظ بالمعامل المصحح، ولا تعيده من الطلب الخام. مسار المستند المرتجع يحتفظ بتحويله التاريخي.
- **إعادة الهاتف إلزامية:** على APK جديد وبالدور نفسه بلا منح إضافية: مسح وتعديل كمية 1 ثم 2 ثم 5، المعاينة والدفع، إعادة فتح مسودة قديمة، carton=12 ثم piece=1؛ إثبات المخزون وCOGS ورفض سعر حقيقي دون التكلفة. الهاتف غير متاح أثناء هذا الإصلاح، فلا يُعد هذا إغلاقاً على الجهاز.

- **تأكيد الهاتف (الجولة 4، 2026-11-16 ~16:28-16:31، APK شجرة العمل):** بيع نقدي لنفس الصنف بسعر الكتالوج 10 بالكمية 1 ثم 2 ثم 5 (معاينة ودفع) قُبِل: `B1-T1-POS-1/2/3`؛ المخزون 100→92 = مجموع الحركات؛ `cost_price=6` لكل سطر؛ COGS 5211/1136 = 6×الكمية؛ القيود متوازنة (`tool/phone_e2e/assert_round4.sql` EXIT=0، [النتيجة](<D:/qa/phone5/assert_s125.txt>)). وبيع 3 قطع من صنف له جدول وحدات (piece=1/carton=12) قُبِل `POS-4` والمخزون 100→97 ([النتيجة](<D:/qa/phone5/assert_s4.txt>))؛ [إيصال 2](<D:/qa/phone5/shots/r4-s2-receipt.png>). **خارج ما أثبته الهاتف:** رفض بيع تحت التكلفة وبيع بالكرتون: واجهة الكاشير بلا تعديل سعر ولا اختيار وحدة (لا `pos_price_edit` ولا وحدات في `mobile_pos/lib`)، فبقيا على اختبارات HTTP/widget فقط.

### DEFECT-077 — شاشة بيع الهاتف تتجاوز عمودياً عند رسالة رفض طويلة/فتح لوحة المفاتيح (S3 · PHONE-SALE-FONT-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الخطوات:** نفس البيئة؛ سلة موسعة بسطرين، رفض آجل بحد 25 ورصيد 10 ومبلغ جديد 20؛ تغيير `font_scale` إلى 1.3. كذلك فتح حقل البحث ولوحة المفاتيح عند 0.85 مع السلة الموسعة.
- **المتوقع:** إمكانية تمرير المحتوى دون overflow أو تغطية حقل البحث. **الفعلي:** شريط `BOTTOM OVERFLOWED BY 88 PIXELS` عند 1.3، و`77 PIXELS` مع لوحة المفاتيح عند 0.85. أُعيد `font_scale=0.85`.
- **الدليل:** [تكبير 1.3](<D:/qa/phone3b/shots/font130-payment.png>)، [لوحة المفاتيح](<D:/qa/phone3b/shots/search-keyboard.png>)، [logcat التكبير](<D:/qa/phone3b/shots/font130-payment-logcat.txt>)، [logcat كامل](<D:/qa/phone3b/round3-full-logcat.txt>). شريط Flutter المرئي هو دليل overflow؛ السجل الملتقط لا يحوي رسالة RenderFlex، فلا يُدّعى وجودها فيه. اسم لقطة `font130-payment` لا يعني فتح حوار الدفع؛ هي شاشة البيع بعد الرفض.
- **الجذر المؤكد:** عمود البيع السابق كان يجمع ملخص السلة والسلة وfooter برسالة خطأ غير محدودة؛ النص الكبير/لوحة المفاتيح يستهلكان حصة الكتالوج. [رسالة مقيدة بتمرير وتخطيط ارتفاع مضغوط](<mobile_pos/lib/screens/sale_phone_layout.dart#L16-L49>) مربوطان في [footer:1734](<mobile_pos/lib/screens/sale_page.dart#L1734>) و[التخطيط:1970](<mobile_pos/lib/screens/sale_page.dart#L1970>). ثبت أيضاً overflow في بيع المندوب 2px عند 1.0 و30px عند 1.3 مع viewInsets=260، بالعربية والإنجليزية؛ [التخطيط المستقل](<mobile/lib/screens/phone_sale_workspace.dart>) يتيح تمرير كامل مساحة البيع عند ضيق الارتفاع.
- **إعادة الهاتف إلزامية:** 0.85/1.0/1.3، RTL/LTR، سلة موسعة طويلة ورسالة رفض ائتماني طويلة، فتح/إخفاء لوحة المفاتيح، الوصول لآخر سطر وزر الدفع، حوار الدفع المختلط والمرتجع ونماذج المستودع وبيع المندوب. اختبارات widget ليست بديلاً عن IME الحقيقي؛ لا هاتف/adb متاح في هذه الجولة.

### DEFECT-078 — حقل بحث شاشة البيع لا يقبل الإدخال بلوحة المفاتيح الفعلية بعد إصلاح 077 (S2 · PHONE-SALE-SEARCH-IME · قيد التحقق)
- **الخطوات (هاتف HONOR DNP-NX9، Android 17، SwiftKey، font 0.85، APK من شجرة العمل فوق cb34d952):** كاشير: تبويب البيع ← لمس حقل «امسح الباركود أو ابحث عن صنف» ثم `adb shell input text Carton` (أو لمس الحقل بيد فقط). كذلك حقل «اكتب الباركود يدوياً» في شاشة الماسح فوق البيع. المندوب: فاتورة بيع ← لمس حقل البحث. للمقارنة: حقل البحث في تبويب المرتجعات ونماذج المستودع ونافذة موافقة المدير تفتح اللوحة وتقبل النص في الجلسة نفسها.
- **المتوقع:** تظهر لوحة المفاتيح ويظهر النص ويُرشَّح الكتالوج (كما في الجولة 3 على APK الأقدم). **الفعلي:** الحقل يأخذ التركيز (إطار أزرق) لكن لا تظهر لوحة مفاتيح ولا يُدخَل أي نص؛ `dumpsys input_method` يعطي `mInputShown=false`. logcat: `onRequestShow ... SHOW_SOFT_INPUT` من التطبيق ثم بعد ~320ms `onRequestHide at ORIGIN_CLIENT reason HIDE_SOFT_INPUT`. تكرر بعد force-stop للتطبيق وإعادة تشغيل SwiftKey. بحث الأصناف النصي (عربي/لاتيني) في الكاشير والمندوب غير قابل للاستعمال على الهاتف، فلم يُختبر بحث الهمزات/التشكيل في المندوب.
- **الأدلة:** [الكاشير بعد لمس الحقل](<D:/qa/phone5/shots/r4-c-search-kb.png>)، [نفس الحقل مرة ثانية](<D:/qa/phone5/shots/r4-kbtest5.png>)، [الماسح اليدوي](<D:/qa/phone5/shots/r4-c-barcode.png>)، [المندوب 1.3](<D:/qa/phone5/shots/r4-van-f13-kb.png>) و[قبله](<D:/qa/phone5/shots/r4-van-sale.png>)؛ للمقارنة لوحة المفاتيح تعمل في [المرتجعات](<D:/qa/phone5/shots/r4-ret1.png>) و[حوار الموافقة 1.3](<D:/qa/phone5/shots/r4-f13-approval-kb.png>). logcat: مقتطف `adb logcat -d` بعد لمس الحقل (`D:/qa/phone5` لا يحوي ملفاً منفصلاً له؛ الأسطر منقولة أعلاه).
- **فرضية الجذر (غير مثبتة بكسر الكود):** إصلاح 077 أضاف فرعين غير مفتاحيين للشجرة يتبدّلان عند ضيق الارتفاع: [sale_phone_layout.dart:19](<mobile_pos/lib/screens/sale_phone_layout.dart#L19>) (`box.maxHeight < 360` ← `SingleChildScrollView` بدل `Column` مع `catalog` كأول ابن) و[phone_sale_workspace.dart:11](<mobile/lib/screens/phone_sale_workspace.dart#L11>) (`maxHeight >= 600` وإلا `SingleChildScrollView`). عند ظهور IME ينكمش الارتفاع فيتبدّل الفرع وتُعاد إنشاء عناصر `TextField` (حقل البحث هو أول ابن) فتُغلق وصلة الإدخال ويُرسَل HIDE. حقل الماسح اليدوي يتأثر لأن صفحة البيع تحته تعيد البناء وتستعيد تركيزها. الإصلاح المقترح: `GlobalKey`/`KeyedSubtree` للـcatalog أو تخطيط واحد بلا تبديل فروع (`CustomScrollView` slivers)، واختبار widget بكتابة فعلية بعد رفع `viewInsets` لا مجرد عدم overflow.
- **الخطورة:** S2 — لا يمكن البحث بالاسم في شاشة البيع بالهاتف عند فتح اللوحة (يبقى الباركود/القائمة)؛ ليس فقدان بيانات.
- **إعادة اختبار الهاتف (HONOR DNP-NX9، 16/11/2026) — جزئي:** على الكاشير عند `font_scale=0.85` و`1.3` ظهرت SwiftKey وبقيت `mInputShown=true` أثناء إدخال النص؛ البحث `PHONE-000` رشّح `Phone QA Milk`. سجّل logcat `SHOW_SOFT_INPUT`/`onShown` بلا `HIDE_SOFT_INPUT` من التطبيق في [سجل الحقل](<D:/qa/phone/20261116_s078_round5/pos-search-ime-logcat.txt>) و[سجل 1.3](<D:/qa/phone/20261116_s078_round5/pos-scale13-ime-logcat.txt>). في الماسح اليدوي أُدخل `6221234567890` مع بقاء اللوحة، وبلا `HIDE_SOFT_INPUT` في [السجل](<D:/qa/phone/20261116_s078_round5/pos-scanner-ime-logcat.txt>). لقطة 1.3 بلا overflow: [النتيجة مع اللوحة](<D:/qa/phone/20261116_s078_round5/pos-scale13-filtered-ime.png>)؛ الإجمالي وأزرار المعاينة/التعليق ظاهرة بعد إخفاء اللوحة في [اللقطة](<D:/qa/phone/20261116_s078_round5/pos-scale13-pay-reachable.png>). لم يُثبت بحث الأسماء العربية/الهمزات: تطبيق الكاشير بقي offline إلى الاقتران القديم، واستعلام `أرز` لم يُظهر نتائج من الكتالوج المحلي؛ لا يُعامل ذلك كخلل بحث مثبت.
- **غير مكتمل:** لم أصل إلى حقل فاتورة المندوب على الهاتف. كان التطبيق مقترناً بمضيف سابق؛ لم ألغِ الاقتران أو أمسح البيانات لأن للكاشير سلة قائمة، ولم يوجد إذن لمسحها. أُوقف مضيفا LAN/cloud بعد فحص الإقلاع، واستُعيد `font_scale=0.85` وأزيلت قواعد `adb reverse`. لا يُغلق العيب قبل اختبار حقل بحث المندوب وبحث العربية على مضيف متصل.
- **مراجعة الاختبارات:** اختبارات البيع تثبت بقاء `EditableText`/التركيز/اتصال الإدخال عبر تغيّر `viewInsets` وتستمر في الإدخال، واختبار الماسح يستخدم `FakeScanFeed`؛ لذلك لا يغني عن إثبات الجهاز، خصوصاً لمسار الكاميرا الحقيقي.

### DEFECT-079 — رسالة «تم رفض إذن الكاميرا» تبقى بعد منح الإذن والعودة إلى التطبيق (S2 · PHONE-CAMERA-PERMISSION-RESUME · مُصلَح — تأكّد على الهاتف)
- **المصدر:** بلاغ المالك على الهاتف الحقيقي (16/11/2026): منح الإذن من داخل التطبيق ثم العودة، فبقيت الرسالة نفسها ولم تعمل الكاميرا.
- **تحقق مني (dumpsys):** ndroid.permission.CAMERA: granted=true لـcom.picpos.pos (والمستودع/المندوب/الإدارة granted=false لأنها لم تُطلب بعد). أي أن الإذن ممنوح فعلاً والتطبيق لا يعيد التحقق.
- **السبب من الكود (فرضية قوية):** لا يوجد استماع لـAppLifecycleState.resumed ولا إعادة تشغيل للماسح بعد تغيّر الإذن: mobile_pos/lib/scan/product_scan_feed.dart (~L42-61: MobileScannerController يُنشأ مرة واحدة و_problem يُضبط على permissionDenied ولا يُمسح)، وmobile_pos/lib/scan/product_scanner_page.dart (~L171-200: غطاء scan.problem وزر الإعدادات فقط)، وmobile_pos/lib/scan/camera_scan_view.dart (الخطأ يُرسم عبر errorBuilder ولا يُعاد start())؛ وبالنمط نفسه: mobile_warehouse/lib/scan/camera_scan_view.dart، mobile_admin/lib/scan/camera_scan_view.dart، mobile/lib/screens/barcode_scanner.dart، mobile/lib/screens/pairing_scan_view.dart.
- **المطلوب:** عند 
esumed بعد خطأ إذن/كاميرا يُعاد controller.start() تلقائياً مع زر «إعادة المحاولة»، وإذا مُنح الإذن من نافذة النظام تبدأ الكاميرا دون إعادة تشغيل التطبيق؛ اختبارات widget بوحدة تحكم وهمية؛ ثم إعادة اختبار على الهاتف للتطبيقات الأربعة.

- **الإصلاح (16/11/2026):** `scanner_resume_retry.dart` جديد في mobile_pos/mobile_warehouse/mobile_admin/mobile: يراقب `AppLifecycleState.resumed` ويستدعي `controller.start()` فقط عند وجود خطأ (حارس ضد التكرار) + زر «إعادة المحاولة» (`scan.retry`) في كل حالة خطأ؛ مشغّل المنتجات في الكاشير عبر `RetryableScanFeed`. السبب: `mobile_scanner` يتجاهل resumed حين `hasCameraPermission` false (mobile_scanner.dart:didChangeAppLifecycleState). اختبارات widget في الحزم الأربع (scanner_resume_test.dart) ناجحة؛ الهاتف الحقيقي (كاشير، الربط→مسح QR): منح الإذن + HOME + إعادة الفتح بنفس PID فبدأت الكاميرا، وزر الإعادة بعد المنح بدأها أيضاً. لم يُجرَّب على الهاتف: مشغّل المنتجات (يحتاج ربطاً)، والمستودع/الإدارة/المندوب.

### DEFECT-080 — إدراج الصنف البديل يتجاوز حصة التجربة (S1 · TRIAL-PLACEHOLDER-PRODUCT · مُصلَح — بانتظار إعادة اختبار)
- **البيئة:** شجرة العمل فوق `689993b1`، قاعدة SQLite حقيقية في الذاكرة، تفعيل حصة التجربة 50/50/50. النسخ الأصلية تحت `D:\qa\backup-trialgaps\`.
- **الجذر:** `resolveProductId` في [api_handler_base.dart:619](<lib/services/api/api_handler_base.dart#L619>) كان يستعمل إدراجاً خاماً في `products`، وهي كلها أصناف محسوبة. الدالة موجودة تحت `lib/services/api` لا `lib/data`.
- **الفشل قبل الإصلاح:** بعد 49 صنفاً، إنشاء البديل رقم 50 ثم بديل آخر لا يرمي `TrialLimitException`. وعند 50 صنفاً، مسار البيع يُدرج البديل ثم يفشل لاحقاً بالمخزون (422 بدلاً من 402)، فيترك صنفاً فوق الحصة. [سجل الفشل](<D:/qa/logs/trialgaps-red.utf8.log>).
- **الإصلاح:** استعمال `insertProduct` نفسه؛ فحص العدد والإدراج داخل معاملته القائمة، بلا تعديل baseline ولا مخطط. حلّ هوية صنف موجود عند الحصة لا ينشئ صفاً ولا يُحجب.
- **التحقق:** [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>)؛ 19 حالة نجحت بعد الإصلاح في [السجل](<D:/qa/logs/trialgaps-green1.utf8.log>)، ومنها رفض البديل 51 على DAO/API بلا فاتورة أو صنف إضافي.

- **نتيجة مراجعة 17/11/2026:** عُدّ هذا الإصلاح سليماً في [المراجعة المستقلة](<.agents/qa/review_trial_gaps.md#L93-L96>)؛ رفض الحزمة كان بسبب F1/F2/F3/F5، لا إدراج البديل. أُبقي تعديل `insertProduct` دون توسيع. أعيد فحص البديل 50/51 ضمن [QA الكامل](<D:/qa/logs/trialgaps2_qa_e2e_complete.log#L76539>) الناجح 602 مع skip موروث واحد؛ النسخ الاحتياطية لجولة التصحيح تحت `D:\qa\backup-trialgaps2\`.

### DEFECT-081 — العميل يختار إعفاء قيده من العدّ، بما فيه إعادة الطابور (S1 · TRIAL-JOURNAL-SOURCE-TRUST · مُصلَح — بانتظار إعادة اختبار)
- **الجذر:** [معالج القيود](<lib/services/api/data/api_data_accounting.dart>) مرّر علم العميل ومصدره مباشرة إلى DAO؛ الحارس لا يعدّ إلا `!isAutoPosted && referenceType == null`. يكفي `true` أو أي مصدر غير null. ملاحظة تدقيق: كتابة `?? true` القديمة كانت ميتة لأن `parseBool` يعيد bool؛ غياب العلم وحده بلا مصدر رُفض فعلاً في اختبار الضبط، بخلاف الوصف السابق للثغرة.
- **الفشل قبل الإصلاح:** 200 بدلاً من 402 عند تزوير العلم/المصدر؛ القيد المحفوظ لا يزيد العداد. وإعادة طابور مؤهّلة بالدخول الحقيقي سجّلت قيدين كـ`synced` فوق الحصة ([إعادة إنتاج الطابور](<D:/qa/logs/trialgaps-replay-red.utf8.log>)). المحاولة الأولى للطابور اصطدمت بفقد جلسة دخول في fixture، فصُحّح ترتيب الدخول وأعيد التشغيل؛ ليست دليلاً على عيب التجربة.
- **مراجعة مستقلة — رُفض الإصلاح الأول:** [review_trial_gaps.md](<.agents/qa/review_trial_gaps.md>)، F1/F2/F3: محا تصنيف القيود حتى على التثبيت المفعّل، وعطّل إزالة التكرار بالمرجع وإعفاء الفترة، وأقرّ مصادر بمعرّفات محلية ومساواة كسور تامة. نجاح اختبارات الجولة الأولى لم يكن دليلاً على صحة هذا السلوك.
- **التصحيح:** [مسار القيود](<lib/services/api/data/api_data_accounting.dart#L247-L263>) يعيد تمرير `referenceType/referenceId/isAutoPosted` إلى DAO كما كانت. [createClientJournal](<lib/services/api/server_journal_source.dart#L19-L35>) يرجع مباشرة لمسار DAO القديم عندما تكون الحدود غير فعالة؛ أثناء التجربة يفحص الحصة داخل المعاملة ويكتب وسم الخادم `trial:api_journals` في `idempotency_key`، مستقلاً عن التصنيف. يحسبه [العداد](<lib/data/database/daos/trial_usage_dao.dart#L10-L22>) مرة واحدة حتى لو ادّعى العميل مصدراً آلياً.
- **هوية الإقرار المصححة:** `globalId` للقيد فقط، بما فيها قيود السندات المخزّنة `is_auto_posted=0`. أُزيلت مطابقة المصدر/السطور تماماً؛ فلا تخمين لمعرف مستند/حساب ولا مساواة كسور. تصادم مرجع محلي سيُبتلع بحارس DAO يُرفض صراحةً بـ409 `journal_source_identity_required` في التجربة، لا يُقرّ كمستند آخر. بقيت إزالة التكرار القديمة بالمرجع وأسمائه البديلة على التثبيت المفعّل، وإعفاءات الافتتاح/الإقفال في الحالتين. فحص نهائي كشف catch عميل يبتلع 409 الجديد؛ [red مستقل](<D:/qa/logs/trialgaps2_red_identity_push.log>) أثبته في الإنشاء والمهمة المؤجلة. [trial_journal_sync.dart:10–30](<lib/data/database/trial_journal_sync.dart#L10-L30>) يسجل الرفض في التعارضات غير المحلولة ثم يعاد رميه في الإنشاء والاعتماد؛ المهمة المؤجلة لا تفقد أثره. نجحت التصحيحات النهائية 49/49 في [السجل](<D:/qa/logs/trialgaps2_focused_complete.log#L3813>)، بما فيها صفر أثر جديد على 402/409 في التفعيل.
- **رفض الدفع:** [trial_journal_sync.dart](<lib/data/database/trial_journal_sync.dart>) يبلّغ خطاف واجهة التجربة ثم يعيد الرمي في الإنشاء/اعتماد المسودة؛ حتى المهمة المؤجلة تُبلغ الواجهة. **لا rollback موزّع:** القيد المحلي الملتزم يبقى ويحتاج تسوية عند الرفض؛ لم يُدّعَ إصلاح التطابق المحلي/الخادم آلياً.
- **تحقق التصحيح:** [سجل red](<D:/qa/logs/trialgaps2_red.log>) أعاد محو التصنيف والتكرار على نسخة مفعّلة؛ [red الرفض/الترقية](<D:/qa/logs/trialgaps2_red_upgrade_sync.log>) أثبت ابتلاع الرفض قبل تصحيحه. [الانحدار المصحح](<D:/qa/logs/trialgaps2_green2.log>) نجح 41/41. مجلد QA الكامل نجح 602 مع skip موروث واحد DEFECT-028 في [السجل](<D:/qa/logs/trialgaps2_qa_e2e_complete.log#L76539>). بانتظار مراجعة القائد.
- **المزامنة الواردة ليست ثغرة إنشاء:** أثبت الاختبار أن Delta pull يُدخل صفوفاً سبق قبولها حتى عند الامتلاء وتصبح الأعداد 51 صنفاً و51 قيداً و52 فاتورة بيع/شراء. لا حجب للسحب. على الدفع: العامل الحقيقي عبر HTTP أعاد 402 ونقل البيع والشراء والأصناف واسمَي طابور القيود إلى `dead_letter`، صفر `synced` وبقي الخادم 50/50/50.

### DEFECT-082 — رفض حصة التجربة يتحول إلى 500 في المستودع (S2 · TRIAL-WAREHOUSE-REJECTION · مُصلَح — بانتظار إعادة اختبار)
- **الاكتشاف أثناء فحص جميع مسارات إنشاء الخادم:** مسارا شراء هاتف المستودع والاستلام يستعملان `createPurchaseInvoice` المحروس؛ لكن [wh_error_classifier.dart](<lib/services/api/m1_wh/wh_error_classifier.dart>) حوّل `TrialLimitException` إلى `500 internal`، فيتعامل العميل معه كعطل عابر بدلاً من رفض نهائي.
- **الفشل قبل الإصلاح:** 500 بدلاً من 402 عند إنشاء الفاتورة 51 عبر غلافي `WhHttp.run` و`runDesk` مع DAO الحقيقي؛ عدد الفواتير لم يتغير. [السجل](<D:/qa/logs/trialgaps-red.utf8.log>).
- **مراجعة F5 وتصحيحها:** الإرجاع 402 كان صحيحاً، لكن `error` كان يُستبدل بالنص العربي عند دمج التفاصيل، فيقرأ الهاتف رسالةً كأنها رمز. [trial_limits.dart](<lib/core/trial/trial_limits.dart#L79-L95>) يعيد الآن `error: 'trial_limit_reached'` والنص العربي في `message`، فيبقى الدمج في غلاف المستودع آمناً. اختبارات DAO/API وغلافَي الهاتف/المكتب تفحص الحقلين وتستعمل محلّل [حزمة العميل](<packages/picpos_api_client/lib/src/api_error.dart>) الفعلي لتثبت `retryable=false`. فُحص [قرار صندوق المستودع](<mobile_warehouse/lib/sync/wh_outbox.dart#L170-L192>) قراءةً: الرفض غير القابل للإعادة نهائي؛ لم يُعدَّل كود الهاتف. أُصلحت تأكيدات العقد القديم في [trial_limits_test.dart](<test/unit/trial_limits_test.dart#L270-L278>) ثم [J14 HTTP:86–91](<test/http_e2e/j14_trial_limits_http_test.dart#L86-L91>) بدلاً من الإبقاء على نص الرسالة في حقل الرمز. أخفق HTTP الأول في تأكيد J14 القديم وحده؛ بعد تصحيحه نجح J14 والتفعيل، وبقي فشل J11.2 المتذبذب في الجولة الكاملة الثانية ثم نجح ملفه منفرداً 5/5 كما طُلب، دون تعديل الاختبار؛ كلا الخرجين محفوظان في [تقرير التصحيح](<.agents/qa/trial_gaps_correction_report.md>).
- **تحقق الجولة الأولى (قبل المراجعة؛ ليس قبولاً للتصحيح):** حالتا الهاتف والمكتب في [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) ضمن 19/19 ناجحة؛ انتهى التحقق السابق: 23/23 في ملف الانحدار؛ الملفات القديمة الـ34 أعطت 208 ناجحة / 34 متجاوزة سابقاً؛ اختبار هاتف PostgreSQL فُعّل صراحةً بـ`--run-skipped` ونجح ([السجل](<D:/qa/logs/trialgaps-j14-postgres-final.log#L1924>))؛ [ratchet ناجح](<D:/qa/logs/trialgaps-ratchet-final.log#L3>) دون رفع baseline. التحليل النهائي أظهر فقط معلومتي `use_build_context_synchronously` المعروفتين، exit 1 لا نجاحاً نظيفاً ([السجل](<D:/qa/logs/trialgaps-analyze-final.log#L3-L6>)).

- **تحقق التصحيح:** [red](<D:/qa/logs/trialgaps2_red.log>) كشف حقل `error` الخاطئ، ثم نجح ملفا التصحيح 41/41 في [green](<D:/qa/logs/trialgaps2_green2.log>)؛ نجح مجلد QA الكامل 602/skip واحد موروث. أول إعادة للملفات القديمة الـ34 أعطت 207 ناجحة/34 متجاوزة/فشل واحد لتأكيد عقد `error` القديم؛ صُحّح التأكيد إلى الرمز و`message`، ونجحت إعادة الملفات الـ34: 208 ناجحة/34 متجاوزة، exit 0، في [السجل](<D:/qa/logs/trialgaps2_existing34_complete.log#L24315>). نجح structural النهائي 924 واختبارات الأذونات النهائية 714/skip اثنتين، إضافة إلى 6 اختبارات PostgreSQL لتفعيل الملفين المتجاوزين و72 اختبار gate إضافياً؛ التحليل النهائي عاد exit 1 بالمعلومتين المعروفتين فقط. التفاصيل والأوامر ونتيجة HTTP في [تقرير التصحيح](<.agents/qa/trial_gaps_correction_report.md>). لا تُعدّ نتائج الجولة الأولى إعادة تحقق لهذه الجولة.

### DEFECT-083 — أنواع سندات المكتب اليدوية لا تُحتسب (S1 · TRIAL-DESKTOP-MANUAL-SOURCES · مُصلَح — بانتظار إعادة اختبار)
- **الجذر المؤكد أثناء مراجعة الإصلاح:** [شاشة سند القيد:103–107](<lib/presentation/accounting_picpos/journal_voucher_picpos_screen.dart#L103-L107>) تعرض `daily/adjustment/salary` وتكتبها في `referenceType` مع `isAutoPosted:false` عند [الحفظ:578–595](<lib/presentation/accounting_picpos/journal_voucher_picpos_screen.dart#L578-L595>). لكن شرط DAO والعدّاد كان يشترط NULL حصراً، فيرى القيد اليدوي كأنه نظامي.
- **الفشل قبل الإصلاح:** اختبارات مستقلة للأنواع الثلاثة حفظت قيداً فعلياً ثم توقعت العدد 1، فوجدته 0؛ 0 ناجح / 3 فاشلة في [السجل](<D:/qa/logs/trialgaps-desktop-red.log>). ليست فرضية من اسم النوع.
- **التصحيح بعد F4/F8:** مفردات [manual_journal_source.dart](<lib/core/trial/manual_journal_source.dart>) مشتركة بين حارس [accounting_dao_writes.dart](<lib/data/database/daos/accounting_dao_writes.dart>) و[العداد](<lib/data/database/daos/trial_usage_dao.dart>). يثبت [اختبار المفردات](<test/structural/manual_journal_sources_test.dart>) اتفاق قوائم الواجهات الثلاث دون إعادة بناء واجهات خارج النطاق. أُزيل ضجيج التنسيق دون رفع baseline.
- **قرار الترقية المنفّذ — أقرّه المالك 17/11/2026:** تُعفى تسميات المكتب التاريخية عند أول قراءة عدّ مفروضة بحد هوية ثابت محفوظ في `trial_manual_journal_grandfather_id`؛ تُعدّ التسميات الجديدة فقط بعده، ويبقى NULL القديم ووسم API محسوبين. [trial_journal_upgrade.dart](<lib/data/database/trial_journal_upgrade.dart>) يحفظ العلامة مرة واحدة، وتمنع [حماية إعدادات المضيف](<lib/services/sync/host_owned_setting_keys.dart>) كتابتها عبر API/المزامنة. لا إعادة تصنيف أو مسح للقيود.
- **نتيجة المراجعة وإعادة الاختبار:** كان عدّ أكثر من 50 صفاً تاريخياً مفاجئاً جزءاً مرفوضاً من الجولة الأولى. [red الترقية](<D:/qa/logs/trialgaps2_red_upgrade_sync.log>) أعطى 51 بدلاً من 0 للصفوف المعفاة. بعد التصحيح، اختبارات الأنواع وال51 والتثبيت المفعّل والهوية نجحت ضمن 49/49 النهائية، واختبار [البقاء بعد إعادة الفتح](<test/qa_e2e/trial_journal_counter_persistence_test.dart>) نجح ضمن QA الكامل 602/skip موروث واحد. يبقى F6 توثيقاً فقط؛ حُسم F7 لاحقاً بقرار المالك 17/11/2026، انظر DEFECT-084 و[trial_limits.md](<.agents/qa/trial_limits.md>).
- **اختبارات الجولة الأولى (قبل المراجعة):** [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) تحقق من العدّ، حفظ تسمية النوع، ورفض القيد اليدوي 51 لكل نوع. نجحت الحالات الثلاث وكل ملف الانحدار آنذاك: 23/23، exit 0، في [السجل النهائي](<D:/qa/logs/trialgaps-green-final.log#L2130>). ونجح التكرار النهائي للملفات القديمة الـ34: 208 ناجحة / 34 متجاوزة سابقاً، exit 0، في [السجل](<D:/qa/logs/trialgaps-existing-tests-final.log#L19432>).

### DEFECT-084 — سندات التحويل لا تستهلك حصة القيود اليدوية (S2 · TRIAL-TRANSFER-VOUCHERS · مُصلَح — بانتظار إعادة اختبار)
- **القرار:** المالك 17/11/2026 أقرّ F4 كما نُفّذ، وقرر في F7 احتساب سندات التحويل ضمن الخمسين؛ لم يعد استثناء التحويل سياسة مقصودة.
- **الجذر:** صف السند `transfer_receipt/transfer_payment`، لكن قيده يحمل `receipt_voucher/payment_voucher`؛ حارس اليدوي والعدّاد استبعداه مع السندات النقدية العادية.
- **red الحقيقي:** [trial_transfer_vouchers_test.dart](<test/qa_e2e/trial_transfer_vouchers_test.dart>) أعطى 12 فشلاً قبل الإصلاح: العدد 0 بدلاً من 1، API يعيد 200 بدلاً من 402، 25 يدوي +25 تحويل تُعدّ 25، والطابور ينتهي `synced` بدلاً من `dead_letter`. [السجل](<D:/qa/logs/trialF7_red2_readable.log>). الجولة السابقة أخفقت بترجمة الاختبار بسبب استيراد part؛ صُحح الاستيراد أولاً، وليست تلك الجولة دليلاً على العيب.
- **الإصلاح:** [trial_transfer_journal.dart](<lib/data/database/trial_transfer_journal.dart>) يثبت المصدر من صف السند المرتبط على المضيف دون تغيير حقول الأستاذ؛ يستعمله حارس [accounting_dao_writes.dart](<lib/data/database/daos/accounting_dao_writes.dart#L110-L113>) وعداد [trial_usage_dao.dart](<lib/data/database/daos/trial_usage_dao.dart#L10-L23>). العد اتحاد مرة واحدة، والسندات السابقة لنفس cutoff معفاة. لا استعلام تصنيف إضافي أو كتابة جديدة على التثبيت المفعّل؛ تبقى قواعد ثقة API وإعادة `globalId` كما هي.
- **green الأول:** الجديد + trial gaps + ratchet: 50 ناجحة، exit 0، [السجل](<D:/qa/logs/trialF7_green1_readable.log#L4524>). نتائج التحقق الأوسع موثقة في [تقرير F7](<.agents/qa/trialF7_report.md>)؛ هذه حالة انتظار مراجعة القائد، لا قبول مستقل. النسخ السابقة تحت `D:\qa\backup-trialF7\`، بلا رفع baselines أو commit.

### DEFECT-085 — حالة وردية البيع لا تتحدث عند العودة من التبويب (S3)
- **البيئة والخطوات:** HONOR DNP-NX9، HEAD `42ae3fd3`، QA `picpos_qa_phone10` على 55432. دخول cashier، إضافة صنف، فتح وردية بصفر من تبويب الوردية، العودة للبيع.
- **الفعلي:** الوردية تعرض #1 مفتوحة، والبيع يبقي «يجب تأكيد وردية مفتوحة قبل الدفع». [بعد فتح الوردية](<D:/qa/phone_round10/manual/001_shift_open_confirmed.png>) و[البيع المتقادم](<D:/qa/phone_round10/manual/001_sale_after_shift.png>). إعادة تشغيل التطبيق دون مسح بيانات تزيل التنبيه.
- **الجذر والإصلاح:** [sale_page.dart](<mobile_pos/lib/screens/sale_page.dart#L202-L219>) يفحص bootstrap فقط عند العودة إن كان الكتالوج محملاً؛ أُضيف استدعاء `_refreshShift(online: true)` قبل إعادة إرسال المبيعات، بنفس حارس ربط الجهاز الحالي.
- **الاختبار:** [sale_shift_visibility_test.dart](<mobile_pos/test/sale_shift_visibility_test.dart>) يغطي فتح/إغلاق الوردية خارج شاشة البيع والعودة إليها. [red](<D:/qa/logs/phone_round10_shift_red2.log>) فشل الحالتين بالتنبيه القديم؛ [green](<D:/qa/logs/phone_round10_shift_green.log>) نجح 48 اختباراً متأثراً. أول صياغة على تخطيط الهاتف لم تُظهر footer ففشلت في setup؛ صُحح الاختبار لا المنتج ثم ثبت red الصحيح على التخطيط العريض. بُني APK عادي مصحح وثُبت بـ`install -r` دون مسح البيانات؛ أعيد فتح وإغلاق ورديتي QA #4/#5 بصفر دون مبيعات. عند العودة للبيع اختفى التنبيه بعد الفتح وظهر بعد الإغلاق، مع تأكيد شجرة UI ومراجعة [صورة الفتح المستقرة](<D:/qa/phone_round10/manual/001_fixed_shift_open_settled.png>) و[صورة الإغلاق المستقرة](<D:/qa/phone_round10/manual/001_fixed_shift_closed_settled.png>). مجموعة حزمة الكاشير كاملة نجحت 348 مع 3 متخطاة؛ structural نجح 924. الصور المبكرة قبل اكتمال جلب الحالة قد تعرض الحالة القديمة لحظياً؛ الحكم على الحالة المستقرة.

### DEFECT-086 — إعادة الإقران تترك الوردية بلا مسار استعادة (S2 · مفتوح)
- **الخطوات:** افتح وردية cashier، أعد تثبيت/إقران التطبيق بهوية جهاز جديدة ثم ادخل المستخدم والفرع نفسيهما. حدث فعلياً بعد تنظيف integration runner لتثبيته؛ الوردية #2 ظلت مفتوحة في QA.
- **الفعلي:** واجهة الوردية تقول «لا توجد وردية مفتوحة. افتح وردية للبدء بالبيع.»؛ فتح أخرى يرفض: «توجد وردية مفتوحة لهذا المستخدم والفرع. حدّث الحالة بدلاً من فتح أخرى.» لا زر تحديث أو استعادة ظاهر. [الصورة والشجرة](<D:/qa/phone_round10/manual/002_re_pair_conflict.png>).
- **المتوقع:** إرشاد صريح ومسار استعادة/إغلاق مُخوّل للوردية المرتبطة بالجهاز السابق، دون اقتراح فتح وردية سيُرفض ودون إسقاط حارس ربط الجهاز.
- **السبب المرجح:** [pos_session.dart](<mobile_pos/lib/session/pos_session.dart>) ينشئ deviceId جديداً، و[api_data_m1_pos_shifts.dart](<lib/services/api/data/api_data_m1_pos_shifts.dart#L54-L77>) يخفي الوردية المرتبطة بجهاز آخر. يحتاج قرار تعافٍ آمن لا إصلاح UI بسيط؛ لم تُعدّل روابط الوردية في SQL ولم يُكتب اختبار آلي جديد.
- **فقد أول إدخال:** ملاحظة منفصلة من 9ب لم تتكرر في الإدخال اليدوي عبر SwiftKey في الجولة 10؛ بقي `ارز` كاملاً بعد بيع جديد. لا تُضم إلى هذا العيب ولا تُسجل كإعادة إنتاج مؤكدة.

### DEFECT-087 — نص زر معاينة البيع مقصوص عند خط 1.3 (S3 · مفتوح)
- **البيئة:** الجولة 11، HEAD `64bcdcf9`، APK عادي جديد `com.picpos.pos`، vivo V2202 / Android 15 / 1080×2404، لغة عربية، `font_scale=1.3`، Gboard الأصلية. لا تعميم على HONOR/SwiftKey.
- **الخطوات:** دخول cashier/manager/admin، فتح شاشة البيع، النظر إلى زر «معاينة السعر» اللاصق قبل المعاينة؛ افتح لوحة البحث وأبقها ظاهرة، ثم أخفها. تكرر في كل هذه الحالات، قبل البيع وبعد «بيع جديد».
- **الفعلي:** عنوان الزر يلتف إلى سطرين ويُقطع أسفل السطر الثاني، فيظهر «السعر» غير مكتمل. شريط الأزرار وشريط الإجمالي يظلان بكامل ارتفاعهما مع IME؛ عند أعلى تمرير مساحة بطاقات الأصناف الظاهرة نحو35px فقط. هذه الأخيرة ملاحظة تضييق للعرض وليست ادعاءً أن التمرير لا يعمل.
- **الأدلة:** [دون لوحة](<D:/qa/phone_round11/manual/001_pos_home_font130.png>)، [مع Gboard مستقرة](<D:/qa/phone_round11/manual/001_pos_gboard_settled.png>)، [بعد مبيعات متعددة](<D:/qa/phone_round11/manual/001_pos_quick_actions_scrolled.png>)؛ XML مرفق لكل صورة. البحث العربي أدخل النص الصحيح؛ لا overflow exception مثبت ولا فقد focus من هذه الملاحظة.
- **المتوقع:** عنوان كامل قابل للقراءة بخط1.3، مع شريط دفع مضغوط عند IME كما في التصميم. لم يُصلح المنتج ولم تُعدّل الاختبارات/الـgoldens؛ يحتاج اختبار تخطيط يفشل أولاً قبل أي إصلاح.
- **الحالة: مُصلَح آلياً —** في عرض ≤380dp ومقياس ≥1.2 يستخدم الزر التسمية المختصرة من `S.table`؛ اختبار الانحدار أثبت الحالة الحمراء السابقة (ارتفاع النص 62px مقابل 56px) ثم اجتاز المقاسين وإزاحات IME الست. `flutter analyze` بلا ملاحظات و`flutter test` كامل: 404 ناجح، 3 متخطاة. لا اختبار على هاتف حقيقي.

### DEFECT-088 — أمر البناء الحرفي `flutter build windows --release` ينتج exe لا يفتح قاعدته (S2 · مفتوح، مسار البناء)
- **البيئة:** HEAD `7d6f35fb`، بناء RC1 داخلي 18/11/2026، [التقرير](<.agents/qa/rc1_release_clean_arabic_report.md>).
- **الخطوات:** `flutter build windows --release` بلا `build_picpos.bat`، ثم تشغيل `PicPos.exe` على مجلد بيانات جديد (`PICPOS_DATA_DIR`).
- **الفعلي:** `sqlite3.dll` في مجلد الإصدار 1,665,536 بايت بلا علامة sqlcipher (التي يستبدلها `build_picpos.bat` الخطوة 5 بنسخة 5,427,200). التطبيق يرفض فتح القاعدة (fail-closed): `[RECONCILE-FAIL] DB_READ_ERROR` ... «المحرّك المحمَّل ليس SQLCipher»، ولا يقلع المعالج. كما أن الأمر بلا `--dart-define=APP_BRAND=picpos` يبني هوية UralCash (عنوان النافذة، `uralcash_unified.db`).
- **التقييم:** السلوك موثّق في [build_picpos.bat:107-146](<build_picpos.bat#L107-L146>) ولا يوجد حارس يمنع تسليم ناتج الأمر الخام. إجراء: لا يُسلَّم إلا ناتج `build_picpos.bat`؛ يُقترح حارس في CMake/نص ما بعد البناء. لم يُعدَّل شيء.

### DEFECT-089 — نافذة معالج الإعداد الأول لا تستجيب لطلب الإغلاق WM_CLOSE (S3 · مفتوح)
- **الخطوات:** شغّل exe Release على بيانات جديدة (تظهر «إعداد النسخة» 1 من 6)، أرسل `CloseMainWindow()` (= WM_CLOSE، مكافئ زر X) وانتظر 20 ثانية.
- **الفعلي:** العملية باقية والنافذة بلا تغيّر (لقطة بعد الإغلاق مطابقة بالهاش للأولى). السبب المرجّح: [main_desktop.dart:34](<lib/main_desktop.dart#L34>) `setPreventClose(true)` بينما `onWindowClose` في [app_main_screen.dart:230](<lib/app_main_screen.dart#L230>) لا يُركَّب قبل اكتمال الإعداد. لم يُختبر نقر X فيزيائياً؛ شاشة «يعمل بالفعل» (النسخة الثانية) لها زر «إغلاق» وقد أُغلقت به مرة، وفشل النقر الآلي مرة أخرى (غير حاسم).
- **الأثر:** لا إيقاف نظيف للتطبيق أثناء المعالج؛ في الاختبار أُنهيت العملية بـ`Stop-Process` فاختُبرت إعادة التشغيل بعد إنهاء قسري لا بعد إغلاق نظيف.
- **الحالة: مُصلَح — بانتظار إعادة اختبار على exe Release.** [first_run_window_close.dart](<lib/presentation/screens/first_run/first_run_window_close.dart>) يركّب مستمع الإغلاق داخل المعالج: حوار تأكيد، انتظار اكتمال الإعداد الجاري، حفظ المسودة (`flushForExit`) قبل إغلاق القاعدة، وتبقى النافذة مفتوحة عند فشل الحفظ. اختبارات: [window_close](<test/widget/first_run/first_run_window_close_test.dart>) و[exit_flush](<test/unit/first_run/first_run_exit_flush_test.dart>). لم يُجرَّب WM_CLOSE فعلياً على exe بعد.

### DEFECT-090 — اسم صنف أطول من 200 حرف يعيد 500 بجسم يسرّب بنية داخلية (S3 · مفتوح)
- **الخطوات:** `POST /api/products` باسم عربي من 367 حرفاً (جهاز مقترن، جلسة admin).
- **الفعلي:** HTTP 500، جسم 2211 بايت: `Failed to create product: InvalidDataException: Sorry, ProductsCompanion(...)` يتضمن كل حقول الصف وسبب `name: Must at most be 200 characters long`. المتوقع 400/422 برسالة تحقق قصيرة. الاسم ≤200 (183 حرفاً عربياً) يمر سليماً. الدليل: `overLongNameStatus` في `D:\qa\rc1_arabic_out\rc1_arabic_results.json`، والاختبار [rc1_arabic_path_test.dart](<test/rc1_arabic/rc1_arabic_path_test.dart>).
- **الحالة: مُصلَح — بانتظار إعادة اختبار على exe.** [api_text_validation.dart](<lib/services/api/api_text_validation.dart>) يعيد 422 برمز `text_too_long` وحقل ورسالة بشرية بلا كتابة؛ و`ApiErrors.middleware` صار الطبقة الخارجية ويحجب أجسام الأخطاء المسرِّبة (`*Companion(` وأنواع الاستثناءات). اختبار: [api_text_validation_regression_test.dart](<test/integration/api_text_validation_regression_test.dart>).

### DEFECT-091 — قيد مسودة معتمد من الهاتف يبقى `status='draft'` رغم `is_posted=true` (S3 · مفتوح، يحتاج فرزاً)
- **الخطوات:** جولة الهاتف 12 (HONOR): اعتماد قيد مسودة JE-2026-00010 من تطبيق الإدارة عبر `journal.approve` موقَّع؛ نفّذه `AdminCommandExecutor` على قاعدة PG (`picpos_qa_phone12_admin`).
- **الفعلي:** `journal_entries#10`: `is_posted=t, approved_by=1, approved_at` مضبوطة، لكن `status='draft'` (بينما القيود المرحَّلة الأخرى `status='posted'`، والمرفوض `status='rejected'`). `approveJournalEntry` ([accounting_dao_writes.dart](<lib/data/database/daos/accounting_dao_writes.dart>) سطر 1771) يحدّث `is_posted/needs_approval/approved_by/approved_at` ولا يمسّ `status`. [الدليل](<D:/qa/phone_round12/admin-sql.txt>).
- **الأثر المحتمل:** أي تقرير/مزامنة/استعلام يعتمد عمود `status` يرى قيداً معتمداً كمسودة. **لم أتحقق** هل المسار المكتبي اليدوي له السلوك نفسه، ولا من أن أي تقرير يعتمد `status` فعلاً. لم يُصلَح.
- **الحالة: مُصلَح — بانتظار إعادة اختبار على exe/هاتف.** الفرز: لا يوجد في `lib` أي قارئ لـ`journal_entries.status` (الأستاذ وميزان المراجعة وكل `accounting_*` والمزامنة تعتمد `is_posted`؛ والعمود خارج Drift فلا يُسلسَل بالمزامنة)، والترحيل اليدوي المباشر يأخذ الافتراضي `'posted'`؛ فالعيب في اتساق البيانات/التدقيق/الأدوات الخارجية. الإصلاح: `approveJournalEntry` يضبط `status='posted'` في الـUPDATE نفسه داخل المعاملة، و`repairApprovedDraftJournalStatus` (متعادل) يصحّح بالإقلاع القيود القديمة `draft`+`is_posted`. اختبار: [journal_approval_sets_posted_status_test.dart](<test/unit/journal_approval_sets_posted_status_test.dart>). ملاحظة غير مُصلَحة: مسودة الواجهة المكتبية (`createJournalEntry(asDraft:true)`) تبقى `status='posted'` مع `is_posted=false` (عكس العيب).

### DEFECT-092 — لا تظهر نتائج بحث الأصناف فوق SwiftKey في شاشة البيع عند خط 1.3 (S3 · مُصلَح آلياً — بانتظار إعادة اختبار الهاتف)
- **السبب الجذري (الجولة 14):** `Scaffold` يستهلك `MediaQuery.viewInsets` ويصغّر الجسم، فكان `viewInsets.bottom` داخل `SaleQuickLayout` صفراً دائماً: لم يُخفَ العنوان ولا شريط الأزرار السريعة فعلياً (الاختبار القديم لم يقس الجزء المرئي). الإصلاح: [sale_quick_layout.dart](<mobile_pos/lib/screens/quick_sale/sale_quick_layout.dart>) يقرأ الارتفاع من `View.of(context).viewInsets` داخل `LayoutBuilder`، ويخفي العنوان والرسائل والأزرار بـ`Offstage` (الشجرة ثابتة فلا يُعاد بناء حقل البحث)، ويضغط حشو البحث والتبويبات أثناء IME؛ ونقل حشو حقل البحث من [sale_page.dart](<mobile_pos/lib/screens/sale_page.dart>) إلى التخطيط. الاختبار [defect_092_keyboard_results_test.dart](<mobile_pos/test/defect_092_keyboard_results_test.dart>) صار يقيس انقصاص الصف بمنطقة الـStack المرئية، بخط 1.3: 360×640 (260/330) و411×891 و393×852 (260/330/420/500)؛ أحمر أولاً (7 فاشلة من 12 حالة في المصفوفة الكاملة قبل الاستثناء) ثم 10/10. **استُثني 360×640 مع 420/500** (لوحة تبقي 140–220px فقط، أقل من شريط الدفع وحقل البحث معاً) ولم يُعالَج. DEFECT-078 (`phone_search_focus_survival_test` و`quick_sale_focus_test` و`phone_scanner_manual_focus_test`) و087 (`quick_sale_font_scale_regression_test`) خضراء بلا تعديل؛ `flutter analyze` في mobile_pos نظيف، و`flutter test` كاملاً 416 ناجحاً/3 متخطاة؛ لم تتغير أي golden. لم يُجرَّ اختبار هاتف.
- **الخطوات:** HONOR، `font_scale=1.3`، SwiftKey (العربية مصري)، كاشير مقترن بوردية؛ نقر خانة البحث وكتابة `ارز`.
- **الفعلي:** الاستعلام يُدخل ويُطابق (النتائج صحيحة بـXML بعد إخفاء اللوحة) لكن أثناء الكتابة لا يظهر أي بطاقة نتيجة؛ يبقى شريط رفيع فقط بين تبويبي «الأصناف/الفاتورة» وصف الأزرار السريعة وشريط الدفع. [لقطة مع اللوحة](<D:/qa/phone_round12/manual/112_arz_items.png>) و[بعد الإخفاء](<D:/qa/phone_round12/manual/113_arz_after_back.png>). يوافق ملاحظة الجولة 11 على Gboard/vivo («شريط صغير من بطاقات النتائج»).
- لم يُصلَح.
- الحالة: أُصلح التخطيط؛ `flutter analyze` بلا مشكلات، واختبار DEFECT-092 نجح للحالات 360×640/260 و411×891/330 و393×852/420، ومجموعة `flutter test` نجحت (409 ناجح، 3 متخطاة). لم تتغير goldens؛ لم يُجرَ اختبار هاتف حقيقي.
- تحقق (متابعة بعد Avalon): في `mobile_pos` نجح `flutter analyze` (بلا مشكلات) وأمر `flutter test test/quick_sale_font_scale_regression_test.dart test/defect_092_keyboard_results_test.dart` (087 عند 360×640 وkPhone بإزاحات 0/260/330 + 092 بالأحجام الثلاثة) ثم `flutter test` كاملاً: 409 ناجح، 3 متخطاة، دون تعديل أي اختبار؛ السجلات في `D:\qa\logs\d092_*.log`. لم تتغير goldens. لم يُجرَ اختبار هاتف حقيقي (يبقى: مُصلَح آلياً — بانتظار إعادة اختبار الهاتف). ملاحظة: شبكة الكتالوج تُركَن أثناء IME دائماً (حتى مع نتائج فارغة).

### DEFECT-093 — خصم السطر يُحتسب مرتين في _m1PosSale ← 422 totals_mismatch (S3 · إصلاح الخادم)
- **قبل:** معاينة `POST /api/m1/pos/sales` تقرأ `discount` كخصم فاتورة إضافي وتعيد فيه مجموع خصم السطر والفاتورة؛ إعادة الرد للإنشاء تضيف خصم السطر مرة ثانية. سطر 100 بنسبة 5% يعطي 95 في المعاينة ثم يحاول الإنشاء حساب 90. ثبت الاختبار الأحمر بعد إعداد إقران صالح: 422 `totals_mismatch` مع اختلاف الخصم والضريبة والإجمالي، لا فشل إعداد؛ [السجل](<D:/qa/logs/m1_line_discount_red.log>).
- **الإصلاح:** [api_routes_m1_pos.dart](<lib/services/api/routes/api_routes_m1_pos.dart>) يمرّر `discountIncludesLines: true` من الإنشاء فقط، فيطرح مجموع خصوم السطور من خصم الرأس بحد أدنى صفر كما يفعل المسار العام. المعاينة الأولية تحتفظ بمعنى خصم الفاتورة الإضافي؛ حقول الرد لم تتغير. الحارس يستقبل الخصم الكلي في الحالتين، فلا يُطرح خصم السطر من خصم الفاتورة عند فحص السقف في المعاينة. لم يتغير حارس `totals_mismatch` أو صلاحيات/سقوف الحارس العام.
- **بعد (متحقق آلياً):** رد المعاينة ينشئ فاتورة بالخصم والضريبة والإجمالي نفسيهما، سواء أُرسلت أرقام السطر المحسوبة أم حُذفت. رأس أقل من خصوم السطور أو إجمالي متلاعب به يبقى 422؛ خصم بلا صلاحية أو فوق السقف يبقى 403.
- **التغطية:** [m1_pos_line_discount_contract_test.dart](<test/integration_devices/m1_pos_line_discount_contract_test.dart>) يغطي غياب الخصم، السطر فقط، الرأس فقط، اجتماعهما، ضريبة 16% شاملة وغير شاملة، وJOD بثلاث خانات والخصم قبل الضريبة. مبلغ السطر الثابت 1.235 يمثَّل بالنسبة المكافئة على السطر 100 وفق عقد `items[].discount` الحالي (نسبة، لا حقل مبلغ جديد). [j16_phone_line_price_discount_http_test.dart](<test/http_e2e/j16_phone_line_price_discount_http_test.dart>) تحوّل من توقع الخلل إلى نجاح 200 مع فحص الصفوف المحفوظة، وفحص تجاوز سقف السطر والرأس.
- **التحقق النهائي:** [اختبار العقد](<D:/qa/logs/m1_line_discount_final.log>) 10/10، بما فيه حمولة الحاسبة المحلية الفعلية `PosInvoiceCalculator` (قراءة/استيراد فقط، بلا تعديل للهاتف). [عقد البيع القائم](<D:/qa/logs/m1_discount_test_integration_devices_m1_pos_sale_contract_test.log>) 7/7، [حارس API](<D:/qa/logs/m1_discount_test_integration_api_sale_price_discount_guard_test.log>) 7/7، [حارس الخصم الخالص](<D:/qa/logs/m1_discount_test_unit_server_price_discount_guard_test.log>) 15/15. شُغّلت الملفات منفردة بالأمر `& D:\qa\tools\flutter_serial.ps1 flutter test <file> --timeout=3m`.
- **حراس إضافيون:** `permission_enforcement_coverage_test` 5/5، `api_handler_perm_gate_grep_test` 12/12، `printing_characterization_test` 6/6 (كلها تحت `test/unit/`، بالأمر السابق ملفاً ملفاً).
- **HTTP/PG:** الأمر `powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\pg\run_http_e2e.ps1` بلا `-ProjectRoot` شغّل المجموعة: [60 ناجحاً وفشلان](<D:/qa/logs/http_e2e_20261119_042854.log>)، خروج 1. `j16` ناجح داخلها و[منفرداً 2/2](<D:/qa/logs/m1_discount_j16_single.log>) مع `--timeout=3m --no-pub --tags needs_postgres --run-skipped --concurrency=1 -r expanded`. الفشلان خارج M1 المعدّل: `J5.1` التقط صف `shifts/open` من الصندوق ثم توقع فاتورة فوجد صفراً؛ `J11.2` فشل محلياً لأن «صنف أ» غير متوفر في أي مستودع. أعيد الملفان منفردين بنفس أعلام PG: [j05: 2/2](<D:/qa/logs/m1_discount_j05_isolated.log>) و[j11: 5/5](<D:/qa/logs/m1_discount_j11_isolated.log>)؛ لم يُصلَحا أو يُضعَّفا. المجموعة الكاملة ليست خضراء رغم نجاح الإعادتين.
- **حدود البوابة:** `& D:\qa\tools\flutter_serial.ps1 flutter test test/structural --timeout=3m` أعاد [926 ناجحاً وفشلاً واحداً](<D:/qa/logs/m1_discount_test_structural.log>) (خروج 1): `file_size_ratchet` كشف نمو ملفَي العمل الموازي [sales_report_screen.dart](<lib/presentation/screens/reports/sales_report_screen.dart>) إلى 64011 مقابل 63273، و[sales_invoice_save_edit.dart](<lib/presentation/screens/widgets/sales_invoices/sales_invoice_save_edit.dart>) إلى 57140 مقابل 47639 بايت. لم يُلمسا في هذه المهمة ولم يُرفع السقف. `& D:\qa\tools\flutter_serial.ps1 flutter analyze lib` أعاد [الملاحظتين المعروفتين فقط](<D:/qa/logs/m1_discount_analyze_lib.log>) (`use_build_context_synchronously` في purchase/sales returns، خروج 1)، بلا أخطاء أو تحذيرات إضافية.
- **الحالة:** إصلاح الخادم متحقق آلياً، مع قيود البوابة المذكورة. استُخدم PG القائم `127.0.0.1:55432` و`fsync=off` دون إيقاف/إعادة تشغيل؛ حُذفت قواعد الاختبارات الثلاث الخاصة بهذه الجلسة فقط بعد انتهائها. لا تجربة هاتف حقيقي، ولا تعديل للزر (بعد RC1)، ولا Drift/build_runner/pubspec أو commit/push، وكل تغييرات العاملين والمالك تُركت كما هي.
- **إعادة اختبار الجولة13 — HONOR/Android17 (Sol):** غياب إجراء خصم السطر في واجهة `advanced` منع تنفيذه عبر واجهة الكاشير. لكن `curl` الأصلي على الهاتف نفّذ اقتران TLS ببصمة متحققة ودخول `advanced` وفتح وردية، ثم معاينة سطر5×10 بخصم5%، وأعاد حقول رد المعاينة نفسها إلى الإنشاء مع بيانات الدفع/الوردية: HTTP200، إجمالي47.5 وخصم إجمالي2.5، وحفظ بند بخصم5 وإجمالي47.5. [المعاينة](<D:/qa/phone_round13/direct-discount-preview-response.json>)، [جسم الإنشاء](<D:/qa/phone_round13/direct-discount-create-request.json>)، [نتيجة الإنشاء](<D:/qa/phone_round13/direct-discount-create-response.json>)، [SQL النهائي](<D:/qa/phone_round13/round13-assert-final.txt>). هذا اختبار API من الهاتف، لا إجراء خصم من واجهة التطبيق. سبقه عائق094 أدناه؛ نُطاق مستخدم QA إلى المستودع1 عبر DAO في قاعدة الجولة فقط، دون تغيير الدور/صلاحيات الخصم أو إصلاح المنتج.

### DEFECT-094 — اختيار مستودع M1 غير مرتب: معاينة ناجحة ثم إنشاء 500 (S3 · مُصلَح آلياً)
- **البيئة:** الجولة13، HONOR `A3SQUT5530001476`، Android17، HEAD `2c7ca77b`، طلبات `curl` أصلية من الهاتف عبر USB reverse وTLS بشهادة طابقت البصمة المعطاة. جهاز QA جديد، المستخدم `advanced`، الفرع1 وثلاثة مستودعات مسموحة؛ الصنف1 مزروع في المستودع1 فقط. لم يُثبت عبر نقرات واجهة الكاشير.
- **الخطوات/الفعلي:** bootstrap اختار `warehouse.id=2`؛ معاينة `POST /api/m1/pos/sales` لسطر5×10 بخصم5% نجحت200/47.5، ثم إعادة حقولها للإنشاء أعادت500 `internal_error`/request_id=`67344876ff1b`. أُغلقت الوردية بصفر وأثبت PG عدم إنشاء فاتورة. محاولة جديدة بهوية بيع/وردية جديدتين وإرسال `warehouseId=1` وبيانات الفرع/الطرفية صراحة أعادت500 أيضاً، request_id=`43ae9ca914d4`، ثم أُغلقت ورديتها بصفر. لا تكرار إرسال ناجح أو إسقاط سجل.
- **الدليل:** [المعاينة الأولى](<D:/qa/phone_round13/attempt1-discount-preview-response.json>)، [الطلب الثاني الصريح](<D:/qa/phone_round13/attempt2-discount-create-request.json>)، [الرفض الثاني](<D:/qa/phone_round13/attempt2-discount-create-response.json>)، [نطاق المستخدم قبل التغيير](<D:/qa/phone_round13/093-warehouse-scope.txt>)، [سجل المضيف:2532](<D:/qa/logs/phone_round13_lan.log#L2532>) و[2678](<D:/qa/logs/phone_round13_lan.log#L2678>): «الصنف Phone QA Milk خاص بمستودع آخر… المستودع الحالي(2)… متوفر في Phone QA Warehouse».
- **المصدر/الأثر:** [_m1PosScope](<lib/services/api/routes/api_routes_m1_pos.dart#L51-L69>) يختار أول مستودع مسموح من استعلام بلا `orderBy`، و[الإنشاء](<lib/services/api/routes/api_routes_m1_pos.dart#L390-L399>) يستبدل `warehouseId` المرسل بالنطاق المحسوب. تعيين العميل لا يغيّره، والمعاينة لا تمنع محاولة الإنشاء التي تفشل بمخزون المستودع المختار. ينبغي أن يكون اختيار مستودع البيع محدداً، وأن يُعرض رفض المخزون/النطاق بصورة تحقق بشرية لا500. لم أثبت تبدّل الاختيار عشوائياً عبر إعادة تشغيل أو ضرراً ببيانات بيع محفوظة.
- **الإصلاح (الجولة 14):** [api_routes_m1_pos.dart](<lib/services/api/routes/api_routes_m1_pos.dart>): `_m1PosPermittedWarehouseIds` يرتّب مستودعات الفرع المسموحة بـ`id` تصاعدياً (الافتراضي = الأول)، و`_m1PosSale` يستعمل `warehouseId` المرسل إن كان ضمن المسموحة وإلا الافتراضي؛ المعاينة والإنشاء يمرّان بالمنطق نفسه ولا يُقبل مستودع خارج نطاق المستخدم. اختبار [m1_pos_warehouse_scope_test.dart](<test/integration_devices/m1_pos_warehouse_scope_test.dart>) (فرع بمستودعين + ثالث خارج النطاق، الصنف في الثاني): أحمر أولاً (500 «المستودع الحالي (1)») ثم أخضر: معاينة وإنشاء 200 والخصم من المستودع الثاني، والمستودع الخارجي لا يُستعمل. عقود M1 الأربعة الأخرى خضراء؛ `test/structural` 927، الحراس الثلاثة، `run_http_e2e.ps1` 62/62 (خروج 0)، `flutter analyze lib` الملاحظتان المعروفتان فقط. لا هاتف. ملاحظة: طلب بلا `warehouseId` لصنف مقيَّد بمستودع غير الافتراضي ما زال يفشل (500 برسالة المستودع)، ولم يُغيَّر.
- **سابقاً — لا إصلاح:** لإكمال093 فقط، حاضنة QA opt-in [round13_sol_advanced_scope_test.dart](<tool/phone_e2e/round13_sol_advanced_scope_test.dart>) ضيّقت مستودعات `advanced` إلى1 في `picpos_qa_phone13`، دون إضافة صلاحية أو مخزون. بعدها bootstrap1 والإنشاء200 وحُفظت فاتورة واحدة47.5 ووردية مغلقة بفرق0. لا يُعد تضييق بيانات QA إصلاحاً للمنتج.

### DEFECT-096 — تكلفة المبيعات تدائن 1136 لكل أنواع الأصناف بدل حساب النوع (S3 · مُصلَح آلياً — المرحلة B بانتظار مراجعة القائد)
- **الواقع:** قيد COGS في البيع والمرتجع يستعمل حساب المخزون العام `inventory` (1136): العميل [journal_entry_factory.dart](<lib/services/journal_entry_factory.dart>) (`_requireAccount('inventory')`)، والخادم [accounting_autopost_cash_sale_dao.dart](<lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>) و[accounting_autopost_documents_dao.dart](<lib/data/database/daos/accounting_autopost_documents_dao.dart>) ومرتجع المبيعات؛ وكذلك مرتجع الشراء والتكلفة المحمّلة والتشفية ومكوّنات الوصفة. أما الشراء فيقيّد الخام على 1131 والتام على 1134 (`inventoryPurposeForPosting`). المجموع صحيح لكن التوزيع منحرف: صنف تام يُشترى 10@5.000 (1134 مدين 50.000) ثم يُباع منه 4 يدائن 1136 بـ20.000 ⇒ 1134 يبقى 50.000 و1136 سالب 20.000.
- **الإصلاح المقرَّر (مرحلة B/D، لم يُنفَّذ الآن):** الدائن/المدين بحساب نوع الصنف عبر `inventoryPurposeForPosting(productType)` و`inventoryLegsFor` كما في سند الإخراج؛ الطرف المقابل يبقى `cogs` (5211). اختبار يفشل أولاً: بيع 4 من تام 10@5.000 ⇒ المتوقع 1134 دائن 20.000 ورصيده 30.000 و1136 بلا حركة.
- **المراحل اللاحقة المسجَّلة هنا:** B قيد تكلفة المبيعات يدائن حساب نوع الصنف (لكل الأنواع، عميل وخادم)؛ C التشفية (الذبيحة تخرج بتكلفة يدوية افتراضها 0، والنواتج لا تحدّث `cost_price`؛ تخرج بالمُحلِّل `CostBasisResolver` وتستدعي `updateProductWAC` للنواتج)؛ D التحويلات وبطاقة ملخص المستودع وتوحيد تقريب سند الإدخال. المرحلة A (المُحلِّل) أُنجزت تحت DEFECT-028.
- **قرار المحاسب للتاريخ:** قيد نقل رصيد (إعادة تصنيف) بين 1136 و1131/1134 **بالتكلفة المتوسطة الحالية بتاريخ اليوم** استناداً إلى تقرير «رصيد كل حساب مخزون مقابل Σ(الكمية × التكلفة) لأصناف نوعه»، **دون المساس بالفترات المغلقة** ودون إعادة ترحيل القيود التاريخية. مرحلة لاحقة بعد RC1.
- **المرحلة B — منفَّذة (2026-11-21):** كل صنف يُقيَّد على حساب مخزون نوعه (`inventoryPurposeForPosting`) في: بيع نقدي وآجل (إنشاء/تعديل/إلغاء/إعادة ترحيل)، مرتجع البيع (سريع ومرتبط بفاتورة وساق الخادم والاستبدال)، تلف المرتجع، استهلاك مكوّنات الوصفة وعكسه، مرتجع الشراء (خادم وعميل)، و`JournalEntryFactory`. الثابت R11: رصيد كل حساب مخزون = Σ(الكمية × التكلفة) لأصناف نوعه. الدليل: `test/integration/cogs_by_inventory_type_test.dart` (9 اختبارات بأرقام ثلاث خانات؛ 7 منها فشلت على HEAD قبل الإصلاح)، وثابت INV-11 في `tool/synthetic_db/sd_invariants.dart`. لا مساس بالقيود المرحَّلة ولا بالفترات المغلقة.
- **أداة النقل (قرار المحاسب) — منفَّذة اختيارية:** `previewInventoryReclassification` ثم `postInventoryReclassification` (قيد واحد متزن بتاريخ اليوم، يُرفض في فترة مقفلة، صلاحية `inventory_reclassify` لمدير النظام والمدير المالي، سجل نشاط، تأكيد صريح + رمز معاينة) ومساران محميان `POST /api/accounting/inventory-reclassification/{preview,confirm}`؛ بلا شاشة. **لا تعمل تلقائياً**: ينفّذها المحاسب عند اختياره.
- **متبقٍّ:** C التشفية؛ D التحويلات وبطاقة ملخص المستودع وتقريب سند الإدخال؛ التكلفة المحمّلة (`landed_cost_dao`) ما زالت على `inventory`؛ DEFECT-101.

### متابعة إعادة الاختبار — الجولة13
- **086:** نجح على HONOR: إرشاد الجهاز السابق، إغلاق قسري من حاضنة DAO المكتبية، إلغاء الجهاز القديم، وفتح وردية جديدة ثم إغلاقها بصفر؛ [الدليل](<D:/qa/phone_round13/086-after-forceclose.txt>) و[الإرشاد](<D:/qa/phone_round13/manual-sol/050_086_after_repair.png>). لا اختبار نقر واجهة سطح المكتب.
- **087:** التسمية المختصرة«معاينة» كاملة عند1.3 مع SwiftKey وبدونها؛ [الدليل](<D:/qa/phone_round13/manual-sol/038_f130_preview_no_keyboard.png>). لا إعادة اختبار vivo.
- **091:** #2 صار`posted/is_posted=true` و#3`rejected`، والأمران الموقّعان`done`؛ [PG](<D:/qa/phone_round13/admin-signed-audit.txt>). السبب المحفوظ`PHONE12 rejected` لا النص المطلوب13؛ لا جزم بسبب الاختلاف.
- **092:** تحسّن جزئي لا إغلاق: يظهر اسم أول اقتراح لكن مساحة135px تقص الباركود/السعر والاقتراح الثاني؛ [الصورة](<D:/qa/phone_round13/manual-sol/039_f130_arz_ime.png>) و[XML](<D:/qa/phone_round13/manual-sol/039_f130_arz_ime.xml>).

### DEFECT-095 — حساب «بضاعة بالطريق» المُنشأ عند الإقلاع بلا `global_id` (S4 · UPGRADE-GID-ACCOUNT · مفتوح — للقائد، لم يُصلَح)
- **البيئة:** ترقية headless 196→200 لنسخة معزولة من قاعدة المالك عبر مسار التطبيق الحقيقي ([run_upgrade_headless.ps1](<../../tool/owner_db/run_upgrade_headless.ps1>)). الترقية **نجحت** (user_version=200، `integrity_check=ok`، `foreign_key_check`=0، لا استثناء هجرة). عيب هذا السجل ملاحظة ثابت لا فشل ترقية. لا بيانات شخصية هنا.
- **الفعلي:** `compare_baselines` يصنّف VIOLATION واحداً: `globalIds/accounts/nullCount 180 → 181` («more rows without global_id»). الحسابات الجديدة بعد الإقلاع 6 (id 187–192: 1138 وَ1139 وَ318 وَ2136 وَ4213 وَ415)؛ خمسة منها بـ`global_id` والسادس (1138، «بضاعة بالطريق») بلا `global_id`. لا أسطر قيد على أي منها (0)، أرصدتها 0، ولا أثر على ثوابت القيود/الخزن/الأطراف/المخزون. يتكرر بالنتيجة نفسها في كل نسخة جديدة (work2/work3/work3b/work4) ولا يتغير في التشغيل الثاني (لا يُملأ لاحقاً).
- **السبب المرجّح (من الكود):** `ensureStagedTransferAccounts` ([database_startup_data_repairs.dart:218](<../../lib/data/database/database_startup_data_repairs.dart#L218>)) ينشئ الحساب عبر `_acct` ([database_seeder_accounts.dart:27-34](<../../lib/data/database/database_seeder_accounts.dart#L27-L34>)) وهو `INSERT … SELECT` لا يملأ `global_id`، بينما إصلاح أغراض الحسابات يملؤه. ولا يتدارك `_backfillDeterministicMasterGids` ([database_startup.dart:1192](<../../lib/data/database/database_startup.dart#L1192>)) هذا الصف لأنه يقتصر على الصفوف `is_system_default` (والحسابات خارجه). مع ذلك 180 من 186 حساباً قائماً بلا `global_id` أصلاً، فالسلوك قديم النمط في المخطط المحلي لا انحدار ترقية.
- **الحالة التي تثيره:** نسخة قاعدة (v196) بلا الغرض `goods_in_transit` المربوط بحساب «بضاعة بالطريق»؛ يُنشأ الحساب ويُعاد ربط `goods_in_transit` من 1134 إلى 1138 (سجل `[Startup] staged-transfer accounts`).
- **الأثر المتوقع:** منخفض: في وضع مزامنة/PG قد يعتمد التطابق على الاسم بدل `global_id` (انظر تعليق Spec 136). يلزم قرار: إما ملء `global_id` في `_acct` للحسابات الجديدة، أو إسقاط شرط I9 للحسابات في `compare_baselines`. **لم يُعدَّل `lib/`.**

### DEFECT-097 — إجمالي شاشة فاتورة مبيعات A4 ومعاينتها ≠ الإجمالي المحفوظ حين يجتمع خصم فاتورة وضريبة (S2 · مالي · مُصلَح آلياً للمبيعات)
- **قبل:** `PicPosInvoiceTotals` ([picpos_invoice_draft.dart](<../../lib/domain/models/picpos_invoice_draft.dart>)) كانت تحسب `net = subtotal + tax − discount` (الخصم بعد الضريبة)، بينما حفظ المبيعات يمرّ بـ`FinancialUtils.calculateInvoiceTotals` (الخصم قبل الضريبة وتنقص الضريبة معه). سطر 2×50 بضريبة 14% وخصم 10: المعروض 104.000 والمحفوظ 102.600. الاختبار الأحمر ([picpos_invoice_displayed_total_matches_saved_test.dart](<../../test/integration/picpos_invoice_displayed_total_matches_saved_test.dart>)، يحفظ فعلاً عبر `completeSalesTransaction` ثم يقارن): 7 حالات مبيعات فشلت (مثلاً 106.0 ≠ 104.4؛ 21.731 ≠ 21.573؛ وخصم يفوق المجموع −88.4 ≠ 0). حالات المشتريات (7) كانت خضراء.
- **الإصلاح:** `PicPosInvoiceTotals.from` صار يأخذ `kind` إلزامياً؛ للمبيعات يستدعي `FinancialUtils.calculateInvoiceTotals` مباشرةً بوسائط المنسّق نفسها (خصم الرأس يُقصّ عند الفرعي، الضريبة للسطر المفعَّل بعد الخصم). النموذج ([picpos_invoice_form.dart](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart>)) يمرّر `widget.kind`، والمعاينة تقرأ الأرقام نفسها. لم يتغير المحرك ولا الخادم ولا نتيجة الحفظ؛ تحديث [picpos_invoice_draft_test.dart](<../../test/unit/picpos_invoice_draft_test.dart>) (المبيعات 102.6، المشتريات 104 كما يحفظها المحرك).
- **بعد (متحقق آلياً):** 12 حالة مبيعات + 7 مشتريات تطابق المعروض المحفوظ (الإجمالي والضريبة والخصم والفرعي)، تحت العلامتين.
- **قرارات المالك 2026-11-20 — طُبِّقت (مرحلة ثانية):**
  - **(أ) المشتريات: الخصم قبل الضريبة.** 100 بخصم مستند 10 وضريبة 16%: كان المحفوظ **106.000** (ضريبة 16 على الإجمالي) وصار **104.400** (ضريبة 14.400 على الباقي 90؛ الفرعي 90). الضريبة تُحسب على صافي السطر بعد خصمه وحصته من خصم المستند عبر `resolvePurchaseLineNets` ثم `resolvePurchaseLineTaxes` ([purchase_line_discount.dart](<../../lib/domain/models/purchase_line_discount.dart>))، في `createPurchaseInvoice` و`updatePurchaseInvoice` والشاشة (`PicPosInvoiceTotals`) والخادم ([server_purchase_totals.dart](<../../lib/services/api/server_purchase_totals.dart>): أي `taxAmount`/`total` مُرسَل يخالفها ⇒ 422 `totals_mismatch`). السطر المعفى/المُطفأ (`taxAmount=0`) يبقى صفراً؛ ومبلغ ضريبة مُرسَل على الإجمالي مع نسبة معروفة يُعاد حسابه من النسبة، فلا يتجاوز منادٍ القاعدة. العميل (`purchases_repository_impl`) يحسب الأرقام نفسها قبل الإرسال ([purchase_canonical_figures.dart](<../../lib/data/repositories/purchase_canonical_figures.dart>)) كي لا يُرفض.
  - **أثر القيد:** قيد الشراء متّزن (مدين = دائن = 104.4: مخزون 90 + ضريبة مدخلات 14.4 / ذمة المورد 104.4)، ورصيد المورد = المجموع، ومرتجع الشراء يعكس الضريبة المحفوظة نفسها (كاملاً 90 + 14.4؛ جزئياً بنسبة الكمية) — [purchase_discount_before_tax_test.dart](<../../test/integration/purchase_discount_before_tax_test.dart>).
  - **(ب) A4 تتبع «الأسعار شاملة الضريبة»:** `_saveInvoice` يمرّر `SaleRequest.pricesIncludeTax` من مسار A4 الجديد، والنموذج (`PicPosInvoiceForm.pricesIncludeTax`) والمجاميع والمعاينة تقرأ الإعداد نفسه؛ ونسبة الخصم المُرسَلة تُبنى على الإجمالي الخام لا الفرعي المعروض.
  - **(ج) سطر خاضع أُطفئت حبّته بجوار سطر مفعَّل:** `toSaveMap` للمبيعات يكتب `taxEnabled` والحفظ يمرّره `taxExempt` ⇒ المحفوظ 166 (كان 174) يطابق الشاشة.
  - **عيب وحدة الشراء بمعامل < 1 (ثبت بمثال رقمي):** `quantityInBase > 1` لا يقسم تكلفة وحدة معاملها 0.5؛ 10 وحدات بـ20 تدخل المخزون 5 وحدات أساس بتكلفة 20 (قيمة 100 بدل 200). أُصلح بـ`PurchaseItemParams.stockUnitCost` (القسمة عند أي معامل ≠ 1) في 6 مواضع في `purchases_repository_impl`.
  - **⚠️ ما لم يُصلَح/يُتحقق:** شاشات المشتريات القديمة (`presentation/screens/purchase_invoices`) والبيع القديم `SalesInvoiceForm` (تحويل عروض الأسعار/المرتجع) لا تزال تعرض بقاعدتها القديمة؛ التطبيق الهاتفي (خارج النطاق) يُرفض خادمياً إن أرسل ضريبة محسوبة على الإجمالي مع خصم مستند حتى يُحدَّث.

### DEFECT-098 — طباعة فاتورة المبيعات A4 المحفوظة لا تمرّر هاتف العميل (S4)
- **قبل:** `printSalesInvoiceA4` ([printing_service.dart](<../../lib/services/printing_service.dart>)) لا يمرّر `customerPhone` مع أن `getSalesPrintData` يحمله (`customerPhone`/`adhocCustomerPhone`) والمعاينة تمرّره؛ فالمطبوعة بعد الحفظ بلا هاتف حيث تعرضه المعاينة (إن عرضه القالب).
- **الإصلاح:** `customerPhone: printData.customerPhone ?? printData.adhocCustomerPhone` (نفس ترتيب الاسم). حارس بنيوي [sales_invoice_a4_print_passes_customer_phone_test.dart](<../../test/structural/sales_invoice_a4_print_passes_customer_phone_test.dart>) (لا مقبس وقت تشغيل في `InvoiceGenerator`)؛ تأكدتُ أن HEAD لا يحوي السطر.
- **بعد:** الحارس أخضر. `printing_characterization_test` لا يتغير (يستدعي `TemplatedInvoiceService` بالهاتف أصلاً، لا `printSalesInvoiceA4`). الأثر الفعلي: قوالب A4 التي فيها عنصر هاتف العميل تطبعه الآن؛ والمسار الاحتياطي `ReportPdfGenerator` لا يعرض هاتفاً.

### DEFECT-099 — رصيد المورّد المحفوظ ≠ مجموع قيوده حين تزيد دفعة فاتورة الشراء على إجماليّها المحفوظ (S2 · مالي · INV-03)
- **قبل:** `synthetic_db_test` (small، picpos) أخفق: «INV-03: parties=38 mismatched=1 (party#41 شركة الأرز للمشروبات balance=4066.359 gl=-4066.242)» — فرق 0.117. بالاستعلام على القاعدة الناتجة: PINV-21 (مورد 41) إجماليها المحفوظ 2050.221 ومدفوعها 2050.337 (فرق 0.116 + ذيل عائم 0.0006 في الرصيد). السبب: `createPurchaseInvoice` يحدّث رصيد الطرف بـ`remaining` للموجب فقط (`if (remaining > 0)`) بينما الدفعة تُرحَّل في الأستاذ بكامل `paid`؛ فالدفع الزائد يترك الأستاذ مديناً بالزائد والرصيد صفراً. والزيادة جاءت من مولّد الاختبار (`sd_purchases.dart`) الذي حسب الإجمالي بالقاعدة القديمة `gross − invDiscount` (ضريبة كل سطر قبل خصم المستند) ثم دفع به، بعد قرار المالك 2026-11-20 (الخصم قبل الضريبة). ولم يكن في قيود الشراء ولا ترحيل الضريبة ولا المرتجعات عيب (كل قيود `purchase_%` متّزنة، مرتجعات الطرف 41 مطابقة).
- **الإصلاح:** (1) `purchase_dao.dart`: `balanceDelta = round(total − paid)` بإشارته (ثلاث خانات) ويُطبَّق إن ≠ 0؛ (2) `purchase_update_dao.dart`: عكس الرصيد القديم وتطبيق الجديد بالقاعدة نفسها (متناظران مع الإنشاء)؛ (3) `tool/synthetic_db/sd_purchases.dart`: المولّد يحسب الإجمالي من `canonicalPurchaseLineFigures` (الدالة الواحدة نفسها التي يحفظ بها المحرّك). اختبار جديد [purchase_overpaid_party_balance_gl_test.dart](<../../test/integration/purchase_overpaid_party_balance_gl_test.dart>): دفع 106 على فاتورة محفوظة 104.400 (100 بخصم 10 وضريبة 16%) ⇒ الأستاذ −1.600 والرصيد كان 0.000 (أخفق أولاً)؛ وحالة كسرية 0/14/16 وخصم سطر ومستند (الرصيد = الأستاذ = الإجمالي، القيد متّزن).
- **بعد:** الاختبار الجديد أخضر (2/2)، و`synthetic_db_test` تحت picpos: INV-03 `mismatched=0` وكل الثوابت PASS (4 passed). سائر المسارات (`resolvePurchaseLineNets/Taxes`) لم تتغير.

### DEFECT-100 — المزامنة الأولى: أب وابنه في الطبقة نفسها فتفشل بـFK 787 تحت الحمل (S2 · SYNC-TIER-FK · مُصلَح — بانتظار إعادة اختبار)
- **العَرَض:** «فشلت المزامنة… أعد المحاولة» لعميل جديد (5 من 146 في بوابة e2e_fleet الكاملة). التحليل: [fleet_accounting_periods_fk_analysis.md](<fleet_accounting_periods_fk_analysis.md>).
- **قبل:** `AccountingPeriods` و`FiscalYears` في Tier 0 معاً (`Future.wait`)؛ ردّ `/api/fiscal-years` متأخر 300ms ⇒ `Error syncing table accounting_periods: SqliteException(787)` حتمياً. وبالمثل (مثبت باختبار): تأخير `/api/branches` ⇒ فشل `warehouses` و`safes`؛ تأخير `/api/products` ⇒ فشل `product_barcodes` و`productUnits`.
- **الإصلاح:** جدول الطبقات نُقل إلى [sync_tiers.dart](<../../lib/services/sync/sync_tiers.dart>) (6 طبقات: لا جدول مع أبيه في طبقة واحدة؛ الأخيرة معاملاتية، وحارس تخطيها صار `length-1`). واستراتيجية الفترات تتخطى فترة سنتها غائبة محلياً مع `SYNC-WARN` ولا تُدخل يتيمة.
- **الاختبارات:** [f13_first_sync_tier_order_test.dart](<../../test/e2e_fleet/f13_first_sync_tier_order_test.dart>) (3 حالات؛ أحمر قبل الإصلاح) و[sync_accounting_period_orphan_test.dart](<../../test/unit/sync_accounting_period_orphan_test.dart>).
- **بعد:** f13 3/3 أخضر؛ e2e_fleet 61/61 تحت picpos وdefault؛ اختبارات المزامنة 141 (+1 متخطى)؛ structural 928؛ http_e2e على PG 64/64؛ `flutter analyze lib` ملاحظتان معروفتان فقط.

### DEFECT-102 — سنة مالية محلية باقية بمعرّف مختلف عن الخادم: الفترات تفشل أو تُربط بسنة خاطئة (S2 · SYNC-FY-GID · مُصلَح — بانتظار إعادة اختبار)
- **العَرَض:** الخادم لا يرسل `globalId` للسنة في `/api/fiscal-years` ولا `fiscalYearGlobalId` للفترة في `/api/accounting-periods`؛ فتكتب `AccountingPeriodSyncStrategy` `fiscalYearId` الخادم الخام. التحليل: §1.4 و§8 في [fleet_accounting_periods_fk_analysis.md](<fleet_accounting_periods_fk_analysis.md>).
- **قبل:** [f14_fiscal_year_gid_sync_test.dart](<../../test/e2e_fleet/f14_fiscal_year_gid_sync_test.dart>) (picpos) أخفق على الكود القديم: F14.1 (سنة محلية id=77 باسم/تواريخ الخادم وgid مختلف + 12 فترة محلية + سنة «Decoy» تحمل معرّف سنة الخادم) ⇒ `sync=syncFailed: فشلت مزامنة 1 جدولاً` (تصادم month/year الفريد أو ربط خاطئ بالـDecoy)؛ F14.3 (`fiscalYearGlobalId` مجهول) ⇒ الفترة كُتبت (12 بدل 11) لأن الحقل مُهمَل.
- **الإصلاح:** (1) الخادم [api_get_system.dart](<../../lib/services/api/routes/api_get_system.dart>): `globalId` لكل سنة و`fiscalYearGlobalId` لكل فترة (حقول إضافية: العميل القديم يتجاهلها). (2) [accounting_period_sync_strategy.dart](<../../lib/services/sync/strategies/accounting_period_sync_strategy.dart>): ترجمة `fiscalYearGlobalId` ⇒ معرّف السنة المحلي؛ فترة بلا سنة تُتخطى بـ`SYNC-WARN`؛ إعادة استعمال صف الفترة المحلي (بالـgid ثم month+year الفريد) بدل التصادم؛ خادم قديم بلا الحقل ⇒ السلوك الحالي (بالمعرّف الخام). (3) [fiscal_year_sync_strategy.dart](<../../lib/services/sync/strategies/fiscal_year_sync_strategy.dart>): إن أرسل الخادم gid لا تُطابَق السنة بالمعرّف الخام (Tier 3) فلا تُكتب فوق سنة محلية غير ذات صلة، وإن كان معرّفه مأخوذاً يُمنح معرّف جديد. لا تغيير في المخطط (`fiscal_years.global_id` موجود أصلاً، unique).
- **السحابي:** `server/` (picpos_cloud) لا يحوي معالج `fiscal-years`/`accounting-periods` (بحث grep بلا نتائج)؛ المسار الوحيد هو `lib/services/api/routes/api_get_system.dart`.
- **بعد:** f14 3/3 أخضر؛ e2e_fleet كاملاً أخضر تحت picpos وdefault؛ 35 ملف مزامنة/سنوات/فترات/spec_136/c04/duplicate_admin/permission خضراء تحت العلامتين؛ http_e2e على PG 64/64؛ `flutter analyze lib` ملاحظتان معروفتان فقط؛ structural تحت picpos أخفق بسبب ملفات غير مقصودة لعاملٍ آخر (file_size_ratchet: manufacturing_dao وreturns_repository_impl وapi_purchase_handler وjournal_entry_factory؛ no_manual_broadcast: api_data_inventory_reclass) لا صلة لها بهذا الإصلاح.


### DEFECT-103 — زمن حفظ فاتورة البيع يتناسب خطياً مع حجم القاعدة (S2 · PERF-SALE-SCALING · مُصلَح جزئياً — المرحلة 1؛ A مفتوحة)
- **العَرَض:** على القاعدة الاصطناعية l2 (SQLCipher، 16.5 ألف فاتورة) تأخذ بيعة نقدية واحدة عبر `SalesTransactionOrchestrator` ≈ 0.78 ث (من 0.17 ث عند 8 آلاف فاتورة). التحليل: [sale_scaling_analysis.md](<sale_scaling_analysis.md>) §8-9.
- **قبل (مقاس على `l2_probe`، 100 بيعة نقدية/تشغيل، تشغيلان):** متوسط **782 / 769 ms**، p95 **1045 / 953 ms**. `EXPLAIN QUERY PLAN`: `SCAN journal_entries` (فحص رقم القيد)، `SCAN sales_invoices` (فحص رقم الفاتورة)، مسح لـ`MAX(order_number) WHERE created_at`؛ وعلى الخادم `resolveServerInvoiceNumber` يحمّل كل صفوف البادئة بكامل أعمدتها في كل بيعة.
- **الإصلاح (بلا أثر مالي، بلا Drift/schemaVersion):** ثلاثة فهارس خام `IF NOT EXISTS` غير فريدة في مرحلة الإقلاع الحاجبة ([hot_indexes.dart](<../../lib/data/database/migrations/hot_indexes.dart>)): `idx_journal_entries_entry_number`، `idx_sales_invoices_invoice_number`، `idx_sales_invoices_created_order`؛ وإعادة كتابة المسار الساخن في [server_invoice_number.dart](<../../lib/services/api/server_invoice_number.dart>) (مساواة مفهرسة بعمود واحد؛ المسح بالبادئة عند التصادم فقط).
- **بعد (مقاس):** متوسط **704 / 697 ms**، p95 **896 / 915 ms** (≈ −10%)؛ الخطط صارت `SEARCH … USING (COVERING) INDEX` للثلاثة؛ بناء الفهارس ≈ 0.12–0.16 ث مرة واحدة على 16.5 ألف فاتورة؛ كل من B وC وD من 2–4 ms إلى 0.2 ms.
- **المتبقي (مفتوح):** A — SUM رصيد الحسابات الساخنة (`createJournalEntry` accounting_dao_writes.dart:563-591) ≈ **485 ms ≈ 70%** من زمن البيعة بعد الفهارس، وهو يقرأ ≈ 76 ألف سطر ويكبر خطياً. الخطة والمخاطر والجرد في §9 من التحليل؛ لا يُنفَّذ قبل اختبار التكافؤ وسدّ فجوات إعادة الحساب (delta_pull_service، commercial_papers_dao، data_wipe_service) وجدولة حارس التسوية.
- **الاختبارات:** [sale_hot_path_query_plan_guard_test.dart](<../../test/unit/sale_hot_path_query_plan_guard_test.dart>) (يفشل عند أي SCAN على الجدولين في جمل البيع الفعلية؛ وإسقاط الفهارس يُظهر SCAN فيُثبت قدرة الحارس على الفشل)، [server_invoice_number_equivalence_test.dart](<../../test/unit/server_invoice_number_equivalence_test.dart>) (تكافؤ القديم/الجديد)، [inspect_readonly_query_filter_test.dart](<../../test/tool/inspect_readonly_query_filter_test.dart>).
- **التحديث (أ٢، 2026-11-22):** فهرسان خامان (idx_journal_entry_lines_account_amounts، idx_journal_entries_is_deleted) + ledgerBalancesFor/
ecomputeAccountBalances (كل السطور − سطور القيود غير المحتسَبة، مطابقة حرفية لـis_posted AND NOT is_deleted، مع علم «لا يتامى + FK مفعّل + أعلام 0/1» وإلا الصيغة القديمة). مقاس على l2_probe2 (100 بيعة): متوسط **578.7 → 114.3 ms**، p95 **733 → 179 ms**، A من 477 إلى 10.9 ms؛ INV-07s وINV-07o = 0. الهدف ≤ 0.30 ث تحقق عند 16.5 ألف فاتورة (لم يُقَس عند 40 ألفاً). الباقي ≈ 103 ms: ≈ 208 جملة SELECT صغيرة (≈ 42 ms) + ≈ 42 ms خارج SQL. لم تُنفَّذ بعد: سدّ الفجوات G1–G3 والحارس والتراكمي (ب). التفاصيل: [sale_scaling_analysis.md](<sale_scaling_analysis.md>) §10. اختبارات: ledger_balance_formula_equivalence_test · account_balance_parity_property_test · ledger_balance_query_plan_guard_test.
- **التحديث (الخطوتان 2 و3، 2026-11-22/23):** [balance_accumulation_design.md](<balance_accumulation_design.md>) §3.
  - **سدّ الفجوات (ثلاث + المساران العاديان):** delta_pull_service — الحسابات القديمة تُلتقط قبل أي كتابة للرأس (مسار عادي/في المكان) والجديدة بعد إعادة بناء السطور (نُقلت الكتلة إلى delta_pull_journal_soft_delete.dart فانكمش الملف 76,102→75,654 بايت؛ السقف 76,374) وتُعاد بالدالة المشتركة في نهاية كل دفعة داخل معاملتها؛ commercial_papers_dao — إعادة الحساب بعد الإحياء وتصحيح التعليق (الحذف الناعم المسحوب يعيد الحساب)؛ data_wipe_service._run — إعادة حساب الحسابات التي كان لها سطور داخل معاملة التفريغ نفسها.
  - **توحيد التعريف:** الكتّاب الأربعة صاروا يستدعون 
ecomputeAccountBalances/ledgerBalancesFor (journal_sync_strategy وparty_coa_repair_dao وpurchase_payments_dao وdrift_accounting_repository.getCalculatedAccountBalance؛ كلها بنفس تعريف is_posted AND NOT is_deleted فالتكافؤ حرفي، والفرق الوحيد أن فشل المزامنة يُسجَّل SYNC-WARN بدل البلع الصامت). erifyAccountBalancesIntegrity يقرأ indLedgerBalanceDrift (يستبعد المحذوف، 3 خانات، بالإشارة، كل حساب غير view). INV-07 وINV-07s في tool/synthetic_db يقرآن من ledgerBalanceMismatches الواحدة (الصارمة)؛ INV-07s الصارم باقٍ.
  - **الحارس:** BalanceReconciliationService + 
unBalanceReconciliationGuard موصول بـ_runFinancialIntegrityChecks (الإقلاع المؤجَّل غير الحاجب startup-deferred، وبعد التزام إغلاق الوردية shift-close)، وبعد التفريغ (data-wipe:*)، وبعد pullAll الذي جلب قيوداً/حسابات (ull-pull، مرة كل 10 دقائق). يُبلغ بـSYNC-WARN ACCOUNT-BALANCE-DRIFT + سجل نشاط ccounting_warning، ولا يصحّح إلا بإعداد alance_guard_autocorrect = 'true' (ولا على PG ولا عميل/مرآة)؛ التصحيح اليدوي BalanceReconciliationService.correctDrift(). على PG يقرأ فقط ويعيد فحص المنحرف بعد 250ms قبل أن يُبلغ.
  - **الأداء (مقاس على l2_probe3 نسخة، 131,768 سطراً و1,825 حساباً):** الحارس كاملاً **30.9 ms دافئ / 50.2 ms بارد**، صفر انحراف؛ INV-07s/INV-07o = 0 قبل وبعد 20 بيعة.
  - **الاختبارات (فشل قبل الإصلاح بأرقام 3 خانات، ونجح بعده):** [ledger_balance_gaps_test.dart](<../../test/unit/ledger_balance_gaps_test.dart>) (قبل: 6 فشل — بقاء 1234.567 على A و77.777 و0.001 و500.125 و9876543210.125 والورقة 4321.987)، [ledger_balance_wipe_gap_test.dart](<../../test/integration/ledger_balance_wipe_gap_test.dart>) (قبل: بقاء 1500.250 و9999999.999)، [account_balance_parity_stress_test.dart](<../../test/unit/account_balance_parity_stress_test.dart>) (3000 عملية seed 20261123 عبر المسارات الإنتاجية، يفشل قبل الإصلاح عند الخطوة 4)، [journal_lines_writers_allowlist_test.dart](<../../test/structural/journal_lines_writers_allowlist_test.dart>) وledger_balance_single_definition_test وtest/tool/ledger_invariants_strict_test.
  - **متبقٍّ/لم يُنفَّذ:** (ب) التراكمي (خارج هذه الخطوة)؛ حذف الشراء الفعلي W8 وإعادة ربط الطرف W9 لا تُجرَّبان في اختبار الخاصية العشوائي مباشرة (تغطيهما اختبارات القائمة ومساواتهما بالدالة المشتركة)؛ لم يُقَس الحارس على PG؛ DEFECT-104 (W19) لم يُصلَح (أُصلح لاحقاً — القسم التالي).

### DEFECT-104 — حدث الحذف الواصل عبر WebSocket يكتب deleted_at وحده فيبقى القيد محتسَباً (S3 · WS-JOURNAL-DELETE-FLAG · مُصلَح آلياً)
- **قبل:** `_handleRecordDeleted` ينفّذ `UPDATE $table SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL` لأي جدول؛ للجداول التي فيها `is_deleted` (journal_entries، sales_invoices، purchase_invoices، payments، purchase_returns) يبقى `is_deleted=0`. أرصدة الحسابات تُحسب بـ`is_posted AND NOT is_deleted` فيبقى القيد المحذوف داخلاً في الرصيد. اختبار جديد [ws_record_deleted_flag_test.dart](<../../test/unit/ws_record_deleted_flag_test.dart>) على كود ما قبل الإصلاح: **7 من 9 أخفقت** (قيد مدين 250.125 يُحذف ⇒ الرصيد بقي 250.125 بدل 0.000؛ تكرار الحدث بعد قيد 9.999 ⇒ 260.124 بدل 9.999؛ علم is_deleted بقي false للقيد والبيع 123.456 والشراء 321.654 والدفعة 400.125؛ الصف التالف سابقاً لم يُشفَ)، والحالتان الباقيتان (معرّف غير موجود، جدول بلا is_deleted) تمرّان قبلاً وبعداً.
- **الإصلاح:** ملف جديد [soft_delete_flag.dart](<../../lib/services/soft_delete_flag.dart>): `kIsDeletedTables` و`softDeleteSetClause` و`applyServerRecordDeleted`. للجداول ذات is_deleted يُكتب `deleted_at` (الأقدم يبقى إن وُجد) و`is_deleted=1` معاً — كما تكتبهما المسارات الأخرى (delta_pull `_markJournalEntrySoftDeleted` وحذف/إلغاء الفاتورة المحلي `isDeleted: true, deletedAt`) — ويُشفى الصف الذي كُتب فيه deleted_at وحده؛ ولقيد اليومية تُلتقط حساباته قبل الكتابة وتُعاد بـ`JournalSyncStrategy.recalculateBalancesForAccounts` ← `recomputeAccountBalances` ← `ledgerBalancesFor` (الدالة المشتركة). الجداول الأخرى: السلوك القديم حرفياً. المعالج صار يستدعيها.
- **بقية الجداول (فحص مباشر):** نعم نفس العلة في sales_invoices/purchase_invoices/payments/purchase_returns فأُصلحت بالمسار نفسه؛ وكذلك المسار العام في delta_pull (`_applyGenericSoftDelete`: كان `UPDATE $table SET deleted_at = ?` لأي جدول وصل صفه deleted_at) صار يستعمل `softDeleteSetClause`. **لم تُعالَج عمداً:** أرصدة الأطراف (parties.balance) عند حذف فاتورة/دفعة عبر الحدث — لا صيغة واحدة آمنة تُعاد منها على العميل (تعتمد على total−paid وإشارات العميل/المورد والتخصيصات) والخادم يدفعها بسحب الأطراف؛ وحالة الفاتورة (`status='voided'`) تأتي بالسحب أيضاً.
- **الحارس البنيوي:** [soft_delete_flag_pair_test.dart](<../../test/structural/soft_delete_flag_pair_test.dart>): الجداول ذات is_deleted تُشتقّ من lib/data/database/tables وتُقارَن بـkIsDeletedTables؛ ثم يمسح lib/** بحثاً عن `UPDATE … SET deleted_at = <قيمة>` بلا is_deleted (حرفي أو بجدول متغيّر) وعن `XxxCompanion(deletedAt: Value(<قيمة>))` بلا `isDeleted:` لتلك الجداول. استثناءان مكتوبا السبب (جداول hr_* الديناميكية). الماسح التقط `UPDATE $table SET deleted_at` في كتابتي الأولى نفسها (قبل توحيدها عبر softDeleteSetClause) فأثبت قدرته على الفشل؛ ولم يجد أي كاتب آخر مخالف في lib.
- **لم يتحقق / متبقٍّ:** صفوف قيود تضرّرت أصلاً على عملاء قبل الإصلاح (deleted_at بلا is_deleted) لا تُشفى إلا إن وصل لها حدث حذف جديد أو سحب بـis_deleted؛ لا ترحيل إصلاحي لها (خارج النطاق). لم يُقَس شيء على PG (المسار عميل SQLite فقط).

### DEFECT-105 — INV-03 للأطراف يقبل أي إشارة (S4 · INV-03-PARTY-SIGN-ANY · مُصلَح آلياً)
- **التعريف الفعلي المقروء من الكود:** حساب الطرف الفرعي يُقيَّد مديناً للعميل (SalesTransactionOrchestrator يضيف total−paid؛ `reconcilePartyBalance` بالفرق بإشارته) ودائناً للمورد (`createPurchaseInvoice`/`updatePurchaseInvoice` يطبّقان `round(total−paid)` بإشارته — DEFECT-099). إذن عميل: `balance = +gl`، مورد: `balance = −gl` حيث gl = Σ(مدين−دائن) على حسابه.
- **الإصلاح:** `partyBalanceMismatches` في [sd_invariants.dart](<../../tool/synthetic_db/sd_invariants.dart>) (الدالة الوحيدة لـINV-03): بالإشارة وبسماحية 0.001 (+1e-9 للذيل العائم)؛ طرف عميل ومورد معاً لا تُحدَّد إشارته من الصف فتُقبل الإشارتان بقيمة مفحوصة ويُعدّ في `signAmbiguousDual` (في small: 0). لم يُغيَّر استعلام gl (يبقى `is_deleted=0 AND deleted_at IS NULL`) فلا يضعف أي ثابت.
- **قبل:** [party_invariant_sign_test.dart](<../../test/tool/party_invariant_sign_test.dart>) (9 حالات) على منطق القبول القديم (±، 0.01): 3 أخفقت (عميل -250.125 مقابل مدين 250.125 مرّ؛ مورد بإشارة العميل -4066.242 مرّ؛ فرق 0.002 و0.009 مرّا).
- **بعد:** 9/9، و`synthetic_db_test` (small) تحت picpos: `INV-03 parties=38 mismatched=0 signAmbiguousDual=0` وكل الثوابت PASS (4 passed) — **لا انحراف حقيقي في المولّد**.

### DEFECT-106 — تسوية الجرد بكميات فعلية: قيدٌ يُبتلَع وتقييدٌ على 1136 لكل الأنواع (S3 · STOCK-ADJ-JE-SWALLOW-AND-TYPE · مُصلَح آلياً)
- **العَرَض:** `test/tool/synthetic_db_test.dart` يفشل 100% تحت picpos وdefault بعد منتصف الليل 22→23 نوفمبر 2026: «INV-11: mismatchedAccounts=1 (1131 value=13572.797 gl=13554.099 gap=18.698)»، وكان يمرّ قبلها.
- **لماذا تبع التاريخ:** `generateSyntheticDb` بلا `today` يبني `SimCalendar` من `DateTime.now()`؛ تغيّر اليوم غيّر عدد الأيام (82→83) فتغيّر كل السيناريو العشوائي (أوزان الأيام، أي مستودع/صنف يُجرد أو يُرجَع). فالفارق **ليس حدّ يوم/وردية/فترة** بل سيناريو يصيب حالة حدّية في تاريخ ولا يصيبها في آخر. أثبتنا ذلك: today ثابت = 2026-11-23 يعيد الفشل نفسه، و2026-11-22/2026-10-01/2026-08-31 تمرّ قبل الإصلاح، و2026-07-04 يفشل بفارق مختلف (1131 gap=-43.911، INV-05b gap=88.467).
- **التشخيص بالأرقام (أداة قياس [inv11_probe_test.dart](<../../tool/synthetic_db/inv11_probe_test.dart>) على القاعدة المحفوظة):** حساب 1131 مقابل Σ(كمية×unit_cost) لحركات الأصناف الخام حسب المصدر: purchase 14239.698 مقابل 14239.582، sale −685.599 مقابل −685.589، transfers تتلاغى؛ **الفارق كله من حركتين بلا قيد على 1131**: `audit_surplus` (9.391) و`return` (9.413) = 18.804 ≈ 18.698. في تاريخ 07-04: تسوية جرد ثانية على المستودع 1 (حركات 1561–1569 بينها خام 7×5.8386 ≈ 40.9) **بلا أي قيد** (قيد واحد فقط للمستودع 1 في 2026-05-15) ⇒ فارق −43.9 على 1131 و88.467 على مجموع 113*.
- **السبب الجذري (أ) — إنتاجي:** [operational_expenses_dao.dart](<../../lib/data/database/daos/operational_expenses_dao.dart>) `applyStockAdjustment`: (1) المفتاح `(inventory_audit, warehouseId)` + حارس `createJournalEntry` (isAutoPosted ولا استثناء في kMultiJeReferenceTypes) يعيد القيد الأول صامتاً ⇒ كل تسوية ثانية على المستودع نفسه تغيّر المخزون بلا قيد؛ ويصادم قيد completeStockAudit المفتاح بـstock_audits.id. (2) كل العجز/الفائض كان على حساب `inventory` (1136) لا حساب نوع الصنف. الدالة لا يستدعيها شاشة في lib اليوم (واجهة manufacturing_repository فقط) فهو عيب كامن لا يصيب المستخدم حالياً.
- **السبب (ج) — المولّد:** [sd_sales.dart](<../../tool/synthetic_db/sd_sales.dart>) `returnSale` كان يبني `ProductEntity` بلا `productType` (الافتراضي general) بينما كل مستدعٍ إنتاجي (sales_return_provider، picpos_pos_return، exchange_flow، admin_command_executor، cloud_document_poster) يمرّر الكيان الكامل بنوعه؛ فكان مرتجع الخام يُرحَّل على 1136 بدل 1131. **لا عيب إنتاجي هنا** (الترحيل صحيح لكيان كامل: cogs_by_inventory_type_test أخضر). **(ب) الثابت INV-11 سليم**: لم يُعدَّل ولا سماحيته؛ ثبّتنا بالقياس أن الفارق حقيقي (قيد غائب/على حساب خاطئ) لا قياس.
- **الإصلاح:** `postStockAdjustmentJournal` في [inventory_account_resolver.dart](<../../lib/data/database/account_purposes/inventory_account_resolver.dart>) (نُقل إليه المنطق لحدّ ratchet الحجم): ساق مخزون لكل نوع عبر `requireInventoryLegs`، ولكل تسوية صفّ `stock_audits` مكتمل يُستعمل id مفتاحاً فريداً للقيد. المولّد يمرّر `productType`. [synthetic_db_test.dart](<../../test/tool/synthetic_db_test.dart>) صار `today: DateTime(2026,11,23)` (حتمي ويعيد كشف الحالة)، و[synthetic_db_dates_test.dart](<../../test/tool/synthetic_db_dates_test.dart>) يمرّر 4 تواريخ (قبل منتصف الليل، أول الشهر، آخره، سبت).
- **قبل/بعد:** [stock_adjustment_by_type_test.dart](<../../test/unit/stock_adjustment_by_type_test.dart>) على الكود القديم: 1131 صافي 0.000 بدل −10.000، وقيد واحد بدل 2؛ بعد الإصلاح 2/2 (خام −10.000، تام +12.000، عام −3.000، وتسويتان = −16.000).
- **لم يتحقق / ملاحظات:** (1) `closePeriods` في المولّد وINV-10 وsd_infra تقرأ DateTime.now() (فترات بعد نهاية المحاكاة تُقفل، والسنة المالية المبذورة سنة الساعة الحقيقية) فتواريخ الاختبار يجب أن تكون ≤ اليوم الحقيقي وفي سنته؛ لم أغيّرها لأن الحتمية متحققة بدونها. (2) إسقاط productType من كيان المرتجع لا يحرسه الإنتاج (يثق بالكيان؛ لم أحوّله لقراءة القاعدة لأن كل المستدعين صحيحون). (3) قيود تسوية سابقة ابتُلعت على قواعد قائمة لا تُصلَح بأثر رجعي.


### DEFECT-107 — إقلاع التطبيق يعلق على قاعدة كبيرة: إصلاح «فاتورة بلا قيد» تربيعي (S1 · STARTUP-JE-REPAIR-QUADRATIC · مُصلَح آلياً)
- **العَرَض:** الإقلاع الحقيقي على `D:\qa\synthetic_db\l3` (39,911 فاتورة بيع، 2,984 شراء، 77,883 قيداً، 340MB) علق >30 دقيقة (TimeoutException في run_upgrade_headless_test)، وآخر سطر `Fiscal year OK` (+798ms)؛ القواعد الصغيرة في ثوانٍ.
- **الخطوة العالقة (مقيسة):** [accounting_autopost_delivery_repair_dao.dart](<../../lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart>) — `repairFailedDeliveryAutoposts` ثم `repairAllMissingInvoiceJEs` (Step 6/6b في [database_startup.dart](<../../lib/data/database/database_startup.dart>)، كتلة beforeOpen الحاجبة). الاستعلام `NOT EXISTS (SELECT 1 FROM journal_entries je WHERE je.reference_id = si.id AND je.reference_type IN (...) AND is_auto_posted=1 AND is_deleted=0)`: خطة EXPLAIN QUERY PLAN هي `SEARCH je USING INDEX idx_journal_entries_is_deleted (is_deleted=?)` أي مسح ~كل القيود لكل فاتورة. فهرس (reference_type, reference_id) موجود لكن `IN` وغياب إحصاءات ANALYZE يجعلان المخطِّط يفضّل فهرس is_deleted المضاف في (أ٢) (§10)؛ والفهرس الجزئي idx_je_autopost_dedup يستثني 'sale' فلا يخدم.
- **القياس (نسخة l3، مسبار قراءة فقط [startup_query_probe.dart](<../../tool/perf/startup_query_probe.dart>)):** أول K فاتورة: K=1000 → 159ms، 2000 → 618ms، 4000 → 14,400ms، 8000 → 112,487ms (×2 حجماً ⇒ ×4–8 زمناً: O(N²) وأسوأ). تقدير 39,911 فاتورة: ساعات. بعد الإصلاح: القاعدة كاملة 244ms (يتامى=0 كما قبلاً).
- **التصنيف:** (ب) O(N²) — عيب إنتاجي حقيقي لا عيب أداة (الأداة كشفته فقط؛ أي عميل بعشرات آلاف الفواتير يعلق تطبيقه عند الفتح).
- **الإصلاح:** الاستعلامات الثلاثة (تسليم، مبيعات، مشتريات) من NOT EXISTS مترابط إلى `id NOT IN (SELECT reference_id ... AND reference_id IS NOT NULL)` غير مترابط يُبنى مرة واحدة (متوافق SQLite/PG؛ IS NOT NULL يحمي من فخ NULL). النتيجة المالية والمنطق بعد الاستعلام بلا تغيير. لا فهرس ولا Drift ولا مخطط.
- **الاختبار:** [startup_repair_je_scaling_test.dart](<../../test/unit/startup_repair_je_scaling_test.dart>): على الكود القديم يفشل (N=1000: 75ms، N=4000: 1546ms، النسبة 20.6 > 8)؛ بعد الإصلاح 3ms و6ms. واختبار نتيجة (اليتامى 5،6،7 تُكتشف).
- **لم يتحقق / ملاحظات:** المرحلة المؤجلة 6 تستغرق ~35s بعد حارس التسوية (على الأرجح تحقق سلسلة التدقيق/النسخ الاحتياطي لـ340MB) — تصنيف (أ) مقبول، لم يُفصَّل. `findOrphaned*` في autopost_repair_dao بلا is_deleted فلا تتأثر بنفس الفخ (غير مقيسة).


## DEFECT-108: إلغاء التنصيب يترك C:\Program Files\PicPos\ (S4 · UNINSTALL-RESIDUE)
- **الحالة:** أُصلح في المصدر؛ يُتحقق منه ببناء مثبّت جديد وإعادة اختبار التنصيب النظيف (`tool/sandbox/run_clean_install.ps1`).
- **كُشف:** اختبار التنصيب النظيف في Windows Sandbox (.agents/qa/clean_install_report.md، البند 13).
- **العَرَض:** بعد إلغاء التنصيب (exit 0) تُزال الاختصارات ومفتاح Uninstall لكن يبقى مجلد التثبيت وفيه picpos_startup_log.txt.
- **السبب:** installer/setup_picpos.iss بلا قسم [UninstallDelete]؛ الملف يُنشأ وقت التشغيل لا بالمثبّت فلا يعرفه الملغي.
- **الأثر:** تنظيف فقط، بلا أثر على البيانات.
- **الإصلاح المقترح:** [UninstallDelete] لـ {app}\picpos_startup_log.txt والمجلد إن فرغ، دون المساس بمجلد البيانات تحت Documents.

## DEFECT-109: سجل الإقلاع: defaultVerifies كاذب وعبارة preservation مضلِّلة وطباعة بادئة الملح (S4)
- **الحالة:** مُصلَح؛ نجحت اختبارات الانحدار تحت العلامتين.
- **السبب:** المتحقق القديم لا يدعم Argon2id؛ رسالة الحفظ لم تعتمد على علم التخصيص، وفرع read-back يطبع بادئتي الملح.
- **الإصلاح:** فحص تشخيصي بـ `verifyPasswordFull` ورسالة تعتمد العلم وحذف البادئتين، دون تغيير قرار العلاج البنيوي أو المصادقة.
- **الاختبارات:** `test/integration/admin_startup_log_test.dart` و`test/structural/admin_startup_secret_log_guard_test.dart` فشلا قبل الإصلاح ونجحا بعده تحت العلامتين؛ نجحت مجموعة `test/structural` والأهداف المستهدفة للمصادقة والإقلاع والترحيل تحت العلامتين.


## DEFECT-110: تحويل طلب البيع يخصم المخزون قبل تحرير الحجز (S2 · SO-CONVERT-RELEASE-ORDER)
- **الحالة:** مُصلَح آلياً — بانتظار مراجعة القائد؛ نجحت الاختبارات تحت العلامتين.
- **السبب:** `convertSOToInvoice` ينشئ الفاتورة (فيُخصم المخزون بشرط `(quantity - reserved_quantity) + delta >= 0`، `inventory_dao.dart:572`) ثم يحرّر الحجز (كان `sales_orders_dao.dart:295-330`)؛ فطلب معتمَد حجز كل المتاح يُرفض تحويله بـ«غير كافية» رغم أن الكمية محجوزة له. (مراجعة خارجية §2-ح، الملحق أ-2.)
- **الإصلاح:** تحرير حجز الطلب (بكميات بنوده) قبل إنشاء الفاتورة في المعاملة نفسها؛ تحديث شرطي `rowsAffected` عند ربط الفاتورة (أ-3)؛ وأيّ خروج من confirmed (ومنه `sent` القديمة) يحرّر. بلا مخطط.
- **الاختبارات:** `test/scenarios/sales_order_reservation_convert_test.dart`: 8 من 10 فشلت قبل الإصلاح (مثلاً حجز 10.000 من 10.000 ⇒ «غير كافية»؛ مؤكد→sent→حجز 6.000 بقي) ونجحت 10/10 بعده. التفاصيل في `sales_order_reservation_fix_report.md`.
- **ملاحظة (24/11/2026، لا عيب جديد):** أُزيل الحجز بقرار الشركة (ب-1) فلا حجز يُحرَّر قبل التحويل؛ بقي من الإصلاح **التحديث الشرطي ضد التحويل المكرر** (أ-3) فقط، وأُعيدت كتابة اختبارات الملف لإثبات «لا حجز». انظر `sales_order_remove_reservation_report.md`.

## DEFECT-111: الخادم يعتمد طلب البيع بلا حجز وبصلاحية تعديل (S2 · SO-HOST-APPROVE-NO-RESERVE)
- **الحالة:** مُصلَح آلياً (الحجز والتحقق من الانتقال)؛ **الصلاحية باقية `sales_edit`** حتى يُعرَّف `sales_orders_approve` (خطوة P1) — مفتوحة عمداً.
- **السبب:** `PUT /api/sales-orders/<id>/status` (`api_data_documents.dart:242-257` قبل الإصلاح) يكتب الحالة فقط: بلا تحقق انتقال ولا حجز، فيتجاوز الاعتماد والحجز.
- **الإصلاح:** المعالج يمرّ على `AppDatabase.updateSalesOrderStatus` (مسار الواجهة المحلية نفسه: يحجز عند confirmed ويرفض إن لم يكفِ المتاح ويحرّر عند الخروج) عبر `lib/services/api/data/api_sales_order_status.dart`؛ الصلاحية بثابت واحد `kSalesOrderApprovePermission`.
- **الاختبارات:** `test/integration/sales_order_status_host_test.dart` (فشلت قبل الإصلاح: الحجز بقي 0.000) و`test/unit/sales_order_approve_permission_guard_test.dart`.
- **ملاحظة (24/11/2026، لا عيب جديد):** أُزيل الحجز بقرار الشركة (ب-1)؛ بقي من الإصلاح **تحقق الانتقال على المضيف (400/404/409)** وحارس الصلاحية بثابت واحد (3 حالات)، وزال جزء «يحجز/يحرّر/يرفض إن لم يكفِ المتاح» (التحقق من المخزون صار عند الفاتورة). انظر `sales_order_remove_reservation_report.md`.

## DEFECT-112: اتجاه سند الصرف للعميل (S2 · CUSTOMER-PAYMENT-SIGN)
- **الحالة:** إصلاح أولي؛ التحقق الشامل لم يكتمل.
- **السبب:** سند الصرف يطرح من رصيد كل طرف رغم أن المدين موجب للعميل؛ الكشف يعرض الصرف دائناً ويطرحه من افتتاحي الفترة.
- **الإصلاح:** زيادة رصيد العميل الخالص بمبلغ الصرف والخصم، والإبقاء على إشارة كل من له صفة المورد، وعرض صرف العميل الخالص مديناً في الكشف وافتتاحيه. استرداد العميل مزدوج الصفة لم يُحلّ؛ الصفة المقصودة غير متاحة بوضوح في السند وتصنيفه لا يكفي.
- **التحقق:** قاعدة اختبار حقيقية: قبض 500.000 ثم صرف 500.000 أنتج -1000.000 قبل الإصلاح؛ نجحت 15 حالة تحت العلامتين للإصلاح الأول، لكن اختبار المورد المزدوج في البوابة الكاملة فشل 1000.000 بدل 200.000 فأُصلحت الأولوية وتجري إعادة الاختبارات؛ بقية التحقق في `customer_payment_voucher_defect_report.md`.
- **الأثر التاريخي:** احتمال تأثر الأرصدة الفعلية السابقة لا يُعرف دون فحص بيانات المالك ولم تُفتح. استعلام المرشحات التالي للقراءة فقط، ويُحدَّد `:cutoff` من توقيت نشر الإصلاح وليس تاريخ إعداد هذا التقرير:
```sql
SELECT p.id, p.name, p.is_supplier, p.balance, t.id AS voucher_id,
       t.voucher_number, t.created_at, t.amount, t.discount, t.deleted_at
FROM safe_transactions t JOIN parties p ON p.id = t.party_id
WHERE p.is_customer = TRUE AND t.transaction_type = 'payment'
  AND t.created_at < :cutoff
ORDER BY p.id, t.created_at, t.id;
```
- يشمل الاستعلام السندات المحذوفة والأطراف مزدوجة الصفة للمراجعة؛ وجود سند لا يثبت تأثر الرصيد. تُطابق القيود والتسويات وتوقيت النسخة والتصحيحات السابقة، ويُقترح ترحيل تصحيحي بعد نسخ احتياطي ومراجعة مالية لكل طرف مع سجل تدقيق وقابلية الإعادة الآمنة؛ قد يبلغ فرق الحركة القديمة ضعفي المبلغ والخصم إن ثبت بقاؤها بلا عكس، ولا يجوز جمعه آلياً بلا تلك المراجعة. لا ترحيل تصحيحي منفذ.

## DEFECT-113: سحب الحسابات التفاضلي بلا مطابقة بالرمز مع `ux_accounts_code` (S3 · ACCOUNTS-DELTA-CODE-COLLISION)
- **الحالة:** مُصلَح آلياً (P2)؛ لم يُجرَّب على جهازين حقيقيين.
- **السبب:** `DeltaPullService._upsertRow` يطابق الصف الوارد بـ`global_id` ثم بمفتاح طبيعي لجداول بعينها (منتجات، أطراف، فروع، مخازن، ...) — **لا يغطي `accounts`** — ثم يكتب `INSERT OR REPLACE` بالمعرّف. جهاز بذر دليل الحسابات محلياً (مثلاً `1111`) له `global_id` ومعرّف غير ما للمضيف؛ مع الفهرس الجزئي `ux_accounts_code (code) WHERE deleted_at IS NULL` (v201) يفشل الإدراج (والصف يسقط في دفتر إعادة المحاولة ثم الرسائل الميتة)، وبلا الفهرس يتكرر الرمز.
- **الإصلاح (الأضيق):** `lib/services/delta_pull_account_twin.dart`: الحساب القادم بلا مطابقة `global_id` يُطابَق بالرمز مع حساب محلي **نشط** بهوية مختلفة؛ فيتبنّى التوأم هوية الخادم و**معرّفه** (`IdNamespaceService.moveLocalRow`: يُزحزَح أولاً شاغل المعرّف إن وُجد، ثم تُعاد كل المراجع المحلية — قيود، حسابات أبناء، ... — بسلسلة FK نفسها) ثم يكتب السحب العادي فوقه. الحساب القادم المحذوف لا يدمج توأمه.
- **الاختبار:** `test/integration/delta_pull_accounts_twin_test.dart` — **قبل الإصلاح فشلت 4 من 6 حالات** (`Expected: <0> Actual: <1>` أي صف فاشل في دفتر إعادة المحاولة)، وبعده 6/6 تحت picpos.
- **ما لم يُعالَج:** تبديل رمزين بين حسابين نشطين في دفعة واحدة (إعادة تسمية الحساب القائم بالهوية إلى رمز يحمله آخر) يبقى يفشل ويُعاد (دفتر إعادة المحاولة)؛ ولم تُراجَع مراجع معرّف الحساب المخزَّنة بلا FK (إعدادات/ربط حسابات) — `moveLocalRow` يتبع مفاتيح FK المعرَّفة فقط كـ`renumberLocalRow`.

## DEFECT-114: `/api/sync/pull` على مضيف 201 جديد يفشل لجداول الحجوزات المتقاعدة (S3 · SYNC-PULL-RETIRED-TABLES)
- **الحالة:** مُصلَح آلياً (P2).
- **السبب:** الجداول الخمسة (`booking_resources`/`booking_services`/`bookings`/`booking_reminders`/`table_reservations`) بقيت في `_syncPullTables` و`DeltaPullService.pullTables` بعد إزالة أصنافها من Drift وعدم إنشاء جداولها على تنصيبة 201 جديدة، فكل دورة سحب تضرب `relation "booking_services" does not exist` (PG) أو `no such table` (SQLite) وتعيد 500.
- **الإصلاح:** `kRetiredSyncTables` (`lib/services/sync/retired_sync_tables.dart`) تُفحص قبل `_syncPullTables.contains` فيردّ الخادم `{rows:[],count:0,hasMore:false,serverTime}` (200)، وأُخرجت الخمسة من كل قوائم المزامنة عميلاً وخادماً.
- **التحقق:** `tool/pg/run_http_e2e.ps1`: قبل (سجل P1 `http_e2e_20261125_003555.log`) **680** سطراً `Failed to fetch delta` (340 منها `/api/sync/pull failed ... 42P01` للجداول الخمسة: booking_services 80 والأربعة الأخرى 65 لكل منها) ← بعد (`http_e2e_20261125_095329.log`) **0**، و64/64 ناجحاً.

## DEFECT-115: تصحيح طريقة الدفع يتخطّى ساقاً صامتاً ويحرّك الخزنة الافتراضية (S2 · PAYMENT-CORRECTION-SILENT-SKIP)
- **الحالة:** مُصلَح آلياً (P3-أ).
- **السبب:** `SalesMutationsDao.updateSalesInvoicePayment` كان يقرأ `getDefaultSafeByType` لكل ساق ويتجاوز الساق بـ`if (safe != null)` بلا else عند غياب الخزنة: يتغيّر `payment_method` وتتحرك ساقٌ واحدة فيفارق الأستاذُ الخزائن. ولا يتحقق أن مجموع السيقان = `paid`، ولا صلاحية مستقلة، ولا سبب، ولا سجل في `field_audit_logs`.
- **الإصلاح:** إعادة كتابة الدالة: صلاحية `sales_invoice_correct_payment`، سبب إلزامي، مجموع السيقان = `paid`، لا `credit` مصدراً أو هدفاً، الخزنة الأصلية (من حركة بيع الفاتورة) ثم فرع المخزن ثم الافتراضية، وغيابها يرمي «لم يُصحَّح الدفع» ويُرجَّع كل شيء، وسجل رقابي بالسبب. مسار مضيف `PUT /api/sales/<id>/payment`.
- **الاختبار:** `test/scenarios/p3a_invoice_lock_and_payment_test.dart`، `test/integration/invoice_edit_policy_api_p3a_test.dart`.

## DEFECT-116: لا مسار `PUT /api/sales/<id>` على المضيف (S3 · HOST-NO-PUT-SALES-ROUTE)
- **الحالة:** موثَّق؛ لم يُنفَّذ تعديل عن بُعد (قرار الشركة و-2 يمنعه أصلاً).
- **الأثر:** `ServerProxy.updateSalesInvoice` (استدعاء `OfflineSyncWorker` لعملية `sales/update`) كان يصطدم بـ404 دون معالجة صريحة. أُضيف المسار: تحت `locked` يردّ 409 `invoice_locked` برسالة عربية (فشل دائم في الصندوق الصادر)، وتحت `open` يردّ 404 «غير مدعوم» كما كان فعلياً.

## DEFECT-118: رفض مرتجع M1 لخصم الفاتورة (S2 · M1-RETURN-INVOICE-DISCOUNT-CAP)
- **الحالة:** مُصلح (الحارس `returnValueCapViolations` لم يُمَس ولم يُضعَّف).
- **السبب:** `_m1PosReturn` كان يحسب `total = Σ(line.total × qty / line.quantity)` دون توزيع خصم/إجمالي رأس الفاتورة، فيُرجع الهاتف `1000.000` بدل `900.000` (والنصف `500` بدل `450`) على فاتورة 10×100 بخصم رأس 100؛ ويحفظ المعالج `total` و`paid` كما وصلا فيُصرف ويُقيَّد أكثر مما دفع العميل (قبل حارس DEFECT-117 كان يُقبل صامتاً، وبعده يُرفض 403). وكان خصم السطر يُنسخ كاملاً للمرتجع الجزئي.
- **الإصلاح:** `api_routes_m1_pos_returns.dart` يستدعي `calculateReturnRefundTotal` نفسها (`lib/domain/models/return_refund_calculator.dart`، دالة نقية يستعملها سطح المكتب) بسطور الأصل وإجمالي الأصل ورسم التوصيل وتقريب `AppConstants.decimalPlaces`؛ `discount` و`paid` يُشتقان من الناتج؛ خصم السطر يُنسب بـ`qty/line.quantity`. لا نسخة ثانية للمنطق. استيراد واحد في `api_handler.dart`. لا تُسنَد فروق التقريب لآخر مرتجع: الحاسبة نفسها لا تفعل (≤0.001 لكل مرتجع، ضمن تسامح الحارس 0.01).
- **الاختبار:** `test/integration/return_value_cap_real_payload_test.dart` (11 حالة عبر `POST /api/m1/pos/returns`: خصم سطر، جزئي+باقٍ، خصم رأس مبلغاً، ضريبة شاملة/غير شاملة، نسبة 10%، تجاوز 403، آجل مع رصيد العميل، قيد وخزنة ومخزون).
- **الأثر على بيانات قائمة:** نعم محتمل — مرتجعات M1 السابقة لفواتير بخصم رأس (وقبل تفعيل الحارس) أرجعت `total`/`paid` أعلى بمقدار حصة الخصم، وقيدها المرحَّل (`journal_entries` من نوع `sales_return`) وحركة الخزنة بالقيمة الزائدة. لا ترحيل تصحيحياً كُتب. استعلام قراءة فقط مقترح (كشف مجاميع مرتجعات تفوق الأصل أو تفوق التوقع):
  ```sql
  SELECT o.id AS original_id, o.invoice_number, o.total AS original_total,
         SUM(r.total) AS returned_total, SUM(r.total) - o.total AS excess
  FROM sales_invoices o
  JOIN sales_invoices r ON r.sale_type='return' AND r.is_deleted=0
       AND r.notes LIKE 'Return for invoice #' || o.id || '%'
  WHERE o.sale_type <> 'return' AND o.discount > 0
  GROUP BY o.id HAVING SUM(r.total) > o.total + 0.01;
  ```
  يكشف الفائض الكلي فقط؛ المرتجع الجزئي المبالَغ فيه الذي لم يتجاوز الأصل لا يظهر به: قارن مجموع `r.total` لكل مرتجع بـ`o.total × (Σ qty المرتجعة / Σ qty الأصلية)` على فواتير `o.discount > 0`، وقارن بـ`journal_entry_lines` (`reference_type='sales_return'`) و`safe_transactions` للتسوية يدوياً.

## DEFECT-117: غياب سقف قيمة المردود (S3 · RETURN-VALUE-CAP-MISSING)
- **الحالة:** مُصلَح آلياً (P3-أ).
- **السبب:** `evaluateReturnAgainstOriginal` يسقّف الكمية والسعر فقط؛ مستندات المردود تُجمَّع بـ`total` من الجسم بلا سقف على المتبقي من قيمة الفاتورة.
- **الإصلاح:** `returnValueCapViolations` (غير قابل للتجاوز بصلاحية) في `server_return_exchange_guard.dart`: `total` المردود الجديد ≤ `total` الأصل − مجموع مستندات المردود المرتبطة. المردود المستقل (بلا مستند) يبقى مسقّفاً بالكمية والسعر الأصلي.
- **الاختبار:** `test/integration/invoice_edit_policy_api_p3a_test.dart` (مردود 0.6 ثم 0.4 بقيمة 60 مرفوض 403 ثم 40 مقبول).

## DEFECT-119: «مدير مالي» بعد م-3 وحوار «إضافة مستخدم» (S3 · M3-FINANCE-MANAGER-DIALOG-NO-ROWS)
- **الحالة:** **مُصلَح (P3-ب2)** — بانتظار مراجعة القائد. الإصلاح: `fullBranchAccessRoleNames = {'مدير النظام'}` (`lib/domain/models/branch_assignment_scope.dart:~112`) فيُجبَر المدير المالي في حوار الإضافة على اختيار فرع أو أكثر (`branchAssignmentBlocker` يرفض «كل الفروع» له برسالة «لهذا الدور اختر فرع محدد…») ومدير النظام يقدر «كل الفروع». حُدِّث الحارسان: `test/unit/branch_assignment_blocker_test.dart` (ثابت المجموعة = مدير النظام وحده + مدير مالي بلا فروع/«كل الفروع» يُمنَع وبفرعين يُنشأ + مدير النظام يقدر «كل الفروع») و`test/static/settings_panels_test.dart` (يتحقق الآن أن سطر تعريف الثابت لا يضم «مدير مالي» وأن الشاشة ما زالت تستعمل الثابت). (السابق: كان مفتوحاً «لأن اختباراً قائماً يثبّته».)
- **الأثر:** م-3 (P3-ب1) حذف `مدير مالي` من `UserDao.isFullBranchAccessUser`، لكن `lib/domain/models/branch_assignment_scope.dart:109` (`fullBranchAccessRoleNames`) ما زال يضمّه فحوار الإضافة (`add_user_dialog.dart:141,380,533`) يعرض «كل الفروع (مدير / إدارة)» للمدير المالي ولا يكتب صفوف `user_branch_access` له. النتيجة: مدير مالي جديد من الحوار يفشل مغلقاً (بلا فروع) حتى تُربط له فروع يدوياً. المدير المالي القائم لا يتأثر (الترحيل `linkFinanceManagersToBranches` ربطه بفروعه)، والقاعدة الجديدة (onCreate) لا تبذر مديراً مالياً (يُبذر `admin`/مدير النظام فقط).
- **المقترح:** حذف `مدير مالي` من الثابت وتحديث اختباره، أو جعل الحوار يكتب صفوف كل الفروع للمدير المالي.
- **ملاحظة ذات صلة:** `getWarehouseScopeForUser` أُبقي فيه المدير المالي بلا حصر مخازن (م-3 للفروع فقط، أ-10 لم يذكر المخازن)؛ `getUserAccessibleWarehouseIds` لم يُمَس.

## DEFECT-120: لا فحص تصعيد ذاتي على مسارات المستخدمين والأدوار (S2 · SELF-ESCALATION-USERS-ROLES-ROUTES)
- **الحالة:** مُصلَح آلياً (P3-ب1) — بانتظار مراجعة القائد.
- **السبب:** `setRolePermissions` و`putUser` و`postUser` تفحص `rolesManage`/`usersManage` فقط؛ لا شيء يمنع منح النفس أو منح ما لا يملكه الفاعل.
- **الإصلاح:** دالة نقية `assertNoSelfEscalation/checkNoSelfEscalation` (`lib/core/permissions/permission_self_escalation_guard.dart`) تربطها `ApiSelfEscalationGuard` بالمسارات الثلاثة: (أ) لا يعدّل الفاعل مجموعته هو (العامة أو مجموعة أي فرع)، (ب) لا يمنح كوداً لا يملكه في فرع الطلب. مدير النظام والمستخدم 1 مستثنيان. تنبيه سلوكي: يسري على أي غير مدير يحمل `rolesManage`/`usersManage` أياً كانت صفوفه الفردية (طلب البند 7 صريح).
- **الاختبار:** `test/unit/api_branch_permission_test.dart` (مجموعة «منع التصعيد الذاتي»).

## DEFECT-121: مجموعة الفرع (`user_branch_access.role_id`) لا تصل العملاء بالمزامنة (S3 · USER-BRANCH-ACCESS-ROLE-NOT-SYNCED)
- **الحالة:** **مُصلَح (P3-ج2)** — بانتظار مراجعة القائد. الإصلاح: `GET /api/user-branch-access` يحمل `roleName` و`roleGlobalId` (`api_get_catalog.dart`)، و`UserBranchAccessSyncStrategy` تحوّلهما إلى معرّف الدور **المحلي** (gid ثم الاسم، كما `role_permissions`)؛ وصفٌ لا يُحلّ محلياً يُتخطّى (يبقى صفّ الوصول ولا يُمسح ما عند العميل)، وحقلان غائبان (مضيف قديم) يبقيان المحلي، وحقلان فارغان يمسحان المجموعة (الدور العام). الاختبار: `test/unit/user_branch_access_role_sync_test.dart` (001 مضيف بمجموعة فرع تختلف عن العامة ⇒ العميل يحسب `userHasPermission` نفسها؛ 002 دور غائب محلياً ⇒ بلا انهيار؛ 003 توافق المضيف القديم). وعميل 200 يتجاهل الحقلين (المفاتيح القديمة بحالها: مؤكَّد في 001).
- **كان:** مفتوح (P3-ب2) — بانتظار قرار القائد (هو «التابع 4» الباقي من تقرير P3-ب1 و§3-ج صف `role_id`).
- **الدليل:** `GET /api/user-branch-access` (`lib/services/api/routes/api_get_catalog.dart:202-230`) يعيد `userId/branchId/branchGlobalId` فقط، و`UserBranchAccessSyncStrategy` (`lib/services/sync/strategies/user_branch_access_sync_strategy.dart`) لا يقرأ ولا يكتب `roleId`. فمجموعة الفرع التي يضبطها مسار `PUT /api/user-branch-access/<user>/<branch>/role` تبقى على المضيف.
- **الأثر:** على عميل الشبكة يحسب `currentUserPermissionsProvider` (قاعدة محلية) الصلاحية بلا مجموعة الفرع؛ والمضيف هو الحكَم عند أي كتابة، وشاشة «الفروع والصلاحيات» على العميل تقرأ المجموعات من المضيف مباشرة فلا تتأثر. المنح الفردية (`user_branch_permissions`) تُزامَن أصلاً (دلتا).
- **المقترح:** إضافة `roleName` (أو `roleGlobalId`) لحمولة اللقطة وتحويله لمعرّف محلي في الاستراتيجية (يُتخطى ما لا يُحلّ)، مع اختبار مزامنة.

## DEFECT-122: مرتجع صنف غير متتبَّع المخزون لا يظهر في المطلوب (S3 · UNTRACKED-PRODUCT-RETURN-INVISIBLE-TO-CAPS)
- **الدليل:** `test/unit/delivery_note_service_test.dart` حالة 019: بيع 10 لصنف `track_inventory=0` ثم مرتجع 4 ناجح، و`getReturnedQuantitiesForInvoice` لا يعيد الصنف فيُقبل إذنٌ بـ7.
- **الأثر:** إذن تسليم يتجاوز الفعلي؛ ونفس المصدر يحكم سقف المرتجع القائم.
- **المقترح:** قراءة المرتجع من أسطر مستندات المرتجع المرتبطة لا من الحركات (قرار القائد).

## DEFECT-123: الفاتورة بلا ختم مندوب (S3 · INVOICE-HAS-NO-REP-STAMP)
- **الدليل:** `lib/data/database/tables/sales_purchase_tables.dart` (`SalesInvoices` بلا `repEmployeeId`) مقابل §2-أ.
- **المقترح:** إضافة العمود (تغيير مخطط لاحق) أو اعتماد الاشتقاق من طلب البيع.

## DEFECT-159: ترتيب الأقفال معكوس بين سند الاسترداد وسندات الخزنة العادية (S3 · VOUCHER-LOCK-ORDER-SAFE-THEN-PARTY)
- **الدليل:** `treasury_voucher_dao.dart` — `createPaymentVoucher` ينفّذ `adjustSafeBalance` (`UPDATE safes …`) ثم `adjustPartyBalance` (`UPDATE parties …`)؛ ومثله `createReceiptVoucher`. وسند الاسترداد (`customer_refund_service.dart`) يقفل صفَّ الطرف `FOR UPDATE` أولاً ثم يصل إلى الخزنة.
- **الأثر:** سند قبضٍ وسند استردادٍ متزامنان على الخزنة نفسها والعميل نفسه قد يتبادلان الانتظار؛ PostgreSQL تكشف الدورة (`40P01`) وتُجهض إحداهما — لا تعليق، لكن فشلٌ عشوائيٌّ لسندٍ سليم. (قيس في اختبار PG: جمود=0 لاسترداداتٍ متوازية فقط؛ لم يُقَس المزيج.)
- **المقترح:** توحيد الترتيب (الطرف ثم الخزنة) في مسارات السندات العادية، أو أخذ قفل الطرف مبكراً فيها. لم يُنفَّذ: يمسّ مسار كل السندات.

## DEFECT-160: سند «التحويل المحاسبي» يطرح رصيد العميل في الصرف (S2 · ACCOUNT-TRANSFER-VOUCHER-SUBTRACTS-CUSTOMER-BALANCE)
- **الدليل:** `lib/data/database/daos/voucher_account_transfer_dao.dart:171-174` — `adjustPartyBalance(partyId, -(amount + discount))` لكلا الاتجاهين وكلا النوعين. مقابلُه `treasury_voucher_dao.dart` `createPaymentVoucher` (`(isCustomer && !isSupplier) ? +… : −…`) بعد إصلاح DEFECT اتجاه الصرف.
- **الأثر:** سند صرف تحويلي لعميل دائن 500 بمبلغ 500 يجعل رصيده −1000 بدل 0 (يضاعف الدائن). م7 (المحاسب): «إصلاح اتجاه التحويل حسب طبيعة الحركة». **قرار:** لم يُصلَح هنا — يحتاج تحديد طبيعة الحركة لكل (قبض/صرف × عميل/مورد/مزدوج) واعتماداً، ويمسّ مساراً لم تُغطِّه الموجة.

## DEFECT-161: حذف سند الخزنة لا يعكس رصيد الطرف (S2 · DELETE-VOUCHER-DOES-NOT-REVERSE-PARTY-BALANCE)
- **الدليل:** `lib/data/database/daos/treasury_reports_dao.dart:331-447` (`deleteExpenseTransaction`): `adjustSafeBalance` + `reverseAutoPostedJournalEntriesFor` + soft delete، **بلا** `adjustPartyBalance`. والمسار يُستدعى من `DELETE /api/expenses/<id>` (`api_data_expenses.dart:179`) ويقبل أي معرّف.
- **الأثر:** بعد الحذف الخزنةُ والقيدُ يعودان وبقاءُ رصيد الطرف مغيَّراً ⇒ افتراق `parties.balance` عن الأستاذ. في سند الاسترداد تحديداً: النقد يعود للخزنة ويبقى دائنُ العميل مُسقَطاً (ضياع حقّ العميل). م7: «عكس السند المرحّل بقيد مرتبط بدلاً من حذفه».
- **ما صُغّر في هذه الموجة (آمن وصغير):** `deleteExpenseTransaction` يرفض حذف سند فئة `customer_refund` برسالة عربية (اختبار `customer_refund_voucher_test.dart`). **غير مُصلَح:** الحالة العامة لباقي فئات السندات (القرار: عكس بقيد مرتبط يلزمه اعتماد المحاسب).

## DEFECT-162: صرف نقدٍ لعميل بفئةٍ أخرى يتجاوز ضوابط الاسترداد (S3 · LEGACY-CLIENT-CUSTOMER-CASH-OUT-BYPASSES-REFUND-CAP)
- **الدليل:** `api_voucher_handler.dart` يفحص فقط حين `category == customer_refund`؛ `api_data_expenses.dart:129` و`TreasuryRepositoryImpl.createPaymentVoucher` يقبلان أي فئة بطرف. اختبار `customer_refund_host_test.dart` («عميلٌ قديم»): 800 بفئة `other` لعميل سقف استرداده 600 يمرّ.
- **الأثر:** من لا يملك `customer_refund` يستطيع إخراج نقد لعميل بفئةٍ عامة (وهو مقصودٌ في البند 5 لعدم كسر العملاء القدامى). **المقترح لموجة لاحقة:** رفض الصرف النقدي بطرف عميل خالص لأي فئة غير الاسترداد من عملاء ≥ 202، أو تحويل تلقائي للفئة.

## DEFECT-163: `reissueToParty` يقيّد قيد التظهير على العميل الأصلي لا المورد المظهَّر له (S2 · REISSUE-ENDORSEMENT-JE-ON-ORIGINAL-PARTY) — أُصلح في P-0
- **الدليل:** `commercial_papers_dao.dart` `reissueToParty`: يكتب `endorsedToPartyId` ثم يمرر نسخة الورقة المقروءة قبل الكتابة إلى `_autoPostPaperStatusChange` فيُحلّ الطرف من `paper.partyId`. (عيب FA-34 نفسه الذي أُصلح في `changePaperStatus`.) اختبار `commercial_paper_p0_cheques_test.dart` «د»: ورقة 300 من العميل أُعيد إصدارها للمورد: أستاذ المورد 0 بدل 300 (فرق 300) وسطرا القيد على حساب العميل (193) لا المورد (194).
- **الأثر:** تظهير شيك 300 يُدين العميل الأصلي (أستاذه −300 ← 0) ولا تتحرك ذمة المورد. رد المحاسب 28-11 م10: «التظهير: مدين المورد».
- **الإصلاح:** نسخ `endorsedToPartyId` إلى الورقة الممرَّرة. **غير مُصلَح:** `parties.balance` للمورد لا يتحرك بالتظهير (لا حالة `endorsed` في `_cpApplyBalanceSideEffects`)، ولا حساب «صندوق الشيكات» (CH-1).

## DEFECT-164: انتقال `endorsed → cashed/collected` يُدخل نقدنا ويتجاوز «تحصيل المورد تحديث حالة فقط» (S3 · ENDORSED-COLLECT-POSTS-CASH) — أُزيل في P-0
- **الدليل:** خريطة الانتقالات في `commercial_papers_dao.dart` كانت تسمح `endorsed ← deposited/deposited_for_collection/cashed/collected/cancelled`، وفرع `collected/cashed` يقيّد مدين نقد/دائن أوراق القبض ويحرّك خزنة النقد. لا زر ولا مستدعٍ في الواجهة ينتجه (grep).
- **الأثر:** استدعاء مباشر (API قديم) يُدخل نقداً للصندوق عن شيك ظهِّر لمورد، خلافاً لـم10 («تحصيل المورد تحديث حالة فقط بلا حركة نقدية»).
- **الإصلاح:** `endorsed` ← `bounced` فقط. «تأكيد تحصيل المورد» غير مبني بعد (CH-1).

## DEFECT-165: مرتجع المبيعات بكليك بلا ساق قيد لكليك فيُرفض المرتجع كله (S2 · SALES-RETURN-MISSING-CLICK-LEG) — أُصلح في P-0
- **الدليل:** `sales_return_click_leg_p0_test.dart`: بيع بكليك 300 ثم مرتجع كامل يفشل بـ`accounting_post_failed: المدين (480.0) لا يساوي الدائن (180.0)`؛ والمختلط نقد 120 + كليك 175: مدين 472 ودائن 297. المواضع: `sales_mutations_dao.dart` (حساب cash/bank فقط)، و`sales_return_leg_posting.dart:56-62`، و`autoPostSalesReturn`، و`failed_autopost_retry._repostQuickReturn`.
- **الأثر:** لا يمكن إرجاع فاتورة مدفوعة بكليك (كلياً أو الشق الكليكي من مختلطة).
- **الإصلاح:** معامل `clickRefund` وساق دائنة على حساب خزنة كليك. **غير مُصلَح:** `created_return_loyalty.dart:97-100` يكتب مبلغ كليك في `bank_paid` لصف المرتجع (وصمٌ خاطئ للقناة قد يؤثر في مجاميع الوردية) — يُعاد مع PP-1.

## DEFECT-166: رفض 409 على `commercial_papers` يبقى معلّقاً للمراجعة في حلقة إعادة محاولة (S3 · FINANCIAL-409-RETRIES-FOREVER) — أُصلح للشيك المُلغى فقط في P-0
- **الدليل:** `offline_sync_worker_drain.dart:255-298`: أي نص يحوي «409» يُطوى إلى «نجاح» أو (للجداول المالية `kFinancialSyncTables`) يُكتب في `sync_conflict_log` ثم `continue` بلا تعليم الصف فيُعاد كل دورة، ما لم يكن في `isTerminalBusinessConflict`.
- **الأثر:** أي رفض 409 جديد من مضيف على جدول مالي يتكرر بلا نهاية. أُضيف رمز `cheque_cancel_not_allowed` فقط؛ **غير مُصلَح** عاماً (قد يمس رفوضاً أخرى).

## DEFECT-167: زر «حافظة» من الشيك المرتد كان يفشل دائماً (S4 · BOUNCED-TO-PORTFOLIO-BUTTON-DEAD) — أُخفي في P-0
- **الدليل:** `commercial_papers_screen.dart` (قسم `bounced`) يعرض الزر، والخريطة (`commercial_papers_dao.dart`) لا تسمح `bounced → in_portfolio` فيُرمى `StateError` للمستخدم. لا قيد ولا رصيد (اختبار `commercial_paper_p0_cheques_test.dart` «ج»).
- **الإصلاح:** أُخفي الزر حتى CH-1 (إعادة الشيك المرتد للصندوق «مع القيد المناسب» — رد المحاسب 29-11 س-ج2).
## DEFECT-168: دفع الطاولة المختلط يُسقط مبلغ كليك (S2 · TABLE-MIXED-PAYMENT-DROPS-CLICK) — أُصلح في P-1
- **الدليل:** `table_pos_operations.dart:~422-431` استدعاء `processPayment` بـ`cashAmount`/`bankAmount` دون `clickAmount`؛ اختبار `table_mixed_click_leg_test.dart` (نقد 100 + بطاقة 50 + كليك 25 على 175).
- **الأثر:** مبلغ كليك في دفع الطاولة لا يُقيَّد (مدفوع الفاتورة أقل من الإجمالي أو يضيع الشق).
- **الإصلاح:** تمرير `clickAmount: result.clickAmount`. لا اختبار شاشة فعلي بعد.

## DEFECT-169: حجز دفعة الطاولة بلا قفل يسمح بدفعتين معلّقتين من اتصالين (S2 · TABLE-PAYMENT-RESERVE-NO-LOCK) — أُصلح على PG فقط في P-1
- **الدليل:** `table_session_service.dart` `_reserve`؛ اختبار `table_payment_reserve_concurrency_pg_test.dart` باتصالين: قبل `pending=2 paid=100.0`، بعد `pending=1` ويُرفض الثاني.
- **الإصلاح:** `SELECT ... FOR UPDATE` على صف الطلب (PG). **غير مُصلَح:** الفهرس الفريد الجزئي `ux_top_pending` لم يُنشأ (يحتاج DDL خارج نطاق P-1)؛ ويبقى الاعتماد على القفل وحده.

## DEFECT-170: تحويل الخزنات على المضيف بلا قيد يومية (S2 · HOST-SAFE-TRANSFER-NO-JOURNAL) — أُصلح في P-1
- **الدليل:** `api_data_treasury.dart` `postSafeTransfer`: يكتب سطري `safe_transactions` ويحدّث الأرصدة؛ اختبار `p1_safe_transfer_journal_host_test.dart` فشل قبل الإصلاح (قيود التحويل: 0).
- **الإصلاح:** قيد متوازن (مدين الوجهة/دائن المصدر) بمعرّف حتمي من `globalId`، ويُرفض التحويل إن كان حساب أحد الخزنتين غير مربوط. لم يُنقل التحويل إلى «سند تحويل» (قرار الإدارة 30-11 س-5، موجة لاحقة).

## DEFECT-171: السحابة ترفض فاتورة مندوب صدرت دون اتصال بسبب تجاوز السقف (S3 · CLOUD-REJECTS-OFFLINE-REP-INVOICE-OVER-LIMIT) — أُصلح على السحابة فقط في P-1
- **الدليل:** `server/lib/src/service/sync_service.dart:~725` `credit_limit_exceeded`؛ قرار المحاسب ح-1 «لا يُرفض المستند المتأخر».
- **الإصلاح:** القبول مع `creditLimitExceeded` وسطر `audit_log`. **غير مُصلَح:** مسار المكتب (`CloudDocumentPoster` ← `enforceCreditLimit` بسياسة block) قد يرفضها فتبقى في طابور التعارض؛ يُعالج مع عمل السقف الائتماني (CL-1).

## DEFECT-172: مسح صندوق هاتف المندوب عند إلغاء الارتباط يُضيع مستندات لم تُرسل (S2 · REVOKED-DEVICE-WIPES-UNSENT-OUTBOX) — أُصلح في P-1
- **الدليل:** `mobile/lib/state/app_controller.dart` (`device_revoked` كان يمسح الصندوق)؛ اختبارات `mobile/test/sync_test.dart` و`server/test/p1_revoked_device_test.dart`.
- **الإصلاح:** لا مسح قبل قبول كل المستندات؛ يُمنع إنشاء مستند جديد؛ السحابة تقبل `push` وحده من جهاز ملغى مع سجل `revoked_device_push`. **غير مُصلَح:** إشعار الإدارة شاشة/تنبيه (يُكتفى بسجل التدقيق)، ومحضر تسوية الجهاز المفقود (بانتظار موجة LD-1).

## DEFECT-173: تحصيل المندوب ومصروفه يُقيَّدان بتاريخ الوصول لا الإصدار (S3 · REP-COLLECTION-EXPENSE-ARRIVAL-DATE) — أُصلح في P-1
- **الدليل:** `treasury_voucher_dao.dart` و`cloud_document_poster.dart`/`cloud_expense_poster.dart`؛ اختبار `p1_rep_issue_date_test.dart` (تحصيل 125.500 ومصروف 12.500 صدرا قبل 40 يوماً).
- **الإصلاح:** معامل `issueDate` يُفحص بـ`validateFinancialPeriod` ويُكتب في السند والقيد؛ فترة الإصدار المقفلة ⇒ يبقى المستند في طابور التعارض بحمولته وسبب `period_closed` (جسر حتى LD-1). **لم يُتحقق:** أن الهاتف يمرّر وقت الإصدار الأصلي لا وقت الرفع.

## DEFECT-174: `reverseSalaryPayment` القديمة تحذف صف الصرف فعلياً (S3 · LEGACY-PAYROLL-HARD-DELETE) — أُصلح في P-1
- **الدليل:** `hr_extensions.dart:~470-492`؛ اختبار `p1_salary_payment_reversal_keeps_row_test.dart`.
- **الإصلاح:** يبقى الصف موسوماً `#reversed-<id>` وقيد العكس كما كان، والعكس مرتين مرفوض. الشاشة القديمة مخفية أصلاً لعلامة PicPos فقط (قرار علامة).

## DEFECT-175: مدير النظام يملك `customer_refund` ضمنياً (S3 · ADMIN-IMPLICIT-CUSTOMER-REFUND) — أُصلح في P-1
- **الدليل:** `role_grant_matrix_v201.dart:30` ومدير النظام يتجاوز كل فحص إلا `criticalFinancialOps`؛ اختبار `p1_customer_refund_admin_test.dart`.
- **الإصلاح:** أُضيفت الصلاحية إلى `criticalFinancialOps` وسُحبت من منح مدير النظام، وسحب مرة واحدة من القواعد القائمة بختم في `settings` (`p1_customer_refund_admin_revoked`).

## DEFECT-176: `updateSaleType` يغيّر نوع البيع لفاتورة صادرة بلا أي حارس، و`invoice_edit_policy=open` يفتح تعديل الصادرة (S2 · ISSUED-INVOICE-EDITABLE) — أُصلح في P-1
- **الدليل:** `sales_repository_impl.dart:~613` (خطأ مبتلَع في دفع الطاولة)؛ `invoice_edit_policy.dart`؛ اختبار `p1_issued_invoice_lock_test.dart`.
- **الإصلاح:** `updateSaleType` يرفض غير `draft`؛ نوع البيع يُحدَّد عند الإنشاء؛ السياسة مقفلة دائماً (القيمة `open` المخزَّنة مُتجاهَلة) مع راية اختبار فقط (`debugHonorOpenValue`). **لم يُتحقق:** زر تصحيح طريقة الدفع في شاشة A4.

## DEFECT-177: `online_login_lifecycle_test` يفشل متقطعاً تحت الجولة الكاملة (S4 · FLAKY-LOGIN-REPLAY-HOST-UNREACHABLE)
- **الدليل:** جولة `picpos` 30-11-2026 17:00-18:54: «temporary password: changed on the host from the device the same change replayed (lost answer) is idempotent» ⇒ `تغيير كلمة المرور يتطلب اتصالًا بالنظام الرئيسي` (حالة `unreachable`)؛ ينجح وحده 19/19 وفي الجولة الخضراء السابقة.
- **الحالة:** مفتوح؛ لا صلة ظاهرة بـP-1. يُحقَّق كعيب مستقل.

## DEFECT-178: إقفال الفترة المحاسبية بلا تسلسل وإعادة الفتح بلا تسلسل عكسي (S2 · PERIOD-CLOSE-NOT-SEQUENTIAL) — أُصلح في ت-2
- **الدليل:** `accounting_fiscal_dao.dart` `closeAccountingPeriod` لا يفحص إلا الصلاحية وأن السنة غير مقفلة؛ `reopenAccountingPeriod` لا يفحص وجود فترة لاحقة مقفلة؛ `closeFiscalYear` لا يفحص السنة الأسبق. قرار المحاسب 30-11-2026 س-4.
- **الإصلاح:** `periodChangeBlockReason` و`assertPeriodChangeAllowed` و`assertFiscalYearCloseAllowed` في `accounting_fiscal_dao.dart` (قاعدة واحدة)، مع استثناء الفترات/السنوات الافتتاحية الفارغة السابقة لأول نشاط، وتسجيل الرفض في `activity_logs` (`period_close_blocked`/`period_reopen_blocked`). اختبار `period_closing_sequence_test.dart`. التفاصيل: `closing_sequence_report.md`.

## DEFECT-179: `reopenAccountingPeriodWithAudit` لا يفحص السنة المقفلة ولا التسلسل (S3 · REOPEN-AUDIT-PATH-BYPASS) — أُصلح في ت-2
- **الدليل:** `accounting_dao_reads.dart` ~1083؛ كان يفتح فترة في سنة مقفلة وفترة تسبق فترة مقفلة (الدالة الأخرى ترفض الأولى). الواجهة لا تستدعيه (لا نداء في lib/ خارج الاختبارات).
- **الإصلاح:** يستدعي `assertPeriodChangeAllowed` نفسها بعد فحص الصلاحية.

## DEFECT-180: `accounting_e2e_suite.dart` AC8 «reopening a period allows new entries again» يفشل بـ`permission_denied:modify_closed_period` (S4 · AC8-REOPEN-NO-PERMISSION)
- **الدليل:** الاختبار يستدعي `reopenAccountingPeriod` بمستخدم بلا `modify_closed_period` (DEFECT-026 جعل الصلاحية مفروضة في الطبقة)؛ سابق لـت-2 (الفشل في سطر إعادة الفتح لا في الإقفال). الملف لا ينتهي بـ`_test.dart` فلا تلتقطه الجولة الكاملة.
- **الحالة:** مفتوح؛ لم يُلمس (خارج النطاق). عُدِّل في ت-2 ترتيب الإقفال فقط (كانون الثاني وشباط قبل آذار).

## DEFECT-181: تعديل فاتورة شراء يُسعِّر حركة العكس بالمتوسط اللحظي فيفتح فجوة بين دفتر الحركات والأستاذ، حتى عند إعادة الحفظ بلا أي تغيير (S2 · PURCHASE-EDIT-REVERSAL-COST)
- **الدليل:** `purchase_update_dao.dart:144-166` (`adjustStock(-qty)` بلا `unitCost`) و`inventory_dao.dart:276` (`unitCost ?? product.costPrice`). المقيس في `test/integration/cost_t0_baseline_test.dart`: ت0-4 شراءان 100×10 و100×14 ثم تعديل الأول إلى 12: دفتر الحركات 2,200 مقابل أستاذ 2,600 (فجوة −400)؛ ت0-6 **إعادة حفظ الفاتورة الأولى بلا أي تغيير**: الدفتر 2,400 ← 2,000 والأستاذ 2,400 ثابت (فجوة −400؛ الوثيقة توقّعت «لا أثر»).
- **الحالة:** مفتوح؛ لم يُصلَح (W-1 تجميد سلوك). اختبارا التجميد ملزمان، واختبارا المواصفة متخطّيان بـ`skip: 'ت-1: ...'`.

## DEFECT-182: `getInventoryGlReconciliation().delta` أعمى لفجوة دفتر الحركات عن الأستاذ (S3 · RECON-BLIND-TO-MOVEMENT-BOOK)
- **الدليل:** `accounting_reports_dao.dart:1742` تحسب `reportValue = Σ(current_stock × cost_price)` لا `Σ(quantity × unit_cost)` من `stock_movements`. في ت0-4 `delta = 0.000` بينما الفجوة الفعلية −400؛ وفي ت0-6 `delta = 0` والفجوة −400. الوثيقة (د-2) افترضت أن الدالة تقيس هذا الانحراف.
- **الحالة:** مُصلَح (الدفعة ب-4: إضافة حقول `movementBookValue` و`movementVsGlDeltaMinor` و`unmeasurableMovementTypes` إلى `InventoryGlReconciliation` وإدخالها في `isBalanced`؛ `delta` القديم لم يتغيّر فيبقى ت0-4 وت0-6 صالحَين؛ انظر `rounding_fix_b4_report.md`). المنفِّذ: Avalon.

## DEFECT-183: تعديل فاتورة شراء لخامة استُهلكت بالتصنيع يُرحِّل قيد «تسوية تكلفة مخزون سالب» وهمياً إلى 5211 (S2 · PURCHASE-EDIT-PHANTOM-NEGATIVE-ADJUSTMENT)
- **الدليل:** ت0-9: خامة 100×20، تصنيع يستهلك 8، ثم تعديل سعرها إلى 30 (سالب مسموح): الرصيد بعد عكس الفاتورة −8 فيحسب `purchase_update_dao.dart:199-210,399-407,516-525` تسوية 8 × (30−20) = 80 على 5211 مع أن الخامة لم تُبَع سالبة؛ وتكلفة الخامة 30.8696 لا 30. (ت0-3 يُظهر القيد نفسه بمبلغ 40 بعد بيع حقيقي، وقد أغفلته الوثيقة.)
- **الحالة:** مفتوح؛ لم يُصلَح.

## DEFECT-184: بيع من رصيد سالب ثم شراء يُنتج تكلفة 14 لا 12 (PUR-04) فتختلف الكمية×التكلفة عن الأستاذ (S3 · NEGATIVE-STOCK-WAC-BLEND)
- **الدليل:** ت0-14: شراء 1×10، بيع 6 (رصيد −5)، شراء 10×12 ⇒ `cost_price = (−5·10 + 10·12)/5 = 14` (`inventory_dao.dart:701-703`؛ حارس النتيجة السالبة `:713` لا يتدخل لأن الناتج موجب). الأستاذ 60 (يطابق 5×12) لكن الكمية×التكلفة 70 ⇒ `delta = +10`. توقّعت الوثيقة «المتوسط = تكلفة الشراء». موثَّق سابقاً كاختبار PUR-04 المتخطّى في `d_purchases_cost_audit_test.dart` بلا رقم في السجل.
- **الحالة:** مفتوح؛ لم يُصلَح.

## DEFECT-185: دفتر الحركات غير حتمي تحت بيع متزامن مع تعديلين على PG (S3 · PG-CONCURRENT-EDIT-BOOK-NONDETERMINISTIC)
- **الدليل:** `test/integration_pg/cost_t0_concurrency_pg_test.dart` (ت0-16): ثلاث تشغيلات بالمدخلات نفسها: المخزون 180 والتكلفة 12.857143 والأستاذ 2,340 ثابتة، لكن دفتر الحركات 2,114.29 في الأول و2,314.29 في الثاني والثالث (ترتيب تسعير حركات العكس بالمتوسط اللحظي، `inventory_dao.dart:276`). لا تحديث مفقود للكمية.
- **الحالة:** مفتوح؛ لم يُصلَح. الوثيقة قالت «النتيجة النهائية حتمية».

## DEFECT-186: `POST /api/expenses` يرجع 500 حين يصل `/api/journals` بالقيد `je-pmt-<gid>` قبله (S3 · EXPENSES-JOURNALS-ORDER-500)
- **الدليل:** `test/security/older_client_201_voucher_header_compat_test.dart` (م3-ب، V-old): `[journals=200, expenses=500, safes=200]` والسجل `UNIQUE constraint failed: journal_entries.global_id` (`accounting_dao_writes.dart:516-537` بلا فحص مسبق للمعرّف). النتيجة النهائية متسقة (قيد 1 وصف خزنة 1) لكن طلب `/api/expenses` الأول يفشل ويبقى في الصندوق الصادر حتى إعادة الإرسال (تُعرَّف مكرَّرة). كانت الوثيقة (أ-3) «استنتجت، لم يُشغَّل»؛ تأكّد بالتشغيل.
- **الحالة:** مفتوح؛ لم يُصلَح.

## DEFECT-187: سحب قيد مضيف بمعرّف رقمي يصطدم بقيد عميل محلي يترك رأس القيد المحلي بلا أسطر (S3 · DELTAPULL-RENUMBER-HOLLOW-JE-HEADER)
- **الدليل:** في محاكاة V-new (م3-أ وم3-ب): بعد السحب تحمل قاعدة العميل رأسين، `#1:je-tv-...:lines=2` و`#1000000001:je-pmt-...:lines=0`؛ رأس القيد المحلي أُعيد ترقيمه (`renumberLocalRow`) ففقد أسطره، والميزان 50 لا 100 (`delta_pull_service.dart:1187-1203`).
- **الحالة:** مرصود بمحاكاة فقط؛ لم يُعزَل بتجربة مستقلة [لم أتحقق] أنه يقع خارج سيناريو V-new. لم يُصلَح.

## DEFECT-188: حارس التكافؤ لا يقرأ أجزاء (`part`) الأصل المفرد ولا يتتبّع استيراد `show`: كودٌ محروس فعلاً يظهر خارج رسم التوأم (S4 · PARITY-GUARD-PART-BLINDSPOT)
- **الدليل:** `test/structural/picpos_permission_parity_test.dart` (`_currentGaps` يمسح ملف الأصل وحده؛ و`_followedImports` لا يتبع الحافّة إلا إن ذكر المستورِد نوعاً معرَّفاً في المستورَد). قياس الدفعة B0 (سكربت خارج المستودع): `tables_merge` و`tables_print_bill` محروسان في `screens/tables/table_order_dialogs.dart` و`table_operations.dart` (جزءان من `tables_screen.dart`)، ويستعملهما فورك `TablesPicposScreen` عبر `TableActionsRunner` المستورَد بـ`show` من `tables_screen.dart` (النوع المُستورَد معرَّفٌ في الجزء لا في الملف)، فلا يدخل رسمُ الفورك ذلك الملفَّ ولا أجزاءه. النتيجة: كودان محروسان بلا ذكر في سطح التوأم المقيس ولا تسجيل في `picposParityGaps` ولا فجوة مُبلَّغ عنها (لأن نص الأصل المفرد لا يذكرهما). وللأصول المفردة الميتة أجزاءٌ تذكر 13 كوداً لا يراها الحارس (`pos_save`، `pos_weight_dialog`، `pos_work_order`، `products_add`، `offers_delete`، `offers_edit`، `sales_print`، `distribution_manage`، `manufacturing_manage`، `sales_return_delete`، `sales_return_print`، `purchases_return_edit`، `purchases_return_print`)؛ قيس أنها جميعاً مذكورة في سطح PicPos، فلا فجوة فيها اليوم.
- **الأثر:** لا ثغرة صلاحيات مرصودة (الحراسة تعمل في `TableActionsRunner` على المسار الحيّ)؛ العيب في الحارس: فجوة حقيقية مستقبلية في جزء `part` من أصل مفرد لن تُرصَد. يُعالَج بإعادة تصميم الحارس (B2/B3) على خط الأساس `test/structural/picpos_permission_baseline_test.dart` الذي يثبّت `_liveSharedGuards` للكودين.
- **الحالة:** مفتوح؛ لم يُصلَح (تجميد الخط الأساسي فقط في B0؛ الحارس لم يُعدَّل بقرار الدفعة).

## DEFECT-189: ثلاثة ملفات من قائمة الحذف B1 يستوردها ملفٌ محجوزٌ بقرار المالك، فحذفها يكسر التحليل (S4 · B1-HELD-IMPORTER)
- **الدليل:** `lib/presentation/shared_widgets/customer_picker/customer_picker_field.dart` (مدرج في `HELD_69.txt` سطر 51، وغير مدرج في قائمة B1 الأربعة عشر) يستورد `customer_picker_card.dart` و`customer_picker_results.dart` و`customer_picker_value.dart` (أسطر 15-17) ويستعمل أصنافها (`CustomerPickerCard` و`CustomerPickerResults` و`CustomerPickerValue`). الملفات الثلاثة `reachable=False` في الرسم لأن المستورِد نفسه غير مستعمل في التطبيق، لكن حذفها وإبقاء المحجوز يُنتج استيراداً يتيماً. وأخطر منه أن `test/widget/customer_picker_card_masking_test.dart` و`test/widget/customer_picker_field_test.dart` (16 حالة تحرس إخفاء بيانات العميل واختيار الضيف) تعتمد عليها وهي خضراء اليوم.
- **الأثر:** لم تُحذف الملفات الثلاثة في الدفعة B1 (حُذف 11 من 14). لا أثر على التطبيق.
- **الحالة:** مُغلق بحذف الأربعة: قرر المالك («نتابع بتوصيتك») فحُذفت الملفات الأربعة واختباراها في الدفعة B1b؛ انظر `.agents/qa/uralcash_wave3_b1b_report.md`. المنفِّذ: Avalon.

## DEFECT-190: المنح «المشروط بموافقة» (`grant_mode = conditional`) لا يُفرض على الخادم (ص-0 · PERM-COND-SERVER)
- **الدليل:** `lib/data/database/daos/permissions_dao.dart` `roleHasPermission` (سطر 117-131) يعدّ وجود صف `RolePermissions` منحاً دون النظر إلى `grantMode`، و`userHasPermission` (سطر 278) يعتمد عليه، و`ApiUserCtx.requirePermission` في `lib/services/api/api_user_context.dart` يستدعيه فقط؛ ومسار `X-Approval-Proof` لا يعمل إلا عند الإنكار. فدورٌ مُنح الصلاحية «بموافقة المدير» يستدعي مسار الكتابة مباشرة فيمرّ. أُثبت بالاختبار `test/unit/conditional_grant_server_enforcement_test.dart` على `POST /api/delivery-notes/<id>/confirm`: قبل الإصلاح فشلت 6 من 15 حالة (200 بدل 403).
- **الأثر:** تجاوز الموافقة المُدارة بالاستدعاء المباشر للـAPI لكل مسارات POST/PUT/PATCH/DELETE المحروسة بـ`requirePermission` (أكثر من 160 موضعاً).
- **الإصلاح (Avalon):** `lib/data/database/permission_grant_mode.dart` (`userGrantMode` و`userHasUnconditionalPermission`)، و`requirePermission` يعامل المشروط على طرائق الإجراء كأنه غير ممنوح ما لم يأتِ `X-Approval-Proof` صالح؛ وGET/HEAD/OPTIONS بلا تغيير (بوابة دخول). وكذلك `ApiUiCodeGuards.orAlsoAny` وموافق المستودع الذاتي `approverOf` وحارسا السعر/الخصم والمرتجع وتغيير `zero_cost_policy`. بلا تغيير في المخطط ولا رموز الصلاحيات ولا الواجهة.
- **الحالة:** مُصلَح (انظر `.agents/qa/permissions_p0_report.md` لما لم يُتحقق منه).

## DEFECT-191: فحوص صلاحية ثانوية داخل جسم المسار ما زالت تعدّ المنح المشروط ممنوحاً (ص-0 · PERM-COND-SECONDARY)
- **الدليل:** `lib/services/api/m1_wh/wh_desk_transfers.dart` `_need` (سطر 67-69: يُستدعى لـ`stockAdjustApprove` عند الموافقة)، و`wh_count_service.dart` `approveFromDesk` (سطر 248)، و`wh_count_desk.dart:22`، و`wh_receipts_inbox.dart:40`، و`routes/api_routes_m1_pos_holds.dart` (`_m1CanManageHolds` سطر 37 و`keepOldPrice` سطر 319 و522). كلها `userHasPermission` بلا معالجة المشروط.
- **الأثر:** حيث تكون صلاحية الفحص الثانوي غير صلاحية البوابة الأولى (مثل `stockAdjustApprove` داخل مسار محروس بـ`inventory_transfer`) يمرّ صاحب منح مشروط بلا موافقة. لم تُحوَّل لأن تحويلها المباشر يمنع مستخدماً مشروطاً من مسار لا يحمل بعد مسار إثبات (لا ترويسة إثبات على مسارات سطح المكتب)، وهذا قرار منتج.
- **الحالة:** مفتوح؛ يلزم قرار المالك: مسار إثبات لسطح المكتب أم رفض صريح. المنفِّذ: Avalon.

## DEFECT-192: تباين بين الواجهة والخادم لمدير النظام على صلاحية غير حرجة بصف مشروط (ص-0 · PERM-COND-ADMIN-DIVERGE)
- **الدليل:** `PermissionsDao.getUserPermissionCodes` (سطر 385-389) يضيف علامة `cond:<code>` لمدير النظام إن كان صف الكود المسنَد صراحةً مشروطاً، فتطلب الواجهة موافقة؛ بينما الخادم (`userGrantMode`) يبقي تجاوز مدير النظام لغير الحرج بقرار المالك «لا تغيّر سلوك مدير النظام». أما الحرجة (`criticalFinancialOps`) فالمشروط فيها يُفرض على الخادم.
- **الأثر:** لا ثغرة جديدة (التجاوز قائم قبل الإصلاح)، لكن المدير يُطلب منه الموافقة في الواجهة ولا يُطلب عند الاستدعاء المباشر.
- **الحالة:** مفتوح؛ يلزم قرار المالك. المنفِّذ: Avalon.

## DEFECT-193: حارس `checkPhoneDuplicate` الحيّ كان في اختبار المنتقي الميت فقط (S4 · B1B-GUARD-RELOCATED)
- **الدليل:** `test/widget/customer_picker_field_test.dart` (المحذوف) كان يحوي المجموعة `checkPhoneDuplicate` (4 حالات) على `lib/presentation/parties_picpos/dialogs/party_phone_dedupe.dart` وهو ملف حيّ يستدعيه `add_party_dialog_picpos.dart:198`، ولم يكن له أي اختبار آخر في `test/**`. حذف الاختبار كان سيُفقد الحماية.
- **الإصلاح:** نُقلت الحالات الأربع إلى `test/widget/party_phone_dedupe_test.dart` (جديد) قبل الحذف؛ تمر 4/4. أما إخفاء الرصيد/الحد الائتماني فحارسه الحيّ `credit_limit_ui_test.dart` («hidden without the figures permission (RPT-006)») على `PartyCreditLimitIndicator`، واختيار الضيف/العميل العابر حارسه `picpos_invoice_one_time_customer_test.dart`.
- **الحالة:** مُغلق. المنفِّذ: Avalon.

## DEFECT-194: ستة أكواد صلاحية صارت بلا أي إنفاذ بعد حذف ترويسة شاشة البيع القديمة (S3 · B2-SOLE-ENFORCEMENT-LOST)
- **الدليل:** `pos_keyboard` و`pos_table_bill` و`pos_table_select` و`pos_offers` و`pos_low_stock_alert` و`pos_notifications` كانت تُحرَس في `lib/presentation/pos/widgets/pos_header.dart` وحدَه (وفي `header/pos_notification_bell.dart` و`header/pos_low_stock_indicator.dart`): قياس سكربت خارجي (`b2_codes.py`) على الشجرة قبل الحذف أعطى `REST: []` لكلٍّ منها. حُذفت الملفات في الدفعة B2 فنقلتها الدفعةُ إلى `PermissionEnforcementRegistry.knownUnenforced` (`permission_enforcement_registry.dart`) وشطبتها من `picposParityGaps` ومن شواهد الغياب في `picpos_permission_parity_test.dart`؛ واختبار `permission_enforcement_coverage_test` يمرّ.
- **الأثر:** الأكواد الستة ما زالت معروضة في شاشة الصلاحيات (`PermissionCodes.masterList`) وتُمنح بالبذور، ولا تؤثر في أي سلوك: لا زرّ مقابل لها في PicPos (العروض ولوحة المفاتيح والطاولات خارج شاشة PicPos الخفيفة، `picpos_pos_operations.dart:13-15`؛ والإشعاراتُ ونقصُ المخزون سطحُهما لوحة التحكم). لم تكن «محروسةً في التوأم» قط. ولا ثغرة: الشاشة القديمة كانت ميتة.
- **الحالة:** مفتوح؛ يلزم قرار المالك: إما تصنيفها `nonToggleable` أو حذفها من الفهرس (ع-3/B7)، أو أن تُبنى لها أسطح في PicPos لاحقاً. لا تغيير في رموز الصلاحيات. المنفِّذ: Avalon.

## DEFECT-195: مفاتيح «أزرار نقطة البيع» للواجهة الكلاسيكية بلا قارئ بعد حذف الشريط القديم (S4 · B2-CLASSIC-TOGGLES-ORPHAN)
- **الدليل:** `pos_button_visibility_coverage_test.dart`: بعد حذف `pos_header.dart` لم يبق في `lib/presentation/pos/` قارئٌ لمزوّدات `delivery` و`hold` (للواجهة classic) ولا لـ`offers` و`keyboard` (classic فقط: `pos_button_visibility.dart:255-266`). ما زالت شاشة الإعدادات (`PosButtonsVisibilitySection`) تعرضها للواجهة classic وتكتب مفاتيحها (`show_offers_button_pos` و`show_keyboard_button_pos` وأخواتها).
- **الأثر:** مفاتيح إعدادات لا تفعل شيئاً. حُصرت في الاختبار بإعفاءٍ مسمّى (`_classicReaderRetired`) يُلزم زواله إن عاد قارئ.
- **الحالة:** مفتوح؛ يُنظَّف مع سجل الأزرار في ع-3/B7. المنفِّذ: Avalon.

## DEFECT-196: حوار الوزن الحيّ لـPicPos لا يقبل الأرقام العربية ولا الفاصلة بخلاف نسخته القديمة المصلَّحة (S3 · B2-WEIGHT-PARSE)
- **الدليل:** `lib/presentation/pos/widgets/pos_payment_dialogs.dart:617` (`_WeightInputDialog`، المستعمل عبر `PosDialogs.showWeightInput` من `picpos_pos_product_entry.dart:59`) يقرأ الوزن بـ`double.tryParse`، بينما `lib/presentation/pos/dialogs/weight_input_dialog.dart:58` (غير مستعمل) يقرؤه بـ`NumberUtils.tryParseLocale` (إصلاح BUG-U14).
- **الأثر:** إدخال وزن بأرقام عربية أو بفاصلة عشرية يُقرأ 0 فلا يُضاف الصنف. أُخرج `weight_input_dialog.dart` من حذف B2 لذلك.
- **الحالة:** مُصلَح (2026-12-04): مدخلات الأرقام النصّية اليدوية في شاشة البيع الحيّة `lib/presentation/pos_picpos/**` (تعديل السطر F6 وخانتا الكمية والسعر في جدول السلة وحوار استرداد النقاط) تُحلَّل بـ`NumberUtils.tryParseLocale`، وحوار الوزن `_WeightInputDialog` (`pos_payment_dialogs.dart`) بنسخة مطابقة من قاعدتها (DEFECT-200). التقرير `.agents/qa/pos_numeric_input_fix_report.md`؛ الاختبارات `picpos_numeric_input_*_test.dart` و`picpos_weight_dialog_locale_test.dart`. المنفِّذ: Avalon.

## DEFECT-197: حقل «رقم طلب المنصة» لا واجهة له في PicPos (S4 · B2-PLATFORM-ORDER-NUMBER)
- **الدليل:** `lib/presentation/pos/widgets/cart_view.dart:257-277` وحدَه ينادي `CartController.setPlatformOrderNumber` (`cart_controller.dart:1105`)؛ لا ذكر لـ`platformOrderNumber` في `lib/presentation/pos_picpos/`، ومسار الدفع الحيّ يضبط الآجل لشركات التوصيل (`picpos_pos_checkout.dart:164-185`) دون هذا الرقم.
- **الأثر:** فاتورة منصة توصيل (طلبات/كريم/أشيائي) من PicPos لا تحمل رقم طلب المنصة. أُخرج `cart_view.dart` (وبإغلاقه `cart_totals_panel` و`total_row` و`cart_auto_scroll` و`cart_display_settings`) من حذف B2 لذلك.
- **الحالة:** مفتوح؛ يلزم قرار المالك: إضافة الحقل إلى PicPos أو قبول فقده، ثم يُحذف الملف. المنفِّذ: Avalon.

## DEFECT-198: قسم «الورديات المفتوحة على الفرع» بحارس `pos_shift_close` لكل وردية لا نظير له في PicPos (S4 · B2-OPEN-SHIFTS-SECTION)
- **الدليل:** `buildOpenShiftsSection` (في `shift_close_screen.dart` المحذوف) كان يعرض كل وردية مفتوحة باسم صاحبها ويلفّ زر إغلاقها بـ`PermissionGuard(posShiftClose)` ويعطّله لغير المدير على ورديات الآخرين (`test/widget/open_shifts_screen_test.dart` المحذوف، 5 حالات). نظيره في PicPos أقرب ما يكون: لوحة الورديات السابقة (`picpos_past_shifts_panel.dart:173-206`) وحوار الإغلاق القسري (`shift_recovery_dialog.dart`، بكود `pos_shift_force_close`)، ولا قسم بحارس لكل وردية.
- **الأثر:** لا تراجع في تطبيق قيد التشغيل (الشاشة القديمة ميتة)؛ لكن ما كان يحرسه الاختبار المحذوف لا نظير اختباري له في PicPos (النظير الجزئي: `picpos_close_permissions_test.dart` على `canCloseShiftCodes`).
- **الحالة:** مفتوح؛ لم يُكتب اختبار بديل لانعدام ودجت نظير. المنفِّذ: Avalon.

## DEFECT-199: حوار «تعديل السطر» (F6) يُتلف متحكّماته فور الإغلاق بينما ما زال يُرسَم في حركة الخروج (S4 · POS-LINE-EDIT-DISPOSE)
- **الدليل:** `lib/presentation/pos_picpos/screens/picpos_pos_cart_edit.dart` (`_showLineEditDialog`، السطور الأخيرة): `qtyCtl.dispose()` و`priceCtl.dispose()` و`discCtl.dispose()` تُنادى بعد عودة `await showDialog` مباشرةً. في اختبار ودجت يُرسَم إطارٌ واحد أو أكثر بعد «حفظ» فيسقط `A TextEditingController was used after being disposed` (من `_AnimatedState.didUpdateWidget`)، ثم تتشوّه الشجرة (أخطاء Shimmer ومؤقّت دوريّ لا يُفكّ). ظهر أثناء كتابة اختبارات DEFECT-196 (`test/helpers/picpos_line_edit_driver.dart` يتحاشى الإطارات بعد «حفظ»).
- **الأثر:** في النسخة المُصدَرة (release) التأكيدات معطَّلة فلا أثر مرئيّ مقاس؛ في التطوير والاختبار يسقط. لم يُقِس أحدٌ أثراً على جهاز حقيقي.
- **الحالة:** مفتوح؛ لم يُصلَح (خارج نطاق DEFECT-196). المنفِّذ: Avalon.

## DEFECT-200: حوار الوزن الحيّ ما زال يقرأ بـ`double.tryParse` لأنه في المجلد المجمَّد `lib/presentation/pos/**` (S3 · POS-WEIGHT-PARSE-FROZEN)
- **الدليل:** `lib/presentation/pos/widgets/pos_payment_dialogs.dart:617` (`_WeightInputDialog`، يستدعيه `PosDialogs.showWeightInput` من `picpos_pos_product_entry.dart:59`). وفي المجلد نفسه مواضع نصّ يدويّ أخرى تستعملها شاشة PicPos الحيّة عبر حوارات مشتركة بالفحص النصّي: `lib/presentation/pos/widgets/pos_dialogs.dart:157` (سعر) ومواضع في `payment_sheet.dart` و`cart_discount_dialog.dart` و`cart_item_tile.dart` (لم يُفحَص أيّها حيّ).
- **الأثر:** وزن بأرقام عربية-هندية أو بفاصلة عشرية يُقرأ 0 فلا يُضاف الصنف (كما وُصف في DEFECT-196).
- **الحالة:** مُصلَح للجزء الحيّ (2026-12-04) بإذن تعديل `pos_payment_dialogs.dart` وحده (ليس مجمَّداً): الوزن ومبالغ حوار الدفع النقدي/البطاقة/كليك ورسوم التوصيل في الملف تُقرأ بـ`_posTryParseLocale` (نسخة من قاعدة `NumberUtils.tryParseLocale`، لأن الملف `part` لا يقبل `import`، وإضافة import إلى `pos_dialogs.dart` خارج الإذن؛ وسقف 30KB يمنع التوسّع). **ما بقي دون لمس:** `pos_dialogs.dart:157` (سعر) و`payment_sheet.dart` و`cart_discount_dialog.dart` و`cart_item_tile.dart` (مجمَّد) و`pos_edit_invoice_dialog.dart` و`pos_expense_dialog.dart` و`pos_opening_balance_dialog.dart` وغيرها في `pos/**`: لم يُفحَص أيّها حيّ في PicPos. المنفِّذ: Avalon.

## DEFECT-201: حقل كمية المرتجع في نموذج المرتجعات المشترك يقرأ بـ`double.tryParse` (S4 · RETURN-QTY-PARSE)
- **الدليل:** `lib/presentation/picpos_shell/picpos_return_form_kit.dart:679` (`PicPosReturnQtyField._onText`): `double.tryParse(text.trim())`؛ يستعمله `sales_returns_picpos_screen.dart` و`purchase_returns_picpos_screen.dart` (شاشتا المرتجعات، لا المرتجع السريع داخل شاشة البيع).
- **الأثر:** كمية مرتجع بأرقام عربية-هندية أو بفاصلة تظهر «كمية غير صالحة». خارج مسار البيع الحيّ المطلوب في DEFECT-196، فلم يُغيَّر.
- **الحالة:** مفتوح؛ لم يُصلَح. المنفِّذ: Avalon.

## DEFECT-202: كود `dashboard_sales_today` صار بلا أي إنفاذ بعد حذف لوحة التحكم القديمة (S3 · B3-SOLE-ENFORCEMENT-LOST)
- **الدليل:** قياس السكربت `D:\qa\wave3_map\b3_codes.py` على الشجرة قبل الحذف: الكود يذكره `lib/presentation/screens/dashboard_screen.dart` وحدَه (`REST: []`). التوأم الحيّ `dashboard_picpos_screen.dart` لا يذكره. بعد حذف الملف في الدفعة B3 فشل اختباران حارسان عن قصد: `permission_enforcement_coverage_test` و`permission_audit_invariants_test` (الكود «بلا إنفاذ ولا تسجيل»)، فنُقل إلى `PermissionEnforcementRegistry.knownUnenforced` وثُبِّت في `permission_nontoggleable_registry_test`.
- **الأثر:** مفتاح صلاحية ما زال معروضاً في شاشة الصلاحيات (`PermissionCodes.masterList`) ويُمنح بالبذور ولا يؤثر في أي سلوك. لا ثغرة: اللوحة القديمة كانت ميتة، ولم يكن التوأم الحيّ يحرسه قبل الحذف أيضاً.
- **الحالة:** مفتوح؛ يلزم قرار المالك: تصنيفه `nonToggleable` أو حذفه من الفهرس (ع-3/B7) أو بناء سطح له في لوحة PicPos. لا تغيير في رموز الصلاحيات. المنفِّذ: Avalon.

## DEFECT-203: قفل الجلسة بعد الخمول وفكّه بكلمة المرور أو بطاقة المدير لا نظير له في PicPos (S4 · B3-SESSION-LOCK-UNLOCK)
- **الدليل:** `SessionTimeoutWrapper` (`lib/presentation/widgets/auth/session_timeout_wrapper.dart`، حُذف في B3؛ مسبوق بتعليق `lib/app_main_screen.dart:37` أنه متقاعد) كان يعرض شاشة قفل بعد مهلة الخمول ويفكّها بكلمة مرور المستخدم أو مدير، أو بسحب بطاقة مغناطيسية (كشف إدخال سريع `_msrMaxKeyInterval`). المسار الحيّ `InactivityDetector` (`lib/presentation/widgets/inactivity_detector.dart`، مركَّب في `shell/app_shell.dart:1266`) يعلّق السلة ثم يُخرج المستخدم (`_holdCartThenSignOut` ← `_signOut` ← `authProvider.logout()`).
- **الأثر:** لا قفل مؤقت يحفظ جلسة الكاشير مفتوحة خلف شاشة قفل؛ الخمول يعني تسجيل خروج. لا تراجع في تطبيق قيد التشغيل (الغلاف كان ميتاً).
- **الحالة:** مفتوح؛ بند في قائمة أعمال البيع السريع (قفل وفكّ بالبطاقة/المدير) لقرار المالك. المنفِّذ: Avalon.

## DEFECT-204: إدارة فئات المصروفات وحذف المصروف ومدى التاريخ ونطاق الفرع في المصروفات التشغيلية لا نظير لها في PicPos (S3 · B4-OPEX-LEGACY-ONLY-FUNCTIONS)
- **الدليل:** `opex_categories_tab.dart:13-18,150-207` و`widgets/dialogs/opex_category_edit_dialog.dart:77-94` (إنشاء/تعديل/حذف الفئة عبر `createExpenseCategory`/`updateExpenseCategory`/`deleteExpenseCategory`)، و`opex_expenses_tab.dart:50-61,80-87,264-288` (اختيار المدى، تصفية `branchScopeProvider`، `deleteExpense`). `lib/presentation/opex_picpos/screens/opex_picpos_screen.dart` لا يستدعي أياً منها (مقيس بـgrep: مستدعي `createExpenseCategory` الوحيدان خارج الدفتر هما الحوار القديم و`api_data_expenses.dart:438`).
- **الأثر:** الشاشة القديمة ميتة (لا مسار إليها)، فلا تراجع في تطبيق قيد التشغيل؛ لكن واجهة PicPos لا تسمح بإنشاء فئة مصروف ولا حذف مصروف، ولا تقيّد القائمة بفروع المستخدم.
- **الحالة:** مفتوح؛ **أُبقيت ملفات المصروفات القديمة الستة** (لم تُحذف في B4) حتى قرار المالك: نقل الوظائف إلى PicPos أو قبول إسقاطها. المنفِّذ: Avalon.

## DEFECT-205: قائمة قيود اليومية في PicPos بلا نطاق فروع المستخدم ولا سجل تصدير (S3 · B4-JOURNAL-BRANCH-SCOPE)
- **الدليل:** `journal_entries_screen.dart:129-134,405-410` (حارس `branchScopeProvider`)، `:508` (`BranchChip` لكل صف)، `:832-846` (تمرير `branchId`/`scopedBranchIds` في التصدير و`logReportExport`). `journal_entries_picpos_screen.dart` يقدّم مرشّح فرع (`:245-251`) لكنه لا يقرأ `branchScopeProvider` ويعرض كل الفروع، وتصديره (`:621-672`) بلا فرع ولا سجل تصدير.
- **الأثر:** مستخدم مقيّد بفروع يرى قيود كل الفروع في الشاشة الحيّة؛ وتصدير القيود غير مسجَّل في سجل النشاط. [لم أتحقق من أن المستخدم المقيّد يصل أصلاً لهذه الشاشة وقت التشغيل.]
- **الحالة:** مفتوح؛ **أُبقي `journal_entries_screen.dart` وتوابعه** (`journal_entry_create_dialog` و`journal_entry_widgets` و`journal_templates_screen`) لقرار المالك. المنفِّذ: Avalon.

## DEFECT-206: وظائف الأصول الثابتة التي لا نظير لها في PicPos: إعادة التقييم وطباعة سجل الأصول وملخصها وتعديل القيمة الدنيا (S3 · B4-FIXEDASSETS-LEGACY-ONLY)
- **الدليل:** `fixed_assets_dialogs.dart:1021` (`revalueAsset`، IAS 16)، `:1382` (`printFixedAssetsRegister`)، `:1336` (`getAssetsSummary`)، وتعديل القيمة الدنيا ومركز التكلفة `:805-974`. لا مستدعٍ آخر في `lib/presentation` (مقيس بـgrep؛ المحرك والمستودع باقيان).
- **الأثر:** لا تراجع (الشاشة القديمة ميتة)، لكن PicPos لا يعيد تقييم الأصل ولا يطبع السجل.
- **الحالة:** مفتوح؛ أُبقي `fixed_assets_screen.dart` و`fixed_assets_dialogs.dart`. المنفِّذ: Avalon.

## DEFECT-207: وظائف الأوراق التجارية القديمة بلا نظير: التجديد وإعادة الإصدار وإلغاء الصادرة وحالة الحافظة وطباعة السند والملخص (S3 · B4-PAPERS-LEGACY-ONLY)
- **الدليل:** `commercial_papers_dialogs.dart:127-249,405` (`renewPaper`/`reissuePaper`/`getPapersSummary`)، `commercial_papers_screen.dart:562-608` (التجديد، إعادة الإصدار، إلغاء الصادرة، `printCheckVoucher`). `cheques_picpos_screen.dart` لا يستدعيها. بعضها قرار موثّق (إلغاء الصادرة مؤجَّل P-0؛ التحصيل الجزئي محذوف) وبعضها فجوة.
- **الأثر:** لا تراجع (الشاشة القديمة ميتة)؛ PicPos لا يجدّد ولا يعيد إصدار ورقة.
- **الحالة:** مفتوح؛ أُبقيت شاشة الأوراق القديمة وحواراتها. المنفِّذ: Avalon.

## DEFECT-208: نموذج فاتورة المشتريات القديم يحمل أربع وظائف بلا نظير في نموذج PicPos (S3 · B4-PURCHASE-FORM-LEGACY-ONLY)
- **الدليل:** `purchase_invoice_form.dart:563-586` (اختيار الصندوق للنقدي؛ PicPos يمرّر `safeId: null` في `purchases_picpos_crud.dart:385`)، `purchase_invoice_items_table.dart:82-129` (اختيار وحدة الصنف)، `:203-224` (تعديل نسبة ضريبة السطر)، `purchase_invoice_form.dart:454` (`AddProductDialog`). لا نظير في `invoice_form_picpos`.
- **الأثر:** لا تراجع (النموذج القديم ميت). وحراس السلوك الثلاثة (`purchase_invoice_branch_scope_test` وأخواتها) بقيت على النموذج القديم لهذا السبب.
- **الحالة:** مفتوح؛ أُبقي النموذج وجدول البنود ومجموعه، وحُذفت الشاشة والـCRUD والتفاصيل (مغطّاة). المنفِّذ: Avalon.

## DEFECT-209: مصنع القيود `generateSalesAccountingEntry` (مسار الكاشير الفعلي) يمرّر للكاتب باقياً −1 وحدة صغرى مع تكاليف كسرية بثلاثة أنواع صنف (S3 · ROUND-FACTORY-SALE-COGS-LEGS)
- **الدليل:** `rounding_inventory_sales_test.dart:234` (الوضع الحالي، ملزِم: باقٍ −1 وسطر `rounding_difference` واحد) و`:242-247` (المواصفة المتخطّاة بـ`DEFECT-209`). المدخل: فاتورة JOD بثلاثة أسطر (1×0.333، 3×0.667، 0.5×1.001) بضريبة 16% وخصم 7% نقداً، تكاليف الوحدة 0.1117 و0.2223 و0.3337 لأصناف من الأنواع `raw_material` و`finished_goods` و`general`. المصدر: `journal_entry_factory.dart:376-390` (مدين تكلفة المبيعات = مجموع خام واحد `totalCogsDebit`) مقابل `:564-569` و`inventory_legs.dart:15-48` (دائن المخزون مجاميع خام لكل حساب نوع، يُقرَّب كلٌّ على حدة في `accounting_dao_writes.dart:191-205`). المستدعي: `sales_transaction_orchestrator.dart:464`.
- **الباقي بالوحدات الصغرى:** −1 (مدين أقل من الدائن بوحدة صغرى) ⇒ يكتب الكاتب سطراً على `rounding_difference` (`:225-242`) في بيعة عادية.
- **الأثر (ح-5):** هذا ترحيل آلي إلى حساب فروق التقريب مخالف لقرار «البواقي تُعالَج داخل المحرك قبل الترحيل»؛ وعند قلب الحد إلى صفر تُرفض بيعة الكاشير كاملةً. المسار الفعلي للكاشير في وضع standalone، والمسارات الأخرى للبيع (`autoPostCashSale`/`autoPostCreditSale`) سليمة في الجرد (أرقامها مشتقة بالطرح). الحالة: مُصلَح (الدفعة ب-1: مدين تكلفة المبيعات = Σ دوائن المخزون المقرَّبة بالبناء `saleInventoryCreditLegs`؛ انظر `rounding_fix_b1_report.md`). المنفِّذ: Avalon.

## DEFECT-210: سند القبض/الصرف يمرّر ثلاثة أسطر خام (مبلغ، خصم، إجمالي = مبلغ + خصم) فيبقى باقٍ ±1 وحدة صغرى عند مبلغ بأكثر من ثلاث خانات (S3 · ROUND-VOUCHER-DISCOUNT-LEGS)
- **الدليل:** `rounding_inventory_ledger_test.dart:82` و`:90` (الوضع الحالي، ملزِم: قبض −1 وصرف +1) و`:98-101` (المواصفة المتخطّاة بـ`DEFECT-210`). المدخل: `createReceiptVoucher`/`createPaymentVoucher` بمبلغ 0.3334 وخصم 0.3334 (إجمالي خام 0.6668 يُقرَّب 0.667 بينما السطران 0.333 + 0.333). المصدر: `treasury_voucher_dao.dart:655-676` (`totalAmount = amount + discount` خام).
- **الباقي:** قبض −1، صرف +1 وحدة صغرى ⇒ سطر `rounding_difference`. **تحفظ:** المبلغ بثلاث خانات فأقل لا يولّد باقياً (`round(a+d)=a+round(d)`)؛ فالوصول الفعلي مشروط بأن يمرّر المستدعي مبلغاً بأكثر من ثلاث خانات (ناتج ضرب بسعر صرف مثلاً) — لم يُقَس من أي مستدعٍ بعينه.
- **الأثر (ح-5):** القاعدة بلا تقريب عند حدّ DAO؛ عند قلب الحد إلى صفر يُرفض السند. الحالة: مُصلَح (الدفعة ب-1: يُقرَّب المبلغ والخصم كلٌّ على حدة قبل الحفظ والجمع؛ والمبلغ المخزَّن في السند = المقيَّد؛ انظر `rounding_fix_b1_report.md`). المنفِّذ: Avalon.

## DEFECT-211: سند التحويل بين حسابين `createAccountTransferVoucher` يبقى فيه باقٍ +1 وحدة صغرى عند المبلغ والخصم الخامين (S3 · ROUND-ACCOUNT-TRANSFER-VOUCHER)
- **الدليل:** `rounding_inventory_ledger_test.dart:104` (الوضع الحالي، ملزِم) و`:112-115` (المواصفة المتخطّاة بـ`DEFECT-211`). المدخل: `isReceipt:false`، مبلغ 0.3334 وخصم 0.3334 (حساب الخزينة 1111 والمستفيد 6214). المصدر: `voucher_account_transfer_dao.dart:192-217` (`total = amount + discount` خام).
- **الباقي:** +1 وحدة صغرى مع سطر `rounding_difference`. نفس تحفظ DEFECT-210.
- **الأثر (ح-5):** كما DEFECT-210. الحالة: مُصلَح (الدفعة ب-1: نفس معالجة DEFECT-210 في `createAccountTransferVoucher`؛ انظر `rounding_fix_b1_report.md`). المنفِّذ: Avalon.

## DEFECT-212: الإهلاك الشهري يخزّن في سجل الأصل قسطاً خاماً بينما الأستاذ يقيّد المقرَّب فتتراكم فجوة بين السجل والأستاذ (S3 · ROUND-DEPRECIATION-REGISTER-VS-LEDGER)
- **الدليل:** `rounding_inventory_ledger_test.dart:179` (الوضع الحالي، ملزِم: الأستاذ 333.336 والسجل 333.333) و`:188-193` (المواصفة المتخطّاة بـ`DEFECT-212`). المدخل: أصل 1000 على 3 سنوات (27.7777… شهرياً) × 12 شهراً. المصدر: `fixed_assets_dao_ext.dart:471-474` (القسط الخام) و`:491-507` (قيد مقرَّب بالكاتب) و`:521-533` (السجل يخزّن الخام).
- **الباقي:** قيود الإهلاك نفسها بلا باقٍ (طرفان من مبلغ واحد)؛ والفجوة بين السجل والأستاذ 3 وحدات صغرى بعد 12 قسطاً (وحدة صغرى لكل 4 أقساط تقريباً) وتصل إلى حساب ربح/خسارة البيع (`disposeAsset`) خاماً.
- **الأثر (ح-5):** لا يطابق سجل الأصول الأستاذ بصفر تام (ش12). الحالة: مُصلَح (الدفعة ب-2: القسط يُقرَّب بطريقة الكاتب بالوحدات الصغرى ويُخزَّن في السجل كما يُقيَّد، والقسط الأخير يُشتق بالطرح؛ انظر `rounding_fix_b2_report.md`). المنفِّذ: Avalon.

## DEFECT-213: الجدولة المؤجلة `processDueRecognitions` تعترف في الأستاذ بفترة واحدة فقط من ثلاث وتَسِم الفترتين الأخريين «مرحَّلتين» (S2 · ROUND-DEFERRED-SCHEDULE-DEDUP)
- **الدليل:** `rounding_inventory_ledger_test.dart:231` (الوضع الحالي، ملزِم: 3 فترات `is_posted` وقيد واحد 33333 وحدة صغرى) و`:243-248` (المواصفة المتخطّاة بـ`DEFECT-213`). المدخل: `createDeferredSchedule(totalAmount: 100, totalPeriods: 3)` ثم المعالجة بتاريخ بعد النهاية. المصدر: `deferred_schedule_dao.dart:43` (`periodAmount = totalAmount / totalPeriods` خام) و`:104-133` (المرجع `deferred_recognition` + معرّف الجدول ليس ضمن `kMultiJeReferenceTypes` فيعيد حارس التكرار `accounting_dao_writes.dart:138-170` القيد الأول للفترتين 2 و3).
- **القياس:** المعترَف به في الأستاذ 33.333 من 100.000 (66.667 لا يُعترَف به) ويقول سجل الجدولة إنها اكتملت؛ والباقي الحسابي للتقسيم (100/3 = 33.333×3 = 99.999) 0.001 لا يُرحَّل في أي حال.
- **الأثر (ح-5):** أخطر من باقي تقريب: إيراد/مصروف مؤجل لا يصل للأستاذ مع مطابقة تقول «اكتمل». يُعالَج مع الجرد لأنه يكتشف بقياس الجرد. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-214: توزيع التكلفة المحمَّلة بخانتين ثابتتين يترك Σ التوزيع أقل من إجمالي الورقة بوحدة صغرى (S3 · ROUND-LANDED-COST-ALLOCATION-2DP)
- **الدليل:** `rounding_inventory_ledger_test.dart:303` (الوضع الحالي، ملزِم: Σ التوزيع 100000) و`:309-314` (المواصفة المتخطّاة بـ`DEFECT-214`). المدخل: ورقة بتكلفة شحن 100.001 على فاتورة بثلاثة أصناف (`by_value`). المصدر: `landed_cost_dao.dart:207-218` (`round2` ثم الفرق على أكبر بند بخانتين أيضاً).
- **الباقي:** Σ التوزيع 100.000 مقابل إجمالي الورقة 100.001 (قيد التطبيق مدين المخزون 100.001 فيزيد الأستاذ عن توزيع التكلفة على الأصناف بوحدة صغرى).
- **الأثر (ح-5):** مخزون الأستاذ لا يطابق الأصناف بصفر تام. الحالة: مُصلَح (الدفعة ب-2: التوزيع بالوحدات الصغرى والباقي على أكبر بند؛ انظر `rounding_fix_b2_report.md`). المنفِّذ: Avalon.

## DEFECT-215: توزيع المصروف على الأصناف `allocateExpense` بخانتين لا بدقة العملة (S3 · ROUND-EXPENSE-ALLOCATION-2DP)
- **الدليل:** `rounding_inventory_ledger_test.dart:328` (الوضع الحالي، ملزِم) و`:333-336` (المواصفة المتخطّاة بـ`DEFECT-215`). المدخل: مصروف 1000.001 على ثلاثة أصناف بكميات 1/1/1 (`fullAmount`). المصدر: `expense_allocation.dart:81,114-130` (`round2`).
- **الباقي:** Σ التوزيع 1000.000 من 1000.001 (وحدة صغرى واحدة). الدالة نقية (الاستدعاء الوحيد من `opex_picpos_allocate_dialog.dart:115`)؛ لا قيد يُنشأ منها مباشرةً.
- **الأثر (ح-5):** تحميل المصروف على أوامر التصنيع لا يطابق المبلغ المصروف. الحالة: مُصلَح (الدفعة ب-2: التوزيع بالوحدات الصغرى والباقي على أكبر سطر؛ انظر `rounding_fix_b2_report.md`). المنفِّذ: Avalon.

## DEFECT-216: مطابقة المخزون تعدّ فرق 9 وحدات صغرى «متزناً» بحد 0.01 (S3 · ROUND-INVENTORY-RECON-TOLERANCE)
- **الدليل:** `rounding_inventory_recon_test.dart:58` (الوضع الحالي، ملزِم: فرق 0.009 ⇒ `isBalanced`) و`:119-126` (المواصفة المتخطّاة بـ`DEFECT-182/DEFECT-216`). المصدر: `accounting_reports_dao.dart:1828` (`delta.abs() < 0.01`).
- **القياس:** 9 وحدات صغرى تظهر «متزنة»؛ و11 وحدة غير متزنة (الحد بالضبط عند 10).
- **الأثر (ح-5):** البند 4 «مطابقة المخزون بصفر تام 0.000». يرتبط بـDEFECT-182 (العمى عن دفتر الحركات: فجوة 50.000 تبقى «متزنة»، المثبَّتة في `rounding_inventory_recon_test.dart:74` والمتخطّاة في `:128-165`). الحالة: مُصلَح (الدفعة ب-4: `isBalanced` يقارن بالوحدات الصغرى بصفر تام بلا حد: `writerMinorUnits(delta) == 0` و`movementVsGlDeltaMinor == 0` وبلا نوع حركة غير قابل للقياس؛ حُذفت الحالة الملزِمة «فرق 9 وحدات متزن» وغطّتها المواصفة بعد رفع `skip:`؛ انظر `rounding_fix_b4_report.md`). المنفِّذ: Avalon.

## DEFECT-217: سياسة تقريب النقد تكتب آلياً على حساب فروق التقريب `rounding_difference` (S4 · ROUND-CASH-POLICY-ON-ROUNDING-ACCOUNT)
- **الدليل:** `rounding_inventory_sales_test.dart:184` والمتخطّى بـ`DEFECT-217` في `:192`. المدخل: بيع نقدي بفرق تقريب 0.024 (خطوة 0.05)؛ وفي الخطوتين 0.25 و1.00 فرقا −0.076 و−0.326 (مثبَّتة ملزِمة). المصدر: `accounting_autopost_cash_sale_dao.dart:270-294` و`journal_entry_factory.dart:478-497` (بلا سقف 0.010) والمرتجع الكامل يعكسه (S8).
- **الباقي:** صفر قبل الكاتب (التقريب مقصود) لكن السطر يقع على حساب الغرض `rounding_difference` وعدده 1 لكل بيعة.
- **الأثر (ح-5 البند 5):** المطلوب غرض حساب مستقل «تقريب نقدي» ليخلو حساب فروق التقريب من أي ترحيل آلي. الحالة: مُصلَح (الدفعة ب-3: غرض حساب مستقل `cash_rounding` «تقريب نقدي» كوده الافتراضي 4320، يكتب عليه سطر تقريب النقد المقصود في `autoPostCashSale` والمصنع وعكسه في المرتجع الكامل، ويبقى `rounding_difference` لباقي الحساب فقط؛ انظر `rounding_fix_b3_report.md`). المنفِّذ: Avalon.

## DEFECT-218: `FinancialUtils.assertBalanced` يقارن عائماً فيرفض فرق 10 وحدات صغرى بينما الكاتب والمصنع يقبلانه (S4 · ROUND-ASSERT-BALANCED-FLOAT-CAP)
- **الدليل:** `rounding_writer_baseline_test.dart:175` (الوضع الحالي، ملزِم: يرفض 100.010 مقابل 100.000) و`:184-189` (المواصفة المتخطّاة بـ`DEFECT-218`). المصدر: `financial_utils.dart:92-93` (`diff > balanceTolerance` على فرق عائم 0.010000000000005).
- **الباقي:** 10 وحدات صغرى عند الحد بالضبط. الأثر: تباين الحراس عند الحد؛ تتوحد المعالجة مع قلب الحد إلى صفر بالوحدات الصغرى. الحالة: مُصلَح (الدفعة ب-3: `assertBalanced` يقارن `writerMinorUnits` بـ`balanceToleranceMinorUnits` كالكاتب فيقبل 100.010 مقابل 100.000؛ الحد لم يتغيّر (10)؛ انظر `rounding_fix_b3_report.md`). المنفِّذ: Avalon.

## DEFECT-219: إعادة تقييم العملات الأجنبية تتجاهل مجموع حساب الطرف دون 0.01 وتُبقي سطر فروق الصرف فيبقى باقٍ ±1 وحدة صغرى في القيد وعكسه (S3 · ROUND-FX-REVALUATION-ACCOUNT-CUT)
- **الدليل:** `rounding_inventory_fx_test.dart:87` (الوضع الحالي، ملزِم: سطر فرق تقريب في القيد وفي عكسه) و`:98-107` (المواصفة المتخطّاة بـ`DEFECT-219`). المدخل: فاتورتا مورد واحد بعملتين: دولار +0.012 ويورو −0.011 (معدلا الإعادة 50.012 و49.989 عن 50). المصدر: `fx_revaluation_dao.dart:313` (تجاهل مجموع الحساب `< 0.01`) و`:321-328` (سطر فروق الصرف يحمل `fxDebit`/`fxCredit` كاملين).
- **الباقي:** +1 في القيد و−1 في عكسه (القيد الرئيسي سطر واحد فقط على فروق الصرف بمدين 0.012 ودائن 0.011).
- **الأثر (ح-5):** ترحيل آلي إلى حساب فروق التقريب وفرق عملة دون 0.01 يضيع؛ عند قلب الحد إلى صفر يفشل الترحيل الشهري. لم يُقَس عدد الحالات الواقعية. الحالة: مُصلَح (الدفعة ب-2: أطراف القيد بالوحدات الصغرى وجانب فروق الصرف الدائن يُشتق بالطرح؛ انظر `rounding_fix_b2_report.md`). المنفِّذ: Avalon.

## DEFECT-220: إقفال السنة المالية يُسقط من أسطر الإقفال حساباً صافيه 0.001 بينما سطر الأرباح المحتجزة يشمله (S3 · ROUND-FISCAL-CLOSE-TINY-NET)
- **الدليل:** `rounding_inventory_close_assets_test.dart:71` (الوضع الحالي، ملزِم: باقٍ −1 وسطر فرق تقريب) و`:80-86` (المواصفة المتخطّاة بـ`DEFECT-220`). المدخل: إيرادان 10.000 (4121) و0.001 (4111) ثم `closeFiscalYear`. المصدر: `accounting_fiscal_dao.dart:222` (`|net| > 0.001`) و`:197,246-262` (الأرباح المحتجزة من `netProfit` المستقل).
- **الباقي:** −1 وحدة صغرى في قيد `fiscal_close` (ومرجع `fiscal_close` معفى من بوابة الفترة).
- **الأثر (ح-5):** إقفال سنة بحساب صافيه وحدة صغرى يرحّل آلياً إلى فروق التقريب؛ عند قلب الحد إلى صفر يُمنع الإقفال بلا سبيل للمحاسب. الحالة: مُصلَح (الدفعة ب-2: المقارنة بالوحدات الصغرى والأرباح المحتجزة = −Σ أسطر الإقفال؛ انظر `rounding_fix_b2_report.md`). المنفِّذ: Avalon.
## DEFECT-221: اختبار PG `phase1_quick_return_pg_test` (AUD-F03) قديم: يصطدم بقاعدة سقف «مرتجع بلا فاتورة» (S4 · PG-QUICK-RETURN-CAP-STALE)
- **الدليل:** يفشل على PostgreSQL المؤقت على HEAD `82483fc2` (قبل إصلاح التقريب ب-1، فهو سابق له): `Bad state: لا يمكن إرجاع Phase 1 PG بلا فاتورة بكمية أكبر من صافي المباع منه (المتاح: 0.0)` من `sales_mutations_dao.dart:1438` (`_enforceNoInvoiceReturnCap`). القاعدة أُضيفت لاحقاً والاختبار لم يُحدَّث ليبيع الصنف قبل إرجاعه أو يعطّل «اشتراط سبق البيع».
- **الأثر:** لا أثر على الإنتاج؛ الاختبار يخرج عن الجولة العادية (وسمه pg، يحتاج PG مؤقتاً) فلم تلتقطه البوابة.
- **الحالة:** مفتوح؛ لم يُصلَح. المنفِّذ: Avalon.

## DEFECT-222: اختبار PG `fixes_2026_10_30_pg_test` الحالة 6 (ترقيم POS من محطتين برقم عميل واحد) يعيد 422 بدل 200 (S3 · PG-POS-TWO-TERMINALS-422)
- **الدليل:** يفشل على PostgreSQL المؤقت على HEAD `82483fc2` (سابق لـب-1): `Expected: <200> Actual: <422>` في `fixes_2026_10_30_pg_test.dart:443`. المطلوب: محطتان تُرسلان POS-1 فتُنتج BR-POS-1 وBR-POS-2 ولا تكرار عند إعادة الإرسال. لم يُحدَّد بعد هل الاختبار قديم أم عيب حقيقي في ترقيم مستندات المحطات.
- **الأثر:** إن كان العيب حقيقياً فهو يمس ترقيم فواتير نقطة البيع عند تعدد المحطات على PostgreSQL (تكرار/رفض). [لم أحدد السبب الجذري.]
- **الحالة:** مفتوح؛ يلزم تحقيق (قراءة `api` المعالج ورسالة 422). المنفِّذ: Avalon.

## DEFECT-223: حركتا `sale_finished_refund` و`legacy_sale` تحرّكان المخزون ولا قيد مقابلاً لهما (S3 · MOVEMENT-TYPES-WITHOUT-GL-LEG)
- **الدليل (من قراءة الكود، لم يُقَس بتشغيل):** `manufacturing_dao.dart:1247-1258` يستدعي `adjustStock(type: 'sale_finished_refund')` ونوعه خارج `adjustmentAccountedTypes` (`inventory_dao.dart:385-387`) فلا قيد؛ و`sales_mutations_dao.dart:735` يكتب `legacy_sale` بلا قيد في `insertSalesInvoiceLegacy` (لم يُتتبَّع مستدعيه).
- **الأثر:** قيمة تتحرك في دفتر الحركات بلا ساق في الأستاذ. في ب-4 صُنّفا «غير قابل للقياس» فتمنعان `isBalanced` ما دام لهما صفوف (لا اتزان صامت)؛ لم يُغيَّر مسار ترحيل (محظور في ب-4). الحالة: مفتوح؛ يلزم قرار: قيد مقابل أم استثناء موثَّق. المنفِّذ: Avalon.

## DEFECT-224: شاشة «تسوية المخزون مع الأستاذ العام» لا تعرض فجوة دفتر الحركات ولا الأنواع غير القابلة للقياس (S4 · RECON-UI-MISSES-B4-FIELDS)
- **الدليل:** `reports_picpos_support.dart:298-370` تعرض `delta` فقط وتُبرز `!isBalanced`؛ فعند فجوة دفتر حركات 50.000 و`delta` = 0.000 تظهر «يوجد فرق» والفرق المعروض 0.000 بلا سبب. الحقول الجديدة (`movementBookValue` و`movementVsGlDeltaMinor` و`unmeasurableMovementTypes`) غير معروضة.
- **الأثر:** التباس عرض فقط؛ لا يمنع الشاشة ترحيلاً ولا إقفالاً (هي المستهلك الوحيد لـ`isBalanced` في `lib/`، وتنبيه السجل التشخيصي يحمل الحقول الجديدة). خارج نطاق ب-4 لأن `lib/presentation/**` محظور. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-225: ترميم الإقلاع `backfillStockMovementUnitCost` يرفع `unit_cost` للحركات القديمة من صفر إلى التكلفة الحالية بلا قيد (S4 · STARTUP-UNIT-COST-BACKFILL-NO-JE)
- **الدليل (من قراءة الكود، لم يُقَس):** `database_startup_data_repairs.dart:93-100` يضبط `unit_cost = products.cost_price` حيث الصفر/null لكل الأنواع، ولا يُرحَّل قيد؛ ينفَّذ حتى يُرفع علمه.
- **الأثر:** الحركات القديمة التي لم يُرحَّل لها قيد تكلفة (سياسة `zero_cost_policy=warn`) تكتسب قيمة في دفتر الحركات لا ساق لها في الأستاذ فتظهر كفجوة في `movementVsGlDeltaMinor` بعد الإقلاع. الحالة: مُوقَف (الترميم لا يعمل عند الإقلاع منذ a3222ea7؛ تسوية التاريخي بمستند معتمد من الإدارة المالية بقرار المحاسب 6-12)؛ لم يُصلَح (لا تغيير في الترحيل). المنفِّذ: Avalon.
## تصحيح تصنيف DEFECT-222 (6-12): اختبار قديم لا عيب في الترقيم (S4 · PG-POS-TWO-TERMINALS-STALE-TEST)
- **الدليل (قراءة، من فحص مزامنة الفرع):** الحالة 6 في `fixes_2026_10_30_pg_test.dart:429` ترسل `'items': []` ومجموعها 10، فيرفضها حارس المجاميع `server_document_totals.dart`/`api_sales_post_support.dart:181` بـ422 `totals_mismatch` قبل الوصول إلى الترقيم. الاختبار أُضيف 2026-11-01 وحارس المجاميع 2026-11-15. الترقيم نفسه لا يخزّن رقماً مكرراً (المتأخرة تأخذ `MAX+1`).
- **ما يبقى:** `Branches.code` غير فريد وهو ما يفصل أرقام الفروع (تعديل خام لا يحجب: فهرس فريد على `branches(code)`، ضمن موجة خادم الفرع↔المركز).
- **الحالة:** DEFECT-222 يُعدّ «اختباراً قديماً»؛ إصلاحه (مدخل بنود متطابقة مع المجموع) مهمة اختبارات صغيرة، وكذلك DEFECT-221. المنفِّذ: Avalon.
## DEFECT-226: ترميم الإقلاع `backfillSalesItemCostPriceOnce` يرفع تكلفة سطر الفاتورة بلا قيد ولا تدقيق، وتلك اللقطة تدخل قيود المرتجع لاحقاً (S3 · STARTUP-SALES-ITEM-COST-BACKFILL)
- **الدليل:** من دراسة 223/225 (`.agents/qa/defect_223_225_study.md`): شقيق `backfillStockMovementUnitCost` (DEFECT-225) يعدّل لقطة التكلفة على سطر فاتورة البيع من تكلفة المنتج الحالية؛ لقطة سطر الفاتورة هي ما يستعمله قيد المرتجع لاحقاً. [لم يُقَس بتشغيل؛ من قراءة الكود.]
- **الأثر:** قيد مرتجع بتكلفة غير التي رُحِّل بها البيع الأصلي ⇒ فرق مخزون/تكلفة مبيعات لا يعالجه أحد (يخالف ح-4: لا تُستعمل التكلفة الحالية عند غياب التاريخية).
- **التوصية:** إيقافه بلا قيد تسوية آلي (مع 225) قبل التوليد؛ والتحقق من حاجة أي قاعدة قائمة إليه (لا عملاء حاليون).
- **الحالة:** مُوقَف (الترميم لا يعمل عند الإقلاع منذ a3222ea7؛ تسوية التاريخي بمستند معتمد من الإدارة المالية بقرار المحاسب 6-12). المنفِّذ: Avalon.
## DEFECT-227: الفوترة الإلكترونية: مبلغ ضريبة السطر يُعاد حسابه ولا يُنقل من السطر (S3 · TL-1)
- **الدليل:** `e_invoicing_dao.dart:759-760` يضع `taxRate` و`taxAmount` من سطر الفاتورة (سليم)، لكن `e_invoice_service_wrapper.dart` (`UnifiedLineItem.fromPayload` ~:161-173) لا ينقل `taxAmount` ويعيد حسابه `netAmount*taxRate/100` فيقرأ `jofotara_service.dart:274` الاحتياط. وغياب `taxRate` يعني 14 في `fromPayload:171` و16 في `jofotara_service.dart:273`.
- **الأثر:** مع تعديل النسبة على السطر قد يختلف مبلغ الضريبة المُرسَل عن المخزَّن بتقريب أو بتوزيع خصم المستند. يُعالَج في إعادة كتابة JoFotara (دفعة ج). الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-228: تصنيف «معفى» E في الفوترة الإلكترونية يستعمل علم الصنف الحالي لا لقطة السطر (S4 · TL-2)
- **الدليل:** `einvoice_exempt_codes.dart:21-25`: `isExemptEInvoiceLine = productExempt(الحالي) && lineTaxAmount≈0`؛ لا يقرأ `sales_invoice_items.taxExempt`.
- **الأثر:** إلغاء إعفاء صنف لاحقاً يغيّر تصنيف فواتيره القديمة؛ وسطر عُدِّل إلى 0% على صنف غير معفى يخرج بنسبة 0 لا E. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-229: محرّك المبيعات يفرض الصفر على صنف معفى بعلم قاعدة البيانات ولو اختار السطر نسبة موجبة (S4 · TL-3)
- **الدليل:** `sales_transaction_orchestrator.dart:677-684` يجمع `item.taxExempt || exemptProductIds.contains(productId)`.
- **الأثر:** لا يمكن لتعديل السطر أن يُخضِع صنفاً معفىً؛ عُطِّل الاختيار في النموذج الحي لأصناف `taxExempt` برسالة صريحة. الإصلاح الجذري يحتاج راية «نسبة صريحة على السطر» في `CartItemEntity` (يمس كل مسارات POS). الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-230: محرّك المبيعات: سطر بنسبة 0 وحبّة مشعلة كان يُعاد إلى نسبة الشركة (S3 · TL-4)
- **الدليل:** `effectiveItemTaxRate(rate: 0, exempt: false)` ⇒ `companyDefault`.
- **الإصلاح:** `PicPosInvoiceLine.toSaveMap` يكتب `taxEnabled = taxEnabled && taxRate > 0` فيصل المحرك معفىً. الحالة: مُصلَح (تخفيف في النموذج؛ الجذر في TL-3). المنفِّذ: Avalon.

## DEFECT-231: حوار تعديل فاتورة المبيعات (``_editInvoice``) ليس النموذج الحي ولا يتيح اختيار نسبة السطر (S4 · TL-5)
- **الدليل:** `sales_invoice_save_edit.dart::_editInvoice` يعيد حفظ `e.item.taxRate` المخزَّنة فلا تُفقَد لكن بلا اختيار ولا تدقيق؛ و`PicPosInvoiceInitial` لا يُبنى إلا في المشتريات.
- **الحالة:** مفتوح (يُحسم عند ربط تعديل المبيعات بالنموذج الحي). المنفِّذ: Avalon.

## DEFECT-232: مضيف «استيراد مشتريات» يستضيف النموذج بلا اختيار نسبة السطر (S4 · TL-6)
- **الدليل:** `import_purchases_picpos_screen.dart`: `lineTaxRateEditable=false` لأن مساره (حمولة الخادم) لا يكتب سجل التدقيق.
- **الحالة:** مقصود؛ يُفعَّل مع تدقيقه. المنفِّذ: Avalon.

## DEFECT-233: إعادة فتح فاتورة مشتريات بنسب مختلطة تُحسب ضريبتها من النسبة فتنحرف ملّيماً عن المخزَّن (قائم قبل العمل) (S4 · TL-8)
- **الدليل:** `test/integration/line_tax_rate_save_test.dart` (0/4/16 بكسور عدائية): المخزَّن `tax=2.908` موازَن بالبناء، وإعادة الفتح عبر `_initialFromInvoice` تحسب `2.907`.
- **الأثر:** فرق 0.001 لا يمس القيد، لكن حفظ تعديلٍ بلا لمس يُعيد كتابة ضريبة الترويسة بما تحسبه الشاشة. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-234: الفوترة الإلكترونية تُرسل بيانات المشتري بلا فحص «لزوم الرقم الضريبي» وتتجاهل ``parties.tin`` (S3 · TAXP-1)
- **الدليل:** `e_invoicing_dao.dart:691-704` يبني `buyer` حين `sale.customerId != null` و`taxNumber: customer.taxId`؛ `jofotara_service.dart:322-327` يكتب `taxNumber ?? ''`؛ لا فحص «مسجَّل يلزم رقمه» ولا تمييز مستهلك/مسجَّل؛ `eta_service.dart:480-492` يتجاهل المستلِم حين فارغاً؛ المطبوعات تقرأ `taxId` ثم `tin` والفوترة `taxId` وحده.
- **القرار (ردّ المحاسب 6-12):** منع إصدار الفاتورة الإلكترونية لعميل مسجَّل بلا رقم برسالة واضحة مع حفظ مسودة؛ شروط الأردن على مستوى إعدادات الدولة؛ مفتاح رئيسي يلغي الفوترة وحدها. يُبنى ضمن دفعتَي أ/ب من `einvoicing_country_profile_study.md`. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-235: مسح الرقم الضريبي (أو الهاتف/العنوان) من جهاز عميل لا يصل إلى الخادم (S3 · TAXP-2)
- **الدليل:** `api_party_handler.dart:239-241`: `taxId: Value(data['taxId'] as String? ?? party.taxId)` (ونمطه للهاتف والعنوان)؛ الحوار يرسل `'taxId': null` عند الإفراغ فيُحتفَظ بالقديم.
- **الأثر:** في وضع العميل/المرآة لا يتغير الرقم على الخادم ويعود عند السحب. قرار المحاسب: معالجته ضرورية. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-236: استيراد العملاء من Excel لا يدعم الرقم الضريبي، واستيراد الموردين يمحوه إن ترك العمود فارغاً (S3 · TAXP-3)
- **الدليل:** `excel_service.dart:646-679` (الموردون: `taxId` عمود رابع) مقابل `:680-693` (العملاء بلا رقم)؛ عند تحديث مورد موجود `taxId: Value(taxId)` بـ`null` فيُمسَح الرقم اليدوي.
- **القرار (ردّ المحاسب):** إضافة عمود الرقم الضريبي وحالة التسجيل لقالبَي العملاء والموردين (اختياري)، والفراغ لا يمحو، والمطابقة بالرقم أولاً ثم الاسم والهاتف مع عرض التعارض دون دمج. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-237: بطاقة ملف الطرف تصف الرقم الضريبي بـ«موثَّق» لمجرد وجوده (S4 · TAXP-4)
- **الدليل:** `party_statement_profile_picpos.dart:317`: `status: ... tr('موثَّق')` حين النص غير فارغ؛ لا تحقق من أي نوع.
- **الأثر:** توحي بأن الرقم مُتحقَّق لدى الجهة الضريبية. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-238: مسارات كتابة ``bill_of_materials`` خارج ``createBOM``/``updateBOM`` لا يحميها حارس السياسة الهجينة (S3 · H1)
- **الدليل:** حارس 223 داخل `createBOM`/`updateBOM` فقط؛ صفوف `bill_of_materials` تدخل أيضاً من سحب المزامنة (`delta_pull_service.dart`، `api_sync_pull_tables.dart`) ومن الكتابة المباشرة `BillOfMaterialsCompanion` (اختبارات فقط: `bom_sale_cogs_test`، `phase5a_costing_fx_test`).
- **الأثر:** قد تصل قائمة هجينة+تلقائي عبر المزامنة فتدخل `applyAutoDepleteForSale` المسار المعيب `sale_finished_refund`. الحجم [لم يُقَس]. الإصلاح: تحويل بيانات معتمد إلى `always_auto_deplete` أو إصلاح 223 الكامل. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-239: واجهة قائمة التصنيع القديمة ما زالت تعرض خيار ``prefer_finished_stock`` (S4 · H2)
- **الدليل:** `screens/widgets/manufacturing/bom_tab.dart:1046-1052` (ملف مجمَّد). الحفظ به يفشل الآن برسالة عربية واضحة.
- **الإصلاح:** إخفاء الخيار عند نقل التصنيع إلى PicPos. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-240: تعليق قديم مضلل في ``applyAutoDepleteForSale`` (يقول إن الهجينة «مرفوضة») (S4 · H3)
- **الدليل:** `manufacturing_dao.dart:1138-1141` بينما الكود يعالجها في فرع `case 'prefer_finished_stock'` (~:1224). الإصلاح عند إصلاح 223. الحالة: مفتوح. المنفِّذ: Avalon.

> **جدول الأرقام المؤقتة:** TL-1=227 · TL-2=228 · TL-3=229 · TL-4=230 · TL-5=231 · TL-6=232 · TL-8=233 · TAXP-1=234 · TAXP-2=235 · TAXP-3=236 · TAXP-4=237 · H1=238 · H2=239 · H3=240 (TL-7 سؤال الصلاحية: حُسم بـ`pos_price_edit`، لا عيب).

## DEFECT-241: صرف الراتب يقرّب المستحق والنقد والسلف كلاً على حدة فيفتح −1 وحدة صغرى (S3 · ح-5 (ج))
- **الدليل:** `hr_extensions.dart:712-735`: مدين `round(payableAmount)` مقابل دائنين `round(amount)` و`round(advancesSettled)`؛ والحارس `:525` يسمح بفجوة `0.01`. مدخل مقيس: `amount=50.0004, advancesSettled=50.0004, payable=100.0008` ⇒ مدين 100.001 ودائن 100.000. كان الكاتب يحجز الباقي على `rounding_difference`؛ بعد قلب الحد إلى صفر يُرفض الصرف كله ويُرجَع (فشل صريح لا صامت).
- **الإصلاح (مُنفَّذ في ح-5 (ج)، استثناء مأذون):** `hr_extensions.dart` (~:712-745): السلفة تُقرَّب مرة واحدة والنقد يُشتقّ بالطرح من المستحق المقرَّب بـ`writerMinorUnits` والمدين = مجموع الدائنَين. اختبار G2 (4 قيم عدائية + انحدار) بلا `skip`. الحالة: مُصلَح. المنفِّذ: Avalon.

## DEFECT-242: الإقفال اليومي `closeSafe` يفوّت فرق وحدة صغرى بين مجموع التقسيم نقد/بنك والرصيد (S3 · ح-5 (ج))
- **الدليل:** `treasury_transactions_dao.dart` (~:338) كان يقارن `(splitTotal - currentBalance).abs() > 0.001` عائماً: رصيد 100.001 وتقسيم 60+40 ⇒ مدين 100.000 ودائن 100.001. مقيس بمسح 40 رصيداً (`1.001`، `38.001`، `260.001`، `963.001`، `1000.001`، `1037.001`…). كان يُحجَز على `rounding_difference`.
- **الإصلاح (مُنفَّذ في ح-5 (ج)):** الباقي يُشتقّ بالطرح بالوحدات الصغرى (`writerMinorUnits`) ويُضاف إلى أول طرف مدين. اختبار G1 (5 حالات). الحالة: مُصلَح. المنفِّذ: Avalon.

## DEFECT-243: الإيراد المؤجَّل `_autoPostDeferredRevenue` يُسقط باقي دفعة ≤ 0.010 فيختل القيد (S3 · ح-5 (ج))
- **الدليل:** `accounting_autopost_delivery_repair_dao.dart:48-49` كان `unpaid = total - paid; if (unpaid > 0.01)`؛ بيع إجماليه 100.000 ومدفوعه 99.995/99.996/99.999 ⇒ مدين 99.99x ودائن 100.000. مسار البيع المسلَّم (`autoPostCashSale`) يقيّد أي باقٍ موجب (`receivableDue`) فكان المؤجَّل وحده مختلفاً. كان يُحجَز على `rounding_difference`.
- **الإصلاح (مُنفَّذ):** `unpaid = round(total − paid)` وأي قيمة موجبة تُقيَّد ذمماً كمسار التسليم. اختبار G3 (8 حالات). لا علاقة بـDEFECT-213 (لم يُمَس الاعتراف المؤجَّل). الحالة: مُصلَح. المنفِّذ: Avalon.

## DEFECT-244: المدفوع النقدي الزائد على الإجمالي يُنتج قيداً غير متوازن في الإنشاء وإعادة الترحيل بعد التعديل (S3 · ح-5 (ج-2))
- **الدليل:** مقيس قبل الإصلاح: بيع نقدي 16.00 بـpaid = 16.001/16.01/16.011/16.5/20 ⇒ UnbalancedJournalException (مدين 26.001/26.01/26.011/26.5/30 مقابل دائن 26.0) فيُرفَض البيع كله في الإنشاء (generateSalesAccountingEntry يدين النقد بـpaid ويدائن الإيراد بالإجمالي)، وفي updateFullSalesInvoice (مدين 26.01 ≠ دائن 26.0، الباقي 10 وحدات صغرى). كان التسامح القديم (≤0.010) يحجز الفرق على ounding_difference. الواجهة تقصّ المدفوع عند الصافي فالعيب يصل من الخادم/API/الاستيراد/تحويل العروض/تعديل الفاتورة.
- **الإصلاح (مُنفَّذ):** settleSaleTender (sales_payment_calculator.dart): الداخل = min(المدفوع، الإجمالي − فرق التقريب) بالوحدات الصغرى؛ الفائض فكّة نقد تُردّ (للـmultiple من حصّة النقد). يُستعمل في SalesTransactionOrchestrator.createSalesInvoice وDAO createSalesInvoice وupdateFullSalesInvoice (يُخزَّن paid المقصوص: القيد = الدرج = الفاتورة، ورصيد العميل لا يصير سالباً). فائض غير النقد (بنك/كليك) ليس فكّة فيبقى مرفوضاً بصوتٍ عالٍ. الاختبارات: sale_overpayment_balance_test.dart وoverpayment_siblings_test.dart. الحالة: مُصلَح. المنفِّذ: Avalon.

## DEFECT-245: v8 عدّ `commercial_papers.drawer_name` عمود Drift جديداً وهو عمود خام قائم منذ v186 (S2 · SCHEMA-COUNT-COLLISION)
- **الدليل:** `schema_202_design_v8.md:263`؛ `cheque_drawer_schema.dart:20-39` يضيفه خاماً بفحص وجود، ويستدعيه ترحيل v186 (`epoch_3_v174_v195.dart:305-309`)؛ `CommercialPapers` لا تعلنه.
- **الأثر:** `addColumn` في خطوة 202 بلا فحص يفشل بـ«عمود مكرر»؛ العدّ الجديد فعلاً 273 لا 274.
- **القرار (6-12):** يُصرَّح به في Drift بلا `addColumn` (كسابقة `journal_entries.created_by`)؛ العدّ 15/275، و`columnsAddedAt[202]` = 23 بإدراج `journal_entry_lines.branch_id`. (من حراس pre-gen: `pre_gen_raw_columns_guard_test`.) الحالة: قرار متخذ، يُنفَّذ في نافذة التوليد. المنفِّذ: Avalon.

## DEFECT-246: منهج الفحص 9 في v8 (بحث حرفي `ADD COLUMN <col>`) لا يرى الـDDL المبني في حلقة (S3 · CHECK-METHOD-BLIND)
- **الدليل:** `schema_202_design_v8.md:338`؛ بحث `ADD COLUMN (IF NOT EXISTS )?\$` يعطي 15 موضعاً (منها `cheque_drawer_schema.dart:27,35` و`distribution_model_schema.dart:57,63` و`voucher_books_schema.dart:38,45` و`hr_core_schema.dart:60,65` و`database_startup.dart:1887`).
- **الأثر:** «ناجح» زائف في فحص يحمي الترقية من «عمود مكرر». بقي جرد كامل لمواضع الحلقة (الفحص 13). الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-247: تعليق `schema_version_limit.dart:3` يحيل إلى اختبار غير موجود (S4 · STALE-COMMENT)
- **الدليل:** يقول إن `test/unit/audit_b_backup_restore_test.dart` يفشل عند الاختلاف؛ الحارس الفعلي `test/integration/backup_restore_drill_real_test.dart:174`.
- **الإصلاح:** يُصحَّح في نافذة التوليد نفسها. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-248: `schema_v201_migration_test.dart:127-128` و`client_schema_handshake_test.dart:112` سيفشلان عمداً عند 202 (S4 · EXPECTED-FAIL-AT-202)
- **الأثر:** يُحدَّثان في commit النافذة (ثابت الإصدار 201→202). الحالة: مفتوح (يُغلَق في النافذة). المنفِّذ: Avalon.

## DEFECT-249: فحص «أول فاتورة» في قائمة البدء يعيد صحيحاً دائماً (S4 · GETTING-STARTED-FIRST-INVOICE-ALWAYS-TRUE)
- **الدليل:** `lib/presentation/widgets/getting_started_checklist.dart:117-124`: `_hasAnyInvoice` تعيد `true` بلا أي فحص («assume setup is done»). اكتشفه تصميم المساعد الذكي (`ai_assistant_phase1_design.md`) ولم يُصلَح.
- **الأثر:** بند «أنشئ أول فاتورة» يظهر منجَزاً دائماً. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-250: 14 جدولاً خاماً قائماً غائبة عن `rawSqlManagedTables` (S4 · RAW-LIST-DRIFT)
- **الدليل:** `lib/data/database/database_pg_parity.dart:390-420` (44 اسماً) مقابل جرد السجل `lib/data/database/raw_tables_registry.dart`: `cloud_sync_documents`، `field_expense_categories`، `lan_paired_devices`، `lan_branch_terminal_codes`، `m1_pos_holds`، `m1_pos_hold_events`، `m1_pos_shift_operations`، `m1_pos_shift_open_claims`، `party_dedup_suspects`، `remote_commands`، `wh_mobile_docs`، `wh_mobile_doc_lines`، `wh_mobile_doc_events`، `admin_device_keys`. القائمة يدوية ولا اختبار يربطها بالجداول التي تُنشأ فعلاً.
- **الأثر:** سطر تشخيص `PG-PARITY-EXTRA ... action=preserved` لكل جدول عند كل إقلاع PG (ضجيج لا ضرر: السياسة «لا إسقاط»). الخطر الفعلي أن القائمة تُقرأ دليلاً للجداول الخام وهي ناقصة.
- **المعالجة:** السجل صار المرجع؛ `raw_tables_registry_test` يثبّت الأسماء الأربعة عشر في `_notInManagedList` ويفشل إن أُضيف اسم ولم يُحذف من الاستثناءات. إضافتها إلى القائمة نفسها تغيير `lib` خارج هذه المهمة. الحالة: مفتوح (S4). المنفِّذ: Avalon.

## DEFECT-251: خمسة جداول خام ميتة من ترحيلات epoch القديمة تبقى على التنصيبات المرقّاة (S4 · DEAD-LEGACY-RAW-TABLES)
- **الدليل:** `sync_logs` (`migrations/epoch_2.dart:12`, from < 60) و`warehouse_transfers` و`warehouse_transfer_items` (`:50-51`, from < 63) و`pricing_rules` (`:98`, from < 69) و`period_account_summaries` (`epoch_3_v081_v093.dart:78`, from < 83). لا تنشأ على تنصيبة جديدة (فحص الجرد: غائبة بعد `AppDatabase.forTesting()`)، ولا مستعمِل في `lib` (`sync_coverage_guard_test.dart:272-282`)، وليست في `rawSqlManagedTables`.
- **الأثر:** تنصيبات مرقّاة قديمة تحمل جداول فارغة بشكل مختلف عن الجديدة، وتُسجَّل `PG-PARITY-EXTRA` على PG. سُجّلت `retired` في السجل بأعمدتها حرفياً دون مقارنة.
- **المعالجة:** لا شيء الآن (إسقاطها قرار لاحق مع إسقاط جداول الحجوزات الخمسة المؤجَّل). الحالة: مفتوح (S4). المنفِّذ: Avalon.

## DEFECT-252: حراس نصية تقرأ ثوابت PermissionCodes بـregex سطر واحد فيُعمى عن الثابت الملفوف (S4 · TEST-BLINDNESS)
- **الدليل:** `salesInvoiceCorrectPayment` في `permission_codes.dart` كان ملفوفاً على سطرين (`= \n 'sales_invoice_correct_payment';`) فلا يطابقه الـregex `static const String (\w+) = '([a-z0-9_]+)';` في `permission_enforcement_coverage_test.dart:51` و`picpos_permission_baseline_test.dart:498`. فمراجع `PermissionCodes.salesInvoiceCorrectPayment` لا تُحتسب إنفاذاً لهذا الرمز، ويبقى في `knownUnenforced` (V201). قيس في الدفعة 2: توحيد صيغة الثوابت على سطر واحد يجعل `permission_enforcement_coverage_test` يعلن الإدخال «بقى منفَّذاً» فيفشل، فأبقى المولِّد هذا الثابت ملفوفاً كما كان (`_wrappedConstants` في `tool/gen_permission_codes.dart`).
- **الأثر:** حارس التغطية لا يرى رمزاً واحداً؛ لا أثر تشغيلي. ومقيس بالعكس أن ثابتاً طويلاً غير ملفوف (`settingsZeroCostPolicyEdit`) يجب أن يبقى سطراً واحداً وإلا سقط من خريطة خط الأساس.
- **المعالجة:** عند نقل `knownUnenforced` إلى السجل: شطب `sales_invoice_correct_payment` منه، ثم حذف `_wrappedConstants` ليتوحد الشكل. الحالة: مفتوح (S4). المنفِّذ: Avalon.

## DEFECT-253: `mobile_warehouse/test/domain_errors_test.dart` يفشل: `cost_required` ليس في `kDomainCodes` (S4 · TEST-RED)
- **الدليل:** `flutter test test/domain_errors_test.dart` في `mobile_warehouse` (دفعة 3، قبل أي أثر لها على الملف): «every error code literal in lib/services/api/m1_wh has a specific message and is not err_unknown» ← `Actual: ['cost_required (not in kDomainCodes)']`. الرمز يُرمى من `lib/services/api/m1_wh/wh_voucher_service.dart:101` (`throw WhError('cost_required', 422, …)`، الملف لم يُمَس في الدفعة 3) وغائب عن `kDomainCodes` وجدول الرسائل `err_cost_required` في تطبيق المستودع.
- **الأثر:** إن رُدّ هذا الخطأ للهاتف عُرضت رسالة عامة بدل رسالة محددة؛ لا أثر على الأمان أو البيانات.
- **المعالجة:** إضافة `cost_required` إلى `kDomainCodes` ونصّي `err_cost_required` (عربي/إنجليزي) في `mobile_warehouse/lib/l10n`. لم يُصلَح هنا (خارج نطاق الدفعة). الحالة: مفتوح (S4). المنفِّذ: Avalon.

## DEFECT-254: `permission_enforcement_coverage_test` لا يرى مراجع `Perm.x` ويحتسب الإنفاذ بوروده الحرفي في ملف توليد (S4 · TEST-BLINDNESS)
- **الدليل:** الاختبار (`test/unit/permission_enforcement_coverage_test.dart:62-73`) يلتقط الحرفي `'code'` أو `PermissionCodes.x` فقط. بعد الدفعة 3 صارت مراجع `approve_high_value_return` في `lib/` `Perm.approveHighValueReturn` (لا ثابت له في `PermissionCodes`)، فلا يلتقطها. والاختبار يبقى أخضر لأن `permission_master_entries_mid.dart` (مولَّد، خارج `_definitionFiles`) يحمل الحرفي نفسه فيُحتسب «إنفاذاً».
- **الأثر:** حارس التغطية يعدّ هذا الرمز منفَّذاً بسبب ملف تعريف لا نقطة إنفاذ حقيقية؛ لو أُسقط الحرفي من المولَّد صار الرمز يبدو بلا إنفاذ رغم وجود 3 مراجع `Perm.` في `lib/`. لا أثر تشغيلي.
- **المعالجة:** إضافة `permission_master_entries_mid.dart` إلى `_definitionFiles` والتقاط `Perm\s*\.\s*(\w+)` (بخريطة اسم←رمز من `perm.dart`) في الدفعة 4. لم يُعدَّل الاختبار هنا لأنه ظل أخضر. الحالة: مفتوح (S4). المنفِّذ: Avalon.
- **DEFECT-254 — المعالجة (الدفعة 3ب):** أُصلح التقاط Perm.x في permission_enforcement_coverage_test باختبارين جديدين (يرى الشكلين ويكشف الرمز بلا مرجع) دون تغيير أي حكم؛ لم يُضَف permission_master_entries_mid.dart إلى _definitionFiles (قد يقلب أحكاماً). الحالة: مغلق جزئياً. المنفِّذ: Avalon.

## DEFECT-255: حارسا picpos_permission_baseline_test وpicpos_permission_parity_test أعميان عن مراجع Perm.x (S4 · TEST-BLINDNESS)
- **الدليل:** كلاهما يلتقط الحرفي وPermissionCodes.x فقط؛ Perm.x يُستعمل في lib/ لرمز واحد (pprove_high_value_return) في permission_guard وpicpos_close_variance_gate وm1_shift_variance_policy.
- **الأثر:** لا أثر حالي؛ توسّع استعمال Perm في lib/ سيجعل حراسة موجودة تبدو غائبة.
- **المعالجة:** تعليمهما بـPerm\s*\.\s*(\w+) (محظور تعديلهما في 3ب). الحالة: مفتوح (S4). المنفِّذ: Avalon.

## DEFECT-256: مدخل «الفوترة الإلكترونية» في القائمة الجانبية يبقى ظاهراً لمدير النظام والمفتاح الرئيسي مطفأ (S4 · UI)
- **الدليل:** `lib/core/permissions/screen_visibility.dart:40` يعفي مدير النظام (`bypass`) من شرط «منصة مفعَّلة»، والمزوّد `activeEInvoicePlatformProvider` صار يعيد `null` حين `!EInvoiceGate.effective`؛ فيختفي المدخل عن غير المدير وتختفي بلاطة `tx_einvoice` وخيار «الشاشة الافتراضية»، ويبقى المدخل لمدير النظام.
- **الأثر:** لا أثر تشغيلي: الشاشة التشغيلية لا تُبنى (يلفّها `EInvoiceGateScope` ويعرض بيان السبب)؛ لكنّ المدخل ظاهر لمدير النظام وحده بلا فائدة.
- **المعالجة:** إضافة معامل حكم للدالة `screenVisibleToUser` وتمريره من موضعي `auth_providers.dart` (الملف على سقف الحجم) — لم يُنفَّذ لأنه يمسّ دالة مشتركة ويحتاج إعادة توصيل ستة مواضع. الحالة: مفتوح (S4). المنفِّذ: Avalon.

## DEFECT-257: شاشة الفوترة في سجل الويب لا يلفّها `EInvoiceGateScope` (S4 · UI)
- **الدليل:** `lib/web/web_screen_registry.dart:120` يبني `EInvoicingPicposScreen` مباشرةً؛ و`databaseProvider` على الويب مُعاد توجيهه إلى `webDatabaseProvider` (`lib/web/web_providers.dart:135`) ولم يثبت لنا أنّ قراءة `einvoice_master` تعمل عليه.
- **الأثر:** على الويب تبقى الشاشة التشغيلية ظاهرة (سلوكها السابق) والمفتاح مطفأ. لم يُلفّ كي لا تُحجب شاشة قائمة بقراءةٍ لم تُثبت.
- **المعالجة:** بعد إثبات أنّ `getSettingValue('einvoice_master')` يصل إلى ويب، لفّ المدخل بـ`EInvoiceGateScope` (سطر واحد). الحالة: مفتوح (S4). المنفِّذ: Avalon.
## DEFECT-258: قائمة نظام الترميز في إعداد ETA تعرض GPC وهو مرفوض رسمياً (S3 · UI/PROTOCOL)
- **الدليل:** `lib/presentation/e_invoicing_picpos/screens/e_invoicing_picpos_screen.dart:1883-1884` (`DropdownMenuItem(value: 'GPC')`) ودليل ETA الرسمي: `itemType` «Must be GS1 or EGS».
- **الأثر:** مستخدمٌ يختار GPC فيُحفَظ في `e_invoice_configs.coding_system`؛ يرفضه الآن `EtaConfig.configProblem` برمز `unsupported_item_type` قبل أيّ شبكة (فلا أذى إرسال)، لكنّ الواجهة ما زالت تعرضه. و`e_invoicing_dao.dart:733-735` ما زال يُصدر `GPC` للصنف حين يكون الترميز GPC فيُرفَض في البنّاء برسالةٍ صريحة.
- **المعالجة:** الدفعة أ حرست الإعداد والبنّاء (اختبارات `eta_service_protocol_test` و`eta_document_builder_test`). حذف GPC من القائمة وتحويل أكواد GPC إلى GS1 (بقرار المحاسب س-7) يحتاج `lib/presentation/**` — خارج الدفعة. الحالة: مفتوح (S3). المنفِّذ: Avalon.

## DEFECT-259: فجوات حمولة مصر المتبقية بعد الدفعة أ (S3 · PAYLOAD)
- **الدليل:** `UnifiedLineItem.toMap` لا ينقل مبلغ الضريبة المحفوظ (يُعاد حسابه من `net × rate`)؛ `UnifiedInvoice.toPayload` لا ينقل خصم الفاتورة الكلي `sale.discount` (فلا `extraDiscountAmount`)؛ `parties` تحمل عنواناً نصياً واحداً (المستلم يُرسل شارعاً فقط)؛ وحدة القياس `EA` ثابتة في `e_invoicing_dao.dart:748` وكود الصنف البديل `EG-{reg}-{code}` غير مسجَّل.
- **الأثر:** على preprod قد تُرفض مستندات لهذه الأسباب. لا أثر إنتاجي (مصر `canTransmit=false`).
- **المعالجة:** البنّاء يدعم `extraDiscount` والعملة الأجنبية والضرائب المتعددة، والمحوِّل `eta_payload_adapter.dart` هو الموضع الوحيد الذي يلزم توسيعه حين تُنقل البيانات من الغلاف/الـDAO (الدفعة ب مع بيانات المالك). الحالة: مفتوح (S3). المنفِّذ: Avalon.

## DEFECT-260: بروتوكول ETA — ما لم تعالجه الدفعة أ (S3 · PROTOCOL)
- **الدليل:** دراسة التطابق §2 البنود 1 و2 و10 و22 و23 و25 و26: لا إعادة دخول بعد 401، لا معالجة 429/`Retry-After` و503 و422 `DuplicateSubmission`، لا مهلة HTTP، الاستعلام عبر `/raw` لا `/details`، أكواد خطأ الإلغاء، مهلة الإلغاء مكتوبة يدوياً، الصف العالق في `pending` لا تلتقطه المِكنسة.
- **الأثر:** لا أثر إنتاجي الآن. قاعدة المسار `/api/v1` تُركت كما هي: مجموعة Postman الرسمية تستعمل `/api/v1/documentsubmissions` أيضاً (والصفحة تذكر `/api/v1.0/`).
- **المعالجة:** تُعالَج مع التشغيل الحقيقي على preprod (الدفعة ب). الحالة: مفتوح (S3). المنفِّذ: Avalon.
## DEFECT-261: زر المساعد في شريط التابات أقل من 48 بكسل (S4 · UI)
- **الدليل:** ارتفاع ScreenTabsBar ثابت 38 (screen_tabs_bar.dart: height: 38)، فالزر الموضوع قبل جرس التنبيهات 34×34 ولا يتسع لـ48. عناصر اللوحة نفسها (إرسال/إغلاق/مسح/الإدخال/افتح الشاشة) ≥ 48 ومقيسة في ssistant_panel_test.dart.
- **الأثر:** هدف لمس أصغر من المعتمد للزر في الرأس فقط؛ الاختصار Ctrl+Shift+A بديل لوحة المفاتيح.
- **المعالجة:** يُحسم مع إعادة تصميم رأس الهيكل (تكبير الشريط أو نقل الزر)، أو في د-5. الحالة: مفتوح (S4). المنفِّذ: الدفعة د-4.

## DEFECT-262: المساعد بلا زر عند إخفاء الشريط العلوي (S4 · UI)
- **الدليل:** الزر مركَّب في ScreenTabsBar عبر 	railing، والشريط يُعرض فقط حين showTopBarProvider صحيح والتابات غير فارغة (pp_shell.dart).
- **الأثر:** من أخفى الشريط العلوي لا يرى الزر، ويبقى الاختصار Ctrl+Shift+A يعمل (بشرط وجود تركيز داخل الهيكل).
- **المعالجة:** زر عائم بديل أو مدخل في القائمة الجانبية في د-5. الحالة: مفتوح (S4). المنفِّذ: الدفعة د-4.

## DEFECT-263: من يرى المساعد معرَّف مؤقتاً بـeports_view لا برمز ssistant_access (S3 · PERMISSIONS)
- **الدليل:** لا رمز صلاحية للمساعد بعد (مؤجَّل لمصفوفة التوحيد: i_assistant_phase1_design.md §4.4). المعرِّف المؤقت في ssistant_state.dart: مدير النظام (hasSystemAdminBypass) أو حامل PermissionCodes.reportsView، وهو ممنوح في البذر للمحاسب والمدير المالي والمحاسب المتقدم ومدير الفرع، وليس للكاشير ولا للمخزن.
- **الأثر:** مدير فرع يراه ولو لم يُنصَّ على ذلك؛ ودور مخصص يمنح eports_view لأي شخص يمنحه المساعد. لا بيانات شركة تُقرأ في المرحلة 1 فالأثر محصور في ظهور الزر.
- **المعالجة:** استبدال الشرط بـssistant_access عند إضافة الرموز الثلاثة بالتسمية الموحّدة (موضع واحد: ssistantAvailableProvider). الحالة: مفتوح (S3). المنفِّذ: الدفعة د-4.

## DEFECT-265: بطاقة «حدود المساعد» تتغلب على أسئلة الاستعمال المشروعة (S4 · محتوى المعرفة)
- **الدليل:** `kb.json` البطاقة `limit.phase1_guidance_only` كلماتها المفتاحية «امنح صلاحية» و«أنشئ قيد» و«كم ربحنا» (بوزن العنوان نفسه). في التقييم الذهبي (`G-S29-fu/eg/iq`: «من يستطيع منح الصلاحيات وأين؟» بالفصحى والمصرية والعراقية) تتصدّر هذه البطاقة بثقة 0.86–1.00 على البطاقة الصحيحة `concept.cost_hidden_from_cashier`.
- **الأثر:** سؤال استعمال مشروع يُجاب بـ«لا أنفّذ…» بثقة عالية؛ المحرك المحلي (د-3) يغلق طلبات التنفيذ والبيانات قبل الاسترجاع فلا حاجة لتلك الكلمات في البطاقة أصلاً.
- **المعالجة:** د-2: إعادة صياغة الكلمات المفتاحية لأسئلة «ماذا تستطيع/هل تقرأ بياناتي» فقط. لم تُعدَّل البطاقة هنا (قيد د-3). الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-266: نص بطاقات الشاشة المولَّدة يذكر اسم الصلاحية فيطابقه الاسترجاع عرَضاً (S4 · محتوى المعرفة)
- **الدليل:** وصف كل بطاقة شاشة: «تظهر وتُفتح لمن يملك صلاحية «‹اسم›» (‹رمز›)». فسؤال عن الطابعة يطابق بطاقة `screen.templateResolution` («حسم القوالب») بتغطية 0.93 لأن وصفها يذكر «إعدادات الطابعة» (`G-X04-eg` قبل قاعدة المرساة).
- **الأثر:** جواب خارج الموضوع بثقة عالية. عالجه المحرك بقاعدة «المرساة» (بطاقة لا يرد مفهوم السؤال في عنوانها ولا كلماتها المفتاحية لا تصلح جواباً) دون تغيير البطاقات.
- **المعالجة المقترحة:** د-2: عدم فهرسة اسم الصلاحية المذكور في وصف الشاشة، أو نقله إلى حقل منفصل. الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-267: فجوات محتوى كشفها التقييم الذهبي للمحرك المحلي (S4 · محتوى المعرفة)
- **الدليل:** `packages/picpos_assistant/eval/golden_questions.jsonl`: S37 «كيف أحوّل بضاعة بين فرعين؟» (بطاقة `screen.stockTransfer` لا تذكر الفروع ولا البضاعة فتتغلب `purpose.goods_in_transit`)، S49 «كيف أضيف فرعاً جديداً؟» (بطاقة `screen.branches` لا تحمل ما يطابق «إضافة»)، S38 «أين البضاعة قبل استلامها؟»، وصيغ S27 («أنا المفروض أدفع ضريبة كام؟»، «هل يلزمني التسجيل في القيمة المضافة؟»، «شو عقوبة التأخر بتقديم الإقرار؟») لا تغطيها كلمات `limit.no_legal_advice`. وسؤال S13 وS20 وS35 وS54–S58 بلا بطاقات فيُجاب «لا أعرف» بصدق.
- **الأثر:** 17 من 79 سؤالاً إيجابياً (21.5%) لا تُجاب إجابة صحيحة: 13 تنتهي بـ«لا أعرف» و4 ببطاقة أخرى (ثلاثة منها هي DEFECT-265)؛ ولا اختلاق في الباقي.
- **المعالجة:** د-2 (بطاقات الإجراءات والتفاصيل). الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-268: حدود الاسترجاع اللفظي المحلي (S4 · LIMITATION)
- **الدليل:** تقرير د-3: (1) الأسئلة بالإنجليزية تُعطي «لا أعرف» (`G-K02-fu`)؛ (2) العبارات الإخبارية عن عطل («الطابعة مش بتطبع»، «المزامنة واقفة، أعمل إيه؟») تُطابَق بالموضوع لا بالنية فتصل إلى بطاقة موضوعية قد لا تعالج العطل؛ (3) لا ملف بلد عراقي فيُجاب «الفوترة الإلكترونية بالعراق» ببطاقة الفوترة العامة (`G-K01-iq`).
- **الأثر:** ثلاث حالات معروفة موسومة `known` في المجموعة الذهبية (مستثناة من الحساب ومعروضة في الجدول).
- **المعالجة:** د-6 (صياغة سحابية وتصنيف نيّة) وبطاقات استكشاف الأعطال S54–S57 (د-2). الحالة: مفتوح. المنفِّذ: Avalon.

## DEFECT-269: محاسب بلا `settings_view` يرى الخطوات بلا زر «افتح الشاشة» (S4 · سلوك المحرك)
- **الدليل:** `kb.json`: بطاقة `screen.fiscalYear` تتطلب `settings_view` والمحرك لا يقترح `suggestedScreenRef` إلا إن ملك المستخدم صلاحية بطاقة الشاشة؛ ومن يملك `fiscal_period_close` بلا `settings_view` يتلقى خطوات الإقفال دون زر فتح (مقيس في `assistant_wiring_test`).
- **الأثر:** تجربة ناقصة لا خطأ أمني؛ الشاشة نفسها محجوبة عنه أصلاً.
- **المعالجة:** توحيد الصلاحيات أو مراجعة بطاقات الشاشات (د-2). الحالة: مفتوح.

## DEFECT-270: المدخل العائم للمساعد قد يتداخل مع محتوى أسفل الشاشات (S4 · UI، لم يُقَس بصرياً)
- **الدليل:** نُقل مدخل المساعد من شريط التابات (38px، لا يتسع لـ48×48) إلى زرّ عائم 48×48 في زاوية المحتوى السفلية (إصلاح DEFECT-261/262)؛ لم يُشغَّل التطبيق لرؤية تداخله مع الجداول والأزرار السفلية.
- **الأثر:** محتمل: تغطية جزء صغير من محتوى بعض الشاشات حين تكون اللوحة مغلقة.
- **المعالجة:** ملاحظة المالك بعد التجربة: يغطّي زراً في سلّة نقطة البيع/البيع السريع. عولج بالزر القابل للسحب مع حفظ الموضع، وإخفائه في `ScreenId.pos` (`kAssistantFabHiddenScreens`)؛ الاختصار Ctrl+Shift+A باقٍ. الحالة: مُعالَج بدفعة الزر العائم القابل للسحب (`assistant_fab_report.md`)؛ بقي غير مقيس بصرياً: تغطيته لعناصر شاشات أخرى (DEFECT-271).

## DEFECT-271: لم يُقَس بصرياً تغطية الزر العائم لأزرار أسفل شاشات غير نقطة البيع (S4 · UI)
- **الدليل:** الإخفاء مقصور على ScreenId.pos؛ لم يُشغَّل التطبيق لفحص أزرار أسفل الجداول/النماذج في الشاشات الأخرى.
- **الأثر:** محتمل: تغطية زر في شاشة أخرى حين يكون الزر في موضعه الافتراضي؛ والمستخدم يستطيع سحبه.
- **المعالجة:** معاينة المالك؛ إضافة المعرّف إلى kAssistantFabHiddenScreens عند الحاجة. الحالة: مفتوح.

## DEFECT-272: مركز المساعدة يقول إن لوحة التحكم تعرض مبيعات اليوم والمكان الفعلي «التقارير» (S4 · UI)
- **الدليل:** help_center_screen.dart:67 مقابل permission_enforcement_registry.dart (dashboard_sales_today «غير مفعّلة»)
- **الأثر:** نص إرشادي خاطئ يضلّل المستخدم
- **المعالجة:** تصحيح النص أو بناء البطاقة. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-273: حقل users.refund_limit بلا أي استعمال وreturn_approval_threshold تُقرأ ولا شاشة تكتبها (S3 · RETURNS)
- **الدليل:** بحث نصي في lib وserver: لا قارئ للأول ولا كاتب للثاني
- **الأثر:** إعدادان ظاهران بلا أثر: يظن المدير أن سقف الاسترداد يعمل
- **المعالجة:** قرار: بناء السقف أو إزالة الحقلين من الواجهة. الحالة: مفتوح (S3). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-274: تحويل أمر الشراء convertPOToInvoice يستدعي إنشاء الفاتورة بلا userId فيُرفض عند تجاوز حد المورد حتى لمن يملك override_credit_limit (S3 · PURCHASES)
- **الدليل:** بقايا DEFECT-029 في هذا المسار (تقرير حزمة B §5-3)
- **الأثر:** رفض خاطئ لمستخدم مخوَّل
- **المعالجة:** تمرير userId ثم اختبار. الحالة: مفتوح (S3). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-275: نوع الطرف «عميل مورد» معروض في «إضافة طرف جديد» لكنه يُرفض عند الحفظ (S4 · PARTIES)
- **الدليل:** party_dao.dart (تقرير حزمة B §5-4)
- **الأثر:** خيار ظاهر لا يعمل
- **المعالجة:** إخفاؤه أو دعمه. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-276: QuotationFormPicpos وSalesOrderFormPicpos غير موصولين في lib وزر التحويل في عروض الأسعار وطلبات البيع بلا فحص صلاحية وsales_orders_convert لا يُفحص إلا في HTTP (S3 · SALES/PERMISSIONS)
- **الدليل:** تقرير حزمة B §5-5
- **الأثر:** تحويل بلا حراسة صلاحية من الواجهة المكتبية
- **المعالجة:** وصل الفحص بالواجهة. الحالة: مفتوح (S3). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-277: اختصارا F4/F5 لتعليق/استرجاع الطلب في لوحة المساعدة help_panel_overlay.dart لا يطابقان خريطة مفاتيح PicPos (F4 = الدفع) (S4 · UI)
- **الدليل:** help_panel_overlay.dart (تقرير حزمة B §5-6)
- **الأثر:** إرشاد خاطئ للكاشير
- **المعالجة:** تصحيح النص. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-278: إشعار حذف أمر شراء غير مسودة: _runAction يعيد رمي الاستثناء بلا عرض (S4 · UI)
- **الدليل:** تقرير حزمة B §5-7 (لا دليل أن الرسالة تصل المستخدم)
- **الأثر:** رفض صامت محتمل
- **المعالجة:** فحص يدوي. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-279: خيار by_weight لتوزيع التكاليف معروض مقفلاً وشاشة التكاليف المحمّلة بلا زر «ورقة جديدة» (S4 · UI)
- **الدليل:** تقرير حزمة B §5-8
- **الأثر:** خيار ظاهر مقفل بلا شرح
- **المعالجة:** شرح أو إخفاء. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-280: رسائل ظاهرة بالرمز الإنجليزي (PAYMENT_EXCEEDS_REMAINING وcustomer_required_for_credit وpermission_denied:) وبعضها نصوص خام غير موجودة في en.json (S4 · I18N/UX)
- **الدليل:** تقرير حزمة B §5-9
- **الأثر:** رسالة غير مفهومة للمستخدم
- **المعالجة:** ترجمة مركزية للرسائل. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-281: «الجرد الدوري» مخفي من PicPos والجرد الفعلي من «التقارير ← تقارير المخزون ← تقرير الجرد» (S4 · INVENTORY/UX)
- **الدليل:** تقرير حزمة B §5-10
- **الأثر:** التباس: يبحث المستخدم عن شاشة جرد
- **المعالجة:** قرار منتج: شاشة جرد مباشرة. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-282: استيراد الأصناف يقرأ بالموضع لا بالعنوان ويتخطى صفوفاً بلا رسالة (كود فارغ وبلا اسم ورصيد افتتاحي سابق) ولا زر قالب (S3 · IMPORT)
- **الدليل:** تقرير حزمة B §5-11
- **الأثر:** فقد صامت لصفوف مستوردة
- **المعالجة:** رسائل التخطي وزر قالب. الحالة: مفتوح (S3). المنفِّذ: دفعة د-2 (حزمة B).

## DEFECT-283: lib/services/error_handler.dart شيفرة ميتة على الأرجح: رسالة «الحد الأقصى في النسخة التجريبية» وقاعدة limit فيها لا تُعرض ولو فُعّلت لأخطأت بأي خطأ فيه limit أو port (S4 · CODE)
- **الدليل:** لا ملف يستورده (تقرير حزمة A §7-1)
- **الأثر:** شيفرة مضلِّلة
- **المعالجة:** حذف بعد فحص الاستيراد. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-284: category_profit_report_screen.dart:431 رسالة نجاح التصدير فيها \$path غير مستبدل (S4 · UI)
- **الدليل:** تقرير حزمة A §7-3
- **الأثر:** قد تظهر الرسالة بالرمز حرفياً
- **المعالجة:** إصلاح الاستبدال. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-285: step_link.dart:176 يقول «الإعدادات › الشبكة» وليس قسماً بهذا الاسم (القسم «ربط التطبيقات والأجهزة») (S4 · UI)
- **الدليل:** تقرير حزمة A §7-4
- **الأثر:** إرشاد خاطئ لربط الأجهزة
- **المعالجة:** تصحيح النص. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-286: help_center_screen.dart:59-60 يقول «التقارير ← القوائم المالية ← قائمة الدخل» ولا عنصر قائمة بهذا الاسم (S4 · UI)
- **الدليل:** تقرير حزمة A §7-5
- **الأثر:** إرشاد خاطئ
- **المعالجة:** تصحيح المسار. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-287: دليل docs/دليل_تثبيت_وإعداد_وربط_PicPos.md وأدلة المندوب: ادعاءات «لا QR» و«الإعدادات ← وضع الشبكة» و«التكاملات» تخالف الواجهة الحالية (S4 · DOCS)
- **الدليل:** تقرير حزمة A §7-6
- **الأثر:** وثائق تثبيت متقادمة
- **المعالجة:** مراجعة الأدلة. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-288: docs/print_manual_checklist.md: print_language و«لغة الشركة» واختبار print_company_language_test.dart غير موجودة وعبارات 58 ملم والدرج قديمة (S4 · DOCS)
- **الدليل:** تقرير حزمة A §7-7
- **الأثر:** قائمة فحص طباعة متقادمة
- **المعالجة:** تحديث القائمة. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-289: backup_restore_widget_io.dart:216 نتيجة repo.createBackup() (نسخة الأمان قبل الاستعادة) لا تُفحص: لو رجعت null تستمر الاستعادة (S2 · BACKUP)
- **الدليل:** تقرير حزمة A §7-8
- **الأثر:** استعادة بلا نسخة أمان إن فشلت: خطر فقد بيانات
- **المعالجة:** فحص النتيجة وإيقاف الاستعادة. الحالة: مفتوح (S2). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-290: BackupSettingsWidget غير مستورد في أي ملف وفيه رسالة «تمت الاستعادة بنجاح» تناقض سلوك الجدولة (S4 · CODE)
- **الدليل:** تقرير حزمة A §7-9
- **الأثر:** شيفرة ميتة مضلِّلة
- **المعالجة:** حذف أو وصل. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-291: سياسة «البيع بأقل من الرصيد»: «تحذير» و«السماح» يمرّان معاً والتنبيه «لم يُوصَّل بعد» بنص الكود نفسه (S3 · INVENTORY)
- **الدليل:** تقرير حزمة A §7-10
- **الأثر:** إعداد لا يفرّق سلوكياً بين خيارين
- **المعالجة:** بناء التمييز أو إزالة الخيار. الحالة: مفتوح (S3). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-292: «مطابقة الكل» في «إدارة المزامنة» بلا حارس صلاحية (S2 · SYNC/PERMISSIONS)
- **الدليل:** تقرير حزمة A §7-11
- **الأثر:** عملية مزامنة جماعية يطلقها أي مستخدم يصل الشاشة
- **المعالجة:** إضافة حارس صلاحية. الحالة: مفتوح (S2). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-293: ScreenId.syncConflicts بلا مدخل في القوائم وScreenId.approvals لا شاشة له (S4 · NAV)
- **الدليل:** تقرير حزمة A §7-12/13
- **الأثر:** معرّفات شاشات يتيمة
- **المعالجة:** فحص وحذف أو وصل. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-294: حارس طلبات البيانات في المساعد _isDataRequest يحجب سؤالاً مشروعاً بسبب «أعلى الفاتورة» أو «مين عدّل» (S4 · ASSISTANT)
- **الدليل:** تقرير حزمة A §7-14 وG-… (GA-logo-top-fu وGA-activitylog-who-eg)
- **الأثر:** رفض خاطئ كخارج النطاق
- **المعالجة:** تحسين الحارس في دفعة محرك. الحالة: مفتوح (S4). المنفِّذ: دفعة د-2 (حزمة A).

## DEFECT-295: تطبيق المندوب: السحابة تقبل فواتير وتحصيلات ومرتجعات ومصروفات بلا أي فحص لرموز الصلاحية، وسطح المكتب يرحّلها بـpermissionsPreVerified:true بتعليق «قبلته السحابة بصلاحيات المندوب» ولا تفعل السحابة ذلك (S2 · SECURITY/PERMISSIONS)
- **الدليل:** server/lib/src/service/sync_service.dart:553-567 (لا إشارة لرمز صلاحية) وDeviceContext بلا صلاحيات؛ lib/services/cloud_sync/cloud_document_poster.dart:191 و:287
- **الأثر:** قيود الصلاحيات الفردية (مرتجع نقدي دون اعتماد، تبديل الضريبة، سقوف الخصم...) لا تُفرض على مستندات المندوب في أي طبقة؛ القيود الموجودة قواعد عمل فقط (خط سير، حد ائتمان، can_override_price)
- **المعالجة:** قرار نموذج صلاحيات المندوب (دور بصلاحيات تفحصها السحابة أم علم أعلام) ثم إنفاذ في السحابة وتصحيح التعليق. الحالة: مفتوح (S2). المنفِّذ: خريطة الإنفاذ.

## DEFECT-296: مضيف LAN: taxRate يُقبل من جسم طلب البيع لكل سطر دون فحص ظاهر لـpos_tax_toggle (S2 · SECURITY)
- **الدليل:** lib/services/api/api_sales_handler.dart:195 (ثقة متوسطة: لم يُتتبع المسار كاملاً ولم يُجرَّب طلب فعلي)
- **الأثر:** احتمال إسقاط الضريبة بطلب مباشر
- **المعالجة:** اختبار طلب مباشر ثم فحص الرمز في المعالج أو المستودع. الحالة: مفتوح (S2). المنفِّذ: خريطة الإنفاذ.

## DEFECT-297: server/lib/picpos_cloud.dart:41: قيمة احتياطية حرفية لكلمة مرور قاعدة البيانات في CloudConfig.dbPassword بينما tokenSecret يفشل إن قصر عن 32 حرفاً (S2 · SECURITY/OPS)
- **الدليل:** server/lib/picpos_cloud.dart:41 (قيمة نائبة 11 حرفاً؛ لم تُنسخ هنا)
- **الأثر:** نشر الإنتاج بلا متغير البيئة يستعمل كلمة مرور افتراضية معروفة
- **المعالجة:** فشل مغلق عند غياب المتغير في وضع الإنتاج كما في tokenSecret. الحالة: مفتوح (S2). المنفِّذ: خريطة الإنفاذ.

## DEFECT-298: requireAmbient يمرّر حين لا يوجد مستخدم؛ والشاشة بلا رمز تُفتح؛ وسياسة تكلفة الشراء لا تفحص شيئاً بلا فاعل؛ وسجل العمليات يقبل اسم مستخدم من الجهاز فيمكن تزويره (S3 · SECURITY)
- **الدليل:** lib/core/permissions/permission_enforcer.dart:124 وغيرها (gaps_report.md §د)
- **الأثر:** أربع نقاط تمرّر في فشل آمن غير مكتمل
- **المعالجة:** مراجعة كل نقطة وتحويلها إلى رفض افتراضي للحساس. الحالة: مفتوح (S3). المنفِّذ: خريطة الإنفاذ.

## DEFECT-299: المنح المشروط cond: له ثلاثة معانٍ مختلفة بين السحابة والمضيف والهاتف (قد يكفي لاعتماد قيد من تطبيق الإدارة بينما يتطلب موافقة مدير على الكمبيوتر) (S2 · PERMISSIONS)
- **الدليل:** gaps_report.md §ج (يحتاج تأكيداً باختبار)
- **الأثر:** اتساق الصلاحيات بين الطبقات
- **المعالجة:** قرار المعنى الرسمي ثم توحيد. الحالة: مفتوح (S2). المنفِّذ: خريطة الإنفاذ.

## DEFECT-300: sales_orders_create وsales_orders_delete مسجّلان «غير مفعّلين» بينما المضيف ينفّذ العمليتين برمزَي المبيعات العامين؛ وسجل الإنفاذ الرسمي متقادم في بند sales_invoice_correct_payment (S4 · PERMISSIONS)
- **الدليل:** permission_enforcement_registry.dart مقابل معالجات المضيف
- **الأثر:** شاشة الصلاحيات تعرض مفاتيح تبدو فعّالة وليست كذلك
- **المعالجة:** تحديث السجل وربط الرموز. الحالة: مفتوح (S4). المنفِّذ: خريطة الإنفاذ.

## DEFECT-301: رسالة «يرجى إعادة فتح السنة المالية أولاً» تضلّل المستخدم: لا توجد في الكود أي وظيفة لإعادة فتح سنة مالية مقفلة (S2 · ACCOUNTING/UX)
- **الدليل:** lib/data/database/daos/accounting_fiscal_dao.dart:425؛ بحث نصي في lib لا يجد وظيفة إعادة فتح سنة (تدقيق البطاقات؛ تحقق القائد)
- **الأثر:** يُوجَّه المستخدم لإجراء غير موجود، وتتعارض الرسالة مع قاعدة «لا إعادة فتح للسنة» (proc.close_year)
- **المعالجة:** قرار: بناء إعادة فتح السنة أم تصحيح الرسالة؛ وتصحيح البطاقات الثلاث التي نقلتها. الحالة: مفتوح (S2). المنفِّذ: تدقيق البطاقات.

## DEFECT-302: صلاحية delete_posted_journal معرّفة ولا تُفحص في أي مكان (S3 · PERMISSIONS)
- **الدليل:** تدقيق البطاقات (perm.delete_posted_journal)
- **الأثر:** مفتاح بلا أثر يظهر كأنه فعّال
- **المعالجة:** ربط أو إخفاء/تسمية «غير مبني». الحالة: مفتوح (S3). المنفِّذ: تدقيق البطاقات.

## DEFECT-303: اعتماد الجرد يعمل بلا أي فحص صلاحية (S2 · INVENTORY/PERMISSIONS)
- **الدليل:** تدقيق البطاقات (ملاحظات على الكود)
- **الأثر:** اعتماد جرد يغيّر المخزون بلا حارس
- **المعالجة:** إضافة حارس بصلاحية مخصصة. الحالة: مفتوح (S2). المنفِّذ: تدقيق البطاقات.

## DEFECT-304: قسم «المالية والمحاسبة» في الإعدادات (ومنه ربط الحسابات) محروس بصلاحية settings_backup (S3 · PERMISSIONS)
- **الدليل:** تدقيق البطاقات (ملاحظات على الكود)
- **الأثر:** من يملك صلاحية النسخ الاحتياطي يصل لربط الحسابات المحاسبية: حارس مخلوط
- **المعالجة:** فصل الحارس: صلاحية إعدادات مالية مستقلة (تتفق مع توصية الشركة 12). الحالة: مفتوح (S3). المنفِّذ: تدقيق البطاقات.

## DEFECT-305: أزرار وأجزاء شاشة موصوفة بنص في الكود لا تصل المستخدم: «إلغاء» للشيك الصادر، إلغاء تطبيق التكاليف المحمّلة، وشريط «آخر نسخة ناجحة» في شاشة النسخ الاحتياطي (موجود في أداة غير مستخدمة) (S4 · UX)
- **الدليل:** تدقيق البطاقات (card_audit.csv: cheque_lifecycle وlanded_cost وbackup_failed)
- **الأثر:** نصوص ميتة في الكود تضلّل كتّاب المحتوى
- **المعالجة:** حذف النصوص الميتة أو توصيلها. الحالة: مفتوح (S4). المنفِّذ: تدقيق البطاقات.

## DEFECT-306: المنح المشروط cond:<code> يُعدّ منحاً كاملاً في السحابة ومنفّذ أوامر الإدارة: مستخدم بمنح مشروط لـapprove_journal يعتمد قيداً من تطبيق الإدارة بلا موافقة مدير (S2 · PERMISSIONS/SECURITY)
- **الدليل:** اختبارات توصيف مُشغَّلة: server/lib/src/service/admin_service.dart:47 (AdminUser.has) وlib/services/admin_commands/admin_command_executor.dart:220 (userHasPermission فقط)؛ roleHasPermission يعيد true لأي صف دور؛ القائمة الواقعية [X, cond:X] تجعل تطبيق الكاشير أيضاً يعدّه ممنوحاً كاملاً. على سطح المكتب يحتاج المستخدم نفسه موافقة مدير وعلى LAN 403 approval_required.
- **الأثر:** تجاوز لمعنى المنح المشروط عبر الهاتف/السحابة (المخفِّفات: الجهاز الموثوق وفحص الصانع والمراجعون على القيود: لم تُشغَّل).
- **المعالجة:** فحص المنفّذ بـuserHasUnconditionalPermission ثم السحابة ثم الكاشير؛ لا تُطبَّق قبل اعتماد مكتوب من الشركة وتقرير قبل/بعد (من يملك منحاً مشروطاً اليوم). الحالة: مفتوح (S2). المنفِّذ: sec-b.

## DEFECT-307: تحديث DEFECT-306 بعد قياس المخفِّفات: تبقى «عالية» إجمالاً وتنخفض إلى «متوسطة» لاعتماد القيد وحده (maker-checker يرفض اعتماد من أنشأ القيد بنفسه، لكن لا حد مبلغ ولا مراجعين، والقيد بلا منشئ ينفَّذ)؛ وغياب maker-checker في reject.sales_return_draft وleave.reject وpayroll.reject (S2 · PERMISSIONS/SECURITY)
- **الدليل:** اختبارات مُشغَّلة test/integration_devices/cond_grant_mitigations_test.dart (37) وserver/test/cond_grant_mitigations_test.dart (12+1 skip)؛ التفاصيل في .agents/qa/cond_grant_mitigations_report.md؛ الجهاز الموثوق يحمي من المهاجم الخارجي لا من صاحب المنح على هاتفه المقترن؛ قاعدة SoD بلا مستدعٍ وcreate_journal ليس رمز صلاحية.
- **الأثر:** الأوامر الإدارية المالية الأخرى بلا منع للصانع من الاعتماد؛ ومبلغ بلا سقف.
- **المعالجة:** ضمن قرار الشركة (معنى المنح المشروط) + مراجعة maker-checker لباقي أوامر الإدارة + تفعيل SoD أو إزالته. الحالة: مفتوح (S2). المنفِّذ: sec-c.

## DEFECT-308: المصروف السريع على مضيف الشبكة يأخذ الخزينة من جسم الطلب (شرطها أن تكون نقدية فقط) بلا فحص انتمائها إلى فرع المستخدم؛ وDELETE /api/expenses/{id} يقبل أي مُعرِّف حركة ومنه سندات القبض فيعكسها بالإشارة الخطأ فيُضاعف فرق الخزينة 2× (S2 · TREASURY/SECURITY)
- **الدليل:** lib/services/api/data/api_data_expenses.dart:72-84 (safeId من الجسم) و:172-188 (deleteExpense)؛ تعليق صريح في treasury_reports_dao.dart:~365-376: «الشاشة محميّة بالصدفة لا بالتصميم... DELETE /api/expenses/{id} يقبل أيَّ مُعرِّف ومنه سندات القبض»؛ /api/op-expenses يقبل أي خزينة والمستخدم الافتراضي 1 (:453-459, :490) (مصفوفة v2: scope_checks.md).
- **الأثر:** كاشير فرع يسجّل مصروفاً على خزينة فرع آخر؛ حذف سند قبض بطلب مباشر يفسد رصيد الخزينة.
- **المعالجة:** حصر الحذف في حركات «مصروف» وفحص انتماء الخزينة للفرع؛ الإصلاح الضيق للحذف لا يغيّر منحاً؛ فحص النطاق ضمن قرار الشركة. الحالة: مفتوح (S2). المنفِّذ: مصفوفة v2.

## DEFECT-309: settings_scale تفتح شاشة الميزان بكل عملياتها دون فحص داخلي (تعريف الأجهزة وبيانات الاتصال وفيها كلمة مرور FTP، الترحيل، مسح الذاكرة، بادئات الباركود)، وجدول الأجهزة بلا عمود فرع (S3 · PERMISSIONS)
- **الدليل:** scale_tables.dart:9-39؛ مصفوفة v2 scope_checks.md (ثقة: قراءة).
- **الأثر:** من يملك «عرض الإعدادات» وحده يغيّر بادئات باركود الميزان؛ ترحيل الميزان ممكن بصلاحية التصدير.
- **المعالجة:** ضمن فصل صلاحيات الميزان (توصية الشركة 26) وإضافة نطاق فرع. الحالة: مفتوح (S3). المنفِّذ: مصفوفة v2.

## DEFECT-310: جواب المساعد لكشف الحساب يدمج بطاقة «انظر أيضاً» المكررة (screen.party_statement) فتتكرر الخطوات وتظهر خطوة عنوانها «— أين أجد كشف حساب العميل أو المورد؟» (S3 · ASSISTANT/UX)
- **الدليل:** لقطة المالك لنسخة التجربة v4 (9-12): خطوات 1-3 من البطاقة الجديدة ثم «— أين أجد…» كخطوة 4 ثم خطوات 5-7 من البطاقة القديمة؛ الكود: packages/picpos_assistant/lib/src/local_retrieval_engine.dart:566-592 (دمج بطاقة ثانية قريبة وإضافة عنوانها كخطوة).
- **الأثر:** جواب طويل مكرر يُربك المستخدم؛ سببه إضافة بطاقتي report.* مع بقاء screen.party_statement قريبة منهما.
- **المعالجة:** حين تحمل البطاقة الأولى action لا تُدمج بطاقة ثانية؛ وفحص كل بطاقتي report.* مقابل screen.*. الحالة: مفتوح (S3). المنفِّذ: دفعة dl-b3.

## DEFECT-311: الزر العائم للمساعد يبقى ظاهراً فوق نص اللوحة وهي مفتوحة (دائرة رمادية على حافتها اليسرى تغطي نص الجواب) (S4 · ASSISTANT/UX)
- **الدليل:** لقطة المالك لنسخة التجربة v4 (دائرة رمادية نصف مقطوعة على حافة اللوحة عند منتصفها). يحتاج تأكيداً بالكود.
- **الأثر:** يحجب أجزاء من الجواب.
- **المعالجة:** إخفاء الزر العائم أو إبعاده ما دامت اللوحة مفتوحة. الحالة: مفتوح (S4). المنفِّذ: دفعة dl-b3.

## DEFECT-312: زر المساعد لكشف حساب المورد ولكشف الحساب بلا طرف يفتح «مركز التقارير» (فئة العملاء/الموردين) ولا يفتح شاشة كشف الحساب، بينما كشف حساب العميل بطرف يفتحها (S2 · ASSISTANT)
- **الدليل:** لقطات المالك لنسخة v5 (10-12): «كشف حساب المورد شركة النور من 1/1 لحد 31/1/2026» وإشعار اللوحة يقول «فُتح كشف حساب المورد» لكن الشاشة المعروضة مركز التقارير على «تقارير الموردين»؛ وكذلك «كشف حساب نقدي من أول الشهر» (بلا طرف) فتح «تقارير العملاء»؛ بينما كشف العميل بطرف («عميل نقدي») فُتح الشاشة نفسها. ثغرة في دفعة ج1.
- **الأثر:** الزر يخدع المستخدم بإشعار نجاح والشاشة غير المطلوبة
- **المعالجة:** فحص مسار actionWith لمدخلي cust_statement وsup_statement في reports_picpos_catalog_sales_inventory.dart وتجربة المورد/بلا طرف بالكتالوج الحقيقي؛ دفعة fix-sup. الحالة: مفتوح. المنفِّذ: لقطات المالك.

## DEFECT-313: منتقي الفترة (نص التاريخ) في showDateRangePicker يرفض كتابة dd/MM/yyyy ويعرض «التنسيق...» بالأحمر ويتوقع الأرقام الهندية بصيغة سنة/شهر/يوم (S3 · UX)
- **الدليل:** لقطة المالك (10-12): نافذة «اختيار النطاق/النطاق الزمني»: تاريخ البدء «01/10/» بإطار أحمر وبجانبه «التنسيق...»، وتاريخ النهاية يظهر «٢٠٢٦/١٢» بأرقام هندية؛ يؤثر على 30+ شاشة تستعمل showDateRangePicker (القوائم المالية، الدفتر، كشف الحساب، المبيعات...).
- **الأثر:** المستخدم لا يستطيع كتابة التاريخ بالصيغة المألوفة ولا يفهم المطلوب
- **المعالجة:** تعريف MaterialLocalizations مخصّص (أرقام لاتينية ويوم/شهر/سنة ويقبل الصيغ المألوفة) على مستوى التطبيق؛ دفعة fix-date. الحالة: مفتوح. المنفِّذ: لقطات المالك.

## DEFECT-314: كشف حساب «عميل نقدي» لا يُظهر حركات رغم وجود فواتير مبيعات باسمه (SINV-1..SINV-6) داخل الفترة المختارة (S2 · SALES/ACCOUNTING)
- **الدليل:** لقطات المالك (10-12): كشف حساب عميل نقدي من 1/10 إلى 9/12/2026: الرصيد صفر وجدول الحركة بلا صفوف؛ وفي «الاستعلام عن فواتير المبيعات» ست فواتير للعميل «عميل نقدي» بتواريخ 2026-10-31 إلى 2026-11-10 مدفوعة بالكامل. يحتاج تحقيقاً: هل فواتير النقدي بلا معرّف عميل؟ أم الكشف يعرض الذمم فقط؟
- **الأثر:** كشف الحساب لا يطابق توقع المالك لحركة العميل النقدي
- **المعالجة:** تحقيق قراءة فقط ثم قرار. الحالة: مفتوح. المنفِّذ: لقطات المالك.

## DEFECT-315: الاسم الحر لا يُطبع على فاتورة بيع سريع بلا عميل (S3 · PRINT)
- **الدليل:** sales_repository_print_data.dart:134-136 يعبّئ الاسم الحر فقط عند isCashCustomer(customerId) وهي خاطئة للمعرّف الفارغ؛ adhocCustomerName يُمرَّر لنموذج الطباعة ويتوقف الظهور على القالب (لم تُفحص القوالب).
- **الأثر:** فاتورة بلا عميل وباسم حرّ قد تطبع بلا الاسم
- **المعالجة:** يُحلّ تلقائياً للفواتير الجديدة بعد قرار «كل بيع نقدي على عميل نقدي» (تصميم D:\qa\cash_link)؛ وللقديمة سطر واحد في الطباعة بعد موافقة المالك. الحالة: مفتوح، مؤجَّل لحزمة الربط.

## DEFECT-316: نافذة اختيار نطاق الفترة تظهر بملء الشاشة على سطح المكتب (S3 · UI)
- **الدليل:** لقطة المالك لـv7؛ سبب من مصدر Flutter 3.41.2: وضع التقويم يضبط الحجم من MediaQuery فلا ينفع builder.
- **الأثر:** نافذة غير مألوفة وتخرج عن نمط النوافذ
- **المعالجة:** مُصلَح: showPicposDateRangePicker المركزية (560×560) في 18 ملفاً وحارس بنيوي؛ تبقى 12 شاشة مجمَّدة تحت screens/**. الحالة: مُصلَح (commit 9a5a0e93).

## DEFECT-317: كشف أي عميل يُرَدّ له نقداً من نقطة البيع يعرض المرتجع دائناً ويستثني سند الردّ فيظهر رصيد دائن غير حقيقي (S3 · ACCOUNTING)
- **الدليل:** party_transactions_dao.dart:231-237 (ملاحظة من تحقيق ربط النقدي: خارج النطاق، لم يُغيَّر).
- **الأثر:** رصيد دائن وهمي في الكشف لعميل ردّ إليه نقداً
- **المعالجة:** قرار محاسب (س3 في أسئلة المحاسب) قبل أي تعديل. الحالة: مفتوح.

## تحديث حالات (10-12-2026)
- **DEFECT-312 (كشف المورد/بلا طرف يفتح مركز التقارير):** مُصلَح (commit 75d871b8)، السبب سباق ترتيب مع popUntil.
- **DEFECT-313 (كتابة التاريخ في نافذة النطاق):** مُصلَح (commit 3393a4ce).
- **DEFECT-314 (كشف عميل نقدي بلا حركات):** مُصلَح بقراءة الفواتير بلا عميل (commit e0d17c8a)؛ قرار المالك: كل بيع نقدي يُسجَّل على سجل «عميل نقدي» (الخيار أ): تصميم وتحليل أثر في D:\qa\cash_link، بانتظار أسئلة المحاسب.
- **DEFECT-306 والضريبة (أ+ج) وحذف المصروف:** مُصلَحة في التطوير فقط كإجراءات انتقالية مرفوضة-آمنة (بحسب ثالثاً-4 في ردّ الشركة)، بانتظار اعتماد الشركة وتقرير الأثر وخطة رجوع مجرَّبة؛ حذف المصروف لا يحقق بعد شرط الوردية الحالية والفرع والعكس المحاسبي (أولاً-2).

## DEFECT-318: ترميز ملف الاختبار cash_link_walk_in_rule_test.dart مشوَّه في الفرع (S4 · TEST)
- **الدليل:** أفاد عامل الدفعة ج1 أن ترميز الملف مشوَّه في الرأس (بعد دفعة ب1) ولم يُصلَح؛ لم أتحقق بنفسي من موضع التشويه.
- **الأثر:** نصوص عربية في اختبار قد تظهر مشوَّهة في التقارير؛ لا أثر وظيفي معروف.
- **المعالجة:** فحص الملف وإصلاح الترميز (UTF-8 دون BOM) في أول دفعة تمسّه. الحالة: مفتوح.

## تحديث (10-12-2026)
- **DEFECT-315 (الاسم الحر في الطباعة) و317 (رصيد دائن وهمي لعميل ردّ إليه نقداً):** مُصلَحان في دفعة ج1 (مدموجة، الربط النقدي مشغَّل افتراضياً، مفتاح طوارئ للرجوع).
- **الضريبة للصنف الصفري غير المعفى وحذف المصروف بعد إغلاق الوردية:** مُصلَحان في دفعة الأمن (مدموجة) بقرار الشركة (الضريبة: النسبة الفعلية وحدها؛ المصروف: عكس محاسبي بعد الإغلاق بإثبات موافقة، والسبب إلزامي).

## DEFECT-319: عمود «الفاتورة الأصلية» في شاشة مرتجع المبيعات يعرض المستند نفسه ويكتب «ارتجاع جزئي» للمرتجع بلا فاتورة (S4 · UI)
- **الدليل:** لقطات المالك (v9 وv10): المرتجع SRET-2 وSRET-3 يعرضان الفاتورة الأصلية SRET-2/SRET-3 (المستند نفسه) و«ارتجاع جزئي» مع «نوع المرتجع: بلا فاتورة»؛ السبب في sales_dao.dart:834-839 (يضع رقم المستند أصلاً ويُهمل isFullReturn) بحسب تحليل عامل الإصلاح.
- **الأثر:** عيب عرض فقط؛ لا أثر على القيود ولا الأرصدة ولا الكشوف.
- **المعالجة:** قرر المالك تركه مؤقتاً ليُفهَم سلوكه في التجربة؛ الإصلاح لاحقاً (عرض «بلا فاتورة» وإخفاء «ارتجاع جزئي»). الحالة: مفتوح، معروف.

## تحديث (11-12-2026)
- **المرتجع النقدي بلا عميل على «عميل نقدي»:** تحقق المالك من v10: المرتجع SRET-3 يظهر بالعميل «عميل نقدي»، وكشفه يعرض سطر مرتجع دائن وسطر رد نقدي مدين والصافي صفر، وحركة الخزينة تُقرأ «رد مرتجع نقدي — عميل نقدي»، ومجموع الصندوق 744.40 متسق مع الحركات.

## تحديث (12-12-2026): الدفعة SEC-1 (الصلاحيات والإعدادات والسحابة)
- **DEFECT-297 (كلمة مرور احتياطية حرفية لقاعدة السحابة):** الوصف في السجل لم يكن يطابق الكود: كلمة المرور الحرفية تُرجَع فقط مع العلم الصريح `PICPOS_ALLOW_DEV_DEFAULTS=true`، وغيابها يوقف الإقلاع برمز 78. والعبارة «tokenSecret يفشل إن قصر عن 32» كانت خاطئة: المفتاح القصير كان يُستبدل بعشوائي بصمت. استُكمل في SEC-1: علم التطوير يُرفض حين يُربط الخادم بغير الجهاز المحلي أو مع `DB_SSL=true`، ومفتاح الجلسات الغائب أو الأقصر من 32 يوقف الإقلاع برمز 78 (وضع التطوير المحلي وحده يولّد مفتاحاً)، وكل الأسرار تُحسم قبل أول محاولة اتصال بالقاعدة. الدليل: `server/test/sec1_cloud_boot_refusal_test.dart` (اختبارات على مستوى العملية وعلى مستوى الإعداد، بلا حاجة إلى PostgreSQL). الحالة: مُصلَح في الفرع `lane/sec1` (غير مدموج، غير منشور).
- **ن-18 (مستخدم بلا دور):** المسار الخامد في `permission_grant_mode.dart` قُلب إلى «لا شيء»، وإنشاء مستخدم بلا دور ونزع الدور مرفوضان في واجهة المضيف والمستودع المحلي ومسار إعادة ضبط مدير النظام. الدليل: `test/integration/sec1_host_enforcement_test.dart` و`test/structural/sec1_no_role_dormant_path_test.dart`. الحالة: مُصلَح في الفرع، غير مدموج.
- **ن-13/ن-46 (الإثبات يرفع غير الممنوح):** البوابة العامة وحارس السعر والخصم يقبلان الإثبات لصاحب المنح فقط (المشروط، أو الكامل فوق سقفه في حارس السعر)، ولا يستهلكانه لغير الممنوح. الحالة: مُصلَح في الفرع، غير مدموج.
- **ن-14 (الإعدادات الحساسة):** أربع مجموعات (الضريبة، العملة، سياسة البيع، سياسة الائتمان) تشترط رمزها القائم منحاً غير مشروط، مع تدقيق قبل/بعد. الحالة: مُصلَح في الفرع، غير مدموج.
- **ما لم يُشغَّل:** اختبارات PostgreSQL (المحرك مغلق)، والفحص البصري، والهاتف. التفاصيل في `.agents/qa/sec1_report.md`.

## DEFECT-320: صف منح فردي كان يقوم مقام الدور: مستخدم بلا دور يملك الصلاحية المسماة في `user_branch_permissions` (S2 · PERMISSIONS)
- **الدليل:** `permissions_branch_resolver.dart:126` (صف `allow` يكفي وحده) و`permission_grant_mode.dart:47` (يرجع «منح كامل» قبل قراءة الدور). فالقول إن «المستخدم بلا دور مرفوض اليوم» لم يكن صحيحاً لمن له صف منح فردي.
- **الأثر:** مستخدم بلا دور ينفّذ العملية الممنوحة فردياً على المضيف وعلى سطح المكتب، خلافاً لقرار «بلا دور = بلا صلاحيات».
- **المعالجة:** `permissions_dao.dart` يرفض من لا دور فعلي له (لا دور عام ولا مجموعة فرع) قبل المحلِّل، في فحص الصلاحية وفي قائمة الرموز. الدليل: اختبار «صف منح فردي لا يقوم مقام الدور». الحالة: مُصلَح في الفرع `lane/sec1`، غير مدموج. **تغيير سلوك:** مستخدم قديم بلا دور وله منح فردية يفقدها حتى يُسند له دور.

## DEFECT-321: `PUT /api/users/<id>` بدور فارغ ينزع دور أي مستخدم، ومنهم مدير النظام الأصلي؛ و`updateUserInfo` ينزع الدور بصمت إن استُدعي بلا دور (S2 · PERMISSIONS)
- **الدليل:** حارس مدير النظام في `api_data_users_roles.dart` كان يفحص الدور غير الفارغ فقط (`newRoleId != null && ...`)، و`user_dao.dart` يكتب `role_id` دائماً ولو كان المعامل غائباً. وإعداد الخادم (`server_setup_writer.dart:371`) يمرّر دوراً قد يكون فارغاً إن لم يُعثر على اسمه.
- **الأثر:** انغلاق (مستخدم بلا صلاحيات) لا توسيع؛ وعلى مدير النظام الأصلي يعني فقدان الإدارة.
- **المعالجة:** رفض بـ400 `role_required` في الواجهة، واستثناء `UserRoleRequiredException` في المستودع المحلي عند نزع دور قائم. الحالة: مُصلَح في الفرع، غير مدموج.

## DEFECT-322: سجل النشاط المدفوع بلا جلسة لا تُوثَّق هويته (S3 · AUDIT)
- **الدليل:** `POST /api/activity-logs/push` معفى من فحص الصلاحية، والوسيط لا يشترط جلسة على المسار. بعد SEC-1: مع جلسة يُكتب صاحبها فاعلاً ويُحفظ الادعاء المخالف نصاً في الوصف؛ وبلا جلسة يُحفظ السطر بما ادعاه ويُوسَم «هوية غير موثَّقة بجلسة».
- **الأثر:** حامل رمز جهاز مقترن بلا جلسة يكتب سطراً باسم أي مستخدم؛ السطر موسوم لكنه غير مرفوض (رفضه يُسقط أحداث ما قبل الدخول والسجلات المعاد دفعها بعد الخروج).
- **المعالجة المقترحة:** توقيع السطر عند إنشائه على الجهاز (يحتاج تغيير بروتوكول الطابور)، أو رفض غير الموسوم لأحداث بعينها. الحالة: مفتوح، معروف.

## DEFECT-323: موافقة فرق الوردية وعكس مصروف الوردية المغلقة تستعملان الإثبات موافقةً مستقلة لا بديلاً عن منح، والمنح المشروط على `pos_expense_delete` قد يستهلك الإثبات مرتين (S3 · PERMISSIONS)
- **الدليل (قراءة كود، لم يُشغَّل):** `api_data_expenses.dart:178` يمرّ بالبوابة العامة ثم `expense_delete_policy.dart:120` يستدعي `ApprovalGate.authorise` ثانية للطلب نفسه؛ وبلا مفتاح `X-Idempotency-Key` تُحسب البصمة عشوائية في كل استدعاء (`approval_proof.dart:252-256`)، فالاستدعاء الثاني يرى الإثبات مستعملاً لعملية أخرى.
- **الأثر المحتمل:** صاحب منح مشروط على حذف المصروف لا يستطيع عكس مصروف وردية مغلقة بطلب بلا مفتاح تكرار. لا توسيع امتياز.
- **المعالجة المقترحة:** تمرير قرار البوابة الأول إلى السياسة بدل استدعاء ثانٍ. الحالة: **مؤكَّد ومُصلَح (دفعة S-TAX-2/S-EXP-2)**: أُثبت بالاختبار `test/integration/tax2_expense_scope_sync_report_test.dart` (صاحب منح مشروط يعكس بإثبات واحد بلا مفتاح تكرار؛ الطفرة بلا تخزين البصمة تفشله). الإصلاح: `ApprovalGate.fingerprint` يخزّن بصمة العملية لكل كائن طلب فيُعدّ استدعاء السياسة بعد البوابة إعادةً لا استعمالاً ثانياً.

## DEFECT-324: شاشة المخزون المحلية على سطح المكتب غير محروسة بصلاحية عرض حركة المخزون ولا بنطاق المستودع (S2 · SEC)
- **الدليل:** لقطة المالك (v13): المستخدم mahmoud بدور «موظف مخزن» يرى تبويبي «حركة الأصناف» و«أرصدة المستودع»؛ وتقرير SEC-3 يقرّ بأن الحراسة على المضيف والسحب وجداول الويب فقط.
- **المعالجة:** حراسة التبويبين بـstock_view وinventory_view ونطاق المستودع في الشاشة المحلية (دفعة تالية؛ إن كان الملف مجمَّداً فيُكتب ذلك).

## DEFECT-325: نسخ الإغلاق الاحتياطي يفشل برمز 26 على القاعدة المشفَّرة (S1 · BACKUP) - مُصلَح في bkp1
- **السبب:** مفتاح النسخ متغيّر عام يُضبط أثراً جانبياً لفتح الاتصال؛ حين لا يُفتح الاتصال في العملية والملف المحلي مشفَّر يُفتح بلا مفتاح (SQLITE_NOTADB). بدأ مع 7e1fcbcf (2026-11-18). 13 حادثة بين 9 و12 ديسمبر؛ لا نسخة احتياطية في Documents\backups.
- **الحالة:** مُصلَح ومدموج (7a238aae)؛ لم تُتحقق الاستعادة على بيانات المالك الحية.

## DEFECT-326: في وضع PostgreSQL يُنسخ ملف SQLite المحلي لا بيانات PostgreSQL (S2 · BACKUP)
- **الدليل:** main.dart:223-233 لا يفتح الاتصال المحلي في وضع PostgreSQL والنسخ عند الإغلاق يستهدف الملف المحلي المشفَّر.
- **الأثر:** نسخة لا تحمل البيانات الفعلية في ذلك الوضع؛ قرار منتج: تعطيل الخيار أو أخذ pg_dump.

## DEFECT-327: شاشة المنح الفردي: فشل صامت وعدم تحديث بعد التأكيد في تجربة المالك الحية (S2 · UI)
- **الحالة:** لم يُعاد إنتاجه في الاختبارات؛ أُصلح المسار الصامت (حوار باقٍ) والتحقق من مطابقة الصف؛ السبب الفعلي في قاعدة المالك ينتظر تجربة v14 التي ستُظهر نص الخطأ.

## تحديث (13-12-2026)
- **SEC-1 وSEC-3 وREP-1 وS-TAX-2 وS-EXP-2:** مدموجة في الرأس؛ نتائج الاختبارات الخمسة (ASM-1) جاهزة وتُرسَل لمعاذ بعد تجربة الهاتف الحقيقي بقرار المالك.

## DEFECT-328: تطبيق المخازن لا يعرف رمز الخطأ cost_required فيعرض رسالة «خطأ غير معروف» (S3 · MOBILE)
- **الدليل:** اختبار mobile_warehouse/test/domain_errors_test.dart يفشل منذ ما قبل دفعة URG-1: الرمز cost_required موجود في lib/services/api/m1_wh لكنه غائب عن kDomainCodes في تطبيق المخازن.
- **الأثر:** حين يرفض المضيف حركة بسبب سياسة التكلفة الصفرية يرى أمين المخزن رسالة عامة بدل سبب مفهوم.
- **المعالجة:** إضافة الرمز ورسالته إلى kDomainCodes (دفعة لتطبيقات الهاتف).

## DEFECT-329: test/unit/db_key_migration_test.dart يفشل تحت حمل التشغيل الكامل وينجح منفرداً (S3 · TEST)
- **الدليل:** فشل «نسخة قديمة مستعادة (مفتاح مشتقّ) تُفتح ثم تُعاد تشفيرها بالجديد» ضمن تشغيل test/unit الكامل ونجح عند تشغيله وحده (exit=0).
- **المعالجة:** تحقيق في حساسية الاختبار للزمن أو للموارد المشتركة؛ لا أثر إنتاجي معروف.

## DEFECT-330: زر «حذف» لكل صف في تبويب «الصادر» بإدارة المزامنة يحذف صفاً غير مُرسَل (S2 · SYNC)
- **الدليل:** ظهر أثناء دفعة URG-1؛ لم يُلمس لأنه يحتاج قراراً (أحرسه بسبب مسجَّل أم أُخفيه).
- **التوصية:** حراسة بسبب مسجَّل في سجل التدقيق.

## DEFECT-331: نص حوار المكتب لإلغاء ربط هاتف المخازن ما زال يقول إن الهاتف سيمسح بياناته المحلية (S3 · UI)
- **الدليل:** lib/presentation/settings_picpos/widgets/warehouse_devices_body.dart: «سيُمسح هاتف المخازن «{name}» من بياناته المحلية عند أول اتصال.» بينما صار الهاتف يحتفظ بالعمليات غير المُرسَلة (URG-1).
- **المعالجة:** تعديل النص ليطابق السلوك، ثم تحديث بطاقة المساعد proc.unlink_device إن تغيّر النص المثبَّت.

## تحديث (14-12-2026)
- **مدموج ومتحقَّق:** LITE-1 (فرض الإصدار)، STAB-1 (رقم الطلب ونقدية الوردية)، SEC-4 (شاشات المخزون المحلية؛ العيب 324 مُصلَح عدا الشاشتين المجمَّدتين)، URG-1 (مطابقة الكل، الرصيد الافتتاحي، فك ربط المخازن)، D3 (تحقيق أداء PostgreSQL: تقرير فقط).
- **مفتوح من D3:** 362 استعلاماً للبيع الواحد على PostgreSQL، التوصيات الست في .agents/qa/pgperf_report.md؛ لا تُنفَّذ قبل «لايت».

## DEFECT-332: إنشاء سنة مالية من جهاز عميل يُكتب في قاعدته المحلية فقط ولا يصل إلى المضيف (S2 · SYNC/ACCOUNTING)
- **الدليل:** lib/data/repositories/drift_accounting_repository.dart (createFiscalYear) بلا فرع للعميل؛ رصده تصميم رمز تفعيل السنة (D:\qa\design_activation\design.md). بعد FYA-B يرفض المستودع الإنشاء على العميل صراحةً (preflight)، لكن مسار الإنشاء التلقائي في «لايت» والتشغيل الأول لم يُفحص على العميل.
- **المعالجة:** فحص مسارات الإنشاء التلقائي على جهاز عميل ضمن دفعة المزامنة.

## DEFECT-333: المزامنة الواردة تقبل رصيد صنف افتتاحياً بلا قيد محاسبي على المضيف (S2 · ACCOUNTING)
- **الدليل:** postStockAdjust وpostProduct القديمان يمرّران strictOpeningPosting:false (J2-a/J2-b) كي لا ينكسر دفع الرصيد من جهاز لمضيف ناقص الربط.
- **المعالجة:** رفض مع رسالة واضحة للمرسِل وتسجيل في طابور التعارض بدل القبول الصامت (دفعة المزامنة).

## DEFECT-334: شاشة تسوية الضريبة المجمَّدة تقارن بـ0.01 رغم أن المساعدات بالوحدات الصغرى جاهزة (S3 · ACCOUNTING/FROZEN)
- **الدليل:** lib/presentation/screens/reports/vat_reconciliation_screen.dart:169,183,196؛ والمساعدات outputHasDifference وinputHasDifference وhasDifference في vat_reconciliation_difference.dart جاهزة (J2-c).
- **المعالجة:** إذن المالك بتعديل هذا الملف المجمَّد تحديداً ثم استبدال المقارنة بالمساعدات.

## DEFECT-335: شاشة الجرد المجمَّدة تنادي finalizeAudit(auditId) بلا هوية المستخدم فلا يعمل فحص النطاق عند الاعتماد، وتعرض «المتوقع» بالرصيد العام لا برصيد المخزن (S2 · INVENTORY/FROZEN)
- **الدليل:** تقرير J2-b: الاعتماد عبر الشاشة الحالية لا يمرّ بـfinalizeStockAuditForUser؛ والتسوية نفسها صحيحة لأنها تُحسب طازجة عند الاعتماد.
- **المعالجة:** إذن المالك بتعديل شاشة الجرد المجمَّدة: اختيار المخزن ومعاينة الفروق بالقيمة (previewStockAudit جاهز) واستدعاء finalizeStockAuditForUser.

## DEFECT-336: بطاقتا المساعد proc.unlink_device وproc.c_create_fiscal_year أُعيدت كتابتهما دون توقيع المحاسب (S3 · ASSISTANT)
- **الدليل:** كتبهما القائد لتطابقا الكود الجديد بعد URG-1 وFYA-C (المراسي تفشل بغير ذلك)؛ كلتاهما risk:high وغير موقَّعتين.
- **المعالجة:** تُدرجان في وثيقة التوقيع الثانية القادمة قبل التحويل إلى سياسة neutral.

## DEFECT-337: تبويب «البيع» في تطبيق الكاشير يبقى يعرض «يجب تأكيد وردية مفتوحة قبل الدفع» بعد فتح الوردية من تبويب «الوردية» حتى الضغط على زر المزامنة (S3 · MOBILE/UX)
- **الدليل:** تجربة هاتف DNP NX9 مع v20 بتاريخ 15-12-2026: فُتحت الوردية #4 (النقد الافتتاحي 100) وظهرت تفاصيلها في تبويب الوردية، ثم بقيت رسالة الدفع الحمراء في تبويب البيع إلى أن ضُغط زر المزامنة. لقطات في D:\qa\phone_pairing\ (phone_010 إلى phone_012).
- **المعالجة:** إعادة قراءة حالة الوردية عند الانتقال إلى تبويب البيع أو فور نجاح فتح الوردية (mobile_pos).

## DEFECT-338: رسالة «اطلب من مدير الفرع إغلاق وردية الجهاز السابق» غامضة، وحوار الإغلاق القسري يعرض قائمة اختيار فارغة ويقول «يُعطَّل الجهاز السابق» دون تحديد أي جهاز (S3 · UX/SAFETY)
- **الدليل:** تجربة 15-12-2026: لا تذكر الرسالة صاحب الوردية ولا أن الإغلاق العادي بالعد الفعلي هو الأسلم، وأُغلقت وردية mahmoud بنقد معدود 0 فسُجّل عجز 69.90 على موظف المخزن (بيانات تجريبية)؛ وحوار الإغلاق القسري يعرض «ويُعطل الجهاز السابق» مع قائمة فارغة.
- **المعالجة:** عرض صاحب الوردية والجهاز المرتبط ونقدها المتوقع قبل الإغلاق، ورسالة تشرح ما سيحدث بالتحديد، ومنع إدخال 0 دون تأكيد صريح عند وجود نقد متوقع.

## DEFECT-339: رقم الفاتورة على إيصال تطبيق الكاشير يظهر «T1-POS-1-الف» بلاحقة عربية غير رقمية (S3 · MOBILE/NUMBERING، لم يُتحقق من قاعدة الترقيم)
- **الدليل:** لقطة phone_016 بتاريخ 15-12-2026 (إيصال بيع نقدي 15.00). لم أتحقق هل اللاحقة تسلسل حروف مقصود أم عرض خاطئ لرقم، ولم أطابقه بقائمة فواتير المكتب.
- **المعالجة:** مطابقة الرقم بقائمة فواتير المكتب وقاعدة ترقيم فواتير الأجهزة الطرفية.

## DEFECT-340: قائمة «هواتف الإدارة المقترنة» في المكتب لا تتحدّث بعد أن يقترن الهاتف، فتبقى (0) وهو مقترن فعلاً في السحابة (S2 · DESKTOP/UX)
- **الدليل:** تجربة 15-12-2026: السحابة تعيد الجهاز (GET /desktop/admin-devices ⇒ جهاز «PicPos Admin» للمستخدم «مدير النظام»)، والمكتب يعرض (0). السبب: lib/presentation/settings_picpos/screens/linked_devices_section.dart:603 تحمّل القائمة مرة واحدة عند بناء الجزء ولا تُعيد التحميل إلا بعد إجراء من المالك (:608-611)، لا بعد اقتران الهاتف. والمستخدم يحتاج هذه القائمة لتوثيق بصمة الجهاز وإنشاء رمز القفل قبل تفعيل الاعتماد من الهاتف.
- **المعالجة:** زر «تحديث» وتحميل تلقائي دوري أو عند فتح الجزء، ومؤشر «بانتظار توثيق البصمة» عند وجود جهاز غير موثَّق.

## DEFECT-341: تبويب «الموافقات» في تطبيق الإدارة يعرض اسم الفئة خاماً «approvals.sales_returns · 1» بدل نص عربي (S3 · MOBILE/I18N)
- **الدليل:** قراءة شاشة الهاتف عبر شجرة العناصر 15-12-2026: بند «D-1 / 34.95 / approvals.sales_returns · 1». (لم أتحقق هل هو عنوان الفئة أم عنصر داخلها.)
- **المعالجة:** ترجمة مفاتيح الفئات في mobile_admin وإضافة اختبار يمنع ظهور مفتاح خام.

## DEFECT-342: ثلاثة تبويبات في تطبيق الإدارة (التقارير، العمليات، الإشعارات) ما زالت «قيد الإنشاء» (S3 · MOBILE/SCOPE)
- **الدليل:** mobile_admin/lib/l10n/strings.dart:56-70: «التقارير المالية وتصديرها PDF/Excel قيد الإنشاء» و«السندات والقيود وحالات الشيكات قيد الإنشاء» و«الإشعارات الفورية قيد الإنشاء»؛ وأبلغ المالك بذلك.
- **المعالجة:** قرار نطاق للتسليم الأول: إخفاء التبويبات غير المنفَّذة من التطبيق (لا تُعرض شاشة «قريباً» للعميل) أو تنفيذها؛ وتُدرج في قائمة فحص التسليم الأول.

## DEFECT-343: خلط المستخدم بين «كلمة مرور الجوال» (8 أحرف فأكثر، تُنشأ على المكتب) و«رمز القفل» (6 أرقام، يُنشأ على الهاتف)، فكتب رمز القفل في خانة كلمة المرور وفشل الدخول خمس مرات (S2 · MOBILE/UX)
- **الدليل:** تجربة حية 15-12-2026: خمس محاولات `admin_login_failed` في سجل السحابة؛ المستخدم كتب 145907 (6 أرقام) في خانة كلمة مرور الجوال التي يشترط المكتب فيها 8 أحرف (linked_devices_section.dart:681). الحساب لم يُقفل (القفل بعد 5 فشلات متتالية لـ15 دقيقة: server/lib/src/service/admin_service.dart:109-110).
- **المعالجة (مقترحة، لم تُنفَّذ، تحتاج موافقة المالك لأنها تمس server/ وتطبيق الإدارة والمكتب):** المكتب يولّد «رمز تفعيل» لمرة واحدة يُعرض بجانب رمز الاقتران ولا يبتكر المستخدم كلمة مرور للجوال؛ والاسم الوحيد الذي يراه المستخدم هو «رمز القفل».

## DEFECT-344: نسخة جديدة تُشغَّل دون PICPOS_DATA_DIR ترث إعدادات نسخة سابقة من %APPDATA%\PicPos\PicPos\shared_preferences.json (أُنشئ 30-10-2026: db_mode=postgres وpg_provisioned_ok وnetwork_mode=server) فتتخطى معالج التشغيل الأول وتتصل بـPostgreSQL المحلي على 5432 (S2 · INSTALL/DATA-SAFETY)
- **الدليل:** تجربة 15-12-2026: v21 فتح على «تسجيل الدخول» بلا معالج، وسجل الإقلاع 21:35:40 فيه [PG-PARITY-OK] (لا يعمل إلا على PostgreSQL). المالك ظنها SQLite. الفحص أكد healed=0 drift=0 (لا تغيير في الهيكل). وثق من lib/core/config/data_dir.dart أن PICPOS_DATA_DIR يعزل كل المواضع.
- **الخطر التجاري:** جهاز عميل سبق أن ثُبّت عليه PicPos قد يرث إعدادات قديمة عند تثبيت نسخة جديدة. **المعالجة:** التحقق عند تثبيت «لايت» الأول من تصفير/عزل الإعدادات أو إظهار شاشة «نسخة موجودة: تابع أم ابدأ من جديد» بدل الاتصال الصامت بقاعدة قائمة.

## DEFECT-345: معالج التشغيل الأول لا يعرف الإصدار: يعرض في «لايت» باقتي «نقطة بيع + محاسبة + مستودعات» و«النظام الكامل» (والأخيرة هي المحددة افتراضياً) رغم أن «لايت» بلا محاسبة (S3 · WIZARD/EDITION)
- **الدليل:** لقطة المعالج 15-12-2026 (الخطوة 2 من 6) وغياب أي إشارة إلى EffectiveEdition أو isLite في ملفات lib/presentation/screens/first_run/ (قائمة الباقات في step_company.dart:19-36). **لم أتحقق** هل اختيار الباقة يُظهر أقساماً محجوبة في الشريط الجانبي.
- **ملاحظة:** هذه الشاشات تحت lib/presentation/screens/** المجمَّدة؛ التعديل يحتاج إذن المالك الصريح لكل ملف.

## DEFECT-346: أمر الإدارة المُسلَّم للمكتب يبقى بلا نتيجة ويُعاد تسليمه كل دقيقتين إلى 7 أيام، والهاتف يقول فقط «بانتظار جهاز المكتب»، بلا أي أثر في سجل النشاط (S2 · RELAY/OBSERVABILITY)
- **الدليل:** relay_stuck_analysis.md (D:\qa\lab_cloud): أمر approve.sales_return_draft حالته delivered في relay_queue؛ المنفِّذ لا يلتقط إلا ستة أنواع استثناءات (admin_command_executor.dart:280-292) فيُرجِع أي استثناء آخر المعاملة بما فيها سطر التدقيق، وعامل الترحيل يبتلعه في developer.log فقط (cloud_relay_worker.dart:44-52). النوع الفعلي للاستثناء **غير مؤكد** بعد.
- **المعالجة:** قيد التنفيذ (CON-C): تحويل أي استثناء إلى رفض نهائي execution_failed مع سطر تدقيق وسجل تشخيص ونص عربي على الهاتف.

## DEFECT-347: كتلة رمز استرداد قاعدة البيانات تختفي عند التحول إلى PostgreSQL دون أن يشرح التطبيق للمستخدم أن القاعدة هناك غير مشفَّرة بمفتاح التطبيق وأن النسخ الاحتياطي عليه (S2 · SECURITY/UX)
- **الدليل:** lib/presentation/settings_picpos/widgets/database_encryption_block.dart:16-26 (لا تُعرض مع PostgreSQL المتصل) وتجربة 15-12-2026 (المالك لم يجد الرمز بعد التحول لوضع سيرفر). **المعالجة:** سطر واضح في معالج «سيرفر رئيسي» وفي الإعدادات.

## DEFECT-348: في نافذة «إقران جهاز» بصمة شهادة الخادم نص قابل للتحديد فقط بلا زر نسخ، والعنوان والرمز لا يُنسخان كلٌّ على حدة؛ والمستخدم بلا كاميرا يحتاج إدخال ثلاثة حقول يدوياً (S3 · DESKTOP/UX)
- **الدليل:** lan_transport_section.dart:49 (SelectableText بلا زر) وlan_pairing_dialog.dart:108-117 (زر واحد ينسخ حمولة QR). **المعالجة:** قيد التنفيذ في CON-D (رمز الاتصال الواحد وزر نسخ البصمة).

## DEFECT-349: «إلغاء ربط هذا الجهاز» في تطبيق الكاشير ينفَّذ فوراً بلا تأكيد، فضغطة خاطئة على كاشير حي تفكّ الجهاز (S2 · MOBILE/SAFETY)
- **الدليل:** تجربة 15-12-2026: الضغط على الزر انتقل مباشرة إلى شاشة «ربط جهاز الكاشير». **المعالجة:** حوار تأكيد يذكر ما سيحدث وأن الجهاز سيحتاج رمزاً جديداً. وعند تغيّر لوحة المفاتيح يتحرك زر «ربط» عن موضعه (تحسين).

## DEFECT-350: شاشة «الفروع والصلاحيات» تعرض «غير ممنوح» وخيار «مسموح» لصلاحيات المحاسبة والأصول في «لايت» رغم أنها غير متاحة في الباقة، فتربك المستخدم (S3 · UX/EDITION)
- **الدليل:** لقطتا المالك 15-12-2026 (المستخدم ahmed بدور مدير مالي، صفوف accounting_manage وassets_manage وغيرها «غير ممنوح»)؛ والمحلل لا يعرف الإصدار. **المعالجة:** نص «غير متاح في باقتك» وإخفاء خيار «مسموح» لما حُجب بالإصدار. (الملف في lib/presentation/user_branch_permissions/: تحقق هل مجمَّد قبل التعديل.)

## DEFECT-351: حفظ صنف جديد برصيد افتتاحي وتكلفة صفرية ينجح ثم يُظهر رسالتين متناقضتين: «تم إضافة الصنف بنجاح» وتحذيراً «تعذّر تسجيل الرصيد الافتتاحي: تكلفته صفرية» (S3 · UX/INVENTORY)
- **الدليل:** لقطة المالك/القائد 16-12-2026 (it_009_3): الصنف حُفظ بلا رصيد (الرصيد 0). القاعدة سليمة (لا مخزون بلا تكلفة) لكن الواجهة تحفظ الصنف ثم ترفض الرصيد. **المعالجة:** منع الحفظ كله برسالة واحدة تطلب التكلفة، أو حفظ الصنف بلا رصيد مع نص واحد واضح يقود لسند الإدخال.

## DEFECT-352: تبويب «الموافقات» في تطبيق الإدارة لا يعيد القراءة بنفسه بعد أن يصير الهاتف جاهزاً ولا يتحدّث بزر «تحديث الحالة»: مرتجع جديد ظل «لا توجد موافقات معلّقة» حتى حُدّثت الرئيسية (S2 · MOBILE/APPROVALS)
- **الدليل:** تجربة 16-12-2026: السحابة فيها لقطة approvals.sales_returns (count=1، D-1، 5.000) منذ 00:16:23 والهاتف يعرض «لا توجد»؛ لا طلب قراءة من الهاتف في سجل السحابة بين 00:01 و00:16؛ mobile_admin/lib/screens/approvals_page.dart:64-78 (المؤقت _pollReadiness يعمل فقط قبل الجاهزية: session.commandsReady يوقفه). بعد الضغط على «تحديث» في الرئيسية ظهرت البطاقة. **المعالجة:** قراءة دورية خفيفة وسحب للتحديث داخل الموافقات نفسها.

## DEFECT-353: بعد نجاح اعتماد مرتجع من الهاتف (السحابة done والمكتب posted والمخزون عاد) تظل بطاقة الأمر على الهاتف «بانتظار جهاز المكتب — ينتهي خلال 6 يوم» ولا يغيّر زر «تحديث الحالة» شيئاً (S2 · MOBILE/APPROVALS)
- **الدليل:** 16-12-2026 00:19-00:21: relay_queue.status=done، admin_command_executed في السحابة، return_drafts.status=posted، remote_commands.status=done، current_stock 98 إلى 99؛ الهاتف لم يعرض «تم». **المعالجة:** قراءة نتيجة الأمر عند فتح الشاشة وبعد الإرسال بمؤقت قصير، وإظهار «تم الاعتماد» ثم إخفاء البطاقة. يلزم دمج الاختبار على الطرفين (هاتف + خادم) لأن العقد بينهما.

## DEFECT-354: دفع فوري لمسودة مرتجع بحاجة موافقة: المسودة لا تصل الهاتف إلا بعد دورة المزامنة (حتى 5 دقائق) أو بضغط «مزامنة الآن» (S3 · SYNC/UX)
- **الدليل:** حُفظت D-1 00:13 ورُفعت 00:16:23 بالضغط اليدوي. **المعالجة:** توسيع دفعة D04 لتشمل مسودات المرتجعات والمشتريات التي تنتظر موافقة.

## DEFECT-355: ما يُنفَّذ من الهاتف (اعتماد مرتجع) لا يظهر على شاشات المكتب المفتوحة: قائمة المرتجعات تبقى تعرض «مسودة» بعد أن صارت SRET-1 معتمدة، ولا يتحدث المخزون والصندوق حتى تُغلق الشاشة وتُفتح (S2 · DESKTOP/REFRESH)
- **الدليل والمعالجة:** تجربة 16-12-2026 00:23: قاعدة المكتب posted وSRET-1 والواجهة تعرض D-1 مسودة؛ بعد إغلاق التبويب وفتحه ظهر «معتمد». لا إشارة من admin_command_executor.dart إلى الواجهة بعد التنفيذ. المعالجة: إبطال مزوّدات القوائم المتأثرة بعد كل أمر بعيد منفَّذ. ثم تُراجع حالة الأمر المكرر على صف قديم (لم أتحقق من مسار اعتماد المكتب نفسه).

## DEFECT-356: إعادة تثبيت المكتب أو مكتب جديد بنفس الشركة في السحابة يترك هواتف إدارة شبحاً مرتبطة بمفتاح توقيع مكتب لم يعد موجوداً، ويكرّر مستخدمي الإدارة (admin مرتين) (S2 · CLOUD/DEVICE-LIFECYCLE)
- **الدليل والمعالجة:** تجربة 15-12 23:53: السحابة ترى ثلاثة هواتف (واحد نشط مرتبط بمكتب قديم) ومستخدمين admin مكررين؛ الهاتف النشط كان سيرفض أوامره (signature_invalid). المعالجة: خطوة «استبدال مكتب» تُلغي هواتف الشركة القديمة وتدمج مستخدمي الإدارة (خطة D25 وD32-D34)، وتنبيه المسؤول عند ربط مكتب جديد بشركة لها أجهزة.

## DEFECT-357: مفتاح «السماح بالاعتماد من هواتف الإدارة» يعود مطفأً في كل مكتب جديد وهو شرط خفي لاعتماد الهاتف؛ والهاتف لا يشرح ذلك (S2 · UX/ONBOARDING)
- **الدليل والمعالجة:** التجربتان: الأمر وصل السحابة ولم يُنفَّذ (remote_commands_disabled) وبحثنا ساعة. المعالجة: جعله خطوة ظاهرة في «تفعيل تطبيق الإدارة» وقراءة حالته على الهاتف («التحكم من الهاتف مطفأ على المكتب»).

## DEFECT-358: خطوة PostgreSQL في معالج «سيرفر رئيسي» تفترض localhost:5432 وقاعدة picpos وتزرع الأدوار والحسابات فيها بلا تحذير إن كانت القاعدة موجودة وفيها بيانات (S2 · WIZARD/DATA-SAFETY)
- **الدليل والمعالجة:** تجربة 15-12 22:51: «تهيئة قاعدة البيانات» اتصلت بقاعدة المالك الحية الافتراضية، وفحص التوافق قال healed=0؛ أوقفتُ التجربة وغيّرتُ القيم لقاعدة تجريبية. المعالجة: كشف قاعدة غير فارغة وطلب تأكيد صريح «هذه القاعدة فيها بيانات» وعدم اقتراح اسم قاعدة حية افتراضياً.

## DEFECT-359: الوردية تُطلب عند أول دفع في البيع السريع (بعد إضافة الأصناف والضغط على دفع مرتين) لا قبل البدء، ويصير المستخدم الجديد في حيرة (S3 · UX/POS)
- **الدليل والمعالجة:** تجربة 16-12 00:11. المعالجة: تنبيه «افتح الوردية أولاً» عند دخول البيع السريع وإدراجها في الدليل.

## DEFECT-360: بعد الإعداد الأول لا أصناف ولا إرشاد: شاشة البيع تعرض «لا توجد منتجات» بلا رابط مباشر لإضافة صنف أو استيراده، وحد النسخة التجريبية 50 صنفاً لا يُذكر في الاستيراد (S3 · UX/ONBOARDING)
- **الدليل والمعالجة:** تجربة 16-12. المعالجة: حالة فارغة بزر «أضف صنفك الأول / استورد» وعرض المتبقي من الحد عند الاستيراد (ملاحظة المالك: ملف 520 صنفاً لا يستورد إلا 50).

## DEFECT-361: زر «فتح الوردية» في تطبيق الكاشير لا يستجيب ولا يعرض أي رسالة عندما يكون حقل الرصيد الافتتاحي فارغاً (S2 · MOBILE/SHIFT)
- **الدليل:** تجربة 16-12-2026: المالك سجّل دخول الكاشير وضغط «فتح الوردية» فلم يحدث شيء. mobile_pos/lib/screens/shift_page.dart:254-261: إن كان الرصيد فارغاً أو غير رقم أو سالباً تعود الدالة بصمت. **المعالجة:** القيمة الافتراضية 0 أو رسالة عربية «أدخل الرصيد الافتتاحي (صفر إن لم يكن هناك رصيد)»، مع اختبار.

## DEFECT-362: رقم فاتورة الكاشير يبدأ بحروف عربية «الف-T1-POS-1» لأن رمز الفرع الافتراضي يُشتق من أول 3 أحرف من اسم «الفرع الرئيسي»، فيُعرض مقلوباً تحت RTL ويُرسل كما هو للفاتورة الإلكترونية (S2 · NUMBERING/RTL)
- **الدليل:** invoice_number_analysis.md (D:\qa\coord): mobile_pos/lib/store/pos_holds_store.dart:22-33 وpackages/picpos_api_client/lib/src/client_invoice_number.dart:8-14 وlib/data/database/database_pg_sync_infra.dart:143-146؛ تجربة 16-12 الفاتورة 2 في قاعدة المكتب. **لم يُتحقق:** قبول ETA وJoFotara لحروف عربية، وجود الفهرس الفريد في قاعدة حية. **المعالجة:** رمز إنجليزي افتراضي للفرع (B+id)، رفض غير الإنجليزية في الخادم، عزل LRM في الإيصال، واختبار يشغّل الهاتف والمكتب معاً؛ ولا يُغيَّر رمز فرع حي قبل التأكد من خلو الهواتف من مبيعات معلّقة.

## DEFECT-363: معالج التشغيل الأول يضبط الفوترة الإلكترونية افتراضياً على «الأردن - JoFotara» وهي غير مفعّلة بقرار الشركة، ويعرض «الشركة: تجريبية» اسماً دون سؤال (S3 · WIZARD/EDITION)
- **الدليل:** ملخص المراجعة (w2_007) 16-12-2026 في مسار «سيرفر رئيسي»، الباقة «نقطة بيع فقط». **المعالجة:** الافتراضي «بدون» حتى يفعّلها المالك والمحاسب، وفي لايت يُخفى الخيار أصلاً. كذلك شاشة «النسخة جاهزة» تعرض ثلاثة عناوين للسيرفر (172.16.0.2 وWSL وDocker) فيحتار المستخدم؛ يُعرض الصالح فقط (دفعة D05).

## DEFECT-364: مساران لاقتران الكاشير على المكتب: «اقتران جهاز جديد» (بطاقة الشبكة المحلية) يحمل «اعرض رمز الاتصال» وزر نسخ البصمة، أما «إقران كاشير» (بطاقة التطبيقات) فيعرض QR ورمزاً من 8 أحرف بلا رمز اتصال ولا نسخ (S3 · DESKTOP/PAIRING)
- **الدليل:** تجربة 16-12-2026 v22: شاشتان مختلفتان لنفس العملية؛ CON-D عدّل lan_pairing_dialog.dart فقط. **المعالجة:** توحيد المسارين في حوار واحد (دفعة D12 المتبقية) مع نسخ العنوان والرمز. **ونجح اقتران الكاشير الحي برمز الاتصال الواحد (44 حرفاً) على هاتف حقيقي بلا أي خطأ.**

## DEFECT-365: حوار «طلب موافقة مدير» في الكاشير يعرض رسالة واحدة عامة «تعذّر الاعتماد. تحقق من بيانات المدير وصلاحياته؛ لا يمكن اعتماد فرقك بنفسك» لكل الأسباب (بيانات خاطئة، نفس المستخدم، لا صلاحية، فرع، كلمة مؤقتة، قفل)، والخادم يعرف السبب بدقة؛ ولا يحذّر من القفل بعد عدة محاولات (S2 · MOBILE/UX-SECURITY)
- **الدليل:** mobile_pos/lib/screens/pos_manager_approval.dart:42-44 (كل M1PosApiError إلى shiftApprovalFailed) وlib/services/api/api_approval_handler.dart:129-176 (رموز invalid_credentials وself_approval وapprover_not_authorised وbranch_access_denied وpassword_change_required وlocked_out)؛ تجربة 16-12 01:27: خمس محاولات رفض invalid_credentials (approverId فارغ). الحوار يطلب «كلمة مرور المدير» دون أن يوضح أنها كلمة مرور المكتب (لا الجوال ولا رمز القفل). **المعالجة:** رسالة لكل سبب بالعربية البسيطة، وتسمية الحقل «كلمة مرور المكتب»، وتنبيه عند اقتراب القفل، واختبار يشغّل الطرفين (الرمز عقد بين الهاتف والمكتب).

## DEFECT-366: قفل اعتماد المدير يمنع الكاشير نفسه 15 دقيقة بعد 5 محاولات فاشلة لأي مدير (المفتاح approval:requester:<id>) والهاتف يعرض نفس الرسالة العامة بلا «مقفل حتى كذا»، فيعيد المستخدم المحاولة وتصحّ بياناته الجديدة دون أن تُجرَّب (S2 · SECURITY/UX)
- **الدليل:** lib/services/api/server_login_throttle.dart:34-37 (5 محاولات و15 دقيقة) وapi_approval_handler.dart:123-131 (المفاتيح approval:requester وapproval:user ويرد 429 locked_out قبل التحقق ودون سطر تدقيق)؛ تجربة 16-12 01:27-01:33: خمس رفوض ثم مدير جديد mgr1 لم يُسجَّل له أي سطر. **المعالجة:** رمز locked_out يصل للهاتف مع الثواني المتبقية ورسالة «الاعتماد مقفل لـ N دقيقة»، وسطر تدقيق للقفل، وتخفيف قفل الكاشير مقابل قفل المدير، واختبار على الطرفين.

## DEFECT-367: الكاشير يرى حوار «طلب موافقة مدير» ثم يُرفض المرتجع بعد نجاح الموافقة برسالة «ليس لديك صلاحية: إنشاء مرتجع مبيعات»؛ لأن دور «كاشير» الافتراضي لا يملك sales_return_create لا مسموحاً ولا مشروطاً، والخادم لا يقبل إثبات المدير لغير الممنوح (S2 · UX/PERMISSIONS)
- **الدليل:** تجربة 16-12-2026 14:02-14:07: manager_approval نجح (approverId=4)، ثم رُفض المرتجع؛ role_permissions: دور 2 (كاشير) عنده pos_return وsales_return_print فقط؛ lib/services/api/api_user_context.dart:110-127 («الموافقة لا ترفع غير الممنوح»: الإثبات يحل محل منح مشروط فقط)؛ mobile_pos/lib/screens/pos_manager_approval.dart (الحوار يُعرض لأي 403 له رمز صلاحية). **المعالجة:** (أ) الخادم يفرّق في الرد بين «مشروط (approval_required)» و«غير ممنوح» والهاتف لا يعرض الحوار للثاني بل رسالة «دورك لا يسمح بإنشاء مرتجع؛ راجع مدير النظام»؛ (ب) قرار المالك/معاذ: هل يُهيَّأ دور كاشير بـsales_return_create مشروطاً (مرتجع بإذن مدير) افتراضياً؟ اليوم المرتجع من الكاشير لا يعمل أبداً بتهيئة الأدوار الافتراضية.
- **قرار المالك (16-12 14:15):** الدور الافتراضي «كاشير» للبيع فقط و«كاشير متقدم» يملك المرتجع؛ فالبند (ب) من المعالجة لا يلزم (لا تُغيَّر الأدوار)، ويبقى البند (أ): الواجهة لا تعرض حوار الموافقة لمن لا يملك الإذن أصلاً.

## DEFECT-368: مرتجع أُنشئ من تطبيق الكاشير (SRET-2، وثيقة sale_type=return) لا يظهر في شاشة «مرتجع المبيعات» على المكتب حتى بعد إغلاق الشاشة وإعادة فتحها، مع أنه معتمد في القاعدة والمخزون عاد؛ الشاشة تعرض SRET-1 فقط (المعروض 1 والإجمالي 5.000) (S2 · RETURNS/LIST)
- **الدليل:** تجربة 16-12 14:15-14:30: sales_invoices فيها id=1 (الأصل partial_return) وid=2 (SRET-2 return completed، 5.000، ملاحظتها Return for invoice #1|gid:...)، واستعلام docQuery في sales_dao.dart:732-743 يعيد SRET-2 بـSQL مكافئ على القاعدة؛ فالإسقاط في التركيب: return_drafts_repository.dart:66-173 (salesRecords: صف لكل فاتورة أصل، key: 'p${e.originalInvoiceId}') مع sales_dao.dart:709-860. **المعالجة:** سجل مستقل لكل وثيقة مرتجع بمفتاح فريد مع إبقاء السريع بلا وثيقة؛ اختبار يعيد المشهد (مرتجع استمارة + مرتجع كاشير على أصل واحد) ويفشل قبل الإصلاح (جارٍ: lane/conM).
- **تأكيد حي (المالك 16-12 16:30):** على v23 شاشتا «التقارير» و«العمليات» (وكذلك الإشعارات) ما زالت «قيد الإنشاء»؛ المعالجة جارية في دفعة CON-N (إخفاؤها من التنقل في الإصدار الأول، ثابت واحد لإعادتها).

## DEFECT-369: قائمة «مرتجع المبيعات» تعدّ السطور لا المرتجعات: مرتجعان من الاستمارة على فاتورة واحدة (SRET-1 وSRET-3) يظهران في سطر واحد «SRET-3 (+1)» بقيمة 10.000، فيقول العدّاد «2 مرتجع» والواقع 3 (S3 · RETURNS/LIST)
- **الدليل:** v24، 16-12 20:13، قائمة المكتب بعد إصلاح 368: SRET-3 (+1) 10.000 وSRET-2 5.000 والإجمالي 15.000 (صحيح)؛ return_drafts فيها صفان posted لأصل واحد. تصميم قديم: صف لكل فاتورة أصل لمرتجعات الاستمارة (return_drafts_repository.dart: key p<original>). **المعالجة المقترحة:** سطر لكل مسودة معتمدة (key d<draftId>) بمبلغها وضريبتها من المسودة نفسها، وإبقاء الصف المجمَّع للسريع بلا مسودة؛ يمس الإلغاء (يعمل على آخر وثيقة حية) فيحتاج دراسة قبل التنفيذ.

## DEFECT-370: أرقام لوحة تطبيق الإدارة تختلف عن لوحة المكتب بلا شرح للمالك (المرتجعات 12.930 في الهاتف مقابل 15.000 في قائمة المكتب؛ صافي المبيعات 6.681 وعدد الفواتير 1 ومجمل الربح 0.481) فيظنها المالك خطأً (S3 · MOBILE/DASHBOARD)
- **الدليل:** v24، 16-12 20:14: الهاتف «المرتجعات 12.930» = ثلاثة مرتجعات قبل الضريبة (3×4.310)، والمكتب 15.000 بعد الضريبة؛ لا تسمية على الهاتف تبيّن «قبل الضريبة/بعدها» ولا نطاق التاريخ ولا الفرع. **المطلوب (طلب المالك 16-12):** إما توحيد تعريفات المقاييس بين المكتب والإدارة (نفس الأساس: قبل/بعد الضريبة، نفس النطاق) أو بيان الفرق في الواجهة بنص تحت كل رقم («قبل الضريبة · اليوم · الفرع الرئيسي») مع شاشة تفصيل تعرض المكوّنات؛ يُصمَّم مع تبويب «التقارير» (تصميم جارٍ: D:\qa\design_connect\admin_tabs_design.md).

## DEFECT-371: إغلاق الوردية بلا «الصندوق الرئيسي» يوقف التسليم ويترك المبلغ في الدرج برسالة في سجل الخادم فقط، فلا يعلم المالك أن النقد لم يُسلَّم (S2 · TREASURY/UX)
- **الدليل:** سجل الخادم 16-12 14:00:35: `[SHIFT-CLOSE-NO-CENTRAL] safeId=1 amount=22.75 — الصندوق الرئيسي مش موجود، التسليم اتوقف والفلوس فضلت في الدرج. اعمل خزينة اسمها «الصندوق الرئيسي» من شاشة إدارة الصناديق`؛ المستخدم لم يرَ شيئاً في الواجهة (إغلاق الوردية نجح ظاهرياً). **المعالجة المقترحة:** (أ) في «لايت» تُنشأ خزينة «الصندوق الرئيسي» تلقائياً عند الإعداد الأول؛ (ب) أو يظهر في حوار إغلاق الوردية تنبيه واضح «لا يوجد صندوق رئيسي: لن يُسلَّم النقد؛ أنشئه الآن» بزر؛ وكلاهما يمس منطق الخزينة فيُقرَّر مع المحاسب.

## DEFECT-372: اختبار test/assessment/asm1_default_roles_daily_ops_test.dart قديم بعد فرض «لايت»: يتوقع قيد يومية يومياً للمدير فيرفضه المضيف 403 edition_not_enabled (module=accounting, edition=lite) (S3 · TEST/STALE)
- **الدليل:** تشغيل على الرأس a03769c4 قبل أي تعديل: فشل «العمليات اليومية لكل دور افتراضي تنجح عبر المضيف بلا موافقة»؛ قبل conU لا علاقة له بتعديل الأدوار. **المعالجة:** تحديث الاختبار ليراعي الإصدار (قيد اليومية خارج لايت) أو تشغيله بإصدار كامل.

## DEFECT-373: إغلاق الوردية بالمسار القديم /api/shifts/close من عميل فرع على المكتب لا يمرّر إثبات موافقة المدير، فصار الكاشير غير المدير يُرفض بـ422 variance_approval_required عند فرق فوق الحد الحرج بلا طريق للموافقة (S2 · SHIFT/CLIENT-MODE)
- **الدليل:** تقرير CON-U: ServerProxy.closeShift (server_proxy_cash.dart) لا يمرّر الإثبات؛ تحت الحد أو للمدير لا يتغير شيء. **المعالجة:** تمرير الإثبات من pos_closing_controller عبر server_proxy_cash.dart أو حوار موافقة مدير عند الإغلاق؛ مؤقتاً: يغلق المدير الوردية.

## DEFECT-374: رسم «مبيعات آخر 30 يوماً» يعنون الأيام بتوقيت UTC لا بتوقيت المكتب، فتظهر مبيعات 16-12 بعد منتصف الليل المحلي تحت 15-12، ويوم المرتجعات 0.000؛ فلا يطابق مجموع الأيام رقم «الشهر حتى اليوم» الظاهر في الصفحة نفسها (S3 · REPORTS/TIMEZONE)
- **الدليل:** v25 على هاتف حقيقي 17-12 06:32: «مبيعات آخر 30 يوماً»: 2026-12-17 0.000، 2026-12-16 0.000، 2026-12-15 19.611؛ و«الشهر حتى اليوم» 6.681 (= 19.611 مبيعات − 12.930 مرتجعات قبل الضريبة). المبيعة الوحيدة سُجّلت 16-12 الساعة 01:22 بتوقيت القاهرة (= 15-12 23:22 UTC). السبب المرجَّح: admin_snapshot_builder.dart يحسب اليوم محلياً (buildKpis :32-35) لكن as_of_day في السحابة (admin_service.dart) يُشتق من وقت اللقطة UTC؛ وتقرير العامل (CON-S) نبّه إلى أن أيام الرسم UTC. والمرتجعات تُحسب في يوم حدوثها في الأستاذ لا في يوم بيع الفاتورة، فيوم المرتجعات في الدخل اليومي سالب لا 0.000 [لم أتحقق من سبب ظهوره صفراً: يلزم قراءة getIncomeStatement ليوم واحد].
- **المعالجة:** حمل اليوم المحلي للمكتب داخل الحمولة الموقَّعة (حقل إضافي day=YYYY-MM-DD لا يكسر القراء القدامى) ويعتمد الخادم عليه في as_of_day عند وجوده؛ والهاتف يعرض ذلك اليوم؛ ثم فحص أن مجموع أيام الشهر = رقم الشهر في اختبار طرفين.

## DEFECT-375: تطبيق الكاشير يعرض زر «مرتجع» وتبويب «المرتجعات» لكل كاشير حتى لمن لا يملك صلاحية المرتجع، ولا يُخفي أياً منهما بحسب الصلاحيات رغم أن رد الدخول يحمل قائمة permissions (S2 · MOBILE/PERMISSIONS)
- **الدليل:** v25 على هاتف حقيقي 17-12 06:45: دور «كاشير» (Ahmed) بعد إزالة pos_return وpos_exchange وsales_return_create من role_permissions: زر «مرتجع» ظاهر في شاشة البيع وتبويب «المرتجعات» ظاهر في الشريط السفلي ويفتح؛ mobile_pos/lib/shell/pos_shell.dart (الشريط ثابت: خمسة تبويبات بلا فحص) و sale_page.dart (زر مرتجع)؛ بينما api_routes_m1_pos.dart:190 يرد permissions وpos_payment_dialog.dart:54 يقرؤها لطرق الدفع. **المعالجة:** إخفاء زر المرتجع والاستبدال والتبويب بحسب policy['permissions'] (pos_return أو sales_return_create)، مع بقاء الخادم هو الحارس.

## DEFECT-376: وردية فُتحت من هاتف كاشير سابق (جهاز قديم) لا تُغلق بالإغلاق العادي من شاشة الوردية في المكتب: التفاصيل بلا قيم ولا يُقبل الإغلاق، فاضطر المدير لإغلاق قسري بفرق وهمي (S2 · SHIFT/CROSS-DEVICE)
- **الدليل:** إفادة المالك 17-12 06:50: وردية Ahmed السابقة (جهاز T04) لا قيم في «تفاصيل الوردية» على المكتب ولم يقبل الإغلاق العادي؛ سجل: shift_close «وردية #2 متوقَّع -10.00 / فعلي 0.00» ثم shift_force_close «مدير النظام (#1) — Ahmed (#2)». **المطلوب:** فحص قراءة المكتب لورديات الهاتف (m1_pos_shift_operations والجدول shifts) وربط وردية الهاتف بمستخدمها وجهازها في شاشة الإغلاق؛ وتوضيح للمستخدم عند عدم القدرة على إغلاق وردية جهاز آخر (رسالة بدل صمت)، وحماية الفرق الوهمي (متوقع سالب).

### DEFECT-377 — الإرجاع الزائد عبر مسارين (مرتجع هاتف ثم مسودة مكتبية لنفس الصنف المباع مرة واحدة) — مالي حساس
- **الحالة:** أُصلح في CON-AF (18-12-2026). **الأثر:** على الفاتورة `الف-T1-POS-1` (22.750) سُجّلت أربعة مرتجعات: SRET-1 (صنف 1) وSRET-2 (صنف 3، هاتف) وSRET-3 (صنف 3 مرة ثانية، مسودة اعتُمدت من هاتف الإدارة) وSRET-4 (صنف 5، هاتف)؛ SRET-3 إرجاع زائد: +5.000 نقد خارج، +1 مخزون وهمي، قيد مرتجع زائد، وأرقام التقارير (المرتجعات 23.921، صافي المبيعات -4.310). **السبب:** حدّ الكمية في المكتب والمسودات يجمع حركات المخزون بمرجع الأصل فقط ولا يرى فواتير مرتجع الهاتف (حركتها بمرجع فاتورة المرتجع)، وحدّ الخادم يرى الشكلين. **الإصلاح:** دالة واحدة `getReturnedBaseQtyByProduct` تجمع الشكلين وتطرح `return_cancel`، وتعتمدها كل الحدود. **المتبقي:** بيانات قاعدة التجربة تحتاج قيداً عكسياً بإذن المحاسب؛ حدّ القيمة وقفل مشترك بين المسارين بقرار المحاسب.
- **تصحيح لما كُتب سابقاً:** فائض الوردية #2 (+10) هو مرتجعان نقديان بخمسة لكل منهما (SRET-2 وSRET-3) لا مرتجع واحد بعشرة.

### DEFECT-378 — اختبار `edit_reversal_live_path_test` يفشل على الرأس («unchanged repository edit adds no journal entries or stock movements»: المتوقع 1 والفعلي 3)
- **الحالة:** مفتوح، سابق لـCON-AF (تأكدتُ على الرأس الرئيسي). **ملاحظة:** هذا المجلد `test/phase1` لم يكن ضمن بوابتي الشاملة؛ يُضاف.

### DEFECT-379 — الهاتف لا يصل الحاسوب بعد إعادة اتصال الواي فاي حتى «يُوقَظ» الحاسوب (ARP من الهاتف بلا رد)
- **الحالة:** تجربة ميدانية (18-12). **الحل المؤقت:** حركة ping من الحاسوب نحو الهاتف. **المرجّح:** توفير الطاقة لبطاقة الواي فاي (Intel 8260) تُسقط بثّ ARP؛ يلزم دليل تشغيل للعميل (تعطيل إدارة الطاقة للبطاقة) وربما إعادة اكتشاف الشبكة من التطبيق.

### DEFECT-380 — `test/phase1/returns_cap/returns_cap_pg_test.dart` يفشل على PostgreSQL بـ`permission_denied:pos_return`
- **الحالة:** مفتوح، سابق للدفعات (يفشل على الرأس `3f85bcbe` أيضاً). الاختبار يُجري مرتجعاً بمستخدم بلا صلاحية `pos_return` (بوابة الصلاحيات `SalePermissionGate`) فلا يصل إلى حدّ الكمية الذي يختبره. **يُشغَّل فعلياً فقط مع** `--tags pg --run-skipped --concurrency=1` ومتغير `PG_TEST_DSN`؛ ودونها يُتخطى كلياً ولا يُحسب نجاحاً.

### DEFECT-381 — خلط بين «تخطّي» و«نجاح» في اختبارات PostgreSQL (إجراء)
- **الحالة:** أُغلق إجرائياً (18-19 ديسمبر). اختبارات `@Tags(['pg'])` تُتخطى افتراضياً بحسب `dart_test.yaml` ولا تعمل إلا بـ`--tags pg --run-skipped` (وتشترط بادئة اسم القاعدة `picpos_qa_conam_` في اختبار العكس). نتائج «PG ناجح» التي ذكرها عاملان في دفعات سابقة (CON-AF/CON-AH وغيرها) كانت **تخطّياً لا تشغيلاً**؛ ما أُثبت بالتشغيل الفعلي مع الأعلام الصحيحة هو اختبارا `sales_return_reversal_pg_test` (2/2 على الرأس المدمج) فقط. **القاعدة منذ الآن:** لا يُعدّ اختبار PG ناجحاً إلا بـ`+N` بلا `~` ومع الأعلام الصحيحة.

### DEFECT-382 — `test/integration/sec_expense_reversal_test.dart` ينجح منفرداً (10/10) ويفشل (8-10 حالات) عند تشغيله ضمن دفعة كبيرة مع ملفات المرتجعات والأوامر
- **الحالة:** مفتوح، تداخل بين الاختبارات (يظهر في الدفعة ذات 142-143 ملفاً على الرأس `401270f1` قبل دمج خدمة العكس وبعده بالسلوك نفسه). المرجَّح حالة ثابتة مشتركة مثل `ServerLoginThrottle` (يطبع «Can't re-open a database after closing it»). لا يظهر في `test/unit` و`test/widget` الكاملتين لأن الملف في `test/integration` وهو خارج بوابة الدمج المعتادة. **المطلوب:** إصلاح العزل أو تصنيف الملف لتشغيل منفرد.

## DEFECT-383: مرتجع جزئي لسطر بسعر شامل الضريبة يُرفض بقيد غير متوازن بوحدة صغرى (9.001 مقابل 9.0) عند المرتجع من هاتف الكاشير (S1 · RETURNS/ROUNDING)
- **الدليل:** تجربة حية 20-12-2026 على v29 (PG): فاتورة 2 × 5.000 شاملة 16%، مرتجع وحدة: الهاتف يرسل ضريبة الوحدة خاماً 0.6895 فيُشتق الصافي 4.3105 ثم يقرّب كاتب القيد كل ساق وحدها (0.690 و4.311) فيزيد المدين 0.001. **الحالة: مُصلَح (lane retfix1، دمج 00359b61):** تقريب الضريبة مرة واحدة ويُشتق الصافي بالطرح، والمرتجع الأخير للسطر يأخذ المتبقي من ضريبته؛ 30 اختباراً (فشل 5 منها قبل الإصلاح) وطفرتان.

## DEFECT-384: تطبيق الإدارة المبني للتسليم يرفض شهادة خادم المختبر الموقَّعة ذاتياً فلا يقترن (S4 · MOBILE/TLS)
- **الدليل:** تجربة 20-12: لا يقترن تطبيق الإدارة بخادم المختبر إلا ببناء مخبري ببصمة الشهادة (`PICPOS_LAB_TLS_PIN_SHA256`). **سلوك مقصود** لخادم بشهادة موثوقة؛ **المعالجة:** توضيح في دليل التسليم، وبناء مخبري منفصل للاختبار (D:\qa\lab_apks).

## DEFECT-385: على التثبيت المستقل (SQLite) زر «اقتران جهاز جديد» معطَّل بلا طريقة للتحويل إلى سيرفر دون إعادة الإعداد (S3 · SETUP/PAIRING)
- **الدليل:** تجربة Sandbox 20-12. الاقتران يتطلب وضع «سيرفر رئيسي» (ويطلب PostgreSQL). **الحالة: مفتوح (قرار منتج)** ومذكور في دليل التسليم.

## DEFECT-386: صنف برصيد صفر لا يُضاف للفاتورة بالنقر حتى مع «السماح» في «سياسة البيع السريع»؛ المفتاح الفعلي `enable_negative_sales` في «إعدادات البيع السريع الرئيسية» (S4 · UX/POS)
- **الدليل:** تجربة Sandbox 20-12. **الحالة: مفتوح (التباس واجهة)**؛ مذكور في دليل التسليم.

## DEFECT-387: رمز استرداد قاعدة البيانات يظهر مرة واحدة فقط عند أول فتح «ربط التطبيقات والأجهزة» (S3 · SECURITY/UX)
- **الدليل:** تجربة Sandbox 20-12. **الحالة: سلوك مقصود يحتاج توضيحاً في الدليل** (مكتوب).

## DEFECT-388: عامل أداة الإصدار/الأدوات: ملف `.gitignore` الجذري يستثني `*.ps1` فتختفي سكربتات الفحص المحلية (S4 · TOOLING)
- **الدليل:** lane issuer1 20-12؛ عولج بقاعدة محلية داخل `tools_desktop/license_issuer/.gitignore`.

## تحديثات الحالة (20-12-2026، بعد دفعة الإصلاحات)
- **DEFECT-289:** مُصلَح (lane fixsafe1، دمج بعد 02b8aca9): نسخة الأمان إلزامية قبل الاستعادة في مساري الواجهة والمتحكّم؛ 16 اختباراً وطفرتان.
- **DEFECT-344:** مُصلَح (lane fixsafe1): حارس إقلاع يسأل المستخدم قبل أي اتصال حين ترث نسخة جديدة إعدادات PostgreSQL قديمة بلا ملف SQLite محلي؛ لا يُحذف شيء.
- **DEFECT-363:** مُصلَح (lane def363، دمج 00428ba1): الافتراضي في المعالج «بدون» للعملتين.
- **DEFECT-371:** مُصلَح جزئياً (lane fixtreas1، دمج 02b8aca9): الصندوق المركزي مضمون ومحمي ونتيجة فشل التسليم صريحة؛ مفتوح: لا تمرير للنتيجة من المضيف إلى عميل الفرع عبر API ولا اختبار ودجت للتنبيه.
- **DEFECT-362:** العرض مُعالَج (CON-F)؛ أصل الاشتقاق قيد الإصلاح (lane fixnum1) للقواعد الجديدة فقط دون لمس رمز فرع حي.

## DEFECT-389: الفهرس الفريد لأرقام المبيعات يستثني المرتجعات (`sale_type = 'return'`) فلا يمنع تطابق رقم بيع ورقم مرتجع (S3 · NUMBERING/INTEGRITY)
- **الدليل:** وثيقة التصميم `D:\qa\design_connect\invoice_source_numbering_design_20261220.md` (قسم القرار المقترح): فهرس المبيعات فريد جزئياً للفواتير الحية غير المرتجعة، ويمكن تخطي إنشائه إذا وُجدت مكررات قديمة. **الحالة: مفتوح (لم يُتحقق بالتشغيل)**؛ يلزم قرار مع دفعة صيغة الترقيم: إبقاء نوع المستند في الرقم دائماً، ثم اختبار يثبت عدم التصادم على SQLite وPG.

## DEFECT-390: عند تصادم رقم فاتورة مطبوع على الهاتف بدون اتصال يعيد المضيف ترقيمه إلى MAX+1 فيختلف الإيصال المطبوع عن المخزَّن (S3 · NUMBERING/SYNC)
- **الدليل:** نفس الوثيقة: `lib/services/api/server_invoice_number.dart:24-66` (`resolveServerInvoiceNumber`) فالضمان NUM-R6 (المطبوع = المخزَّن) غير قائم عند التصادم. **الحالة: مفتوح**؛ المعالجة المقترحة: رفض التعارض للمراجعة بدل تغيير رقم إيصال سبق طباعته، مع معالجة تشغيلية موثقة (ضمن دفعة صيغة الترقيم).

## DEFECT-391: ثمانية ملفات اختبار PostgreSQL من 57 تفشل على نسخة 73a505f6 وعلى الرأس الحالي بالنتيجة نفسها، وحمايتها معطّلة (S3 · QA/PG)
- **الدليل:** تشغيل كامل 21-12-2026 على حاوية الاختبار (49 ناجحاً، 8 فاشلة)، والتفصيل في `D:\qa\logs\pg_failures_detail_20261221.txt` والمقارنة في `D:\qa\logs\pg_failures_baseline_cmp_20261221.txt`: خمسة ملفات بسبب `permission_denied` (`pos_payment_credit` و`pos_return` و`pos_discount`: الاختبار يعمل بمستخدم بلا الصلاحية)، وملف يصطدم بسياسة منع تعديل فاتورة صادرة، و`first_run_hq` بسبب «يجب اختيار دور للمستخدم» (يلزم تحديد هل هو اختبار ناقص أم مسار الإنتاج `ServerSetupWriter._users` ينشئ مستخدماً بلا دور)، وملف مهلة قياس 2031ms مقابل 2000ms. **الحالة: مفتوح (قيد المعالجة: lane pgfix1)**.

## تحديث DEFECT-391 (21-12-2026، بعد lane pgfix1)
- **أُصلح (اختبارات فقط، شُغّلت على PostgreSQL 16):** `returns_cap_pg_test` (2 ناجحان: سقف المرتجعات التراكمي والمتزامن محروس على PG)، `settlement_sales_discount_postings_pg_test`، `first_run_hq_pg_test` (5)، و7 من 8 في `e_pg_parity_audit_test`.
- **ما زال فاشلاً ويحتاج قراراً (لا من تعديلات اليوم):** `edit_guard_live_path` و`edit_reversal_live_path` و`credit_void_after_receipt`: تختبر تعديل/إلغاء فاتورة صادرة وقد أُلغيت القدرة عمداً (قرار المحاسب ح-7: `invoice_edit_policy`)؛ تُعدَّل أو تُحال لاختبارات المسار المسموح (مردود/تصحيح طريقة الدفع) أو تُعطَّل بقرار مسجَّل. و`PG-DUP-01` في `e_pg_parity_audit`: الاستدعاء المباشر للمنسّق بنفس globalId يرفضه قيد `sales_invoices_global_id_key` (فاتورة واحدة، سليم) بينما التوقع «يعيد الأصل»، والإعادة الـidempotent تقع في طبقة API (`api_sales_handler.dart` مفتاح idempotency وسباق الفهرس H7). و`pg_schema_parity_integration_test` 3e: 2031ms مقابل حد 2000ms على جهاز محمَّل (توقيت).

## DEFECT-392: سند قبض من عميل (بلا تخصيص على فاتورة) يصفّر رصيد العميل لكن تبقى فاتورته الآجلة «غير مدفوع» وملخص «المتبقي» يظهر سالباً (S2 · AR/DISPLAY)
- **الحالة:** مُصلَح في commit `7c038261`، وتُحقّق منه حياً على v32.
- **الدليل (21-12-2026، تحقق حي VERIFY-1 على v31، `D:\qa\verify_shots\VERIFY1_REPORT.md`، اللقطات invoice_list_after_return وreceipt_cost_center وcustomer_after_receipt):** بيع آجل `SINV-2` بـ5.000 لـ«عميل تجريبي» (رصيده 5.000)، ثم سند قبض `RCPT-2` بـ5.000 من شاشة الخزينة: رصيد العميل 0.000 والصندوق الرئيسي 5→10 (صحيح محاسبياً)، **لكن** قائمة «الاستعلام عن فواتير المبيعات» تُبقي `SINV-2` «غير مدفوع» ومتبقيها 5.000، وبطاقة «المتبقي» في أعلى القائمة `JOD 10.000-` (سالب) لأن مجموع المدفوع المسجَّل على الفواتير لا يطابق مجموع ما قُبض. نموذج «سند قبض» (تحصيل من عميل) لم يعرض في اللقطات خياراً لتخصيص المبلغ على فاتورة بعينها قبل الحفظ؛ بينما `PaymentAllocationsDao.recordVoucherAllocations` موجودة وتحدّث `paid` عند وجود تخصيص (`lib/data/database/daos/payment_allocations_dao.dart`). **الحالة: مفتوح للتحقق:** هل واجهة السند تعرض قسم «توزيع على الفواتير» في مكان لم يصل إليه العامل؟ وإن لم تعرضه فالإصلاح: عرضه، أو تخصيص تلقائي FIFO على أقدم الفواتير المفتوحة (قرار محاسبي يوافق عليه معاذ)، أو ربط الحالة برصيد العميل.

- **تحديث تحليل 392 (21-12، قراءة كود):** لسند القبض واجهتان: شاشة السند الكاملة `receipt_voucher_picpos_screen.dart` (تستدعي `getOpenInvoicesForParty` و`preflightVoucherAllocations` و`recordVoucherAllocations` فتخصّص المبلغ وتحدّث `paid`)، وحوار الخزينة السريع `receipt_voucher_dialog_picpos.dart` (من بطاقة «سند قبض» في الخزينة) الذي لم تظهر فيه خانة تخصيص. فالمسار الذي سلكه التحقق (الحوار السريع) يترك الفاتورة «غير مدفوعة». **الخيارات:** (أ) إضافة التخصيص للحوار السريع أو تحويل الزر للشاشة الكاملة، (ب) تخصيص FIFO تلقائي عند عدم اختيار فاتورة. **لا يُوعَد بتسوية فاتورة آجلة عبر الحوار السريع في وثائق التسليم** (الوثائق لا تذكره).

## DEFECT-393: بطاقة «المتبقي» في «الاستعلام عن فواتير المبيعات» تظهر سالبة عند وجود مرتجع نقدي (S3 · DISPLAY/AR)
- **الحالة:** مُصلَح في commit `e2d59378`؛ لم يُتحقق منه حياً بعد.
- **الدليل (21-12-2026، تحقق حي على v32 من الرأس 7c038261، بيانات تجريبية):** فاتورة نقدية `SINV-1` (10.000، مدفوعة) رُدَّ منها 5.000 نقداً (`SRET-1`)، وفاتورة آجلة `SINV-2` (5.000) سُدّدت بسند قبض `RCPT-2` عبر حوار الخزينة (بعد إصلاح 392 صارت «مدفوع»). البطاقات: الإجمالي 15.000، المحصَّل 15.000، المرتجعات 5.000، **المتبقي JOD 5.000- (سالب)** والمفترض 0.000؛ قبل السداد عرضت 0.000 (حدّها الأدنى صفر على الأرجح). السبب المرجَّح: `SalesInvoiceSummary.totalRemaining = totalAmount - totalPaid - totalReturns + refunded` (`lib/data/database/daos/sales_dao.dart:139`) وقيمة `refunded` تأتي من `refundedIn` (`lib/data/database/daos/sales_returns_ledger_dao.dart:168`) فتعود صفراً هنا رغم أن SINV-1 `partial_return` مدفوعة ومردود منها 5.000 نقداً. **الحالة: قيد الإصلاح (lane remainfix1).**
