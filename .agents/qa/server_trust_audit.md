# تدقيق «ثقة الخادم بالمبالغ المرسلة من العميل» — DEFECT-063 (تتمة) → DEFECT-065…067 و071 (كان مشتريات الفاتورة مرقَّماً 064 مكرَّراً مع عيب ترقيم الهاتف)

**المبدأ (قرار المالك):** ما يُدخله المستخدم فعلاً (الكمية، تكلفة الوحدة المكتوبة، سعر/خصم سطر العرض، خصم المستند، المدفوع) يبقى مُدخَلاً؛ وكل قيمة **مشتقة** (ضريبة السطر، إجمالي السطر، مجاميع الفاتورة، توزيع التكاليف المحمّلة) يحسبها الخادم، ويرفض الطلب بـ **422 `totals_mismatch`** (حقول الخلاف في `fields`) إذا خالف المرسَل المحسوبَ بأكثر من تسامح التقريب `0.005`. الحقل غير المرسَل (هاتف/عميل رفيع) يُملأ من الخادم.

المصدر الواحد: [server_totals_guard.dart](../../lib/services/api/server_totals_guard.dart) (التسامح + الاستجابة + نسبة الضريبة الافتراضية)، [server_invoice_math.dart](../../lib/services/api/server_invoice_math.dart) (حساب السلة المشترك مع المبيعات؛ استُخرج حرفياً من حارس المبيعات وصار حارس المبيعات يستدعيه — لا نسختان).

## جدول: ما يثق به كل مسار وما غُيِّر

| المسار | ما كان يُقرأ من الطلب | القرار | المرجع |
|---|---|---|---|
| `POST /api/purchases` (postPurchase) | `taxRate`، `taxAmount`، `total` للسطر | **مُصلَح** (071): الخادم يشتق نسبة الضريبة (`effectiveItemTaxRate`: معفى→0، نسبة الصنف، وإلا الافتراضي `pos_default_tax_rate`) والضريبة على صافي السطر بعد خصمه، وإجمالي السطر، ومجاميع الترويسة؛ المرسَل المخالف → 422 | [api_purchase_handler.dart:189](../../lib/services/api/api_purchase_handler.dart#L189)، [server_purchase_totals.dart](../../lib/services/api/server_purchase_totals.dart) |
| `PUT /api/purchases/:id` (putPurchase) | نفسها | **مُصلَح** (071) | [api_purchase_handler.dart:1377](../../lib/services/api/api_purchase_handler.dart#L1377) |
| `POST /api/m1/wh/purchase-invoices` (هاتف المستودع) | لا شيء مالي | **مُصلَح** (070): يستدعي `deriveServerPurchaseTotals` المشترك؛ الضريبة تراعي الإعفاء والافتراضي وتُحسب بعد خصم السطر | [wh_purchase_invoice_handlers.dart:201](../../lib/services/api/m1_wh/wh_purchase_invoice_handlers.dart#L201)، [server_purchase_totals.dart](../../lib/services/api/server_purchase_totals.dart) |
| `unitCost` في الشراء | مُدخَل المستخدم | تُرك (مُدخَل) — يُرفض فقط السالب/غير الرقمي؛ بونص صفري صالح؛ سياسة `PurchaseCostPolicy` كما هي | — |
| `POST/PUT /api/quotations` | `taxRate`، `taxAmount`، `total` للسطر؛ `subtotal/discount/tax/total` للترويسة | **مُصلَح** (065): نفس حساب السلة في المبيعات؛ نسبة العميل `0` = «بلا ضريبة»، وموجبة ≠ نسبة الخادم → 422؛ تعديل ترويسة بلا بنود يُسقط `subtotal/tax/total` المرسَلة | [api_data_documents.dart:302](../../lib/services/api/data/api_data_documents.dart#L302)، [:429](../../lib/services/api/data/api_data_documents.dart#L429) |
| `POST /api/purchase-orders` | `total` للبند، `subtotal/total` | **مُصلَح** (065): البند = كمية×تكلفة (+ضريبة الصنف إن فُعِّلت)، الترويسة = المجموع | [api_data_documents.dart:36](../../lib/services/api/data/api_data_documents.dart#L36) |
| `POST /api/sales-orders` | نفسها | **مُصلَح** (065) | [api_data_documents.dart:169](../../lib/services/api/data/api_data_documents.dart#L169) |
| `POST /api/landed-cost/apply` | `originalCost`، `allocatedAmount`، `newUnitCost`، `quantity`، `totalAdditionalCost` | **مُصلَح** (066): الخادم يجمع بنود التكلفة ويستدعي `calculateAllocations` نفسها التي يستعملها المكتب (by_value/by_quantity/equal، الباقي على أكبر بند، التكلفة الأصلية = تكلفة سطر الفاتورة)؛ توزيع العميل يُقارَن؛ مخالف → 422 وتُحذف الورقة المنشأة بهذا الطلب؛ التوزيع غير المرسَل يُحسب | [api_data_operations.dart:129](../../lib/services/api/data/api_data_operations.dart#L129)، [server_landed_cost_guard.dart](../../lib/services/api/server_landed_cost_guard.dart) |
| `POST /api/inventory/bonds` نوع `in/opening` | `unitCost` (مُدخَل مشروع)؛ `totalValue` لم تكن تُقرأ (القيمة تُشتق فعلاً qty×cost) | **مُصلَح جزئياً** (067): `unitCost` يجب أن يكون منتهياً وغير سالب؛ `totalValue/total` المرسَلة تُقارَن بـ Σ qty×cost | [api_data_inventory.dart:438](../../lib/services/api/data/api_data_inventory.dart#L438)، [server_inventory_bond_guard.dart](../../lib/services/api/server_inventory_bond_guard.dart) |
| `POST /api/inventory/bonds` نوع `out` | **لا شيء** — `_postIssueBond` يتجاهل `unitCost` ويقيّم من متوسط تكلفة المخزن | سليم أصلاً؛ أُضيف اختبار يثبت تجاهل 9999 | [api_data_inventory_issue.dart](../../lib/services/api/data/api_data_inventory_issue.dart) |
| `POST /api/sales` وغيرها | يُعاد حسابها (حارس `totals_mismatch` القائم) | حارس المبيعات صار يستعمل المصدر المشترك؛ سلوكه ثابت | [api_sales_post_support.dart:111](../../lib/services/api/api_sales_post_support.dart#L111) |
| `POST /api/purchases/return` و`/return/edit` | `totalReturn` و`unitCost` للسطر من العميل | **مُصلَح** (068): التكلفة من سطر الفاتورة الأصلي، والإجمالي الصافي = Σ qty×التكلفة؛ المرسَل المخالف → 422 `totals_mismatch`، والحقول الغائبة تُحسب. ضريبة المرتجع تبقى مستمدة تناسبياً من ضريبة سطر الفاتورة الأصلية، والتكلفة الصفرية صالحة | [api_purchase_handler.dart:368](../../lib/services/api/api_purchase_handler.dart#L368)، [:726](../../lib/services/api/api_purchase_handler.dart#L726) |
| `POST /api/sales/return` وساقا الاستبدال | `unitPrice/total/taxAmount` للسطر | تُركت: محروسة بـ `server_return_exchange_guard`/`server_price_discount_guard` (خارج نطاق هذا الطلب) | api_sales_handler.dart:579، :966 |
| `POST/PUT /api/parties` | `balance` | **مُصلَح** (069): لا يُكتب من الجسم؛ إنشاء برصيد غير صفري → 422 `party_balance_not_writable` مع توجيه لسند الرصيد الافتتاحي؛ التعديل يتجاهل القيمة ويسجلها | [api_party_handler.dart:70](../../lib/services/api/api_party_handler.dart#L70)، [:211](../../lib/services/api/api_party_handler.dart#L211)، [:231](../../lib/services/api/api_party_handler.dart#L231) |
| `POST/PUT /api/products` | `costPrice` | تُرك: بيانات أساس يُدخلها المستخدم (صلاحية المنتجات) | api_product_handler.dart:288، :544 |
| السندات/الخزينة/المصروفات/الأوراق التجارية: `amount` | المبلغ نفسه هو المُدخَل | تُركت (لا قيمة مشتقة) | api_voucher_handler.dart:169، data/api_data_cash.dart:104، data/api_data_treasury.dart:245، :400، data/api_data_expenses.dart:130، :480، data/api_data_commercial_papers.dart:73 |

## قرارات تحتاج المالك
1. **نسبة الضريبة المخصّصة من العميل:** حالياً نسبة موجبة تخالف نسبة الخادم (صنف/افتراضي الشركة) تُرفض 422 (`items[i].taxRate`)؛ والنسبة `0` أو `taxAmount=0` أو `taxEnabled=false` تُقبل كـ«هذا السطر بلا ضريبة» كما يفعل زر التبديل في الواجهة. هل يُسمح بنسبة مخصّصة؟
2. **حقل ضريبة غائب كلياً** (هاتف): يُفرَض عليه نسبة الخادم (قد تكون الافتراضية 16٪) — إلا إن أرسل `total` يساوي الصافي بلا ضريبة فيُعدّ «بلا ضريبة» (حمولات الطابور القديمة، `offline_sync_worker_replay.dart:248`). البديل: صفر دائماً.
3. فجوتا **مرتجع المشتريات** و`parties.balance` أُغلقتا في DEFECT-068/069.
4. مسار هاتف المستودع وُحِّد مع حاسبة ضريبة الشراء في DEFECT-070.
5. بنود التكاليف المحمّلة بلا `globalId` ما زالت تُتجاهل في الخادم (سلوك قائم لم يُغيَّر؛ الخادم لا يستطيع إزالة تكرارها).

## تتمة DEFECT-068..070 (2026-11)

- **068 — مرتجع المشتريات:** التكلفة المثبتة من بند الفاتورة الأصلية (عند تكرار الصنف تُطابق أسطر الطلب بترتيب سطور الفاتورة)، ومذكرة edit تحصل على `globalId` فريد؛ إجمالي الأساس من الخادم؛ الضريبة تُرحّل كما في كود المرتجع السابق بنسبة كمية المرتجع إلى كمية الفاتورة، حتى لا يتغير سلوك المتوسط المرجح أو توزيع الضريبة. `test/qa_e2e/server_trust_test.dart` يغطي سطرين للصنف نفسه بتكلفتين، رفض تكلفة/إجمالي متلاعب بهما بلا كتابة، قبول القيم الصحيحة والحقول الناقصة، وإرجاع بند بونص صفري.
- **069 — رصيد الطرف:** لم أعثر على مسار API لسند رصيد افتتاحي للطرف؛ لذلك يُرفض غير الصفري عند الإنشاء، بينما يُتجاهل في التعديل مع سجل تشخيصي. تدفق فتح الرصيد موجود في واجهات سطح المكتب محلياً (`add_party_dialog_picpos.dart` و`party_dialogs.dart`) لكنه يكتب محلياً؛ لم يُعدَّل. مسار المزامنة `party_sync_strategy.dart` وExcel `excel_service.dart` يكتبان محلياً، ولا يمران بـAPI handler؛ أُبقيَا خارج النطاق.
- **070 — هاتف المستودع:** `deriveServerPurchaseTotals` يوحّد الضريبة مع المكتب (الإعفاء، الافتراضي، خصم السطر). الاختبار: `test/integration/wh_purchase_invoice_test.dart` يغطي خصم السطر والإعفاء مباشرة عبر HTTP harness.

## ملاحظة ثبات
- لم تُغيَّر جداول Drift ولم يُشغَّل build_runner ولا لُمس pubspec. ملفات جديدة صغيرة (`server_*.dart`) والملفات الكبيرة لم تكبر (حارس حجم الملفات).
- تفاصيل الاختبارات في [server_trust_test.dart](../../test/qa_e2e/server_trust_test.dart) و J7.4/J7.5 في [j07_purchase_http_test.dart](../../test/http_e2e/j07_purchase_http_test.dart).
