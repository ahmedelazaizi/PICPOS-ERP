# SEC-4 — حراسة شاشات المخزون المحلية على سطح المكتب (العيب 324)

الفرع `lane/sec4` من `15b6fa7e`. لا commit. الحالة: **منجَز** ما عدا ما يُذكر في «لم يُصلَح» و«لم يُتحقَّق».

## 1. الجرد (ملف:سطر قبل التعديل) والحراسة قبل/بعد

الحراسة قبل: كلُّ ما يلي كان يقرأ القاعدة المحلية بلا `stock_view` ولا `inventory_view` ولا نطاق مستودع، عدا ما يُذكر.

| الشاشة | ما تعرضه | قبل | بعد |
|---|---|---|---|
| `inventory_picpos_screen.dart:142-161` تبويب «أرصدة المستودع» (جدول `StockBalancesTablePicpos`) | الأرصدة (أ) | لا شيء داخل الشاشة؛ الشريط الجانبي فقط (`nav_inventory_items.dart:125` بـ`inventory_view`) | `inventory_view` + قصّ على نطاق المستودع (الصفحات والكميات) |
| الشاشة نفسها: تبويب «حركة الأصناف» (`:416-484` ثم `StockMovementsTablePicpos`) | الحركات (ب) | **ظاهر لكل من يفتح الشاشة (حالة mahmoud)** | `stock_view` + قصّ الصفوف على النطاق (الملف الجديد `inventory_movements_tab_picpos.dart`) |
| الشاشة: KPIs وصف الملخّص `InventorySummaryRowPicpos` | عدّادات وقيمة/تكلفة مخزون (إجمالي SQL) | بلا حراسة | تُخفى بلا `inventory_view`؛ الملخّص الإجمالي يُخفى لمن نطاقه محصور؛ «تحت الحدّ» يُحسب من رصيد نطاقه |
| الشاشة: قائمة المستودعات `:235-266` | أسماء المستودعات | `allWarehousesProvider` (يحصر تخصيص المستخدم فقط، لا الفرع) | تُقصّ على النطاق (فرع+تخصيص) |
| `item_card_picpos_screen.dart:67` بطاقة الصنف | الرأس + نظرة عامة (إجمالي الرصيد) + «المستودعات» (أرصدة) | `inventory_view` للشاشة كلها، لا نطاق | `inventory_view` + الأرصدة والإجمالي من مستودعات النطاق (`ItemCardData.scopedTo`) |
| `item_card_tabs.dart:61-156` تبويب «الحركة» في بطاقة الصنف | الحركات (ب) | تحت `inventory_view` فقط | التبويب يُخفى بلا `stock_view`، والصفوف تُقصّ على النطاق |
| `warehouses_locations_picpos_screen.dart` / `warehouse_locations_providers.dart:29-37` قائمة المستودعات وبطاقتها | بيانات المستودعات | `warehouses_view` بلا نطاق (مستخدم فرع ب يرى مستودع فرع أ) | `warehouses_view` + `warehousesListProvider`/`warehouseByIdProvider` مقصورة على النطاق |
| `warehouse_card_picpos_screen.dart:205-219` عدد الأصناف وقيمة المخزون | أرصدة (أ) | `warehouses_view` فقط | `inventory_view` |
| `locations_tree_view.dart:57-87,199` عمود «الرصيد» لكل موقع | أرصدة (أ) | `warehouses_view` فقط | `inventory_view` وإلا «—» |
| `reports_picpos_catalog_sales_inventory.dart` «حركة الأصناف» (`inv_movement`) و«التحويلات بين الفروع» (`br_transfers`) | شاشة `StockMovementsScreen` (حركات) | **بلا `permission:`** (أي مستخدم فتحها من التقارير) | `stock_view` |
| الملف نفسه «تقرير المخزون الحالي» (`inv_current`) | أرصدة وقيم | بلا `permission:` | `inventory_view` |
| `nav_inventory_items.dart:73-132`، `auth_providers.dart:1040-1044` | مداخل الشريط الجانبي | محروسة سلفاً (`stockMovements`↔`stock_view`، الباقي `inventory_view`) | بلا تغيير |
| تقارير المخزون المتفرقة `low_stock/expired/near_expiry` | `currentStock` للصنف (إجمالي) | `reports_inventory` | **بلا تغيير** (انظر «لم يُصلَح») |

نتائج بحث الشاشات/المساعد: فحصتُ `lib/**` عن قراءات `stockMovements`/`inventoryBalances` خارج الطبقات الدنيا ولم أجد نتيجة بحث أو أداة مساعد تعرض الحركات/الأرصدة بلا حراسة غير ما ورد أعلاه (الاستعمالات الباقية خدمات مزامنة ومضيف).

## 2. ما غُيِّر

- جديد `lib/core/permissions/stock_read_access.dart`: منطق خالص مطابق لـ`StockReadGuard.allowedWarehouses` (فرع ⇒ مستودعاته؛ تخصيص `user_warehouse_access` غير فارغ ⇒ التقاطع؛ غياب التخصيص ⇒ حصر الفرع وحده) + دالتا `canViewBalances`/`canViewMovements` (مدير النظام `system_admin`/`*` يرى كل شيء). الفرق الوحيد عن المضيف: غياب التخصيص يُقفل على جهاز عميل/مرآة (قرار المالك 2026-08-04 المطبَّق أصلاً في `allWarehousesProvider`).
- جديد `lib/data/providers/stock_read_scope_provider.dart`: `canViewStockBalancesProvider`، `canViewStockMovementsProvider`، `readableStockWarehouseIdsProvider` (يستعمل `branchScopeProvider` + `getWarehouseScopeForUser`؛ `null` = بلا حصر)، `scopedStockMapProvider` (أرصدة الأصناف ضمن النطاق).
- جديد `inventory_movements_tab_picpos.dart`: نُقل إليه تبويب الحركات وفلاتره من شاشة المخزون (لسقف حجم الملف) مع قصّ النطاق.
- تعديل شاشة المخزون، بطاقة الصنف (+`ItemCardData.scopedTo`)، مزوِّدات المستودعات وبطاقته وشجرة المواقع، وثلاثة مداخل تقارير؛ ونُقلت ثلاث دوال مساعدة صغيرة من ملف كتالوج التقارير إلى `reports_picpos_data.dart` لأن الملف كان على سقف الـ30KB.
- لا Drift ولا مخطط ولا `*.g.dart` ولا `pubspec.yaml` ولا رموز صلاحية جديدة ولا `packages|server|mobile*`. لا سلاسل `tr` جديدة (رسالة المنع الوحيدة المستعملة قائمة)، فلم يُمسّ `en.json`.

## 3. الاختبارات والطفرات

جديدة (كلها تنجح):
- `test/unit/sec4_stock_read_scope_test.dart` (17): الصلاحيتان، ومنطق النطاق، **وعلى قاعدة حقيقية مطابقة لمخرجات `StockReadGuard.allowedWarehouses` للمستخدم نفسه**؛ المدير id=1 ⇒ `null`.
- `test/widget/sec4_inventory_screen_guard_test.dart` (7): «موظف مخزن» (`inventory_view`) يرى الأرصدة ولا تبويب الحركات؛ «مخزني» يرى الاثنين؛ مخصَّص بـ`stock_view` فقط يرى الحركات لا الأرصدة؛ بلا الرمزين رسالة منع؛ مستخدم فرع ب لا يرى فرع أ (أرصدة وحركات)؛ نطاق فارغ ⇒ لا شيء؛ `system_admin` يرى الكل.
- `test/widget/sec4_item_warehouse_guard_test.dart` (9): بطاقة الصنف (تبويب الحركة، النطاق، الإجمالي)، إدارة المستودعات وبطاقة المستودع (نطاق، قيمة المخزون وأرصدة المواقع بـ`inventory_view`).
- `test/structural/sec4_stock_guards_mutation_test.dart` (18): لكل من 17 حراسة: الوجود، **SHA-256 لنصّ الحراسة مثبَّت**، طفرة تعطيل في الذاكرة تغيّر SHA-256 للملف وتُسقط الكاشف، وأن لا ملف كُتب (SHA قبل == بعد).
- طفرات فعلية على القرص (استُعيدت ببايتاتها وتحقّقتُ من تطابق SHA-256 بعد الاستعادة) أسقطت الاختبارات السلوكية: `canMovements=true`، `canBalances=true`، إزالة قصّ تبويب الحركات، قصّ حركات بطاقة الصنف، `scopedTo`، قصّ قائمة المستودعات، `showQty=true`.

المعدَّلة: `item_card_picpos_test`، `item_card_edit_widgets_test`، `warehouses_locations_picpos_test` — أُضيف تجاوز `readableStockWarehouseIdsProvider` ورمزا `stock_view`/`inventory_view` للسيناريو الذي كان يفترض أن `inventory_view` وحده يفتح «الحركة» وأن `warehouses_view` وحده يعرض القيمة (وهذا هو بالضبط السلوك الذي أُغلق).

الأدوار الافتراضية: «مخزني»، «مشرف مخزن»، «مدير فرع»، «محاسب متقدم»، «مدير مخزون» تحمل `stock_view` من SEC-3 فتبقى ترى الحركات؛ «موظف مخزن» بلا `stock_view` فيُخفى عنه التبويب ويبقى يرى الأرصدة (مغطّى بالاختبار السلوكي وباختبارات المصفوفة القائمة).

التشغيل (عبر `flutter_serial.ps1` من هذه الشجرة): `test/structural` كاملاً — 1187 نجاح و7 skipped قديمة، بلا فشل؛ اختبارات المخزون/القائمة الجانبية/الصلاحيات/`sec3_`/أدوار (188 اختباراً)؛ اختبارات التقارير وبطاقة الصنف (315)؛ `dart analyze lib` و`dart analyze test`: **0 أخطاء** (بقيت تنبيهات info قائمة قبلي). لم أُشغّل `test/widget` كاملاً بل المرتبط بالمخزون/المستودعات/التقارير/القائمة الجانبية فقط.

`verify_delivery.ps1` بلا `-Fix`: FAIL=0. حوّلتُ يدوياً نهايات الأسطر في الملفات الاثني عشر المعدَّلة من CRLF (شجرة العمل) إلى LF لتطابق الفهرس؛ `numstat` يطابق ما غيّرتُه.

## 4. ما لم يُصلَح وما يلزم

مجمَّد (`lib/presentation/screens/**`) فلم أمسّه:
- `StockMovementsScreen` (`screens/stock_movements_screen.dart`) تحصر المستودعات عبر `userAccessibleWarehousesProvider` (تخصيص المستخدم فقط، **لا نطاق الفرع**). حراسته بالصلاحية صارت عند المداخل (الشريط الجانبي سلفاً، وتقارير `inv_movement`/`br_transfers` الآن). ما يلزم: داخل `_fetchMovements` (السطر ~52-57) قصّ `accessible` على `readableStockWarehouseIdsProvider` (`ref.read(readableStockWarehouseIdsProvider.future)`، `null` = بلا حصر)، وإضافة `PermissionGuard(stock_view)` على جسم الشاشة.
- `InventoryReportScreen` (`screens/reports/inventory_report_screen.dart`) ومن يستعملها: بلا قصّ مستودع داخلي (المدخل الآن بـ`inventory_view` فقط). ما يلزم: نفس القصّ على مجموعة المستودعات.
- `inventory_notifier.dart` (يبطل `warehouseStockMapProvider` فقط): لا مشكلة، لكن بعد التسوية صرتُ أُبطل `scopedStockMapProvider` من الشاشة.

غير مجمَّد لكن لم أعالجه (خارج «أضيق تغيير»):
- تقارير `low_stock` و`expired` و`near_expiry` تعرض `currentStock` الإجمالي للصنف ولو كان له رصيد في مستودعات خارج نطاق المستخدم (محروسة بـ`reports_inventory` لا `inventory_view`). يلزم تمرير النطاق إلى مصدرها.
- `TransferDocsPanel`/`TransferDocsExpander` (مستندات التحويل في بطاقتَي الصنف والمستودع) غير مقصورة على النطاق.
- مؤشّر «تحت الحدّ» وفلتر «نواقص المخزون» (`lowStockOnly`) يعتمدان على إجمالي الصنف في الاستعلام نفسه؛ الجدول والـKPI يعرضان رصيد النطاق لكن فلتر النواقص إجماليّ.
- جداول `/webdb` الخام: خارج هذه الدفعة (ويب).

## 5. مخاطر/ملاحظات سلوكية

- مستخدم غير مميَّز بلا أي إسناد فرع يرى الآن **لا أرصدة ولا حركات** (فشل مقفول، مطابق للمضيف و`branchScopeProvider`). وكذلك مستودع بلا فرع (`branch_id` فارغ) لا يظهر لمن نطاقه محصور بفروع (مطابقة حرفية لـ`StockReadGuard`) — وقد يستدعي هذا مراجعة المالك لمستودعات المقر العامة.
- صفوف «حركة الأصناف» تأتي محدودة بـ100 صف من المصدر ثم تُقصّ على النطاق، فقد يقلّ العدد المعروض لمحصور بنطاق.

## 6. لم يُتحقَّق

- فحص بصري على الشاشة الحيّة (mahmoud v13): لم يُجرَ؛ التحقق بـ widget tests فقط.
- `test/widget` الكاملة و`test/integration`/`e2e` الكاملة لم تُشغَّل (المرتبط فقط).
- ظهرت 3 عمليات dart/flutter عند `verify_delivery` (تحذير، ليست لي ولم أُنهِها).
