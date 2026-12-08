# دراسة التوجيه العميق للمساعد (Deep Links) وإمكانية الوصول للبطاقات

> تحليل وتصميم — قراءة فقط. المنفِّذ: Avalon. الحالة: مكتملة. السكربت: `D:\qa\coord\scripts\deeplinks\reachability.py` (ناتجه بجانبه).

## 0. الملخص التنفيذي

1. **التشخيص الأولي صحيح، والآلية أدقّ:** `screen.party_statement` ⇒ `parties`(6)، و6 تسقط من نطاق شاشات PicPos نفسه (`withPicposPartyScreens`، `lib/core/navigation/screen_registry.dart:490-498`) قبل أي فحص صلاحية، فيرفضها حتى مدير النظام (`lib/data/providers/screen_access_selectors.dart:77`). البديل الصحيح `customers`(76)/`suppliers`(77) — زرّا كشف الحساب موجودان في رأسيهما (`lib/presentation/parties_picpos/screens/parties_picpos_screen.dart:165-182`).
2. **الفحص الشامل:** 601 بطاقة، 86 `screenRef` مميّزاً، كلها أسماء صحيحة لها `ScreenConfig`. **7 مراجع لا تُفتح لمدير النظام في أي باقة** (`parties`, `hr`, `distribution`, `cycleCounting`, `stockRequisitions`, `auditDashboard`, `syncConflicts`) وتمسّ **10 بطاقات** (3 يدوية + 7 مولّدة). الجذر: المولّد يصنع بطاقة لكل `ScreenConfig` بلا مرشّح نطاق (`tool/gen_assistant_kb.dart:180-237`). والـ79 الباقية تُفتح كلها في `unified`، لكن 50 منها تعتمد على الباقة (في `lite` الافتراضية يُفتح 29 فقط)، والرسالة الحالية تخلط «خارج الباقة» بـ«لا صلاحية».
3. **التوجيه العميق ممكن بأقل تعديل:** توجد آلية قائمة `pendingPicposReport` تفتح تقريراً بعينه مع فحص صلاحيته (`lib/presentation/shell/app_shell.dart:519-526`، `lib/presentation/reports_picpos/screens/reports_picpos_screen.dart:163-194`) — ينقصها حقل معاملات فقط. ودفتر الأستاذ يقبل أصلاً حساباً وفترة ابتدائيين (`general_ledger_picpos_screen.dart:37-56`).
4. **العائق الأكبر:** تقرير المبيعات (مثالك «مبيعات اليوم») وستّ وجهات أخرى شاشات قديمة تحت `lib/presentation/screens/**` لا تقبل أي معامل (`sales_report_screen.dart:31`)؛ تفعيل تعبئتها يحتاج قرارك (§5 س1). أما كشوف الحساب والقوائم المالية وميزان المراجعة ودفتر الأستاذ والضريبة وأعمار الذمم وسجل العمليات فكلها شاشات PicPos قابلة للتعديل.
5. **التصميم:** `AssistantAnswer.action` اختياري (وجهة + فترة محلولة + نصوص خام للطرف/الحساب/الصنف)، وحقل `action` اختياري في البطاقة، واستخراج محلي للفترات واللهجات **قبل** الترتيب، وصلاحية بثلاث طبقات، وزر بنص واضح وملخص مرشّحات بتواريخ صريحة.
6. **الخطة:** أ (1–2 جلسة) ∥ ب (2–3) ⇒ ج1…ج5 متوازية (≈3–5) ⇒ ج6 بعد قرارك (1–2). المجموع 7–13 جلسة.

## 1. فحص إمكانية الوصول (reachability) لكل بطاقة

### 1.1 كيف يُحسب «المسموح» فعلاً (سلسلة الحكم)

1. زر «افتح الشاشة» يستدعي `_openScreen` ← `assistantScreenIdFor(screenRef)` (مطابقة **اسم** `ScreenId` حرفياً، أوّل مطابقة) ثم يرفض ما ليس في `userAllowedScreensProvider` ويُظهر «هذه الشاشة ليست متاحة لك.» — `lib/presentation/assistant_picpos/assistant_shell_host.dart:21-26` و`:86-106`. وحارس الهيكل نفسه يكرّر الرفض بصمت — `lib/app_main_screen_navigation.dart:32-41`.
2. `userAllowedScreensProvider` (`lib/data/providers/auth_providers.dart:1094-1138`) يمرّر `flavorAllowed = AppConfig.allowedScreenIds` إلى `selectAllowedScreenIndexes` (`lib/data/providers/screen_access_selectors.dart:63-86`): المرشَّحون = (شاشات مداخل القائمة ∪ مفاتيح `screenPermissionMap`)، و**أوّل شرط** `flavorAllowed.contains(e.key)` (`:77`) **قبل** الصلاحية؛ ثم `screenVisibleToUser` ← `canOpenScreen` الذي يعيد `true` فوراً لمدير النظام (`lib/core/permissions/screen_access_resolver.dart:163`).
3. `AppConfig.allowedScreenIds` = `ScreenRegistry.forProfile(profile, features)` (`lib/core/config/app_config.dart:197-204`)، ويُقطع مع `kWebScreenIds` على الويب فقط (`lib/web/web_screen_scope.dart:19`).
4. `forProfile` (`lib/core/navigation/screen_registry.dart:569-584`) يطبّق تحويلات PicPos على قائمة الباقة، ومنها **`withPicposPartyScreens` الذي يستبدل `parties` بـ`customers`+`suppliers`** (`:490-498`)، و`withPicposHr` يستبدل `hr` (`:552-565`)، و`withPicposRepDistribution` يستبدل `distribution` (`:509-517`)، و`withoutPicposRetired` يُسقط `stockRequisitions` و`cycleCounting`/`fieldAudit` (الفهرس 42) (`:423-440`).
5. ملاحظة: `selectAllowedScreenIndexes` **لا** يطبّق `navItemVisibleForBrand` (`auth_providers.dart:922-930`)؛ ذاك يخصّ ظهور مدخل القائمة فقط (`screen_access_selectors.dart:29`). فشاشة قد «تُفتح» دون أن يكون لها مدخل (مثل `landedCost` 41 و`chequeBooks` 70 و`financialStatements` 62 و`accountMapping` 31).

**الحكم على التشخيص الأولي:** صحيح في النتيجة مع تدقيق في الآلية. `screen.party_statement` مرجعها `"screenRef": "parties"` (`packages/picpos_assistant/cards/screen.party_statement.json:29`) ⇒ `ScreenId.parties(6)` (`lib/core/navigation/screen_id.dart:33`). الفهرس 6 يسقط من «المسموح» لأنه **ليس في نطاق الشاشات بعد تحويل PicPos** (`screen_registry.dart:492-494`)، لا لأنه مخفيّ من القائمة؛ ولهذا يسقط حتى مع تجاوز مدير النظام (والتعليق في `screen_registry.dart:280-282` يقرّ بهذا صراحةً: «ما ليس في نطاق الملفّ يسقط حتى مع تجاوزِ مدير النظام»). وإخفاء مدخل القائمة (`kPicPosReplacedNavIndexes = {6, 16, 24, 70}`، `auth_providers.dart:917`) طبقة ثانية مستقلة.

### 1.2 السكربت

`D:\qa\coord\scripts\deeplinks\reachability.py` — بايثون نصّي خالص (لا Dart): يقرأ `screen_id.dart` و`app_screen.dart` وكتالوج `app_main_screen_catalog.dart` وقوائم `screen_registry.dart` (ويحاكي تحويلات `forProfile` العشرة بأسطرها) ومداخل القائمة و`screenPermissionMap` (مع الامتدادات الثلاثة في `nav_*.dart`) و`kb.json` وبطاقات الحزمة، ويحسب لمدير النظام لكل باقة: يُفتح؟ وفي القائمة؟ ناتجه: `reachability_out.txt` و`reachability_result.json` بجانبه.

النتيجة الإجمالية: `kb.json` فيه **601 بطاقة** و**86 screenRef مميّزاً**؛ كل مراجع بطاقات الحزمة اليدوية (155 ملفاً) موجودة في `kb.json` (لا مرجع يتيم). كل المراجع الـ86 أسماء `ScreenId` صحيحة ولها `ScreenConfig` في الكتالوج — المشكلة ليست «اسماً مجهولاً» بل «نطاقاً».

### 1.3 مراجع **لا تُفتح لمدير النظام في أي باقة من باقات PicPos** (عيب بيانات يجب تصحيحه)

| screenRef (فهرس) | البطاقات المتأثرة | السبب بدليل | البديل الصحيح |
|---|---|---|---|
| `parties` (6) | `screen.party_statement` (يدوية)، `proc.add_party` (يدوية)، `proc.opening_balances` (يدوية)، `screen.parties` (مولّدة) | `withPicposPartyScreens` يستبدلها (`screen_registry.dart:490-498`)؛ ومدخلها مخفي (`auth_providers.dart:917`) | `customers` (76) لعموم العميل، و`suppliers` (77) للمورد. **صحيح**: الشاشتان تبنيان `PartiesPicposScreen.customers()`/`.suppliers()` (`lib/app_main_screen_catalog.dart:50-61`) وزرّا «كشف حساب عميل/مورد» في رأس الشاشة **غير مشروطين بالنطاق** (`lib/presentation/parties_picpos/screens/parties_picpos_screen.dart:165-182`)، فالخطوات تبقى صحيحة. `screen.party_statement` ⇒ `customers` (وتُضاف بطاقة أخت للمورد ⇒ `suppliers`، أو تنتظر الإجراء العميق في §3)؛ `proc.add_party` ⇒ `customers` (زر «إضافة» يختار النوع من النطاق، `:203-209`)؛ `proc.opening_balances` ⇒ `customers` [لم أتحقق من نصّ خطواتها كاملاً]؛ `screen.parties` ⇒ تُحذف من التوليد. **ويجب تعديل نص الخطوة** «افتح «العملاء والموردين» ثم «العملاء والموردين»» (`screen.party_statement.json:7`) إلى «العملاء والموردين ← العملاء/الموردون» لأن مدخل 6 لم يعد ظاهراً. |
| `hr` (16) | `screen.hr` (مولّدة) | `withPicposHr` يستبدلها بثمانٍ (`screen_registry.dart:552-565`) | لا بطاقة واحدة بديلة: تُحذف من التوليد؛ البدائل `hrEmployees`(79)…`hrCommissions`(86) لها بطاقاتها أصلاً. |
| `distribution` (24) | `screen.distribution` (مولّدة) | `withPicposRepDistribution` (`screen_registry.dart:509-517`، والتعليق `:503-505` «تحلّ محلَّ») | `repDistribution` (78) — موجودة لها بطاقة؛ تُحذف 24 من التوليد. |
| `cycleCounting` (42) | `screen.cycleCounting` (مولّدة) | متقاعدة بقرار المالك (`screen_registry.dart:423-426`، `lib/data/providers/nav_picpos_retired.dart:28`) | **لا بديل** في PicPos (لم أجد شاشة جرد ميداني أخرى؛ `cycle_count_picpos_screen.dart:120` هي نفسها الفهرس 42). تُحذف من التوليد. |
| `stockRequisitions` (38) | `screen.stockRequisitions` (مولّدة) | متقاعدة (`screen_registry.dart:424`، `nav_picpos_retired.dart:26`) | لا بديل؛ تُحذف. |
| `auditDashboard` (59) | `screen.auditDashboard` (مولّدة) | لها `ScreenConfig` (`app_main_screen_catalog.dart:601`) لكنها **ليست في أي قائمة باقة** ولا في `screenPermissionMap` | لا بديل مؤكَّد؛ تُحذف من التوليد [لم أتحقق من وجود طريق دخول آخر لها من داخل شاشة ما]. |
| `syncConflicts` (58) | `screen.syncConflicts` (مولّدة) | مثلها (`app_main_screen_catalog.dart:595`)؛ ومذكورة فقط في `_kNotLandingScreens` (`lib/presentation/shared_widgets/default_screen_dropdown.dart:33`) | تُحذف من التوليد [لم أتحقق من مدخلها من الإعدادات]. |

**الجذر في المولّد:** البطاقات `screen.*` تُولَّد لكل `ScreenConfig` في الكتالوج بلا مرشّح نطاق (`tool/gen_assistant_kb.dart:27` و`:180-237`، `screenRef: name` في `:225`). فالإصلاح الدائم: أن يستثني المولّد ما لا يقع في **اتحاد** نطاقات PicPos (يُحسب من `screen_registry.dart` كما يفعل السكربت) أو قائمة صريحة `kPicPosReplacedNavIndexes ∪ ScreenRegistry.picposRetired ∪ {58, 59}`. 6 من البطاقات السبع مولّدة؛ والثلاث اليدوية الباقية (`screen.party_statement`, `proc.add_party`, `proc.opening_balances`) تُصحَّح يدوياً.

### 1.4 مراجع **تعتمد على الباقة** (ليست عيباً، لكن رسالة الرفض مضلِّلة)

باقة PicPos الافتراضية `lite` (`lib/core/config/brand.dart:122`؛ `litePicpos` في `screen_registry.dart:315-352`). عدد المراجع التي **تُفتح** لمدير النظام لكل باقة (من ناتج السكربت): lite 29 من 86، lite+وضع المطاعم 32، restaurant 34، supermarket 32، supermarketPro 42، supermarketPlus 45، commercial 43، unified 79 (والسبعة الباقية في §1.3 لا تُفتح في أي باقة). فمثلاً **كل شاشات الحسابات** (`trialBalance` 73، `generalLedger` 36، `chartOfAccounts` 27، `journalEntries` 32، `financialStatements` 62، `accountMapping` 31 وعليه 47 بطاقة) لا تُفتح إلا في `unified` (`screen_registry.dart:284-292`). هذا سلوك مقصود للباقة، لكن الزر اليوم يقول «ليست متاحة لك» وكأنها صلاحية ناقصة. التوصية (§3.5): يمرّر المضيف إلى المحرك قائمة الشاشات **المتاحة فعلاً** فيخفي الزر، ويميّز الرسالة: «هذه الشاشة ليست ضمن باقتك» مقابل «تحتاج صلاحية … ويمنحها مدير النظام».

جدول الباقات الكامل (M = تُفتح وفي القائمة، A = تُفتح بلا مدخل قائمة، - = لا تُفتح) محفوظ في `D:\qa\coord\scripts\deeplinks\reachability_out.txt`. أمثلة حرجة لأسئلة التقارير: `reports`(11) و`customers`/`suppliers` و`itemCard`(90) و`warehouseCard`(92) و`shiftClose`(56) و`activityLog`(18) و`treasury`(10) = M في **كل** الباقات؛ `trialBalance`/`generalLedger`/`financialStatements`/`financialIndicators` = unified فقط؛ `analytics`(15) غير موجودة في lite؛ `branchPerformance`(39) و`stockMovements`(29) unified فقط.

### 1.5 الاختبار البنيوي المقترح (يمنع العودة)

انظر §4 الدفعة أ.

## 2. جرد شاشات التقارير والكشوف الأولوية

### 2.1 نوعان من «الوجهة» — وهذا يحدد آلية التوجيه

* **(أ) شاشات لها `ScreenId`** وتُفتح تاباً من الهيكل عبر `onNavigate(index)`: يبنيها الكتالوج بمُنشئ `const` بلا معاملات (`lib/app_main_screen_catalog.dart`)، والتاب قد يكون **مبنياً سلفاً في الخلفية** فلا يمرّ بـ`initState` ثانية (التعليق في `lib/presentation/reports_picpos/screens/reports_picpos_screen.dart:142-146`). أمثلة: `generalLedger` 36، `trialBalance` 73، `financialStatements` 62، `itemCard` 90، `warehouseCard` 92، `activityLog` 18، `customers`/`suppliers`.
* **(ب) تقارير بلا `ScreenId`** تُدفَع مساراً من مركز التقارير (`ScreenId.reports` 11) عبر `PicposReportActions.open` (`lib/presentation/reports_picpos/screens/reports_picpos_data.dart:255-257`). أمثلة: تقرير المبيعات، كشف الحساب، الورديات، حركة الخزينة، الضريبة، أعمار الذمم.

**آلية توجيه عميق قائمة فعلاً (نصف الطريق):** `PicposReportRequest {categoryId, reportId?}` + المُبلِّغ العام `pendingPicposReport` (`lib/presentation/providers/pending_picpos_report.dart:5-51`). الشريط الجانبي يكتبه بعد التنقّل إلى مركز التقارير (`lib/presentation/shell/app_shell.dart:519-526`، والترتيب «تنقّل ثم طلب» مُعلَّل في `:506-518`)، ومركز التقارير يستهلكه في `initState` وبمستمع، ويفتح المدخل **بعد `ensurePermission` على صلاحية المدخل** (`reports_picpos_screen.dart:163-194`). ينقصه فقط: **المعاملات** (فترة/طرف…) — فالمدخل يُنفَّذ بـ`entry.action()` بلا وسائط (`:193`). هذا هو العمود الفقري المقترح للنوع (ب).

**سوابق «قيمة ابتدائية» قائمة:** `GeneralLedgerPicPosScreen({initialAccountId, initialAccountLabel, initialFrom, initialTo})` (`lib/presentation/accounting_picpos/general_ledger_picpos_screen.dart:37-56`، تُطبَّق في `:83-88`) ويستدعيها دليل الحسابات بمعاملات (`lib/presentation/accounting_picpos/chart_of_accounts_picpos_screen.dart:487-498`)؛ `ItemCardPicposScreen({productId})` (`lib/presentation/item_card_picpos/screens/item_card_picpos_screen.dart:21`, `:38`)؛ `WarehouseCardPicposScreen({warehouseId})` (`lib/presentation/warehouses_picpos/screens/warehouse_card_picpos_screen.dart:24`)؛ `PartyStatementPicposScreen({partyId, partyName, isSupplier})` (`lib/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart:94-105`) يستدعيها بطاقة الطرف (`lib/presentation/parties_picpos/screens/parties_picpos_screen.dart:372-379`)؛ `ActivityLogPicposScreen({presetTitle, presetSubtitle, presetCategory, presetActions})` (`lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart:108-128`). **لا يوجد** في المستودع `initialPartyQuery`/`initialProductQuery`/`initialRange` لشاشة تقرير، ولا تمرّر لوحة التحكم أي معامل (`lib/presentation/dashboard_picpos/widgets/home_alerts_panel.dart:92-94` تمرّر الفهرس فقط؛ تنبيه الذمم المتأخرة يهبط على مركز التقارير `:137`).

**قيد البيانات (متوافق مع المرحلة 1):** كل الشاشات تختار الطرف/الحساب/الصنف **بالمعرّف** من قائمة تحمّلها هي. فتمرير **نص** (`partyQuery`) يعني أن الشاشة نفسها تبحث في قائمتها بصلاحيات المستخدم: تطابق واحد ⇒ تختاره؛ عدة ⇒ تفتح منتقيها والنص معبّأ في حقل البحث؛ لا شيء ⇒ منتقٍ فارغ برسالة. المساعد لا يرى النتيجة.

### 2.2 الجدول (الشاشة · المعرّف · الملف · حفظ المرشّحات · الافتراضي · مسار بمعاملات · ما يلزم · الحجم)

| # | الشاشة (عربي) | الوجهة | الملف | المرشّحات وأين تُحفظ | الافتراضي | معاملات قائمة؟ | ما يلزم للحقن الآمن | الحجم التقريبي |
|---|---|---|---|---|---|---|---|---|
| 1 | تقرير المبيعات التفصيلي / «ملخص المبيعات» (مبيعات اليوم) | (ب) مدخلا `sales_main` و`sales_summary` (`reports_picpos_catalog_sales_inventory.dart:25-36`) صلاحية `reports_sales`؛ **كلاهما يفتح `SalesReportScreen` نفسها** | `lib/presentation/screens/reports/sales_report_screen.dart` (≈1275 سطراً، **قديمة**) | حقول `State`: `_dateRange` (`:40`)، `_selectedUserId` (`:59`)، `_selectedPaymentMethod` (`:60`)، `_selectedWarehouseId`/`_selectedBranchId` (`:63-64`)؛ شريط `ReportFilterBar` بإعدادات اليوم/أمس/الشهر/السنة (`lib/presentation/widgets/report_filter_bar.dart:16`, `:42`) | أول الشهر ← الآن (`:40-41`) | لا (`const SalesReportScreen({super.key})` `:31`) | معامل اختياري `initialRange` يُسند إلى `_dateRange` قبل أول تحميل. **لا** يوجد مرشّح عميل في الشاشة ⇒ `partyQuery` لا يُطبَّق هنا (يُعرض للمستخدم أنه غير مدعوم في هذا التقرير). | +8…15 سطراً، ملف واحد + سطر في الكتالوج — **لكن الملف تحت `lib/presentation/screens/**`** (سؤال للمالك §5) |
| 2 | تقارير الأرباح: «أرباح التصنيفات»، «الأصناف الأكثر ربحية»، «هامش الربح» | (ب) `category_profit` (`reports_category_profit`)، `top_profitable`، `profit_margin` (`:76-99`) | `screens/reports/category_profit_report_screen.dart` (≈489، قديمة)؛ `screens/reports/top_products_report_screen.dart` (≈388، قديمة)؛ هامش الربح = `ReportViewPicposScreen(definition: profitMarginReport())` (`reports_picpos/screens/report_view_picpos_screen.dart`، `report_definitions_picpos.dart:84`) | الأولان: `_fromDate`/`_toDate` + فرع/مستودع في `State`؛ الثالث: `_range` في `State` (`report_view_picpos_screen.dart:125`) | الأولان آخر 30 يوماً؛ الثالث أول الشهر (`:137-141`) | لا | `initialRange` لكل منها. `ReportViewPicposScreen` **ليست قديمة** فالمعامل فيها يخدم 6 تقارير دفعة واحدة (`report_definitions_picpos.dart:84,330,501,656,788,914`). | ReportView: +10 سطور ملف واحد؛ القديمتان: +8 لكل منهما (مشروط بقرار المالك) |
| 3 | كشف حساب عميل | (ب) `cust_statement` (`:247-250`، بلا صلاحية مدخل) وأيضاً من رأس شاشة العملاء بحارس `ensurePartyDataAccess` (`parties_picpos_screen.dart:343-355`) | `lib/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart` (≈806 + 11 ملف `part`) — **PicPos غير مجمّدة** | `State`: `_range` (`:123`)، `_partyId`/`_party`/`_parties` (`:125-128`)، `_branchId` (`:145`)؛ بحث داخل الكشف `_queryVN` (`:172`) يرشّح الصفوف المحمّلة لا الأطراف | أول الشهر ← نهاية اليوم (`:206-210`) | نعم جزئياً: `partyId` و`isSupplier`؛ و`partyName` **عرض فقط لا بحث** (`:417`) والجسم لا يُرسم بلا `_partyId` (`:418`) | (1) `initialRange` يُسند في `initState` بدل `:207-210`؛ (2) `initialPartyQuery`: بعد `_loadShell` (`:251-300`) يُرشَّح `_parties` بنفس منطق منتقي الأطراف (الاسم/الكود/الهاتف، `_PartyPickerDialog` `:692-699`): تطابق واحد ⇒ `_partyId/_party`، وإلا يُفتح `_pickParty` (`:370-388`) والنص في حقل بحثه. صلاحية الطرف تبقى كما هي (`branchScopeProvider` في `_loadShell`). | +40…70 سطراً، 2 ملفان (الشاشة + الحوار) |
| 4 | كشف حساب مورد | (ب) `sup_statement` بصلاحية `reports_suppliers` (`:313-320`) | الشاشة نفسها بـ`isSupplier: true` | كما في 3 | كما في 3 | كما في 3 | كما في 3 (مجاناً بعد 3) | 0 إضافي |
| 5 | ميزان المراجعة | (أ) `ScreenId.trialBalance` 73 (unified فقط) — الكتالوج يمرّر `view: FinancialStatementsView.trialBalance` (`app_main_screen_catalog.dart:523-526`) | `lib/presentation/accounting_picpos/financial_statements_picpos_screen.dart` (≈1727) | `State`: `_fromDate`/`_toDate` (`:87-89`)، `_selectedCostCenterId` (`:91`)، `_selectedRegionId`/`_selectedBranchId` (`:92-93`) | أول الشهر ← نهاية اليوم | جزئياً: `initialTabIndex` و`view` (`:66-74`، الربط بالفتحة `:151`) — **لا فترة** | لأنها تاب (أ): مستمع لطلب «تعبئة مسبقة» (§3.6) يضبط `_fromDate/_toDate` ثم يعيد التحميل. | +30…45 سطراً، ملف واحد + ملف الوسيط المشترك |
| 6 | قائمة الدخل | (أ) `financialStatements` 62 الفتحة 1 (`financial_statements_picpos_screen.dart:112-127`)؛ و(ب) من مركز التقارير `an_financial` (`reports_picpos_catalog_sales_inventory.dart:554-558`) | الملف نفسه | كما في 5 | كما في 5 | `initialTabIndex` | المستمع نفسه + اختيار الفتحة 1 | ضمن 5 |
| 7 | المركز المالي / الميزانية | الفتحة 2 | الملف نفسه | كما في 5 | كما في 5 | `initialTabIndex` | الفتحة 2 | ضمن 5 |
| 8 | التدفقات النقدية | الفتحة 3 | الملف نفسه | كما في 5 | كما في 5 | `initialTabIndex` | الفتحة 3 | ضمن 5 |
| 9 | دفتر الأستاذ / كشف حساب حساب | (أ) `ScreenId.generalLedger` 36 (unified فقط) | `lib/presentation/accounting_picpos/general_ledger_picpos_screen.dart` (≈851) | `State`: `_accountId`, `_accountName`, `_costCenterId`, `_branchId`, `_fromDate`, `_toDate` (`:65-70`)؛ اختيار الحساب بحوار بحث بالاسم/الكود (`_pickAccount` `:359-392`) | 1 يناير ← الآن (`:69-70`) | **نعم**: `initialAccountId/initialFrom/initialTo` (`:37-56`) ومُستدعى من دليل الحسابات (`chart_of_accounts_picpos_screen.dart:487-498`) | يلزم: (1) مستمع للتاب المبني؛ (2) `initialAccountQuery` نصّي يمرّ بمنطق `_pickAccount` نفسه (تطابق واحد ⇒ اختيار وتحميل، وإلا فتح الحوار بالنص). | +35…55 سطراً، ملف واحد |
| 10 | حركة الخزينة | (ب) `cb_treasury` بصلاحية `reports_treasury` (`:346-350`) | `lib/presentation/screens/reports/treasury_report_screen.dart` (≈893، **قديمة**) | `State`: `_dateRange` (`:34`)، `_selectedUserId` (`:54`)، فرع/مستودع (`:63-64`) | أول الشهر | لا | `initialRange` | +8…12، مشروط بقرار المالك |
| 11 | حركة المخزون / حركة الأصناف | (ب) `inv_movement` و`br_transfers` (`:170-173`, `:437-440`)؛ و(أ) `ScreenId.stockMovements` 29 (unified فقط) | `lib/presentation/screens/stock_movements_screen.dart` (≈753 + part، **قديمة**) | `State`: `_fromDate`/`_toDate` (`:27-28`)، `_selectedType` (`:29`)، `_searchQuery`+`_searchController` (`:30-32`) يطابق اسم الصنف (`:203-210`)، `_selectedWarehouseId` (`:31`) | آخر 30 يوماً | لا | `initialRange` + `initialProductQuery` يُكتب في `_searchController` (بحث نصّي قائم ⇒ يناسب قيد المرحلة 1 تماماً) | +12…20، مشروط |
| 12 | بطاقة الصنف | (أ) `ScreenId.itemCard` 90 (كل الباقات) | `lib/presentation/item_card_picpos/screens/item_card_picpos_screen.dart` (≈189) | `State`: `_productId` (`:38`)؛ حقل بحث (اسم/كود/باركود) يرشّح `allProductsProvider` ويعرض 8 نتائج (`:47-57`, `:79-104`) | بلا صنف، بلا فترة | نعم `productId` (`:21`) لكن لا مستدعٍ له | `initialProductQuery` يُكتب في حقل البحث (تطابق واحد ⇒ اختيار) + مستمع للتاب. لا فترة في الشاشة [لم أتحقق من مرشّحات التبويبات الداخلية]. | +20…30، ملف واحد |
| 13 | تقرير الجرد | (ب) `inv_stocktake` يفتح `StockAuditScreen` (`:176-179`) | `lib/presentation/screens/stock_audit_screen.dart` (≈453، قديمة) | شاشة **عمل** لا تقرير: باركود + `openAuditProvider` (`lib/data/providers/inventory_providers.dart:357`) | لا فترة | لا | لا توجيه عميق مفيد (فتح فقط). | 0 |
| 14 | تقرير المخزون الحالي | (ب) `inv_current` (`:158-161`) | `screens/reports/inventory_report_screen.dart` (≈764، قديمة) | تصنيف/مستودع/فرع + بحث اسم/كود الصنف (`:43-50`, `:432`) | لا فترة | لا | `initialProductQuery`/مستودع (اختياري، أولوية منخفضة) | +10، مشروط |
| 15 | أعمار الذمم (تقادم ذمم العملاء) | (ب) `cust_aging` (`:253-256`) ⇒ `ArAgingReportPicposScreen`؛ وأيضاً الفتحة 4 في القوائم المالية | `lib/presentation/reports_picpos/screens/ar_aging_report_picpos_screen.dart` (≈393) | `_asOfDate` في `State` (`:85`) + تبويب ذمم/دائنين؛ المزوّد `arAgingReportProvider((asOfDate, customersOnly))` (`:119-122`) | اليوم | لا | `initialAsOf` + `initialTab` (عملاء/موردين). لا مرشّح طرف ⇒ `partyQuery` غير مدعوم. | +12…18، ملف واحد |
| 16 | تقرير الضريبة | (ب) `tx_main` بصلاحية `reports_taxes` (`:451-455`) | `lib/presentation/reports_picpos/screens/tax_report_picpos_screen.dart` (≈184) — PicPos | `State`: `_from`/`_to` (`:32-33`)، منطقة/فرع/مستودع (`:34-40`) | آخر 30 يوماً | لا | `initialRange` (يناسب «ضريبة الربع/الشهر») | +8…12، ملف واحد |
| 17 | تقارير الورديات | (ب) `cb_shifts` بصلاحية `reports_sales` (`:353-357`) | `lib/presentation/screens/reports/shifts_report_screen.dart` (≈778، قديمة) | `State`: `_dateRange` (`:39`)، `_selectedUserId` (`:57`)، فرع (`:64`) | أول الشهر | لا | `initialRange` (+ لاحقاً `userQuery` للكاشير) | +8…12، مشروط |
| 18 | سجل العمليات | (أ) `ScreenId.activityLog` 18؛ و(ب) `a_ops/a_edits/a_print/a_void` بمعاملات `preset*` (`:483-529`) | `lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart` (≈791) + `activity_log_filters_picpos.dart` (≈415) | `State`: `fromDate`, `toDate`, `selectedUserId`, `selectedAction`, `selectedCategory`, `selectedBranchId`… (`:139-156`) | آخر 7 أيام (`:525-528`) | نعم (فئة/إجراءات، **لا فترة**) | `initialRange`؛ ومن (ب) تمرير الفئة الجاهزة كما هي اليوم | +10…15، ملف واحد |
| — | (مرجع) أداء الفروع | (ب) `br_performance` و(أ) `branchPerformance` 39 (unified) | `lib/presentation/screens/branch_performance_screen.dart` (≈601، قديمة) | `_period` + `_from/_to` (`:25-27`) وإعدادات اليوم/الأسبوع/الشهر/السنة (`:37-58`) | الشهر (`:34`) | لا | `initialPeriod` | +6، مشروط |
| — | (مرجع) الأداء المالي | (أ) `financePerformance` 88 | `lib/presentation/finance_performance_picpos/finance_performance_picpos_screen.dart` | **مزوّد Riverpod** `financeFilterProvider` (`NotifierProvider`, غير autoDispose) (`lib/data/providers/finance_dashboard_providers.dart:39-58`) | أول الشهر | — | الوحيدة التي تُحقن بلا تعديل شاشة: كتابة في المزوّد قبل التنقّل. | +5 في طبقة المساعد |

**ملاحظة إعدادات الفترات:** يوجد `DateRangeFilter.presets()` (اليوم/أمس/الشهر حتى الآن/السنة حتى الآن) (`lib/presentation/widgets/report_components.dart:299-304`)، ولا يوجد إعداد «ربع» أو «سنة مالية» في أيٍّ من الشاشات. فـ«قائمة الدخل للربع» تُمرَّر تاريخين صريحين (`custom`) لا إعداداً.

### 2.3 المخاطر

1. **الشاشات القديمة:** ثمانٍ من الوجهات الأولوية تحت `lib/presentation/screens/**` (المبيعات، الورديات، حركة الخزينة، حركة المخزون، الجرد، المخزون الحالي، الأرباح×2، أداء الفروع)، ومركز التقارير PicPos يستوردها كما هي (`reports_picpos_screen.dart:52-90`). القاعدة الملزمة تمنع تعديلها. قائمة `D:\qa\wave3_map\FROZEN_KEEP.txt` (46 ملفاً) لا تذكر صراحةً إلا `screens/reports/tax_report_screen.dart` من بينها (وPicPos يستعمل `TaxReportPicposScreen` لا هي). الخيارات: (أ) استثناء محدود من المالك لمعامل `initialRange` **اختياري إضافي** فقط (سطر في المُنشئ وسطر في `initState`، بلا تغيير سلوك عند غيابه)؛ (ب) نسخ PicPos لكل شاشة (كلفة عالية: 750–1275 سطراً لكل منها) — غير موصى؛ (ج) تأجيل هذه الوجهات وفتحها بلا تعبئة مع ملخص «اضبط الفترة على اليوم من الشريط». **مبيعات اليوم — مثال المالك نفسه — يقع في هذه الفئة**، فهو يحجب أهم سيناريو.
2. **التاب المبني سلفاً** (نوع أ): الحقن عبر المُنشئ لا يصل لتاب حيّ؛ يلزم مستمع (نمط `pendingPicposReport`). وإلا «نقرة تبدو ميتة» — وهو عطب موثَّق سابقاً (`app_shell.dart:508-513`).
3. **ترتيب «تنقّل ثم طلب»** إلزامي (`app_shell.dart:506-518`)، و`popUntil` في التنشيط يمسح مسار التقرير المدفوع (`lib/app_main_screen_navigation.dart:86`).
4. **صلاحية المدخل ≠ صلاحية الشاشة:** مدخل التقرير له صلاحية خاصة (`reports_sales`, `reports_taxes`…) يفحصها `_consumePending` بـ`ensurePermission` (`reports_picpos_screen.dart:182-191`) — وهذه قد تسأل المسؤول (موافقة مدير) لا ترفض فقط. الزر في المساعد يجب أن يُحجب مسبقاً حين لا يملك المستخدم الصلاحية بنفسه، كي لا يصير المساعد طريقاً لطلب موافقة لم يقصدها.
5. **الباقة:** شاشات الحسابات (5–9) غير موجودة في `lite` (§1.4) — بطاقات أسئلتها يجب ألا تَعِد بزر في الباقات الأخرى.

## 3. تصميم «الإجراء» في عقد المحرك

### 3.1 مبادئ ملزمة

1. المحرك يبقى نقياً بلا بيانات شركة (`packages/picpos_assistant/lib/src/engine_api.dart:3-7`): يُخرج **وصف توجيه** فقط (وجهة + معاملات نصية/تواريخ)، والمضيف يقرر الظهور، والشاشة تبحث وتعرض بصلاحيات المستخدم.
2. التوافق: كل الحقول الجديدة اختيارية بقيم افتراضية، فـ`FakeAssistantEngine` (`fake_engine.dart:18-42`) والواجهة الحالية لا تتأثر، و`suggestedScreenRef` يبقى يعمل كما هو للبطاقات بلا `action`.
3. الفشل آمن دائماً: معامل لم يُفهم ⇒ يُهمَل ويُفتح الهدف بلا تعبئة؛ هدف غير متاح ⇒ لا زر.

### 3.2 توسيع العقد (`engine_api.dart`)

```dart
/// فترة مستخرجة من نص السؤال (تواريخ محلولة بساعة السياق).
enum AssistantPeriodKind { today, yesterday, thisWeek, lastWeek, thisMonth,
  lastMonth, monthToDate, month, quarter, thisYear, lastYear, year, custom, asOf }

class AssistantPeriod {
  const AssistantPeriod({required this.kind, required this.from,
      required this.to, required this.label, this.sourceText});
  final AssistantPeriodKind kind;
  final DateTime from;          // 00:00:00 يوم البداية
  final DateTime to;            // 23:59:59 يوم النهاية (يطابق normalizeRange)
  final String label;           // «اليوم»، «مارس 2026»، «1/3 — 15/3/2026»
  final String? sourceText;     // النص الخام الذي استُخرجت منه (للعرض والسجل)
}

/// معامل نصّي خام (كما كتبه المستخدم حرفياً) — الشاشة تبحث به لا المحرك.
class AssistantTextParam {
  const AssistantTextParam({required this.raw, required this.normalized});
  final String raw;             // «أحمد السيّد» كما كُتب
  final String normalized;      // للاختبارات فقط؛ لا يُرسل للشاشة بدلاً عن raw
}

class AssistantAction {
  const AssistantAction({
    required this.screenRef,     // اسم ScreenId للحراسة (reports / generalLedger / customers…)
    required this.label,         // «افتح تقرير المبيعات — اليوم»
    this.reportCategoryId,       // للنوع (ب): PicposReportCategory.id مثل 'sales'
    this.reportId,               // للنوع (ب): PicposReportEntry.id مثل 'sales_main'
    this.tab,                    // مثل 'incomeStatement' ← الفتحة 1
    this.requiresPermission,     // صلاحية المدخل/الشاشة الهدف (legacy code)
    this.period,
    this.party, this.partyKind,  // partyKind: customer | supplier
    this.account, this.product, this.warehouse,
    this.ignored = const <String>[], // معاملات فُهمت ولا يدعمها الهدف: «العميل»
  });
  // … الحقول بالأسماء نفسها
}

// في AssistantAnswer (اختياري، الافتراضي null):
final AssistantAction? action;

// في AssistantContext (اختياريان):
final DateTime? now;                       // ساعة قابلة للحقن (اختبارات حتمية)
final Set<String>? availableScreenRefs;    // من المضيف: ما يُفتح فعلاً (نطاق+صلاحية)
```

أسماء المعاملات النصية في المضيف (حسب طلبك): `dateFrom`/`dateTo` = `period.from/to`، `period` = `period.kind`، `partyQuery` = `party.raw`، `accountQuery` = `account.raw`، `productQuery` = `product.raw`، `warehouseQuery` = `warehouse.raw`.

### 3.3 تعريف التوجيه في البطاقة (`kb_card.dart`)

حقل اختياري جديد `action` في مخطط البطاقة. يلزم: إضافته إلى `_cardKeys` (`packages/picpos_assistant/lib/src/kb_card.dart:176-179`) وإلا يرفضه `_noUnknownKeys` (`:186-192`)، وإلى `toJson` بترتيب ثابت لأنه يغذّي `contentHash` (`:158-173`)؛ ويُستحسن رفع `kbSchemaVersion` (اليوم 1 في رأس `assets/assistant/kb.json`) لأن نسخة قديمة من المحمّل ترفض الحقل المجهول.

```json
"action": {
  "screenRef": "reports",
  "reportCategoryId": "sales",
  "reportId": "sales_main",
  "requiresPermission": "reports_sales",
  "accepts": ["period"],
  "defaultPeriod": "today",
  "label": "افتح تقرير المبيعات",
  "labelWithPeriod": "افتح تقرير المبيعات — {period}"
}
```

قواعد التحقق (في `KbCard.fromJson` + الاختبار البنيوي §4): `screenRef` اسم `ScreenId`؛ `reportId` يجب أن يظهر حرفياً `id: '<reportId>'` في `lib/presentation/reports_picpos/screens/reports_picpos_catalog_sales_inventory.dart` (مرساة آلية كالمراسي القائمة، `kb_card.dart:34-37`)؛ `accepts` من مجموعة مغلقة `{period, asOf, party, account, product, warehouse, tab}`؛ `tab` من قائمة مغلقة لكل هدف (القوائم المالية: `trialBalance|incomeStatement|balanceSheet|cashFlows|receivablesAging` ↔ الفتحات 0–4، `financial_statements_picpos_screen.dart:112-127`). أمثلة الوجهات:

| بطاقة | screenRef | reportId / tab | accepts |
|---|---|---|---|
| مبيعات اليوم / تقرير المبيعات | `reports` | `sales_main` (أو `sales_summary`) | period (افتراضي today) |
| كشف حساب العميل | `reports` | `cust_statement` | period, party(customer) |
| كشف حساب المورد | `reports` | `sup_statement` | period, party(supplier) |
| ميزان المراجعة | `trialBalance` | — | period |
| قائمة الدخل / المركز المالي / التدفقات | `financialStatements` | tab | period |
| دفتر الأستاذ / كشف حساب حساب | `generalLedger` | — | period, account |
| بطاقة الصنف | `itemCard` | — | product |
| حركة الأصناف | `reports` | `inv_movement` | period, product |
| حركة الخزينة | `reports` | `cb_treasury` | period |
| الورديات | `reports` | `cb_shifts` | period |
| أعمار الذمم | `reports` | `cust_aging` | asOf |
| الضريبة | `reports` | `tx_main` | period |
| سجل العمليات | `activityLog` | — | period |

### 3.4 استخراج المعاملات من نص السؤال (محلي، بلا بيانات)

وحدة نقية جديدة في الحزمة (مثلاً `query_params.dart`) تُستدعى **قبل** الترتيب:

`ExtractedParams extract(String rawQuestion, DateTime now)` ⇒ `{period?, party?, partyKind?, account?, product?, residualQuestion}`.

**لماذا قبل الترتيب (ودليله):** الترتيب يحسب «التغطية» على كل كلمات السؤال، والكلمة المجهولة تُوزن بـ`kUnknownTermWeight * idf` (`local_retrieval_engine.dart:369-379`) وتغطية أقل من `kConfidenceThreshold` ⇒ «لا أعرف» (`:499-503`). فـ«كشف حساب العميل أحمد السيد من أول مارس» قد يسقط إلى «لا أعرف» بسبب «أحمد/السيد/مارس». الحل: تُحذف المقاطع المستخرجة ويُرتَّب `residualQuestion` («كشف حساب العميل»).

**التطبيع والنص الخام:** `normalizeArabic` يحوّل «/» و«-» إلى فراغ ويغيّر الحروف (`packages/picpos_assistant/lib/src/arabic_text.dart:3-10`, `:50-77`). لذا يُقسَّم السؤال الخام على الفراغ مع حفظ صورة مطبَّعة لكل كلمة، والمطابقة على المطبَّع، والإخراج **مقطع الكلمات الخام** نفسه (شرط «نصاً خاماً كما كتبه المستخدم»). الأرقام الهندية تتحوّل لاتينية في المطبَّع (`:73-74`) فتُقرأ التواريخ منه.

**قواعد الفترة** (تُجرَّب الأطول أولاً؛ أول تطابق يفوز؛ الصور بعد التطبيع، فـ«النهاردة» و«النهارده» تتطابقان بعد ة←ه):

| المعنى | فصحى | مصرية | أردنية/شامية | عراقية | الناتج |
|---|---|---|---|---|---|
| اليوم | اليوم، لهذا اليوم | النهارده، النهاردة، انهارده | اليوم، هاليوم | اليوم، هاليوم | today |
| أمس | أمس، البارحة، يوم أمس | امبارح، إمبارح | مبارح، امبارح | البارحة، امس | yesterday |
| هذا الأسبوع | هذا الأسبوع | الأسبوع ده، الاسبوع دا | هالأسبوع، هالجمعة | هالأسبوع، هالاسبوع | thisWeek (بدء السبت، كإعداد «الأسبوع» في `lib/presentation/screens/branch_performance_screen.dart:37-58`) |
| الأسبوع الماضي | الأسبوع الماضي | الأسبوع اللي فات | الأسبوع الماضي، الجمعة الماضية | الأسبوع الفات، الاسبوع الماضي | lastWeek |
| هذا الشهر | هذا الشهر، الشهر الحالي | الشهر ده، الشهر دا | هالشهر | هالشهر، هذا الشهر | thisMonth (من أوله إلى اليوم) |
| من أول الشهر | منذ بداية الشهر، من أول الشهر | من أول الشهر | من أول الشهر، من بداية الشهر | من أول الشهر، من بداية الشهر | monthToDate |
| الشهر الماضي | الشهر الماضي، الشهر السابق | الشهر اللي فات | الشهر الماضي، الشهر اللي راح | الشهر الفات، الشهر الماضي | lastMonth (أوله إلى آخره) |
| شهر مسمّى | يناير…ديسمبر | يناير…ديسمبر | كانون الثاني، شباط، آذار، نيسان، أيار، حزيران، تموز، آب، أيلول، تشرين الأول، تشرين الثاني، كانون الأول | كالشامية | month: سنة ذكرها المستخدم، وإلا أحدث وقوع غير مستقبلي («مارس» في يناير ⇒ مارس الماضي) |
| شهر رقمي | شهر 3، الشهر 3 | شهر 3 | شهر 3 | شهر 3 | month |
| ربع | الربع الأول/الثاني/الثالث/الرابع، الربع 1..4 | الربع ده، الربع اللي فات | هالربع | هالربع | quarter (ربع ميلادي؛ «للربع» بلا تحديد ⇒ الربع الحالي حتى اليوم) |
| سنة | هذه السنة، العام الحالي، السنة الماضية، 2025 | السنة دي، السنة اللي فاتت | هالسنة | هالسنة | thisYear/lastYear/year |
| مدى صريح | من X إلى Y، من X حتى Y | من X لـ Y، من X لحد Y | من X لـ Y، من X لعند Y | من X إلى Y، من X لحد Y | custom |
| حتى تاريخ | حتى X، لغاية X | لحد X | لعند X | لحد X | asOf (لأعمار الذمم) أو custom من أول الشهر |

صور التاريخ X المقبولة فقط: `d/m/yyyy`، `d-m-yyyy`، `yyyy-mm-dd`، `d/m` (السنة الحالية)، `d <اسم شهر> [yyyy]`، `<اسم شهر> [yyyy]`. **اليوم أولاً** (عرف المنطقة)؛ تاريخ مستحيل (32/13) ⇒ يُهمَل المعامل لا السؤال؛ `from > to` ⇒ يُبادَلان مع ذكر ذلك في الملخص. لا فترة في السؤال ⇒ `defaultPeriod` للبطاقة إن وُجد، وإلا لا معامل (الشاشة تستعمل افتراضيها).

**قواعد اسم الطرف/الحساب/الصنف:**

1. **المحفّزات** (بعد التطبيع): للعميل `عميل|العميل|للعميل|زبون|الزبون|للزبون`؛ للمورد `مورد|المورد|للمورد`؛ للحساب `حساب|الحساب` **فقط** إذا لم تسبقها «كشف» مع «عميل/مورد» (لأن «كشف حساب العميل» محفّز طرف لا حساب)؛ للصنف `صنف|الصنف|منتج|المنتج|مادة|المادة`.
2. **محفّزات تابعة** تُقبل فقط بعد محفّز أو كلمة «كشف» الصريحة: `لـ/ل` الملتصقة (`لأحمد`)، `بتاع/بتاعت` (مصرية)، `تبع` (شامية)، `مال` (عراقية) — لأن «بتاع» و«اللي» كلمات وقف اليوم (`packages/picpos_assistant/lib/src/dialect_lexicon.dart:68-74`) ولا يجوز أن تُطلق الاستخراج وحدها.
3. **المقطع** = الكلمات الخام بعد المحفّز حتى أول **فاصل**: كلمة فترة (أي صورة من الجدول)، أو `من|عن|في|خلال|لفترة|بتاريخ|حتى|لحد|الى|إلى`، أو رقم/تاريخ، أو علامة ترقيم، أو نهاية النص؛ بحدّ أقصى **4 كلمات**.
4. **الرفض** (⇒ لا تعبئة، والشاشة تفتح بلا طرف): مقطع فارغ؛ أو كل كلماته عامة `كل|الكل|جميع|العملاء|الموردين|معين|ما|حد|واحد|نقدي|النقدي`؛ أو كلمة استفهام؛ أو أطول من 40 حرفاً؛ أو يبدأ بكلمة فترة.
5. **لا تصحيح ولا تخمين:** النص يُمرَّر كما هو؛ المساعد لا يعرف إن كان «أحمد» موجوداً.

أمثلة اختبار حتمية (الساعة = 2026-03-18):

| السؤال | النتيجة |
|---|---|
| «مبيعات النهارده» | تقرير المبيعات، today 18/3 |
| «عايز كشف حساب العميل أحمد السيد من أول الشهر» | كشف عميل، monthToDate 1/3–18/3، party.raw=«أحمد السيد» |
| «كشف حساب لأحمد الشهر اللي فات» | كشف (نوع الطرف من البطاقة: عميل)، lastMonth فبراير، party=«أحمد» |
| «كشف حساب المورد شركة النور من 1/1/2026 لحد 31/1/2026» | كشف مورد، custom، party=«شركة النور» |
| «ميزان المراجعة لشهر مارس» | ميزان المراجعة، month مارس 2026 (1/3–31/3، **والنهاية في المستقبل تُقصّ إلى اليوم؟ قرار مالك §5**) |
| «قائمة الدخل للربع الأول» | القوائم المالية tab=incomeStatement، 1/1–31/3/2026 |
| «كشف حساب العميل» | كشف عميل بلا طرف ولا فترة ⇒ يفتح على افتراضه (أول الشهر) ومنتقي الطرف |
| «كشف حساب كل العملاء» | رفض الطرف (قاعدة 4) |
| «حركة الصنف سكر أبيض امبارح» | حركة الأصناف، yesterday، product=«سكر أبيض» |

**طلبات الأرقام تتحوّل إلى توجيه بدل الرفض الصامت:** اليوم «كم مبيعات اليوم؟» يُصنَّف طلب بيانات (صيغة الكمية + اسم بيانات، `local_retrieval_engine.dart:587-593`؛ «مبيعات» في `kDataNouns` `dialect_lexicon.dart:244-248`) ويعود `outOfScope` بلا زر (`local_retrieval_engine.dart:486-492`). المقترح: يبقى `outOfScope: true` والنص «لا أقرأ أرقام الشركة في هذه المرحلة» **مع** `action` من أفضل بطاقة لـ`residualQuestion` إن وُجدت لها `action` — فيرى المستخدم الرقم في الشاشة بصلاحياته. وطلبات «من عدّل/احذف…» وطلبات الحساسية تبقى كما هي بلا إجراء. يتطلب ذلك تحديث تصنيف `golden_eval.dart` (`:155-158`) بنتيجة جديدة `outOfScopeWithAction`.

### 3.5 تطبيق الصلاحية (ثلاث طبقات، لا تُغني إحداها عن الأخرى)

1. **المحرك (شرح لا حراسة):** إن لم يملك المستخدم `action.requiresPermission` (من `AssistantContext.userPermissions` التي يملؤها `currentUserPermissionsProvider`، `lib/presentation/assistant_picpos/assistant_state.dart:136-147`) ⇒ لا `action`، ويُعاد `missingPermission` بنفس سياسة البطاقات اليوم (`local_retrieval_engine.dart:506-511`). وإن مرّر المضيف `availableScreenRefs` ولم يكن `action.screenRef` فيها ⇒ لا `action` والنص يذكر «هذه الشاشة ليست ضمن باقتك» (بدل «ليست متاحة لك» المضلِّلة، §1.4).
2. **المضيف (حراسة الظهور):** `availableScreenRefs` = أسماء `ScreenId` لفهارس `userAllowedScreensProvider` (نطاق الباقة + صلاحية الشاشة، `lib/data/providers/auth_providers.dart:1094-1138`). وللنوع (ب) شرط إضافي: صلاحية **المدخل** نفسها يملكها المستخدم **دون** موافقة مدير — لأن `_consumePending` يستدعي `ensurePermission` الذي قد يطلب كلمة مرور المسؤول (`reports_picpos_screen.dart:158-191`)، والمساعد لا يجوز أن يصير طريقاً لاستدعاء موافقة لم يقصدها المستخدم. الصلاحيات المرجعية بدليل المصفوفة `D:\qa\perm_function\merged.csv`: `reports_view` بوابة مركز التقارير والقوائم المالية وميزان المراجعة **والمساعد نفسه** (`assistant_state.dart:27-36`)؛ `reports_sales` لتقرير المبيعات والورديات (`reports_picpos_catalog_sales_inventory.dart:28,35,356`)؛ `reports_treasury` لحركة الخزينة (`:349`)؛ `reports_taxes` للضريبة (`:454`)؛ `reports_suppliers` لكشف المورد (`:318`)؛ `audit_view` لسجل العمليات (`auth_providers.dart:1014`)؛ `settings_view` لدفتر الأستاذ (`auth_providers.dart:1038`)؛ `customers_view` لكشف العميل. **تنبيه من المصفوفة:** مدخل `cust_statement` في المركز **بلا صلاحية مدخل** (`reports_picpos_catalog_sales_inventory.dart:247-250`) بينما المسار من شاشة العملاء يشترط `customers_view` (`parties_picpos_screen.dart:343-347`)؛ التوصية أن تشترط بطاقة المساعد `customers_view` (المسار الأضيق) لا أن ترث الثغرة.
3. **الشاشة (الحكم الأخير):** حراساتها كما هي — `_navigateToScreenImpl` يرفض غير المسموح (`lib/app_main_screen_navigation.dart:32-41`)، `_consumePending` يفحص المدخل، وكشف الحساب يحصر الأطراف بنطاق الفروع (`branchScopeProvider` في `_loadShell`). التعبئة المسبقة لا تتجاوز أياً منها: `partyQuery` يُبحث به **داخل** قائمة الشاشة المحصورة أصلاً.

### 3.6 الأنابيب في المضيف (بلا شاشات بعد — دفعة ب)

* نوع في التطبيق (لا في الحزمة) `ScreenPrefill {range?, asOf?, partyQuery?, partyKind?, accountQuery?, productQuery?, tab?, source: 'assistant'}`.
* **النوع (ب):** توسيع `PicposReportRequest` بحقل اختياري `prefill` (`lib/presentation/providers/pending_picpos_report.dart:5-13`)، و`PicposReportEntry` بدالة اختيارية `actionWith(ScreenPrefill)`؛ `_consumePending` يستدعي `actionWith(req.prefill)` إن وُجدت وإلا `action()` كما اليوم (`reports_picpos_screen.dart:193`) — تغيير صفري للسلوك القائم.
* **النوع (أ):** مُبلِّغ عام بنمط `pendingPicposReport` نفسه ولنفس الأسباب الموثّقة فيه (`pending_picpos_report.dart:17-25`: لا Riverpod autoDispose، و`ChangeNotifier` لا `ValueNotifier`): `pendingScreenPrefill.request(ScreenId, ScreenPrefill)` / `take(ScreenId)`؛ الشاشة الهدف تستهلكه في `initState` (postFrame) **وبمستمع** لأن تابها قد يكون مبنياً.
* **الترتيب:** تنقّل أولاً ثم الطلب، كما في `_openReport` (`lib/presentation/shell/app_shell.dart:519-526`). يُنفَّذ في `_openScreen` بالمضيف (`assistant_shell_host.dart:86-106`) بعد اجتياز الحراسة.
* **الأداء المالي** وحدها تُحقن بكتابة `financeFilterProvider` (غير autoDispose، `lib/data/providers/finance_dashboard_providers.dart:39-58`) بلا تعديل شاشة.

### 3.7 العرض للمستخدم

* الزر يحمل `action.label` بدل النص الثابت «افتح الشاشة» (`lib/presentation/assistant_picpos/assistant_answer_view.dart:161-175`): «افتح تقرير المبيعات — اليوم»، «افتح كشف حساب العميل».
* تحته سطر ملخص بالمرشّحات **التي ستُطبَّق** كرقائق: «الفترة: اليوم (18/3/2026) · العميل: أحمد السيد» — بنفس أسلوب رقائق «المصدر» القائمة (`:138-160`). والتواريخ تُعرض صريحة دائماً (ليتأكد المستخدم أن «الشهر اللي فات» فُهم فبراير).
* ما فُهم ولا يدعمه الهدف يُذكر صراحة: «لا يدعم هذا التقرير التصفية بالعميل؛ سيفتح على الفترة فقط» (من `action.ignored`).
* بعد الفتح، إشعار اللوحة (`assistantNavNoticeProvider`) يقول «فُتح تقرير المبيعات · الفترة: اليوم»؛ وإن لم تجد الشاشة طرفاً مطابقاً تُظهر هي منتقيها والنص في حقل البحث (لا رسالة من المساعد، لأنه لا يعرف النتيجة).
* حالة الرفض المميَّزة: «ليست ضمن باقتك» / «تحتاج صلاحية «…» — يمنحها مدير النظام» بدل «ليست متاحة لك» الموحّدة (`assistant_shell_host.dart:105`).

## 4. خطة دفعات التنفيذ

الجلسة هنا = جلسة تنفيذ واحدة كاملة (تعديل + اختبارات + مراجعة). التقديرات بحدّين.

### دفعة أ — إصلاح الوصول + حارس بنيوي (1–2 جلسة؛ لا تعتمد على شيء؛ تُشحن وحدها)

1. تصحيح البطاقات اليدوية الثلاث: `screen.party_statement` ⇒ `customers` وتعديل الخطوة 1 (`packages/picpos_assistant/cards/screen.party_statement.json:7`, `:29`) + بطاقة أخت `screen.supplier_statement` ⇒ `suppliers` (أو تأجيلها لدفعة ج1 حيث يحلّ الإجراء الأمر)؛ `proc.add_party` ⇒ `customers`؛ `proc.opening_balances` ⇒ `customers` بعد قراءة خطواتها.
2. المولّد `tool/gen_assistant_kb.dart` (`:180-237`) يستثني الشاشات غير المبلوغة في PicPos: `{parties, hr, distribution, cycleCounting, stockRequisitions, auditDashboard, syncConflicts}` — والأفضل حسابها لا سردها: ما ليس في اتحاد `ScreenRegistry.forProfile(p)` لكل الباقات. ثم إعادة توليد `assets/assistant/kb.json` (يتغيّر `count` و`contentHash`).
3. رسالة الرفض المميّزة في `_openScreen` (باقة / صلاحية) — اختياري هنا أو في ب.
4. **الاختبار البنيوي** (اختبار Dart بجوار `test/structural/assistant_kb_anchors_test.dart` القائم — المذكور في `kb_card.dart:36-37` — وبنفس طريقته في قراءة `kb.json`؛ اسم مقترح `test/structural/assistant_kb_reachability_test.dart`):
   * **ث1 (الثابت المطلوب):** لكل بطاقة `screenRef != null`: `assistantScreenIdFor(ref) != null`، **و** فهرسه ∈ `selectAllowedScreenIndexes(navItems: kAllNavItemDefs, permissions: {}, bypass: true, eInvoicePlatform: 'eta', flavorAllowed: ScreenRegistry.forProfile(BusinessProfile.unified, features: <كل الرايات>).toSet())` — أي «قابل للوصول لمدير النظام في أوسع باقة». يستدعي الدوال الخالصة نفسها التي يستعملها المزوّد (`lib/data/providers/screen_access_selectors.dart:63`) فلا منطق مكرَّر.
   * **ث2:** وللفهرس `ScreenConfig` في الكتالوج (عبر `AppScreen.values` و`getScreensForAllowed`، أو قراءة نصية لـ`app_main_screen_catalog.dart` كما يفعل المولّد `:27`).
   * **ث3 (تحذير لا فشل، أو فشل بقائمة استثناءات صريحة):** المراجع غير المبلوغة في `lite` تُسرد في رسالة الاختبار، لتبقى مرئية لمن يكتب بطاقة جديدة.
   * **ث4 (بعد دفعة ب):** لكل `action`: `reportId` موجود في الكتالوج، و`requiresPermission` كود معروف في السجل المركزي، و`accepts` ⊆ ما تدعمه الوجهة (جدول ثابت في الاختبار يُحدَّث مع كل دفعة ج).
   * حالة سلبية مُلقَّمة: بطاقة اصطناعية `screenRef: "parties"` يجب أن يفشل عليها ث1 (يثبت أن الحارس يعضّ).

### دفعة ب — العقد + الاستخراج + الزر والملخص (2–3 جلسات؛ تعتمد على أ للحارس فقط؛ تتوازى مع أ)

* ب1 (الحزمة، نقي): `AssistantAction`/`AssistantPeriod` في `engine_api.dart`، حقل `action` في `kb_card.dart` + التحقق، `query_params.dart` + جداول اللهجات، ربطها في `LocalRetrievalEngine.answer` (الاستخراج قبل `_rank`، والتحويل من `outOfScope` إلى «outOfScope + action»)، ساعة قابلة للحقن. اختبارات: جدول الأمثلة §3.4 (≈60–100 حالة)، وتقييم ذهبي لا يتراجع (`golden_eval.dart`).
* ب2 (المضيف، بلا شاشات): `availableScreenRefs` في السياق، `ScreenPrefill`، `pendingScreenPrefill`، توسيع `PicposReportRequest`/`PicposReportEntry.actionWith`، تنفيذ الترتيب «تنقّل ثم طلب» في `_openScreen`، الزر بالنص والملخص والرسائل المميّزة. في هذه الدفعة **كل الوجهات تُفتح بلا تعبئة** إن لم تدعمها بعد (الفشل الآمن)، فالزر مفيد فوراً.
* ب1 وب2 تتوازيان بعد تثبيت العقد (نصف جلسة مشتركة).

### دفعات ج — ربط الشاشات (كلٌّ 0.5–1.5 جلسة؛ تعتمد على ب2؛ تتوازى فيما بينها لأن ملفاتها منفصلة)

| دفعة | الوجهات | الملفات (غير مجمّدة) | التقدير |
|---|---|---|---|
| ج1 | كشف حساب عميل/مورد (فترة + `partyQuery`) | `party_statement_picpos_screen.dart` + `reports_picpos_catalog_sales_inventory.dart` (مدخلا `cust_statement`/`sup_statement`) | 1–1.5 |
| ج2 | القوائم المالية + ميزان المراجعة (فترة + تبويب) | `financial_statements_picpos_screen.dart` | 0.5–1 |
| ج3 | دفتر الأستاذ (فترة + `accountQuery`) | `general_ledger_picpos_screen.dart` | 0.5–1 |
| ج4 | الضريبة، أعمار الذمم، سجل العمليات، `ReportViewPicposScreen` (6 تقارير تحليلية منها هامش الربح) | 4 ملفات PicPos | 1–1.5 |
| ج5 | بطاقة الصنف (`productQuery`)، الأداء المالي (مزوّد) | 1–2 ملف | 0.5 |
| ج6 | **مشروطة بقرار المالك (§5 س1):** تقرير المبيعات/مبيعات اليوم، الورديات، حركة الخزينة، حركة الأصناف، الأرباح×2، أداء الفروع — `initialRange` اختياري في شاشات `lib/presentation/screens/**` | 7 ملفات قديمة، +8…20 سطراً لكل منها | 1–2 |

**الترتيب الموصى:** أ ∥ ب1 ⇒ ب2 ⇒ (ج1 ∥ ج2 ∥ ج3 ∥ ج4) ⇒ ج5؛ وج6 حالما يقرّر المالك (وهي التي تحقق مثاله «مبيعات اليوم» حرفياً؛ قبلها يفتح الزر تقرير المبيعات على افتراضه مع ملخص «اضبط الفترة على اليوم من الشريط»). المجموع: 7–13 جلسة.

### بطاقات جديدة لأسئلة التقارير (يدوية، بمراسٍ؛ تُكتب مع الدفعة التي تفعّل وجهتها)

| المعرّف المقترح | السؤال النموذجي | الإجراء | دفعة |
|---|---|---|---|
| `report.sales_today` | «مبيعات اليوم»، «مبيعات النهارده»، «كم بعنا اليوم» | `sales_main`، defaultPeriod=today | ب2 (فتح) / ج6 (تعبئة) |
| `report.sales_period` | «تقرير المبيعات الشهر اللي فات» | `sales_main`، period | ب2/ج6 |
| `report.customer_statement` | «كشف حساب العميل X من تاريخ إلى تاريخ» | `cust_statement`، period+party | ج1 (تحلّ محلّ إجراء `screen.party_statement`) |
| `report.supplier_statement` | «كشف حساب المورد X لشهر مارس» | `sup_statement` | ج1 |
| `report.trial_balance_period` | «ميزان المراجعة لشهر كذا» | `trialBalance` | ج2 |
| `report.income_statement` | «قائمة الدخل للربع»، «الأرباح والخسائر هذه السنة» | `financialStatements` tab=incomeStatement | ج2 |
| `report.balance_sheet` | «الميزانية العمومية في آخر الشهر»، «المركز المالي» | tab=balanceSheet | ج2 |
| `report.cash_flows` | «التدفقات النقدية» | tab=cashFlows | ج2 |
| `report.account_ledger` | «كشف حساب البنك الأهلي»، «حركة حساب الصندوق» | `generalLedger` account | ج3 |
| `report.tax_period` | «تقرير الضريبة للربع الأول» | `tx_main` | ج4 |
| `report.ar_aging` | «أعمار الذمم حتى نهاية الشهر» | `cust_aging` asOf | ج4 |
| `report.activity_log_period` | «سجل العمليات امبارح» | `activityLog` | ج4 |
| `report.item_movement` | «حركة صنف سكر الأسبوع ده» | `inv_movement` | ج6 |
| `report.item_card` | «بطاقة صنف سكر» | `itemCard` product | ج5 |
| `report.treasury_movement` | «حركة الخزينة اليوم» | `cb_treasury` | ج6 |
| `report.shifts_period` | «تقرير الورديات امبارح» | `cb_shifts` | ج6 |
| `report.profit_period` | «أرباح التصنيفات الشهر ده» | `category_profit` | ج6 |

كل بطاقة تحمل في `keywords` صور اللهجات الأربع كما تفعل البطاقات الحالية (مثل `screen.party_statement.json:11-27`)، و`requiresPermission` = صلاحية المدخل (§3.5).

## 5. أسئلة للمالك بتوصية

| # | السؤال | التوصية | ماذا يحجب |
|---|---|---|---|
| س1 | هل يُسمح باستثناء محدود لشاشات `lib/presentation/screens/reports/**` و`stock_movements_screen.dart` و`branch_performance_screen.dart`: **إضافة معامل مُنشئ اختياري `initialRange` فقط** (بلا أي تغيير سلوك عند غيابه)؟ | **نعم، استثناء محدود مكتوب** — البديل نسخ PicPos لسبع شاشات (750–1275 سطراً لكل منها) لأجل سطرين. | ج6 كلها، **ومنها مثالك «مبيعات اليوم»** |
| س2 | هل نعيد تسمية الرسالة «هذه الشاشة ليست متاحة لك» إلى رسالتين: «ليست ضمن باقتك» و«تحتاج صلاحية … من مدير النظام»؟ | نعم | لا يحجب (أ/ب) |
| س3 | الشهر/الربع/السنة الجارية: حتى **اليوم** أم حتى **آخر الفترة**؟ («ميزان المراجعة لشهر مارس» ونحن في 18 مارس) | حتى اليوم (هو ما تفعله الشاشات افتراضياً: أول الشهر ← اليوم، مثل `party_statement_picpos_screen.dart:206-210`) | ب1 |
| س4 | بداية الأسبوع: السبت (كما في «أداء الفروع» `branch_performance_screen.dart:37-58`) أم حسب البلد؟ | السبت الآن، وإعداد لاحقاً | ب1 |
| س5 | التاريخ الرقمي الملتبس `3/4/2026`: يوم/شهر أم شهر/يوم؟ | يوم/شهر دائماً، والملخص يعرض التاريخ بالاسم («3 أبريل») ليصحّحه المستخدم | ب1 |
| س6 | طلبات الأرقام («كم مبيعات اليوم؟»): نُبقي الرفض المهذّب **مع** زر «افتح تقرير مبيعات اليوم»؟ | نعم — يحقق المقصود دون أن يقرأ المساعد البيانات | ب1 |
| س7 | كشف حساب العميل من المساعد: نشترط `customers_view` (كمسار شاشة العملاء) رغم أن مدخل المركز بلا صلاحية؟ | نعم الأضيق؛ وسدّ المدخل نفسه قرار مستقل | ج1 |
| س8 | تطابق عدة أطراف لـ«أحمد»: تفتح الشاشة منتقيها بالنص معبّأً (لا اختيار تلقائي)؟ | نعم؛ الاختيار التلقائي فقط عند تطابق **واحد** | ج1 |
| س9 | البطاقات المولّدة لشاشات لا تُبلغ في PicPos (`hr`, `distribution`, `cycleCounting`, `stockRequisitions`, `auditDashboard`, `syncConflicts`, `parties`): حذف من القاعدة أم إبقاء بلا `screenRef`؟ | حذف (الشاشات متقاعدة أو مستبدلة بقرارك، `screen_registry.dart:409-426`) | أ |
| س10 | المراجع المعتمدة على الباقة (مثلاً 47 بطاقة على `accountMapping` لا تُفتح في `lite`): نُبقيها ويُخفي المضيف الزر، أم نرشّح البطاقات نفسها بالباقة؟ | نُبقيها؛ الإخفاء في المضيف (§3.5) — المعرفة صحيحة والشاشة فقط خارج الباقة | لا يحجب |

## 6. [لم أتحقق]

* لم أشغّل أي Dart/Flutter/اختبار (بأمر المهمة). نتائج §1 من **محاكاة نصية** بالبايثون لمنطق `forProfile`/`selectAllowedScreenIndexes`؛ نسخت التحويلات العشرة يدوياً من `screen_registry.dart:423-584`، فأي تحويل يُضاف لاحقاً لا يراه السكربت. السكربت لا يحاكي `kWebScreenIds` (الويب) ولا وضع العميل `clientHiddenScreens` (`app_main_screen_navigation.dart:13-23`).
* **باقة تنصيبة المالك الفعلية** غير معروفة لي (`settings.business_profile`). عطب `parties` يقع في كل الباقات، أما بقية الأحكام فتعتمد عليها (§1.4).
* لم أتحقق من أن دور المالك هو «مدير النظام» بتجاوز `hasSystemAdminBypass` تحديداً (افترضته من وصفك).
* لم أقرأ نص خطوات `proc.opening_balances` و`proc.add_party` كاملاً؛ تصحيح `screenRef` لهما مقترح، وقد تحتاج خطواتهما تعديل الصياغة كما في `screen.party_statement`.
* لم أتحقق من وجود طريق دخول لـ`auditDashboard`(59) و`syncConflicts`(58) من داخل شاشة أخرى (إعدادات مثلاً) بغير `onNavigate`.
* (تحققت منه) منتقي الأطراف في كشف الحساب **لا يطبّع العربية**: `toLowerCase().contains` فقط (`party_statement_picpos_screen.dart:692-699`). فـ«احمد» لا يطابق «أحمد» و«مؤسسة النور» لا يطابق «مؤسسه النور». يلزم في ج1 تطبيع الطرفين (كما يفعل منتقي الحساب في دفتر الأستاذ، `general_ledger_picpos_screen.dart:366-392` حسب قراءة مساعدة) — وإلا يفشل `partyQuery` كثيراً رغم صحته.
* مرشّحات التبويبات الداخلية لبطاقة الصنف وشاشة الخزينة وشاشة إغلاق الوردية لم أقرأها.
* أحجام الملفات والأسطر في §2 من تقارير قراءة (عدّ الأداة)، وتحققت عيّنياً من: مُنشئ `GeneralLedgerPicPosScreen` (`:37-56`, `:83-88`)، `SalesReportScreen` (`:31`, `:40`)، `ItemCardPicposScreen` (`:21`, `:38`)، `WarehouseCardPicposScreen` (`:24`)، `FinancialStatementsView`/`initialTabIndex` (`:49`, `:66-73`, `:151`)، و`ReportFilterBar` (`report_filter_bar.dart:16`, `:42`).
* قوائم مفردات اللهجات في §3.4 اقتراح غير مراجَع من متحدث أصلي (كما يوسم المعجم القائم نفسه، `dialect_lexicon.dart:37`, `:55`).
* لم أتحقق من تبعات رفع `kbSchemaVersion` على محمّل `assistant_kb_engine.dart` في التطبيق.
