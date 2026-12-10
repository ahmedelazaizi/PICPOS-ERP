# الدفعة ج1 — قرارات المحاسب النهائية لربط البيع النقدي بـ«عميل نقدي» (cash-final-a)

الشجرة `D:\PICPOS-lanes\cash-final-a` (فرع `lane/cash-final-a` من `3a5eb82e`). لا commit ولا نشر. لا Drift/مخطط/`database.dart`/`*.g.dart`/`pubspec`/`packages`/`server`/`mobile_pos`/مجمَّد. الملفات LF.

## البنود

### 1) التشغيل افتراضياً
- `lib/data/database/system_parties_schema.dart`: `_cashLinkOn` ⇒ غيابُ القيمة (أو فراغها أو أي قيمة) = مشغَّل، و`0`/`false` فقط = مطفأ. (ملف `part` لا يستورد، فنُسخت القاعدة وتحرسها اختبارات التطابق مع `isCashLinkSettingOn`.)
- `lib/core/config/cash_link_gate.dart`: `isCashLinkSettingOn` (خالصة)، وأُسقط مفتاح `walk_in_name_match_prompt`.
- البطاقة `walk_in_cash_link_card.dart` والقسم `settings_picpos_sections_core.dart`: النص «مفتاح طوارئ للرجوع» بدل «قيد الاعتماد»؛ en.json مُحدَّث.
- اختبارات «مطفأ = السلوك الحالي» صارت «مطفأ صراحةً (`0`) = السلوك السابق» (`cash_link_walk_in_rule_test`: T19e والسرعة ومجموعة المطفأ وT34؛ `cash_link_consumers_test`: ثمانية مواضع تضيف `enable(false)`؛ `cash_link_host_routes_test`؛ `walk_in_cash_link_card_test`؛ `cash_link_settings_not_writable_test`). لم يُضعَّف أي تأكيد: أُضيف الإطفاء الصريح حيث كان الاختبار يفترض الإطفاء الافتراضي، وعُكس تأكيد T19e (غياب المفتاح ⇒ مربوط). ملاحظة: `cash_link_walk_in_rule_test.dart` نصوصه العربية مشوَّهة الترميز (mojibake) في HEAD أصلاً؛ لم أصلح الترميز (خارج النطاق) واستعملتُ تسميات إنجليزية للاختبارات التي عدّلتها.
- اختبار جديد: `cash_final_a_test` («بند 1») وتطابق DAO مع البوّابة على 8 قيم.

### 2) إزالة تنبيه الاسم الحر (حذف نظيف)
حُذفت: `walk_in_name_match_service.dart`, `walk_in_name_match_dao.dart`, `walk_in_name_match_provider.dart`, `walk_in_match_prompt.dart`، واختبارا `walk_in_name_match_test` و`picpos_walk_in_match_prompt_test`، واستدعاءات `picpos_pos_checkout.dart` و`sales_invoice_dialogs.dart` (عادت حرفياً لما قبل ب2) وسطرا الاستيراد، وبطاقة المفتاح الثاني، وتسعة مفاتيح en.json (وأُعيد مفتاحٌ لا يخصّ الميزة حُذف بخطأ في أول محاولة؛ تحقّق `i18n_coverage`). استُبدل الحارس البنيوي `walk_in_name_match_wiring_test` (حذف) بـ`walk_in_cash_link_card_wiring_test` (البطاقة في القسم، لا استيراد `data/database`، ولا أثر للميزة المحذوفة في `lib`).

### 3) ن-1 الولاء
موجود سلفاً: `awardLoyaltyForSale` (لا كسب)، `loyaltyRedeemDenial`/`applyLoyaltyRedeem` (لا استبدال)، `created_return_loyalty`. أُضيف: منع `adjustLoyaltyPointsManual` على الحساب العام، ومسار سريع `isKnownCashCustomer` (بلا استعلام) في الكسب. `earnPoints`/`redeemPoints` في `extensions/loyalty_dao.dart` شيفرة ميتة بلا مستدعٍ (لم تُمسّ). اختبارات: `cash_final_a_test` «بند 3».

### 4) ن-2 الحد والآجل والجزئي
- `lockSystemPartyFields` و`parties_dao_ext.updateParty` و`_normalizeSystemParty`: حدّ «عميل نقدي» صفر دائماً (يغطي الواجهة والـAPI `putParty` والاستيراد)؛ حقل الحد معطَّل في `add_party_dialog_picpos.dart` مع تلميح.
- `walkInCustomerFor` (نقطة الاختناق في `createSalesInvoice`): عميلٌ نقدي محدَّد صراحةً مع باقٍ (بعد سماحية `isSettlementDust`) ⇒ استثناء برمز `customer_required_for_credit` ورسالة «يلزم اختيار عميل مسجَّل…» (الرمز القائم نفسه؛ لم أغيّر نص `SaleCreditPartyGuard` لأن البطاقات المساعدة في `packages/**` المحظورة تستشهد به). الحراس الأعلى (المنسّق، `/api/sales`، الاستبدال، تحويل الأمر) قائمة. الدفع المتعدد بسداد كامل يمرّ. الحجوزات: انظر بند 9.
- اختبارات: «بند 4».

### 5) ن-3 المرتجع النقدي
(أ) **ما يُنشأ اليوم لمرتجع POS نقدي** (قيس فعلياً): مستند مرتجع واحد (`sales_invoices` نوع return، `paid`=الردّ)، وصف حركة خزنة واحد `PMT-n` (category `return`) هو حركة النقد نفسها، وقيد يومية واحد `sales_return` (مدين مردودات المبيعات/الضريبة، دائن الصندوق، مع المخزون/التكلفة). **لا قيد سند صرف منفصل.** بعد التغيير: لا شيء جديد يُنشأ؛ التصحيح في العرض فقط. اختبار المطابقة يتأكد من عدم وجود قيد سند صرف وعدم تكرار القيود. (مرتجعات حوار المرتجعات القديم لا تكتب مستند مرتجع أصلاً وصافيها صفر في الكشف؛ لم تُمسّ. ونسخة مخبأ العميل/المرآة تُدرج `paid:0` فلا يظهر سطر الردّ حتى تُسحب نسخة المضيف — لم أغيّره، يبقى محدودية.)
(ب) `getPartyStatement`: سطر الردّ المدين يُولَّد من مستند المرتجع نفسه عبر `returnRefundEntries` (في `system_parties_schema.dart`) مع بقاء استثناء سند الردّ؛ يسري على كل العملاء. الافتتاحي لم يحتج تغييراً (يحسب سند الدفع أصلاً) — جرّبتُ إضافة `+paid` فتكرّر الحساب وتراجعتُ. للالتزام بسقف حجم الملف نُقل بلا تغيير سلوك كتلةُ تشخيص Spec 136 إلى `party_models.dart` (`PartyStatementDiagnostic`).
(ج) المرتجع الآجل على «عميل نقدي»: مرفوض على المضيف (422 قائم) وفي `walkInCustomerFor` (يغطي الاستدعاء المباشر)؛ مُختبَر مشغَّلاً افتراضياً.
(د) تجاوز الكميات: موجود (`evaluateReturnAgainstOriginal` + `returnValueCapViolations` + `_validateReturnQuantities`)؛ أُضيف اختبار تراكمي (11 > 10؛ 6+6 مرفوض؛ 6 ثم 4 مقبول).

### 6) ن-4
`getArAgingReport` و`getAgedReceivables` يستبعدان الحساب العام (`cashLinkExcludeSql`)؛ المؤشرات (`getNewCustomersCount`، `getCustomerPeriodAggregates` المغذّيان لأكبر العملاء/RFM/السلوك/النشطين) من ب1. دالة جديدة `cashWalkInSalesTotal` في `lib/data/database/cash_walk_in_sales_report.dart` (إجمالي المبيعات النقدية بلا اسم بصافي المرتجع؛ بلا شاشة). مبيعاته تبقى في تقارير المبيعات والمالية (لم تُمسّ).

### 7) ن-5 الفوترة الإلكترونية
`buildInvoicePayload`: عميل مسجَّل ⇒ بياناته؛ بلا عميل أو «عميل نقدي» ⇒ `{name: الاسم المُدخَل}` إن وُجد وإلا بلا مشترٍ؛ لا يُرسل «عميل نقدي» اسماً أبداً وبسلوك واحد للفاتورة النظامية ونقطة البيع، مفتاح الربط مشغَّلاً أو مطفأً (`walkInBuyerFor`). **قواعد الإلزام القائمة (لم تتغير):** `evaluateBuyerRules` في `lib/core/config/country_billing_rules.dart` مع `kJoCashBuyerNameThreshold = 10000` (شامل، تشمل الضريبة) في `country_profile.dart`، واسم المشتري للذمم؛ وهي غير موصولة بمستدعٍ في `lib` حالياً. لم أضف جديداً.

### 8) ن-6 الإيصال
`sales_repository_print_data.dart`: الاسم المسجَّل أو الاسم المُدخَل، وإلا «عميل نقدي» (بلا عميل أصلاً أيضاً). سطر DEFECT-315 باقٍ. لم تُمسّ قاعدة إرسال المشتري.

### 9) الحجوزات — متقاعدة، لا تعديل
`kBookingsRetired = true` (`core/config/picpos_bookings_retirement.dart`)، و`/api/bookings/apply-deposit` يردّ 410، وجداول الحجز محذوفة، ولا مستدعٍ يمرّر `isBooking` إلى `createSalesInvoice` في `lib` (الافتراضي false)؛ يحرسها `picpos_bookings_retired_surfaces_test`. لم أعدّل `walkInCustomerFor` لمسار الحجز. وإن عاد الحجز بدفعة جزئية فالمنع في بند 4 يسري (عميل مسجَّل عند وجود باقٍ).

### 10) كشف ج′ (فواتير بلا عميل)
**أُبقيت**: مسار «عودة إلى NULL عند التعذر» ما زال ممكناً بحسب `walkInCustomerFor` (لا سجل نقدي، عدّة سجلات، فشل قراءة، وضع عميل/مرآة، أو مفتاح طوارئ مطفأ) فتبقى الفاتورة بلا عميل ويجب أن تظهر في الكشف؛ مُختبَر (`cash_final_a_test` «بند 10»). لا ترحيل ولا استثناءات.

### 11) ن-10 اختبارات محاسبية
`test/accounting/cash_link_ledger_reconciliation_test.dart` (10 اختبارات): افتراضي مشغَّل وقيم الإطفاء؛ مشغَّل = مطفأ في القيود والصناديق والوردية والمخزون والذمم؛ توازن القيود وعدم تكرارها؛ كشف «عميل نقدي» (فواتير وسندات ومرتجع/ردّ ورصيد صفر)؛ ذمم العملاء مقابل حساب الذمم؛ الصندوق والوردية؛ المخزون؛ صفرية الحساب العام؛ السرعة (≤ 1 استعلام إضافي لكل بيع بعد الإحماء — بعد إضافة مسارات سريعة `isKnownCashCustomer` في ختم المندوب والاستحقاق والولاء، كان الفرق 4).

### 12) ن-11 الهاتف
التطبيق (`mobile_pos/`) لا يرسل اسماً حراً ولا ينشئ عملاء (يختار مسجَّلاً فقط، والآجل يتطلب عميلاً) ⇒ **لا تعديل في `mobile_pos/`**. الإنشاء التلقائي كان في المضيف (`resolvePartyId(fallbackName: adhocName)` في `postSale`): صار الاسم لمرة واحدة بلا عميل مسجَّل يُحفظ على الفاتورة (`adhocCustomerName/Phone` تُمرَّر الآن لـ`createSalesInvoice`) وتُربط بـ«عميل نقدي» بلا إنشاء عميل؛ الإنشاء بطلب صريح `createCustomer: true` فقط؛ الآجل/الجزئي يتطلب عميلاً مسجَّلاً. وقائمة عملاء `/api/m1/pos/bootstrap` لا تتضمن «عميل نقدي». المنطق في `_resolveSaleCustomer` (`api_sales_post_support.dart`). اختبارات `cash_link_host_routes_test` (T12–T12d) و«بند 12».

## الاختبارات والتحقق (ما شُغِّل فعلاً)
- الجديدة: `cash_final_a_test` (+`cash_link_ledger_reconciliation_test`) كلها ناجحة (32 مع host_routes).
- دفعات الاختبارات القائمة المرتبطة (362 ملفاً مطابقاً للأنماط، بلا `_pg_`): الدفعات 0–3 ناجحة بلا أي فشل؛ الدفعة 4 (تشمل structural) أُعيد تشغيلها — انظر «الحالة النهائية» أدناه.
- ما انكسر وعدّلتُه: `cash_customer_adhoc_money_path_test` (حدّ 99.990) ⇒ أصلحتُ الإنتاج (سماحية `isSettlementDust` في الحارس) لا الاختبار؛ `file_size_ratchet` ⇒ نقل منطق إلى ملفات `part` قائمة ولم يُرفع أي سقف؛ `i18n_coverage` ⇒ مفتاح مُستعاد ومفتاح جديد؛ اختبارات ب1/ب2 المفترضة للإطفاء الافتراضي (بند 1).

## الحالة النهائية / ما لم يتحقق
**الطفرات** (8 طفرات، كلها قُتلت، وSHA-256 مطابق بعد الاستعادة في كل مرة؛ التشغيل: `cash_final_a_test` + `cash_link_ledger_reconciliation_test` + `cash_link_host_routes_test` + `cash_link_consumers_test`):
| الطفرة | النتيجة |
|---|---|
| A الافتراضي مشغَّل ⇒ مطفأ (`_cashLinkOn`) | قُتلت (13 فشل) |
| B استثناء الولاء في `awardLoyaltyForSale` | قُتلت (1) |
| C1 منع الآجل/الجزئي على الحساب العام (`walkInCustomerFor`) | قُتلت (3) |
| C2 قفل الحد الائتماني | قُتلت (2) |
| D منع المرتجع الآجل على «عميل نقدي» (مضيف) | قُتلت (2) — SHA الأصلي `180A6113…EEE3` |
| E استبعاد الحساب العام من مؤشرات العملاء | قُتلت (2) |
| F إرسال «عميل نقدي» اسماً في الفوترة | قُتلت (4) |
| G سطر الردّ في كشف الحساب | قُتلت (2) |

**التحقق النهائي:**
- الدفعات القائمة (362 ملفاً مرتبطاً) + `test/structural` كاملاً: كلها ناجحة بعد آخر تعديل إنتاجي (الدفعة 4 المنقطعة أُعيدت كاملة ونجحت: 1931 ناجح، 7 متخطّى).
- `dart analyze lib`: 0 أخطاء (4 معلومات قائمة قبل عملي). `dart analyze test`: 0 أخطاء (340 معلومة/تحذير قائمة؛ أصلحتُ ثلاث معلومات في ملفاتي).
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD` = 34 ملفاً متتبَّعاً (تعديلات وحذف الملفات الستة للميزة المحذوفة) + 5 مسارات غير متتبَّعة (هذا التقرير، `cash_walk_in_sales_report.dart`، `test/accounting/`، الحارس البنيوي الجديد، `cash_final_a_test.dart`).
- `verify_delivery.ps1` بلا `-Fix`: **FAIL=0 WARN=0**. حُوِّلت ملفاتي إلى LF يدوياً.
- سقف الحجم: لم يُرفع أي سقف (`e_invoicing_dao` 43613/43621، `api_sales_handler` 77272/77276، `distribution_model_schema` بلا زيادة، `party_transactions_dao` نزل تحت 30KB).

**ما لم يتحقق:**
- لم تُشغَّل اختبارات PostgreSQL (`*_pg_*`) ولا فحص بصري للتطبيق؛ البطاقة وحقل الحد مُختبَران بـwidget tests/تحليل فقط (لا اختبار widget لتعطيل حقل الحد في حوار الطرف).
- كشف الحساب على جهاز عميل/مرآة: نسخة المرتجع المخبّأة محلياً `paid:0` فلا يظهر سطر الردّ إلى أن تصل نسخة المضيف (لم أغيّرها).
- هبوط الإعداد الافتراضي عبر المزامنة إلى الأجهزة لم يُجرَّب في بيئة مضيف+عميل.
- `earnPoints`/`redeemPoints` الميتتان لم تُحرسا (لا مستدعٍ).
- ترميز `cash_link_walk_in_rule_test.dart` مشوَّه في HEAD (لم أصلحه).
- لا commit ولا نشر؛ لم تُمَسّ ملفات `sec-tax-exp` ولا المجمَّد ولا `packages/server/mobile_pos`.
