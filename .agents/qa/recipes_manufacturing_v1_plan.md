# خطة «منظومة المعادلات الأولية والتصنيع V1.0» على كود PicPos ERP

> **المصدر:** وثيقة المهندس معاذ فضل `D:\qa\tester-inputs\mfg_formula.pdf`، وقد قُرئت من صور الصفحات `mfg_p01.png` … `mfg_p06.png`.
> **النطاق:** تحليل للقراءة فقط على `HEAD e3ca6160`. لم يُعدَّل أي كود، ولم يُشغَّل `flutter test` ولا `dart run build_runner` ولا البناء. كل حكم مأخوذ من قراءة الكود بمرجع `file:line`. ما لم يُتحقق منه بالتشغيل موسوم بـ **(يحتاج تحقق بالتشغيل)**.
> **أساس سابق:** [manufacturing_analysis.md](manufacturing_analysis.md) (كُتب على `f220aa76`). ثم أصلح الـ commit `e3ca6160` هذا الأسبوع: محرر BOM متعدد المكوّنات (`bom_dialog.dart` و`bom_validation.dart`)، وأفعال الأوامر وصلاحياتها (`manufacturing_orders_tab.dart:111,164-190`، و`manufacturing_permission_gate.dart:20-32`)، وشريط الدليل (`mfg_guide.dart`)، ومنع تكرار التوزيع (`manufacturing_allocation.dart`). فالحزم M1 وM2 وM3 وجزء من M4 في ذلك التحليل **منجزة**.
> **تعريفات:** «المعادلة» في الوثيقة هي `BOM/Recipe`. «الترحيل» هو حفظ فاتورة POS مع أثرها في المخزون والقيد. الجلسة = ساعتان.

---

## الملخص التنفيذي

- المحرك الحالي **يغطي نحو ثلث المواصفة**. يوجد خصم خامات عند البيع داخل معاملة الفاتورة (`applyAutoDepleteForSale`)، وسجل استهلاك لكل سطر فيه تكلفة مجمّدة (`sale_bom_consumptions`)، و idempotency بالـ `globalId`، وأوامر إنتاج وتشفية ومتوسط مرجّح.
- **الغائب كلياً:** الأحجام (variants) والعائلات، وأثر الإضافات على المخزون، والمعادلات متعددة المستويات (لا يوجد تفكيك تكراري فعلي)، والإصدارات والاعتماد، ونسخة المعادلة لكل سطر بيع، وتقرير شجرة المعادلة وتتبع الفاتورة والتقارير التجميعية للعائلة.
- **خمسة تعارضات جوهرية** مع السلوك الحالي (القسم ب-1). أخطرها: صنف المعادلة يُخصم مرتين من المخزون (المنتج التام والخامات) بينما القيد لا يحمّل إلا الخامات، والمرتجع يعيد الخامات تلقائياً وهو عكس §12.
- **الجهد:** MVP يساوي **47.5 جلسة (95 ساعة)**، وأوامر التصنيع §10 تساوي **25.5 جلسة (51 ساعة)**، والمتقدم **20 جلسة (40 ساعة)**. الإجمالي **93 جلسة (186 ساعة)** في السيناريو المتفائل، و233 ساعة في المرجّح، و298 ساعة في المتشائم.
- **تسليم MVP** (3 مسارات متوازية، بدءاً من الأحد 22/11/2026): متفائل **الأربعاء 2/12/2026**، ومرجّح **الثلاثاء 8/12/2026**، ومتشائم **الأربعاء 16/12/2026**.

---

## (أ) تحليل الفجوات: أقسام المواصفة 1–17 مقابل الكود

مفتاح الحالة: **EXISTS** موجود ويطابق، و**PARTIAL** موجود جزئياً أو بدلالة مختلفة، و**MISSING** غير موجود.

### أ-1 الجدول الرئيسي

| § | البند في المواصفة | الحالة | الدليل (file:line) والملاحظة |
|---|---|---|---|
| 1 | النطاق (مطاعم ومقاهٍ وعصائر ولحوم ومخابز وإعادة تعبئة ومصانع صغيرة) | PARTIAL | ملفات الأعمال تُظهر التصنيع في كل الملفات (`lib/core/navigation/screen_registry.dart:46,84,122,165,189,234,352`)، والإضافات مربوطة بملف المطعم/الكافيه (`lib/core/config/feature_policy.dart:46,103-130`). التشفية تخدم محلات اللحوم (`manufacturing_v180_dao.dart:117-411`). لا يوجد مسار «إعادة تعبئة» أو «تجميع». |
| 2.1 | خصم المكوّنات **عند ترحيل فاتورة POS فقط** | PARTIAL | الخصم داخل معاملة الفاتورة في الوضع المستقل (`sales_transaction_orchestrator.dart:381-434`) وعلى الخادم في وضع العميل (`api_sales_handler.dart:322-329`، `api_sales_post_support.dart:252-301`). أوامر المطبخ لا تحرّك مخزوناً (`sales_transaction_orchestrator.dart:321-331`)، وهذا يطابق المواصفة. **لكن** في وضع العميل يُحفظ البيع محلياً بلا خصم (`sales_transaction_orchestrator.dart:1162`) ويُرسل للخادم دون انتظار (`:1028-1039`)، فيقع «الترحيل الفعلي» لاحقاً على الخادم. |
| 2.2 | معادلات مستقلة أو أساسية مع تعديلات حسب النوع | MISSING | `BillOfMaterials` معادلة مستقلة لكل منتج تام (`manufacturing_assets_tables.dart:9-43`). لا يوجد مفهوم «معادلة أساس + تعديلات». |
| 2.3 | الأحجام متغيرات تحت صنف رئيسي أو أصناف مستقلة | MISSING | `Products` بلا parent/variant/family (`product_tables.dart:68-173`). `ProductUnits` وحدات تعبئة بمعامل تحويل للأساس (`:193-219`) وليست أحجاماً. الأحجام اليوم تُعرَّف **كمجموعة إضافات** (نص الإرشاد `modifier_management_widget.dart:128`، و`table_pos_dialogs.dart:43` «الحجم: كبير»)، أي سعر فقط بلا أثر مخزني. |
| 2.4 | الإضافات: إضافة/حذف/استبدال/تعديل كمية/سعر فقط | PARTIAL (سعر فقط) | الجداول `modifier_groups/modifier_items/product_modifier_groups` بـ SQL خام (`database_misc_dao_methods.dart:28-59`)، وأعمدة `modifier_items`: `name, extra_price, is_default` فقط، أي **لا ربط بصنف مخزني**. المختار في السلة `SelectedModifier` (`selected_modifier.dart:58-73`) فيه سعر ومستوى كمية (قليل/بدون/كثير) للعرض فقط. ويُحفظ في الفاتورة **نصاً حراً** داخل `note` (`cart_note_helpers.dart:40-60`). `SyncSaleItem` لا يحمل الإضافات (`sync_dtos.dart:2-41`). |
| 2.5 | معادلات متعددة المستويات وأصناف نصف مصنعة | PARTIAL (شكلياً) | المساعد `consumeBomComponentsAtomic` يملك حارس دوران وعمق (`manufacturing_dao.dart:1017-1027`) **لكنه لا ينزل إلى معادلة المكوّن**: يخصم كل مكوّن مباشرة (`:1039-1105`). أي أن نصف المصنع يُخصم دائماً من رصيده. الدوران يُفحص عند الحفظ في الواجهة (`bom_validation.dart:65-87`). |
| 2.6 | استهلاك نصف المصنع = خصم رصيده أو تفكيك معادلته حسب الإعداد | MISSING | لا يوجد إعداد. السلوك الوحيد هو خصم الرصيد (انظر 2.5). |
| 2.7 | نقص نصف المصنع = منع الترحيل وعدم التفكيك التلقائي | CONFLICT/PARTIAL | سياسة النقص الافتراضية `allowNegative` (`stock_shortage_policy_service.dart:9,72`)، وتوجد `clamp_to_zero` التي تُسقط النقص بصمت (`manufacturing_dao.dart:1071-1080`). سياسة BOM `prefer_finished_stock` **تفكك تلقائياً** ما نقص من المنتج التام (`manufacturing_dao.dart:1213-1249`)، وهذا عكس القرار. |
| 2.8 | فصل الرد المالي عن الأثر المخزني للمرتجع | CONFLICT | المرتجع يعيد الخامات تلقائياً بالتكلفة المجمّدة (`returns_repository_impl.dart:628-639` → `manufacturing_dao.dart:1358-1443`)، ويحرسه اختبار بنيوي (`test/structural/return_no_auto_deplete_test.dart:87-96`). |
| 2.9 | التقييم من المخزون الفعلي لا السعر التقديري | PARTIAL | الاستهلاك عند البيع يُسعَّر بـ `product.costPrice` = WAC (`manufacturing_dao.dart:1099-1104`) ويُجمَّد في `unitCostAtSale` (`sales_purchase_tables.dart:690`). لكن «تكلفة BOM» في الشاشة تُحسب من **آخر سعر شراء** (`manufacturing_v180_dao.dart:476-493`)، والمواصفة تسمح بالتقديرية «للعرض» فقط (§5). يلزم وسمها «تقديرية». |
| 2.10 | إصدارات معتمدة تحفظ تاريخ التعديل | MISSING | `updateBOM` يحذف المكوّنات ثم يعيد إدراجها (`manufacturing_dao.dart:229`). لا جدول إصدارات ولا حالة اعتماد. |
| 3 | تصنيف الأصناف: مخزني عادي / بمعادلة مباشرة / مصنع مسبقاً / خدمي | PARTIAL | `productType` بالقيم `general/raw_material/finished_goods/service` (`product_tables.dart:129-131`)، و`trackInventory` (`:109-110`). «بمعادلة مباشرة» تُشتق اليوم من `BillOfMaterials.autoDepleteOnSale` (`manufacturing_assets_tables.dart:22-29`). الخدمي لا يُخصم (`sales_mutations_dao.dart:409`، `:1500`). **لكن** الصنف بمعادلة يُخصم هو نفسه أيضاً، وهذا تعارض (ب-1 #1). ربط الأحجام بعائلة تحليلية مشتركة غير موجود. |
| 4 | الشاشات والقوائم | PARTIAL | التصنيع في PicPos بخمسة تبويبات (`manufacturing_picpos_screen.dart:71-105`). الإضافات في الإعدادات (`modifier_management_widget.dart:71-140`). **غائب:** بطاقة الصنف بالأحجام والمتغيرات، وقائمة المعادلات والإصدارات، وشجرة المعادلات، وصرف المواد كمستند، وتفكيك/تجميع/إعادة تعبئة كمسار عام (يوجد للتشفية فقط). |
| 5 | بطاقة المعادلة (رقم، اسم، الصنف النهائي، كمية الأساس، وحدة الإنتاج، المكوّنات بالكمية الصافية والوحدة والهالك والمصدر، طريقة الاستهلاك، المستودع، الموقع، معادلة فرعية، الحالة، الإصدار، تاريخ السريان، الاعتماد، المستخدم، تكلفة تقديرية للعرض) | PARTIAL | موجود: الكود والمنتج التام وكمية الأساس `expectedQuantity`، والمكوّن والكمية والوحدة ومعامل التحويل والهالك (`manufacturing_assets_tables.dart:9-66`)، والتحميل والربح ووزن القطعة بـ SQL خام (`manufacturing_v180_dao.dart:27-47`)، والتكلفة التقديرية (`:59-96`). **غائب:** طريقة الاستهلاك لكل سطر، ومستودع/موقع المصدر، والإصدار والحالة والسريان والمعتمِد. منع الاعتماد عند الدوران موجود عند الحفظ (`bom_validation.dart:65-87`)، أما منع الوحدات غير القابلة للتحويل فغائب (الوحدة نص حر `manufacturing_assets_tables.dart:53-56`). |
| 6 | الأحجام والإضافات وترتيب الحساب (الصنف/الإصدار ← الحجم ← استبدال/حذف ← إضافات ← تفكيك الفرعيات ← تحويل الوحدات والهالك ← × الكمية ← فحص الرصيد والترحيل) | PARTIAL | موجود جزئياً فقط: تحويل الوحدة والهالك والضرب بالكمية بوحدة الأساس (`manufacturing_dao.dart:1049-1052`، و`sales_transaction_orchestrator.dart:386-395`). البقية غائبة. ومثال «حليب شوفان 240 مل» غير ممكن اليوم. |
| 7 | دورة الاستهلاك: ترحيل ذري بمعرّف عملية فريد، وإعادة محاولة آمنة، ومهمة موثوقة تمنع تكرار القيد، ونسخة لكل سطر | PARTIAL | ذري: البيع والخصم والقيد في `_db.transaction` واحدة (`sales_transaction_orchestrator.dart:198-484`) وعلى الخادم (`api_sales_handler.dart:255-342`). معرّف فريد: `saleGlobalId` (`:161`، `:913`). إعادة المحاولة: الخادم يرجع الموجود بالـ `globalId` (`api_sales_handler.dart:103-139`) أو بمفتاح `x-idempotency-key` (`:84-101`)، والصندوق الصادر يعيد الإرسال (`:1034-1035`). صفوف الاستهلاك بمعرّف حتمي UUIDv5 (`manufacturing_dao.dart:1283-1302`). **غائب:** نسخة المعادلة المحسوبة لكل سطر (الإصدار، الإضافات، المسار). |
| 8 | متعدد المستويات وحفظ المسار، ومنع خصم نصف المصنع ومواده للكمية نفسها | MISSING | لا تفكيك (2.5). `sale_bom_consumptions` بلا مسار ولا أب (`sales_purchase_tables.dart:682-704`). |
| 9 | حركة المخزون والمواقع (لا حركة عند حفظ معادلة أو إنشاء أمر، حجز، صرف، استلام، إلغاء = عكس) | PARTIAL | حفظ BOM وإنشاء الأمر بلا حركة (`manufacturing_dao.dart:78-155,300-330`). الصرف عند البدء والاستلام عند الإكمال، والإلغاء عكس (`:369-473,480-744,765-873`). `stock_movements` فيها الصنف والكمية والمستودع والفرع والمرجع والمستخدم والتكلفة (`inventory_tables.dart:87-112`) والموقع `location_id` (`warehouse_locations_schema.dart:9-12`). **غائب:** الوحدة المباعة في الحركة، و**الحجز** للأوامر (العمود `reserved_quantity` موجود لطلبات البيع `inventory_tables.dart:126` ولا يستعمله التصنيع). القفل على PG بـ `FOR UPDATE` (`inventory_dao.dart:174-186`). |
| 10 | أوامر التصنيع (مخطط/فعلي، صرف، استلام جزئي، هالك، نصف مصنع/نهائي، تكاليف إضافية، إقفال، تسوية؛ تفكيك/تقطيع/إعادة تعبئة). التصميم التفصيلي معلّق | PARTIAL | الحالات `draft/in_progress/completed/cancelled` (`manufacturing_assets_tables.dart:80-81`)، والتكاليف الإضافية (`manufacturing_dao.dart:883-958`)، و WAC للمنتج التام. التشفية تفكيك فيه نواتج ثانوية وفاقد (`manufacturing_v180_dao.dart:204-411`). **غائب:** الصرف الجزئي/الإضافي/مرتجع الخامات، والاستلام الجزئي، والهالك كحقل، والإقفال المستقل، وإعادة التعبئة. انظر [manufacturing_analysis.md](manufacturing_analysis.md) §ب. |
| 11 | التكلفة والقيود (بيع صنف بمعادلة: مدين تكلفة المبيعات / دائن مخزون الخام أو نصف المصنع؛ صرف خام: WIP/خام؛ تحميل: WIP/تحميل؛ استلام: تام/WIP؛ لا قيد مزدوج؛ FIFO أو متوسط) | PARTIAL | بيع المعادلة: COGS من الخامات مع استثناء سطر المنتج التام (`journal_entry_factory.dart:340-378`؛ الخادم `accounting_autopost_cash_sale_dao.dart:381-417`). **لكن** الدائن هو حساب `inventory` 1136 دائماً (`manufacturing_dao.dart:1165-1177`)، بينما الشراء يُدخل الخامة على 1131 (`purchase_dao.dart:141`، `accounting_dao_reads.dart:35-36`). الإنتاج: WIP 1133، وتحميل 5138، وتام 1136 (`accounting_dao_reads.dart:564-567,610`). التقييم **متوسط مرجّح فقط** حسب سياسة المالك (`costing_method_service.dart:10-12,33-35`). |
| 12 | المرتجعات والإلغاء (قبل الترحيل لا حركة؛ بعد الترحيل قبل الاستهلاك عكس موثق؛ بعد التحضير رد مالي دون إعادة الخام؛ الربط بالأصل؛ عدم تجاوز القابل للإرجاع) | PARTIAL/CONFLICT | الإلغاء (void) يعيد الخامات (`sales_actions_dao.dart:235-266`) ✓. المرتجع يعيدها أيضاً ✗ (`returns_repository_impl.dart:635-639`). الربط بالأصل وسقف الكمية قائمان للمرتجع بفاتورة، وللمرتجع بلا فاتورة بسقف «صافي المباع» (`sales_mutations_dao.dart:1472-1490`). يوجد خيار «تالف» يقيّد الهالك (`returns_repository_impl.dart:673-679`). |
| 13 | الاستثناءات (معادلة غير معتمدة أو منتهية، رصيد غير كافٍ مع بيان النقص والموقع، دورة، إضافات متعارضة، باركود مكرر أو ربط غامض، وحدة غير صالحة، فشل اتصال، إعادة طلب ناجح، تعديل بعد فواتير) | PARTIAL | الدورة ✓ (`bom_validation.dart:65-87`؛ رسالة البيع `sales_transaction_orchestrator.dart:426-430`). النقص ✓ جزئياً: يتوقف عند **أول** مكوّن ناقص (`manufacturing_dao.dart:1055-1067`) والرسالة بلا موقع (`sales_transaction_orchestrator.dart:410-425`). حدود المجموعة `min_select/max_select/is_required` ✓ (`database_misc_dao_methods.dart:33-35`). إعادة الطلب الناجح ✓ (`api_sales_handler.dart:103-139`). **غائب:** حالة الاعتماد، والوحدة غير الصالحة، والإصدار. على الخادم يُرجع نقص الخامات **500 `sale_failed`** لا 422، لأن الفحص يعرف `SalesInsufficientStockException` فقط (`api_sales_handler.dart:394-406`) **(يحتاج تحقق بالتشغيل)**. |
| 14 | التقارير والصلاحيات | PARTIAL | تقرير الاستهلاك والربحية (`manufacturing_dao.dart:1474,1557`؛ `consumption_report_picpos_screen.dart:62,69`). عائد التشفية وورقة تكلفة BOM (`manufacturing_picpos/reports_tab.dart:38-41,83-133`). المبيعات حسب الفئة وأعلى الأصناف (`sales_analytics_dao.dart:303,674`). **غائب:** شجرة المعادلة، وتتبع الفاتورة، وتكلفة المعادلة الفعلية مقابل التقديرية حسب الحجم والإضافات، وتقرير أوامر التصنيع (مخطط/فعلي)، وتجميع العائلة. الصلاحيات: `manufacturing_view` و`manufacturing_manage` فقط (`permission_codes.dart:818,821`) و`modifiers_manage` (`:918`). |
| 15 | الكيانات المنطقية | PARTIAL | انظر أ-2. |
| 16 | 12 اختبار قبول | PARTIAL | الاختبارات القائمة تغطي الخصم التلقائي وعكسه وأوامر الإنتاج (`test/unit/auto_deplete_for_sale_test.dart`، `test/integration/bom_sale_cogs_test.dart`، `picpos_bom_sale_endtoend_cogs_test.dart`، `test/unit/go_blockers_void_bom_test.dart`، `manufacturing_production_e2e_test.dart`، `mfg_overhead_gl_e2e_test.dart`، `test/qa_e2e/mfg_workflow_test.dart`). خريطة الاختبارات في ج-4. |
| 17 | خمس نقاط للحسم | — | أجوبتها من الكود في (د) الأسئلة 1–5. |

### أ-2 الكيانات المنطقية (§15) ومقابلها اليوم

| الكيان | المقابل الحالي | الحالة |
|---|---|---|
| Item | `products` (`product_tables.dart:68`) | EXISTS |
| ItemVariant | لا شيء (الأحجام إضافات سعرية) | MISSING |
| ItemFamily | لا شيء (`categories` تصنيف عرض) | MISSING |
| Recipe | `bill_of_materials` (`manufacturing_assets_tables.dart:9`) | PARTIAL |
| RecipeVersion | لا شيء | MISSING |
| RecipeLine | `bom_components` (`:48`) | PARTIAL (بلا إصدار ولا طريقة استهلاك ولا مصدر) |
| RecipeAssignment | ضمني: `finished_product_id` + `auto_deplete_on_sale` | PARTIAL |
| ModifierGroup / Option | `modifier_groups` / `modifier_items` (`database_misc_dao_methods.dart:28-50`) | EXISTS |
| ModifierEffect | لا شيء | MISSING |
| SalesRecipeSnapshot | لا شيء (الإضافات نص في `sales_invoice_items.note`) | MISSING |
| InventoryConsumption | `sale_bom_consumptions` (`sales_purchase_tables.dart:682-704`) + `stock_movements` | PARTIAL (بلا مسار ولا إصدار ولا حساب) |
| ManufacturingOrder | `manufacturing_orders` | EXISTS |
| MaterialIssue | ضمني في `startProduction` (صرف كلي) | PARTIAL |
| ProductionReceipt | ضمني في `completeProduction` (استلام كلي) | PARTIAL |

### أ-3 نتائج إضافية من القراءة (غير مذكورة في التحليل السابق)

1. **الخصم المزدوج لصنف المعادلة.** يقع في ثلاثة أماكن:
   - `SalesMutationsDao.createSalesInvoice` يخصم المنتج المباع لكل صنف `trackInventory` (`sales_mutations_dao.dart:409-441`).
   - ثم يخصم `applyAutoDepleteForSale` الخامات. وتحت `always_auto_deplete` **لا يُرد** خصم المنتج التام (`manufacturing_dao.dart:1209-1212`)، والرد موجود فقط في الهجين `prefer_finished_stock` (`:1235-1248`).
   - نافذة الصنف تنشئ BOM بـ `always_auto_deplete` (`add_product_dialog.dart:1252-1253`) ولا تضبط `trackInventory=false` (الافتراضي `true`، `product_tables.dart:109-110`).

   أما القيد فيستثني تكلفة السطر التام (`journal_entry_factory.dart:340-345`)، فينخفض **رصيد المنتج التام كمّياً دون رجل دائنة** في 1136. النتيجة انحراف بين التقييم الكمي والأستاذ **(يحتاج تحقق بالتشغيل)**. الاختبار `test/unit/auto_deplete_for_sale_test.dart:86-91` يقرّ بأن السطر التام يُنقص.
2. **الدائن حساب واحد للخامات.** البيع يُخرج الخامة من 1136 (`manufacturing_dao.dart:1165-1177`) والشراء أدخلها على 1131 إن كانت `raw_material` (`purchase_dao.dart:141`). فيتضخم 1131 ويصير 1136 سالباً مع الزمن.
3. **لا تفكيك فعلي.** حارسا العمق والدوران في `consumeBomComponentsAtomic` لا يُستعملان إلا باستدعاء صريح، والاختبار `manufacturing_dao_cycle_guard_test.dart:69-102` يختبر الحارس بتمرير `visited/depth` يدوياً.
4. **بيان النقص ناقص.** يُرمى الاستثناء عند أول مكوّن (`manufacturing_dao.dart:1057-1067`)، فالكاشير لا يرى قائمة كاملة. وفحص الرصيد يسبق قفل `FOR UPDATE` داخل `adjustStock` (`inventory_dao.dart:174-186`)، وهو TOCTOU. يحميه الفحص الذري في `_updateWarehouseBalance` ما لم يكن `product.allowNegativeSale=true` أو `enable_negative_sales=true` (`inventory_dao.dart:217-221`).
5. **وضع العميل.** لا يعرف الخادم الإضافات المختارة (نص فقط)، ولا يستطيع الكاشير معرفة النقص قبل الطباعة، لأن البيع يُطبع محلياً ثم يُرحَّل على الخادم.

---

## (ب) توصية التصميم

### ب-1 تعارضات المواصفة مع السلوك الحالي (يلزم قرار أو تغيير سلوك)

| # | قرار المواصفة | السلوك الحالي | الأثر والتوصية |
|---|---|---|---|
| C1 | صنف بمعادلة مباشرة: **خصم المكوّنات فقط** (§3) | خصم المنتج التام **والخامات** (أ-3 #1) | عمود جديد `products.consumption_mode` (`self/recipe/none`). صنف المعادلة لا يُخصم هو. ويُرحَّل الحالي: `always_auto_deplete` ← `recipe`. |
| C2 | نقص نصف المصنع أو المنتج: **منع، بلا تفكيك تلقائي** (§2، §8) | `prefer_finished_stock` يفكك الباقي تلقائياً (`manufacturing_dao.dart:1213-1249`)، وسياسة النقص الافتراضية `allowNegative` (`stock_shortage_policy_service.dart:72`) مع خيار `clamp_to_zero` | إعداد مستقل `recipe_shortage_policy` افتراضيه `block` ولا يقبل `clamp_to_zero`. يُوقف الهجين (س2). |
| C3 | مرتجع بعد التحضير: **رد مالي دون إعادة الخام** (§12) | المرتجع يعيد الخامات تلقائياً (`returns_repository_impl.dart:635-639`)، ويحرسه `return_no_auto_deplete_test.dart:87-96` | مرتجع المعادلة لا يحرّك الخامات افتراضياً، وقيده: مدين مردودات / دائن نقدية، **بلا** عكس COGS. ويبقى «الإلغاء قبل الاستهلاك» عكساً كاملاً (`sales_actions_dao.dart:260-266`). يُعدَّل الاختبار البنيوي بقرار موثق. |
| C4 | الأحجام متغيرات أو أصناف مستقلة (§2) | الأحجام مجموعة إضافات سعرية (`modifier_management_widget.dart:128`) | الأحجام تصبح أصنافاً أبناء (ب-3). يلزم ترحيل يدوي/معالج للعملاء الذين عرّفوا «الحجم» كإضافة. |
| C5 | إصدارات معتمدة تحفظ التاريخ (§2، §13) | `updateBOM` يحذف ويعيد الإدراج (`manufacturing_dao.dart:229`) | `recipe_versions` + `recipe_version_lines`. `bom_components` تبقى «إسقاطاً» للإصدار المعتمد الحالي حتى لا تنكسر أوامر الإنتاج. |
| C6 | الترحيل ذري مع فحص الرصيد قبله (§7) | وضع العميل يطبع ثم يرحّل على الخادم لاحقاً (`sales_transaction_orchestrator.dart:1028-1039,1162`) | فحص مسبق محلي من الأرصدة المخبأة. والخادم لا يرفض بيعاً **أوفلاين مدفوعاً**، بل يرحّله مع وسم «نقص متأخر» وتقرير استثناء (س4). |
| C7 | لا قيد مزدوج (§11) | دائن الخامات 1136 دائماً (أ-3 #2) | الدائن حسب نوع المكوّن `inventoryAccountPurposeForProduct` (`accounting_dao_reads.dart:35-36`)، مع تجميع الأرجل حسب الحساب (المصنع جاهز `journal_entry_factory.dart:283-288`). |

### ب-2 نموذج البيانات: ترحيل واحد مجمّع v201

**المبدأ:** الكيانات الجديدة **جداول SQL خام** على سابقة v200 (`product_locations` في `warehouse_locations_schema.dart:183-209`) وv180 (`manufacturing_v180_dao.dart:27-47`)، فلا تحتاج codegen. **أعمدة Drift** تُضاف فقط للجداول الساخنة التي يقرأها الكود المكتوب (products، sales_invoice_items، bill_of_materials، sale_bom_consumptions). المجموع **دورة codegen واحدة (≈2h45m)**. PostgreSQL بلا `onUpgrade`، فالـ DDL يُستدعى أيضاً عند الإقلاع كما في `ensureInventoryLocationsV200` (`warehouse_locations_schema.dart:17-23`). الخطوة تُضاف في `epoch_3_v196_v205.dart` بعد `:54-59`، و`schemaVersion` يصبح 201 (`database.dart:669`)، ويُحدَّث `schema_version_limit.dart` وسجل `database_schema_history.dart`.

**خريطة الكيانات:**

| الكيان | التنفيذ | نوع التغيير |
|---|---|---|
| Item | `products` + أعمدة: `consumption_mode`, `semi_finished_mode`, `family_id`, `variant_parent_id`, `variant_label` | Drift (codegen) |
| ItemVariant | صنف ابن: `products.variant_parent_id` يشير للصنف الرئيسي | Drift |
| ItemFamily | جدول خام `item_families` | خام |
| Recipe | `bill_of_materials` + `recipe_kind`, `base_bom_id`, `current_version_id` | Drift |
| RecipeVersion / RecipeLine | جداول خام `recipe_versions` و`recipe_version_lines` | خام |
| RecipeAssignment | جداول خام `recipe_assignments` (صنف/حجم ← معادلة + معامل) و`recipe_assignment_overrides` | خام |
| ModifierEffect | جدول خام `modifier_item_effects` | خام |
| الإضافات على سطر البيع | `sales_invoice_items.modifiers_json`، و`recipe_version_id` | Drift |
| SalesRecipeSnapshot | جدول خام `sale_recipe_snapshots` | خام |
| InventoryConsumption | `sale_bom_consumptions` + `snapshot_id`, `component_path`, `source`, `recipe_version_id`, `inventory_account_id` | Drift |
| MaterialIssue / ProductionReceipt | **ليست في v201**: §10 تصميمه معلّق. تُضاف لاحقاً جداول خام في v202 بلا codegen | خام لاحقاً |

**DDL — SQLite** (الأعمدة عبر `_dmAddColumns` لتكون idempotent، كما في `warehouse_locations_schema.dart:43-47`):

```sql
-- products (Drift columns; declared in product_tables.dart too)
ALTER TABLE products ADD COLUMN consumption_mode TEXT NOT NULL DEFAULT 'self';      -- self|recipe|none
ALTER TABLE products ADD COLUMN semi_finished_mode TEXT NOT NULL DEFAULT 'deduct_stock'; -- deduct_stock|explode
ALTER TABLE products ADD COLUMN family_id INTEGER NULL;          -- item_families.id (raw => no FK)
ALTER TABLE products ADD COLUMN variant_parent_id INTEGER NULL REFERENCES products(id);
ALTER TABLE products ADD COLUMN variant_label TEXT NULL;
CREATE INDEX IF NOT EXISTS idx_products_variant_parent ON products(variant_parent_id);
CREATE INDEX IF NOT EXISTS idx_products_family ON products(family_id);

-- bill_of_materials (Drift)
ALTER TABLE bill_of_materials ADD COLUMN recipe_kind TEXT NOT NULL DEFAULT 'standalone'; -- standalone|basic
ALTER TABLE bill_of_materials ADD COLUMN base_bom_id INTEGER NULL REFERENCES bill_of_materials(id);
ALTER TABLE bill_of_materials ADD COLUMN current_version_id INTEGER NULL;  -- recipe_versions.id

-- sales_invoice_items (Drift)
ALTER TABLE sales_invoice_items ADD COLUMN modifiers_json TEXT NULL;   -- [{itemGid,name,group,price,level}]
ALTER TABLE sales_invoice_items ADD COLUMN recipe_version_id INTEGER NULL;

-- sale_bom_consumptions (Drift)
ALTER TABLE sale_bom_consumptions ADD COLUMN snapshot_id INTEGER NULL;
ALTER TABLE sale_bom_consumptions ADD COLUMN component_path TEXT NULL;  -- "soldProductId>semiId>rawId"
ALTER TABLE sale_bom_consumptions ADD COLUMN source TEXT NOT NULL DEFAULT 'recipe'; -- recipe|modifier|semi_stock
ALTER TABLE sale_bom_consumptions ADD COLUMN recipe_version_id INTEGER NULL;
ALTER TABLE sale_bom_consumptions ADD COLUMN inventory_account_id INTEGER NULL;

-- raw tables (sync columns as in product_locations)
CREATE TABLE IF NOT EXISTS item_families (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT UNIQUE,
  code TEXT, name TEXT NOT NULL, notes TEXT, is_active INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  last_modified_at INTEGER, deleted_at INTEGER, origin_client_id TEXT,
  row_version INTEGER NOT NULL DEFAULT 0);

CREATE TABLE IF NOT EXISTS recipe_versions (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT UNIQUE,
  bom_id INTEGER NOT NULL REFERENCES bill_of_materials(id),
  version_no INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'draft', -- draft|approved|retired
  base_quantity REAL NOT NULL DEFAULT 1, output_unit TEXT,
  effective_from INTEGER, approved_by INTEGER REFERENCES users(id), approved_at INTEGER,
  created_by INTEGER REFERENCES users(id), change_note TEXT,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  last_modified_at INTEGER, deleted_at INTEGER, origin_client_id TEXT,
  row_version INTEGER NOT NULL DEFAULT 0,
  UNIQUE(bom_id, version_no));
CREATE UNIQUE INDEX IF NOT EXISTS idx_recipe_versions_one_approved
  ON recipe_versions(bom_id) WHERE status = 'approved' AND deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS recipe_version_lines (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT UNIQUE,
  version_id INTEGER NOT NULL REFERENCES recipe_versions(id),
  line_key TEXT NOT NULL,                       -- stable key targeted by modifiers/overrides
  component_product_id INTEGER NOT NULL REFERENCES products(id),
  quantity REAL NOT NULL, unit TEXT, quantity_in_base REAL NOT NULL DEFAULT 1,
  wastage_percent REAL NOT NULL DEFAULT 0,
  semi_finished_mode TEXT NULL,                 -- NULL = product default
  source_warehouse_id INTEGER NULL REFERENCES warehouses(id),
  source_location_id INTEGER NULL,              -- warehouse_locations.id
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  last_modified_at INTEGER, deleted_at INTEGER, origin_client_id TEXT,
  row_version INTEGER NOT NULL DEFAULT 0,
  UNIQUE(version_id, line_key));
CREATE INDEX IF NOT EXISTS idx_rvl_version ON recipe_version_lines(version_id);
CREATE INDEX IF NOT EXISTS idx_rvl_component ON recipe_version_lines(component_product_id);

CREATE TABLE IF NOT EXISTS recipe_assignments (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT UNIQUE,
  product_id INTEGER NOT NULL REFERENCES products(id),     -- item or variant
  bom_id INTEGER NOT NULL REFERENCES bill_of_materials(id),
  quantity_factor REAL NOT NULL DEFAULT 1,                 -- size scaling of a basic recipe
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  last_modified_at INTEGER, deleted_at INTEGER, origin_client_id TEXT,
  row_version INTEGER NOT NULL DEFAULT 0);
CREATE UNIQUE INDEX IF NOT EXISTS idx_recipe_assign_product
  ON recipe_assignments(product_id) WHERE is_active = 1 AND deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS recipe_assignment_overrides (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT UNIQUE,
  assignment_id INTEGER NOT NULL REFERENCES recipe_assignments(id),
  action TEXT NOT NULL,              -- qty|replace|remove|add
  line_key TEXT NULL, component_product_id INTEGER NULL REFERENCES products(id),
  quantity REAL NULL, unit TEXT NULL, quantity_in_base REAL NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  last_modified_at INTEGER, deleted_at INTEGER, origin_client_id TEXT,
  row_version INTEGER NOT NULL DEFAULT 0);

CREATE TABLE IF NOT EXISTS modifier_item_effects (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT UNIQUE,
  modifier_item_id INTEGER NOT NULL REFERENCES modifier_items(id),
  scope_product_id INTEGER NULL REFERENCES products(id),  -- NULL = applies to every linked item
  effect_type TEXT NOT NULL,     -- add|remove|replace|qty_change|price_only
  target_line_key TEXT NULL, target_component_id INTEGER NULL REFERENCES products(id),
  component_product_id INTEGER NULL REFERENCES products(id),
  quantity REAL NULL, unit TEXT NULL, quantity_in_base REAL NOT NULL DEFAULT 1,
  quantity_level TEXT NULL,      -- L|M|H maps OptionQuantityLevel
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  last_modified_at INTEGER, deleted_at INTEGER, origin_client_id TEXT,
  row_version INTEGER NOT NULL DEFAULT 0);
CREATE INDEX IF NOT EXISTS idx_mie_item ON modifier_item_effects(modifier_item_id);

CREATE TABLE IF NOT EXISTS sale_recipe_snapshots (
  id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT NOT NULL UNIQUE, -- UUIDv5(saleGid, lineGid)
  sale_invoice_id INTEGER NOT NULL REFERENCES sales_invoices(id),
  sale_invoice_item_id INTEGER NOT NULL REFERENCES sales_invoice_items(id),
  product_id INTEGER NOT NULL REFERENCES products(id),
  recipe_version_id INTEGER NULL, sold_qty_base REAL NOT NULL,
  resolved_json TEXT NOT NULL,   -- final resolved tree after size/modifiers/explode
  estimated_cost REAL NOT NULL DEFAULT 0, actual_cost REAL NOT NULL DEFAULT 0,
  shortage_flag INTEGER NOT NULL DEFAULT 0,   -- late shortage on offline-queued sale
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  UNIQUE(sale_invoice_item_id));
CREATE INDEX IF NOT EXISTS idx_srs_invoice ON sale_recipe_snapshots(sale_invoice_id);
```

**DDL — PostgreSQL:** هي نفسها، مع ثلاثة استبدالات:
- `INTEGER PRIMARY KEY AUTOINCREMENT` يصبح `SERIAL PRIMARY KEY`.
- `INTEGER ... DEFAULT (strftime('%s','now'))` يصبح `BIGINT NOT NULL DEFAULT EXTRACT(EPOCH FROM NOW())::bigint`، و`last_modified_at/deleted_at/approved_at/effective_from` تصبح `BIGINT`.
- `REAL` يصبح `DOUBLE PRECISION` في أعمدة `ALTER TABLE` على جداول Drift (كما في `warehouse_locations_schema.dart:44`)، و`ADD COLUMN IF NOT EXISTS`.

الفهارس الجزئية `WHERE ...` مدعومة في الطرفين. ولو استُعملت أعمدة boolean على PG تبقى `INTEGER` كما في `product_locations` (`warehouse_locations_schema.dart:203`)، تفادياً لعدم تطابق الأنواع.

**الترحيل (backfill) داخل v201:**
1. لكل BOM: `recipe_versions(version_no=1, status='approved')`، وسطورها من `bom_components` مع `line_key = 'L'||id`، ثم `current_version_id`.
2. `products.consumption_mode='recipe'` لكل منتج تام عليه BOM نشطة `auto_deplete_on_sale=1 AND depletion_policy='always_auto_deplete'`. أما `prefer_finished_stock` فيبقى `self` ويُسجَّل في تقرير الترحيل (س2).
3. لا تغيير على البيانات المالية التاريخية.

**تسجيل الجداول الخام الستة للمزامنة.** يتطلب كل جدول نفس نقاط التسجيل التي تمر بها `product_locations`، وهي **≈10 مواضع**: `delta_pull_service.dart:124,361,473`، `delta_pull_reconcile.dart:27`، `api_sync_pull_tables.dart:81,240`، `database.dart:750`، `id_namespace_service.dart:110`، `offline_sync_worker_replay_admin.dart:317`، `database_pg_parity.dart:402`، مع interceptor وserver proxy. `sale_recipe_snapshots` append-only مثل `sale_bom_consumptions` (`sales_purchase_tables.dart:674`)، والإعدادات والمعادلات «master data» تُسحب للأجهزة.

**إعدادات بلا DDL** (جدول `settings`): `recipes_v1_enabled` (مفتاح ميزة، افتراضه `false` في التركيبات القائمة)، و`recipe_shortage_policy` (`block`)، و`recipe_return_restock` (`never`)، و`semi_finished_default_mode` (`deduct_stock`).

### ب-3 الأحجام: متغيرات أم أصناف مستقلة

- **التوصية: صنف ابن لكل حجم.** صف في `products` مع `variant_parent_id` و`variant_label`، فيكون لكل حجم كود وباركود وسعر ورصيد وضريبة خاصة به. بهذا يعمل **كل** شيء قائم دون مساس: سطر الفاتورة (`productId`)، والمخزون، والباركود (`ProductBarcodes`)، والتقارير، والمزامنة.
- **«أحجام كأصناف مستقلة»** = أصناف بلا `variant_parent_id` لكنها تشترك في `family_id`. الفرق للواجهة والتقارير فقط.
- **الصنف الرئيسي** يُعلَّم `consumption_mode='none'` ويُخفى من البيع المباشر. نقره في POS يفتح منتقي الحجم ثم الإضافات (`ModifierSelectionDialog`).
- **المعادلة:** الحجم يملك معادلة مستقلة، أو يستعمل `recipe_assignments` إلى معادلة أساس (`recipe_kind='basic'`) بمعامل كمية وتعديلات سطرية.
- **مرفوض: `product_units`.** الوحدات تحويلات إلى وحدة الأساس، ومعاملها يضرب كمية المخزون نفسه (`sales_mutations_dao.dart:403-408`). الحجم الكبير ليس 1.5 «كوب صغير».

### ب-4 محرك الاستهلاك `RecipeConsumptionService`

**الموقع:** `lib/data/database/daos/recipe_consumption_dao.dart` (امتداد على `AppDatabase` مثل باقي الـ DAOs)، مع نماذج نقية في `lib/domain/recipes/`. يُستدعى من موضعين، كلاهما داخل المعاملة المفتوحة:
1. `sales_transaction_orchestrator.dart:381-434` مكان `applyAutoDepleteForSale`.
2. `api_sales_post_support.dart:252-301` على الخادم.

`applyAutoDepleteForSale` يبقى غلافاً للتوافق حين `recipes_v1_enabled=false`.

**الخطوات** (بترتيب §6 حرفياً):
1. **Resolve.** لكل سطر: الصنف ← (حجم؟) ← `recipe_assignments` أو BOM الصنف ← `current_version_id` المعتمد. إن لم يوجد إصدار معتمد لصنف `consumption_mode='recipe'` فـ **الترحيل يُمنع** (§13).
2. **Size.** يُطبَّق `quantity_factor` ثم overrides التعيين.
3. **Substitutions/removals.** من `modifiers_json` ← `modifier_item_effects` (`remove/replace/qty_change`) على `line_key` أو `target_component_id`. والحذف لا ينزل تحت الصفر (§6).
4. **Additions.** `add` لخامة أو نصف مصنع.
5. **Explode.** لكل مكوّن نصف مصنع: `semi_finished_mode` السطر، وإلا الصنف، وإلا الإعداد العام. إن كان `explode` ينزل تكرارياً (عمق ≤5، و`visited` على مستوى المسار). الخصم يقع على **إحدى** الطبقتين فقط (قاعدة منع الازدواج §8).
6. **Units & wastage.** `quantity × quantity_in_base × (1+wastage%)` بوحدة الأساس. ووحدة غير قابلة للتحويل تُمنع عند **الاعتماد** لا عند البيع.
7. **× sold_qty_base** (`quantity × quantityInBase` كما في `sales_transaction_orchestrator.dart:394-395`).
8. **Aggregate & check.** تجميع الطلب لكل (صنف، مستودع) على مستوى **الفاتورة كلها**، ثم قفل الصفوف (`FOR UPDATE` على PG كما في `inventory_dao.dart:174-186`) ثم الفحص. عند النقص يُرمى `RecipeShortageException` مع **بيان كامل**: الصنف، المطلوب، المتاح، المستودع، الموقع، ومسار المكوّن.
9. **Deduct.** `adjustStock(type: 'sale_recipe_consume')` لكل ورقة.
10. **Persist.** `sale_recipe_snapshots` (الشجرة النهائية) + `sale_bom_consumptions` لكل ورقة مع `component_path/source/recipe_version_id/inventory_account_id` + `sales_invoice_items.recipe_version_id`.
11. **Return.** `cogsBreakdown` مجمّع حسب الحساب، و`coveredSaleItemIds` لمصنع القيد الحالي (`journal_entry_factory.dart:283-297`).

**Idempotency:**
- معرّف اللقطة `UUIDv5(saleGlobalId, saleLineGlobalId)`، ومعرّف صف الاستهلاك `UUIDv5(saleGlobalId, path, seq)` امتداداً لـ `UuidV7.deriveConsumptionGlobalId` (`manufacturing_dao.dart:1285-1289`). إعادة المحاولة تصطدم بالـ unique فتُلغى المعاملة.
- المسار الأعلى يرجع الفاتورة الموجودة بالـ `globalId` (`api_sales_handler.dart:103-139`)، فلا يصل الطلب للمحرك أصلاً.
- «المهمة الموثوقة» = الصندوق الصادر القائم (`sales_transaction_orchestrator.dart:1028-1039`) + كاش `x-idempotency-key` (`api_sales_handler.dart:84-101`). **لا جدول جديد.**
- «الاستعلام عن الحالة قبل إعادة المحاولة» = إعادة POST بنفس المعرّف، فيُرجع `duplicate:true`.

**الأداء:** كاش للإصدار المحلول لكل `(product, version)` داخل المعاملة، وقراءات مجمّعة `IN (...)`. هدف القبول: فاتورة من 50 سطراً بمعادلات بمستويين في أقل من 300ms على SQLite **(يحتاج قياس)**.

**الخادم:** يُضاف إلى `SyncSaleItem` حقل `modifiers` (gids) و`lineGlobalId` (`sync_dtos.dart:2-41`). ويُضاف `RecipeShortageException` إلى خريطة 422 (`api_sales_handler.dart:394-406`). وللبيع المرسَل أوفلاين (`x-offline-queued`، `:227`) يُطبَّق قرار س4.

### ب-5 محرك أثر الإضافات

- **الواجهة الإدارية:** تبويب «الأثر المخزني» داخل بطاقة عنصر الإضافة في `modifier_management_widget.dart`، وأنواعه: إضافة مادة، حذف مكوّن، استبدال، تعديل كمية، سعر فقط.
- **النطاق:** الافتراضي عام، والاستثناء لكل صنف (`scope_product_id`).
- **مستوى الكمية** (قليل/بدون/كثير، `selected_modifier.dart:12-55`) يُربط بمعاملات (مثلاً L=0.5، M=0 «بدون»، H=1.5) عبر `quantity_level`. ملاحظة: التسمية الحالية تعرض `medium` بنص «بدون» (`selected_modifier.dart:23`)، وهذا يجب توثيقه قبل الربط.
- **التخزين على السطر:** `modifiers_json` يُبنى من `CartItemEntity.modifiers` (`cart_item_entity.dart:31`)، ويبقى `note` كما هو للطباعة والمطبخ (`cart_note_helpers.dart:29-39`).
- **التحقق:** حدود المجموعة القائمة `min_select/max_select/is_required` تُفرض عند الترحيل أيضاً لا في الواجهة فقط (§13 «إضافتان متعارضتان»).

### ب-6 الإصدارات والاعتماد

- **الحالات:** `draft → approved → retired`. وإصدار معتمد واحد لكل معادلة (فهرس جزئي فريد).
- **تعديل المعتمد** ينشئ مسودة جديدة بنسخ السطور. الاعتماد يتطلب صلاحية `recipe_approve` ويُشغّل التحقق: لا دوران عبر كل الإصدارات المعتمدة (توسيع `bom_validation.dart:65-87` إلى الـ DAO)، والوحدات قابلة للتحويل، والمكوّنات نشطة وغير محذوفة، والكميات > 0.
- **عند الاعتماد:** تقاعد الإصدار السابق، وتحديث `current_version_id`، وإعادة كتابة `bom_components` كإسقاط ليبقى `startProduction` (`manufacturing_dao.dart:369-473`) دون تغيير.
- **الفواتير السابقة لا تتأثر**، لأن `sale_recipe_snapshots` و`recipe_version_id` محفوظان (§13 «تعديل معادلة بعد فواتير»).

### ب-7 القيود المحاسبية

لا حسابات جديدة في MVP. الحسابات المعاد استعمالها من `accounting_dao_reads.dart:564-615`:

| الحدث | مدين | دائن | ملاحظة |
|---|---|---|---|
| بيع صنف بمعادلة | `cogs` 5211 | حساب كل مكوّن حسب نوعه: `raw_materials` 1131 للخامة، و`inventory` 1136 للعام/نصف المصنع | تجميع حسب الحساب. وسطر المنتج التام يُستثنى (قائم `journal_entry_factory.dart:340-345`) |
| بيع صنف مصنع مسبقاً (`self`) | 5211 | 1136 | المسار الحالي بلا تغيير |
| مرتجع بعد التحضير (C3) | `sales_return` 4211 | نقدية/ذمم | **لا** عكس COGS ولا حركة خامات |
| إلغاء قبل الاستهلاك (void) | المخزون حسب الحساب | 5211 | القائم (`sales_actions_dao.dart:235-266`) مع إصلاح الحساب |
| صرف خام لأمر / تحميل / استلام | 1133 / 1131، و1133 / 5138، و1136 / 1133 | — | القائم. الإصلاح حسب النوع مذكور في [manufacturing_analysis.md](manufacturing_analysis.md) §ج-2 |

**أغراض حسابات مقترحة للمرحلة (ii) فقط:** `semi_finished_inventory` (اختياري، وإلا 1136)، و`production_loss` لهالك غير طبيعي (أو 6216).

**التقديري مقابل الفعلي:** `sale_recipe_snapshots.estimated_cost` (من آخر شراء، للعرض) و`actual_cost` (WAC المستهلك). الفرق للتقرير فقط، **لا قيد** له.

### ب-8 قواعد المرتجعات

1. **إلغاء قبل الترحيل** (سلة/طلب معلق): لا حركة. قائم، لأن السلة والطاولة لا تحرّك مخزوناً.
2. **إلغاء فاتورة مرحّلة قبل التحضير:** عكس موثق للخامات بالتكلفة المجمّدة. قائم (`sales_actions_dao.dart:260-266`)، ويُربط بحالة المطبخ إن وُجدت (س5).
3. **مرتجع بعد التحضير:** رد مالي فقط. `reverseSaleConsumption` لا يُستدعى لصنف `consumption_mode='recipe'` إلا إذا اختار مستخدم بصلاحية «إرجاع للمخزون» (منتج مغلق مثلاً). ويُسجَّل `reversed_by_return_id` بلا حركة لمنع ازدواج إرجاع لاحق.
4. **الربط بالأصل وسقف الكمية:** قائمان. يُضاف اختبار للمعادلة.

### ب-9 الصلاحيات الجديدة

تُسجَّل الأكواد في `permission_codes.dart` و`permission_master_entries_*` و`role_grant_matrix.dart` و`permission_enforcement_registry.dart`، وكلها بلا DDL:
- `recipe_view`، و`recipe_edit_draft`، و`recipe_approve`، و`recipe_change_consumption_mode`، و`recipe_change_issue_location`، و`recipe_view_cost`.
- لاحقاً: `mfg_close_order` و`stock_adjust_recipe`.
- ويبقى إلغاء الفاتورة المرحلة بصلاحية الإلغاء القائمة.
- **الكاشير لا يملك تجاوز النقص ولا تغيير طريقة الاستهلاك** (§14).

---

## (ج) الخطة المرحلية والجهد

افتراضات التقدير: جلسة = 2 ساعة عمل وكيل/مطور. codegen واحد ≈ 2h45m ≈ 1.4 جلسة (وقت آلة، محسوب في WP1). «المسار» = تيار عمل متوازٍ (حتى 3). اليوم = 3 جلسات لكل مسار.

### ج-1 المستوى (i) — MVP

| WP | النطاق | الملفات المرجّحة | يعتمد على | جلسات | ساعات | متوازٍ؟ | الاختبارات المسلَّمة |
|---|---|---|---|---|---|---|---|
| WP0 | تثبيت القرارات (أسئلة د) + ADR قصير + تجميد DDL | `.agents/qa/` و`docs/` | — | 1 | 2 | لا (بوابة) | — |
| WP1 | ترحيل v201: DDL للطرفين، وأعمدة Drift، و**codegen واحد**، وbackfill، وتسجيل 6 جداول للمزامنة، وparity، و`schema_version_limit` | `tables/product_tables.dart`، `manufacturing_assets_tables.dart`، `sales_purchase_tables.dart`، `migrations/epoch_3_v196_v205.dart`، `recipes_schema.dart` (جديد)، `database.dart`، `database_pg_parity.dart`، `delta_pull_*.dart`، `api_sync_pull_tables.dart`، `id_namespace_service.dart` | WP0 | 5.5 | 11 | **لا** | ترحيل من v200 بأرضية حقيقية، وPG parity (`test/integration_pg/`)، و`audit_b_backup_restore_test`، وحراس المزامنة البنيوية |
| WP2 | نطاق المعادلات: الإصدارات والاعتماد والتحقق (دوران/وحدات) وإسقاط `bom_components` وrepository وuse cases | `daos/recipes_dao.dart` (جديد)، `domain/recipes/*`، `manufacturing_repository_impl.dart` | WP1 | 4 | 8 | نعم (A) | unit: الاعتماد والتقاعد والإسقاط؛ AT-05، AT-09 |
| WP3 | الأحجام والعائلات: الصنف الابن، ومنتقي الحجم في POS، وبطاقة الصنف، و`recipe_assignments` | `item_card_picpos/*`، `pos/widgets/*`، `cart_controller.dart` | WP1 | 4 | 8 | نعم (B) | widget: منتقي الحجم؛ AT-01 (جزء) |
| WP4 | أثر الإضافات: `modifier_item_effects`، ونافذة الإدارة، و`modifiers_json` على السطر، و`SyncSaleItem.modifiers` | `modifier_management_widget.dart`، `database_misc_dao_methods.dart`، `sales_transaction_orchestrator.dart:75-95`، `sync_dtos.dart`، `api_sales_handler.dart:145-` | WP1 | 4 | 8 | نعم (C) | unit: تسلسل الإضافات؛ عقد المزامنة (`modifiers_sync_contract_test`) |
| WP5 | **محرك الاستهلاك** (ب-4): حل وتفكيك وتجميع وبيان نقص وخصم ولقطة؛ ودمجه في المسار المستقل والخادم خلف `recipes_v1_enabled`؛ وإنهاء الخصم المزدوج (C1) | `recipe_consumption_dao.dart` (جديد)، `manufacturing_dao.dart:1132-1341`، `sales_transaction_orchestrator.dart:358-434`، `api_sales_post_support.dart:252-301`، `api_sales_handler.dart:394-406`، `sales_mutations_dao.dart:409-441` | WP2، WP3، WP4 | 6 | 12 | **لا** (مسار حرج) | AT-01، AT-02، AT-03، AT-04، AT-06، AT-07 |
| WP6 | المرتجعات والإلغاء (C3، ب-8)، وتعديل الاختبار البنيوي بقرار | `returns_repository_impl.dart:628-662`، `sales_actions_dao.dart:235-266`، `test/structural/return_no_auto_deplete_test.dart` | WP5 | 2 | 4 | نعم مع WP7 | AT-08 + سقف الكمية |
| WP7 | المحاسبة: دائن حسب نوع المكوّن (C7)، والقيد على الخادم من `sale_bom_consumptions` حسب الحساب | `journal_entry_factory.dart:283-378`، `accounting_autopost_cash_sale_dao.dart:381-417`، `manufacturing_dao.dart:1165-1177` | WP5 | 2 | 4 | نعم مع WP6 | AT-10 + golden لشكل القيد لبيع بلا معادلة |
| WP8 | الواجهات: قائمة المعادلات والإصدارات، وبطاقة المعادلة (§5)، وشجرة المعادلة، وتصنيف الصنف في بطاقة الصنف، وحالات فارغة ورسائل | `manufacturing_picpos/*` (تبويب «المعادلات»)، `bom_dialog.dart`، `item_card_picpos/*` | WP2 | 5 | 10 | نعم (A بعد WP2) | widget: إنشاء مسودة ثم اعتماد ثم تعديل يُنتج إصداراً |
| WP9 | تقارير MVP (ج-5) | `manufacturing_dao.dart:1474-1600`، `reports_picpos/screens/*`، `manufacturing_picpos/reports_tab.dart` | WP5 (بيانات) | 4 | 8 | نعم (B/C) | query tests لكل تقرير |
| WP10 | الصلاحيات (ب-9) والحراسة على الواجهة والمستودع | `permission_codes.dart`، `permission_master_entries_*`، `role_grant_matrix.dart`، `permission_enforcement_registry.dart`، `manufacturing_permission_gate.dart` | WP2 | 1.5 | 3 | نعم | widget/registry guards |
| WP11 | اختبارات القبول الـ 11 (MVP) والاستثنائية (ج-4)، ونسخ PG للحالات الحساسة | `test/integration/recipes/*`، `test/integration_pg/*` | يتدرج مع WP5–WP7 | 4 | 8 | جزئياً | — |
| WP12 | وضع العميل والأوفلاين (C6): فحص مسبق محلي، ومعالجة 422 للبيع المرسَل لاحقاً، ووسم «نقص متأخر» وتقرير استثناءات | `sales_transaction_orchestrator.dart:930-1050`، `api_sales_handler.dart:222-342`، `offline_sync_worker/*` | WP5، **س4** | 2.5 | 5 | نعم | client-mode: لا خصم مزدوج؛ إعادة إرسال أوفلاين |
| WP13 | انحدار شامل، وشاشة مساعدة/دليل، وملاحظات إصدار، وأداة «تشغيل جاف» للترحيل | `mfg_guide.dart`، docs | الكل | 2 | 4 | لا (نهاية) | تشغيل الحزمة كاملة |
| | **مجموع MVP** | | | **47.5** | **95** | | |

**المسار الحرج** (لا يُضغط): WP0 (1) ← WP1 (5.5) ← أطول WP2/3/4 (4) ← WP5 (6) ← WP6‖WP7 (2) ← بقية WP11 النهائية (4) ← WP13 (2) = **24.5 جلسة**.

### ج-2 المستوى (ii) — أوامر التصنيع والتفكيك وإعادة التعبئة (§10، والتصميم التفصيلي معلّق بنص المواصفة)

| WP | النطاق | جلسات | ساعات | يعتمد على |
|---|---|---|---|---|
| M-D | ورشة تصميم مع الفريق (شاشات §10 + §17 النقطة 5) وتجميد DDL لـ v202 (جداول خام، بلا codegen) | 1.5 | 3 | MVP-WP1 |
| M-I | سطور صرف المواد (`mfg_material_issues`): صرف جزئي وإضافي ومرتجع خامات، والحجز `reserved_quantity` | 4 + 2 | 12 | M-D |
| M-R | استلام إنتاج جزئي (`mfg_production_receipts`)، ونصف مصنع أو نهائي، ومخزن ناتج | 3 | 6 | M-I |
| M-W | الهالك (طبيعي على الوحدة، وغير طبيعي مصروف) والنواتج الثانوية | 3 | 6 | M-R |
| M-C | الإقفال والتسوية (`closed`)، والتكاليف الإضافية داخل الأمر، والفروقات، والقيد | 3 | 6 | M-R |
| M-X | تفكيك/تقطيع/إعادة تعبئة عام (تعميم `butchery_*` في `manufacturing_v180_dao.dart:204-411`) | 4 | 8 | M-D |
| M-Rep | تقرير أوامر التصنيع (مخطط/فعلي/هالك/فروقات) | 2 | 4 | M-C |
| M-T | الاختبارات، ومنها AT-12 | 3 | 6 | الكل |
| | **مجموع (ii)** | **25.5** | **51** | |

المسار الحرج: M-D ← M-I ← M-R ← M-C ← M-T ≈ 14.5 جلسة. وM-X وM-W وM-Rep متوازية.

### ج-3 المستوى (iii) — متقدم

| البند | جلسات | ساعات |
|---|---|---|
| استهلاك الدُفعات وتواريخ الصلاحية (FEFO) داخل المعادلة (`product_batches` قائم `product_tables.dart:226-246`) | 3 | 6 |
| الخصم على مستوى الموقع (bins: `location_stock` قائم `warehouse_locations_schema.dart:169-178`) | 2 | 4 |
| تحليل فروقات التكلفة المعيارية | 2 | 4 |
| خيار خصم عند مرحلة التحضير في المطبخ (KDS)، مع التنبيه أنه يخالف قرار §2 الحالي | 3 | 6 |
| استيراد/تصدير المعادلات Excel (امتداد `excel_service.dart:1341-1490`) | 2 | 4 |
| هندسة القائمة (ربحية × شعبية) | 2 | 4 |
| تخصيص المعادلة لكل فرع | 2 | 4 |
| خصم محلي كامل أوفلاين على العميل مع مطابقة لاحقة | 4 | 8 |
| **مجموع (iii)** | **20** | **40** |

### ج-4 خريطة اختبارات القبول §16 إلى اختبارات آلية

| AT | الاختبار في المواصفة | الملف المقترح | النوع | الأساس القائم |
|---|---|---|---|---|
| AT-01 | بيع صنف بمعادلة مباشرة وبأحجام متعددة | `test/integration/recipes/at01_sizes_direct_recipe_test.dart` | integration (SQLite) | `bom_sale_cogs_test.dart` |
| AT-02 | إضافة وحذف واستبدال مكوّنات، والتحقق من السعر والكمية | `at02_modifier_effects_test.dart` (مثال الحليب 240 مل ← شوفان 480 مل) | integration | `item_modifiers_on_invoice_test.dart` |
| AT-03 | استهلاك نصف مصنع جاهز ثم تفكيكه حسب الإعداد | `at03_semi_finished_modes_test.dart` | integration | — |
| AT-04 | منع ترحيل الفاتورة عند نقص نصف المصنع دون تحويل تلقائي | `at04_semi_finished_shortage_block_test.dart` (لا صف فاتورة، ولا حركة، ولا قيد؛ وبيان كامل) | integration | `manufacturing_production_e2e_test.dart:137-157` |
| AT-05 | منع دورة المعادلات والوحدات غير المتوافقة | `test/unit/recipes/at05_approval_validation_test.dart` | unit | `manufacturing_dao_cycle_guard_test.dart` |
| AT-06 | رصيد آخر وحدة مع عمليتي بيع متزامنتين | `test/integration_pg/at06_concurrent_last_unit_pg_test.dart` | PG integration | قفل `inventory_dao.dart:174-186` |
| AT-07 | إعادة طلب الترحيل بعد انقطاع الاتصال دون تكرار الخصم | `at07_retry_idempotent_test.dart` (POST مرتين بنفس `globalId`، ومرة بمفتاح idempotency؛ ثم إعادة تشغيل الصندوق الصادر) | integration (API) | `api_sales_handler.dart:84-139` |
| AT-08 | مرتجع مالي بعد التحضير دون إعادة الخام | `at08_return_no_restock_test.dart` + تعديل `return_no_auto_deplete_test.dart` | integration + structural | `go_blockers_void_bom_test.dart` |
| AT-09 | تعديل إصدار معادلة مع بقاء الفواتير السابقة كما هي | `at09_versioning_history_test.dart` | integration | — |
| AT-10 | مطابقة تكلفة المبيعات مع حركات تقييم المخزون | `at10_cogs_reconciliation_test.dart` (مجموع 5211 = Σ`consumed_qty×unit_cost_at_sale` = Σ قيمة الحركات؛ ولكل حساب 1131/1136) | integration | `picpos_bom_sale_endtoend_cogs_test.dart` |
| AT-11 | اختلاف الفرع والمستودع والموقع | `at11_branch_warehouse_location_test.dart` | integration | — |
| AT-12 | تصنيع جزئي وصرف واستلام وهالك وتسوية تكلفة (بعد التفصيل) | `test/integration/mfg_v2/at12_partial_manufacturing_test.dart` | integration — **المستوى (ii)** | `mfg_overhead_gl_e2e_test.dart` |

**حالات استثنائية إضافية (MVP):**
1. معادلة مسودة/متقاعدة فقط فالترحيل ممنوع.
2. مكوّن محذوف أو غير نشط.
3. نفس الخامة عبر مسارين تُجمع في فحص النقص.
4. العمق > 5.
5. بيع بالكرتونة ×12 يستهلك 12 معادلة (امتداد التعليق `sales_transaction_orchestrator.dart:386-395`).
6. حدود `min/max` للإضافات عند الترحيل.
7. حذف مكوّن لا ينزل تحت الصفر.
8. فترة محاسبية مغلقة (`inventory_dao.dart:188-201`).
9. وضع العميل: لا خصم محلي ولا خصم مزدوج على الخادم.
10. بيع أوفلاين يصل الخادم والرصيد ناقص، فيُوسم `shortage_flag` (حسب س4).
11. شكل القيد لبيع بلا معادلة **مطابق بايتياً** للحالي (golden).
12. نقص على الخادم يُرجع 422 لا 500.
13. مزامنة المعادلات والإصدارات للعميل.
14. أداء 50 سطراً.
15. ترحيل v201 على قاعدة فيها BOMs بسياستين.
16. مرتجع جزئي لسطر معادلة لا يتجاوز القابل للإرجاع.

### ج-5 «التقارير التجميعية»

**ما تعنيه المواصفة:** §3 تسمح بأن يكون للصنف الرئيسي أحجام بمعرّفات فريدة، أو أن تُعرَّف الأحجام كأصناف مستقلة، «ويمكن ربط الأصناف المستقلة بعائلة تحليلية مشتركة». و§14 تذكر تقرير «مبيعات العائلة» لـ «تجميع الأحجام والأصناف المستقلة». المقصود: تقرير يجمع كل أحجام «لاتيه» (أبناء الصنف الرئيسي **أو** أصناف مستقلة مربوطة بالعائلة نفسها) في سطر واحد، فيه الكمية والإيراد والتكلفة الفعلية والهامش، مع إمكان التوسع لكل حجم. ومثله استهلاك المواد مجمّعاً على مستوى العائلة.

**الموجود اليوم:**
- المبيعات حسب الفئة: `getSalesByCategory` (`sales_analytics_dao.dart:674`). الفئة تصنيف عرض وليست عائلة تحليلية.
- أعلى الأصناف: `getTopProductsReport` (`:303`).
- الاستهلاك: `getConsumptionReport` (`manufacturing_dao.dart:1474`).
- ربحية الأصناف: `getProductProfitabilityReport` (`:1557`). الشاشة `consumption_report_picpos_screen.dart:62,69`.
- ورقة تكلفة BOM وعائد التشفية (`manufacturing_picpos/reports_tab.dart:83-133`).

**المطلوب بناؤه:**

| التقرير | MVP؟ | المصدر |
|---|---|---|
| مبيعات العائلة (تجميع الأحجام والمستقلة، مع التوسع لكل حجم) | ✓ | `sales_invoice_items` ⋈ `products(family_id, variant_parent_id)`، مع COGS من `sale_bom_consumptions` |
| استهلاك المواد حسب الفرع والموقع والمادة والفترة (توسيع `getConsumptionReport` بالمصدر: معادلة/إضافة/نصف مصنع) | ✓ | `sale_bom_consumptions.source/component_path` |
| تكلفة المعادلة: تقديرية مقابل فعلية حسب الحجم والإضافات | ✓ | `sale_recipe_snapshots.estimated_cost/actual_cost` |
| شجرة المعادلة (المستويات والمكوّنات للإصدار المعتمد أو لإصدار محدد) | ✓ | `recipe_versions/lines` |
| تتبع الفاتورة: كل سطر ← اللقطة ← المكوّنات ← الحركات والقيد | ✓ | `sale_recipe_snapshots` ⋈ `sale_bom_consumptions` ⋈ `stock_movements(reference_type='sales_invoice')` |
| تقرير أوامر التصنيع (مخطط/فعلي/هالك/فروقات) | (ii) | `manufacturing_orders` + v202 |
| استثناءات النقص المتأخر (أوفلاين) | ✓ مع WP12 | `sale_recipe_snapshots.shortage_flag` |

### ج-6 المخاطر والتخفيف

| # | الخطر | الأثر | التخفيف |
|---|---|---|---|
| R1 | انحدار في مسار ترحيل POS الساخن (المسار المستقل والخادم) | فواتير مرفوضة أو قيود مختلة | مفتاح `recipes_v1_enabled` مع إبقاء المسار القديم؛ golden لشكل القيد؛ تفعيل تدريجي لكل تركيبة |
| R2 | ترحيل v201 + codegen + parity + تسجيل 6 جداول للمزامنة (≈10 مواضع لكل جدول) | فشل إقلاع، أو PG غير متطابق، أو جداول لا تصل الأجهزة | ترحيل واحد مجمّع، وDDL idempotent، وحراس بنيوية للتغطية، واختبار `integration_pg`، وتجربة على نسخة قاعدة عميل |
| R3 | قرار الأوفلاين مقابل سياسة المنع (C6) | بيع مدفوع يُرفض على الخادم، وdead-letters | حسم س4 قبل WP12، ووسم بدل الرفض للبيع المرسَل أوفلاين، وتقرير استثناء |
| R4 | تغيير سلوك العملاء الحاليين (C1/C3: الخصم والمرتجع) | فروقات أرصدة بعد التحديث | تقرير ترحيل + «تشغيل جاف» + تفعيل اختياري، ووثيقة للعميل |
| R5 | تمدد النطاق من §10 (معلّق) وأداء التفكيك التكراري | تأخير MVP وبطء الكاشير | فصل (ii) كلياً عن MVP بـ v202 خام بلا codegen، وكاش للإصدار المحلول، وقراءات مجمّعة، واختبار أداء |

### ج-7 الجدولة: ثلاثة سيناريوهات

**الأساس:** البدء الأحد 22/11/2026. أسبوع العمل من الأحد إلى الخميس. حتى 3 مسارات، و3 جلسات لكل مسار في اليوم. المدة = max(الجهد ÷ 9، المسار الحرج ÷ 3) + الاحتياطيات. معاملات الجهد: متفائل ×1.0، ومرجّح ×1.25، ومتشائم ×1.6.

| المستوى | متفائل | مرجّح | متشائم |
|---|---|---|---|
| (i) MVP — الجهد | 47.5 جلسة / 95 س | 59.4 / 119 س | 76 / 152 س |
| (i) — المدة | 9 أيام عمل (حرج 24.5÷3) | 13 يوماً (حرج 30.6÷3 + يومان لقرارات ومراجعة QA) | 19 يوماً (حرج 39.2÷3 + 3 أيام تأخر قرارات + يومان لإعادة DDL/codegen ثانٍ) |
| (i) — التسليم | **الأربعاء 2/12/2026** | **الثلاثاء 8/12/2026** | **الأربعاء 16/12/2026** |
| (ii) §10 — الجهد | 25.5 / 51 س | 31.9 / 64 س | 40.8 / 82 س |
| (ii) — المدة بعد MVP | 5 أيام | 7 أيام | 10 أيام |
| (ii) — التسليم | الأربعاء 9/12/2026 | الخميس 17/12/2026 | الأربعاء 30/12/2026 |
| (iii) — الجهد | 20 / 40 س | 25 / 50 س | 32 / 64 س |
| (iii) — المدة بعد (ii) | 3 أيام | 4 أيام | 6 أيام |
| (iii) — التسليم | الاثنين 14/12/2026 | الأربعاء 23/12/2026 | الخميس 7/1/2027 |
| **الإجمالي** | **93 جلسة / 186 س** | **116.3 / 233 س** | **148.8 / 298 س** |

**ما لا يقبل التوازي أو الضغط:**
1. WP0 ← WP1: الـ codegen دورة واحدة تسلسلية (2h45m آلة)، وأي تغيير DDL بعدها يعني دورة ثانية.
2. WP5 (المحرك): ملف واحد في المسار الساخن، ولا يُقسم بين مسارين دون تعارض دمج.
3. اختبارات القبول النهائية وانحدار WP13 بعد دمج كل شيء.
4. انتظار قرارات المالك (س1–س4) قبل WP1 وWP5 وWP12.
5. (ii) يبدأ بعد ورشة تصميم §10.

**المتوازي:** WP2‖WP3‖WP4، ثم WP8‖WP9‖WP10 مع WP5، ثم WP6‖WP7، وفي (ii) M-X‖M-W‖M-Rep.

---

## (د) أسئلة لصاحب المنتج ومدير المشروع (12)

الإجابة الموصى بها مكتوبة بالخط العريض. الأسئلة 1–5 هي نقاط §17 مجاباً عنها من الكود.

1. **(§17-1) مراجعة هيكل قاعدة البيانات وبطاقة الصنف والصلاحيات.** راجعناها (أ-1 وأ-2): الأحجام والعائلات والإصدارات وأثر الإضافات غير موجودة، والصلاحيات اثنتان فقط للتصنيع (`permission_codes.dart:818,821`). ← **نعتمد ترحيلاً واحداً v201 (ب-2) بالصنف الابن للحجم، وجداول خام للكيانات الجديدة، وست صلاحيات جديدة (ب-9). موافقة؟**
2. **(§17-2) طريقة التقييم والترحيل المحاسبي والرصيد السالب.**
   - التقييم: متوسط مرجّح **فقط** (`costing_method_service.dart:10-12,33-35`)، و FIFO للدفعات ترتيب انتقاء لا تقييم.
   - الترحيل: داخل معاملة الفاتورة (`sales_transaction_orchestrator.dart:333-336,454-481`؛ الخادم `api_sales_handler.dart:255-342`).
   - السالب: سياسة بثلاث طبقات (جهاز ← فرع ← عام) افتراضها `allowNegative` (`stock_shortage_policy_service.dart:9,72`)، مع علم لكل صنف وعلم قديم `enable_negative_sales` (`inventory_dao.dart:217-221`).

   ← **يبقى المتوسط المرجّح وحده. وللمعادلات سياسة مستقلة `recipe_shortage_policy=block` لا تتأثر بالسماح العام بالسالب ولا بعلم الصنف، ولا يتاح فيها `clamp_to_zero`.**
3. **(§17-3) هل ترحيل الفاتورة فوري أم يعمل أوفلاين أيضاً؟** الوضع المستقل فوري محلياً. وضع العميل يعمل أوفلاين: يحفظ محلياً بلا خصم (`sales_transaction_orchestrator.dart:1162`) ويرسل للخادم مع إعادة محاولة من الصندوق الصادر (`:1028-1039`)، والخصم والقيد على الخادم (`api_sales_handler.dart:322-342`). وضع المرآة يرفض البيع أوفلاين (`:158-160`). ← **نُبقي هذا النموذج: الخادم هو مصدر الحقيقة، والمحرك يعمل عنده للعميل. انظر س4 للنقص.**
4. **نقص المكوّنات لبيع أُنشئ أوفلاين ووصل الخادم لاحقاً.** المنع على الخادم يعني رفض بيع مدفوع ومطبوع. ← **(أ) فحص مسبق على العميل من الأرصدة المخبأة يمنع البيع إن ظهر نقص. (ب) الخادم لا يرفض البيع الموسوم `x-offline-queued`، بل يرحّله سالباً مع `shortage_flag` ويظهر في تقرير استثناءات للمدير. (ج) البيع المتصل يُمنع فوراً بـ 422.**
5. **(§17-4) الهالك والتقريب وتحويل الوحدات والصلاحية والدفعات.** القائم: هالك % لكل سطر، ووحدة نصية مع معامل `quantityInBase` (`manufacturing_assets_tables.dart:53-58`)، وبلا تقريب، والدفعات موجودة (`product_tables.dart:226-246`) لكن الاستهلاك لا يمسّها. ← **الحساب بوحدة الأساس وبدقة 6 خانات، والعرض بثلاث، ولا تقريب على الحركات. الوحدة تُختار من وحدات الصنف ويُمنع الاعتماد إن لم تُعرف للصنف. الدفعات والصلاحية في المستوى (iii).**
6. **(§17-5) شاشات التصنيع المسبق والتفكيك والإنتاج الجزئي والنواتج الثانوية.** ← **ورشة تصميم (M-D) بعد تسليم MVP، و MVP لا ينتظرها. والتفكيك يُبنى بتعميم محرك التشفية القائم.**
7. **صنف المعادلة: هل يُلغى خصم المنتج التام نفسه؟** (C1، الخصم المزدوج اليوم). ← **نعم: `consumption_mode='recipe'` يخصم المكوّنات فقط، ويُرحَّل الحالي `always_auto_deplete` إليه تلقائياً مع تقرير ترحيل.**
8. **مصير السياسة الهجينة `prefer_finished_stock`** (تخصم التام ثم تفكك الباقي تلقائياً، وهذا يخالف «لا تفكيك تلقائي»). ← **تُلغى. تُرحَّل إلى `self` (منتج مصنع مسبقاً) ويُمنع البيع عند نقصه. ومن أراد الخصم من الخامات يختار `recipe` صراحة.**
9. **المرتجع بعد التحضير مقابل الإلغاء قبله: ما الحد الفاصل؟** ← **الإلغاء (void) يعيد الخامات. المرتجع لا يعيدها افتراضياً، مع خيار «إرجاع للمخزون» بصلاحية للمنتجات المغلقة. وإن وُجدت حالة مطبخ «تم التحضير» فالإلغاء بعدها يُعامَل كمرتجع.**
10. **الأحجام: صنف ابن لكل حجم بكود وباركود وسعر ورصيد؟ وماذا نفعل بمن عرّف «الحجم» كإضافة اليوم؟** ← **نعم للصنف الابن، مع معالج تحويل اختياري من مجموعة إضافات اسمها «الحجم» إلى أبناء. ولا تحويل آلي صامت.**
11. **نطاق أثر الإضافة: عام لكل الأصناف المرتبطة أم لكل صنف؟** ← **عام افتراضياً، مع استثناء لكل صنف (`scope_product_id`). وخريطة «قليل/بدون/كثير» إلى 0.5/0/1.5 قابلة للتعديل، مع توضيح أن المستوى `medium` يُعرض اليوم بنص «بدون» (`selected_modifier.dart:23`).**
12. **الاعتماد والسريان: من يعتمد؟ وهل يلزم تاريخ سريان مستقبلي؟** ← **`recipe_approve` للمدير، والسريان فور الاعتماد في MVP، والتاريخ المستقبلي في (iii). وتعديل معادلة معتمدة يُنشئ مسودة دائماً.**

---

## (هـ) تقارير التقدم «أولاً بأول» والساعات مقابل التقدير

**الإيقاع:**
- عند نهاية كل جلسة (2 ساعة): سطر في السجل.
- يومياً في 3:00 م: ملخص الإنجازات أولاً، ثم العوائق.
- أسبوعياً يوم الخميس: منحنى burn-up والسيناريو الحالي (متفائل/مرجّح/متشائم) وتاريخ التسليم المحدّث.

**السجل** `.agents/qa/recipes_progress.md` (جدول واحد يُحدَّث):

| WP | التقدير (جلسات/س) | المستهلك (س) | المتبقي (س) | الحالة | آخر إنجاز | الدليل (commit/test) | AT مغطاة |
|---|---|---|---|---|---|---|---|
| WP5 | 6 / 12 | 7.5 | 5 | قيد التنفيذ | فحص نقص مجمّع مع بيان كامل | `abc1234`، `at04_…_test.dart` ✓ | AT-04 |

**قالب التقرير اليومي:**
```
تقرير اليوم <التاريخ> — منظومة المعادلات V1
1) أُنجز اليوم (أولاً بأول):
   - [WP5] <الإنجاز> — commit <sha> — اختبار <file> (نجح/فشل)
2) الساعات: اليوم <x> س | التراكمي <y> س من <z> س مقدّرة (<%>) | فرق التقدير <±h>
3) اختبارات القبول: <n>/12 ناجحة (قائمة AT)
4) عوائق/قرارات مطلوبة: <…>
5) غداً: <…>
```

**ما يُولَّد آلياً:**
- **من git:** اتفاقية trailers في رسالة كل commit: `WP: WP5` و`Hours: 2.0` و`AT: AT-04`. ثم أمر يجمعها حسب الحزمة ويقارنها بالتقدير:

  ```
  git log --since=2026-11-22 --format="%h|%ad|%(trailers:key=WP,valueonly)|%(trailers:key=Hours,valueonly)|%s" --date=short
  ```

  ويمكن توليد قسم «الإنجازات» من عناوين الـ commits مباشرة (مهارة `changelog-generator` مناسبة لهذا).
- **من الاختبارات:** `flutter test test/integration/recipes --reporter json` في CI، يُلخَّص إلى عدد الناجح/الفاشل لكل `at0N_*`، فيُحدَّث عمود «AT مغطاة». (لم يُشغَّل في هذا التحليل.)
- **المؤشرات:** نسبة الجهد المستهلك إلى المقدّر لكل حزمة. إن تجاوزت حزمة 125% من تقديرها يُرفع تنبيه ويُعاد تقدير السيناريو.
- **ما يبقى يدوياً:** القرارات، والعوائق، وتقدير «المتبقي».

---

## الخلاصة الرقمية

| المستوى | جلسات | ساعات (متفائل) | ساعات (مرجّح) | ساعات (متشائم) |
|---|---|---|---|---|
| (i) MVP | 47.5 | 95 | 119 | 152 |
| (ii) أوامر التصنيع §10 | 25.5 | 51 | 64 | 82 |
| (iii) متقدم | 20 | 40 | 50 | 64 |
| **الإجمالي** | **93** | **186** | **233** | **298** |

**أكبر 5 مخاطر:** R1 انحدار مسار ترحيل POS، وR2 ترحيل v201 والـ codegen والـ parity والمزامنة، وR3 الأوفلاين مقابل المنع، وR4 تغيّر سلوك العملاء الحاليين، وR5 تمدد §10 والأداء (ج-6).

**أكبر 5 تعارضات مع الكود الحالي:**
1. الخصم المزدوج لصنف المعادلة مع انحراف القيد: `sales_mutations_dao.dart:409-441` + `manufacturing_dao.dart:1209-1212` مقابل `journal_entry_factory.dart:340-345`.
2. المرتجع يعيد الخامات تلقائياً: `returns_repository_impl.dart:635-639`، ويحرسه `return_no_auto_deplete_test.dart:87-96`.
3. سياسة النقص الافتراضية `allowNegative` و`clamp_to_zero` والتفكيك الهجين التلقائي: `stock_shortage_policy_service.dart:72`، `manufacturing_dao.dart:1071-1080,1213-1249`.
4. لا تفكيك متعدد المستويات، ولا إصدارات، والتحرير يحذف التاريخ: `manufacturing_dao.dart:1039-1105,229`.
5. الإضافات نص حر لا يصل الخادم، والأحجام إضافات سعرية: `cart_note_helpers.dart:40-60`، `sync_dtos.dart:2-41`، `modifier_management_widget.dart:128`.

وأُضيف تعارض محاسبي سادس: دائن الخامات 1136 مقابل شرائها على 1131 (`manufacturing_dao.dart:1165-1177`، `purchase_dao.dart:141`).

**حدود التحقق:** كل ما سبق قراءة كود. لم يُشغَّل أي اختبار ولا بناء ولا codegen. البنود الموسومة **(يحتاج تحقق بالتشغيل)**: انحراف 1136 الكمي في أ-3 #1، و500 بدل 422 على الخادم، وهدف الأداء.
