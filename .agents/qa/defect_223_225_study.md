# دراسة DEFECT-223 وDEFECT-225 (تصميم وتحليل، قراءة فقط)

المنفِّذ: Avalon. المرجع: الالتزام `245216a0` (دفعة ب-4). لم يُعدَّل أي ملف سوى هذه الوثيقة، ولم يُشغَّل أي اختبار أو بناء.

## 0. الخلاصة التنفيذية
- **`legacy_sale`:** مسار ميت. كاتبه الوحيد `legacyCreateSalesInvoice` بلا أي مستدعٍ ([sales_mutations_dao.dart:707-744](<lib/data/database/daos/sales_mutations_dao.dart#L707-L744>)). لا يُنتج فجوة جديدة. أما الصفوف القديمة، إن وُجدت، فهي بيع بلا قيد إطلاقاً. **الإصلاح:** حذف الدالة، وتقييم النوع في المطابقة.
- **`sale_finished_refund`:** مسار حيّ، وليس مرتجع مبيعات. هو ردّ الخصم الزائد في البيع بسياسة `prefer_finished_stock` ([manufacturing_dao.dart:1224-1259](<lib/data/database/daos/manufacturing_dao.dart#L1224-L1259>)). غياب قيدٍ له صحيح بذاته. **لكن توجد فجوة فعلية في الأستاذ** بقيمة `F × c` (F الكمية التي خرجت فعلاً من المخزون التام، وc تكلفته) في كل بيع هجين جزئي بتكلفة موجبة، لأن قيد البيع يُسقط تكلفة السطر التام كلها متى استُهلكت خامات له ([journal_entry_factory.dart:349-354](<lib/services/journal_entry_factory.dart#L349-L354>)، [inventory_account_resolver.dart:139-141](<lib/data/database/account_purposes/inventory_account_resolver.dart#L139-L141>)). المرتجع والإلغاء يعيدان `Q` من التام بدل `F`، فتنشأ كمية تامة وهمية وتكبر الفجوة. لا يغطي أي اختبار هذه السياسة.
- **`backfillStockMovementUnitCost`:** ليس «مرة واحدة» عملياً. يعمل عند كل فتح للقاعدة على SQLite إلى أن تخلو القاعدة من أي حركة صفرية لمنتج موجود، ويرفع حتى حركات حديثة بتكلفة لحظة الإقلاع، بلا قيد وبلا أثر تدقيق ([database_startup_data_repairs.dart:87-127](<lib/data/database/database_startup_data_repairs.dart#L87-L127>)). يُنتج فجوة في `movementVsGlDeltaMinor` وحدها. **التوصية:** إيقافه، لا قيد تسوية آلي. وله شقيق غير مسجَّل أخطر، `backfillSalesItemCostPriceOnce`، تدخل لقطته قيود المرتجع.
- **ح-5:** القياس جاهز ولا شيء يمنع اليوم. لا يجوز وصل حارس إقفال بـ`isBalanced` قبل جعل كل الأنواع قابلة للقياس وتسوية التاريخي بمستند معتمد، وإلا صار القفل دائماً.
- **التقدير:** ≈2.85–5.25 جلسة (بالإصلاح المؤقت للهجين) أو ≈3.85–7.75 (بالكامل). لا يلزم أن يسبقا (ج). يجب أن يسبقا حارس الإقفال، والإيقاف والحذف يسبقان التوليد.

## 1. DEFECT-223: `sale_finished_refund` و`legacy_sale`

### 1.1 `legacy_sale`: مسار ميت، ولا فجوة منه اليوم
- **الكاتب الوحيد:** `legacyCreateSalesInvoice` في [sales_mutations_dao.dart:707-744](<lib/data/database/daos/sales_mutations_dao.dart#L707-L744>)، يستدعي `adjustStock(type: 'legacy_sale')` في السطر 735 ولا يرحّل أي قيد (لا إيراد ولا تكلفة). تصحيح لنص السجل: اسم الدالة `legacyCreateSalesInvoice` وليس `insertSalesInvoiceLegacy` ([defects_register.md:1363](<.agents/qa/defects_register.md#L1363>)، [rounding_fix_b4_report.md:40](<.agents/qa/rounding_fix_b4_report.md#L40>)).
- **هل هو حيّ؟ لا.** بحثت عن `legacyCreateSalesInvoice` في كل ملفات `*.dart` في المستودع (`lib/` و`server/` و`test/` و`mobile_pos/`) فلم أجد إلا تعريفها وذكراً في تعليق في [sales_dao.dart:989](<lib/data/database/daos/sales_dao.dart#L989>)، ولا مستدعي لها. ولا يظهر `legacy_sale` في أي ترحيل (migration) أو SQL. أما `legacy_sale_missing_shift` في [pos_holds_store.dart:403](<mobile_pos/lib/store/pos_holds_store.dart#L403>) فهو شيء آخر لا علاقة له بنوع الحركة.
- **أثرها اليوم:** لا تُكتب صفوف جديدة. وصفوفها القديمة، إن وُجدت في قاعدة عميل، يكون أثرها الفعلي: مخزون نقص بلا قيد تكلفة ولا قيد إيراد، أي فجوة حقيقية بقيمة `Σ qty × unit_cost` لتلك الصفوف. ولا أعرف هل توجد صفوف كهذه في قواعد حقيقية **[لم أتحقق]**. ظهورها في `outboundTypes` في [inventory_dao.dart:303-309](<lib/data/database/daos/inventory_dao.dart#L303-L309>) يجعلها تستهلك الدُّفعات فقط.
- **الإصلاح الأصغر الآمن:** حذف `legacyCreateSalesInvoice` وتنظيف الإشارة إليها في `outboundTypes` وفي التعليق. تبقى `legacy_sale` في المطابقة «غير قابلة للقياس» كما هي ([stock_movement_types.dart:45-47](<lib/core/constants/stock_movement_types.dart#L45-L47>)) لأن صفوفاً قديمة قد تكون موجودة. أضيف لها استعلاماً تشخيصياً واحداً (عدد وقيمة) في قاعدة العميل، فإن وُجدت صفوف عولجت بقيد تسوية يعتمده المحاسب (السؤال س2). لا أثر على WAC: الحركة صادرة، والصادر لا يغيّر `average_cost` ([inventory_dao.dart:589](<lib/data/database/daos/inventory_dao.dart#L589>)).

### 1.2 `sale_finished_refund`: مسار حيّ، وفيه فجوة فعلية في الأستاذ، لكن سببها ليس الحركة نفسها
**ملاحظة على السياق:** هذه الحركة **ليست مرتجع مبيعات**، ولا يغطيها `generateReturnAccountingEntry` ولا `autoPostSalesReturn`. هي «ردّ الخصم الزائد» من المنتج التام عند البيع بقائمة مكوّنات سياستها `prefer_finished_stock`.

- **الكاتب:** `applyAutoDepleteForSale` في [manufacturing_dao.dart:1224-1259](<lib/data/database/daos/manufacturing_dao.dart#L1224-L1259>). مسار البيع العادي يخصم **كامل** الكمية Q من المنتج التام بحركة `sale` ([sales_mutations_dao.dart:461-471](<lib/data/database/daos/sales_mutations_dao.dart#L461-L471>)؛ مع هذه السياسة لا تُستثنى من الخصم، لأن `isRecipeComponentsOnly` يقتصر على `always_auto_deplete` في [accounting_autopost_cash_sale_dao.dart:494-503](<lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L494-L503>)). ثم يحسب التام المتوفر قبل البيع F، ويردّ الفائض A = Q − F بحركة `+A` من نوع `sale_finished_refund` بتكلفة `product.costPrice` ([inventory_dao.dart:276](<lib/data/database/daos/inventory_dao.dart#L276>))، ويستهلك خامات بقدر A بحركات `sale_auto_deplete` ([manufacturing_dao.dart:1271-1289](<lib/data/database/daos/manufacturing_dao.dart#L1271-L1289>)).
- **هل هو حيّ؟ نعم.** هناك أربعة مستدعين موصولون: منسّق البيع في [sales_transaction_orchestrator.dart:409](<lib/data/repositories/sales_transaction_orchestrator.dart#L409>)، وخادم الفرع في [api_sales_post_support.dart:347](<lib/services/api/api_sales_post_support.dart#L347>)، ومسار الاستبدال في [api_sales_handler.dart:1149](<lib/services/api/api_sales_handler.dart#L1149>)، وتحويل أمر البيع في [sales_orders_dao.dart:518](<lib/data/database/daos/sales_orders_dao.dart#L518>). والسياسة يختارها المستخدم من شاشة قائمة المكوّنات ([bom_tab.dart:1049-1051](<lib/presentation/screens/widgets/manufacturing/bom_tab.dart#L1049-L1051>)). وهي القيمة الافتراضية في الجدول ([manufacturing_assets_tables.dart:29](<lib/data/database/tables/manufacturing_assets_tables.dart#L29>)) وفي `createBom` ([manufacturing_dao.dart:89](<lib/data/database/daos/manufacturing_dao.dart#L89>))، أما الشاشة فافتراضيها `always_auto_deplete` ([bom_tab.dart:352](<lib/presentation/screens/widgets/manufacturing/bom_tab.dart#L352>)). **لا يغطي أي اختبار** `prefer_finished_stock`: البحث في `test/` لم يُرجع شيئاً.
- **لماذا لا قيد لها؟** نوعها خارج `adjustmentAccountedTypes` ([inventory_dao.dart:385-387](<lib/data/database/daos/inventory_dao.dart#L385-L387>)). وهذا **صحيح من حيث المبدأ**: هي نصف تصحيح داخلي لحركة `sale` في العملية نفسها، وليست حدثاً اقتصادياً مستقلاً. صافي كمية التام `−Q + A = −F` هو ما خرج فعلاً.
- **الفجوة الحقيقية في قيد البيع:** حين يستهلك البيع خامات لسطر ما، يُضاف السطر إلى `coveredSaleItemIds` ([manufacturing_dao.dart:1321-1323](<lib/data/database/daos/manufacturing_dao.dart#L1321-L1323>)). عندها يتخطى مصنع القيود تكلفة السطر التام **كلها** ([journal_entry_factory.dart:349-354](<lib/services/journal_entry_factory.dart#L349-L354>)). وكذلك يفعل مسار الخادم/الترحيل المؤجَّل `saleCogsByPurpose` الذي يستبعد أي سطر له صف استهلاك ([inventory_account_resolver.dart:134-145](<lib/data/database/account_purposes/inventory_account_resolver.dart#L134-L145>)). هذا صحيح لـ`always_auto_deplete` لأن التام لم يُخصم أصلاً. أما في الحالة الهجينة فالتام **خرج فعلاً بكمية F** ولا يُرحَّل `F × c` في أي قيد. النتيجة: المخزون في الأستاذ أعلى من الحقيقة بـ`F × c`، وتكلفة المبيعات أقل منها بالمبلغ نفسه.
- **مثال عددي (قراءة لا قياس):** منتج تام تكلفته c = 10، وفي المستودع 3 وحدات، والبيع 5 وحدات بسياسة `prefer_finished_stock`. إذن F = 3 وA = 2.
  - **الحركات:** `sale −5×10 = −50` (مقيَّمة)، و`sale_finished_refund +2×10 = +20` (غير قابلة للقياس)، و`sale_auto_deplete −2×(تكلفة الخامات)`.
  - **القيد:** تكلفة المبيعات = تكلفة خامات وحدتين فقط، وساق المنتج التام صفر.
  - **الفجوة:** 30 = F × c. تظهر في `delta`، لأن `current_stock × cost_price` نقص 30 ولم يتحرك الأستاذ ([accounting_reports_dao.dart:1729-1734](<lib/data/database/daos/accounting_reports_dao.dart#L1729-L1734>)). ولو صُنِّفت الحركة «مقيَّمة» لظهرت الفجوة نفسها في `movementVsGlDeltaMinor`: الدفتر −30 مقابل الأستاذ 0.
  - **لا فجوة في هذه الحالات:** F = 0 (كل الكمية من الخامات: `−50 + 50 = 0` والقيد للخامات فقط)، أو A = 0 (السطر غير مغطّى فتُرحَّل `Q × c` كاملة، [manufacturing_dao.dart:1271](<lib/data/database/daos/manufacturing_dao.dart#L1271>))، أو c = 0 (التام بلا تكلفة، وهي الحالة الشائعة بحسب [journal_entry_factory.dart:382-386](<lib/services/journal_entry_factory.dart#L382-L386>)).
- **سيناريو المرتجع الكامل لهذا البيع** (المثال المطلوب، لكن على الحالة الهجينة)، من قراءة الكود:
  - **مسار المرتجع:** `returns_repository_impl` يعيد التام بكامل الكمية `+Q` بحركة `return` بتكلفة السطر ([returns_repository_impl.dart:405-426](<lib/data/repositories/returns_repository_impl.dart#L405-L426>))، لأن السطر ليس من `componentsOnly`. ويعيد الخامات بنسبة 1.0 عبر `reverseSaleConsumption`. أما عكس التكلفة في الأستاذ فيأخذ الخامات فقط، لأن السطر `covered` ([returns_repository_impl.dart:447-456](<lib/data/repositories/returns_repository_impl.dart#L447-L456>)).
  - **النتيجة:** مخزون تام وهمي بكمية A، فالتام عاد Q بينما خرج منه F فقط، والخامات عادت أيضاً. وتكبر فجوة الأستاذ بـ`Q × c`، أي `5×10 = 50` إضافية في المثال.
  - **الإلغاء:** يفعل الشيء نفسه، إذ يعيد `+Q` بـ`void_reversal` ثم الخامات ([sales_actions_dao.dart:212-269](<lib/data/database/daos/sales_actions_dao.dart#L212-L269>)).
  - إذن **لا يوجد قيد مرتجع يغطي `sale_finished_refund`**، ولا يحتاج إليه: المشكلة أن البيع والمرتجع والإلغاء لا يعرفون الانقسام F/A أصلاً.
- **آثار جانبية لـ`sale_finished_refund`:**
  - (أ) لا تعيد الدُّفعات، فهي ليست في `inboundTypes` ([inventory_dao.dart:310-314](<lib/data/database/daos/inventory_dao.dart#L310-L314>))، بينما استهلكت `sale` دُفعات Q كاملة.
  - (ب) تعيد مزج `average_cost` للمستودع بـ`product.costPrice`، لأنها ليست من الأنواع التي تُبقي المتوسط ([inventory_dao.dart:248-252](<lib/data/database/daos/inventory_dao.dart#L248-L252>) و[inventory_dao.dart:599-625](<lib/data/database/daos/inventory_dao.dart#L599-L625>)). يحدث انجراف صغير فقط إذا اختلف المتوسط عن `costPrice`.
  - (ج) F يُحسب من `product.currentStock` على مستوى كل المستودعات لا مستودع البيع ([manufacturing_dao.dart:1239](<lib/data/database/daos/manufacturing_dao.dart#L1239>)).

### 1.3 الإصلاح الأصغر الآمن لـ`sale_finished_refund` (توصية)
**الخيار المفضّل: «صافي التام في حركة واحدة، وتكلفته في القيد».**
1. **منع الخصم الزائد بدل ردّه.** في `createSalesInvoice` يُخصم من التام `min(Q, المتوفر)` لسطور `prefer_finished_stock` فقط، ويُمرَّر الباقي إلى الاستهلاك. بذلك تختفي `sale_finished_refund` من الكتابة الجديدة. هذا تغيير في `sales_mutations_dao` و`manufacturing_dao` معاً، ويحتاج تمرير F إلى نتيجة `SaleAutoDepleteResult`.
2. **تكلفة الجزء التام في القيد.** يُغيَّر الاستبعاد في [journal_entry_factory.dart:351](<lib/services/journal_entry_factory.dart#L351>) و[inventory_account_resolver.dart:139-141](<lib/data/database/account_purposes/inventory_account_resolver.dart#L139-L141>) ليصير «استبعد `A × c` لا `Q × c`»، أي يُرحَّل `F × c_line` للسطر الهجين. يتطلب ذلك حفظ F على السطر أو اشتقاقه من صفوف الحركات (`sale` الصافي للفاتورة والصنف). الأنظف حقل `finished_qty_from_stock`، وهو ترحيل مخطط (schema)، **[لم أتحقق]** من وجود حقل جاهز.
3. **المرتجع والإلغاء** يعيدان `F × fraction` من التام لا `Q`، ويعكسان `F × c` في القيد.

**بديل أصغر (مؤقت):** إبقاء الكتابة كما هي، وجعل `sale_finished_refund` «مقيَّمة» في [stock_movement_types.dart:31-39](<lib/core/constants/stock_movement_types.dart#L31-L39>) لأنها مقابلة لـ`sale` بالتكلفة نفسها، مع إصلاح البند 2 وحده. يُحرَّر بذلك `isBalanced` حين تكون القيود صحيحة، لكن المرتجع والإلغاء يبقيان مكسورين.

**ما لا أوصي به:** قيد مستقل لـ`sale_finished_refund` (Dr مخزون / Cr تكلفة مبيعات بـ`A × c`). ليس له مقابل في القيد أصلاً، لأن البيع لم يرحّل `Q × c`، فسيصير ازدواجاً عكسياً.

**الأثر على WAC والمطابقة:** المسار المفضّل يزيل مزج `average_cost` الخاطئ في (ب) ولا يغيّر `products.cost_price`، فالبيع لا يغيّر التكلفة. وفي المطابقة: لا صفوف جديدة غير قابلة للقياس، وتنغلق فجوة `F × c`. أما الصفوف التاريخية فتبقى، وتحتاج قراراً (س1).

### 1.4 الحكم المختصر
| الحركة | الكاتب | حيّ؟ | فجوة فعلية في الأستاذ اليوم؟ |
|---|---|---|---|
| `legacy_sale` | `legacyCreateSalesInvoice` في [sales_mutations_dao.dart:735](<lib/data/database/daos/sales_mutations_dao.dart#L735>) | لا (بلا مستدعٍ) | لا لصفوف جديدة؛ نعم لأي صفوف قديمة (بيع بلا قيد إطلاقاً) **[لم أتحقق من وجودها]** |
| `sale_finished_refund` | `applyAutoDepleteForSale` في [manufacturing_dao.dart:1247](<lib/data/database/daos/manufacturing_dao.dart#L1247>) | نعم (4 مستدعين + خيار في الشاشة) | نعم بقيمة `F × c` في البيع الهجين الجزئي (0 < F < Q وc > 0)، وتكبر عند المرتجع أو الإلغاء بـ`Q × c` مع كمية تام وهمية A. سببها قيد البيع لا الحركة |

## 2. DEFECT-225: `backfillStockMovementUnitCost`

### 2.1 ماذا يفعل بالضبط، ومتى يعمل
- **الأمر:** `UPDATE stock_movements SET unit_cost = products.cost_price` لكل صف تكلفته `0` أو `NULL` ولمنتجه `cost_price > 0` حالياً، **بلا تمييز للنوع ولا للتاريخ**، وبلا قيد ([database_startup_data_repairs.dart:93-100](<lib/data/database/database_startup_data_repairs.dart#L93-L100>)). لا يحدّث `last_modified_at` ولا `row_version` (أعمدة الجدول في [inventory_tables.dart:104-111](<lib/data/database/tables/inventory_tables.dart#L104-L111>))، وقيمة `updates: {}` لا تُخطر المستمعين. فالتعديل محلي صامت، **[لم أتحقق]** من أثره على المزامنة.
- **على SQLite فقط:** يعود بـ`-1` على PostgreSQL ([database_startup_data_repairs.dart:88](<lib/data/database/database_startup_data_repairs.dart#L88>)). يعمل إذن على قواعد الفرع/المحطة/التثبيت المستقل، لا على خادم PG.
- **التوقيت:** يُستدعى من `_runStartupPatches` ([database_startup.dart:1717](<lib/data/database/database_startup.dart#L1717>))، الذي يُستدعى من `runBeforeOpen` عند **كل فتح للقاعدة** ([database_startup.dart:19](<lib/data/database/database_startup.dart#L19>) و[database_startup.dart:141](<lib/data/database/database_startup.dart#L141>)). العلم `startup_unit_cost_backfill_done` لا يُرفع إلا إذا **لم يبقَ أي صف** بتكلفة صفر/`NULL` لمنتج موجود ([database_startup_data_repairs.dart:113-125](<lib/data/database/database_startup_data_repairs.dart#L113-L125>)).
- **إذن ليس «مرة واحدة» عملياً.** يبقى العلم مطفأً، ويعمل الترميم في كل إقلاع، ما دام أي صف كهذا موجوداً لمنتج تكلفته الحالية صفر:
  - صفوف `bin_move` تُكتب بلا `unitCost`، فتأخذ الافتراضي 0 ([bin_stock_ledger.dart:201-206](<lib/data/database/daos/bin_stock_ledger.dart#L201-L206>) و[inventory_tables.dart:94](<lib/data/database/tables/inventory_tables.dart#L94>)).
  - حركات المنتجات التامة بقائمة مكوّنات تكلفتها 0 عادةً ([journal_entry_factory.dart:382-386](<lib/services/journal_entry_factory.dart#L382-L386>)).
  - مرتجع بلقطة تكلفة صفر ([sales_mutations_dao.dart:449-458](<lib/data/database/daos/sales_mutations_dao.dart#L449-L458>)).

  **النتيجة:** في كل إقلاع لاحق يرفع الترميم أيضاً حركات **حديثة** كُتبت بصفر، بتكلفة منتجها لحظة الإقلاع لا لحظة الحركة. اختبار [startup_oneshot_flags_test.dart:33-39](<test/integration/startup_oneshot_flags_test.dart#L33-L39>) يغطي القاعدة النظيفة فقط.
- **idempotent؟** جزئياً. الصف الذي رُفع مرة لا يُمس ثانية، لأن الشرط `unit_cost = 0`. لكن النتيجة **غير حتمية زمنياً**: الصف الذي بقي صفراً يُرفع لاحقاً بتكلفة أخرى. والقيمة الأصلية (0) تضيع بلا أثر تدقيق، فلا يمكن عكس التعديل ولا تمييز الصف المرفوع من صف أصيل.

### 2.2 الأثر على دفتر الحركات مقابل الأستاذ
- **القيد الأصلي لهذه الحركات كان بالصفر:**
  - بيع صنف تكلفته صفر مع `zero_cost_policy=warn` يتخطى ساق التكلفة ([journal_entry_factory.dart:357-379](<lib/services/journal_entry_factory.dart#L357-L379>)).
  - المرتجع بلقطة صفر لا يعكس تكلفة.
  - التسويات لا تُرحَّل إذا كانت `effectiveCost = 0` ([inventory_dao.dart:388-391](<lib/data/database/daos/inventory_dao.dart#L388-L391>)).

  إذن قبل الترميم: دفتر الحركات = الأستاذ = 0 لهذه الصفوف (متسق). بعد الترميم يتغير دفتر الحركات بـ`Σ qty × cost_price_الحالية` ولا يتحرك الأستاذ.
- **في مطابقة ب-4:** تتأثر `movementVsGlDeltaMinor` وحدها ([accounting_reports_dao.dart:1764-1779](<lib/data/database/daos/accounting_reports_dao.dart#L1764-L1779>)). لا يتأثر `delta`، لأن `reportValue` يُحسب من `products` لا من الحركات ([accounting_reports_dao.dart:1729-1734](<lib/data/database/daos/accounting_reports_dao.dart#L1729-L1734>)). إشارة الفجوة تتبع نوع الحركة:
  - الصادر (`sale` و`sale_auto_deplete` و`waste` بصفر) يخفض الدفتر.
  - الوارد (`opening_stock` أو `return` بصفر) يرفعه.
  - `bin_move` يبقى صافيه صفراً، لأن زوجيه يُرفعان بالتكلفة نفسها، وهو خارج التقييم أصلاً ([stock_movement_types.dart:43](<lib/core/constants/stock_movement_types.dart#L43>)).

  **إذن نعم:** على قاعدة فيها حركات قديمة بتكلفة صفر لأنواع مقيَّمة ثم اكتسب منتجها تكلفة، تظهر فجوة دائمة غير قابلة للتفسير صفاً بصف بعد أول إقلاع، فتمنع «متزن». مقدارها على قواعد حقيقية **[لم أتحقق]** (لا تشغيل).
- **ترميم شقيق بالسلوك نفسه، غير مسجَّل:** `backfillSalesItemCostPriceOnce` يرفع `sales_invoice_items.cost_price` من صفر إلى تكلفة المنتج الحالية بلا قيد عند كل إقلاع حتى يُرفع علمه ([sales_cogs_backfill_extension.dart:56-68](<lib/data/database/extensions/sales_cogs_backfill_extension.dart#L56-L68>) و[sales_cogs_backfill_extension.dart:99-118](<lib/data/database/extensions/sales_cogs_backfill_extension.dart#L99-L118>)؛ يُستدعى من [main.dart:663](<lib/main.dart#L663>)). خطره أكبر لأن لقطة السطر **تدخل قيوداً لاحقة**: عكس التكلفة في المرتجع يقرأ `item.costPrice` ([returns_repository_impl.dart:450-456](<lib/data/repositories/returns_repository_impl.dart#L450-L456>))، فيُدين مرتجعُ بيعٍ رُحِّل بتكلفة صفر المخزونَ بتكلفة مرفوعة، وتنشأ فجوة **في الأستاذ نفسه** لا في الدفتر فقط. **[لم أتحقق]** من مسارات الإلغاء/إعادة الترحيل التي تعيد حساب التكلفة من السطر. أقترح تسجيله عيباً جديداً مستقلاً.

### 2.3 هل يلزم قيد تسوية؟ التوصية
- **التوصية: ألّا يرفع، ولا قيد تسوية آلياً.** تكلفة الحركة يجب أن تساوي ما رُحِّل لها. إذا كان المرحَّل صفراً (قرار سياسة `warn`)، فرفع الحركة وحدها يكسر الاتساق، وقيد التسوية الآلي يغيّر تكلفة مبيعات فترات قد تكون مقفلة. تصحيح التكلفة التاريخية قرار محاسبي (س3) لا ترميم إقلاع.
- **إصلاح أصغر آمن:**
  1. إيقاف الترميم: حذف الاستدعاء من [database_startup.dart:1717](<lib/data/database/database_startup.dart#L1717>)، أو رفع العلم دائماً. لا كتابة على الصفوف.
  2. سجل تشخيصي (عدد وقيمة الصفوف الصفرية لكل نوع) يُعرض مع المطابقة، كي لا يتحمل المحاسب فرقاً لا يراه.
  3. للقواعد التي رُفع فيها الترميم: لا توجد طريقة دقيقة لاستعادة الصفر. أقرب تقدير: مقارنة `unit_cost` لحركات `sale` بلقطة `sales_invoice_items.cost_price`، وبساق التكلفة في القيد ذي `reference_id` نفسه **[لم أتحقق]** من إمكانها لكل الأنواع. ما يتعذر تفسيره يُعالَج بقيد تسوية **يدوي يعتمده المحاسب** (س4).
- **الأثر على WAC:** الترميم لا يمس `products.cost_price` ولا `average_cost`، فإيقافه لا يغيّر التكلفة. الذي يتغير هو تقارير تقرأ `stock_movements.unit_cost` (قيمة الحركات)، فتعرض صفراً حيث كان القيد صفراً. هذا هو الصحيح محاسبياً، ويُشرح في الشاشة **[لم أتحقق]** من قائمة هذه التقارير.

## 3. الربط بقرار المحاسب ح-5
**القرار:** «مطابقة المخزون بصفر تام؛ يُمنع الترحيل أو الإقفال عند فروقات غير معالجة؛ لا يُحمَّل المحاسب مسؤولية أخطاء برمجية» ([rounding_fix_b4_report.md:3](<.agents/qa/rounding_fix_b4_report.md#L3>)). التفسير المعتمد سابقاً: الخلل يُصلَح في الكود، ولا يُطلب من المحاسب قيد يدوي لسدّه، والتسوية بمستند **معتمد** لا آلي ([final_alignment_part1.md:121-124](<.agents/qa/final_alignment_part1.md#L121-L124>)).

**الوضع اليوم:** القياس جاهز، لكن لا شيء يمنع. `isBalanced` لا يقرؤه أي مسار ترحيل أو إقفال ([rounding_fix_b4_report.md:65-68](<.agents/qa/rounding_fix_b4_report.md#L65-L68>)). وصلة العيبين بالقرار:
- **DEFECT-223:** الصفوف التاريخية من `sale_finished_refund` و`legacy_sale` تبقى «غير قابلة للقياس» **إلى الأبد**، حتى بعد أي إصلاح للكتابة ([stock_movement_types.dart:55-65](<lib/core/constants/stock_movement_types.dart#L55-L65>)، [accounting_reports_dao.dart:1832-1835](<lib/data/database/daos/accounting_reports_dao.dart#L1832-L1835>)). أي حارس إقفال يقرأ `isBalanced` اليوم سيقفل أي قاعدة استخدمت السياسة الهجينة **قفلاً دائماً لا مخرج منه**، وهذا يخالف «لا يُحمَّل المحاسب».
- **DEFECT-225:** يُنتج فجوة دفتر حركات بعد الإقلاع لا يقابلها حدث محاسبي، ولا يمكن تفسيرها صفاً بصف (§2.1). وجود الترميم بحد ذاته يعني أن الفرق قد يتغير بين إقلاع وآخر بلا أي عملية.

**ما يلزم عملياً (بالترتيب):**
1. **إيقاف مصادر الفجوة الجديدة:** إيقاف `backfillStockMovementUnitCost` (وشقيقه بقرار)، وإصلاح تكلفة الجزء التام في البيع الهجين وفي مرتجعه وإلغائه، وحذف `legacyCreateSalesInvoice`.
2. **جعل كل نوع قابلاً للقياس:** `sale_finished_refund` تُقيَّم، لأنها مقابلة لجزء من `sale` بالتكلفة نفسها في المعاملة نفسها ([manufacturing_dao.dart:1247-1253](<lib/data/database/daos/manufacturing_dao.dart#L1247-L1253>) مع [inventory_dao.dart:276](<lib/data/database/daos/inventory_dao.dart#L276>)). و`legacy_sale` تُقيَّم أيضاً، فيصير غياب قيدها **رقماً مقيساً** بدل حالة «غير قابل للقياس» دائمة. عندها يصبح كل فرق متبقٍ فرقاً حقيقياً بالمبلغ.
3. **عرض الفرق مفسَّراً** (DEFECT-224) مع تفصيل حسب النوع والمصدر، كي يرى المحاسب السبب لا رقماً مجرداً.
4. **تسوية التاريخي:** يحسب النظام الفرق التاريخي، ويُرحَّل بمستند تسوية **معتمد** (لا آلي) في فترة مفتوحة. المحاسب يعتمد فقط ولا يحسب.
5. **ثم الحارس:** شرط `isBalanced` في الإقفال. ولا أوصي بتطبيقه على كل ترحيل، لأنه يوقف البيع عند أي فرق (س5).

## 4. تقدير الجلسات والمخاطر والترتيب
| الإصلاح | جلسات (أدنى–أعلى) | المخاطر |
|---|---|---|
| أ. إيقاف `backfillStockMovementUnitCost` مع سجل تشخيصي (عدد/قيمة الصفوف الصفرية لكل نوع) واختبار | 0.25–0.5 | منخفضة. تقارير قيمة الحركات تعرض صفراً حيث القيد صفر **[لم أتحقق]** من قائمتها |
| ب. قرار ومعالجة `backfillSalesItemCostPriceOnce` (الشقيق، يدخل قيود المرتجع) | 0.5–1 | متوسطة: تقارير الربح التي تقرأ لقطة السطر ستُظهر تكلفة صفر للمبيعات القديمة ([sales_cogs_backfill_extension.dart:103-107](<lib/data/database/extensions/sales_cogs_backfill_extension.dart#L103-L107>)) |
| ج. حذف `legacyCreateSalesInvoice` وتقييم `legacy_sale` | 0.1–0.25 | منخفضة جداً (بلا مستدعٍ) |
| د. مؤقت: تقييم `sale_finished_refund` + ترحيل `F × c` للسطر الهجين في المصنع و`saleCogsByPurpose` | 1–1.5 | متوسطة: يمس مسارين للقيد (المحلي والخادم) وحفظ F. ولا يصلح المرتجع والإلغاء (تبقى كمية وهمية) |
| هـ. الإصلاح الكامل للهجين (لا خصم زائد، F محفوظ، المرتجع/الإلغاء/التعديل بـF) مع اختبارات للمسارات الأربعة | 2–4 | عالية: يمس البيع والمرتجع والإلغاء ومسارات الخادم، ولا يوجد أي اختبار حالي لـ`prefer_finished_stock`. **[لم أتحقق]** من مسار تعديل الفاتورة (`edit_reversal`/`edit_adjustment`) مع الهجين |
| و. تقرير الفرق التاريخي ومستند تسوية معتمد | 1–2 (إن وُجد مستند التسوية في المخطط؛ وإلا يتبعه) | متوسطة: يعتمد على تصميم مستند التسوية ([final_alignment_part1.md:124](<.agents/qa/final_alignment_part1.md#L124>)) |
| **المجموع** (أ+ب+ج+و مع د **أو** هـ) | **≈2.85–5.25 مع د**؛ **≈3.85–7.75 مع هـ** [تقدير] | |

**الترتيب مع (ج) «قلب الحد إلى صفر» ومع التوليد:**
- **(ج) لا يتوقف على أي منهما تقنياً.** (ج) يخص باقي توازن **القيد** في الكاتب والحراس ([final_alignment_part1.md:120](<.agents/qa/final_alignment_part1.md#L120>))، والعيبان لا يُنتجان باقياً في قيد: قيد البيع الهجين متوازن، لكنه ناقص ساقاً. فلا يلزم أن يسبقا (ج).
- **لكن يجب أن يسبقا حارس الإقفال** (الجزء الثاني من القرار)، وإلا فالقفل دائم (§3).
- **البندان أ (إيقاف الترميم) وج من الجدول (حذف `legacyCreateSalesInvoice`) يسبقان التوليد**، وليس المقصود هنا الخطوة (ج) قلب الحد. السبب أنهما صغيران، ولأن تصميم محرك التكلفة يفترض أن تكلفة الحركة = المبلغ المرحَّل ([final_alignment_part2.md:302](<.agents/qa/final_alignment_part2.md#L302>)). الترميم يخالف هذا الافتراض في البيانات التي سيُبذر منها السجل.
- **د أو هـ:** أوصي بـ**د قبل التوليد**، فالفجوة حيّة اليوم في كل بيع هجين جزئي بتكلفة موجبة. ويمكن أن يُدمج هـ في محرك التكلفة إن كان قريباً. **[لم أتحقق]** من موعد ذلك.

## 4. تقدير الجلسات والمخاطر والترتيب
(قيد الكتابة)

## 5. أسئلة للمحاسب
| # | السؤال | التوصية |
|---|---|---|
| س1 | البيع الهجين الجزئي القديم لم يُرحَّل فيه `F × c` (§1.2). هل يُسوّى بمستند معتمد واحد في فترة مفتوحة (Dr تكلفة مبيعات / Cr مخزون) بقائمة فواتير يحسبها النظام، أم يُعاد فتح الفترات؟ | مستند معتمد واحد في الفترة المفتوحة مع القائمة، وبلا إعادة فتح (اتساقاً مع ح-2) |
| س2 | إن وُجدت صفوف `legacy_sale` قديمة، فهي بيع بلا قيد إيراد ولا تكلفة. هل تُعالَج فاتورة بفاتورة بعد تحقيق، أم بتسوية مخزون فقط؟ | تقرير تشخيصي أولاً. إن كان العدد صفراً فلا شيء، وإلا فتحقيق لكل فاتورة قبل أي قيد |
| س3 | مبيعات قديمة رُحِّلت بتكلفة صفر (سياسة `warn`). هل تبقى كما رُحِّلت، أم تُصحَّح تكلفتها لاحقاً؟ | تبقى كما رُحِّلت. والترميم لا يرفع تكلفة حركة ولا سطر بلا قيد. وأي تصحيح يكون بمستند معتمد بقرار منكم |
| س4 | قاعدة رُفعت فيها تكاليف الحركات مسبقاً بالترميم، وفرقها لا يُفسَّر صفاً بصف. هل يُقبل مستند تسوية معتمد بالباقي المقيس بعد استبعاد ما يمكن تفسيره، مع بيان أنه أثر خلل برمجي؟ | نعم، يحسبه النظام ويعتمده المحاسب فقط |
| س5 | «يُمنع الترحيل» عند فرق مطابقة المخزون: هل يعني منع **الإقفال** فقط، أم إيقاف كل ترحيل (بما فيه البيع) حتى يُعالَج الفرق؟ | الإقفال فقط، مع تنبيه ظاهر. منع البيع يوقف العمل بسبب فرق لا يملك الكاشير علاجه |
| س6 (للمالك لا للمحاسب) | إلى أن يُصلَح الهجين: هل نُبقي خيار «الافتراضي من المنتج التام» متاحاً؟ | يبقى إن نُفِّذ الإصلاح د في الدفعة التالية، وإلا يُخفى للقوائم الجديدة مؤقتاً |

## 6. ما لم أتحقق منه
- **[لم أتحقق]** بالتشغيل من أي شيء في هذه الوثيقة: كل الأحكام من قراءة الكود، ولم يُشغَّل اختبار ولا قاعدة.
- **[لم أتحقق]** من وجود صفوف `legacy_sale` أو `sale_finished_refund` أو صفوف مرفوعة بالترميم في أي قاعدة حقيقية، ولا من مقاديرها.
- **[لم أتحقق]** من أثر تعديل الترميم الصامت على المزامنة (لا يحدّث `last_modified_at` ولا `row_version`)، ولا هل يُعاد الكتابة فوقه بالسحب من الخادم.
- **[لم أتحقق]** من مسار تعديل الفاتورة (`edit_reversal`/`edit_adjustment`) لبيع هجين، ولا من مسارات إعادة الترحيل/الإصلاح التي تعيد حساب التكلفة من `sales_invoice_items.cost_price` بعد الترميم الشقيق.
- **[لم أتحقق]** من قائمة التقارير التي تقرأ `stock_movements.unit_cost` وتتأثر بإيقاف الترميم.
- **[لم أتحقق]** من أن `products.cost_price` لا يتغير داخل `adjustStock` لنوع `sale_finished_refund`. قرأت أن المزج يقع على `inventory_balances.average_cost` فقط ([inventory_dao.dart:599-625](<lib/data/database/daos/inventory_dao.dart#L599-L625>))، ولم أتتبع `adjustProductStockGlobal`.
- **[لم أتحقق]** من وجود حقل جاهز يحفظ F (الكمية المخصومة من التام) على سطر الفاتورة أو صف الاستهلاك.
- **ملاحظة جانبية خارج النطاق [لم أتحقق]:** حلقة الإلغاء تعيد `+Q` من المنتج التام لكل سطر متعقَّب بلا فحص `componentsOnly` ([sales_actions_dao.dart:212-235](<lib/data/database/daos/sales_actions_dao.dart#L212-L235>))، بخلاف المرتجع ([returns_repository_impl.dart:405-406](<lib/data/repositories/returns_repository_impl.dart#L405-L406>)). فإلغاء بيع صنف `always_auto_deplete` متعقَّب قد يُنشئ مخزوناً تاماً وهمياً. يستحق التحقق وتسجيله إن ثبت.
