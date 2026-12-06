# تقرير ح-5 (ج-2): معالجة المدفوع الزائد (الباقي للعميل) بالموازنة بالبناء

> المنفِّذ: Avalon. الأساس: `773184e1`. لا commit ولا push. لا Drift ولا عمود ولا `database.dart` ولا `*.g.dart` ولا `schemaVersion` ولا ترحيل ولا `build_runner`. لم يُمَسّ `balanceToleranceMinorUnits` (= 0) ولا فرع الحجز على `rounding_difference`، ولا `lib/presentation/**` ولا `packages/**` ولا ملفات الحراسة المذكورة ولا الكاتب `accounting_dao_writes.dart`.

## 1) المشكلة بمخرجها (fail-first)

تشغيل `test/phase1/edit_guard_live_path` قبل أي تعديل (`run_full_gate.ps1`، سجل `D:\qa\logs\full_gate_picpos_20261206_152631.log`): `+2 ~1 -2`.

```
repository edit without a return still reverses and reposts [E]
  Exception: خطأ في قيد اليومية: المدين (26.01) لا يساوي الدائن (26.0) — المرجع: sale، الباقي بالوحدات الصغرى: 10
  package:picpos_erp/data/database/daos/accounting_dao_writes.dart 233:9
```
(وكذلك «cancelled return does not block repository edit»).

## 2) كيف يتصرف الإنشاء وكيف التعديل (مقيس)

**الإنشاء (البيع العادي) كان معطوباً بالعيب نفسه.** مسبار مؤقت (`createSalesInvoice` عبر `completeSalesTransaction`، بيع نقدي 16.000 لعميل مجهول، حُذف بعد القياس):

| `paid` | قبل الإصلاح |
|---|---|
| 16.0 | ينجح، قيد متوازن |
| 16.001 | `accounting_post_failed: القيد غير متوازن — مدين 26.001، دائن 26.0` ⇒ **تُرفَض البيعة كلها** |
| 16.01 | مدين 26.01 ≠ دائن 26.0، مرفوضة |
| 16.011 | مدين 26.011 ≠ 26.0، مرفوضة |
| 16.5 | مدين 26.5 ≠ 26.0، مرفوضة |
| 20.0 | مدين 30.0 ≠ 26.0، مرفوضة |

السبب: المصنع `generateSalesAccountingEntry` يدين النقد بـ`paid` ويدائن الإيراد بـ`paid + remaining` (= الإجمالي)؛ و`autoPostCashSale` (مسار الخادم/API) يدين `sale.paid` ويشتقّ الإيراد من `sale.total`. ولا قصّ في أي موضع: `sales_mutations_dao.dart` كان يخزّن `paid` خاماً ويكتب `paid_unallocated` و`_recordSalesReceipt` بالخام، والرصيد لا يُحدَّث إلا `if (remaining > 0)` (لا رصيد دائن للعميل في الإنشاء). الواجهة (`payment_sheet.dart`: `paidAmount = widget.total`) تقصّ عند الصافي، فلا يصل العيب إلا من الخادم/الاستيراد/تحويل العروض/تعديل الفاتورة. ويؤكد ذلك تعليق `invoice_edit_overpaid_party_balance_test.dart:136-140` («الواجهةُ تقصّ المدفوعَ عند الصافي… عيبٌ محاسبيٌّ خارجَ نطاق هذه المهمّة») وتعليق `sale_settlement_kind.dart` («over-paid (change given)» ⇒ cash).

**التعديل** (`updateFullSalesInvoice`): يخزّن `paid` خاماً ويحدّث رصيد العميل بـ`round(total − paid)` **بإشارته** (سالباً عند الزيادة) بينما الإنشاء لا يكتب سالباً — أي أن التعديل كان يفتح رصيداً دائناً للعميل لا وجود له في الأستاذ، ثم يعيد الترحيل بقيد مدينه `paid` ودائنه `total`.

## 3) المبدأ المعتمد ودليله

النقد الداخل = `min(المدفوع، الإجمالي − فرق التقريب)` بالوحدات الصغرى؛ الفائض فكّة تُرَدّ فلا قيد لها ولا يُخزَّن ولا يدخل الدرج. لعميل مسجَّل: **النظام لا يعامل الزيادة رصيداً دائناً/سلفة في الإنشاء** (`if (customerId != null && remaining > 0)`)، فاتُّبع الإنشاء حرفياً: لا رصيد دائن. وتعديل الفاتورة يمرّ بالدالة نفسها. فائض غير النقد (بنك/كليك/بطاقة) **ليس فكّة**: يبقى مرفوضاً بصوتٍ عالٍ (موازِن الصفر)، ولا يُحجز على أي حساب. الدفع المقسَّم: الفكّة تُخصم من حصّة النقد فقط.

**قرار `paid` المخزَّن في الاختبار الثاني:** الأصل 16.01؛ بدليل أن (أ) الدرج/`safe_transactions` يستلم المقصوص (16.0) فتخزين 16.01 يُفرّق الفاتورة عن الدرج والأستاذ، و(ب) الإنشاء بعد الإصلاح يخزّن 16.0، و(ج) رصيد العميل يصير سالباً بالخام — غُيّر التوقّع في سطر 63 من `edit_guard_live_path_test.dart` إلى `16.0` مع تعليق (المدخل `paid: 16.01` بقي كما هو).

## 4) الإصلاح ملفاً وسطراً

- `lib/core/utils/sales_payment_calculator.dart` (نهاية الملف): `SaleTender` و`settleSaleTender` (دالة نقية، وُضعت هنا لأن `database.dart` يستورده أصلاً ولا يجوز لمس `database.dart`). الطرح بـ`toMinorUnits`؛ `cash`/`credit` ⇒ قصّ كامل الفائض؛ `multiple`/`mixed` ⇒ قصّ من حصّة النقد فقط؛ غير ذلك لا قصّ.
- `lib/data/database/daos/sales_mutations_dao.dart` (~ بعد تعليق «Calculate remaining»): `createSalesInvoice` يقصّ `paid` و`cashAmount` للبيع (لا المرتجع) قبل `remaining` والحدّ الائتماني والإدخال والإيصال والقيد ⇒ يغطّي مسار الخادم (`api_sales_handler`) والأوركستريتر معاً.
- `lib/data/repositories/sales_transaction_orchestrator.dart` (~:471-475): المصنع يُمرَّر `invoice.paid` (المخزَّن المقصوص) و`remaining` منه، بدل `paid` الخام (عُدِّل بحجم أدنى بسبب سقف الحجم؛ لم يُضَف استيراد).
- `lib/data/repositories/sales_repository_impl.dart` (`updateFullSalesInvoice`، بعد `final total`): `paid = settleSaleTender(... cashAmount: oldInvoice.cashPaid).paid` ⇒ المخزَّن والمُعاد ترحيله ورصيد الطرف والتزامن بالقيمة المقصوصة.

## 5) المسارات الشقيقة (جرد مقيس)

| المسار | يمرّ بالمصنع؟ | يقصّ `paid`؟ | الحكم / الاختبار |
|---|---|---|---|
| إنشاء بيع (أوركستريتر → DAO → المصنع) | نعم | الآن نعم (DAO) | مُصلَح؛ `sale_overpayment_balance_test` |
| إنشاء بيع مباشر بالـDAO (الخادم، `autoPostCashSale`) | `autoPostCashSale` | الآن نعم | مُصلَح؛ اختبار DAO مباشرة (3 قيم) |
| إيراد مؤجَّل (توصيل غير مسلَّم، `_autoPostDeferredRevenue`) | لا | الآن نعم (قبله) | مُصلَح بالقصّ المبكر؛ اختبار (16.01 و16.5) |
| `updateFullSalesInvoice` (نقد، آجل، مقسَّم) | `autoPostCashSale` | الآن نعم | مُصلَح؛ 5 قيم + مقسَّم + عميل مسجَّل + تعديلان متتاليان |
| دفع مقسَّم (نقد+بنك) إنشاءً | نعم | الآن نعم (من النقد) | `overpayment_siblings_test`: 4 قيم |
| زيادة بنكية/بطاقة/سالب صغير | — | لا (ليست فكّة) | مرفوضة بصوتٍ عالٍ؛ اختبارات رفض (إنشاء وتعديل) |
| `updatePurchaseInvoice` / `createPurchaseInvoice` | لا (`autoPostPurchase`/قيد مدمج) | لا؛ القيد من `total` وحده والدفع سند مستقل متّزن | سليم؛ الدفع الزائد سلفة للمورد **بتصميم مُختبَر** (`invoice_edit_overpaid_party_balance_test`)؛ أضيفت 0.001/0.010/0.011/0.5 إنشاءً وتعديلاً بلا قيد غير متوازن ورصيد = −الزيادة |
| `addPurchasePayment` / `updatePurchaseInvoicePayment` | `autoPostPayment` (Dr ذمم/Cr صندوق بالمبلغ نفسه) أو لا قيد | لا | متّزن بالبناء؛ **لم يُضف اختبار تجاوز** (لم يُقرأ له مدخل عدائي) |
| `updateSalesInvoicePayment` (تصحيح طريقة الدفع) | قيد تسوية | يرفض أي مجموع ≠ `paid` الأصلي | لا باقٍ |
| `editPurchaseReturn` / مرتجع المشتريات | `autoPostPurchaseReturn` | المبلغ من الكمية، و`resolvePurchaseReturnSettlement` يشتقّ النقد بالطرح (`gross − ap`) | متّزن بالبناء؛ بلا مبلغ مُدخَل |
| `cancelSalesReturn` | عكس قيود مخزَّنة | لا مبلغ مُدخَل | n/a |
| تعديل سند قبض/صرف | — | لا يوجد في `lib/data` أي تعديل/إلغاء سند (إنشاء فقط) | n/a |
| `recordVoucherAllocations` | بلا قيد | يرفض > مبلغ السند و`newPaid > total` | محروس؛ اختباراته قائمة |
| `convertDirect` (عرض سعر، `paid ?? q.total`) | عبر `completeSalesTransaction` | الآن نعم (DAO) | يستفيد من الإصلاح؛ لم يُضَف اختبار مباشر |
| `convertSalesOrder/PurchaseOrder` | `paid: 0` | لا مبلغ مُدخَل | n/a (توزيع التقريب بين الأجزاء خارج هذه المهمة) |
| `processExchange` | `postExchangeSaleLeg` (يحرس 0.01) | `clamp(0,∞)` مشتقّ من الدرج | خارج النطاق؛ لم يُقَس |

**لم يُسجَّل أي عيب مفتوح بـ`skip:`.** فرضتُ فرضيةً (تعديل فاتورة مقسَّمة بتغيير `paid` إلى 15 ينتج مدين 17 ≠ دائن 16) واختبرتها فتبيّن أنها لا تختلّ؛ بقي الاختبار بلا `skip`. سُجِّل **DEFECT-244** في `defects_register.md` (مُصلَح).

## 6) الاختبارات

- `edit_guard_live_path_test.dart`: الاختباران المطلوبان يمرّان دون تعديل مدخلهما؛ تعديل واحد: توقّع `paid` 16.0 (§3).
- `sale_overpayment_balance_test.dart` (21 اختباراً): إنشاء نقدي لـ16.001/16.01/16.011/16.5/20 (تُحفظ 16.0، الدرج = الدفتر = 16.0، كل قيد متوازن بالوحدات الصغرى، صفر سطر على `rounding_difference`/`cash_rounding`)؛ DAO مباشر؛ إيراد مؤجَّل؛ عميل مسجَّل (رصيد 0)؛ تعديل بالقيم نفسها؛ تعديلان متتاليان؛ رفض بنكي؛ رفض سالب صغير (-0.001) إنشاءً وتعديلاً (برسالة «لا يساوي الدائن»).
- `overpayment_siblings_test.dart` (15 اختباراً): مشتريات إنشاءً وتعديلاً (0.001/0.010/0.011/0.5)؛ مقسَّم نقد+بنك (4 قيم)؛ زيادة بنكية مرفوضة؛ تعديل مقسَّم بنقد زائد؛ تعديل مقسَّم بـ15.
- ملاحظة: تعليق `invoice_edit_overpaid_party_balance_test.dart:136-140` («غير مغطّى عمداً… سُجّل في التقرير») أصبح قديماً؛ لم يُلمَس الملف.

## 7) الطفرة (mutation)

إعادة الملفات إلى `HEAD` بنسخة بايت (`cmd /c "git show HEAD:path > file"`) ثم تشغيل `test/phase1/edit_guard_live_path` كاملاً، واسترجاع بتطابق SHA-256 (طُبّق على الإصدار النهائي):

| الطفرة | النتيجة |
|---|---|
| الملفات الأربعة معاً | `+15 ~1 -25` فشل |
| `sales_repository_impl.dart` فقط | `+30 ~1 -10` فشل (اختبارات التعديل) |
| `sales_mutations_dao.dart` فقط | `+25 ~1 -15` فشل (الإنشاء والـDAO والمؤجَّل) |
| `sales_transaction_orchestrator.dart` فقط | `+30 ~1 -10` فشل |

SHA-256 بعد الاسترجاع (مطابقة True للأربعة): orchestrator `342A7287…A767`، dao `35D3701E…E9DC`، edit `34006422…43EE`، helper `0FCD94F3…D7`.

## 8) أحجام الملفات (بايت LF)

| الملف | HEAD | الآن | سقف `file_size_baseline` |
|---|---|---|---|
| `sales_repository_impl.dart` | 37,906 | 38,409 | 41,160 |
| `sales_mutations_dao.dart` | 65,552 | 66,000 | 73,590 |
| `sales_transaction_orchestrator.dart` | 75,555 | 75,571 | 75,619 |
| `sales_payment_calculator.dart` | 4,298 | 7,112 | (تحت 30KB، غير مسجَّل) |

لم يُرفَع أي سقف. (أول نسخة للأوركستريتر بلغت 76,096 فتجاوزت السقف، فاستُبدلت بتمرير `invoice.paid` للمصنع.)

## 9) أوامر التحقق ونتائجها

- `dart analyze lib`: 0 أخطاء (3 info قائمة في ملفات لم أمسّها). `dart analyze test`: 0 أخطاء (43 تحذيراً قائماً؛ لا تحذير في ملفاتي بعد حذف استيراد غير مستعمل).
- `powershell -NoProfile -File D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-ERP -Fix` ⇒ `FAIL=0 WARN=0`، exit 0.
- نتائج الأهداف (`run_full_gate.ps1 -Target`): انظر الجدول التالي.

جميع الأهداف (53 هدفاً: `edit_guard_live_path` كاملاً، `test/structural` كاملاً، 11 ملف `rounding_*`، وكل ملف يذكر `updateFullSalesInvoice`/`updatePurchaseInvoice`/`reverseAndRepost`/`repostAfterReversal`) انتهت **exit=0**؛ الملخص الخام في `D:\qa\logs\c2_targets_summary.txt`. أهمها:

| الهدف | النتيجة |
|---|---|
| `test/phase1/edit_guard_live_path` | 00:56 +40 ~1: All other tests passed! |
| `test/structural` | 01:34 +1059 ~6: All other tests passed! |
| `test/integration/rounding_fix_b1_vouchers_test.dart` | 00:53 +29: All tests passed! |
| `test/integration/rounding_fix_b2_regression_test.dart` | 00:45 +34: All tests passed! |
| `test/integration/rounding_fix_c_generators_test.dart` | 01:06 +44: All tests passed! |
| `test/integration/rounding_fix_c_zero_tolerance_test.dart` | 00:26 +16: All tests passed! |
| `test/integration/rounding_inventory_close_assets_test.dart` | 00:13 +5: All tests passed! |
| `test/integration/rounding_inventory_fx_test.dart` | 00:08 +2: All tests passed! |
| `test/integration/rounding_inventory_hr_test.dart` | 00:08 +1: All tests passed! |
| `test/integration/rounding_inventory_ledger_test.dart` | 00:29 +14 ~1: All other tests passed! |
| `test/integration/rounding_inventory_mutation_test.dart` | 00:09 +2: All tests passed! |
| `test/integration/rounding_inventory_recon_test.dart` | 00:23 +11: All tests passed! |
| `test/integration/rounding_inventory_sales_test.dart` | 01:05 +35: All tests passed! |
| `test/integration/rounding_inventory_stock_test.dart` | 00:13 +5: All tests passed! |
| `test/integration/rounding_writer_baseline_test.dart` | 00:19 +10: All tests passed! |
| `test/integration/invoice_edit_overpaid_party_balance_test.dart` | 00:10 +2: All tests passed! |
| `test/integration/p1_issued_invoice_lock_test.dart` | 00:13 +4: All tests passed! |
| `test/phase1/edit_reversal_live_path/edit_reversal_live_path_test.dart` | 00:17 +6: All tests passed! |
| `test/scenarios/p3a_invoice_lock_and_payment_test.dart` | 00:40 +21: All tests passed! |

متخطّاة: `d_purchases_cost_audit_test` (13 ~ بـ`skip` قائم) و3 ملفات `*_pg_test` (تحتاج PG). لا فشل في أي هدف.


## 10) ما لم يتحقق / تحفظات

- لم يُشغَّل `test/` كاملاً (بتكليف). ولم تُشغَّل اختبارات `integration_pg`/`tool/pg/*` (5432/5433 ممنوعة؛ ما يعمل منها يعمل على 55432 كما في البوابة).
- مسار `processExchange` ومسار `convertDirect` لم يُضَف لهما اختبار تجاوز مباشر.
- التعديل لا يكتب `cashPaid/bankPaid/clickPaid` (سلوك قائم)؛ القصّ في التعديل المقسَّم يستعمل `oldInvoice.cashPaid` المخزَّن.
- تعديل فاتورة بإجمالي جديد يستعمل `roundingAdjustment` القديم (قائم قبل العمل، لم يُغيَّر).
- العميل في وضع client: الـ`paid` الخام يُرسَل للخادم والقصّ يقع عنده (DAO)؛ لم يُختبَر هذا الجزء من التزامن.
- الغرض هنا فكّة **النقد** فقط: فائض البطاقة/التحويل يبقى مرفوضاً بدل أن يُقصّ (قرار حذر؛ إن أرادت الإدارة قصّه فهو قرار منفصل).
