# DEFECT-028: تصميم «تكلفة مرنة وسليمة»

> هذه الوثيقة تصميم وتحليل، وكُتبت للقراءة فقط: لم يُعدَّل أي كود، ولم يُشغَّل flutter ولا PG ولا أي اختبار.
> قرار المالك: «تحرّي الدقة بحيث يكون مرناً والتكلفة تُحسب بشكل سليم».
> الخلفية: [defects_register.md:296-300](<defects_register.md#L296-L300>)، و[owner_decisions_memo.md §6](<owner_decisions_memo.md#L174-L225>).
>
> **وسم المصادر:**
> - **✔** موضع قرأتُه بنفسي في هذه الجلسة.
> - **(قارئ)** موضع نقله وكيل قراءة، ولم أفتحه بنفسي.
> - **(استنتاج)** رأيي أو حسابي، وليس نصاً في الكود.

---

## 0) الخلاصة في سطور

1. **المتوسط المرجّح في هذا النظام واحد على مستوى المنشأة، وهو `products.cost_price` نفسه.** لا يوجد عمود «WAC» منفصل عنه. يحدّثه الشراء والتصنيع وسند الإدخال والتكلفة المحمّلة. البيع والجرد والتقارير والأستاذ تقرأ منه.
2. **أربعة مسارات صادرة تقيّم بغيره.** سند الإخراج وقسيمة الإخراج/التالف من هاتف المستودع يقيّمان بـ`inventory_balances.average_cost` للمستودع، وهذا هو DEFECT-028. أمر التشفية يُخرج الذبيحة بتكلفة يكتبها المستخدم (افتراضها 0) ولا يحدّث تكلفة نواتجه. التحويلات تقيّم بمتوسط المستودع لكنها محايدة في الأستاذ.
3. **قيد تكلفة المبيعات يدائن حساب المخزون العام (1136) لكل الأنواع.** هذا عيب حقيقي في توزيع الحسابات، وإن بقي المجموع صحيحاً. الشراء يقيّد الخام على 1131 والتام على 1134. الحساب الصحيح للدائن هو حساب النوع الذي يعيده `inventoryPurposeForPosting(productType)`، أي الحساب الذي قُيِّد عليه الشراء.
4. **تصحيح لمقدّمة في الطلب:** «مرتجع الشراء لا يغيّر المتوسط» ليس ما يفعله الكود. الكود يعكس أثر السطر على المتوسط بتكلفته الأصلية عبر `reverseProductWAC`. قاعدة المالك الموثقة تخص **مرتجع البيع**، انظر §1-ج. عكس الأثر صحيح محاسبياً لأنه يحافظ على القيمة، ولا أوصي بتغييره. أبقيته سؤالاً للمحاسب.
5. **التوصية:** «المرونة» لا تعني تعدّد طرق التقييم، فطريقة «آخر شراء» حُذفت عمداً بسبب IAS 8 وIAS 2.25 ✔ [costing_method_service.dart:14-28](<../../lib/services/costing_method_service.dart#L14-L28>). المرونة المقترحة **سقوط متدرّج مركزي مع سياسة صفر قابلة للإعداد**، والمفتاح موجود أصلاً: `zero_cost_policy` في `settings`.
   - مُحلِّل واحد اسمه `InventoryCostResolver` تمرّ به كل الصوادر غير البيعية.
   - تسلسله: `products.cost_price` ← متوسط المستودع (حارس للصفر فقط) ← متوسط الشراء (بعد إصلاح عيب الوحدات فيه) ← `zero_cost_policy`، وقيمه `warn` و`block` و`allow`.
   - **بلا تغيير مخطط وبلا ترحيل وبلا مسّ للقيود المرحَّلة.** الجلسات: 1 لـRC1، ثم 2.5–3 للمراحل اللاحقة.

---

## 1) أين وكيف تُحسب التكلفة اليوم

### 1-أ مواضع التخزين

| الموضع | الحقل | الدور | المصدر |
|---|---|---|---|
| `products` | `cost_price` (REAL بلا دقة ثابتة) | **المتوسط المرجّح للمنشأة**، وهو مصدر الحقيقة للتقييم والأستاذ | (قارئ) [product_tables.dart:95](<../../lib/data/database/tables/product_tables.dart#L95>) |
| `inventory_balances` | `average_cost` | متوسط لكل مستودع، **معلوماتي فقط**، والتعليق يقول «Do not use averageCost as a valuation basis» | ✔ [inventory_tables.dart:127-130](<../../lib/data/database/tables/inventory_tables.dart#L127-L130>) |
| `stock_movements` | `unit_cost` | لقطة تكلفة كل حركة، وهي دفتر القيمة الذي تبني عليه `recalculateProductWAC` | ✔ [inventory_dao.dart:267](<../../lib/data/database/daos/inventory_dao.dart#L267>) |
| `sales_invoice_items` | `cost_price` | تكلفة البيع مجمَّدة لكل وحدة أساس | ✔ [sales_mutations_dao.dart:414](<../../lib/data/database/daos/sales_mutations_dao.dart#L414>) |
| `purchase_invoice_items` | `unit_cost` (لوحدة الأساس وبعد الخصم) و`quantity` (بوحدة الأساس) و`quantity_in_base` | | ✔ [purchase_dao.dart:321-350](<../../lib/data/database/daos/purchase_dao.dart#L321-L350>)، ✔ [purchases_repository_impl.dart:144-160](<../../lib/data/repositories/purchases_repository_impl.dart#L144-L160>) و[:946-950](<../../lib/data/repositories/purchases_repository_impl.dart#L946-L950>) |
| `inventory_bond_items` | `unit_cost` | | ✔ [inventory_service.dart:396](<../../lib/services/inventory_service.dart#L396>) |
| `sale_bom_consumptions` | `unit_cost_at_sale` | | (قارئ) [manufacturing_dao.dart:1308](<../../lib/data/database/daos/manufacturing_dao.dart#L1308>) |
| غيرها | `product_units.cost_price` و`product_batches.unit_cost` و`warehouse_prices.cost_price` | لا تدخل في التقييم | (قارئ) |
| أعمدة غائبة | `last_cost` و`standard_cost` و`avg_cost` | غير موجودة (بحث في الجداول) | (قارئ) |
| إعدادات | `costing_method` (قيمة واحدة: `weightedAverage`) و`zero_cost_policy` (`warn` افتراضاً، و`block` و`allow`) | | ✔ [costing_method_service.dart:33-50](<../../lib/services/costing_method_service.dart#L33-L50>)، ✔ [sale_cost_resolver.dart:17-23](<../../lib/data/database/sale_cost_resolver.dart#L17-L23>) و[:104-105](<../../lib/data/database/sale_cost_resolver.dart#L104-L105>) |

### 1-ب دوال المتوسط في [inventory_dao.dart](<../../lib/data/database/daos/inventory_dao.dart>) ✔

- **`updateProductWAC`** ✔ [:669-717](<../../lib/data/database/daos/inventory_dao.dart#L669-L717>)
  - الصيغة: `((Q·C)+(q·c))/(Q+q)`، حيث `Q` هو `products.current_stock` لكل المستودعات.
  - إن كان `Q+q ≤ 0` تصير التكلفة `c`.
  - إن خرجت النتيجة سالبة يُستدعى `recalculateProductWAC`.
  - **لا تقريب** للنتيجة.
- **`reverseProductWAC`** ✔ [:762-805](<../../lib/data/database/daos/inventory_dao.dart#L762-L805>)
  - الصيغة: `((Q·C)−(q·c))/(Q−q)`.
  - إن كان الباقي ≤ 0 أو النتيجة سالبة يُعاد الحساب كاملاً.
- **`applyLandedCostToProductWAC`** ✔ [:726-757](<../../lib/data/database/daos/inventory_dao.dart#L726-L757>)
  - الصيغة: `(Q·C+V)/Q`.
  - لا أثر إن كان `Q ≤ 0`.
- **`recalculateProductWAC`** ✔ [:810-928](<../../lib/data/database/daos/inventory_dao.dart#L810-L928>)
  - الصيغة: `(Σ stock_movements.quantity×unit_cost + landed)/current_stock`.
  - لا تكتب إلا إذا كان `onHand>0` و`ledgerValue>0`.
  - **(استنتاج مهم)** لأنها تبني على `unit_cost` في الحركات، فكل حركة صادرة مقيَّمة بغير `cost_price` تلوّث أي إعادة حساب لاحقة، مثل إلغاء شراء أو مرتجعه. فأثر DEFECT-028 لا يقف عند السند نفسه.
- **`adjustStock`** هو المدخل العام لكل حركة كمية.
  - الحركة تأخذ `unitCost ?? product.costPrice` ✔ [:267](<../../lib/data/database/daos/inventory_dao.dart#L267>).
  - متوسط المستودع يُمزج بتكلفة الوارد إن مُرِّرت، وإلا بـ`cost_price` ✔ [:223-224](<../../lib/data/database/daos/inventory_dao.dart#L223-L224>).
  - المرتجع والعكس لا يحرّكان متوسط المستودع ✔ [:241-243](<../../lib/data/database/daos/inventory_dao.dart#L241-L243>).
  - قيد الفروقات يُرحَّل لأنواع `cycle_count/adjustment/write_off/loss/waste/damage` فقط، **ويُتخطّى صامتاً إن كانت التكلفة ≤ 0** ✔ [:376-386](<../../lib/data/database/daos/inventory_dao.dart#L376-L386>).
  - `adjustStock` **لا يحدّث `products.cost_price` أبداً**. هذا يحسم سؤال المذكرة السابقة «هل `adjustStock` يحدّثها ضمناً؟» بالنفي: قرأتُ الأجزاء [:195-274](<../../lib/data/database/daos/inventory_dao.dart#L195-L274>) و[:365-404](<../../lib/data/database/daos/inventory_dao.dart#L365-L404>)، ولم يذكر القارئ كتابةً أخرى.

### 1-ج خريطة المسارات

| المسار | التكلفة المستعملة | هل يحرّك `cost_price`؟ | المرجع |
|---|---|---|---|
| **شراء** | `round3(صافي السطر بعد الخصم ÷ الكمية الأساسية)`، بلا ضريبة، والعملة محوَّلة قبل الـDAO | نعم، `updateProductWAC` بلا تقريب، ومعه تسوية تغطية الرصيد السالب `q_neg×(c−C)` | ✔ [purchase_dao.dart:321-407](<../../lib/data/database/daos/purchase_dao.dart#L321-L407>)؛ (قارئ) العملة [:52-59](<../../lib/data/database/daos/purchase_dao.dart#L52-L59>) |
| **تعديل فاتورة شراء** | `reverseProductWAC` للقديم ثم `updateProductWAC` للجديد | نعم | (قارئ) [purchase_update_dao.dart:144-163](<../../lib/data/database/daos/purchase_update_dao.dart#L144-L163>) و[:415-434](<../../lib/data/database/daos/purchase_update_dao.dart#L415-L434>) |
| **إلغاء شراء** | `recalculateProductWAC` | نعم | (قارئ) [purchase_void_dao.dart:373-400](<../../lib/data/database/daos/purchase_void_dao.dart#L373-L400>) |
| **مرتجع شراء** | `reverseProductWAC` بتكلفة السطر الأصلية | **نعم، يغيّر المتوسط** بما يحافظ على قيمة الباقي | ✔ [purchases_repository_impl.dart:953-958](<../../lib/data/repositories/purchases_repository_impl.dart#L953-L958>)؛ (قارئ) API [api_purchase_handler.dart:421-425](<../../lib/services/api/api_purchase_handler.dart#L421-L425>) |
| **تكلفة محمّلة** | تُوزَّع على الموجود | نعم، ومعها `average_cost` لمستودع الفاتورة | (قارئ) [landed_cost_dao.dart:360-388](<../../lib/data/database/daos/landed_cost_dao.dart#L360-L388>) |
| **بيع** | سطر ← `cost_price` ← متوسط الشراء ← `zero_cost_policy`، مجمَّدة في البند، والحركة بلا `unitCost` فتأخذ `cost_price` | لا | ✔ [sales_mutations_dao.dart:369-405](<../../lib/data/database/daos/sales_mutations_dao.dart#L369-L405>) و[:451-460](<../../lib/data/database/daos/sales_mutations_dao.dart#L451-L460>)؛ ✔ [sale_cost_resolver.dart:60-85](<../../lib/data/database/sale_cost_resolver.dart#L60-L85>) |
| **بيع عبر الخادم** | الخادم يفرض `cost_price` ويتجاهل تكلفة العميل | لا | (قارئ) [server_sale_cost.dart:34-47](<../../lib/services/api/server_sale_cost.dart#L34-L47>) |
| **مرتجع بيع** | لقطة البند (حتى لو كانت 0) | **لا**، بقرار المالك | ✔ [sales_mutations_dao.dart:433-449](<../../lib/data/database/daos/sales_mutations_dao.dart#L433-L449>) |
| **تصنيع (BOM)** | المدخلات بـ`cost_price`، والناتج = Σ الاستهلاك + الأعباء ÷ المنتَج | نعم للناتج (`updateProductWAC`) | (قارئ) [manufacturing_dao.dart:511-613](<../../lib/data/database/daos/manufacturing_dao.dart#L511-L613>) |
| **تشفية** | الذبيحة تخرج بـ`carcass_total_cost/qty` **المكتوبة يدوياً** (الافتراض في الواجهة `'0'`)، والنواتج تدخل بتكلفة موزَّعة | **لا يحدّث `cost_price` للنواتج ولا يقرأ متوسط الذبيحة** | ✔ [manufacturing_v180_dao.dart:309-342](<../../lib/data/database/daos/manufacturing_v180_dao.dart#L309-L342>)؛ ✔ [butchery_dialogs.dart:270](<../../lib/presentation/manufacturing_picpos/butchery_dialogs.dart#L270>) و[:416-425](<../../lib/presentation/manufacturing_picpos/butchery_dialogs.dart#L416-L425>) |
| **جرد وتسويات وجرد دوري** | `cost_price` | لا | (قارئ) [inventory_dao.dart:1147-1174](<../../lib/data/database/daos/inventory_dao.dart#L1147-L1174>)، [cycle_count_dao.dart:446](<../../lib/data/database/daos/cycle_count_dao.dart#L446>) |
| **تحويل (سطح المكتب وهاتف المستودع)** | `average_cost` للمصدر، ثم `cost_price` احتياطاً | لا (الوجهة يتحدّث متوسط مستودعها) | (قارئ) [inventory_transfers_dao.dart:137-140](<../../lib/data/database/daos/inventory_transfers_dao.dart#L137-L140>)، [wh_transfer_service.dart:251](<../../lib/services/api/m1_wh/wh_transfer_service.dart#L251>) |
| **سند إدخال وافتتاحي بالسند** | تكلفة يكتبها المستخدم، والخادم يتحقق منها | نعم، عبر `CostingMethodService.calculateCost` **مقرَّباً إلى 3 خانات** (خلافاً للشراء غير المقرَّب) | ✔ [inventory_service.dart:143-193](<../../lib/services/inventory_service.dart#L143-L193>)، ✔ [costing_method_service.dart:80](<../../lib/services/costing_method_service.dart#L80>)، ✔ [server_inventory_bond_guard.dart:8-11](<../../lib/services/api/server_inventory_bond_guard.dart#L8-L11>) |
| **رصيد افتتاحي من بطاقة الصنف أو Excel أو API** | `adjustStock(opening_stock)` بلا `unitCost`، أي `cost_price` المدخلة | لا | (قارئ) [add_product_dialog.dart:1277-1291](<../../lib/presentation/widgets/dialogs/add_product_dialog.dart#L1277-L1291>) |
| **سند الإخراج (bond-out)** | **`average_cost` للمستودع، ثم `cost_price` احتياطاً** | لا | ✔ [inventory_service.dart:389-391](<../../lib/services/inventory_service.dart#L389-L391>) |
| **قسيمة إخراج/تالف من هاتف المستودع** | **`average_cost` للمستودع، ثم `cost_price` احتياطاً** | لا | ✔ [wh_voucher_service.dart:97-102](<../../lib/services/api/m1_wh/wh_voucher_service.dart#L97-L102>) |
| **قسيمة إدخال من الهاتف** | `l.unitCost ?? cost_price`. السطر يُنشأ بلا تكلفة، فالنتيجة فعلياً `cost_price` | لا | ✔ [wh_voucher_service.dart:49-50](<../../lib/services/api/m1_wh/wh_voucher_service.dart#L49-L50>) و[:66-71](<../../lib/services/api/m1_wh/wh_voucher_service.dart#L66-L71>) |

**عن تطبيق الهاتف `mobile_warehouse`:** لا يرسل تكلفة إلا في فاتورة الشراء، والخادم يحرسها بـ`PurchaseCostPolicy`. القسائم والتحويلات والجرد والاستلام يحسب الخادم تكلفتها (قارئ: [wh_doc_store.dart:376](<../../lib/services/api/m1_wh/wh_doc_store.dart#L376>) «Never carries cost»). كذلك يتجاهل الخادم أي `unitCost` يصله في سند الإخراج ✔ [server_inventory_bond_guard.dart:5-7](<../../lib/services/api/server_inventory_bond_guard.dart#L5-L7>)، ويمرّ الطلب بـ`createIssueBond` نفسه (قارئ: [api_data_inventory_issue.dart:88](<../../lib/services/api/data/api_data_inventory_issue.dart#L88>)). **(استنتاج)** إذن إصلاح موضعين في الخادم يكفي، ولا يلزم تغيير في تطبيق الهاتف ولا في عقد الـAPI.

---

## 2) أين تُهمَل التكلفة أو تُحسب خطأً

### 2-1 DEFECT-028: الصادر بمتوسط المستودع ✔

**المثال، بحسابي اليدوي:** المستودع 1 فيه 50@60.000. شراء 10@70.000 ثم تحويل 5 إلى المستودع 2 ثم شراء 4@55.000 في المستودع 1.

| الخطوة | `cost_price` (المنشأة) | `average_cost` للمستودع 1 |
|---|---|---|
| بعد شراء 10@70 | 3700.000÷60 = 61.667 | 61.667 |
| بعد التحويل | بلا تغيّر (60 وحدة) | بلا تغيّر (55 وحدة) |
| بعد شراء 4@55 | (3700+220)÷64 = **61.250** | (3391.667+220)÷59 = **61.215** (61.214689…) |
| سند إخراج 1 | **المتوقع 61.250** | **الفعلي 61.215**، والفرق 0.035 للوحدة |

- **أثره في الأستاذ:** بعد الإخراج يصير حساب المخزون 3920.000 − 61.215 = **3858.785**، بينما الدفتر المساعد 63 × 61.250 = **3858.750**. الفرق 0.035 دائم، ويتكرر مع كل وحدة.
- **أثره في دفتر الحركات:** حركة `bond_out` تحمل 61.215، فأي `recalculateProductWAC` لاحق يُحسب على قيمة منحرفة.
- **تناقض الوثائق محسوم لصالح متن العيب:** الرقمان 61.2500 و61.2147 صحيحان. أما الرقمان 61.2434 و61.2069 في تعليق الاختبار ✔ [consistency_invariants_test.dart:778](<../../test/qa_e2e/consistency_invariants_test.dart#L778>) وفي صف الملخص فلا يوافقان الحساب. **(استنتاج)** إما أن البذرة كانت مختلفة يوم كُتب التعليق، وإما أن الرقمين نُقلا خطأً. يُصحَّح التعليق عند رفع `skip`.
- القسيمة من الهاتف ✔ [wh_voucher_service.dart:100](<../../lib/services/api/m1_wh/wh_voucher_service.dart#L100>) تحمل العيب نفسه. وهي تمرّ بـ`adjustStock(type: damage|adjustment)` فيُرحَّل القيد بالتكلفة المنحرفة نفسها ✔ [inventory_dao.dart:376-386](<../../lib/data/database/daos/inventory_dao.dart#L376-L386>).

### 2-2 التشفية: تكلفة يدوية للخارج وتكلفة لا تُحدَّث للنواتج ✔

- **خروج الذبيحة:** يُقيَّم بـ`carcass_total_cost / carcass_quantity` الذي يكتبه المستخدم في الحوار، وافتراضه `'0'`. القيد يدائن المخزون بالمبلغ نفسه ✔ [manufacturing_v180_dao.dart:316-325](<../../lib/data/database/daos/manufacturing_v180_dao.dart#L316-L325>) و[:596-601](<../../lib/data/database/daos/manufacturing_v180_dao.dart#L596-L601>).
  - **(استنتاج)** إن اختلف المكتوب عن `qty × cost_price` للذبيحة انحرف الأستاذ عن الدفتر المساعد بالفرق.
  - وإن تُرك صفراً خرجت الذبيحة بلا قيمة، وبقيت قيمتها عالقة في حساب المخزون.
- **دخول النواتج:** يمرّ بـ`adjustStock(butchery_in, unitCost)`، فيتحدّث `average_cost` للمستودع فقط. **لا `updateProductWAC` في الملف** ✔ [manufacturing_v180_dao.dart:334-342](<../../lib/data/database/daos/manufacturing_v180_dao.dart#L334-L342>).
  - **(استنتاج)** تبقى `cost_price` للنواتج صفراً أو قديمة، فيُباع الناتج بتكلفة 0 أو بتكلفة خاطئة.
  - هذه بالضبط الحالة التي من أجلها اقترحت المذكرة حارس `cost_price=0` ← متوسط المستودع. **الحارس علاج عَرَض، والعلاج الجذري تحديث المتوسط عند الترحيل** (§4، المرحلة C).
- **قيد التشفية:** يستعمل حساب `inventory` العام للطرفين ✔ [manufacturing_v180_dao.dart:577-601](<../../lib/data/database/daos/manufacturing_v180_dao.dart#L577-L601>).

### 2-3 مواضع تقيّد صفراً أو تتخطى القيد صامتة

- **`adjustStock` بتكلفة ≤ 0:** لا يُرحَّل قيد ولا يُكتب أي سجل ✔ [inventory_dao.dart:382](<../../lib/data/database/daos/inventory_dao.dart#L382>). هذا هو «القيد الصفري الصامت» للتالف والتسوية عند غياب التكلفة.
- **سقوط إلى 0:**
  - (قارئ) `l.unitCost ?? 0` في استلام التحويل والعجز [wh_transfer_service.dart:335](<../../lib/services/api/m1_wh/wh_transfer_service.dart#L335>) و[:402](<../../lib/services/api/m1_wh/wh_transfer_service.dart#L402>)، لكن التكلفة مجمَّدة عند الإرسال فعادةً لا تكون null.
  - (قارئ) الجرد بـ`?.costPrice ?? 0` في [cycle_count_dao.dart:446](<../../lib/data/database/daos/cycle_count_dao.dart#L446>) و[wh_count_desk.dart:64](<../../lib/services/api/m1_wh/wh_count_desk.dart#L64>).
- **عيب في السقوط الحالي للبيع:** `SaleCostResolver.purchaseAverageCost` يقسم على `SUM(quantity × quantity_in_base)` ✔ [sale_cost_resolver.dart:88-100](<../../lib/data/database/sale_cost_resolver.dart#L88-L100>)، بينما `quantity` مخزَّنة **بوحدة الأساس** أصلاً ✔ [purchases_repository_impl.dart:144-160](<../../lib/data/repositories/purchases_repository_impl.dart#L144-L160>) و[:946-950](<../../lib/data/repositories/purchases_repository_impl.dart#L946-L950>).
  - **(استنتاج قوي، يلزم اختبار)** مثال: كرتونتان من 12 بسعر 6.000 للكرتونة، فالمخزَّن 24 @ 0.500. يُحسب المتوسط 12.000 ÷ 288 = **0.042** بدل **0.500**.
  - يُصلَح قبل أن يعتمد عليه أي مسار جديد.
- **تكلفة الحركة تخالف تكلفة البند في البيع:** إن سقط البيع إلى متوسط الشراء (لأن `cost_price=0`)، فالبند يحمل ذلك المتوسط، بينما الحركة تُكتب بلا `unitCost` فتأخذ `cost_price` أي 0 ✔ [sales_mutations_dao.dart:451-460](<../../lib/data/database/daos/sales_mutations_dao.dart#L451-L460>). **(استنتاج)** دفتر الحركات يفترق عن الأستاذ في هذه الحالة الحدّية.
- **سعر البيع لا يُستعمل تكلفةً في أي مسار** ✔ [sale_cost_resolver.dart:65](<../../lib/data/database/sale_cost_resolver.dart#L65>) (والقارئ أكد غيابه في مسارات أخرى).
- **«آخر شراء»:** يظهر في تقدير BOM فقط (`estimated_cost`)، وفي اقتراح سعر فاتورة الشراء من الهاتف. كلاهما ليس تقييماً للمخزون (قارئ).

### 2-4 قيد تكلفة المبيعات يدائن المخزون العام

**الواقع:**
- **قيد البيع في العميل:** `_requireAccount('inventory')` ✔ [journal_entry_factory.dart:554-565](<../../lib/services/journal_entry_factory.dart#L554-L565>)، و[:782](<../../lib/services/journal_entry_factory.dart#L782>) للمرتجع.
- **قيد البيع في الخادم:** `getMappedAccountCode('inventory', …)` في البيع النقدي ✔ [accounting_autopost_cash_sale_dao.dart:427](<../../lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L427>)، والبيع الآجل ✔ [accounting_autopost_documents_dao.dart:217](<../../lib/data/database/daos/accounting_autopost_documents_dao.dart#L217>)، والمرتجع (قارئ: [accounting_autopost_sales_return_dao.dart:374-406](<../../lib/data/database/daos/accounting_autopost_sales_return_dao.dart#L374-L406>)).
- **الإقرار بالتأجيل:** «جانب المبيعات (COGS) ما زال على inventory/1136 حتى WP4/5» ✔ [account_purpose_registry.dart:203](<../../lib/data/database/account_purposes/account_purpose_registry.dart#L203>)، و(قارئ) [api_sales_post_support.dart:317-320](<../../lib/services/api/api_sales_post_support.dart#L317-L320>).
- **مسارات أخرى على الحساب العام 1136:**
  - مرتجع الشراء ✔ [accounting_autopost_purchase_return_dao.dart:226](<../../lib/data/database/daos/accounting_autopost_purchase_return_dao.dart#L226>). **عدم تناظر:** شراء الخام يُقيَّد مديناً على 1131 ومرتجعه دائناً على 1136.
  - التكلفة المحمّلة (قارئ).
  - التشفية ✔.
  - مكوّنات الوصفة المستهلكة عند البيع (قارئ: [manufacturing_dao.dart:1178](<../../lib/data/database/daos/manufacturing_dao.dart#L1178>)).
- **مسارات على حساب النوع (الصحيحة):** الشراء، وسندات الإدخال والإخراج، و`adjustStock` بما فيه قسائم الهاتف، والجرد، والتصنيع، والتحويل، والافتتاحي (قارئ، ومعه ✔ [inventory_service.dart:418-424](<../../lib/services/inventory_service.dart#L418-L424>) و[inventory_dao.dart:386](<../../lib/data/database/daos/inventory_dao.dart#L386>)).

**هل يخالف خرائط الحسابات؟ نعم.**
- **(استنتاج)** المجموع صحيح. لكن بيع صنف تام الصنع يدائن 1136 وقد قُيِّد شراؤه مديناً على 1134. فيتضخّم 1134 ويصير 1136 سالباً.
- تقرير المطابقة يجمع كل حسابات المخزون معاً (قارئ: [accounting_reports_dao.dart:1718-1735](<../../lib/data/database/daos/accounting_reports_dao.dart#L1718-L1735>))، فلا يكشف الانزياح بين الحسابات.

**الحساب الصحيح:**
- الدائن هو حساب المخزون **لنوع الصنف** عبر `inventoryPurposeForPosting(product.productType)` ثم `inventoryLegsFor(costByPurpose)`، كما في سند الإخراج تماماً ✔ [inventory_service.dart:418-424](<../../lib/services/inventory_service.dart#L418-L424>).
- الطرف المدين يبقى حساب `cogs` واحداً (5211)، فلا يوجد حساب تكلفة مبيعات لكل نوع (قارئ).
- هذا عيب مستقل عن DEFECT-028، ويستحق رقماً خاصاً في سجل العيوب. اقتراحي أن يُسجَّل بدرجة S3.

### 2-5 التحويلات: محايدة في الأستاذ

**(استنتاج من القارئ ومن الصيغة)** ساق الخروج وساق الدخول بالتكلفة نفسها، وللصنف نفسه، وعلى حساب النوع نفسه. فلا أثر في الأستاذ، ومجموعهما في دفتر الحركات صفر. أثرها الوحيد تشويه `average_cost` بين المستودعات، وهو معلوماتي. تبقى خارج RC1.

---

## 3) ما «المرونة» المقصودة؟ البدائل

### 3-1 فهمي للقرار (استنتاج)

«مرن» لا تعني اختيار طريقة تقييم مختلفة لكل حالة، لسببين:
1. IAS 2.25 يوجب صيغة واحدة للمخزون المتماثل، وIAS 8 يجعل تبديلها تغيير سياسة بأثر رجعي. والكود يقول هذا صراحة، وقد حذف «آخر شراء» لهذا السبب ✔ [costing_method_service.dart:14-28](<../../lib/services/costing_method_service.dart#L14-L28>).
2. القيود المرحَّلة لا تُمَسّ، والتبديل يكسر قابلية المقارنة.

فالمرونة المعقولة ثلاثة أشياء:
- **(أ)** ألّا يتوقف العمل ولا يُقيَّد صفر صامت حين تغيب التكلفة، وذلك بسقوط متدرّج مُعلَن المصدر.
- **(ب)** أن يختار المالك سلوك حالة الصفر: تحذير أو رفض أو سماح.
- **(ج)** أن يعرف المستخدم من أين جاءت التكلفة، عبر مصدرها في السجل أو في رد الـAPI.

### 3-2 البدائل

| البديل | الوصف | مع | ضد | المخطط |
|---|---|---|---|---|
| **أ. سياسة تقييم قابلة للإعداد** (متوسط مرجّح افتراضاً، آخر شراء، قياسية) | `costing_method` بقيم متعددة تقرؤها كل المسارات | مرونة ظاهرة | يخالف IAS 2.25 وقراراً سابقاً موثّقاً في الكود. «آخر شراء» يكتب `cost_price` بلا حركة مقابلة فينحرف الأستاذ. «القياسية» تحتاج عمود تكلفة قياسية وحسابات انحراف سعر وكمية وإعادة تقييم دورية. التبديل يستلزم إعادة بيان. والأثر على كل التقارير والمزامنة كبير | **يحتاج أعمدة** (`standard_cost` وحسابات انحراف)، **يؤجَّل لمخطط 201**؛ ولا أوصي به أصلاً |
| **ب. مصدر مركزي `InventoryCostResolver` بسقوط متدرّج + `zero_cost_policy`** | دالة واحدة تُرجع `(cost, source)` تمرّ بها كل الصوادر غير البيعية، والبيع يواصل `SaleCostResolver` بعد مواءمة السلسلة | يصلح DEFECT-028، ويُغلق القيد الصفري الصامت، ويوحّد ما هو موجود أصلاً (`SaleCostResolver` و`zero_cost_policy`)، ولا أثر رجعي | يغيّر قيمة السندات والقسائم اللاحقة بكسور، ويُبقي `average_cost` حارساً لحالة الصفر فقط | **بلا مخطط**: المفتاح موجود |
| **ج. متوسط لكل مستودع كمرجع للنظام كله** | `average_cost` يصير مصدر الحقيقة | يطابق سلوك السند الحالي | مشروع: إعادة كتابة البيع والجرد والتقارير، وحسابات مخزون لكل مستودع، وترحيل بيانات. والمذكرة السابقة رفضته | تغييرات واسعة، **201+** |
| **د. الإصلاح الموضعي الأدنى** (توصية المذكرة السابقة) | استبدال الشرط في موضعين: `cost_price` أولاً ثم `average_cost` | أصغر تغيير | يكرّر المنطق في موضعين وأكثر لاحقاً، ولا يعالج الصفر الصامت ولا عيب متوسط الشراء | بلا مخطط |

**الاختيار: ب.** هو د نفسه، لكن عبر نقطة واحدة قابلة للاختبار بدل نسخ الشرط.

### 3-3 تسلسل السقوط المقترح

`resolveOutbound(productId, warehouseId)` يجرّب بالترتيب:
1. `products.cost_price > 0` ⇒ `source = productWac`. هذا هو المتوسط المرجّح للمنشأة، والحالة الطبيعية لكل صنف مشترى.
2. `inventory_balances.average_cost > 0` لهذا المستودع ⇒ `source = warehouseAverage` **مع سجل تشخيصي**. هذه الحالة الشاذة: نواتج التشفية، وأصناف دخلت بقسيمة أو سند ثم صُفّرت تكلفتها.
3. `purchaseAverageCost` بعد إصلاح المقام ⇒ `source = purchaseAverage`.
4. لا شيء ⇒ يُطبَّق `zero_cost_policy` كما يلي.

| قيمة `zero_cost_policy` | السلوك |
|---|---|
| `block` | يُرمى `CostRequiredException` فيتراجع السند كله (`db.transaction`). الـAPI يرد 422 `cost_required`. |
| `warn` (الافتراض الحالي) | يُحفظ بتكلفة 0، ويُكتب `DiagnosticLogger.logZeroCostSale` أو نظير له للصادر، ويُعاد في رد الـAPI `warnings:['zero_cost']`. |
| `allow` | يُحفظ صامتاً، كما هو اليوم. |

لماذا لم أضع «آخر تكلفة شراء» في السلسلة؟
- **(استنتاج)** حين تكون `cost_price=0` ويوجد شراء بتكلفة موجبة، فالمتوسط الموزون للشراء أقرب إلى قيمة الأستاذ من آخر سعر.
- «آخر شراء» يُدخل بالضبط القياس الذي حُذف.
- ولا يوجد عمود له أصلاً، فإضافته تحتاج مخططاً أو استعلاماً جديداً.
- لو أراده المالك فهو سطر إضافي بعد البند 3، بلا مخطط.

### 3-4 حالات الحدود

| الحالة | السلوك المقترح |
|---|---|
| مخزون المنشأة صفر أو سالب، و`cost_price` موجبة | يبقى `cost_price`، فالمتوسط لا يُحسب من الرصيد عند الصادر. الصادر لا يغيّر المتوسط. حارس الكمية في السند يمنع الخروج تحت الصفر أصلاً ✔ [inventory_service.dart:379-384](<../../lib/services/inventory_service.dart#L379-L384>) |
| أول معاملة: صنف جديد بلا شراء وتكلفته 0 | السلسلة تنتهي بالسياسة. الرصيد الافتتاحي من البطاقة يأخذ `cost_price` المدخلة فقط (قارئ)، فيُستحسن تحذير الواجهة عند الرصيد الافتتاحي بتكلفة 0، خارج النطاق |
| منتج مركّب أو وصفة | تكلفة البيع تأتي من استهلاك المكوّنات (`CogsLine`)، والـresolver لا يُستعمل للصنف المركّب نفسه. سند إخراج لصنف تام الصنع يعامله كأي صنف: `cost_price` التي حدّثها أمر التصنيع |
| وحدات متعددة | `cost_price` لوحدة الأساس دائماً. المستدعي يمرّر الكمية الأساسية، وسند الإخراج يمرّر الأساسية أصلاً. الإصلاح المطلوب: `purchaseAverageCost` يقسم على `SUM(quantity)` |
| تكلفة بالعملة | الشراء يحوّل إلى المحلي قبل الـDAO (قارئ)، فـ`cost_price` محلية دائماً، والـresolver لا يتعامل مع عملة |
| التقريب إلى ثلاث خانات للدينار | **الوحدة تبقى غير مقرَّبة** كما يكتبها `updateProductWAC`، و**قيمة السطر تُقرَّب**: `FinancialUtils.round(qty × cost)`، ومجموع القيد = Σ الأسطر المقرَّبة. مثال: 7 × 61.214689 = 428.50282 ⇒ **428.503**، بينما تقريب الوحدة أولاً يعطي 7 × 61.215 = 428.505، أي خطأ 0.002. سند الإدخال يقرّب المتوسط ✔ [costing_method_service.dart:80](<../../lib/services/costing_method_service.dart#L80>) خلافاً للشراء. هذا تناقض صغير، والأفضل توحيده لاحقاً على عدم التقريب، وليس في RC1 |
| قيود قديمة مرحَّلة | **لا تُمَسّ.** السندات التاريخية تبقى بتكلفتها. الفرق المتراكم يظهر في `costBasisDivergence` (قارئ: [accounting_reports_dao.dart:1786-1788](<../../lib/data/database/daos/accounting_reports_dao.dart#L1786-L1788>)). إن أراد المحاسب تصفيته فبقيد تسوية يدوي واحد بتاريخ التطبيق، وليس بإعادة ترحيل |
| `recalculateProductWAC` بعد الإصلاح | الحركات الجديدة تحمل `cost_price`، فلا تلوّث. القديمة تبقى، وأثرها محدود بالفرق التاريخي |
| مزامنة سطح المكتب في وضع العميل | السند يُحسب محلياً ثم يُرسل بلا تكلفة ✔ [inventory_service.dart:459-474](<../../lib/services/inventory_service.dart#L459-L474>)، والخادم يعيد الحساب بالكود نفسه، والخادم هو المرجع. لا تغيير في الحمولة |

### 3-5 أثر البديل «ب»

- **القيود:** تتغير قيمة سندات الإخراج والقسائم **اللاحقة فقط**، بكسور في حالة المستودعات المتعددة. ولا أثر في حالة المستودع الواحد بلا تحويلات (استنتاج: المتوسطان متساويان حينها إلا في التكلفة المحمّلة والمرتجع).
- **التقارير:**
  - `costBasisDivergence` يتوقف عن النمو.
  - بطاقة ملخص المستودع ما زالت تضرب في `average_cost` (قارئ: [warehouse_locations_repository_impl.dart:52](<../../lib/data/repositories/warehouse_locations_repository_impl.dart#L52>)). تُترك للمرحلة D.
- **المزامنة:** لا عقد جديد. `inventory_balances.average_cost` تبقى تُزامَن معلوماتياً (قارئ: [inventory_balance_sync_strategy.dart:95](<../../lib/services/sync/strategies/inventory_balance_sync_strategy.dart#L95>)).
- **تطبيق المستودع:** لا تغيير. الخادم يحسب.
- **قواعد المشروع:** المتوسط المرجّح يبقى الطريقة الوحيدة. مرتجع البيع لا يمسّه، وهو اختبار انحدار. لا تعديل مخطط، ولا build_runner.

---

## 4) التوصية المحددة

**البديل «ب» على أربع مراحل.** المرحلة A وحدها تكفي لإغلاق DEFECT-028.

### المرحلة A (لـRC1، جلسة واحدة): الصادر عبر مُحلِّل واحد

**الملفات والدوال:**
1. **جديد:** `lib/data/database/inventory_cost_resolver.dart`. الاسم مقترح، ويوضع بجوار `sale_cost_resolver.dart` بالأسلوب نفسه (re-export) لتجنّب نمو `database.dart` (قيد حجم الملف ✔ [sale_cost_resolver.dart:4-7](<../../lib/data/database/sale_cost_resolver.dart#L4-L7>)).
   - `enum InventoryCostSource { productWac, warehouseAverage, purchaseAverage, none }`
   - `Future<ResolvedInventoryCost> resolveOutbound({required int productId, required int warehouseId})`، ويستعمل `SaleCostResolver.purchaseAverageCost` و`policy()`.
2. [sale_cost_resolver.dart:88-100](<../../lib/data/database/sale_cost_resolver.dart#L88-L100>): المقام يصير `SUM(i.quantity)` بدل `SUM(i.quantity * i.quantity_in_base)`. **قبل التعديل:** يُتحقق بالاختبار T5 أن كل مسارات الإدراج (المحلي والـAPI وتحويل أمر الشراء) تخزّن الكمية بوحدة الأساس.
3. [inventory_service.dart:389-391](<../../lib/services/inventory_service.dart#L389-L391>) `createIssueBond`: يستبدل الشرط بـ`resolveOutbound`، ويطبّق السياسة (`block` يرمي داخل المعاملة فيتراجع كل شيء)، ويقرّب قيمة السطر في `totalCost` و`costByPurpose`. ويصحّح التعليق [:319-321](<../../lib/services/inventory_service.dart#L319-L321>).
4. [wh_voucher_service.dart:100](<../../lib/services/api/m1_wh/wh_voucher_service.dart#L100>) `approve`: المُحلِّل نفسه. `block` يُترجم إلى `WhError('cost_required', 422, {'productId': …})`.
5. [server_inventory_bond_guard.dart:5-7](<../../lib/services/api/server_inventory_bond_guard.dart#L5-L7>): تصحيح التعليق، فالتكلفة صارت «تكلفة الصنف». وكذلك ترويسة [inventory_bond_out_route_test.dart:4-5](<../../test/integration/inventory_bond_out_route_test.dart#L4-L5>) و`consistency_invariants_test.dart:178-181`.

**الاختبارات التي تفشل أولاً، وأرقامها بثلاث خانات:**

| # | الاختبار | الإعداد | المتوقع | الحالي |
|---|---|---|---|---|
| T1 | رفع `skip` عن [consistency_invariants_test.dart:764](<../../test/qa_e2e/consistency_invariants_test.dart#L764>) وتصحيح الرقم في [:778](<../../test/qa_e2e/consistency_invariants_test.dart#L778>) | 50@60 ← شراء 10@70 ← تحويل 5 ← شراء 4@55 ← إخراج 1 | `unit_cost` = **61.250**، والقيد مدين الفروقات 61.250 ودائن حساب النوع 61.250. أستاذ المخزون = 63 × 61.250 = **3858.750** | 61.215، والأستاذ 3858.785 |
| T2 | قسيمة تالف من الهاتف (جديد في اختبارات `m1_wh`) | الإعداد نفسه، ثم قسيمة `damage` بكمية 2 تُعتمد | قيمة الحركة 61.250 والقيد **122.500** | 122.429 |
| T3 | حارس الصفر بمتوسط المستودع | صنف `cost_price=0`، و`adjustStock(type:'butchery_in', qty:8, unitCost:2.500)`، ثم إخراج 4 | `unit_cost` = **2.500**، والقيد **10.000**، والمصدر `warehouseAverage` و`cost_price` تبقى 0 | يمرّ اليوم، لأن المتوسط هو الأول. اختبار حماية |
| T4a | السياسة `block` | صنف بلا أي تكلفة، رصيد 5 بتكلفة 0، وإخراج 1 | رفض ⇒ لا سند ولا حركة ولا قيد، وعدد القيود ثابت | يُحفظ بلا قيد |
| T4b | السياسة `warn` (الافتراض) | كالسابق | سند وحركة بتكلفة 0، ولا قيد، وسجل تشخيصي واحد، و`warnings` في رد الـAPI | بلا سجل |
| T5 | `purchaseAverageCost` بوحدات متعددة | شراء كرتونتين (12 قطعة لكل كرتونة) بسعر 6.000، ثم `cost_price` تُصفَّر يدوياً | **0.500** | 0.042 |
| T6 | الثابت المحاسبي بعد سند الإخراج (يُضاف إلى T1) | | Σ أرصدة حسابات المخزون = Σ(`current_stock × cost_price`) بفارق < 0.001 | فرق 0.035 |
| T7 | لا يتوقف `inventory_bond_out_route_test` | الصنف بلا `cost_price` والمستودع متوسطه 10 ✔ [:24-26](<../../test/integration/inventory_bond_out_route_test.dart#L24-L26>) | يبقى 10، عبر المسار 2 من السلسلة. **(استنتاج)** الاختبار لن ينكسر، خلافاً لتخوّف المذكرة، بشرط أن يبقى `h.product` بتكلفة 0. يُتحقق منه عند التنفيذ | — |

وفي [consistency_invariants_test.dart:181](<../../test/qa_e2e/consistency_invariants_test.dart#L181>) يُحذف `'bond_out'` من الانحرافات المسموحة. بعدها يجب أن يقيس الفحص صفراً لسند الإخراج في البذور 23 و37 و59. هذا هو الدليل الحقيقي على الإصلاح.

**المخاطر:**
- **منخفضة:** القيمة الجديدة أصح، والتغيير في موضعين.
- **متوسطة:** إصلاح `purchaseAverageCost` يمسّ البيع حين تكون `cost_price=0`. إن خزّن أي مسار شراء الكمية بوحدة غير أساسية فسيظهر في T5. **لا يُدمج دون T5.**
- لا مسّ لـ`database.dart` ولا للمخطط.

### المرحلة B (بعد RC1، 1.5–2 جلسة): حساب المخزون الصحيح في تكلفة المبيعات

- **في العميل:** `JournalEntryFactory`، في البيع [:554-565](<../../lib/services/journal_entry_factory.dart#L554-L565>) والمرتجع [:782](<../../lib/services/journal_entry_factory.dart#L782>). يُجمَّع `cogsTotal` حسب `inventoryPurposeForPosting(productType)` ويُستعمل `inventoryLegsFor`. **يتطلب** أن تحمل الأسطر نوع الصنف أو `productId`.
- **في الخادم، وهو المرجع:** `accounting_autopost_cash_sale_dao.dart:427` و`accounting_autopost_documents_dao.dart:217` وdao مرتجع المبيعات، ومرتجع الشراء `accounting_autopost_purchase_return_dao.dart:226` بالمنطق نفسه الذي يستعمله الشراء (`purchaseInvoiceTypeLegs`). ثم مكوّنات الوصفة، والتكلفة المحمّلة، والتشفية.
- **اختبار يفشل أولاً:**
  - صنف `finished_goods` يُشترى 10@5.000، فيصير 1134 مديناً بـ50.000.
  - يُباع منه 4، فالمتوقع **1134 دائن 20.000 ورصيده 30.000، و1136 بلا حركة**.
  - الحالي: 1136 دائن 20.000 ورصيده −20.000، و1134 رصيده 50.000.
- **التاريخ:** لا إعادة ترحيل. يُقدَّم للمحاسب تقرير «رصيد كل حساب مخزون مقابل Σ(الكمية × التكلفة) لأصناف نوعه»، ليقرّر قيد إعادة تصنيف واحداً بتاريخ التطبيق (§6 س2).

### المرحلة C (جلسة واحدة): التشفية

- الذبيحة تخرج بالمتوسط عبر `resolveOutbound`، ويصير `carcass_total_cost` = الكمية × التكلفة المحلولة. والإدخال اليدوي يتحول إلى تحذير عند الاختلاف، أو يُلغى. هذا قرار واجهة.
- النواتج تستدعي `updateProductWAC(output, weight, cost/weight)` قبل `adjustStock`. وعكس الأمر يستدعي `reverseProductWAC`.
- القيد يستعمل حساب النوع.
- **اختبار يفشل أولاً:**
  - ذبيحة 1 بتكلفة 120.000 (`cost_price=120`)، وناتجان 10 كغ و5 كغ بتوزيع 80.000 و40.000.
  - المتوقع: `cost_price` للناتج الأول **8.000** وللثاني **8.000**، و`cost_price` للذبيحة لا تتغير.
  - الحالي: تكلفة النواتج 0، فيقع حارس المرحلة A على `average_cost`.

### المرحلة D (نصف جلسة): التحويلات والتقارير

- التحويل بـ`cost_price` عبر المُحلِّل.
- بطاقة ملخص المستودع بـ`cost_price`.
- توحيد تقريب سند الإدخال مع الشراء.

### هل يلزم مخطط؟

**لا، في كل المراحل.**
- السياسة في `settings.zero_cost_policy`، وهي موجودة ومبذورة (قارئ: [database_seeder.dart:174-179](<../../lib/data/database/database_seeder.dart#L174-L179>)).
- إن أراد المالك سياسة صفر مستقلة للصادر عن البيع، فمفتاح جديد `outbound_zero_cost_policy` في `settings` مع سقوط إلى `zero_cost_policy`، بلا مخطط أيضاً.
- **ما يحتاج مخطط 201 فقط** هو البديل «أ» (تكلفة قياسية أو عمود آخر شراء) أو «ج» (متوسط لكل مستودع)، ولا أوصي بأيٍّ منهما.

---

## 5) اختبارات انحدار مالية تحمي المتوسط المرجّح

**اختبارات قائمة تبقى خضراء.** مسارات القارئ لم أفتحها كلها.

| الاختبار | ما يحميه |
|---|---|
| [accounting_e2e_suite.dart:299-395](<../../test/integration/accounting_e2e_suite.dart#L299-L395>) | المزج من 8 إلى 10، وإعادة الضبط إلى 7.5 عند الصفر، والعكس من 15 إلى 10 |
| [sales_return_wac_gl_drift_test.dart](<../../test/integration/sales_return_wac_gl_drift_test.dart>) | مرتجع البيع لا يمسّ المتوسط |
| [inventory_costing_edge_test.dart:213](<../../test/unit/inventory_costing_edge_test.dart#L213>) | البيع لا يغيّر التكلفة |
| [inv_cost_b10_test.dart](<../../test/unit/inv_cost_b10_test.dart>)، [manufacturing_completion_wac_b01_test.dart](<../../test/unit/manufacturing_completion_wac_b01_test.dart>) | متوسط المستودع عند الوارد، ومتوسط ناتج التصنيع |
| [pur_bonus_deposit_test.dart:185-214](<../../test/qa_e2e/pur_bonus_deposit_test.dart#L185-L214>)، [purchase_return_cancel_test.dart](<../../test/integration/purchase_return_cancel_test.dart>)، [purchase_return_edit_test.dart](<../../test/integration/purchase_return_edit_test.dart>) | مرتجع الشراء يعكس المتوسط. **عنوان اختبار الهدية يقول «لا تتغير» ومتنه يثبت التغيّر**، فيُصحَّح العنوان (قارئ) |
| `server_sale_cost_test.dart` (15 حالة) و`j12_invariants_http_test.dart` J12.6 | الخادم يفرض التكلفة، وثابت تكلفة المبيعات مع المخزون |
| فحص الانحراف في `consistency_invariants_test.dart:170-199` | **بعد حذف `bond_out` من المسموح** |

**اختبارات جديدة مقترحة.** أرقامها من حسابي بصيغ الكود ✔ [inventory_dao.dart:669-805](<../../lib/data/database/daos/inventory_dao.dart#L669-L805>).

| # | الحالة | المتوقع |
|---|---|---|
| R1 | شراء 10@1.250 ثم 5@1.400 | `cost_price` = 19.500 ÷ 15 = **1.300** |
| R2 | ثم بيع 6 | `cost_price` تبقى **1.300**، وتكلفة المبيعات **7.800**، والباقي 9 بقيمة 11.700 |
| R3 | ثم مرتجع بيع 2 بلقطة 1.300 | المتوسط **1.300** بلا تغيّر، والرصيد 11، والقيمة 14.300 |
| R4 | ثم مرتجع شراء 5@1.400 (من 11) | (14.300 − 7.000) ÷ 6 = **1.217** (1.21667، يثبّت السلوك الحالي إلى أن يجيب المحاسب §6 س3) والقيمة 7.300 |
| R5 | مخزون 0 ثم شراء 3@2.000 | **2.000** |
| R6 | رصيد −2 بتكلفة 1.300 ثم شراء 5@1.500 | (−2.600 + 7.500) ÷ 3 = **1.633** (1.63333)، وتسوية التغطية 2 × 0.200 = **0.400** |
| R7 | وحدات: كرتونة من 12، شراء 2 كرتونة بسعر 6.000، ثم بيع كرتونة | `cost_price` = **0.500**، وتكلفة المبيعات 12 × 0.500 = **6.000** |
| R8 | صادر غير بيعي (سند أو قسيمة أو جرد) | لا يغيّر `cost_price` أبداً |
| R9 | تقريب القيد: إخراج 7 بتكلفة 61.214689 | قيمة القيد **428.503**، والقيد متوازن |
| R10 | خاصية على البذور 23/37/59 بعد كل مرحلة | Σ حسابات المخزون = Σ(`current_stock × cost_price`) بفارق < 0.001، و`costBasisDivergence` لا يزيد بأي سند إخراج جديد |
| R11 | بعد المرحلة B | لكل نوع صنف: رصيد حسابه = Σ(الكمية × التكلفة) لأصناف نوعه |

---

## 6) أسئلة قليلة للمالك والمحاسب

1. **المالك:** عند صرف صنف لا تُعرف تكلفته إطلاقاً بسند إخراج أو تالف، هل نتبع إعداد البيع نفسه `zero_cost_policy` (الافتراض «تحذير ويُحفظ بصفر»)، أم نرفض الصرف دائماً؟ **أوصي باتباع الإعداد نفسه**، لأن التالف يجب ألا يتعطّل، والتحذير يُسجَّل.
2. **المحاسب:** بعد تصحيح حساب المخزون في قيد تكلفة المبيعات، هل يريد قيد إعادة تصنيف واحداً بين 1136 و1131 و1134 بتاريخ التطبيق، استناداً إلى تقرير المطابقة لكل نوع؟ أم يكتفي بالتصحيح للمستقبل؟ والسؤال نفسه لفرق DEFECT-028 التاريخي الصغير.
3. **المحاسب:** مرتجع الشراء اليوم يُخرج البضاعة **بتكلفة شرائها الأصلية** ويعيد حساب المتوسط، فيحافظ على القيمة. هل يقرّ ذلك؟ البديل أن يُخرجها **بالمتوسط الجاري** دون تغييره، ويُقيَّد الفرق عن دائنية المورد في حساب فروق أسعار. **أوصي بالإبقاء**، وأذكره لأن الطلب افترض العكس.

---

## حالة التنفيذ (محدَّثة 2026-11-21)

### المرحلة A — منفَّذة (DEFECT-028)
المُحلِّل `CostBasisResolver` للصادر غير البيعي (سند الإخراج وقسيمة الإخراج/التالف) — انظر سجل العيوب.

### المرحلة B — منفَّذة (DEFECT-096): تكلفة المبيعات ومرتجع الشراء بحساب النوع
- **القاعدة:** كل صنف يُقيَّد على حساب مخزون نوعه عبر `inventoryPurposeForPosting(productType)` (خام 1131 · تغليف 1132 · نصف مصنّع 1139 · تام 1134 · بضاعة/مجهول 1136)، والطرف المقابل يبقى COGS (5211) بالمجموع. الثابت **R11**: رصيد كل حساب مخزون = Σ(الكمية × التكلفة) لأصناف نوعه.
- **الأدوات المشتركة:** [inventory_account_resolver.dart](<../../lib/data/database/account_purposes/inventory_account_resolver.dart>): `saleCogsByPurpose` و`costByInventoryPurpose` و`cogsInventoryAmounts` و`cogsJournalLines` و`splitAmountByProductTypes`؛ كل مبلغ لكل حساب مقرَّب لثلاث خانات ومدين/دائن COGS = Σ المقرَّب (متوازن بالبناء).
- **الخادم:** بيع نقدي `accounting_autopost_cash_sale_dao` وآجل `accounting_autopost_documents_dao` (يشمل إعادة الترحيل عند التعديل/الإلغاء لأنها تمرّ بالدوال نفسها)، مرتجع البيع `accounting_autopost_sales_return_dao` (مدخل جديد `cogsByPurpose`؛ سقوط على نوع أسطر الفاتورة ثم `inventory`)، تلف المرتجع `postSalesReturnDamagedJournal`، استهلاك مكوّنات الوصفة وعكسه `manufacturing_dao` (CogsLine بحساب نوع الخامة)، مرتجع الشراء `accounting_autopost_purchase_return_dao` (مدخل `returnedAmountByProduct`؛ حساب المشتريات المخصَّص للفاتورة J1b يبقى كما هو).
- **العميل:** `JournalEntryFactory` (بيع، ومرتجع بمدخل اختياري `cogsCostByProduct`).
- **الاختبارات (تفشل أولاً):** [cogs_by_inventory_type_test.dart](<../../test/integration/cogs_by_inventory_type_test.dart>) — خام 13.000/تام 20.500/بضاعة 13.500/مختلط 47.000، مرتجع بيع 20.250، إلغاء، تعديل، مرتجع شراء 6.500/10.250/4.500، وR11 عبر شراء←إنتاج←بيع←مرتجع. شُغّل على HEAD في شجرة منفصلة: **7 من 9 فشلت** (الحالي = 1136 للكل)، وبعد الإصلاح 9/9. اختبارات قائمة تثبّت 1136 عُدِّلت بتعليق القرار: `wp3b_account_purposes_test` (قُلب اختبار «SALES SIDE»)، `posting_patch_regression_test`، `recipe_return_leftovers_test` (تُجمَع حسابات المخزون تحت «inv» لأنها تقيس الإجمالي).
- **لا إعادة ترحيل تاريخي:** القيود المرحَّلة لا تُعدَّل؛ التصحيح للمستقبل، والتاريخ عبر أداة النقل أدناه.

### أداة إعادة التصنيف (قرار المحاسب) — منفَّذة، اختيارية، لا تعمل تلقائياً
[inventory_reclassification.dart](<../../lib/data/database/inventory_reclassification.dart>): `previewInventoryReclassification()` (قراءة فقط: لكل حساب مخزون الرصيد مقابل قيمة نوعه بالتكلفة المتوسطة الحالية والحركة المقترحة، والحساب العام 1136 الطرف المقابل فلا يتغير المجموع، و`residualDrift` يُظهر ما لا تعالجه الأداة) ثم `postInventoryReclassification(confirmed, previewToken)`: قيد واحد بتاريخ **اليوم**، يُرفض إن كان اليوم في فترة مقفلة أو تغيّرت الأرقام منذ المعاينة أو دون تأكيد صريح أو دون الصلاحية، وسجل نشاط `inventory_reclassification`.
- **الصلاحية:** `inventory_reclassify` (فئة `accounting`) — مدير النظام والمدير المالي افتراضياً (`role_grant_matrix` + بذرة السيدر)، لا المحاسب. للقواعد القائمة: زر «منح الصلاحيات الافتراضية» (المصفوفة) لـ«مدير مالي»؛ «مدير النظام» تأخذه من مزامنة الصلاحيات.
- **المسار:** `POST /api/accounting/inventory-reclassification/preview` و`/confirm` (محروسان بالصلاحية).
- **الاختبار:** [inventory_reclassification_test.dart](<../../test/integration/inventory_reclassification_test.dart>) (معاينة −13.000/−20.500/+33.500، الرفض، الترحيل، فترة مقفلة).
- **غير منفَّذ:** شاشة في إعدادات المحاسبة (كلفتها ليست زهيدة: تحتاج شاشة وحوار تأكيد وترجمة ومزوِّد حالة) — يبقى استعمال المسار فقط حتى تُطلب الشاشة.

### ما شُغّل تحت بوابة picpos (2026-11-21)
- أخضر: cogs_by_inventory_type (9) · inventory_reclassification (4) · wp3b (30) · posting_patch_regression (15) · recipe_return_leftovers (10) · test/integration كاملة · test/scenarios كاملة · test/structural كاملة (928، تشمل file_size_ratchet وno_manual_broadcast) · permission_enforcement_coverage · api_handler_perm_gate_grep · role_grant_matrix · role_grant_matrix_seeder_agreement · synthetic_db small (INV-11 PASS) · dart analyze lib (ملاحظتان معروفتان).
- test/qa_e2e الكاملة: 12 فشلاً كلها في اختبارَي الوصفة المذكورين (توقّعا 1136 للخامات) وعُدِّلا وأُعيد تشغيلهما أخضرين؛ بقية الملفات في المجلد خضراء. **لم تُشغَّل** test/unit كاملة (اقتصر على 4 ملفات منها) ولا test/audit_repro ولا phase* ولا PG http_e2e في هذه الجولة بسبب احتكار قفل flutter.

### المرحلة C — منفَّذة (2026-11-21): التشفية وتكلفة الجرد
- **التشفية** ([butchery_costing.dart](<../../lib/data/database/butchery_costing.dart>) + [manufacturing_v180_dao.dart](<../../lib/data/database/daos/manufacturing_v180_dao.dart>) `postButcheryOrder`/`reverseButcheryOrder`):
  - تكلفة الذبيحة = `CostBasisResolver.resolveOutbound` (cost_price ← متوسط المستودع ← متوسط الشراء) × الكمية، مقرَّبة لثلاث خانات، وتُكتب في `carcass_total_cost` عند الترحيل. **ما كتبه المستخدم لا يُعتمد إلا حين لا تُعرف تكلفة إطلاقاً** (وإن اختلف عن المحلول يُسجَّل `BUTCHERY-COST` ويُهمَل). لا تكلفة معروفة ولا مدخلة ⇒ `zero_cost_policy`: `block` يرمي `OutboundCostRequiredException` فيتراجع الترحيل (الأمر يبقى مسودة)، `warn` يسجّل `ZERO-COST` ويُرحَّل بصفر بلا قيد، `allow` صامت.
  - التوزيع على النواتج لم يتغيّر (`_allocateButcheryCost`: بالوزن أو بقيمة البيع مع الثانويات)؛ أُضيف تقريب كل ناتج لثلاث خانات وإلحاق الباقي بأكبر ناتج كي يساوي Σ النواتج + الهالك تكلفة الذبيحة تماماً (`roundAllocationsTo`). الهالك = تكلفة الذبيحة × وزن الهالك/وزن الذبيحة، ويُقيَّد على عجز المخزون كما كان.
  - كل ناتج يمرّ بـ`updateProductWAC(weight, cost/weight)` **قبل** `adjustStock` (كالشراء والتصنيع)؛ والعكس بـ`reverseProductWAC` قبل خفض الرصيد.
  - القيد: دائن مخزون نوع الذبيحة، مدين مخزون نوع كل ناتج (`inventoryPurposeForProductId` ← `inventoryPurposeForPosting`)، مدين `inventory_shrinkage` للهالك؛ وعكس القيد بالمثل من القيم المخزّنة. متوازن بالبناء.
- **الجرد (زيادة)** ([inventory_surplus_costing.dart](<../../lib/data/database/inventory_surplus_costing.dart>) `costSurplusAndBlendWac`): `finalizeCycleCountTask(taskId, {surplusUnitCosts})` و`finalizeAudit(auditId, {surplusUnitCosts})` (كلاهما بمعامل اختياري `productId ← تكلفة وحدة`). التكلفة من المستخدم إن وُجدت، وإلا `CostBasisResolver.resolveForIssue` فتحكمها `zero_cost_policy` (الحارس لا يُتجاوز: زيادة بلا أي تكلفة تحت `block` تتراجع)، ثم `updateProductWAC` قبل رفع الرصيد؛ القيد والحركة بتلك التكلفة. العجز لم يتغيّر (بـ`cost_price`).
- **الاختبارات** [butchery_costing_phase_c_test.dart](<../../test/integration/butchery_costing_phase_c_test.dart>) (17): ذبيحة 120.000 ⇒ 80.000/40.000 وcost_price 8.000 وقيد 1131/1134/1136؛ هالك 30.000 (6.000/وحدة)؛ بقيمة البيع 11.250/5.000؛ مزج 10@5.000 + 10@8.000 = 6.500؛ مخزون سالب؛ العكس؛ R11 بعد دورة (شراء ← أمران ← عكس)؛ بلا تكلفة تحت block/warn/allow ومع تكلفة مدخلة؛ جرد بتكلفة 8.000 ⇒ 6.500 وقيد 80.000 (دوري وكامل)؛ متوسط شراء 4.000 ⇒ 2.000؛ block/warn للزيادة بلا تكلفة. ثابت اصطناعي `INV-12` في `tool/synthetic_db/sd_invariants.dart`.
- **لا مسار خادم/هاتف للتشفية** (بحث في `lib/services/api` و`m1_wh`: لا شيء سوى جداول المزامنة). مسار الهاتف الوحيد للجرد هو `WhCountService.approve` ← `finalizeCycleCountTask` بلا تكلفة مدخلة (يمرّ بالمُحلِّل).
- **لم يُنفَّذ:** واجهة إدخال تكلفة وحدة لزيادات الجرد وتسمية حقل «التكلفة الكلية» في حوار التشفية (يبقى 0 ⇒ تلقائي)؛ وإثبات «يفشل أولاً» على HEAD (تعذّر بناء native assets في شجرة منفصلة).

### المتبقي
- **المرحلة D:** التحويلات وبطاقة ملخص المستودع وتوحيد تقريب سند الإدخال؛ والتكلفة المحمّلة `landed_cost_dao` (ما زالت على `inventory` بمبلغ إجمالي)؛ و`JournalEntryFactory.generatePurchaseAccountingEntry` (يقيّد كل المشتريات على `inventory`؛ لا مستدعي له في `lib/` سوى الاختبارات، انظر DEFECT-101).

---
## ملحق: حدود هذا التحليل

- لم أشغّل أي اختبار. كل «الحالي» في الجداول هو حسابي من قراءة الصيغ، وليس ناتج تشغيل.
- لم أفتح بنفسي مواضع (قارئ): `purchase_update_dao` و`purchase_void_dao` و`landed_cost_dao` و`manufacturing_dao` و`cycle_count_dao` و`wh_transfer_service` ومسارات الخادم لمرتجع المبيعات، وتقرير المطابقة.
- عيب مقام `purchaseAverageCost` استنتاج قوي من تعليق صريح ✔ [purchases_repository_impl.dart:946-950](<../../lib/data/repositories/purchases_repository_impl.dart#L946-L950>)، لكن لم أتحقق من كل مسارات إدراج سطور الشراء (API وتحويل أمر الشراء). T5 يحسمه.
- ظن القارئ أن الوحدة التي معاملها أقل من 1 لا تُقسَم في [purchases_repository_impl.dart:145](<../../lib/data/repositories/purchases_repository_impl.dart#L145>) (`quantityInBase > 1`). لم أتتبعه، وهو خارج النطاق، ويستحق فحصاً منفصلاً.
