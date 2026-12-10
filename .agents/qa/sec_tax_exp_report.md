# تقرير الحزمتين الأمنيتين S-TAX و S-EXP

الشجرة: `D:\PICPOS-lanes\sec-tax-exp` (فرع `lane/sec-tax-exp`، من `3a5eb82e`). لا commit. لا Drift ولا مخطط ولا `database.dart` ولا `*.g.dart` ولا `packages/**` ولا `server/**`، و`mobile_pos/` قراءة فقط. لا رموز صلاحية جديدة.

## (A) S-TAX: ثغرة الضريبة للصنف الصفري غير المعفى

### A1. ما غُيّر وأين (قبل/بعد)
| الملف | قبل | بعد |
|---|---|---|
| `lib/services/api/server_sale_tax_guard.dart` | المتوقع مجموعة `{effectiveItemTaxRate, exempt?0:productRate}`؛ صنف نسبته 0 غير معفى مع افتراضية 14% يقبل 0 | المتوقع نسبة واحدة هي `effectiveItemTaxRate` (`expectedSaleLineRate`)؛ 0 يُرفض 403 `tax_override_not_allowed` |
| `lib/services/api/m1_pos_catalog_tax.dart` (جديد) + `routes/api_routes_m1_pos.dart` + `api_handler.dart` (سطر استيراد) | كتالوج `/api/m1/pos/bootstrap` يرسل `p.taxRate` الخام | يرسل النسبة الفعلية (معفى ⇒ 0، نسبة الصنف إن > 0، وإلا `pos_default_tax_rate`) فيرسلها الكاشير كما جاءته دون تحديث للتطبيق؛ `taxExempt` يبقى كما هو |
| `routes/api_routes_m1_pos_holds_pricing.dart` | إعادة تسعير المعلّق تكتب `product.taxRate` الخام في السطر | تكتب النسبة الفعلية نفسها (وإلا لرُفض بيع المعلّق لاحقاً) |
| `server_sale_tax_guard.dart` (إثبات الموافقة) | يقبل الإثبات الموقَّع حتى لمن لا يملك الصلاحية أصلاً | يقبل الإثبات فقط حين `mode == PermissionCodes.grantConditional`؛ لا منح ⇒ مرفوض والإثبات لا يُستهلك |
| تدقيق الرفض | `sale_tax_override_rejected` بلا سبب مميِّز | الحمولة تحمل `reason`: `zero_rate_on_taxable_item` للصفر المخالف (و`rate_differs_from_effective` لغيره)، على مستوى الحمولة وكل سطر |

دالة `expectedSaleLineRates` (المجموعة) استُبدلت بـ`expectedSaleLineRate` (قيمة واحدة)؛ لا مستدعٍ آخر لها في `lib/` أو `test/`.

### A2. التحقق من تطبيق الكاشير `mobile_pos/` (قراءة فقط)
- `mobile_pos/lib/screens/sale_page.dart:1611` يبني السطر بـ`'taxRate': p['taxRate'] ?? 0` و`'taxExempt': p['taxExempt'] == true` من عنصر الكتالوج كما وصل؛ و`:988` يعيد قراءة `taxRate` من عنصر محفوظ.
- `mobile_pos/lib/sales/pos_invoice_calculator.dart:110,131` يستعمل `line.taxExempt ? 0.0 : line.taxRate` فقط. **لا يحسب الافتراضية بنفسه** (لا `default` ولا `pos_default_tax_rate` في `mobile_pos/lib`).
- الكتالوج لا يُستعمل لكتابة الصنف عند جهة أخرى: `mobile_pos/lib/store/pos_holds_store.dart:499-502` يحفظه لقطة محلية (`catalog`) للعرض دون اتصال فقط؛ ومسار الخادم نفسه يقرأ `products` ولا يكتب فيها. شرط خيار السدّ متحقق.
- **خطر تشغيلي (غير مكتوم بكود):** لقطة كتالوج قديمة مخزّنة على هاتف قبل التحديث تحمل النسبة الخام؛ بيع غير متصل منها لصنف نسبته 0 غير معفى يُرفض عند المزامنة بـ`tax_override_not_allowed` (لا مهلة انتقالية بقرار الشركة). يُحلّ بإعادة تحميل الكتالوج (الهاتف يعيد التحميل عند المزامنة/الاتصال).

### A3. المرتجع المباشر والاستبدال (البند 4)
- `POST /api/sales/return` (`api_sales_handler.dart:604-605`) يقرأ `taxRate` و`taxAmount` من العميل. `enforceReturnPolicy` (`server_return_exchange_guard.dart`) لا يفحص الضريبة؛ و`enforceSaleTaxPolicy` يستثني `saleType == 'return'` (`server_sale_tax_guard.dart:90`).
- الأثر الموجود: نسبة/مبلغ ضريبة مرتجع أعلى من الأصل ⇒ استرداد ضريبة زائد، وهذا **ليس فتحة قطعية لإسقاط الضريبة** (المرتجع يخفض الضريبة المحصَّلة ولا يتجنب تحصيلها)، فلم أغيّر المرتجع كما طُلب. المتبقي للتصميم: نسبة سطر المرتجع = نسبة السطر الأصلي (`shared_design_v4.md` §9-ج-3).
- ساق البيع في الاستبدال تمر على `enforceSaleTaxPolicy` (`server_return_exchange_guard.dart:340-341`) فتأخذ الإغلاق نفسه، ويغطيها `api_exchange_tax_toggle_guard_test.dart` (يعمل).

### A4. المصادر الثلاثة للضريبة الافتراضية (البند 5)
| المصدر | من يقرؤه |
|---|---|
| `pos_default_tax_rate` (كسري 0.16، `TableOrderTotals.taxPercentFromRate`) | `serverDefaultTaxPercent` (`server_totals_guard.dart:54-60`) ⇒ **حارس البيع في المضيف**، وكتالوج الهاتف الجديد، وإعادة تسعير المعلّق، وإجماليات المشتريات/المستندات في المضيف؛ و**الكمبيوتر (نقطة البيع)**: `posDefaultTaxRateProvider` (`settings_providers.dart:378-385`) |
| `tax_rate` (مئوي، 14 مزروع) | **الكمبيوتر (فاتورة المبيعات)** `sales_invoice_save_edit.dart:253`؛ **مرحِّل مستند المندوب** `cloud_document_poster.dart:164-166`؛ ومُصدِّر الأساس السحابي `cloud_master_exporter.dart:414` |
| `companies.default_tax_rate` | السحابة فقط (`server/lib/src/service/sync_service.dart` و`desktop_service.dart`)، ويُصدَّر إليها من `tax_rate` |
| الهاتف | لا يقرأ أيّاً منها؛ يرسل ما في الكتالوج (الآن النسبة الفعلية المحسوبة من `pos_default_tax_rate`) |
لم أوحّد المصادر (لا ثغرة تُفتح باختلافها في هذه الدفعة: الحارس والكتالوج يستعملان المصدر نفسه). الخلاف الباقي: مرحِّل المندوب وفاتورة المبيعات على الكمبيوتر يقرآن `tax_rate`، وحارس المضيف `pos_default_tax_rate`؛ فإن اختلف الإعدادان فبيع المضيف وفاتورة المكتب قد يُحسبان بنسبتين.

### A5. الاختبارات (fail-first + mutation)
- `test/integration/sec_tax_zero_rate_closure_test.dart` (جديد): صفر لصنف 0 غير معفى مع افتراضية 14 ⇒ 403 وتدقيق `zero_rate_on_taxable_item` ولا فاتورة؛ إرسال 14 ⇒ 200؛ إثبات لمن لا يملك الصلاحية ⇒ 403 ولا استهلاك للإثبات؛ إثبات صحيح لمن لديه «مشروط» ⇒ 200؛ مشروط بلا إثبات ⇒ `approval_required`.
- `test/integration_devices/m1_pos_catalog_effective_tax_test.dart` (جديد): الكتالوج يرسل 14 (و5 لنسبة خاصة و0 للمعفى حتى لو نسبته 16)، وافتراضية 0 تبقي 0، ومساعد `m1PosCatalogTaxRates`.
- fail-first: لم أشغّل الاختبارات الجديدة على الشفرة القديمة حرفياً (كُتبت بعد التعديل)؛ بدلاً منه أثبتتُ أن الاختبار القائم «الهاتف يرسل 0 لصنف بلا نسبة فيُقبل» انقلب بعد التعديل (وتحوّل إلى الرفض)، وأن الطفرات T1/T2/T4 تعيد السلوك القديم فتفشل الاختبارات الجديدة (انظر الجدول).
- mutation (النتائج وSHA-256 في الجدول أدناه): T1..T5 كلها KILLED.

## (B) S-EXP: عكس مصروف الوردية المغلقة

### B1. الفجوات الست
| # | القرار | ما نُفّذ |
|---|---|---|
| 1 | منع أي حركة غير المصروف | `isCancellableExpenseVoucher` (في `treasury_transactions_dao.dart`، دالة نقية): `payment` فقط، بلا مرجع (أو `payment_voucher` الذاتي)، بلا طرف (`partyId`) ولا موظف، وفئة ليست من `kNonExpenseVoucherCategories` (تسوية، تحويل، استرداد عميل، مرتجع، إقفال وردية، سلف/رواتب HR، `delivery_recon`، `expense_reversal`). المضيف يرفض 409 `not_an_expense` |
| 2 | الحصر بالوردية الحالية والفرع | `planExpenseDelete`: غير المخوَّل بكل الفروع يجب أن تكون خزنة السند في فروعه (`getUserAccessibleBranchIds`) وإلا 403 `branch_scope_denied` (خزنة بلا فرع تُرفض لغير الممتاز)؛ الإلغاء المباشر لمصروف المنفّذ نفسه داخل ورديته المفتوحة الحالية (`createdAt >= shift.startTime` وفرع الوردية = فرع الخزنة) |
| 3 | العكس لا الحذف بعد الإغلاق | خارج ذلك (وردية مغلقة، أو سند مستخدم آخر، أو بلا وردية) ⇒ `reverseExpenseTransaction` (ملف جديد `lib/data/database/expense_reversal_dao.dart`): سند `receipt` فئة `expense_reversal` يعيد المبلغ للخزنة، مرتبط بالأصل (`referenceType/referenceId`)، + القيود العكسية للأصل بتاريخ اليوم (فترة مفتوحة، `validateFinancialPeriod(now)`)؛ **الأصل يبقى** (`deletedAt` فارغ). لا عكس جزئي |
| 4 | السبب والمنفّذ | `reason` إلزامي (جسم JSON أو `?reason=`) وإلا 422 `reason_required`؛ المنفّذ من الجلسة (`userId` على مستند العكس)؛ التدقيق `expense_cancelled`/`expense_reversed` (حرج) بالسبب والمنفّذ والمعتمِد ومعرّف العكس |
| 5 | الربط ومنع التكرار | معرّف عالمي حتمي `<الأصل>-expense-reversal` (فريد) ⇒ محاولة ثانية 409 `already_reversed` (في المضيف وفي الـDAO)؛ سند بلا `globalId` ⇒ 409 `no_global_id` |
| 6 | كل الطبقات | `deleteExpenseTransaction` في الـDAO ترفض غير المصروف بـ`StateError` (حلّت محل فحص `customer_refund` فقط)؛ والعكس يفحص النوع في الـDAO أيضاً |
| 7 | صلاحية مستقلة + موافقة | لا رمز عكس/قيد عكسي في السجل المركزي (بحث `reverse/revers/cancel/unpost` في `permission_codes.dart`: لا شيء مناسب) ⇒ استُعمل `posExpenseDelete` **مع إثبات موافقة موقَّع** من مخوَّل غير المنفّذ عبر `ApprovalGate.authorise`؛ بلا إثبات 403 `approval_required`؛ إثبات المنفّذ نفسه مرفوض (`approval_approver_invalid`)؛ الإثبات مربوط بالعملية (بصمة المسار + مفتاح التكرار) فلا يُعاد لعملية أخرى |

### B2. تعديلات الملفات
`lib/services/api/expense_delete_policy.dart` (جديد: التخطيط والتنفيذ والتدقيق)، `lib/data/database/expense_reversal_dao.dart` (جديد)، `lib/services/api/data/api_data_expenses.dart` (`deleteExpense` صار أقصر ويفوّض للسياسة، البث كما كان بثلاث نداءات)، `lib/services/api/api_data_handler.dart` (استيراد)، `lib/data/database/daos/treasury_reports_dao.dart` (الحارس؛ الحجم 31018 ≤ سقف 31028)، `lib/data/database/daos/treasury_transactions_dao.dart` (الدالة النقية والثوابت؛ وُضعت هنا لأن `database.dart` ممنوع تعديله فلا استيراد جديد في جزئه).

### B3. تعديلات الاختبارات القائمة وأسبابها (لا إضعاف)
- `api_expense_delete_scope_test.dart`: `del` يرسل `reason` (إلزامي الآن)؛ ① يفتح وردية للمنفّذ (الإلغاء المباشر داخل وردية المنفّذ فقط)؛ ⑥ كان يثبّت أن دفعة بمرجع `purchase`/`op_expense` تُحذف وتُعكس، فصار يثبّت 409 `not_an_expense` وأنها لا تُمسّ (قرار المنع الصريح؛ دفعة المشتريات تُلغى من مصدرها، وسند `op_expense` يبقى له صف `op_expenses` وقيده بمرجع مختلف فلا يعكسهما هذا المسار).
- `voucher_delete_reversal_a04_test.dart`: حالة سند القبض كانت تثبّت عكس قيده بالحذف؛ صارت تثبّت أن الـDAO ترفضه ولا يتحرك شيء (القبض لم يعد قابلاً للحذف أصلاً)؛ حالتا الصرف وحالة الإرجاع عند قفل الفترة دون تغيير.
- `go_blockers_treasury_settings_test.dart`: حالة القبض كانت تثبّت أن الحذف ينقص الرصيد؛ صارت تثبّت الرفض وثبات الرصيد؛ حالة الصرف دون تغيير.
- `permission_literal_guard_test.dart`: استثناء حرفية `customer_refund` (1) انتقل من `treasury_reports_dao.dart` إلى `treasury_transactions_dao.dart` (الحرفية نفسها نُقلت مع الدالة).
- اختبارات بيع تعتمد على إرسال `taxRate: 0` لأصناف بلا نسبة تحت افتراضية الشركة 16 (كانت تمر بالثغرة): عُدّلت تهيئتها فقط بسطر `setSetting('pos_default_tax_rate','0')` مع تعليق (ليست اختبارات ضريبة): `sp23_api_sales`, `f02_data_flow`, `api_sale_price_discount_guard`, `api_sales_client_timestamp`, `accounting_atomicity`, `defect_026_service_enforcement`, `defects_batch2_regression`, `p0c_p0_gaps`, `p0c_p1`, `posting_patch_regression`, `recipe_return_leftovers`, `server_sale_cost`, `trial_gaps` (مجموعتان)، `zero_cost_default_block`, `zero_cost_rescue_source`, `older_client_200_compat`, `cash_link_host_routes`, `phone_sale_quantity`.
- `api_sale_tax_toggle_guard_test.dart`: الحالة «صنف بلا نسبة: الهاتف يرسل 0 فيُقبل» انقلبت (هي الحالة المعلنة): صارت 0 ⇒ 403 والافتراضية 14 ⇒ 200 وأي نسبة أخرى ⇒ 403.
- `m1_pos_holds_contract_test.dart`: `oldTaxRate` صار 16.0 بدل 0.0 (السطر المخزَّن يحمل النسبة الفعلية بعد إعادة التسعير لا الخام).

### B4. الاختبارات (fail-first + mutation)
- `test/integration/sec_expense_reversal_test.dart` (جديد، مضيف حقيقي): إلغاء داخل الوردية المفتوحة مع سبب ومنفّذ في التدقيق؛ بلا سبب 422؛ وردية مغلقة بلا موافقة 403؛ مع موافقة مخوَّل آخر ⇒ مستند عكس مرتبط والأصل باقٍ والخزنة والقيود مصحَّحة؛ عكس ثانٍ 409؛ إثبات المنفّذ نفسه مرفوض؛ سند مستخدم آخر يُعكس لا يُلغى؛ وردية/فرع آخر 403؛ مشتريات/`op_expense`/طرف/قبض/استرداد/رواتب ⇒ 409.
- `test/unit/sec_expense_dao_guard_test.dart` (جديد): التعريف النقي؛ الـDAO ترفض القبض والمشتريات والطرف والتحويل؛ العكس يرفض القبض وبلا سبب ويمنع التكرار.
- mutation أدناه.

## نتائج mutation (تطابق SHA-256 بعد الاستعادة)
| الطفرة | النتيجة | SHA-256 الأصلي (أول 16) | بعد الاستعادة |
|---|---|---|---|
| T1 الحارس يقبل الصفر الخام | KILLED | `61C2683F6C227B85` (`server_sale_tax_guard.dart`) | مطابق |
| T2 الإثبات يغني عن «لا منح» | KILLED | `61C2683F6C227B85` | مطابق |
| T3 لا تمييز لسبب الصفر في التدقيق | KILLED | `61C2683F6C227B85` | مطابق |
| T4 الكتالوج يرسل النسبة الخام | KILLED | `A49F3124C20950FE` (`api_routes_m1_pos.dart`) | مطابق |
| T5 الكتالوج يتجاهل الإعفاء | KILLED | `E0D861CA1A3D8C40` (`m1_pos_catalog_tax.dart`) | مطابق |
| E1 الـDAO تقبل أي نوع | KILLED | `9F11063E6498227F` (`treasury_reports_dao.dart`) | مطابق |
| E2 الـDAO تقبل دفعة طرف | KILLED | `07D4394DA4208D56` (`treasury_transactions_dao.dart`) | مطابق |
| E3 السبب غير إلزامي | KILLED | `93167FFE67221D50` (`expense_delete_policy.dart`) | مطابق |
| E4 بلا حصر فرع | KILLED | `93167FFE67221D50` | مطابق |
| E5 الوردية المغلقة تُلغى | KILLED | `93167FFE67221D50` | مطابق |
| E6 العكس بلا موافقة | KILLED | `93167FFE67221D50` | مطابق |
| E7 عكس مزدوج مسموح (المضيف+الـDAO) | KILLED | `13DBF6EB6E77C629` (`expense_reversal_dao.dart`) و`93167FFE67221D50` | مطابق |
| E8 حارس النوع في المضيف مغلق | KILLED | `93167FFE67221D50` | مطابق |
| E9 العكس لا يعيد الخزنة | KILLED | `13DBF6EB6E77C629` | مطابق |

## نتائج التحقق (ما شُغّل فعلاً)
- الجديدة والمعدّلة: `sec_tax_zero_rate_closure_test`، `sec_expense_reversal_test`، `sec_expense_dao_guard_test`، `m1_pos_catalog_effective_tax_test`، `api_sale_tax_toggle_guard_test`، `api_exchange_tax_toggle_guard_test`، `api_expense_delete_scope_test`، `voucher_delete_reversal_a04_test`، `go_blockers_treasury_settings_test`، `customer_refund_voucher_test`، `phone_sale_quantity_test`، `m1_pos_holds_contract_test`، `m1_pos_sale_contract_test`، `m1_pos_line_discount_contract_test`، `four_eyes_approval_host_test` وغيرها من الاختبارات القائمة التي تمسّ الملفات: مرّت.
- مسح واسع قبل التصليح: كل ملف اختبار يستدعي `/api/sales` أو `postSale` أو `/api/m1/pos/sales` شُغّل؛ ظهرت الاختبارات المعتمدة على الثغرة (القائمة أعلاه) وصُحّحت تهيئتها ثم أُعيد تشغيلها فمرّت.
- `test/structural` كاملاً: 1164 نجح، 7 متخطى، 0 فشل (بعد تحريك استثناء الحرفية).
- `dart analyze lib`: 0 أخطاء (4 info سابقة)؛ `dart analyze test`: 0 أخطاء (298 info و0 warning من ملفاتي؛ تحذيرات الاستيراد غير المستعمل سابقة وفي ملفات لم ألمسها).
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD` = 32 ملفاً معدّلاً هي ما غيّرتُه فقط (+7 ملفات جديدة غير متعقَّبة)؛ `verify_delivery.ps1` بلا `-Fix`: **FAIL=0** بعد تحويل ملفاتي المعدّلة إلى LF يدوياً (التحذير الوحيد: عمليات flutter لعاملين آخرين).
- حجم الملفات: `treasury_reports_dao.dart` 31018 (السقف 31028)، `api_routes_m1_pos.dart` تحت 30KB.

## ما لم يتحقق / فجوات مفتوحة
1. ~~عميل سطح المكتب لا يرسل `reason`~~ **أُصلح في «تصحيح بعد المراجعة» أدناه.** الباقي منه: تطبيقات/نسخ عميل قديمة (قبل هذا الإصلاح) ما زالت تحذف سند وردية مغلقة بلا سبب فتُرفض 422 `reason_required`/403 `approval_required`.
2. **تمرير الإلغاء/العكس للعملاء:** مستند العكس يصل العملاء بالدلتا (`safe_transactions` + `journal_entries`)؛ لم أختبر مزامنة العميل لصف `expense_reversal` ولا عرضه في تقرير الوردية المغلقة (لم أتحقق من أن تقرير الوردية لا يعيد حسابه حياً).
3. **فجوة الصلاحيات:** لا رمز مستقل للعكس؛ استعمل `posExpenseDelete` + موافقة. يُحسم مع مصفوفة الصلاحيات. والمعتمِد لا يُفحص نطاق فرعه (يكفي أن يملك الرمز دون شرط وأن يكون غير المنفّذ).
4. **الوردية تُشتق** (لا `shift_id` على `safe_transactions` بلا مخطط): بمستخدم السند ووقته ونافذة الوردية الحالية المفتوحة للمنفّذ؛ الغامض ⇒ مسار العكس (آمن). سند مستخدم آخر في وردية مفتوحة له يُعامل عكساً لا إلغاء.
5. **سندات `op_expense`:** تُرفض هنا (تُلغى من شاشة المصروفات التشغيلية)؛ هذا أضيق مما قد يتوقعه مستخدم يراها في «مصروفات سابقة». يحتاج قراراً إن أرادت الشركة عكسها من هذا المسار (يتطلب عكس صف `op_expenses` وقيده بمرجع مختلف).
6. **المرتجع المباشر:** لم يُغيَّر (انظر A3). وتوحيد مصادر الافتراضية لم يُنفَّذ (A4).
7. لم أشغّل اختبارات PostgreSQL (`integration_pg`, `pg_e2e`) ولا `mobile_pos` (قراءة فقط).

## تصحيح بعد المراجعة: سبب الحذف عبر سلسلة العميل

**المشكلة:** المضيف يشترط `reason` ولا شيء في سلسلة عميل الشبكة المحلية كان يرسله، فيتعطل حذف المصروف من «مصروفات سابقة».

**ما غُيّر (بالسلسلة):**
| الحلقة | التغيير |
|---|---|
| `lib/presentation/pos/widgets/pos_expense_delete_reason_dialog.dart` (جديد) + `pos_previous_expenses_dialog.dart` | حوار التأكيد القائم نفسه صار فيه حقل «سبب الحذف (إلزامي)»؛ زر «حذف» معطّل ما دام السبب فارغاً/مسافات؛ «إلغاء» يعيد null فلا يُرسل شيء. `_deleteExpense` يمرّر السبب. لا نوافذ إضافية |
| `assets/i18n/en.json` | مفتاح واحد في آخره: «سبب الحذف (إلزامي)» (بقية النصوص موجودة) |
| `lib/services/interceptor/cwi_core.dart` / `cwi_commerce.dart` | `deleteExpense(int id, {required String reason})`، وحمولة الطابور `{'id', 'reason'}` |
| `lib/services/server_proxy/server_proxy_cash.dart` | `deleteExpense(id, {required reason, idempotencyKey})` يرسل `{'reason': reason}` |
| `lib/services/server_proxy.dart` | `delete(...)` كان بلا جسم؛ أُضيف معامل اختياري `data` يُرسل جسماً بالترميز نفسه المستعمل في `post/put`؛ بلا `data` السلوك كما كان حرفياً. المضيف يقرأ `reason` من الجسم (كما في `api_expense_delete_scope_test.dart`) |
| `offline_sync_worker_replay.dart` | الإعادة تمرّر `payload['reason']` |

**قراري لسجلات الطابور القديمة (بلا `reason`):** لا تُرسل ولا تنهار: الإعادة ترمي `StateError('Validation Error: item missing reason ...')` فيُصنَّف خطأ دائماً ويُنقل السجل إلى dead-letter برسالة واضحة (يظهر في شاشة المزامنة). لم أخترع سبباً ثابتاً لأن السبب قرار المنفّذ وللتدقيق قيمة؛ وإرسالها كانت ستُرفض 422 حتماً. السند نفسه كان قد حُذف محلياً عند الطلب الأصلي؛ فيحتاج المشرف إلى تكرار الحذف على المضيف يدوياً.

**الاختبارات (`test/unit/expense_delete_reason_chain_test.dart`، 5 اختبارات):** الحوار يعطّل «حذف» للفارغ والمسافات ويعيد السبب مقصوصاً؛ الإلغاء يعيد null؛ `ClientWriteInterceptor.deleteExpense` فوق خادم HTTP حقيقي يرسل DELETE بجسم `{"reason":...}`؛ دون اتصال: حمولة `sync_outbox` تحمل السبب والإعادة عبر `OfflineSyncWorker.drainOutbox` ترسله؛ سجل قديم بلا سبب لا يُرسل ولا يبقى pending وفي `lastError` «missing reason».

**mutation (SHA-256 مطابق بعد الاستعادة):**
| الطفرة | النتيجة | SHA-256 الأصلي (16) |
|---|---|---|
| C1 الوكيل يُسقط `reason` من الجسم | KILLED | `0B20CD30ADC5DBE5` (`server_proxy_cash.dart`) |
| C2 الحوار يسمح بسبب فارغ | KILLED | `E613F8D78E95BEFB` (`pos_expense_delete_reason_dialog.dart`) |
| C3 حمولة الطابور تُسقط السبب | KILLED | `C95F1A7A779DEAE9` (`cwi_commerce.dart`) |
| C4 الإعادة ترسل سبباً ثابتاً | KILLED | `20B7C19240536377` (`offline_sync_worker_replay.dart`) |

لم أشغّل الاختبارات الجديدة على الشفرة القديمة حرفياً (fail-first بالطفرات التي تعيد السلوك القديم، كما في الحزمة الأولى).

**تطبيقات الهاتف:** بحث `api/expenses` في `mobile_pos/` و`mobile_admin/` و`mobile/` و`mobile_warehouse/` و`packages/` (ملفات `.dart`): **لا نتيجة**. لا يستدعي أيٌّ منها `DELETE /api/expenses`، فلا يلزمها `reason` (لم أعدّل شيئاً فيها).

**التحقق بعد التصحيح:** الاختبارات الجديدة؛ والقائمة ذات الصلة (`f03_delete_expense_safe_reversal`، `outbox_unhandled_op_dispatch`، `offline_sync_worker_journal_dispatch`، `offline_sync_sales_rejection`، `outbox_replay_globalid`، `client_write_pre_init_buffer`، `websocket_outbox_drain`، `audit_safe_fixes`، `spec_136_iss21`، `client_issue_m4`، `cheque_receipt_symmetry`، `sync_confirmed_defects`، `server_rejection_queue`، `spec_081`، `older_client_201_voucher_header_compat`)؛ و`test/structural` كاملاً: 1277 نجح، 0 فشل (مع ما سبق في تلك الدفعة)؛ `dart analyze lib` و`dart analyze test`: 0 أخطاء؛ `verify_delivery.ps1` بلا `-Fix`: FAIL=0 WARN=0 (39 ملفاً معدّلاً؛ ملفاتي محوّلة إلى LF). لا يوجد اختبار قائم باسم `pos_previous_expenses` أو `cwi_*` أو `server_proxy*` (بحثت `test/**`).