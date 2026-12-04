# تقرير جرد التقريب (ح-5 الخطوة أ: اختبارات فقط)

> المنفِّذ: Avalon. الأساس: commit `cda6ce50`. **لا تغيير في `lib/` ولا `server/` ولا `mobile/` ولا `tool/` ولا `assets/` ولا قاعدة البيانات ولا اختبار قائم.** ملفات جديدة فقط: سبعة ملفات اختبار + ملفا مساعد + هذا التقرير، وملحق في آخر `defects_register.md` (DEFECT-209…220).
> القرار الملزم (ح-5): كل القيود تتوازن تماماً؛ البواقي تُعالَج داخل المحرك قبل الترحيل لا في حساب فروق التقريب؛ مطابقة المخزون بصفر تام. المرجع: `final_alignment_part1.md` §1-هـ (الأسطر 98-130) و`schema_202_design_v8.md` البند 5.
> كل رقم هنا **شُغِّل** على SQLite في الذاكرة بالـDAO أو المولِّد الحقيقي (سجلات `D:\qa\logs\full_gate_picpos_2026120{4,5}_*.log`)؛ وما لم يُشغَّل مذكور صراحةً في §8.

## 1) طريقة القياس

`createJournalEntry` (`accounting_dao_writes.dart:191-205`) يقرّب كل سطر على حدة ثم يحسب الفرق بالوحدات الصغرى؛ فإن بقي فرق ≠ 0 كتب سطراً على حساب الغرض `rounding_difference` (`:225-242`). فالباقي الذي وصل الكاتب = (دائن − مدين) لذلك السطر في القيد المحفوظ. أداة القياس `test/helpers/rounding_inventory_probe.dart` تقرأ كل القيود الناشئة عن المسار (`journal_entries.id` الأكبر من علامة ما قبل التشغيل) وتحسب لكل منها: المدين/الدائن بالوحدات الصغرى، وعدد أسطر `rounding_difference`، وصافيها؛ وتعدّ صفوف `failed_autoposts` الجديدة والخطأ المرمي. المعيار `zeroResidual` = قيد صدر بلا خطأ ولا فشل ترحيل، والباقي صفر في **كل** قيد على حدة (فلا يُلغي باقي القيد باقي عكسه)، وبلا سطر `rounding_difference`. سياسة تقريب النقد تكتب عن قصد على الحساب نفسه فيُمرَّر مقدارها (`policyAdjMinor`) ويُطرح. وضع العميل (دمج الباقي في أكبر طرف) لا يظهر في القياس لأنه خاص بغياب الحساب محلياً؛ ثُبِّت في خط أساس الكاتب §5.

المدخلات العدائية: كسور فوق ثلاث خانات (0.3334، 0.0001)، أسطر بثلاثة أنواع صنف (حسابات مخزون 1131/1134/1136 تُقرَّب كلٌّ على حدة)، JOD بثلاث خانات (0.333/0.667/1.001)، ضريبة 16%، خصم 7%، كميات 0.333×3.001، دفعة جزئية 37%، تقريب نقد 0.05/0.25/1.00، رواتب 1234.567/999.999/1111.111 مع تأمين 5%/10% وضريبة 10%، توزيع 100.001 و1000.001 على ثلاثة بنود، 100 على 3 فترات، عملتان على حساب مورد واحد.

## 2) جدول مسارات الترحيل

«غير مقرَّب» = هل يمرّر المولِّد للكاتب مبلغاً بأكثر من ثلاث خانات يعتمد على تقريب الكاتب. «موازنة قائمة» = وجود اختبار قديم يؤكد توازن القيد (قد يستعمل `closeTo(…, 0.01)` فلا يلتقط وحدة صغرى؛ بحث بقراءة، لم يُشغَّل). اختباراتي: `S`=`rounding_inventory_sales_test`، `V`=`…_ledger_test`، `P`=`…_hr_test`، `M`=`…_stock_test`، `R`=`…_recon_test`، `X`=`…_fx_test`، `C/A`=`…_close_assets_test`، `W`=`rounding_writer_baseline_test`.

| # | المسار | `createJournalEntry` (ملف:سطر) | المولِّد / المدخل | غير مقرَّب؟ | موازنة قائمة | اختبار الجرد | النتيجة |
|---|---|---|---|---|---|---|---|
| 1 | بيع نقدي | `accounting_autopost_cash_sale_dao.dart:413` (بناء `:78-398`) | `createSalesInvoice` ← `dispatchSaleAutoPost` | جزئياً: الإيراد والخصم مشتقان بالطرح (`accounting_autopost_dao.dart:55-81`)، المدفوع والضريبة من صف الفاتورة | نعم `pir_sale_to_ledger_test:183` | S1، S1b | **ملزِم، باقٍ 0** |
| 2 | بيع آجل/جزئي | `accounting_autopost_documents_dao.dart:225` | `autoPostCreditSale` (`total−paid` خام) | جزئياً | نعم `partial_cash_no_customer_balance_test:92` | S2، S2b | **ملزِم، باقٍ 0** |
| 3 | سياسة تقريب النقد | `…cash_sale_dao.dart:270-294`، `journal_entry_factory.dart:478-497` | `roundingAdjustment` | لا (سطر مقصود) | — | S3 (0.05/0.25/1.00) ملزِم؛ S3b | باقٍ 0؛ **DEFECT-217** (سطر على `rounding_difference`) |
| 4 | **مصنع القيود (مسار الكاشير)** | `journal_entry_factory.dart:224` (بناء `:342-629`) | `generateSalesAccountingEntry` ← `sales_transaction_orchestrator.dart:464` | **نعم**: مدين COGS مجموع خام (`:376-390`) ودائن المخزون مجاميع خام لكل نوع (`:564-569`) | نعم `accounting_double_entry_test:75` | S4، S4c، S4d ملزِمة؛ S4b | باقٍ 0 إلا JOD: **−1، DEFECT-209** |
| 5 | إيراد مؤجل وتأكيد التسليم | `…delivery_repair_dao.dart:72,154` | `total/paid` خام، طرفان | نعم لكن من مبلغ واحد | لا | — | **لم يُجرَد** (§8) |
| 6 | فاتورة شراء | `purchase_dao.dart:611` (بناء `:469-592`) | `createPurchaseInvoice` (`resolvePurchaseLineNets` + `round`) | لا | نعم `accounting_double_entry_test:399`، `purchase_discount_before_tax_test:145` | S5، S5b | **ملزِم، باقٍ 0** |
| 7 | تسوية تكلفة مخزون سالب | `purchase_dao.dart:663`، `purchase_payments_dao.dart:83` | طرفان من مبلغ واحد | نعم لكن من مبلغ واحد | لا | — | لم يُجرَد |
| 8 | سداد/قبض مرتبط بفاتورة | `…documents_dao.dart:518,556,666` | `autoPostPayment`/`autoPostReceipt` (`amount+discount` خام) | نعم | نعم `failloud_b7_test:547` | S5b (نقدي بلا خصم) | ملزِم، باقٍ 0؛ بخصم راجع V |
| 9 | إلغاء بيع/شراء/مرتجع وعكس القيود | `sales_actions_dao.dart:392`، `purchase_void_dao.dart:189,219,314`، `accounting_dao_writes.dart:793,1547,1660,1757`، `api_purchase_handler.dart:909`، `purchases_repository_impl.dart:1437` | قلب أسطر محفوظة | لا (متوازن بالبناء) | جزئياً | — | لم يُجرَد (بالقراءة: متوازن بالبناء) |
| 10 | مرتجع مبيعات | `accounting_autopost_sales_return_dao.dart:448` | `processSalesReturn` ← `autoPostSalesReturn` | جزئياً (من المستدعي) | نعم `returns_accuracy_b9_test:170` | S6 جزئي، S8 كامل بفرق نقد | **ملزِم، باقٍ 0** |
| 11 | مرتجع مشتريات | `accounting_autopost_purchase_return_dao.dart:408` | `processPurchaseReturn` ← `autoPostPurchaseReturn` | جزئياً | على الأرجح `returns_accuracy_b9_test:316` | S7 | **ملزِم، باقٍ 0** |
| 12 | مصروف تشغيلي | `accounting_autopost_purchase_return_dao.dart:94` | `recordAndPostOperationalExpense` | نعم (طرفان من مبلغ) | نعم `exp_rest_b13_test:106` | V2 | **ملزِم، باقٍ 0** |
| 13 | سند قبض/صرف | `treasury_voucher_dao.dart:687` (`:655-676`) | `createReceiptVoucher`/`createPaymentVoucher` (`amount+discount` خام، 3 أسطر) | **نعم** | غير مؤكد | V (3dp نظيف ملزِم) | نظيف 0؛ مبلغ 0.3334: **±1، DEFECT-210** |
| 14 | سند تحويل حسابين | `voucher_account_transfer_dao.dart:218` (`:192-217`) | `createAccountTransferVoucher` | **نعم** | نعم `staged_transfer_accounts_test:239` | V1d | **+1، DEFECT-211** |
| 15 | إغلاق خزنة، فرق وردية، تسليم عهدة | `treasury_transactions_dao.dart:408`، `treasury_shift_settlement_dao.dart:279`، `treasury_shift_close_safes_dao.dart:388`، `distribution_rep_ops_dao.dart:137` | طرفان من مبلغ واحد | لا | نعم `pir_shift_closing_variance_test:169` | — | لم يُجرَد |
| 16 | رواتب (`postPayrollRun`) | `hr_payroll_posting_dao.dart:148` | مجاميع لكل (حساب، مركز) كل منها `round` على حدة (`:118-128`) | **نعم** | نعم `hr_payroll_j4_test:522` | P1 | **ملزِم، باقٍ 0** بالمدخل المذكور |
| 17 | استحقاق رواتب، دفع راتب، سلفة | `hr_extensions.dart:450,712,917` | `payable` مقابل `amount+advances` (يسمح فرق ≤0.01 `:525`) | جزئياً | نعم `go_blockers_payroll_test:297` | — | لم يُجرَد |
| 18 | إهلاك شهري | `fixed_assets_dao_ext.dart:491` | `runMonthlyDepreciation` (قسط خام) | قسط خام لطرفين | **لا** | V3 | JE ملزِم باقٍ 0؛ سجل ≠ أستاذ: **DEFECT-212** |
| 19 | أصول: شراء، بيع، تحويل، إعادة تقييم، طلب تصرف | `fixed_assets_dao_ext.dart:243,634,810,861,878`، `asset_disposals_dao.dart:386` | `disposeAsset`/`revalueAsset`… | بيع: خام (سجل الإهلاك خام) | بيع فقط `asset_disposals_dao_test:159` | A1 (بيع بعد 12 قسطاً، إعادة تقييم) | **ملزِم، باقٍ 0**؛ الباقي لم يُجرَد |
| 20 | تكلفة محمَّلة | `landed_cost_dao.dart:464` | `applyLandedCost` (قيد من مجموع واحد) + توزيع بخانتين (`:207-218`) | التوزيع نعم | نعم `landed_cost_wac_e2e_test:219` | V6 | JE باقٍ 0 ملزِم؛ Σ التوزيع: **DEFECT-214** |
| 21 | توزيع مصروف على الأصناف | لا يقيّد (`expense_allocation.dart:81`) | `allocateExpense` | نعم (خانتان) | لا | V5 | **DEFECT-215** |
| 22 | إعادة تقييم عملة (غير محققة) | `fx_revaluation_dao.dart:336,378` | `revalueOpenForeignBalances` | **نعم** (قطع 0.01 لكل حساب) | نعم `phase9_fx_test:131` | X1 | **±1، DEFECT-219** |
| 23 | فرق صرف محقَّق | `fx_revaluation_dao.dart:89` (خاص) | عبر بيع/شراء بعملة (`sales_mutations_dao.dart:861,1397`) | طرفان من `round(...)` | نعم `phase9_fx_test` | — | لم يُجرَد |
| 24 | جدولة مؤجلة | `deferred_schedule_dao.dart:104` | `processDueRecognitions` (`مبلغ/فترات` خام) | قسط خام لطرفين | **لا** | V4 | JE بلا باقٍ؛ **DEFECT-213** (اعتراف أستاذ 33.333 من 100) |
| 25 | أوراق تجارية وإيصال شيك | `commercial_papers_dao.dart:717`، `cheque_receipt_jes.dart:78`، `cheque_receipt_drift_repair_service.dart:241` | `paper.amount` على الطرفين | لا | غير مؤكد | — | لم يُجرَد |
| 26 | مطابقة بنك | `bank_reconciliation_dao.dart:352` | `difference.abs()` طرفان | لا | لا | — | لم يُجرَد |
| 27 | ولاء ورصيد افتتاحي طرف | `loyalty_flow_dao.dart:391`، `loyalty_points_ledger.dart:327`، `party_dao.dart:442` | `round(points×rate)` طرفان | لا | لا | — | لم يُجرَد |
| 28 | تصنيع: بدء وإتمام | `manufacturing_dao.dart:444,653,715` | `startProduction`/`completeProduction` (WIP خام مقابل مجاميع حسب النوع) | **نعم** | لا | M1 (ثلاثة أنواع، هدر 3%، تكاليف إضافية 7.7777) | **ملزِم، باقٍ 0** |
| 29 | تصنيع: عكس، تشفية | `manufacturing_dao.dart:852`، `butchery_costing.dart:141,201` | مشتقان بالطرح (`roundAllocationsTo` + باقٍ على الأكبر) | جزئياً | تشفية: `butchery_costing_phase_c_test:214` | — | لم يُجرَد |
| 30 | جرد وتسوية مخزون | `inventory_dao.dart:463,516,1271,1487`، `cycle_count_dao.dart:641`، `inventory_account_resolver.dart:344` | `finalizeAudit` (عجز/فائض: مجموع خام مقابل أنواع) | **نعم** | نعم `count_dedup_e2e_test:139` | M3 | **ملزِم، باقٍ 0** |
| 31 | تحويل مخزون | `inventory_transfers_dao.dart:233,256`، `wh_transfer_service.dart:89` | `transferStock` | **نعم** | نعم `requisition_transfer_e2e_test:156` | M2 (القيدان out/in) | **ملزِم، باقٍ 0**؛ `WhTransferService` لم يُجرَد |
| 32 | سندات مخزون | `inventory_service.dart:229,439`، `api_data_inventory.dart:576` | `createAddingBond`/`createIssueBond` | **نعم** | لا | M4، M5 | **ملزِم، باقٍ 0**؛ مسار API لم يُجرَد |
| 33 | إعادة تصنيف مخزون | `inventory_reclassification.dart:271` | مشتق بالطرح | لا | نعم `inventory_reclassification_test:189` | — | لم يُجرَد |
| 34 | إقفال السنة وخدمة الإقفال | `accounting_fiscal_dao.dart:265`، `closing_entry_service.dart:140` | `closeFiscalYear` (`|net|>0.001` مقابل `netProfit`) | **نعم** | ميزانية فقط `fs_02_fiscal_close_test:89` | C1 | نظيف 0؛ حساب صافيه 0.001: **−1، DEFECT-220**؛ الخدمة لم تُجرَد |
| 35 | تسوية ضريبة، إعادة عرض، تصحيح طريقة دفع | `e_invoicing_dao.dart:1015`، `restatement_dao.dart:98`، `sale_receiving_safe_accounts.dart:191` | مشتق بالطرح/من المستدعي | جزئياً | لا | — | لم يُجرَد |
| 36 | قيد يدوي ومسودة | `accounting_dao_writes.dart:1795`، شاشات اليومية | مستدعٍ مباشر للكاتب | نعم | نعم `je_deterministic_balancing_test` | W | خط أساس الكاتب §5 |
| 37 | مصنع مشتريات/مرتجع/إقفال وردية | `journal_entry_factory.dart:638,746,862` | `generate*AccountingEntry` | — | — | — | **لا مستدعٍ حي في `lib/`** خارج غلافات `AccountingService` (بحث `.generate*(`) فلم تُجرَد |

## 3) نتائج القياس (الاختبارات الملزِمة)

كل سطر أخضر اليوم ويحرس المسار ضد الانحدار؛ القيم من المخرج الحقيقي:

| الاختبار | المدخل | باقٍ بالوحدات الصغرى | سطر `rounding_difference` |
|---|---|---|---|
| S1 بيع نقدي | 3 أسطر 1.111/2.222/0.333×3.001 + 16% + 7%، 3 أنواع (JE 7432) | 0 | 0 |
| S1b بيع نقدي JOD | 0.333/0.667/1.001 + 16% + 7% | 0 | 0 |
| S2/S2b آجل وجزئي 37% | نفسه | 0 | 0 |
| S3 تقريب نقد 0.05/0.25/1.00 | فروق 0.024/−0.076/−0.326 | 0 بعد طرح المقصود | 1 (مقصود) |
| S4/S4c مصنع القيود | الأول بدفعة كاملة وجزئية 37% | 0 | 0 |
| S4d مصنع + تقريب 0.05 (−0.018) | | 0 بعد طرح المقصود | 1 (مقصود) |
| S5/S5b شراء آجل بخصم 0.333 ونقدي | 3 أسطر + ضريبة 16% | 0 | 0 |
| S6/S7/S8 مرتجعات | مبيعات جزئي 0.111، مشتريات 0.333/0.111/0.777، مبيعات كامل بفرق نقد | 0 | 0/0/1 (مقصود) |
| V1 سندات 3dp (333.333+11.111؛ 100.0004+7%) | | 0 | 0 |
| V2 مصروف 1.0003 | | 0 | 0 |
| V3 إهلاك 12 قسطاً (القيود) | 1000/36 | 0 | 0 |
| V4/V6 (القيود) | 100/3 فترات، 100.001 تكلفة محمَّلة | 0 | 0 |
| A1 بيع أصل بعد إهلاك خام، إعادة تقييم 700.1234 | | 0 | 0 |
| C1 إقفال بإيرادين 10.000 و0.100 | | 0 | 0 |
| P1 رواتب 3 موظفين (JE 3680245) | | 0 | 0 |
| M1 تصنيع بدء/إتمام، M2 تحويل، M3 جرد، M4/M5 سندات | ثلاثة أنواع وكسور 4 خانات | 0 | 0 |

## 4) اختبارات المواصفة المتخطّاة (فشلت فعلاً عند رفع التخطي) والعيوب المسجَّلة

لكل منها اختبار «الوضع الحالي» ملزِم يثبّت القياس الفاشل (أخضر اليوم) واختبار «المواصفة» بالتأكيد الصحيح متخطٍّ بـ`skip: 'DEFECT-NNN: …'`. **التحقق من الفشل**: نُسخ الملفات الخمسة مؤقتاً إلى `test/integration/rounding_inventory_tmp_noskip_*_test.dart` بدالة `test` تتجاهل `skip`، شُغِّلت بالبوابة، ثم **حُذفت النسخ** (التحقق: `Get-ChildItem test/integration/rounding_inventory_tmp_*` فارغ؛ والملفات الأصلية لم تُعدَّل). المخرجات الفعلية للتأكيد الصحيح:

| DEFECT | المسار | المدخل | المخرج عند رفع التخطي | الباقي |
|---|---|---|---|---|
| 209 | مصنع القيود (الكاشير) | JOD 3 أسطر، تكاليف 0.1117/0.2223/0.3337، 3 أنواع، 16%، 7% | `Expected: true, Actual: false` — `S4b: residualMinor=-1 roundingLines=1 JE[sales_invoice] Dr=4202 Cr=4202` | −1 |
| 210 | سند قبض/صرف | مبلغ 0.3334 + خصم 0.3334 | قبض: `residualMinor=-1 roundingLines=1 Dr=667 Cr=667`؛ صرف: `+1` | ∓1 |
| 211 | سند تحويل حسابين | 0.3334 + 0.3334 | `residualMinor=1 roundingLines=1 Dr=667 Cr=667` | +1 |
| 212 | إهلاك (سجل مقابل أستاذ) | 1000 على 36 شهراً × 12 | `Expected: <333336> Actual: <333333>` (وحدات صغرى) | 3 |
| 213 | جدولة مؤجلة | 100 على 3 فترات | `Expected: <100000> Actual: <33333>`؛ `posted=3 distinctJe=1` | 66667 لا يُعترَف به |
| 214 | تكلفة محمَّلة | 100.001 على 3 بنود | `Expected: <100001> Actual: <100000>` | −1 |
| 215 | توزيع مصروف | 1000.001 على 3 | `Expected: <1000001> Actual: <1000000>` | −1 |
| 216 | مطابقة المخزون | فرق 0.009 | `Expected: false Actual: <true>` (`isBalanced`) | 9 |
| 182 | مطابقة المخزون (عمى) | حركة 5×10 بلا قيد (فجوة 50.000) | `Expected: false Actual: <true>` | 50000 |
| 217 | سياسة تقريب النقد | فرق 0.024 | `Expected: <0> Actual: <1>` (عدد أسطر `rounding_difference`) | 0 (مقصود) |
| 218 | `assertBalanced` | 100.010 مقابل 100.000 | يرمي `UnbalancedJournalException` (الكاتب يقبله) | 10 |
| 219 | إعادة تقييم عملة | دولار +0.012 ويورو −0.011 لمورد واحد | `X1: roundingLines=2` (القيد +1 وعكسه −1) | ±1 |
| 220 | إقفال السنة | إيرادان 10.000 و0.001 | `C1: residualMinor=-1 roundingLines=1 JE[fiscal_close] Dr=10001 Cr=10001` | −1 |

العيوب 209-220 مسجَّلة في `defects_register.md` (الحالة «مفتوح»)؛ وDEFECT-182 قائم سابقاً وأشار إليه 216. **تحفظ بالصدق:** 210 و211 يتطلبان أن يمرّر المستدعي مبلغاً بأكثر من ثلاث خانات (لـ3dp لا باقٍ لأن `round(a+d)=a+round(d)`)، ولم يُقَس أي مستدعٍ فعلي؛ و219 و220 حالتان نادرتان (عملتان على مورد واحد؛ حساب صافيه 0.001)؛ أما 209 فمدخله واقعي (تكلفة WAC بأربع خانات في المسار الفعلي للكاشير).

## 5) خط أساس الكاتب `writer_tolerance_baseline`

`rounding_writer_baseline_test.dart` (11 ملزِماً + 1 متخطّى، كلها تحمل الوسم `writer_tolerance_baseline`):
- (أ) باقٍ ≤ 0.010 ⇒ سطر `rounding_difference`: +1 وحدة ⇒ دائن 0.001؛ ثلاثة أسطر 0.3334 مقابل 1.0 ⇒ مدين 0.001 (الكاتب يقرّب كل سطر على حدة)؛ عند الحد بالضبط (10) ⇒ سطر 0.010؛ المتوازن ⇒ بلا سطر.
- (ب) باقٍ > 0.010 (11) ⇒ رفض بـ«خطأ في قيد اليومية … لا يساوي الدائن» ولا يُكتب شيء.
- (ج) وضع العميل وغياب الحساب ⇒ لا سطر إضافي ويُدمج الباقي في أكبر ساق دائنة (100.001).
- (د) الحراس: `balanceTolerance=0.01` و`balanceToleranceMinorUnits=10`؛ `assertBalanced` (عائم) يرفض 0.010 ويقبل 0.009؛ `JournalBalance.isBalanced` يقبل 10 ويرفض 11؛ المصنع ومزامنة القيود تقرآن الحد من `FinancialUtils`. **تباين مكتشف:** `assertBalanced` يرفض 10 وحدات بينما الكاتب والمصنع يقبلانها (DEFECT-218).
عند الخطوة (ج) «قلب الحد إلى صفر» تُقلب هذه التوقعات ولا تُحذف.

## 6) المطابقة (ش12)

`rounding_inventory_recon_test.dart` (4 ملزِمة + 2 مواصفة متخطّاة):
- ملزِم: فرق 9 وحدات صغرى (0.009) ⇒ `isBalanced == true`؛ 11 وحدة ⇒ false (الحد `< 0.01`، `accounting_reports_dao.dart:1828`) — السلوك الحالي.
- ملزِم (DEFECT-182): حركة 5×10 تدخل `stock_movements` وحده فتكون فجوة دفتر الحركات عن الأستاذ **50.000** (Σ حركات 150.0، الأستاذ 100.0) بينما `delta = 0.0` و`isBalanced == true`.
- مواصفة متخطّاة: (1) 9 وحدات ⇒ غير متزنة (`DEFECT-182/DEFECT-216`)؛ (2) فجوة الحركات 50.000 ⇒ غير متزنة (`DEFECT-182`). كلاهما فشل عند رفع التخطي (`Expected: false Actual: <true>`).

## 7) أوامر التحقق ونتائجها (حالة نهائية)

| الأمر | النتيجة |
|---|---|
| `dart analyze test` | **0 أخطاء**؛ 336 ملاحظة قائمة (42 تحذيراً) كلها في ملفات قديمة، ولا شيء في ملفاتي (بحث `rounding_` فارغ) |
| `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target <ملف>` | كلها `exit=0`: `rounding_writer_baseline_test` +11 ~1 · `rounding_inventory_sales_test` +16 ~2 · `rounding_inventory_ledger_test` +12 ~6 · `rounding_inventory_hr_test` +1 · `rounding_inventory_stock_test` +5 · `rounding_inventory_recon_test` +4 ~2 · `rounding_inventory_fx_test` +1 ~1 · `rounding_inventory_close_assets_test` +4 ~1 · `rounding_inventory_mutation_test` +2 |
| `-Target test/structural` | `exit=0`: +1017 ~6 (يشمل سقوف الحجم) |
| `-Target test/unit/api_handler_perm_gate_grep_test.dart` | `exit=0`: +12 |
| **طفرة (mutation)** | `rounding_inventory_mutation_test.dart` (أخضر): مولِّد قيد بيع بنسخة محلية في ملف اختبار (لا في `lib/`) بنمط ح-5 (الضريبة مقرَّبة والإيراد بالطرح) يمرّ بمعيار `zeroResidual` (باقٍ 0)؛ والطفرة (تعطيل التقريب والاشتقاق بالطرح) تُنتج `residualMinor=1 roundingLines=1 Dr=9410 Cr=9410` فيفشل المعيار نفسه الذي تحرسه كل الاختبارات الملزِمة. وفي المسارات الحقيقية أثبت رفع التخطي (§4) أن المعيار يفشل على العيوب الفعلية. |

حجم الملفات (بايت، كلها LF بلا CR، دون 30KB، مقيسة): sales 19393 · ledger 15798 · writer_baseline 10814 · stock 8468 · recon 8123 · probe 6369 · close_assets 6165 · fx 5055 · mutation 4668 · hr 4363 · stubs 1973 · وهذا التقرير 26518 (و`defects_register.md` بقي CRLF خالصاً: 1350 CR = 1350 LF، بلا LF منفرد). الجولة الكاملة `test/` لم تُشغَّل (يشغّلها المالك).

## 8) ما لم يتحقق / المسارات غير المجرودة

- **لم تُجرَد (تصنيف بالقراءة فقط، الأرقام أعلاه في الجدول):** الإيراد المؤجل وتأكيد التسليم؛ تسوية المخزون السالب؛ إلغاء البيع/الشراء/المرتجع وعكس القيود؛ إغلاق الخزنة وفرق الوردية وتسليم العهدة؛ استحقاق الرواتب ودفع الراتب والسلفة (فيها فرق مسموح ≤0.01 عند `hr_extensions.dart:525`؛ ولاحظتُ أن إخفاق قيد دفع الراتب يُبتلَع في `catch` — تعليق في `salary_advance_settlement_test.dart:152` — لم أتحقق منه)؛ الأصول (شراء، تحويل، طلب تصرف)؛ فرق الصرف المحقَّق (دالة خاصة)؛ الأوراق التجارية وإيصال الشيك؛ مطابقة البنك؛ الولاء؛ الرصيد الافتتاحي؛ عكس التصنيع والتشفية؛ تسوية المخزون اليدوية والجرد الدوري؛ `WhTransferService`؛ مسار API لسندات المخزون؛ إعادة تصنيف المخزون؛ خدمة قيد الإقفال؛ تسوية الضريبة؛ إعادة العرض؛ تصحيح طريقة الدفع. بعضها (تسوية الضريبة `e_invoicing_dao.dart:992-1011` وخدمة الإقفال `:129-136`) فيه اشتقاق بالطرح أو عتبة 0.01 قد يولّد باقياً — **لم يُقَس**.
- **لم تُستعمل** قيود PG (ليست مطلوبة)؛ ولا بوابة PG. ولا الجولة الكاملة.
- **مدخلات DEFECT-210/211** اصطناعية على حدّ DAO (انظر التحفظ في §4)؛ ولم أحصِ مستدعياً يمرّر أكثر من ثلاث خانات.
- **وضع العميل مع غياب الحساب** مُثبَّت بقيد يدوي لا بمسار بيع كامل.
- **`remaining > 0` بغبار عائم:** في المصنع يُمرَّر `total - paid - roundingAdjustment` بلا تقريب (`sales_transaction_orchestrator.dart:475`)؛ لم أتحقق من أن غبار الفاصلة العائمة (≈1e-17) يفتح سطر ذمم بصفر.
- مسار الكاشير الفعلي عبر `SalesTransactionOrchestrator` كاملاً (مع إعداد `pos_total_rounding`) لم يُجرَّب؛ جُرِّب المصنع نفسه بأرقام الفاتورة المخزَّنة كما يمرّرها المنسّق.
- عدد الأنواع في بيانات الجرد ثلاثة؛ لم يُجرَّب نمط الصنف بلا حساب نوع مربوط.

## 9) الملفات الجديدة

`test/integration/rounding_writer_baseline_test.dart` · `rounding_inventory_sales_test.dart` · `rounding_inventory_ledger_test.dart` · `rounding_inventory_hr_test.dart` · `rounding_inventory_stock_test.dart` · `rounding_inventory_recon_test.dart` · `rounding_inventory_fx_test.dart` · `rounding_inventory_close_assets_test.dart` · `rounding_inventory_mutation_test.dart` · `test/helpers/rounding_inventory_probe.dart` · `test/helpers/rounding_inventory_stubs.dart` · هذا التقرير · ملحق DEFECT-209…220 (CRLF) في `.agents/qa/defects_register.md`.
