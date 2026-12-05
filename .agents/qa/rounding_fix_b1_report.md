# تقرير الدفعة ب-1 من إصلاح ح-5 (التقريب): DEFECT-209 / 210 / 211

> المنفِّذ: Avalon. الأساس: commit `82483fc2`. المبدأ: «الموازنة بالبناء قبل الكاتب»: الأطراف تُحسب بالوحدات الصغرى الصحيحة، فلا يصل للكاتب باقٍ. لا تغيير في الكاتب `accounting_dao_writes.dart` ولا `balanceTolerance` ولا حارس التوازن ولا أي جدول/ترحيل/صلاحية؛ ولا commit.

## 1) قبل الإصلاح (fail-first): مخرج الفشل الفعلي

رُفع `skip:` عن المواصفات الثلاث فقط ثم شُغِّلت بالبوابة (`run_full_gate.ps1 -Target …`)؛ السجلات `D:\qa\logs\full_gate_picpos_20261205_090030.log` (sales) و`…_090147.log` (ledger):

| المواصفة | المخرج الفعلي |
|---|---|
| DEFECT-209 (`sales_test`: JOD «الباقي صفر قبل الكاتب») | `Expected: true  Actual: <false>` — `S4b factory JOD: residualMinor=-1 roundingLines=1 JE[sales_invoice] Dr=4202 Cr=4202` |
| DEFECT-210 (`ledger_test`: قبض 0.3334 + خصم 0.3334) | `Expected: true  Actual: <false>`؛ الوضع الحالي: قبض `residualMinor=-1 … Dr=667 Cr=667`، صرف `+1` |
| DEFECT-211 (`ledger_test`: سند تحويل) | `Expected: true  Actual: <false>` — `V1d transfer spec: residualMinor=1 roundingLines=1 JE[payment_voucher] Dr=667 Cr=667` |

## 2) الإصلاح ملفاً ملفاً

- `lib/core/utils/financial_utils.dart` (+8 أسطر): دالتان `writerMinorUnits(v)` (= `toMinorUnits(double.parse(v.toStringAsFixed(decimalPlaces)))`، أي **تقريب الكاتب نفسه حرفاً بحرف** `accounting_dao_writes.dart:191-205`) و`writerRound(v)`. لم أستعمل `FinancialUtils.round` لأنه يقرّب بتطبيع عشري مسبق فقد يختلف عن الكاتب في حالات النصف (مثل 1.0005)، والمطلوب مطابقة الكاتب تماماً.
- `lib/services/journal_entry_factory/inventory_legs.dart` (+35): طريقة جديدة `saleInventoryCreditLegs` تبني ساقَي خروج المخزون لبيع الكاشير كما كانت داخل المصنع حرفياً (نفس الأسطر ونفس الترتيب والوصف والبوابات `> 0.001`: ساقا حسب النوع عبر `inventoryLegsByType` ثم تفصيل التصنيع المجمَّع بالحساب) وتُرجع مجموعها بوحدات الكاتب الصغرى. `inventoryLegsByType` نفسها لم تُمَسّ.
- `lib/services/journal_entry_factory.dart` (صافي −544 بايت عن HEAD): `generateSalesAccountingEntry`: تُحسب الساقان قبل مدين التكلفة، ويصير `debit` تكلفة المبيعات = `fromMinorUnits(Σ دوائن المخزون المقرَّبة)` بدل `totalCogsDebit` الخام (البوابة `totalCogsDebit > 0.001` باقية مع `&& invLegs.minor > 0`)، وتُضاف الساقان في موضعهما الأصلي بعد ساق الضريبة. المتغير `totalCogsDebit` ما زال موجوداً للبوابة فقط.
- `lib/data/database/daos/treasury_voucher_dao.dart` (+9/−1): في `_createVoucherJournalEntry`: `amount` و`discount` يُقرَّبان كلٌّ على حدة ثم `totalAmount = writerRound(amount + discount)` (= Σ المقرَّبين بالوحدات الصغرى). وفي أول `createReceiptVoucher` و`createPaymentVoucher` (بعد `validateFinancialPeriod`) يُقرَّب `amount`/`discount` قبل أي استعمال (انظر §5).
- `lib/data/database/daos/voucher_account_transfer_dao.dart` (+3/−1): الأمر نفسه: بعد فحص `amount <= 0` يُقرَّب المبلغ والخصم، و`total = writerRound(amount + discount)`.

مستدعو `totalCogsDebit`/`inventoryLegsByType` غير مسار الكاشير: `inventoryLegsByType` تُستعمل أيضاً في `generateReturnAccountingEntry` (مرتجع مبيعات المصنع) وليس لها مستدعٍ حي في `lib/` سوى غلاف `AccountingService`؛ **لم أغيّرها** (ولا تغيّر ناتجها). `totalCogsDebit` محلي في `generateSalesAccountingEntry` وحده. المصنع لا يخدم المرتجع (المنسّق يتخطاه عند `saleType == 'return'`). `autoPostCashSale`/`autoPostCreditSale` لم تُلمَس. مستدعو `createJournalEntry` الآخرون لم يُلمَسوا.

## 3) قرار كل اختبار «حالي ملزِم» (لا حذف ولا تضعيف)

| الاختبار | القرار | السبب |
|---|---|---|
| `sales_test` S4b «الوضع الحالي باقٍ −1» | **عُدِّل** إلى: بعد إصلاح 209: `posted`، `residualMinor == 0`، `roundingLines == 0`، `debitMinor == creditMinor` | المواصفة (بعد رفع skip) تؤكد `zeroResidual` فقط؛ أبقيتُه وأضفتُ تأكيد تساوي المجموعين. الفعلي بعد الإصلاح: `Dr=4202 Cr=4202 roundingLines=0` |
| `ledger_test` V1 قبض 0.3334+0.3334 (−1) | **عُدِّل**: باقٍ 0، بلا `rounding_difference`، `Dr == Cr == 666` | تأكيد أقوى (قيمة الإجمالي) مما تؤكده المواصفة |
| `ledger_test` V1 صرف 0.3334+0.3334 (+1) | **عُدِّل** كما سبق | لا مواصفة مقابلة للصرف إطلاقاً |
| `ledger_test` V1d تحويل (+1) | **عُدِّل**: باقٍ 0، بلا سطر فرق، `Dr == Cr == 666` | يغطّي ما تغطّيه المواصفة وزيادة |

المواصفات الثلاث المرفوع عنها skip بقيت (بنصها) وخضراء. لم يبقَ `skip:` لـ209/210/211.

## 4) اختبارات جديدة

`test/integration/rounding_inventory_sales_test.dart` (داخل مجموعة S4؛ `factorySale` صار يقبل `cogsBreakdown` اختيارياً): 
- ثلاث فواتير عدائية: نوع صنف واحد (3×0.667 بتكلفة 0.3337)، نوعان (تكاليف 0.1004/0.1002)، ثلاثة أنواع (1.5×0.3336، 0.333×0.2223، 7×0.0143 بضريبة 16%/16%/5% وخصم 5%): تؤكد `zeroResidual` وبلا `rounding_difference` و`Dr == Cr` ومدين تكلفة المبيعات = Σ دوائن حسابات المخزون (1131/1134/1136/inventory) بالوحدات الصغرى. الفعلي: Dr=Cr = 3306 / 6700 / 11841.
- اختبار مختلط: ساقا نوع + `cogsBreakdown` (ثلاث أسطر على 1131 و1134) بكسور عدائية: Dr=Cr=7201 وبلا سطر فرق.
- اختبار انحدار (ثلاث عيّنات، تكاليف ≤3 خانات بكميات تجعل تكلفة السطر ≤3 خانات): يقارن القيد الفعلي بنموذج ما كان يفعله الكود القديم (مدين COGS = تقريب المجموع الخام؛ دائن كل نوع = تقريب مجموعه الخام) فيطابق **بالضبط**. وأثبتُّ بالطفرة (§6) أنه **يمرّ على الكود القديم نفسه أيضاً** أي أن الناتج لم يتغيّر فعلاً (لا مجرد توافق مع النموذج).
- مرتجع: لا ينطبق على المصنع (انظر §2).

`test/integration/rounding_fix_b1_vouchers_test.dart` (جديد، LF، 29 اختباراً): ستة أزواج (مبلغ، خصم) بأكثر من ثلاث خانات (0.3334/0.3334، 5.5555/2.2225، 100.0004/7.0003، 12.3456/0.6667، 0.0007/0.0007، 1000.1236/333.3333) × أربعة مسارات (قبض، صرف، تحويل-صرف، تحويل-قبض): باقٍ 0، بلا سطر فرق، `Dr == Cr == m(a)+m(d)`، والمبلغ/الخصم المخزَّنان في `safe_transactions` = المقرَّبان. وخمسة أزواج بثلاث خانات فأقل (333.333/11.111، 0.1/0.2 بغبار عائم، 12.345/0.001، 99.999/0، 0.007/0.007) × (قبض، صرف، تحويل): الناتج نفسه، والمخزَّن = المدخل **تماماً** (`row.amount == x.a`)، مع تأكيد أن الصيغة القديمة `m(a+d) == m(a)+m(d)` لهذه المدخلات (فلا فرق بين القديم والجديد). (يمرّر على الكود القديم أيضاً: +5 في الطفرة.)

## 5) تخزين المبلغ في السند (القرار)

القراءة: كان السند يخزّن **الخام**: `safeTransactions.amount/discount` من `amount`/`discount` كما مُرِّرا، ويُحرَّك رصيد الخزنة (`adjustSafeBalance`) ورصيد الطرف (`adjustPartyBalance(amount + discount)`) وصف المزامنة (`submitSafeTransaction`) بالخام، بينما القيد يُقرِّب فيُسجَّل 0.333 لا 0.3334. فيخالف سجل السند قيده، ويتراكم فرق بين رصيد الخزنة/الطرف وأستاذهما.
**القرار:** تقريب `amount` و`discount` بتقريب الكاتب نفسه **عند الحفظ**، في بداية `createReceiptVoucher` و`createPaymentVoucher` و`createAccountTransferVoucher` (بعد `validateFinancialPeriod`/فحص `amount <= 0`، وقبل حارس استرداد العميل)، فيكون السجل ورصيد الخزنة والطرف والمزامنة والقيد كلها بالمبلغ نفسه المقرَّب. لا أثر لمبلغ بثلاث خانات فأقل (مثبت أعلاه). الأثر المقبول: مبلغ بأكثر من ثلاث خانات (ناتج ضرب بسعر صرف مثلاً) يُحفظ مقرَّباً (0.3334 ⇒ 0.333) بدل الخام؛ و`foreignAmount`/سعر الصرف لم يُمسّا. حالة حدّية: مبلغ في (0، 0.0005) يمرّ فحص `> 0` ثم يُقرَّب إلى صفر (كان قيده يُقرَّب إلى صفر أصلاً)، لم أغيّر هذا السلوك.

## 6) الطفرة (mutation)

أُعيدت الملفات الأربعة (`journal_entry_factory.dart`، `inventory_legs.dart`، `treasury_voucher_dao.dart`، `voucher_account_transfer_dao.dart`) مؤقتاً إلى نسخة `HEAD` (الجمع الخام) وشُغِّلت الاختبارات (سجلات `…_091304` و`…_091402` و`…_091438`):
- `sales_test`: `+17 ~1 -5`: فشل S4b المعدَّل، ومواصفة 209، و«نوعان»، و«ثلاثة أنواع»، و«المختلط». (حالة «نوع واحد» وانحدار العيّنات الثلاث **نجحا** على الكود القديم: متوقع، فهما لا يولّدان باقياً.)
- `ledger_test`: `+9 ~4 -5`: فشل قبض/صرف/تحويل المعدَّلة ومواصفتا 210 و211.
- `rounding_fix_b1_vouchers_test`: `+5 -24`: فشلت كل حالات العدائي الـ24 ونجحت حالات ≤3 خانات الخمس.
ثم أُعيدت النسخ المصلحة من نسخة احتياطية بالبايت (`D:\qa\b1_backup`) والتحقق: `git diff --stat` يعرض الملفات المصلحة، وأعدتُ تشغيل كل الاختبارات (§7). لا تعديل مؤقت متبقٍّ.

## 7) أوامر التحقق ونتائجها

| الأمر | النتيجة |
|---|---|
| `dart analyze lib` | 0 أخطاء، 3 ملاحظات info قائمة (ملفات قديمة، لم أمسّها) |
| `dart analyze test` | 0 أخطاء؛ 336 ملاحظة (كما كانت قبل عملي: 336) ولا شيء في ملفاتي |
| `run_full_gate.ps1 -Target` لكل ملف بين الـ73 المذكورة لـ`generateSalesAccountingEntry`/`createReceiptVoucher`/`createPaymentVoucher`/`createAccountTransferVoucher`/`journal_entry_factory`/`inventory_legs`/`inventoryLegsByType` + كل `test/integration/rounding_*` (79 ملفاً، عدا `_fs_world.dart` المساعد) | **كلها `exit=0`** (ملخص `D:\qa\b1_loop_summary.txt`). أهمها: `rounding_inventory_sales_test` +22 ~1 · `rounding_inventory_ledger_test` +14 ~4 · `rounding_fix_b1_vouchers_test` +29 · `rounding_writer_baseline_test` +11 ~1 (`writer_tolerance_baseline` خضراء كما هي) · `rounding_inventory_{hr,stock,recon,fx,close_assets,mutation}_test` خضراء · `accounting_double_entry_test` +11 · `bom_sale_cogs_test` +6 · `picpos_bom_sale_endtoend_cogs_test` +4 · `sale_receipt_amount_invariant_test` +32 · `treasury_flow_test` +9 · `customer_refund_voucher_test` +21 · `trial_transfer_vouchers_test` +13 · `je_deterministic_balancing_test` +13 |
| `-Target test/structural` | `exit=0`: +1017 ~6 (يشمل `file_size_ratchet`) |
| `integration_pg/journal_entry_boolean_pg_test`، `je_dedup_baseline_pg_test`، `phase1_quick_return_pg_test` | `exit=0` لكن **كلها متخطّاة** (`~1`): مجموعة `test/integration_pg` اختيارية (وسم `pg` و`PG_TEST_DSN` عبر docker حسب README) وليست ضمن الجولة العادية؛ ولا يستدعي أيٌّ منها المسارات الثلاثة (الوحيد الذي يلمس القيد يستدعي `createJournalEntry` مباشرة) |

سقوف الحجم (بايت مطبَّعة LF): `journal_entry_factory.dart` 39823 (السقف 40633؛ نقص 544 عن HEAD) · `treasury_voucher_dao.dart` 38640 (السقف 38847؛ زاد 489) · الباقيان دون 30KB. لم أرفع أي سقف.

نهايات الأسطر (مقيسة بالبايت؛ مقارنة `cmd /c "git show HEAD:<path> > f"`): كل blobs الـHEAD CR=0 عدا `defects_register.md` (CR=1350). نسخة العمل: `journal_entry_factory.dart` وdao السندين واختباراي sales/ledger والملفان الجديدان CR=0 (LF)؛ و`inventory_legs.dart` (84/84) و`financial_utils.dart` (262/262) **CRLF خالصة في نسخة العمل** وهي حالتهما قبل تعديلي (`git ls-files --eol`: `i/lf w/crlf` كما شقيقهما الذي لم أمسّه `sales_return_cancel.dart`؛ و`financial_utils.dart` قِيس CR=254 قبل أول تعديل) فحافظت عليها بأداة Edit دون خلط (CR = LF)؛ و`defects_register.md` CR=1350 LF=1350 بلا LF منفرد (408420 بايت).

## 8) ما لم يتحقق / تحفظات

- لم تُشغَّل الجولة الكاملة `test/` (يشغّلها المالك)، ولا اختبارات PG الحقيقية (متخطّاة بلا docker/DSN).
- اختبارات المنسّق الكامل `SalesTransactionOrchestrator` بوضع `pos_total_rounding` لم تُجرَّب (كما في الجرد)؛ اختبار المصنع مباشر بأرقام الفاتورة. وسطر `remaining = total - paid - roundingAdjustment` الخام (`sales_transaction_orchestrator.dart:475`، غبار عائم محتمل) خارج نطاق ب-1 ولم يُلمَس.
- `generateReturnAccountingEntry` (مرتجع المصنع، بلا مستدعٍ حي) ما زال يستعمل `inventoryLegsByType` بالجمع الخام: لم أقِس باقيه ولم أغيّره (خارج الثلاثة).
- قرار تقريب المبلغ عند الحفظ (§5) يغيّر القيمة المخزَّنة لمبلغ بأكثر من ثلاث خانات؛ لم أبحث عن مستدعٍ فعلي يمرّر هذا (يبقى تحفظ جرد 210/211). ولا عيوب جديدة سُجِّلت (لا 221).
- ما تحمله الخطوة (ج) لاحقاً (قلب الحد إلى صفر) لم يُجرَّب هنا؛ `writer_tolerance_baseline` بقيت خضراء دون تعديل الكاتب.
