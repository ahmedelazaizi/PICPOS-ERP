# تقرير ح-5 الخطوة (ج): قلب حدّ توازن القيد إلى صفر

> المنفِّذ: Avalon. الأساس: commit `42934fe4` (الدفعات ب-1..ب-4 قبله). لا commit ولا push. لا تغيير في أي كلاس جدول ولا عمود ولا `database.dart` ولا `*.g.dart` ولا `schemaVersion` ولا ترحيل؛ لا `build_runner`؛ لا ملف تحت `lib/presentation/**` ولا `packages/**` ولا ملفات الحراسة المذكورة؛ لا تلمس 213 ولا الفوترة الإلكترونية ولا الضريبة؛ لا `tool/pg/*` ولا 5432/5433.
>
> **للمحاسب:** أي قيد غير متوازن بوحدة صغرى واحدة يُرفض قبل الترحيل برسالة واضحة، ولا يُرحَّل أي باقٍ إلى حساب فروق التقريب.

## 1) تصنيف مواضع التسامح (قبل أي تعديل)

(أ) = توازن قيد يومية ⇒ انقلب إلى صفر. (ب) = غرض آخر ⇒ بقي كما هو سلوكياً.

| الموضع | التصنيف | القرار والدليل |
|---|---|---|
| `accounting_dao_writes.dart` (قبل: `:222-329`) | أ | الكاتب: حساب `residualMinor` ثم فرع الحجز على `rounding_difference` وفرع العميل/المرآة (Spec 139 H1). **حُذف الفرعان**؛ أي `residualMinor != balanceToleranceMinorUnits(0)` يُرفض |
| `financial_utils.dart:44` `balanceToleranceMinorUnits` | أ | صار `static const int … = 0` (لا اشتقاق من `balanceTolerance`) |
| `financial_utils.dart:118-130` `assertBalanced` | أ | يقارن `writerMinorUnits` لكل طرف ويرفض `diff > 0` (يبقى كما فعلت ب-3) |
| `journal_entry_factory.dart:200-216` | أ | صار يقرّب كل سطر بـ`writerMinorUnits` (كان `toMinorUnits` الخام فيختلف عن الكاتب عند 0.1025 ⇒ 103 مقابل 102) ويرفض أي فرق |
| `journal_sync_strategy.dart:122` | أ | كان عائماً `> balanceTolerance`؛ صار يجمع `writerMinorUnits` لكل سطر ويقارن بـ`balanceToleranceMinorUnits` |
| `journal_balance.dart:68-69` `isBalanced` | أ | يقرأ `balanceToleranceMinorUnits` (= 0)؛ منطقه لم يتغير (ثابت واحد)، عُدّلت تعليقاته |
| **`journal_approval_guard.dart:12-24`** (حارس اعتماد المسودة) | أ | **لم يكن في التكليف**: يستدعي `JournalBalance.isBalanced` فانقلب تبعاً، وكان اختبار `approve_journal_entry_guard_test` يثبّت قبول 100.01. عُدِّل نص الرسالة ليعرض `decimalPlaces` خانات بدل 2 (فرق 0.001 كان يظهر «100.00 ≠ 100.00») |
| `journal_entry_diagnostics.dart:37` | أ (تعليق) | `lastRoundingAdjustment` صار صفراً دائماً؛ الحقل باقٍ لأن `picpos_pos_checkout.dart:380` (presentation) يقرؤه |
| `accounting_autopost_cash_sale_dao.dart:263` | أ (تعليق) | تعليق قديم عن سقف 0.01؛ حُدِّث |
| `account_purpose_registry.dart:502` | — | أُضيف تعليق: «لا يُكتب آلياً بعد ح-5 (ج)». الغرض 4319 باقٍ في السجل والبذر |
| `bank_reconciliation_dao.dart:347,351` | ب | «هل يوجد فرق كشف بنكي يحتاج قيد تسوية»: حدّ مادية مطابقة لا توازن قيد (القيد المُنشأ نفسه طرفاه `difference.abs()` ويمرّ بالكاتب صفرياً). اختبار G6 |
| `fx_revaluation_dao.dart:72,152,168,260,285` | ب | حدّ مادية فرق سعر الصرف (`< 0.01` ⇒ لا قيد). ليس مقارنة مدين بدائن؛ القيود الناتجة تمرّ بالكاتب الصفري (اختبار `rounding_inventory_fx_test` + b2) |
| `bank_reconciliation_picpos_screen.dart:1065`، `picpos_invoice_cash_rules.dart:16` | ب | تحت presentation: لم تُمسّ. الأول مطابقة كشف، والثاني تعليق |
| `accounting_reports_dao.dart:555` (ميزانية: أصول = خصوم+حقوق) و`:1677,1689` (`validateTrialBalance`) | ب | تقارير مجاميع عائمة عبر آلاف القيود (انجراف الفاصلة)، وليست حارس قيد. **لم تُقلب** (قلبها يخلق إنذارات كاذبة)؛ سطر `:1256` يستخدم `JournalBalance` فانقلب تبعاً |
| `server/lib` | — | بحث `balanceTolerance` و`(debit…credit).abs() </> 0.0x` و`غير متوازن`: لا مقابل. `sync_service.dart:720,940,951` تقارن إجمالي فاتورة العميل لا توازن قيد |
| `reconciliation_service.dart`، `close_safe_usecase.dart:35`، `party_models.dart`، `sale_receiving_safe_accounts.dart:172`، `sales_mutations_dao.dart:994`، `fixed_assets_dao_ext.dart:838` | ب | مقارنات أرصدة/أطراف/مادية؛ لا علاقة بمدين=دائن لقيد |
| `FinancialUtils.balanceTolerance` (0.01) | ب | **بقي** `static const double` مع تعليق: «تسامح مطابقة/واجهة لا تسامح قيد». يقرؤه حصراً الغرض (ب) أعلاه |

**الاختبار البنيوي (د):** `journal_balance_single_rule_test.dart` (6 → 9 اختبارات) يضمن: `balanceToleranceMinorUnits = 0` ثابتاً بلا `balanceTolerance * _multiplier`؛ لا أي حارس قيد (الكاتب، المصنع، مزامنة القيود، القاعدة، جسم `assertBalanced`) يقرأ `FinancialUtils.balanceTolerance` العائم أو يكتب `0.01`؛ وقارئو التسامح العائم في `lib/` محصورون في ثلاثة ملفات مسموحة (`bank_reconciliation_dao`، `fx_revaluation_dao`، شاشة المطابقة) فأي قارئ رابع يُفشل البوابة.

## 2) نص الرسالة المحفوظ

`offline_sync_worker_drain.dart:395-396` يصنّف الخطأ ميتاً (dead-letter) إذا احتوى `خطأ في قيد اليومية` **أو** `لا يساوي الدائن`. الكاتب يرمي الآن:

`خطأ في قيد اليومية: المدين (X) لا يساوي الدائن (Y) — المرجع: <referenceType>، الباقي بالوحدات الصغرى: <n>`

الجزآن محفوظان **حرفياً وبالترتيب نفسه** والذيل التشخيصي (نوع المرجع + الباقي بالوحدات الصغرى) يلحقهما؛ ويُسجَّل أيضاً في `DiagnosticLogger` (`SYNC-WARN`) قبل الرمي. الفرع القديم «تعذّر ترحيل فرق التقريب… سيُعاد المحاولة» (القابل لإعادة المحاولة عند غياب 4319) حُذف مع الحجز لأنه لم يعد قابلاً للوصول. اختبار `je_deterministic_balancing_test` يثبّت أن العامل ما زال يحتوي الجزأين، واختبار (أ) في الملف الجديد يثبّت وجودهما والذيل في الرسالة.

⚠️ ملاحظة (لم أغيّرها): استثناء المصنع `UnbalancedJournalException` (`journal_entry_factory.dart:46`) نصّه «القيد غير متوازن» **ولا يحمل** الجزأين، فلا يُصنَّف ميتاً. هذا قائم قبل ح-5 (ج) لما فوق 0.010؛ صار يصيب الآن وحدة صغرى واحدة. لا أعرف إن كان يصل إلى عامل المزامنة (مولِّد المبيعات يرميه داخل معاملة البيع التي تُرفض كاملة). يستحق قرارك.

## 3) ما قُلب وما حُذف

- `balanceToleranceMinorUnits` ⇐ `0` ثابتاً. `assertBalanced`/`JournalBalance.isBalanced`/المصنع/مزامنة القيود/الكاتب/حارس اعتماد المسودة تقرأه وحده.
- الكاتب: حُذف فرع الحجز على `rounding_difference`، وفرع العميل/المرآة الذي يمتص الباقي في أكبر طرف، وإعادة التحقق الدفاعية، وسجل `ROUNDING-ACTIVITY`. بقي `JournalEntryDiagnostics.lastRoundingAdjustment = 0` عند مطلع كل استدعاء (يقرؤه presentation) دون أن يُكتب بعد ذلك.
- بقي الغرض `rounding_difference` وحسابه 4319 في السجل والبذر والتقارير، وكل القيود التاريخية.

## 4) كل فشل جديد وحكمه

اكتشاف بالدليل: قائمة 252 ملفاً (من 593 ملفاً في `test/` يذكر أحد مفردات الترحيل؛ استُبعد `widget`/`*_pg`/`http_e2e`/`device_lab`/`structural`/`tool`/`static`/`spike`/`perf` ويشترط ذكر قاعدة بيانات أو `JournalEntryFactory`/`assertBalanced`) شُغّلت في 11 دفعة بعد القلب (مغلِّف متعدد الأهداف `D:\qa\c\gate_multi.ps1` مطابق حرفياً لـ`run_full_gate.ps1` عدا قبول قائمة أهداف؛ لأن البوابة تقبل هدفاً واحداً). نتائج الدفعات قبل أي إصلاح لاحق: `b1` +163 ~13 · `b2` +198 · `b3` +213 · `b4` +198 ~1 **−1** · `b5` +312 ~1 **−1** · `b6` +168 · `b7` +212 **−1** · `b8` +244 · `b9` +155 · `b10` +158 · الملفان الأخيران (`zero_cost_policy_test`، `admin_snapshots_test`) أُعيدا منفردين بالبوابة: +10 و+4.

| الفشل | الحكم | ما عُدِّل |
|---|---|---|
| `rounding_writer_baseline_test` (10 من 12 فشلت عند أول تشغيل) | (أ) قديم يثبّت الحجز/الامتصاص/الحد 10 | قُلبت التوقعات `writer_tolerance_baseline` ولم تُحذف: رفض عند 1 و10 و11 وحدة، رفض في وضع العميل، الحراس تتفق عند وحدة صغرى |
| `je_deterministic_balancing_test` (5 فشلت) | (أ) | أُعيدت كتابة مجموعات US1/US2/H1 والرسالة والحراس البنيوية بتأكيد الرفض وعدم الكتابة |
| `journal_balance_test` (2) | (أ) | 0.007 ووحدة صغرى ⇒ غير متوازن |
| `currency_precision_test` (1) | (أ) | التسامح 0 بأي دقة |
| `financial_precision_test` «half-penny» (1) | (أ) | `assertBalanced(1000.005,1000)` يُرفض |
| `approve_journal_entry_guard_test` (1) | (أ) + حارس غير مذكور في التكليف | 100.001/100.01/99.999 مقابل 100 تُرفض؛ وتحسين رسالة الحارس |
| `rounding_inventory_mutation_test` «الطافر» (1) | (أ) | المولِّد الطافر صار يُرفض (أقوى من «يحجز على فروق التقريب»): لا قيد ولا سطر فروق ورسالة الرفض |
| `journal_balance_single_rule_test` | لم يفشل (مصادفة: البادئة `balanceTolerance` تطابق `…MinorUnits`) لكنه كان يحرس القاعدة القديمة | أُعيدت صياغته (القسم 1) |
| **`closeSafe`** (الإقفال اليومي) — اكتُشف بمسح اختبار G1 لا بالاختبارات القائمة | **(ب) مولِّد حقيقي** DEFECT-242 | **أُصلح**: الباقي يُشتقّ بالطرح بالوحدات الصغرى (`treasury_transactions_dao.dart` ~:338) |
| **`_autoPostDeferredRevenue`** (إيراد مؤجَّل) — اكتُشف باختبار G3 | **(ب)** DEFECT-243 | **أُصلح**: أي باقٍ موجب يُقيَّد ذمماً (`accounting_autopost_delivery_repair_dao.dart:48-52`) كما يفعل مسار التسليم؛ لا علاقة بـ213 |
| **`recordSalaryPayment`** (صرف الراتب) — اكتُشف باختبار G2 | **(ب)** DEFECT-241 | **أُصلح لاحقاً (القسم 11-1)** باستثناء مأذون لملفه `hr_extensions.dart`؛ كان مسجَّلاً ومتخطّى ثم رُفع التخطي |
| (ج) بيانات مبذورة تنتج باقياً بالصدفة | **لا شيء** | لم يظهر فشل من هذا النوع في الـ252 ملفاً |

## 5) جدول المولِّدات (جرد مواضع `createJournalEntry`)

جرد المواضع: 60 ملفاً في `lib/` (~110 موضعاً) يستدعي `createJournalEntry`/`_validateAndCreateEntry` (بحث `grep` على `lib/` و`server/` و`mobile*/`؛ لا استدعاء في `server/` ولا `mobile*`). «اختبار قائم» = اختبار أخضر بعد القلب يمرّ بالمولِّد؛ «عدائي» = مبالغ بأكثر من ثلاث خانات.

| المولِّد | الاختبار القائم | عدائي؟ | الحكم |
|---|---|---|---|
| بيع نقدي/آجل/جزئي/تقريب نقد (ص1-3) | `rounding_inventory_sales_test` S1-S3 | نعم (ب-1..ب-4) | مغطى |
| مصنع القيود (المبيعات) | `rounding_inventory_sales_test` S4، `accounting_double_entry_test` | نعم | مغطى |
| مصنع المشتريات | `rounding_fix_c_zero_tolerance_test` (6 قيم) | نعم | **أُضيف** |
| فاتورة شراء، مرتجعات، مصروف، سندات، تحويل حسابين | `rounding_inventory_sales/ledger_test`، `rounding_fix_b1_vouchers_test` | نعم | مغطى |
| تسوية تكلفة مخزون سالب (`purchase_dao:663`) | `purchase_negative_adjustment_*_test` | لا | الطرفان من قيمة واحدة؛ لم يُضف عدائي |
| إيراد مؤجل وتأكيد التسليم | `delivery_status_faillond_f05_test`، `failloud_b7_test` | لا | **G3: 8 حالات (4 دفعات × مسلَّم/مؤجَّل)؛ كشف DEFECT-243** |
| إقفال الصندوق اليومي `closeSafe` | `treasury_split_test`، `treasury_flow_test` | لا | **G1: 5 حالات + مسح 40 رصيداً؛ كشف DEFECT-242** |
| إقفال وردية/فرق وردية/إقفال خزائن الوردية/تسليم عهدة | `sc_h_shift_test`، `shift_close_central_safe_test`، `distribution_model_phase_f_test` | لا | **لم يُجرَّب عدائياً** (تجهيز ثقيل: وردية وخزائن مرتبطة)؛ الطرفان من مبلغ واحد |
| رواتب: استحقاق `accruePayrollForMonth` | `phase5b_payroll_parties_audit_test` | لا | **G8: 4 مجموعات رواتب** |
| رواتب: صرف `recordSalaryPayment` | `salary_advance_settlement_test`، `monthly_salary_model_test` | لا | **G2؛ DEFECT-241 مفتوح (متخطّى)** |
| سلفة موظف | `salary_advance_settlement_test` | لا | **G9: 4 قيم** |
| `postPayrollRun` | `rounding_inventory_hr_test` | نعم | مغطى |
| إهلاك/تكلفة محمَّلة/جدولة/إقفال سنة/أصول (بيع، إعادة تقييم) | `rounding_inventory_ledger/close_assets_test` | نعم | مغطى |
| شراء أصل ثابت | — | — | **G7: 4 قيم** |
| تحويل أصل (`transferAsset`) وطلب تصرف | `asset_transfer_moves_its_cost_center_test` | لا | **لم يُجرَّب عدائياً** (الطرفان من فرق خام واحد) |
| أوراق تجارية (استلام/تحصيل) | `commercial_paper_p0_cheques_test` | لا | **G4: 4 قيم** |
| رصيد افتتاحي لطرف | — | — | **G5: 4 قيم** |
| تسوية كشف البنك | `phase3_treasury_inventory_papers_test` | لا | **G6: 4 قيم** |
| ولاء (كسب/انتهاء) | `loyalty_phase3_test` | لا | **لم يُجرَّب**: كلا الطرفين `round(points×rate)` بقيمة واحدة؛ تجهيز برنامج ولاء ثقيل |
| تصحيح طريقة الدفع (`sale_receiving_safe_accounts.dart:191`) | `p6_payment_correction_adjustment_entry_test` | لا | **لم يُجرَّب عدائياً**: عتبة `0.005` لكل حركة قد تُسقط حركة وتُبقي أخرى؛ **خطر نظري غير مقاس** |
| تصنيع/تحويل مخزون/جرد/سندات مخزون | `rounding_inventory_stock_test` M1-M5 | نعم | مغطى |
| `WhTransferService`، مسار API لسندات المخزون، إعادة تصنيف المخزون، إعادة العرض | `staged_transfer_accounts_test`، `inventory_reclassification_test` | لا (قيم نظيفة) | **لم يُجرَّب عدائياً**: تجهيز ثقيل |
| تسوية الضريبة (`e_invoicing_dao:1015`) | لا اختبار | — | **خارج النطاق** (ضريبة/فوترة). ملاحظة: فرع «ذمة مدينة غائبة» قد يترك القيد ناقصاً — لم يُقَس |
| عكس القيود/إلغاء المستندات | متنوعة | — | متوازن بالبناء (يقلب أسطراً محفوظة) |
| إعادة تقييم العملات (غير المحققة) | `rounding_inventory_fx_test`، b2 | نعم | مغطى |
| فرق صرف محقَّق (`fx_revaluation_dao:89` خاص) | `phase9_fx_test` | لا | لم يُجرَّب عدائياً |
| قيد يدوي/مسودة | `je_deterministic_balancing_test`، `rounding_writer_baseline_test` | نعم | مغطى |

## 6) الاختبارات الجديدة

`test/integration/rounding_fix_c_zero_tolerance_test.dart` (16 اختباراً):
- (أ) الكاتب يرفض باقي ±1/±2/±10/100 وحدة صغرى برسالة تحمل الجزأين العربيين ونوع المرجع والباقي، بلا سطر على `rounding_difference` وبلا تغيّر في عدد القيود/الأسطر؛ ومرجع آلي (`sale`).
- (ب)/(هـ) قيود متوازنة تماماً (3 مجموعات: ثلاث خانات، كسور مقرَّبة، طرف مشتق بالطرح) تُرحَّل بعدد الأسطر نفسه وبلا سطر تقريب.
- (ج) `assertBalanced` و`JournalBalance` والمصنع (قيمتان لا يفرّق بينهما إلا تقريب كل سطر كالكاتب) واستراتيجية المزامنة (7 فروق × اتجاهين، وسجل النزاعات) تتفق عند وحدة صغرى واحدة.

`test/integration/rounding_fix_c_generators_test.dart` (G1-G9، 44 اختباراً بلا متخطّى).
معدَّلة: `rounding_writer_baseline_test`، `je_deterministic_balancing_test`، `journal_balance_test`، `currency_precision_test`، `financial_precision_test`، `approve_journal_entry_guard_test`، `rounding_inventory_mutation_test`، `journal_balance_single_rule_test` (بنيوي).

## 7) الطفرة (mutation)

لكل ملف: نسخة احتياطية ⇐ `cmd /c "git show HEAD:path > ملف"` ⇐ تشغيل 7 ملفات اختبار (الجديد + المعدَّلة؛ `D:\qa\c\mutate.ps1` ونتائجه `mutation_results*.txt`) ⇐ استرجاع بتطابق SHA-256 (طُبع `sha_before = sha_restored` لكل ملف).

| الملف المُعاد إلى HEAD | النتيجة |
|---|---|
| `accounting_dao_writes.dart` | **قُتلت**: 11 فشلاً (+71 −11): اختبارات رفض الباقي، الرسالة، الخط الأساس |
| `financial_utils.dart` | **قُتلت**: 31 فشلاً (الثابت 0، `assertBalanced`، `JournalBalance`، المزامنة، البنيوي…) |
| `journal_sync_strategy.dart` | **قُتلت**: 4 فشل (البنيوي ×2، الخط الأساس، اختبار المزامنة) |
| `journal_entry_factory.dart` | **نجت في المرة الأولى** (0 فشل): السبب أن HEAD يقرأ الثابت نفسه (صار 0) ويختلف فقط بـ`toMinorUnits` بدل `writerMinorUnits`؛ فأضفتُ اختبار «المصنع يقرّب كل سطر كالكاتب» (0.1025/0.1035/0.1175)، وأُعيدت الطفرة: **قُتلت** (+82 −1) |
| `journal_balance.dart` | **نجت (0 فشل) وهذا صادق لا قصور**: منطق `isBalanced` في HEAD هو التعبير نفسه `differenceMinorUnits.abs() <= balanceToleranceMinorUnits`؛ ما تغيّر تعليقات فقط. القلب فيها يأتي من الثابت، وطفرة `financial_utils.dart` تقتل اختبارات `JournalBalance` الثلاثة |

## 8) أحجام الملفات (بايت، نسخة العمل بعد `verify_delivery -Fix`)

| الملف | HEAD | الآن | السقف (`file_size_baseline.txt`) |
|---|---|---|---|
| `lib/core/utils/financial_utils.dart` | 11842 | 11581 | دون 30KB (غير مدرج) |
| `lib/data/database/account_purposes/account_purpose_registry.dart` | 24026 | 24142 | دون 30KB (غير مدرج) |
| `lib/data/database/daos/accounting_autopost_cash_sale_dao.dart` | 28391 | 28378 | دون 30KB (غير مدرج) |
| `lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart` | 19403 | 19684 | دون 30KB (غير مدرج) |
| `lib/data/database/daos/accounting_dao_writes.dart` | 87234 | 82329 | 87954 |
| `lib/data/database/daos/journal_approval_guard.dart` | 1172 | 1391 | دون 30KB (غير مدرج) |
| `lib/data/database/daos/treasury_transactions_dao.dart` | 22122 | 22538 | دون 30KB (غير مدرج) |
| `lib/data/database/extensions/hr_extensions.dart` | 86073 | 86428 | 86445 |
| `lib/domain/models/journal_balance.dart` | 6129 | 5837 | دون 30KB (غير مدرج) |
| `lib/services/journal_entry_diagnostics.dart` | 3503 | 3255 | دون 30KB (غير مدرج) |
| `lib/services/journal_entry_factory.dart` | 39815 | 39861 | 40633 |
| `lib/services/sync/strategies/journal_sync_strategy.dart` | 17746 | 17929 | دون 30KB (غير مدرج) |
| `test/integration/rounding_inventory_mutation_test.dart` | 4668 | 5094 | دون 30KB (غير مدرج) |
| `test/integration/rounding_writer_baseline_test.dart` | 10504 | 9739 | دون 30KB (غير مدرج) |
| `test/structural/journal_balance_single_rule_test.dart` | 7667 | 10374 | دون 30KB (غير مدرج) |
| `test/unit/approve_journal_entry_guard_test.dart` | 4459 | 4580 | دون 30KB (غير مدرج) |
| `test/unit/currency_precision_test.dart` | 5442 | 5608 | دون 30KB (غير مدرج) |
| `test/unit/financial_precision_test.dart` | 4472 | 4665 | دون 30KB (غير مدرج) |
| `test/unit/je_deterministic_balancing_test.dart` | 21538 | 15527 | دون 30KB (غير مدرج) |
| `test/unit/journal_balance_test.dart` | 8651 | 7810 | دون 30KB (غير مدرج) |
| `test/integration/rounding_fix_c_generators_test.dart` | جديد | 15525 | دون 30KB (غير مدرج) |
| `test/integration/rounding_fix_c_zero_tolerance_test.dart` | جديد | 15989 | دون 30KB (غير مدرج) |

لم يُرفع أي سقف. الكاتب `accounting_dao_writes.dart` نقص 4905 بايت (حذف الفرعين) والمصنع زاد 46 بايت تحت سقفه 40633. **`hr_extensions.dart` (86073 → 86428، سقفه 86445)**: أول صياغة لإصلاح 241 بلغت 87033 فأسقطت `file_size_ratchet_test`؛ ضُغط الإصلاح (دون المساس بالسقف) حتى 86428. (أحجام النسخة بعد `verify_delivery -Fix`، أي LF.)


## 9) أوامر التحقق ونتائجها

| الأمر | النتيجة الفعلية |
|---|---|
| `dart analyze lib` | 0 أخطاء؛ 3 ملاحظات info قائمة قبلي (presentation ×2 و`cwi_sync_orders.dart`) |
| `dart analyze test` | 0 أخطاء؛ 336 ملاحظة (42 تحذيراً) = العدد القائم قبل العمل نفسه |
| `run_full_gate.ps1 -Target <ملف>` للملفات المعدَّلة/المضافة العشرة | كلها `exit=0`: `rounding_fix_c_zero_tolerance` +16 · `rounding_fix_c_generators` +44 · `rounding_writer_baseline` +10 · `rounding_inventory_mutation` +2 · `je_deterministic_balancing` +13 · `journal_balance` +15 · `currency_precision` +9 · `financial_precision` +12 · `approve_journal_entry_guard` +6 · `journal_balance_single_rule` +9 |
| `run_full_gate.ps1 -Target` لكل `test/integration/rounding_*` (13 ملفاً) | كلها `exit=0`: `fix_b1_vouchers` +29 · `fix_b2_regression` +34 · `inventory_close_assets` +5 · `inventory_fx` +2 · `inventory_hr` +1 · `inventory_ledger` +14 ~1 · `inventory_recon` +11 · `inventory_sales` +35 · `inventory_stock` +5 (+ الأربعة المذكورة أعلاه) |
| `run_full_gate.ps1 -Target test/structural` (بعد إصلاح الحجم) | `exit=0`: **+1038 ~6** (قبل ضغط `hr_extensions.dart` فشل `file_size_ratchet_test` بـ87033>86445 فضُغط الإصلاح) |
| الاكتشاف على 252 ملفاً (11 دفعة، القسم 4) | بعد الإصلاحات الأخيرة أُعيد 109 ملفات ذات صلة (إقفال/مؤجَّل/اعتماد/وردية…): **+959 ~14، `exit=0`** |
| اختبارات widget/القيد اليدوي (69 ملفاً، القسم 11-3) | **+849 ~29، `exit=0`** |
| طفرة 241 على الإصلاح النهائي (`mut241.ps1`) | **+40 −4** ثم استرجاع: SHA-256 قبل = بعد (`E2FA9F9F…09CE`، HEAD `E847EE8B…7826`) |
| `verify_delivery.ps1 -Repo D:\PICPOS-ERP -Fix` | `FIXED to LF` لتسعة ملفات (كانت CRLF: الكاتب، `journal_balance`، مزامنة القيود، وستة ملفات اختبار) ثم **`FAIL=0 WARN=0`، `exit=0`** (22 ملفاً، +402 −555) |

ملاحظة صدق: بعد آخر `verify_delivery` لم أعدّل أي ملف؛ لكن ملفات الاختبار المعدَّلة وrounding_*/structural شُغِّلت **بعد** تحويل CRLF→LF؛ والـ109 ملفاً شُغّلت قبل ضغط `hr_extensions.dart` النهائي وقبل التحويل (أُعيد بعده اختبارا الرواتب `salary_advance_settlement` +9 و`phase5b_payroll_parties_audit` +5 منفردين). عمليات `flutter_tester` السبع المعلَّقة من تشغيلي الملغى (أب مقتول) أنهيتُها لأنها كانت تقفل `sqlite3.dll` وتُسقط كل التشغيلات؛ لا عملية لجلسة أخرى مُسّت.

## 10) ما لم يتحقق / تحفظات

- الجولة الكاملة `test/` لم تُشغَّل (يشغّلها المالك)، ولا `tool/pg/*` (PG يختبر الكاتب الحقيقي عندك)، ولا اختبارات `widget` (تحت presentation وقد تعتمد على `isPostable`/`isBalanced` الأشدّ: **لم أشغّلها** — حوارات إنشاء القيد اليدوي ترفض الآن فرق 0.001 كما ترفضه القاعدة).
- 341 ملفاً من الـ593 لم تُشغَّل في الاكتشاف (استُبعدت أنماط `widget`/`pg`/`http_e2e`/… أو لا تستعمل قاعدة بيانات)؛ ملفات `test/structural` شُغِّلت كاملة بالبوابة.
- المولِّدات «لم يُجرَّب عدائياً» في الجدول (الوردية، التحويل الأصلي، الولاء، تصحيح الدفع، `WhTransferService`، API السندات، التسوية الضريبية): اعتمدتُ على أن طرفيها من قيمة واحدة بحسب القراءة؛ لم تُقَس. تصحيح طريقة الدفع (عتبة `0.005`) أخطرها نظرياً.
- DEFECT-241 وDEFECT-242 وDEFECT-243 كلها مُصلَحة في هذه الدفعة (سُجِّلا في آخر `defects_register.md` بنهايات CRLF).
- ملف `docs/plans/scale_label_2026-11-03/scale_label_preview.pdf` معدَّل قبل بدء عملي (ملف المالك) ولم أمسّه.
- جرد 593 ملفاً بالبحث النصي قد يفوّت مولِّداً يُختبر عبر اسم غير مذكور في القائمة.

## 11) استكمال المراجعة (بالترتيب)

### 11-1) DEFECT-241 «مُصلَح» — `recordSalaryPayment`
- الإصلاح في `hr_extensions.dart` (~:712-745): السلفة تُقرَّب مرة واحدة بـ`writerMinorUnits`، والنقد يُشتقّ بالطرح من المستحق المقرَّب (`writerMinorUnits(payable) − سلفة`)، والمدين = مجموع الدائنَين بالوحدات الصغرى فيتوازن القيد بالبناء. بلا سلف: النقد = الصافي مقرَّباً والمدين مثله. هذا الملف خارج النطاق الأصلي لكن الاستثناء مأذون لهذا الإصلاح وحده.
- الاختبارات (`rounding_fix_c_generators_test.dart` G2): رُفع `skip:` وصارت 4 قيم عدائية (50.0004+50.0004=100.0008؛ 100.0004+100.0004=200.0008؛ 0.3334+0.3334=0.6668؛ 999.9996+0.4996=1000.4992) + انحدار «2800 = 1800 + 1000» يُنتج الأسطر 2800/1800/1000 نفسها.
- fail-first/طفرة: أُعيد hr_extensions.dart إلى HEAD بنسخة بايت (cmd /c "git show HEAD:... > ملف"، D:\qa\c\mut241.ps1) فشغّل ounding_fix_c_generators_test ⇒ **+40 −4**: الاختبارات العدائية الأربعة فشلت بمخرج حقيقي مثل `خطأ في قيد اليومية: المدين (100.001) لا يساوي الدائن (100.0) — المرجع: salary_payment، الباقي بالوحدات الصغرى: 1` (و200.001/200.0 و0.667/0.666)؛ واختبار الانحدار 2800 ظلّ أخضر. SHA-256 قبل = بعد الاسترجاع (C902874D…54F8، يختلف عن HEAD E847EE8B…7826). بعد الاسترجاع: generators **+44 ~0** وzero_tolerance **+16** بالبوابة، exit=0.
- أُعدِّل حالته في `defects_register.md` إلى «مُصلَح».

### 11-2) استثناء المصنع
`UnbalancedJournalException.toString()` في `journal_entry_factory.dart` صار يبدأ بعد الاسم بـ`خطأ في قيد اليومية: القيد غير متوازن (…) — مدين… دائن… (فرق…) — المدين لا يساوي الدائن`: الجزآن الحرفيان اللذان يصنّف بهما `offline_sync_worker_drain.dart:395-396` موجودان والتفاصيل كما كانت. بحث `test/` عن النص القديم (`القيد غير متوازن`، `UnbalancedJournalException:`) لم يجد اختباراً يطابقه. اختبار جديد في `rounding_fix_c_zero_tolerance_test.dart` يثبّت الجزأين والتفاصيل. (استثناء `FinancialUtils.UnbalancedJournalException` الخاص بـ`assertBalanced` لم يُمسّ.)
### 11-3) اختبارات widget وما يمسّ `isPostable`/`isBalanced`/`JournalBalance`/حوارات القيد اليدوي والمسودات
بحث `test/**` بالأنماط `isPostable|isBalanced|JournalBalance|journal_entry_create_dialog|journal_entries_picpos|journal_voucher_picpos|create_journal_template|manual_journal|journal_entries_screen|draftApprovalBlocker|approveJournalEntry` أعطى 70 ملفاً (منها `fs_04_pg_parity_pg_test` المستبعد لأنه PG). شُغِّل الـ69 الباقية في أمر `flutter test` واحد عبر المغلِّف `D:\qa\c\gate_multi.ps1` (= `run_full_gate.ps1` ببيئته وقفل `flutter_serial` و`with_sqlcipher` مع قائمة أهداف): **+849 ~29، لا فشل، `exit=0`** (`D:\qa\logs\c_widget_20261206_123928.log`). لا فشل جديد ⇒ لا تعديل ولا عيب جديد (آخر رقم في السجل 243).