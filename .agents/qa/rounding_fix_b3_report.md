# تقرير الدفعة ب-3 من إصلاح ح-5 (التقريب): DEFECT-217 / 218

> المنفِّذ: Avalon. الأساس: commit `871965b1`. القرار الملزم للمحاسب: «كل القيود تتوازن تماماً؛ بواقي التقريب تُعالَج آلياً داخل المحرك قبل الترحيل، لا تُرحَّل إلى حساب فروق التقريب». قرار المالك (5-12) على 217: نقل سياسة تقريب النقد إلى غرض حساب مستقل «تقريب نقدي» فيخلو حساب فروق التقريب من أي ترحيل آلي. لا تغيير في الكاتب `accounting_dao_writes.dart` ولا `balanceTolerance` ولا `balanceToleranceMinorUnits` (10) ولا حارس الكاتب ولا جدول/عمود/`database.dart`/`*.g.dart`/`schemaVersion`/ترحيل ولا `lib/presentation/**` ولا `packages/**`؛ ولا commit. 216/182 في ب-4، و213 مؤجَّل.

## جملة للمحاسب

يُسجَّل فرق تقريب النقد المقصود (0.05/0.25/1.00) على حساب مستقل **4320** اسمه **«تقريب نقدي»**، ولا يُرحَّل أي باقي حساب إلى حساب فروق التقريب.

(معنى «لا يُرحَّل أي باقي حساب إلى فروق التقريب» هنا: سياسة تقريب النقد لم تعد تكتب عليه؛ أما كاتب القيود فما زال يكتب عليه عند باقٍ ≤ 0.010 لأن قلب الحد إلى صفر (الخطوة (ج)) لاحقة بقرارك ولم تُنفَّذ هنا.)

## 1) قبل الإصلاح (fail-first): مخرج الفشل الفعلي

رُفع `skip:` عن المواصفتين فقط ثم شُغِّلتا بالبوابة (`run_full_gate.ps1 -Target …`) قبل أي تعديل في `lib/`. السجلات: `D:\qa\logs\full_gate_picpos_20261206_002022.log` (217) و`…_002126.log` (218).

| العيب | المواصفة | المخرج الفعلي |
|---|---|---|
| 217 | `rounding_inventory_sales_test` S3b «بيع نقدي بفرق 0.05» | `Expected: <0>  Actual: <1>` — `[ROUNDING-INV] S3b: entries=1 residualMinor=0 roundingLines=1 … JE#4[sale] Dr=7432 Cr=7432 roundingLines=1 roundingNetCr=-24` |
| 218 | `rounding_writer_baseline_test` «assertBalanced يتّفق مع الكاتب عند الحد» | `قيد غير متزن (Unknown): مدين=100.010, دائن=100.000, فرق=0.010` من `FinancialUtils.assertBalanced financial_utils.dart 127:7` |

## 2) DEFECT-217: الغرض الجديد `cash_rounding` «تقريب نقدي»

**التعريف** (`account_purpose_registry.dart`): `key: 'cash_rounding'`، `defaultCode: '4320'`، `requiredWhen: 'سياسة تقريب النقد مفعّلة'`، المجموعة `revenue` وأنواع `kRevenueTypes` — **نفسها** `rounding_difference`، لأن المعنى المحاسبي واحد (فرق دائن عند التقريب صعوداً ومدين عند الهبوط، في جانب الإيرادات الأخرى)؛ و`documents: ['sales_invoice', 'sales_return']` (البيع النقدي ومرتجعه الكامل، بينما `rounding_difference` وثيقته `journal_writer`). أُضيف أيضاً إلى الخريطة `AccountingDaoReadsExt.accountPurposes` (`'cash_rounding': '4320'`) لأن `account_purpose_audit_test` يثبّت تطابق السجل مع الخريطة.

**الكود الافتراضي 4320 وسبب اختياره.** الأكواد المحجوزة تحت 43: `4311`…`4319` (كلها مبذورة، آخرها 4319 «فروق تقريب»). بحثتُ `lib/` و`test/` عن `432\d` فلم أجد حساباً بهذا الكود (الوحيد `4320` في `test/widget/opex_picpos_screen_test.dart:167` رقم تكلفة لا كود حساب). فـ`4320` أول كود حرّ بعد 4319 ويبقى تحت الأب `43` «الإيرادات الأخرى» بالنمط نفسه (revenue/detail/credit/مستوى 3). لا تصادم مع `4213` (إيراد مؤجل ولاء) ولا `415`.

**البذر والتوافق مع القواعد القائمة (بلا ترحيل):**
- `database_seeder_accounts.dart`: سطر `_acct('4320', 'تقريب نقدي', 'Cash Rounding', …)` بنمط 4319.
- `database_startup.dart` (الخطوة 3b، وهي نفسها آلية Spec 139 التي أُضيف بها 4319): `_acct` ثانٍ للحساب 4320 خامل (`WHERE NOT EXISTS`) ويُتخطّى في وضع العميل (الحسابات هناك من الخادم). الربط في `account_mappings` يُنشأ بـ`syncDefaultAccounts → syncAccountMappings` الموجودة؛ وحتى قبله يحلّ `getAccountByPurpose` على الكود الافتراضي. فلا `schemaVersion` ولا ترحيل ولا ملف تحت `migrations/`.
- مثبَّت باختبار: `rounding_account_seed_test` (بذر 4320 جديداً، وإعادة الحساب المحذوف مرة واحدة دون تكرار ودون مس بقية الشجرة).

**غياب الحساب المربوط:** سلوك الأغراض الأخرى حرفياً، بلا عودة صامتة إلى `rounding_difference`. في `autoPostCashSale` والمصنع يُسجَّل `AUTOPOST-WARN` (نص «cash_rounding … UNMAPPED / غير مربوط») ولا يُضاف سطر، فيُرفض القيد بالرسالة المحاسبية المعتادة. مقيس بالاختبار: `entries=0 … error=تعذّر ترحيل القيد المحاسبي — لم يُحفظ المستند … (accounting_post_failed: … المدين (7.408) لا يساوي الدائن (7.432))` ولا سطر على 4319. (في مسار المرتجع الكامل الشرط الموجود أصلاً `if (roundingAccount != null)` صامت بلا سجل؛ أبقيتُه كما هو ولم أُضف سجلاً: خارج النطاق، ويُرفض القيد عندئذٍ بعدم التوازن.)

### تصنيف مواضع `rounding_difference` في `lib/`

| الموضع | التصنيف | القرار |
|---|---|---|
| `account_purpose_registry.dart` (تعريف الغرض) | تعريف | لم يُمس |
| `accounting_dao_reads.dart:583` (خريطة الأكواد) | تعريف | لم يُمس؛ أُضيف بعده `cash_rounding` |
| `accounting_dao_reads.dart:43` (`getRoundingDifferenceActivity`) | قراءة باقي حساب (بلا مستدعٍ حي) | لم يُمس |
| `accounting_dao_writes.dart:229` (الكاتب: سطر الباقي ≤ 0.010) | **باقي حساب** | لم يُمس (ممنوع) |
| `accounting_dao_writes.dart:286,298,632` (رسائل/سجل الكاتب) | **باقي حساب** | لم يُمس (ممنوع) |
| `accounting_autopost_cash_sale_dao.dart:272` (+ التحذير :290-292) | **تقريب نقدي مقصود** | حُوِّل إلى `cash_rounding` |
| `journal_entry_factory.dart:488` (+ التحذير :502) | **تقريب نقدي مقصود** | حُوِّل إلى `cash_rounding` |
| `accounting_autopost_sales_return_dao.dart:431` (عكس المرتجع الكامل) | **تقريب نقدي مقصود** (عكس) | حُوِّل إلى `cash_rounding` |
| `accounting_reports_dao.dart:313` (استبعاد الإيراد غير المبيعاتي من «صافي الإيراد») | تقرير | أُضيف `cash_rounding` بجانبه حتى لا يدخل سطر التقريب النقدي في صافي المبيعات فيتغيّر الناتج عمّا كان |
| `database_seeder_accounts.dart:202` (بذر 4319) | بذر | لم يُمس |
| `journal_entry_diagnostics.dart` (تعليقان) | توثيق | حُدِّث تعليق `lastPolicyRounding` إلى 4320 |

لا مستدعٍ لسياسة التقريب في `sales_transaction_orchestrator.dart` يختار الغرض (`pos_total_rounding` يقرأ الإعداد ويمرّر `roundingAdjustment` فقط) فلم يُعدَّل. وصف السطر في القيد صار «تقريب نقدي» (وعكسه «عكس تقريب نقدي») بدل «فروق تقريب»؛ تعليقات قديمة تذكر 4319 في `quick_sale_policy.dart` و`sales_return_refund_split.dart` و`sales_transaction_orchestrator.dart` و`sales_actions_dao.dart` و`tables/sales_purchase_tables.dart` (ملف جدول Drift: ممنوع) لم تُمس؛ وأسماء العرض في شاشة الربط (`lib/presentation/accounting_picpos/account_mapping_purposes.dart`) ممنوعة عليّ فلا يظهر `cash_rounding` في شاشة الربط اليدوي قبل أن تضيفه جلسة الواجهات (يعمل بالكود الافتراضي والربط التلقائي).

## 3) DEFECT-218: `FinancialUtils.assertBalanced`

صار يقارن `writerMinorUnits(totalDebit)` بـ`writerMinorUnits(totalCredit)` ويرفض إن زاد الفرق عن `balanceToleranceMinorUnits` (10 اليوم، لم تُغيَّر)، فيتفق مع الكاتب عند الحد بالضبط (100.010 مقابل 100.000 مقبول). مستدعو `assertBalanced`: لا مستدعٍ في `lib/` سوى التعريف نفسه؛ والاختبارات: `rounding_writer_baseline_test` و`currency_precision_test` و`financial_precision_test` و`je_deterministic_balancing_test` (تفحص وجود المرجع الثابت فقط).

## 4) قرار كل اختبار عُدِّل أو أُضيف

| الاختبار | القرار |
|---|---|
| `rounding_writer_baseline_test` :184 (المواصفة 218) | رُفع `skip:` وصارت خضراء بلا تعديل في جسمها |
| `rounding_writer_baseline_test` :175 (الحالة الملزِمة القديمة لوصف العيب) | **عُدِّلت وحدها**: صارت تؤكد القبول عند الحد (`returnsNormally`) بالقاعدة الموحدة؛ لا حالة أخرى في الملف مُسّت و`writer_tolerance_baseline` الباقية خضراء |
| `rounding_inventory_sales_test` S3b (المواصفة 217) | رُفع `skip:`؛ **ووُسِّعت** من حالة واحدة إلى: ثلاث خطوات (0.05/0.25/1.00) في الـDAO وفي المصنع: سطر واحد على `cash_rounding` بالمقدار الصحيح وعدد أسطر `rounding_difference` صفر وباقٍ صفر |
| `rounding_inventory_sales_test` S4d (المصنع، فرق −0.018) | عُزِّز: السطر على `cash_rounding` (دائن 18) وصفر على `rounding_difference` |
| `rounding_inventory_sales_test` S8 (المرتجع الكامل) | عُزِّز: سطر العكس على `cash_rounding` (مدين 18) وصفر على `rounding_difference`؛ وأُضيف اختبار بيع + مرتجع كامل (سطران على `cash_rounding` صافيهما صفر) واختبار مرتجع كامل بلا تقريب (لا سطر) |
| `rounding_inventory_sales_test` جديد | سياسة «بلا تقريب» لا تنتج سطراً (DAO والمصنع)؛ انحدار «الناتج العادي» (Dr=Cr=7432 مقيس قبل الإصلاح، وبفرق 0.024 المجموع نفسه وسطر واحد زائد)؛ غياب حساب `cash_rounding` لا يعود إلى `rounding_difference` |
| `test/helpers/rounding_inventory_probe.dart` | أُضيف قياس `cash_rounding` (`cashRoundingLines`/`cashRoundingNetCreditMinor`)؛ و`residualMinor` يطرح مقدار السياسة من سطر `cash_rounding` بدل `rounding_difference` (المعيار نفسه لا أضعف) |
| `quick_sale_rounding_autopost_test` و`round_wiring_endtoend_test` | السطر المقصود صار يُقاس على `4320` بدل `4319` (نفس القيم والإشارات)؛ حالة «لا تقريب» تقيس 4320؛ وقائمة الحسابات الصفرية بعد الإبطال أُضيف إليها 4320 مع إبقاء 4319 |
| `rounding_account_seed_test` | اختباران جديدان لبذر 4320 واستعادته |

لم يُضعَف تأكيد، ولم تُعدّل اختبارات الأغراض/البذور (`account_purpose_audit_test` و`wp3b_account_purposes_test` و`coa_purpose_mapping_test` و`seed_idempotency_test`) لأنها تقيس بالعدّ الديناميكي (`kAccountPurposeRegistry.length`) أو بالخريطة؛ والتحقق الفعلي أدناه.

## 5) الانحدار و mutation

**«الناتج العادي لم يتغيّر».** اختبار `rounding_inventory_sales_test` «انحدار»: البيع النقدي بسياسة لا تنتج فرقاً Dr=Cr=7432 وبفرق 0.024 المجموعان نفسهما 7432 وسطر واحد زائد؛ **7432 مقيسة على الكود قبل الإصلاح** (مخرج fail-first في §1 `JE#4[sale] Dr=7432 Cr=7432`). والاختبار نفسه ينجح على الكود القديم (في الـmutation أدناه) أي أن مجموع الأسطر وتوازن القيد لم يتغيّرا وإنما الحساب الذي يُكتب عليه سطر التقريب.

**mutation.** نُسخت الملفات الأربعة المصلحة (`journal_entry_factory.dart` و`accounting_autopost_cash_sale_dao.dart` و`accounting_autopost_sales_return_dao.dart` و`financial_utils.dart`) بالبايت إلى `D:\qa\b3_backup` مع SHA-256، ثم أُعيدت إلى `HEAD` بـ`cmd /c "git show HEAD:path > ملف"` (والمسجِّل/البذر/الخريطة تُركت حتى يبقى الحساب موجوداً)، وشُغِّلت البوابة (`…_010723` و`…_010837` و`…_010901`):
- `rounding_inventory_sales_test`: `+24 -11` — فشلت: ثلاث خطوات الـDAO، وحالة 0.024، وغياب `cash_rounding`، وS4d، وثلاث خطوات المصنع، وS8 والبيع+المرتجع. نجحت اختبارات «بلا تقريب» والانحدار (7432) كما يُتوقع.
- `rounding_writer_baseline_test`: `+10 -2` — فشلت الحالة المعدّلة :175 ومواصفة 218.
- `quick_sale_rounding_autopost_test`: `+3 -2` (سطرا السياسة على 4320).
ثم استُرجعت النسخ المصلحة وتطابقت SHA-256 للملفات الأربعة (`match=True`)، ولا تعديل مؤقت باقٍ.

## 6) أحجام الملفات (بايت بنهايات LF، مقياس `file_size_ratchet`، قبل = `HEAD` بعد = الآن)

| الملف | قبل | بعد | السقف |
|---|---|---|---|
| `journal_entry_factory.dart` | 39823 | 39815 | 40633 |
| `sales_transaction_orchestrator.dart` | 75555 | 75555 (لم يُمس) | 75619 |
| `accounting_dao_reads.dart` | 52903 | 53043 | 54731 |
| `account_purpose_registry.dart` | 23537 | 24026 | غير مسجَّل (<30720) |
| `database_startup.dart` | 89738 | 90052 | 90430 |
| `accounting_reports_dao.dart` | 86992 | 87067 | 87078 |
| `database_seeder_accounts.dart` | 30510 | 30693 | غير مسجَّل (حدّ 30720: بقي تحته بـ27 بايت؛ اختُصر التعليق لذلك) |
| `accounting_autopost_cash_sale_dao.dart` | 28384 | 28391 | — |
| `accounting_autopost_sales_return_dao.dart` | 21788 | 21782 | — |
| `financial_utils.dart` | 11728 | 11842 | — |

لم يُرفع أي سقف في `file_size_baseline.txt`، ولم يُمس.

## 7) أوامر التحقق ونتائجها

- `dart analyze lib`: 0 أخطاء و0 تحذيرات (3 info سابقة في `presentation`/`services` لم أمسّها). `dart analyze test`: 0 أخطاء؛ 336 ملاحظة (العدد نفسه الذي سجّلته ب-1/ب-2 قبل عملي) ولا شيء في ملفاتي.
- `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target <ملف>` لكل ملف يذكر `rounding_difference`/`assertBalanced`/`cash_rounding`/`cashRounding`/`pos_total_rounding`/`getLeafAccountByPurpose`/`accountPurposes`/`kAccountPurposeRegistry`/4319/4320/`roundingAdjustment`/`seedChartOfAccounts`/`account_purpose` ولكل `test/integration/rounding_*` ولملفات الدخل/صافي الإيراد/الإقفال/البذر (88 ملفاً، القوائم `D:\qa\b3\list1.txt` و`list2.txt` والنتائج `res1.txt` و`res2.txt`): **كلها `exit=0`**. أهمها: `rounding_inventory_sales_test` +35، `rounding_writer_baseline_test` +12 (بلا متخطّى، `writer_tolerance_baseline` الباقية خضراء بلا تعديل)، `rounding_account_seed_test` +4، `quick_sale_rounding_autopost_test` +5، `round_wiring_endtoend_test` +23، `rounding_fix_b1_vouchers_test` +29، `rounding_fix_b2_regression_test` +34، `rounding_inventory_ledger_test` +14 ~1 (213 فقط)، `account_purpose_audit_test` +13، `wp3b_account_purposes_test` +30، `coa_purpose_mapping_test` +20، `seed_idempotency_test` +5، `je_deterministic_balancing_test` +13، `currency_precision_test` +9، `financial_precision_test` +12، `client_issue_m6_net_revenue_test` +4، `accounting_picpos_forks_test` +13.
- `-Target test/structural`: `+1035 ~6` ونجاح (يشمل `file_size_ratchet`)، مرتين (قبل التحويل إلى LF وبعده).
- بعد `verify_delivery -Fix` أُعيد تشغيل الملفات الخمسة المعدَّلة + structural: كلها خضراء (`D:\qa\b3\res4.txt`).
- `verify_delivery.ps1 -Repo D:\PICPOS-ERP -Fix`: حوّل 7 ملفات انقلبت CRLF إلى LF (`accounting_reports_dao` و`database_seeder_accounts` و`database_startup` و`journal_entry_diagnostics` واختبارات `quick_sale_rounding_autopost` و`round_wiring_endtoend` و`rounding_account_seed`) ثم `FAIL=0 WARN=0` و`exit 0`. سجل العيوب بقي CRLF خاماً (CR=LF=1359)؛ التقرير والملفات الجديدة LF.

## 8) ما لم يتحقق / تحفّظات

- لم يُشغَّل `test/` كاملاً (مهمتك)، ولا اختبارات PG (`*_pg_*` استُثنيت ولم أشغّل `tool/pg/*`)؛ وملفات `test/http_e2e/j10/j12/j15` أعطت `exit=0` لكنها «All tests skipped» بلا بيئة، فلم تُختبر فعلياً.
- لم أجرّب مسار المنسّق `SalesTransactionOrchestrator` الكامل بوضع `pos_total_rounding` إلا عبر الاختبارات القائمة (`round_wiring_endtoend_test` خضراء)؛ ولم يُعدَّل.
- لم يُختبر في تطبيق فعلي (exe/هاتف) الشفاء الذاتي لحساب 4320 على قاعدة قديمة؛ مثبَّت فقط باختبار إعادة البذر المكافئ للخطوة 3b (`seedChartOfAccounts` فيها `WHERE NOT EXISTS`) وبقراءة الكود في `database_startup.dart`. في وضع العميل يصل 4320 بمزامنة الحسابات من الخادم (كما 4319).
- شاشة الربط اليدوي (`lib/presentation/...`) لا تعرض `cash_rounding` بعد؛ المطلوب من جلسة الواجهات إضافته (ممنوع عليّ).
- قيود قديمة سُجِّل فيها سطر التقريب النقدي على 4319 تبقى كما هي (لا ترحيل بيانات)؛ ومرتجع كامل لبيع قديم سيعكس على 4320 (لا على 4319 الذي كُتب عليه البيع) فيبقى على 4319 رصيد قديم مقابله مدين/دائن على 4320 لتلك الفواتير. لم أعالج هذا (يحتاج قراراً: ترحيل بيانات ممنوع هنا). مقترح: يُنظر في ب-4 أو بتسوية محاسبية يدوية.
- المنطق نفسه الذي أصلح 218 (مقارنة بالوحدات الصغرى) يحتفظ بحد 10 وحدات؛ قلبه إلى صفر هو الخطوة (ج) اللاحقة.
- لا عيوب جديدة سُجِّلت (لا 223).
