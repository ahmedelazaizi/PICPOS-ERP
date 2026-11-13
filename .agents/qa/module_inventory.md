# جرد أقسام نظام PicPos ERP ووظائفه — أساس خطة الاختبار

> **نقطة الفحص:** `HEAD = da347c86` (2026-11-13). الجرد مستخرَج من الكود نفسه لا من الوثائق.
> **تنبيه — عمل جارٍ غير ملتزم في الشجرة أثناء إعداد الجرد (جلسة أخرى):** تعديلات في `sales_invoice_save_edit.dart` و`quotations_tab.dart` و`treasury_picpos_screen.dart` و`operational_expenses_dao.dart` و`purchase_return_*`، وملفات جديدة `lib/services/quotations/quotation_conversion_service.dart` و`lib/services/purchase_return_cancel_service.dart` و`test/scenarios/qa_quotation_conversion_test.dart` و`test/scenarios/qa_sales_return_accounting_test.dart` و`test/integration/purchase_return_cancel_test.dart`، ثم أثناء الكتابة `lib/data/database/daos/sales_orders_dao.dart` و`.agents/qa/sales_order_flow.md` و`.agents/qa/sales_return_accounting.md` (ويشير الأخير إلى `test/scenarios/qa_sales_order_flow_test.dart`). هذه تعالج بنود المختبِر 1 و2 و5 و8 جزئياً، **ولم تُحتسب هنا مغلقةً**: الحكم على HEAD، وإغلاقها يتم بعد الالتزام وإعادة الاختبار.

## 0. مصادر الجرد وطريقة القياس

| المصدر | المسار | ما استُخرج |
|---|---|---|
| معرّفات الشاشات | `lib/core/navigation/screen_id.dart` | 93 قيمة `ScreenId` (فهارس 0–92، منها أسماء مستعارة: `scalePlu=pluManager=21`، `cycleCounting=fieldAudit=42`) |
| نطاق الشاشات حسب النشاط | `lib/core/navigation/screen_registry.dart` | 7 ملفات نشاط (`restaurant/cafe`، `supermarket`، `supermarketPro`، `supermarketPlus`، `commercial`، `unified`، `lite`) + توسعات PicPos (`withPicposQuotations`، `withPicposInventoryScreens`، `withPicposHr`…) وشاشات متقاعدة (`stockRequisitions`، `cycleCounting`) |
| صلاحية كل شاشة | `lib/data/providers/auth_providers.dart:1118` (`screenPermissionMap`) + `nav_items_picpos_finance.dart` + `nav_inventory_items.dart` | كود الصلاحية الحاكم لكل شاشة |
| الصلاحيات | `lib/core/permissions/permission_codes.dart`، `role_grant_matrix.dart`، `.agents/permission_audit/report.md` | 268 كوداً، 9 أدوار افتراضية + دورا مخزن (`موظف مخزن`، `مشرف مخزن`) |
| الشاشات | `lib/presentation/*_picpos/` (≈ 45 مجلداً) + `lib/presentation/screens/` (الشاشات المشتركة الموروثة) | الشاشات الفعلية |
| مسارات الخادم | `lib/services/api/` (129 ملفاً: `routes/`، `data/`، `m1_wh/`) + `server/` (خادم السحابة) | واجهات الخادم المحلي/السحابي |
| تطبيقات الهاتف | `mobile/` (الكاش فان)، `mobile_pos/` (كاشير الهاتف)، `mobile_admin/` (الإدارة)، `mobile_warehouse/` (المخازن) | الشاشات والاختبارات |
| الاختبارات | `test/` (1,899 ملف `_test.dart`، ≈ 13,415 حالة `test(`/`testWidgets(`) + اختبارات تطبيقات الهاتف (67 ملفاً) + `server/` (15) + `packages/` (28) | التغطية حسب القسم |

**طريقة حساب التغطية الآلية (تقريبية، يجب قراءتها بحذر):** صُنّفت ملفات الاختبار بكلمات مفتاحية في **اسم الملف** (مثل `return|exchange|refund` للمرتجعات). الملف قد يُعدّ في أكثر من قسم. وعدد الحالات = عدد أسطر تبدأ بـ`test(` أو `testWidgets(`. **ملاحظة جوهرية:** 240 ملف اختبار تقرأ نصَّ الكود المصدري (`File('lib/...')`/`readAsStringSync`) و779 حالة في `test/structural` و`test/static` — هذه حرّاس بنية لا اختبارات سلوك. بينما 750 ملفاً تستخدم قاعدة حقيقية في الذاكرة (`AppDatabase.forTesting`) و80 ملفاً فقط تمر عبر `SalesTransactionOrchestrator`/`ScenarioWorld` (مسار البيع الحي). ولا يوجد اختبار واحد يجري **السلسلة التجزئية الكاملة** في رسالة المختبِر من أولها إلى آخرها.

**ما لم يمكن تحديده:** نتيجة تشغيل الحزمة الكاملة عند HEAD (لم تُشغَّل — المهمة قراءة فقط، و`flutter test` يكتب مخرجات بناء). آخر فرز موثق للاختبارات الفاشلة: `docs/plans/2026-11-03-legacy-failing-tests-triage.md` (4 اختبارات `first_run` كانت مؤجلة بسبب خطأ ترجمة `FilePicker.platform`).

### 0.1 مصفوفة الأوضاع وملفات النشاط (تؤثر على كل سيناريو)

| البعد | القيم | أثره على الاختبار |
|---|---|---|
| وضع التشغيل | مستقل (standalone) · خادم (server/host) · عميل (client/mirror) · متصفح (web host) · هاتف (4 تطبيقات) | مسار الكتابة يختلف: العميل يكتب عبر `ClientWriteInterceptor`/`SyncInterceptor` إلى الخادم (`lib/services/interceptor/`)، والهاتف عبر `api_routes_m1_*`. عيب قد يظهر في وضع واحد فقط |
| ملف النشاط | `lite` (PicPos: `litePicpos` + طاولات اختيارية بـ`tablesEnabled`) · `restaurant` · `supermarket` · `supermarketPro` · `supermarketPlus` · `commercial` · `unified` | **الشاشات تُرشَّح بالنطاق قبل الصلاحية**: الولاء فقط في `supermarketPro/Plus/unified`؛ طلبات البيع والمحاسبة الموسعة (دليل الحسابات، اليومية، الأستاذ، مراكز التكلفة، الأصول، الشيكات، القوائم المالية) فقط في `unified`؛ الحجوزات في `restaurant/unified` |
| المستخدم | 9 أدوار افتراضية: `مدير النظام`، `كاشير`، `كاشير متقدم`، `مخزني`، `محاسب`، `محاسب متقدم`، `مدير مالي`، `مدير فرع`، `مدير مخزون` + `موظف مخزن`، `مشرف مخزن` | مدير النظام **لا يملك** العمليات المالية الحرجة افتراضياً (`criticalFinancialOps`: `void_paid_invoice`، `override_credit_limit`، `modify_locked_invoice`…) |
| قاعدة البيانات | SQLite/SQLCipher محلياً · PostgreSQL للخادم | 53 ملف اختبار موسوم `pg` لا يعمل افتراضياً (`dart_test.yaml`) |

---

## 1. ملخص الأقسام (25 قسماً + قسمان داعمان)

| # | القسم | الرمز | أهم الشاشات (`ScreenId`) | ملفات/حالات اختبار* | تقييم التغطية |
|---|---|---|---|---|---|
| 1 | نقطة البيع (POS) | SAL | `pos`، `helpCenter` | 192 / 1315 | جيدة وحدوياً؛ لا سلسلة كاملة |
| 2 | فواتير المبيعات (A4) | SIV | `salesInvoices` | ~10 مباشرة | متوسطة |
| 3 | عروض الأسعار وطلبات البيع | QUO | `quotations`، `salesOrders` | 7 / 45 (+1 غير ملتزم) | **ضعيفة جداً** |
| 4 | المرتجعات والاستبدال | RET | `salesReturns` + أوضاع POS | 97 / 613 | جيدة للمرتجع؛ الاستبدال ضعيف |
| 5 | الطاولات والمطعم والمطبخ | TBL | `tables`، `floorPlanDesigner`، `kitchen` | 88 / 774 | متوسطة |
| 6 | المشتريات | PUR | `purchases`، `purchaseOrders`، `importPurchases`، `landedCost` | 75 / 502 (مع المرتجع) | متوسطة |
| 7 | مرتجعات المشتريات | PRR | `purchaseReturns` | 16 ملفاً | متوسطة (الإلغاء غير ملتزم) |
| 8 | العملاء والموردون والائتمان | PTY | `customers`، `suppliers`، `parties` | 71 / 473 | متوسطة؛ **حد الائتمان ضعيف** |
| 9 | المخزون والمستودعات والمواقع | INV | `inventory`، `itemCard`، `inventoryBonds`، `inventoryIssueBond`، `warehousesLocations`، `warehouseCard`، `stockMovements` | 184 / 1277 (مع 10–11) | جيدة |
| 10 | التحويلات المخزنية | TRF | `stockTransfer` + تطبيق المخازن | 18 ملفاً | جيدة خدمياً؛ واجهة ضعيفة |
| 11 | الجرد | CNT | `fieldAudit` (+ عدّ أعمى في تطبيق المخازن) | ~10 | متوسطة |
| 12 | الأصناف والتسعير والباركود والعروض والميزان | PRD | `products`، `categories`، `offers`، `scalePlu`، `pricingRules` | 99 / 730 | متوسطة؛ قوائم الأسعار **لا شيء** |
| 13 | الخزينة والسندات والشيكات | TRS | `treasury`، `receiptVoucher`، `paymentVoucher`، `chequeBooks`، `commercialPapers`، `bankReconciliation` | 176 / 1028 (مع 14) | جيدة |
| 14 | الورديات وإغلاقها | SHF | `shiftClose` | 53 ملفاً | جيدة |
| 15 | المحاسبة والإقفال | ACC | `chartOfAccounts`، `journalEntries`، `journalVoucher`، `journalTemplates`، `accountMapping`، `costCenters`، `generalLedger`، `fiscalYear`، `trialBalance`، `financialStatements`، `financialIndicators` | 125 / 813 | جيدة |
| 16 | التقارير والتحليلات واللوحات | RPT | `reports`، `reportBuilder`، `analytics`، `dashboard`، `financePerformance`، `branchPerformance`، `taxReports` | 105 / 608 | متوسطة؛ مطابقة التقارير بالقيود قليلة |
| 17 | الموارد البشرية والرواتب | HR | `hrEmployees` … `hrCommissions` (8 شاشات) | 33 / 251 | متوسطة |
| 18 | التصنيع | MFG | `manufacturing`، `operationalExpenses` (تحميل) | 13 / 53 | **ضعيفة** |
| 19 | الولاء | LOY | `loyalty` | 3 / 12 (صلاحيات فقط) | **لا سلوك** |
| 20 | الحجوزات | BKG | `bookings` | 34 / 267 | متوسطة |
| 21 | التوصيل والتوزيع والمناديب | DLV | `distribution`→`repDistribution`، إعداد التوصيل | 26 / 224 (3 للتوصيل نفسه) | ضعيفة للتوصيل |
| 22 | الفاتورة الإلكترونية | EIN | `eInvoice` | 26 / 159 | متوسطة |
| 23 | الطباعة والقوالب | PRN | `templateResolution` + محرر القوالب + الطابعات | 127 / 953 | جيدة آلياً؛ **لا طابعة حقيقية** |
| 24 | الإعدادات والمستخدمون والأدوار والتدقيق | SEC | `settings`، `users`، `rolesAndPermissions`، `branches`، `regions`، `activityLog`، `auditTrail`، `approvals` | 151 / 892 | جيدة |
| 25 | أوضاع التشغيل والمزامنة والخلفية | SYN | `syncConflicts` + خدمات | 205 / 1532 | جيدة |
| 26 | تطبيقات الهاتف | MOB | 4 تطبيقات | 67 ملفاً | متوسطة |
| 27 | التثبيت والترقية والنسخ الاحتياطي والتشفير | INS | `first_run`، `setup_wizard`، المثبّت | 74 / 494 | متوسطة؛ المثبّت نفسه شبه بلا اختبار |
| — | الأصول الثابتة (ضمن ACC) | AST | `fixedAssets`، `assetCategories`، `assetLocations` | 30 / 271 | متوسطة |

\* أرقام تقريبية بالتصنيف الاسمي؛ تفصيلها في كل قسم أدناه.

---

## 2. تفصيل الأقسام

> لكل قسم: الوظائف · الشاشات · العمليات المرتبطة (الأثر عبر الأقسام) · البيانات التي يكتبها · الصلاحيات · الاختبارات الآلية · العيوب المعروفة المفتوحة.
> رموز الحسابات من `AccountingDao.accountPurposes` (`lib/data/database/daos/accounting_dao_reads.dart:554`): الصندوق `1111`، البنك `1113`، Click `1116`، العملاء `1121`، أوراق القبض `1123`، المخزون `1136`، الخامات `1131`، تحت التشغيل `1133`، بضاعة بالطريق `1138`، ض.ق.م مدفوعة `1141`، الموردون `2111`، ض.ق.م محصلة `2121`، عربون العملاء `2134`، المبيعات `4121`، مردودات المبيعات `4211`، خصم المبيعات `4212`، فائض مخزون `4317`، فائض نقدي `4318`، فروق تقريب `4319`، تكلفة البضاعة `5211`، مردودات المشتريات `5214`، تحميل صناعي `5138`، عجز مخزون `6216`، عجز نقدي `6217`، مصروفات متنوعة `6214`. (الخزنة الفعلية قد تُربط بحساب تفصيلي خاص بها.)

### 2.1 SAL — نقطة البيع (POS)
- **الوظائف:** بيع بالباركود/البحث/الشبكة، كمية/وزن (ميزان)، وحدات متعددة، خصم سطر وخصم فاتورة، تعديل سعر، ضريبة، دفع نقدي/بطاقة/آجل/تحويل/Click/متعدد، تعليق واستئناف (held)، طلب عمل للمطبخ، توصيل، عميل لمرة واحدة، تقريب الإجمالي (`pos_total_rounding` → `4319`)، فتح الدرج، طباعة، آخر فاتورة، تبديل مستخدم، «وضع المدير»، تنبيه نقص المخزون والبيع بالسالب حسب `stock_shortage_policy`.
- **الشاشات:** `lib/presentation/pos_picpos/` (49 ملفاً: `picpos_pos_screen.dart`، `picpos_pos_checkout.dart`، `picpos_payment_panel.dart`، `picpos_pos_cart_edit.dart`…)، والمشترك `lib/presentation/pos/` (87).
- **المنسّق:** `lib/data/repositories/sales_transaction_orchestrator.dart` (حد الائتمان سطر 796–818، التقريب 821+) → `SalesMutationsDao.createSalesInvoice` (`lib/data/database/daos/sales_mutations_dao.dart`؛ نقاط الولاء 761–821).
- **الأثر عبر الأقسام:** المخزون (خصم كمية + تكلفة متوسطة)، القيود (بيع + تكلفة)، الخزنة والوردية، رصيد العميل (آجل)، الولاء (منح تلقائي)، التصنيع (`applyAutoDepleteForSale` لأصناف BOM)، الفاتورة الإلكترونية (`e_invoice_auto_submitter`)، الطباعة، المطبخ، التقارير، سجل النشاط.
- **يكتب:** `sales_invoices`/`sales_invoice_items`، `inventory_balances` + `stock_movements`، `journal_entries` (نقدي: مدين `1111` / دائن `4121` + `2121`؛ تكلفة: مدين `5211` / دائن `1136`)، `safe_transactions`، `parties.balance`، `loyalty_transactions`، `activity_logs`.
- **الصلاحيات (58 كود `pos_*`)** + `sales_create`، `pos_discount`، `pos_price_edit`، `pos_payment_*`، `pos_view_cost/profit`، `override_credit_limit`. **36 كوداً «مغيّرة» محروسة بالواجهة فقط** حسب تقرير الصلاحيات (مثل `pos_quantity_edit`، `pos_remove_item`، `pos_clear_cart`، `pos_payment_credit`، `pos_edit_invoice`) — أي أن المسار الخادمي/العميل لا يفحصها.
- **الاختبارات:** 192 ملفاً/1315 حالة (اسمياً). سلوكية مهمة: `test/scenarios/sc_a_cash_sale_cycle_test.dart`، `sc_b_credit_sale_receipts_test.dart`، `sc_h_shift_test.dart`، `sc_n_api_sale_test.dart`، `test/integration/held_order_resume_test.dart`، `test/unit/split_payment_validation_test.dart`، `test/unit/critical_financial_ops_gate_test.dart`.
- **العيوب المعروفة:** (أ) تقرير `cashier_phone_issues.md` (الهاتف، انظر MOB). (ب) «السماح بالسالب لا يصل لمسار الخادم» (master-audit §10 بند 1 — الحالة عند HEAD غير محققة). (ج) 36 صلاحية واجهة فقط.

### 2.2 SIV — فواتير المبيعات (نموذج A4)
- **الوظائف:** إنشاء فاتورة بنموذج كامل، تعديل (مع قيد عكسي عند التعديل المُجاز)، إلغاء (يُرفض إن وُجد مرتجع حي؛ المدفوعة تحتاج `void_paid_invoice`)، قفل الفاتورة (`modify_locked_invoice`)، دفعات لاحقة، طباعة A4، حذف دفعي، فلترة، ملخص.
- **الشاشات:** `lib/presentation/sales_invoices_picpos/screens/` (`sales_invoices_picpos_screen.dart`، `sales_invoice_save_edit.dart`، `sales_invoice_dialogs.dart`…).
- **الأثر:** كالـPOS + عكس القيود والمخزون عند الإلغاء/التعديل، رصيد العميل، تقرير «الإلغاء بعد المرتجع».
- **الصلاحيات:** `sales_view`، `sales_create`، `sales_edit`، `sales_delete`، `sales_print`، `sales_amounts_view`، `void_paid_invoice`، `modify_locked_invoice`، `audit_invoice_unlock`.
- **الاختبارات:** `test/widget/sales_invoice_form_test.dart`، `sales_invoice_list_test.dart`، `picpos_sales_invoices_test.dart`، `test/unit/void_sales_invoice_atomicity_test.dart`، `test/integration/pir_void_invoice_test.dart`، `sales_void_blocked_by_return_api_test.dart`، `void_deferred_sale_reversal_test.dart`، `test/phase4/credit_void/*`.
- **العيوب:** master-audit §11: رفع إجمالي فاتورة نقدية مدفوعة عند التعديل يحوّلها إلى ذمة على «عميل نقدي» (قرار مالك مفتوح).

### 2.3 QUO — عروض الأسعار وطلبات البيع
- **الوظائف:** عرض سعر (مسودة/محوَّل)، تعديل، حذف، طباعة، **تحويل إلى فاتورة**؛ طلبات بيع (`SO-xxxxx`) بحجز مخزون وتحويل لفاتورة.
- **الشاشات:** `lib/presentation/screens/quotations/quotations_tab.dart` و`quotations_controller.dart` (الشاشة `ScreenId.quotations` تُضاف بعد `salesInvoices` في PicPos)؛ إنشاء/تعديل العرض يتم من نموذج الفاتورة (`sales_invoice_save_edit.dart:46–115`)؛ طلبات البيع `ScreenId.salesOrders` **ظاهرة فقط في ملف `unified`**.
- **المسار:** `drift_quotations_repository.dart` (رقم `Q-YYYYMMDD-N` سطر 63)، `quotations_dao.dart`، `ConvertQuotationUseCase` (`create_quotation_usecase.dart:47`)؛ طلبات البيع `sales_orders_dao.dart` (`_nextSONumber` = `count(*)+1` سطر 52–58).
- **الأثر:** التحويل يُنشئ فاتورة (كل آثار SIV)؛ طلب البيع يحجز المخزون ويحرّره عند التحويل.
- **الصلاحيات:** `quotes_view` (لا كود مستقل لإنشاء/تحويل/حذف العرض)، `sales_orders_view`، `sales_create`.
- **الاختبارات:** `test/data/daos/quotations_dao_test.dart`، `test/domain/usecases/quotations_usecase_test.dart`، `test/unit/quotations_screen_wiring_test.dart` (+ غير ملتزم: `test/scenarios/qa_quotation_conversion_test.dart`). **طلبات البيع: لا ملف اختبار باسمها.**
- **العيوب (من المختبِر ومن الكود):**
  - «تعليق عند تحويل عرض السعر إلى فاتورة»: الكود عند HEAD يضع مهلاً (30ث للطباعة، 5ث لتحديث حالة العرض) لكن **تحديث الحالة «أفضل جهد»** (`sales_invoice_save_edit.dart:347–368`): إن فشل يبقى العرض «مسودة» ويمكن تحويله مرة ثانية (فاتورة مكررة). معالجة جارية غير ملتزمة (`quotation_conversion_service.dart`).
  - «تسلسل طلب البيع طويل جداً»: التفسير الأرجح (وهو ما اعتمدته الجلسة الموازية في `.agents/qa/sales_order_flow.md`) هو **تسلسل الخطوات**: عند HEAD `draft → sent → confirmed → delivered` و«إرسال» بلا أثر وزرّان لنفس فعل التحويل. وعند HEAD أيضاً `convertSOToInvoice` (`sales_orders_dao.dart:250`) **غير آمن التكرار** (فاتورة ومخزون في كل ضغطة)، ويُنشئ الفاتورة باسم **أول مستخدم في الجدول** (`select(users)..limit(1)`، سطر 262) لا المستخدم الحالي — فينسب المستند في سجل التدقيق لشخص آخر ويُفحص حد الائتمان بصلاحياته — ودائماً آجلة (`paymentMethod: 'credit'`). التبسيط والتكرار الآمن قيد المعالجة في الشجرة (غير ملتزم). ملاحظتان إضافيتان على الترقيم: رسالة نجاح العرض وسجل النشاط يعرضان رقماً مؤقتاً `Q-<millis.substring(5)>` (`sales_invoice_save_edit.dart:46–48`) **يختلف عن الرقم المحفوظ** `Q-YYYYMMDD-N`؛ ورقم طلب البيع `count(*)+1` (`sales_orders_dao.dart:52`) يتكرر بعد الحذف أو بين جهازين.
  - «لا يمكن تعديل أصناف عرض السعر»: يوجد `updateFullQuotation` وزر «تعديل» في `quotations_tab.dart`؛ يحتاج إعادة إنتاج (قد يكون في وضع العميل أو بعد التحويل).

### 2.4 RET — المرتجعات والاستبدال
- **الوظائف:** مرتجع مبيعات من شاشة المرتجعات (جزئي/كامل، مسودات، تعديل، حذف/إلغاء، طباعة)، **مرتجع سريع** من POS (`picpos_pos_quick_return_*`)، **مرتجع بلا فاتورة** (`picpos_pos_no_invoice_return.dart`، مسقوف بما بيع)، **الاستبدال** (`picpos_pos_exchange.dart`، `pos_exchange_mode_provider.dart`، علامة العيب للسطر التالف)، إلغاء مستند مرتجع (`cancelSalesReturn`).
- **الشاشات:** `lib/presentation/sales_returns_picpos/screens/` (`sales_returns_picpos_screen.dart`، `sales_return_records_picpos_screen.dart` بأزرار «عرض/تعديل المرتجع/حذف/طباعة»، `sales_returns_picpos_record_actions.dart`).
- **الأثر:** المخزون (+)، القيود (مدين `4211` + `2121` / دائن الخزنة أو `1121`)، **التكلفة لا تتغير** (HEAD: «sales returns/voids no longer touch product cost»)، الخزنة والوردية (`treasury_shift_aggregates_dao.dart:287–327` يصنّف `referenceType='sales_return'` كمرتجعات)، رصيد العميل، الولاء (**لا عكس للنقاط** — انظر LOY)، التقارير (صافي المبيعات)، منع إلغاء الفاتورة الأصلية.
- **الصلاحيات:** `sales_return_view/create/edit/delete/approve/print`، `pos_return`، `pos_return_price_edit`، `pos_exchange` (الكاشير الأساسي **لا يملكها** ⇒ يُطلب اعتماد مدير)، `returns_view`. `sales_return_delete` واجهة فقط.
- **الاختبارات:** 97 ملفاً/613 حالة. سلوكية: `test/scenarios/sc_c_sales_return_void_test.dart`، `sc_c2_cancel_sales_return_test.dart`، `sc_c3_return_link_by_gid_test.dart`، `sc_c4_voided_after_return_report_test.dart`، `picpos_quick_return_cart_test.dart`، `quick_return_cost_and_log_test.dart`، `no_invoice_return_sold_cap_test.dart`، `test/unit/exchange_atomicity_test.dart`، `exchange_settlement_test.dart`، `test/widget/picpos_exchange_mode_test.dart`. ملاحظة: `test/unit/exchange_mode_removed_test.dart` يوثّق حذف «وضع الاستبدال» القديم لعطل قلب اتجاه المخزون — والاستبدال الحالي مسار جديد يجب اختباره كسلسلة.
- **العيوب:** «لا يمكن عرض/إلغاء مرتجع المبيعات» — الشاشات موجودة عند HEAD (سجل + إلغاء)، يلزم إعادة إنتاج على إصدار المختبِر وفي وضع العميل. «مرتجع البيع يظهر ضمن المصروفات» — معالجة جارية غير ملتزمة (`qa_sales_return_accounting_test.dart`: «المرتجع النقدي لا يظهر في ملخص المصروفات»). «شاشة استبدال الأصناف» — طلب تحسين/وضوح. master-audit §14: لوحة الدفع الخلفية تعرض `0.00` أثناء حوار المرتجع؛ تاريخ إعادة طباعة إيصال المرتجع = اليوم لا تاريخ السند.

### 2.5 TBL — الطاولات والمطعم والمطبخ
- **الوظائف:** خريطة الطاولات والأقسام، مصمم القاعة، فتح جلسة طاولة، إضافة أصناف، نقل، **دمج** (مع حمل خصم الطاولة المصدر — HEAD)، تقسيم الفاتورة بالأشخاص/الأصناف، طباعة الحساب، QR للضيف وطلبات الضيوف (`api_table_guest_routes.dart`)، حجز طاولة، شاشة المطبخ KDS، فروق المطبخ (deltas)، الإضافات (modifiers).
- **الشاشات:** `tables_picpos/`، `floor_plan_picpos/`، `kitchen/`، `lib/presentation/screens/tables/`.
- **الخدمات:** `table_session_service.dart`، `table_checkout_coordinator.dart`، `table_merge_discount.dart`، `table_bill_split_service.dart`، `split_settlement_runner.dart`، `table_kitchen_dispatch.dart`، `kitchen_service.dart`.
- **الأثر:** الدفع ينتهي ببيع (آثار SAL)، المطبخ، الحجوزات، الوردية.
- **الصلاحيات:** `tables_*` (12)، `kitchen_view/manage`، `kds_settings`، `modifiers_manage`. `tables_discount` مسجَّل غير مُنفَّذ؛ `tables_add_items/transfer/cancel` واجهة فقط.
- **الاختبارات:** 88/774. `test/integration/table_merge_checkout_flow_test.dart`، `table_bill_split_persons_flow_test.dart`، `test/unit/table_merge_discount_test.dart`، `table_name_duplicate_and_kitchen_delta_test.dart`، `test/integration_devices/kds_kitchen_order_flow_test.dart`.
- **العيوب:** دفعة 41a5dd20 (2026-11-12) أصلحت «الدمج والدفع، فروق المطبخ، تكرار أسماء الطاولات» — **تحتاج إعادة اختبار المختبِر**.
- **ملاحظة نطاق:** في `lite` تظهر الطاولات فقط مع `tablesEnabled`.

### 2.6 PUR — المشتريات
- **الوظائف:** فاتورة شراء نقدي/آجل، حساب المشتريات من دليل الحسابات (v188)، أوامر الشراء وتحويلها، **المشتريات الخارجية** (استيراد بسعر صرف)، **التكاليف المحملة** (داخل الاستيراد فقط)، صندوق استلامات المخزن (`wh_receipts_inbox_dialog.dart`)، رفض الكميات/التكلفة الصفرية في الـAPI.
- **الشاشات:** `purchases_picpos/`، `import_purchases_picpos/`، `landed_cost_picpos/`، `lib/presentation/screens/purchases/`.
- **الأثر:** المخزون (+) والتكلفة المتوسطة (WAC)، القيود (مدين `1136` + `1141` / دائن `2111` أو الخزنة)، رصيد المورد، حد ائتمان المورد (`purchase_dao.dart:228`)، الخزنة، التقارير.
- **الصلاحيات:** `purchases_view/create/edit/delete/print/cost_edit`، `purchase_orders_view`، `landed_cost_apply` (حارس خادم في HEAD).
- **الاختبارات:** `test/scenarios/sc_d_purchase_cycle_test.dart`، `test/integration/landed_cost_wac_e2e_test.dart`، `test/unit/import_purchases_dao_test.dart`، `test/e2e_fleet/wh_po_host_authority_test.dart`، `test/unit/api_purchase_handler_perm_gates_test.dart`.

### 2.7 PRR — مرتجعات المشتريات
- **الوظائف:** مرتجع جزئي/كامل لفاتورة شراء، استرداد نقدي (يتطلب وردية مفتوحة)، تخفيض ذمة المورد، تعديل، حذف، طباعة، سجل المرتجعات.
- **الشاشات:** `purchase_returns_picpos/screens/` (`purchase_return_records_picpos_screen.dart`، `purchase_returns_picpos_record_actions.dart`).
- **الأثر:** المخزون (−) بالتكلفة، القيود (مدين `2111`/الخزنة / دائن `1136` أو `5214` + `1141`)، رصيد المورد، الخزنة (وارد يُصنَّف «مقبوضات» في إغلاق الوردية — `treasury_shift_aggregates_dao.dart:335`).
- **الصلاحيات:** `purchases_return_view/create/edit/delete/approve/print`.
- **الاختبارات:** 16 ملفاً: `test/integration/purchase_return_cash_refund_owner_scenario_test.dart`، `purchase_return_edit_test.dart`، `supplier_ledger_purchase_returns_test.dart`، `test/unit/purchase_return_over_return_guard_test.dart`، `test/widget/picpos_purchase_return_save_feedback_test.dart`، `purchase_return_records_screen_test.dart` (+ غير ملتزم `test/integration/purchase_return_cancel_test.dart`).
- **العيوب:** «مرتجع المشتريات لا يُحفظ/لا يظهر/لا يُحذف» — commit 4f1992ed (2026-10-03) أصلح «فشل الحفظ الصامت» (الاسترداد النقدي يحتاج وردية مفتوحة وكان الاستثناء يُبتلع)؛ الإلغاء الكامل للمستند معالجة جارية غير ملتزمة. يلزم إعادة اختبار شاملة.

### 2.8 PTY — العملاء والموردون والائتمان وكشوف الحساب
- **الوظائف:** إضافة/تعديل/حذف طرف، منع تكرار الهاتف (`party_phone_dedupe.dart`)، عميل نقدي/دائم، حد ائتماني وشروط دفع، خط سير ومندوب، كشف حساب (`party_statement_picpos/`)، أعمار الديون (`ar_aging_report_picpos_screen.dart`)، إخفاء المبالغ بلا صلاحية.
- **حد الائتمان — أين يُنفَّذ (تحقق من الكود):** `sales_transaction_orchestrator.dart:796–818`، `sales_mutations_dao.dart:128–140`، `sales_orders_dao.dart:83–90`، `purchase_dao.dart:228–234`. **الشرط:** `creditLimit > 0` (الصفر = بلا حد) و`balance + المتبقي > creditLimit`؛ التجاوز يحتاج `override_credit_limit` (عملية حرجة غير ممنوحة لأي دور افتراضياً ولا لمدير النظام). `parties_credit_limit_bypass` مسجَّل لكنه «مغطّى بـ`override_credit_limit`».
- **الأثر:** يحكم البيع الآجل والشراء الآجل؛ الرصيد يتأثر بالبيع/المرتجع/السندات/الشيكات/الإلغاء.
- **الصلاحيات:** `customers_view/add/edit/delete`، `suppliers_*`، `parties_view`، `override_credit_limit`، `customer_message_send`.
- **الاختبارات:** 71/473. حد الائتمان: مجموعة واحدة `overrideCreditLimit gate` في `test/unit/critical_financial_ops_gate_test.dart:215` (3 حالات على `createSalesInvoice`). **لا اختبار** لحد الائتمان عبر POS بالدفع الجزئي، ولا الطاولات، ولا الهاتف/الكاش فان، ولا الشراء، ولا مع مرتجع يخفض الرصيد ثم بيع.
- **العيوب:** «حد الائتمان لا يُطبَّق» — **لم يُثبت ولم يُنفَ**: الحارس موجود في 4 مواضع. أسباب مرشحة يجب فحصها بإعادة إنتاج: حد = 0، أو البيع عبر مسار لا يمر بهذه المواضع (تطبيق الكاش فان أوفلاين؟)، أو الرصيد المخزَّن في `parties.balance` غير متزامن مع الأستاذ (master-audit §11: VOID-02 رصيد 0 في الأطراف و−50 في الأستاذ)، أو التنبيه في الواجهة (`customer_picker_card.dart:110`) يظهر دون منع في مسار ما.

### 2.9 INV — المخزون والمستودعات والمواقع
- **الوظائف:** أرصدة حسب المستودع والموقع (شجرة مواقع v200)، سند إدخال (`inventoryBonds`)، **سند إخراج** (`inventoryIssueBond`)، بطاقة الصنف (قابلة للتعديل)، بطاقة المستودع، حركات المخزون، الدفعات/الصلاحية FEFO، أقل حد/نقطة إعادة الطلب، تقارير النواقص والمنتهي وقريب الانتهاء، رصيد افتتاحي.
- **الشاشات:** `inventory_picpos/`، `inventory_bonds_picpos/`، `item_card_picpos/`، `warehouses_picpos/`، `reports_picpos/low_stock_report_picpos_screen.dart`…
- **الأثر:** القيود (سند إدخال افتتاحي → رأس المال/`313`؛ إخراج → مصروف/عجز)، التكلفة، كل البيع والشراء.
- **الصلاحيات:** `inventory_view/edit/transfer`، `warehouses_view/manage`، `stock_view`، `stock_audit`، `products_stock_view`.
- **الاختبارات:** 184/1277 (مشترك مع TRF/CNT). `test/scenarios/sc_f_inventory_test.dart`، `sc_m_bins_fefo_test.dart`، `test/integration/issue_bond_test.dart`، `picpos_inventory_bond_cost_test.dart`، `test/unit/opening_stock_gl_test.dart`.

### 2.10 TRF — التحويلات المخزنية
- **الوظائف:** **التحويل المرحلي (staged) مفعَّل افتراضياً منذ db42d442 (2026-11-12)**: `requested → approved → in_transit (dispatch) → received / received_short → closed` أو `rejected/cancelled` (`stock_transfer_picpos/transfer_actions.dart`، `transfer_status_bar.dart`، `lib/services/api/m1_wh/wh_transfer_service.dart`). التالف عند الاستلام → سند تالف معلّق، النقص يبقى بالطريق، الزيادة ترفض.
- **الأثر (من `wh_transfer_service.dart:1–18, 212–274`):** **لا أثر على المخزون قبل الإرسال (dispatch)**؛ عند الإرسال: خروج من المصدر (لا يقل عن صفر) وقيد مدين `1138` بضاعة بالطريق / دائن `1136`؛ عند الاستلام: مدين `1136` / دائن `1138`؛ تسوية النقص: مدين عجز / دائن `1138`.
- **الصلاحيات:** `inventory_transfer`، `warehouses_manage`، اعتماد المشرف (تطبيق المخازن: `supervisor_proof.dart`).
- **الاختبارات:** `test/integration/inventory_transfer_e2e_test.dart`، `staged_transfer_accounts_test.dart`، `staged_transfer_conservation_test.dart`، `wh_transfer_damaged_receive_test.dart`، `desk_transfer_flow_test.dart`، `test/widget/picpos_stock_transfer_test.dart`، `transfer_approval_widgets_test.dart`.
- **العيوب:** «سند التحويل لا يظهر ولا أثر على المخزون» — التفسير المرجَّح من الكود: السند «مطلوب/معتمد» لم يُرسَل بعد، فلا أثر بالتصميم؛ وواجهة المراحل غير واضحة للمستخدم. **يحتاج إعادة إنتاج + قرار تجربة استخدام** (إظهار المرحلة والخطوة التالية بوضوح، أو وضع «تحويل فوري» لنشاط التجزئة).

### 2.11 CNT — الجرد
- **الوظائف:** خطط جرد، مهام، جرد أعمى من تطبيق المخازن، اعتماد الفروقات (فائض `4317` / عجز `6216`)، تحليلات ABC، منع تداخل الجرد.
- **الشاشات:** `cycle_count_picpos/` (`ScreenId.fieldAudit`؛ `cycleCounting` متقاعد في PicPos).
- **الاختبارات:** `test/integration/cycle_count_e2e_test.dart`، `count_dedup_e2e_test.dart`، `wh_blind_count_leak_test.dart`، `test/widget/picpos_cycle_count_test.dart`.

### 2.12 PRD — الأصناف والتسعير والباركود والعروض والميزان
- **الوظائف:** إضافة/تعديل/حذف/قفل صنف، وحدات وتحويلاتها، باركودات متعددة ومحلِّل باركود موحّد (41a5dd20)، صور، اسم إنجليزي/علامة/نقطة إعادة طلب، أسعار ووحدات بيع، استيراد/تصدير Excel، الفئات، **العروض** (`offers_picpos/`)، قواعد التسعير (`pricingRules` — `commercial` فقط)، ميزان PLU وتصدير، طباعة ملصقات.
- **الصلاحيات:** `products_*` (15)، `categories_*` (5)، `offers_*` (4)، `price_lists_manage`، `settings_scale`. `products_import`، `products_lock`، `offers_create/edit/delete` واجهة فقط.
- **الاختبارات:** 99/730. `test/unit/barcode_canonical_resolver_test.dart`، `pos_offers_known_defects_repro_test.dart`، `test/widget/products_picpos_screen_test.dart`، `offers_picpos_screen_test.dart`. **قوائم الأسعار/قواعد التسعير: لا ملف اختبار باسمها.**

### 2.13 TRS — الخزينة والسندات والشيكات
- **الوظائف:** صناديق نقدي/بنك/Click، سند قبض وسند صرف (لأي حساب تفصيلي)، تخصيص السند على الفواتير (حارس التخصيص)، تحويل بين الخزن، دفاتر الشيكات، الأوراق التجارية (إيداع/تحصيل/ارتداد)، مطابقة البنك، مراجعة الأرصدة (صندوق ↔ أستاذ)، تحليل التدفقات.
- **الصلاحيات:** `treasury_*` (8؛ `treasury_receipts_create`/`payments_create`/`treasury_manage` غير ممنوحة لأي دور)، `commercial_papers_manage`.
- **الاختبارات:** `test/integration/commercial_papers_lifecycle_test.dart`، `test/phase5/voucher_allocation_guard/*`، `test/unit/safe_transfer_idempotency_test.dart`، `sc_l_permissions_test.dart` (سند قبض بلا صلاحية).
- **العيوب:** master-audit: «الصناديق ≠ الأستاذ» (FS-05)، «أداة المطابقة تحسب القيود المحذوفة» (Y1)، تحصيل بمبلغ زائد/سالب (RCV-02/03/04) — الحالة عند HEAD غير محققة.

### 2.14 SHF — الورديات وإغلاقها
- **الوظائف:** فتح وردية برصيد افتتاحي، منع البيع النقدي بلا وردية، تعارض الورديات، إغلاق بعدّ نقدي وحساب المتوقع، **سياسة الفرق** (حد 20 افتراضياً، حد حرج يحتاج إثبات اعتماد مدير — e1844427 للهاتف والخادم)، إغلاق أعمى (`audit_shift_blind`)، تفصيل المصروفات والمرتجعات، الورديات السابقة، طباعة تقرير الإغلاق.
- **الأثر:** قيد عجز/فائض (`6217`/`4318`)، تحويل إلى الخزنة المركزية، تقارير الورديات.
- **الصلاحيات:** `pos_shift_open`، `pos_shift_close`، `pos_daily_closing`، `view_daily_closing_details`، `audit_shift_blind`.
- **الاختبارات:** 53 ملفاً: `sc_h_shift_test.dart`، `test/integration/shift_close_balance_test.dart`، `shift_closing_aggregates_test.dart`، `pir_shift_closing_variance_test.dart`، `test/audit_repro/shift_close/shift_close_audit_matrix_test.dart`.
- **العيوب:** master-audit §10: F04–F09 (تحصيل مرتين، صيغتان للمتوقع…)، §12: وردية مفتوحة بلا فرع تمنع سند قبض نقدي (`SHIFT_REQUIRED_FOR_CASH_REFUND`). الحالة عند HEAD غير محققة.

### 2.15 ACC — المحاسبة والإقفال (+ AST الأصول الثابتة)
- **الوظائف:** دليل الحسابات، ربط الحسابات بالأغراض، اليومية العامة وسند القيد، قوالب القيود، القيود المتكررة، مراكز التكلفة، دفتر الأستاذ، ميزان المراجعة، القوائم المالية والمؤشرات، السنوات والفترات المالية (إقفال/إعادة فتح، منع التداخل)، قيد الإقفال (`closing_entry_service.dart`)، اعتماد القيود، حذف قيد مرحَّل (`delete_posted_journal`)؛ الأصول: فئات ومواقع وإهلاك شهري واستبعاد.
- **الصلاحيات:** `accounting_view/manage/journal`، `approve_journal`، `delete_posted_journal`، `delete_fiscal_year`، `modify_closed_period` (واجهة فقط)، `assets_*`. معظم الشاشات على `settings_view`/`reports_view`، ومعظمها في `unified` فقط.
- **الاختبارات:** 125/813. `sc_j_fiscal_period_test.dart`، `sc_k_trial_balance_test.dart`، `test/integration/fiscal_year_close_e2e_test.dart`، `fiscal_close_no_double_balance_test.dart`، `test/phase6/statements/*`، `test/unit/asset_depreciation_multi_month_je_test.dart`.
- **العيوب:** master-audit (2026-11-02): FS-04 خصم التسوية على `5205/4202`، V3–V9 (إهلاك/VAT/تدفقات/`4212`)، FS-26 قيد يُضاعَف؛ تداخل سنتين ماليتين في قاعدة المالك الحية (قرار مالك). الحالة عند HEAD غير محققة.

### 2.16 RPT — التقارير والتحليلات واللوحات
- **الوظائف:** تقارير المبيعات/الأرباح (FS-16 من الأستاذ)، حسب التصنيف، الأصناف، العملاء، الموردين، المشتريات، المخزون، الورديات، الخزينة، الضرائب، التوصيل، نوع الطلب، أعمار الديون، الاستهلاك، النواقص، المنتهي، المناديب، منشئ التقارير، اللوحة الرئيسية، الأداء المالي، أداء الفروع، التصدير.
- **الصلاحيات:** `reports_*` (15)، `dashboard_*` (10)، `analytics_view`.
- **الاختبارات:** 105/608. `test/phase6/statements/fs16_sales_report_profit_test.dart`، `test/integration/sales_by_classification_scale_test.dart` (2,048 فاتورة)، `test/phase7/live_dashboard_reconciliation_defects_test.dart`. **نقص:** لا اختبار يطابق «تقرير المبيعات اليومي = قيود اليوم = إغلاق الوردية» لنفس البيانات بعد مرتجع واستبدال.

### 2.17 HR — الموارد البشرية والرواتب
- **الوظائف:** سجل الموظفين وملف الموظف، الهيكل التنظيمي، الحضور والانصراف والعطلات، الإجازات واعتمادها، ورديات العمل، المسيّرات والقسائم والترحيل، السلف والقروض والجزاءات، عمولات المندوبين.
- **الأثر:** قيد الرواتب (`621`/`2131`)، السلف (`1146`)، الخزنة عند الصرف.
- **الصلاحيات:** `hr_*` (15). يتبع `hrEnabled` والملف (`supermarketPro/Plus`، `commercial`، `unified`).
- **الاختبارات:** 33/251: `test/integration/hr_payroll_e2e_test.dart`، `hr_payroll_j4_test.dart`، `test/unit/payroll_*`.

### 2.18 MFG — التصنيع
- **الوظائف (من `manufacturing_dao.dart`):** قوائم المواد BOM (`createBOM`/`updateBOM`)، أمر تصنيع `draft → in_progress (startProduction: صرف خامات) → completed (completeProduction: استلام منتج تام)`، العكس/الإلغاء (`reverseManufacturingOrder`: من `draft` إلغاء فقط، من `in_progress` قيد عكسي مدين خامات/دائن تحت التشغيل)، تكاليف إضافية على الأمر، تحميل المصروفات الشهرية، **التقطيع/الذبح (butchery)**، **الاستهلاك التلقائي عند البيع** (`applyAutoDepleteForSale`/`reverseSaleConsumption`)، تقارير.
- **الأثر:** المخزون (خامات −، تام +)، القيود (مدين `1133` / دائن `1131`؛ مدين `1136` / دائن `1133` + `5138` تحميل)، التكلفة المتوسطة للمنتج التام، تكلفة البيع لأصناف BOM.
- **الصلاحيات:** `manufacturing_view/manage` فقط (لا فصل بين إنشاء وبدء وإكمال).
- **الاختبارات:** 13/53: `test/integration/manufacturing_production_e2e_test.dart`، `bom_sale_cogs_test.dart`، `picpos_bom_sale_endtoend_cogs_test.dart`، `test/unit/manufacturing_completion_wac_b01/b02_test.dart`، `test/widget/manufacturing_picpos_screen_test.dart`.
- **العيوب:** «آلية التصنيع غير واضحة» — يوجد **مساران متوازيان** (أمر تصنيع صريح، واستهلاك تلقائي عند بيع صنف له BOM) + التقطيع، دون دليل تشغيل في الواجهة. فجوة وضوح/توثيق، وتغطية الحالات الاستثنائية (خامات غير كافية، إلغاء بعد الإكمال، تعديل BOM بعد بدء الأمر) ضعيفة.

### 2.19 LOY — الولاء
- **الوظائف (من الكود):** برامج ولاء (`loyalty_dao.dart`: `createLoyaltyProgram`…)، رصيد نقاط العميل، **منح تلقائي عند إنشاء فاتورة البيع** (`sales_mutations_dao.dart:761–821`، «non-fatal»)، تعديل يدوي للنقاط (`adjustPoints`)، سجل الحركات.
- **ما لا يوجد (تحقق بالبحث النصي):** `RedeemPointsUseCase` **غير مستدعى من أي شاشة/مسار بيع** — لا استبدال نقاط في الـPOS؛ **لا عكس للنقاط** في مسارات المرتجع والإلغاء (لا ذكر للولاء خارج `sales_mutations_dao.dart` في طبقة البيانات)؛ لا قيد محاسبي لالتزام النقاط.
- **الظهور:** `ScreenId.loyalty` في `supermarketPro`/`supermarketPlus`/`unified` فقط — **غير ظاهر في `lite` و`supermarket` و`restaurant`**.
- **الصلاحيات:** `loyalty_view`، `loyalty_manage` (واجهة فقط).
- **الاختبارات:** 3 ملفات صلاحيات فقط (`test/unit/task_6b_loyalty_points_adjust_permission_test.dart`، `test/widget/task_6b_loyalty_*`). **صفر اختبار سلوكي.**
- **العيوب:** «نقاط الولاء غير واضحة» — مؤكَّد كفجوة وظيفية (منح بلا استبدال ولا عكس) لا كخطأ عرض فقط.

### 2.20 BKG — الحجوزات
- **الوظائف:** لوحة الحجوزات اليومية، حجز جديد، موارد (طاولات/كراسي/موظفين)، **خدمات حجز في جدول مستقل** (`BookingService` مع `productId` **اختياري** — `booking_catalog_editors.dart:76`، وتنبيه «خدمات غير مربوطة» في `bookings_settings_view.dart:47`)، عربون (التزام `2134`)، حالات الحجز، فوترة الحجز (`booking_invoice_dialog.dart`)، إعدادات.
- **الصلاحيات:** `bookings_*` (11؛ `bookings_edit` غير منفّذ؛ `bookings_services_manage`/`resources_manage` واجهة فقط)، `pos_booking`.
- **الاختبارات:** 34/267: `test/unit/booking_deposit_money_test.dart`، `audit_b_acc004_booking_deposit_test.dart`، `bookings_status_test.dart`، `test/unit/bookings_screen_wiring_test.dart`.
- **العيوب:** «الحجوزات يجب أن تستخدم أصناف الكتالوج» — مؤكَّد كفجوة تصميم: الخدمة كيان مستقل يُربط بصنف اختيارياً. ينتظر النموذج الذي وعد به المختبِر.

### 2.21 DLV — التوصيل والتوزيع والمناديب
- **الوظائف:** شركات التوصيل والمناديب، رسوم التوصيل، تسوية التوصيل (`delivery_recon` يُصنَّف «مصروفات» في الخزينة)، مناطق وخطوط سير وأيام زيارة، أهداف المناديب، عهدة المندوب، تطبيق الكاش فان.
- **الصلاحيات:** `delivery_*` (3؛ `delivery_manage`/`courier_manage` واجهة فقط)، `distribution_view/manage`، `pos_delivery`، `reports_delivery_recon`.
- **الاختبارات:** 26/224 للتوزيع؛ **التوصيل نفسه 3 ملفات** (`test/unit/delivery_status_faillond_f05_test.dart`، `receipt_totals_delivery_fee_test.dart`).

### 2.22 EIN — الفاتورة الإلكترونية
- **الوظائف:** منصتا ETA (مصر) وJoFotara (`lib/services/e_invoicing/eta_service.dart`، `jofotara_service.dart`)، إرسال تلقائي، عامل إرسال، استعلام الحالة، إشعار دائن للمرتجع، إلغاء.
- **الصلاحيات:** `einvoice_view/submit/cancel` (الأخيرتان واجهة فقط). غير ظاهرة في `supermarket` الأساسي.
- **الاختبارات:** 26/159: `test/integration/einvoice_end_to_end_test.dart`، `test/data/database/daos/einvoice_creditnote_sweeper_test.dart`. لا اختبار ضد بيئة المنصة الحقيقية (تجريبية).

### 2.23 PRN — الطباعة والقوالب
- **الوظائف:** حسم القوالب (أي مستند بأي قالب على أي طابعة)، مكتبة قوالب جاهزة (فاتورة/مرتجع/شراء/كشف حساب، 80mm/58mm/A4/A5)، محرر القوالب، الملصقات والميزان، طابعة المطبخ، الطباعة من الهاتف عبر سطح المكتب، قرار الطباعة والتنبيه.
- **الخدمات:** `lib/services/printing/` (44 ملفاً)، `templated_invoice_service/`.
- **الصلاحيات:** `settings_printer`، `pos_print`، `sales_print`…
- **الاختبارات:** 127/953 (PDF probe وgoldens). **لم تُختبر طابعة حرارية/ملصقات حقيقية** (master-audit §14 بند 1، 8)؛ ربط قالب بطابعة لفرع محدد لا يصل للطباعة (§14 بند 4).

### 2.24 SEC — الإعدادات والمستخدمون والأدوار وسجل التدقيق
- **الوظائف:** إعدادات الشركة/الضريبة/العملة/الإيصال/الـPOS/الطابعات/الميزان/النسخ الاحتياطي، الفروع والمناطق، أجهزة الـPOS، المستخدمون (بين الفروع: `users_manage_cross_branch` حارس خادم في HEAD)، الأدوار ومصفوفة الصلاحيات و«منح الافتراضيات»، الاعتمادات (`approval_engine_service.dart`، `dual_approval_service.dart`)، سجل النشاط، مسار التدقيق وسلامته (`audit_log_integrity_service.dart`)، قفل الجلسة وانتهاء كلمة المرور، إخفاء الأرقام المالية.
- **ملاحظات من تقرير الصلاحيات:** 36 كوداً مغيّراً محروساً بالواجهة فقط؛ 22 `ScreenId` بلا مدخل في `screenPermissionMap` (منها `users`، `rolesAndPermissions`، `auditTrail`، `itemCard`…)؛ 57 كوداً غير ممنوح لأي دور افتراضي. **ملاحظة للتحقق:** دور `كاشير` يُمنح `mobile_admin_access` (`role_grant_matrix.dart:208`) — يجب تأكيد أن ذلك مقصود.
- **الاختبارات:** 151/892: `sc_l_permissions_test.dart`، `test/unit/role_grant_matrix_test.dart`، `test/unit/permissions/screen_access_resolver_test.dart`، `test/widget/picpos_permissions_matrix_test.dart`، `test/security/*` (23 ملفاً).

### 2.25 SYN — أوضاع التشغيل والمزامنة وخدمات الخلفية
- **الوظائف:** مستقل/خادم/عميل/متصفح، اقتران LAN بـTLS وتثبيت شهادة (`lan_pairing_service.dart`، `lan_tls/`)، مرآة (mirror) ونبض، سحب دلتا (`delta_pull_service.dart`)، WebSocket، طابور الكتابة/outbox (`offline_sync_worker/`، `stranded_outbox_triage.dart`، `write_router.dart`)، تعارضات المزامنة (`syncConflicts`)، ربط سحابي (`cloud_sync/`، `server/`)، **إبقاء الجهاز مستيقظاً** (`lib/services/power/keep_awake_service.dart`)، مزامنة الإعدادات المملوكة للخادم.
- **الاختبارات:** 205/1532: `test/e2e_fleet/f01..f11` (أسطول أجهزة على loopback)، `test/integration/websocket_outbox_drain_test.dart`، `test/unit/outbox_replay_globalid_test.dart`، `test/e2e/desktop_cloud_e2e_test.dart`، `test/services/power/keep_awake_service_test.dart`.

### 2.26 MOB — تطبيقات الهاتف
| التطبيق | الشاشات (`lib/screens`) | مسارات الخادم | اختبارات |
|---|---|---|---|
| `mobile_pos` (كاشير الهاتف) | `login_screen`، `onboarding_screen`، `sale_page`، `holds_page`، `shift_page`، `shift_report_page`، `shift_variance_approval_dialog`، `settings_page` | `api_routes_m1_pos.dart`، `api_routes_m1_pos_holds*.dart`، `api_routes_m1_printing.dart`، `data/api_data_m1_pos_shifts.dart` | 21 (منها `sale_flow_test`، `holds_flow_test`، `pos_offline_sale_test`، `shift_flow_test`، `pos_app_e2e_test`) |
| `mobile` (الكاش فان/المندوب) | `sale_screen`، `return_screen`، `collection_screen`، `expense_screen`، `customer_screen`، `route_screen`، `sync_screen`، `print_screen`، `pairing_screen` | خادم السحابة `server/` + `cloud_sync` | 17 (منها `van_rep_e2e_test`، `returns_test`، `sync_test`) |
| `mobile_admin` (الإدارة) | `dashboard_page`، `approvals_page`، `settings_page`، `unpair_flow` | `api_approval_handler.dart`، `approval_proof.dart` | 10 |
| `mobile_warehouse` (المخازن) | `receive_pages`، `transfer_pages`، `count_pages`، `documents_page`، `approvals_page`، `labels_page`، `lookup_page`، `purchase_invoice_page`، `outbox_page`، `printer_settings_page` | `api_routes_m1_wh.dart` + `lib/services/api/m1_wh/` (30 ملفاً) | 19 (منها `warehouse_app_e2e_test`، `outbox_drain_test`) |
- **العيوب المفتوحة:** `.agents/egm/cashier_phone_issues.md` (2026-11-11): (1) يلزم تحديث الصفحة للاتصال، (2) لا مسح بالكاميرا في حقل الباركود، (3) تعلّق الطلب/لا يمكن إضافة أكثر من صنف/لا تظهر تفاصيل الفاتورة بعد الدفع، (4) انقطاع بعد 9 دقائق من الاقتران. جذور مقترحة موثقة؛ الإصلاح غير مؤكد عند HEAD.

### 2.27 INS — التثبيت والترقية والنسخ الاحتياطي والتشفير
- **الوظائف:** مثبّت Inno Setup (`installer/setup_picpos.iss`، `preupgrade_backup.isi` نسخ قبل الترقية)، معالج التشغيل الأول (`first_run`، `setup_wizard`)، ترحيل المخطط (حتى v200)، إصلاحات البيانات عند الإقلاع (`database_startup_data_repairs.dart`)، تشفير SQLCipher ومفاتيحه، نسخ احتياطي واسترجاع، Postgres للخادم، APK للهواتف، `tool/make_release_checksums.ps1`.
- **الاختبارات:** 74/494: `test/integration/backup_restore_drill_real_test.dart`، `test/unit/migration_v173_upgrade_path_test.dart`، `test/static/installer_version_matches_pubspec_test.dart`، `test/e2e_fleet/f01_install_order_test.dart`، `test/integration/db_key_*`. **لا اختبار آلي لتشغيل المثبّت نفسه أو الترقية من إصدار المختبِر الفعلي.**

---

## 3. قائمة عيوب المختبِر — حالتها عند HEAD

| # | البند | التصنيف بعد فحص الكود | الدليل | الحالة |
|---|---|---|---|---|
| T01 | تعليق تحويل عرض السعر إلى فاتورة | عيب مؤكد جزئياً (تحديث الحالة best-effort ⇒ تحويل مكرر ممكن) | `sales_invoice_save_edit.dart:347–368` | معالجة جارية غير ملتزمة |
| T02 | تسلسل طلب البيع طويل | عيب مؤكد عند HEAD: 4 حالات بمرحلة بلا أثر، تحويل غير آمن التكرار، ينسب الفاتورة لأول مستخدم؛ + رقم عرض مؤقت ≠ المحفوظ وخطر تكرار `SO` | `sales_orders_dao.dart:250–298`، `sales_invoice_save_edit.dart:46`، `sales_orders_dao.dart:52` | معالجة جارية غير ملتزمة (`sales_order_flow.md`) |
| T03 | لا يمكن تعديل أصناف عرض السعر | يحتاج إعادة إنتاج (المسار موجود) | `quotations_dao.dart:119 updateFullQuotation` | مفتوح |
| T04 | لا يمكن عرض/إلغاء مرتجع المبيعات | يحتاج إعادة إنتاج (الشاشات موجودة) | `sales_return_records_picpos_screen.dart`، `sc_c2_cancel_sales_return_test.dart` | مفتوح |
| T05 | مرتجع البيع يظهر ضمن المصروفات | قيد المعالجة | `qa_sales_return_accounting_test.dart` (غير ملتزم) | معالجة جارية |
| T06 | الحجوزات يجب أن تستخدم أصناف الكتالوج | فجوة تصميم | `booking_catalog_editors.dart:76` | ينتظر نموذج المختبِر |
| T07 | شاشة استبدال الأصناف | طلب وضوح/تجربة استخدام + تغطية سلسلة | `picpos_pos_exchange.dart` | مفتوح |
| T08 | مرتجع المشتريات لا يُحفظ/لا يظهر/لا يُحذف | أُصلح الحفظ الصامت 4f1992ed؛ الإلغاء قيد المعالجة | `purchase_return_cancel_service.dart` (غير ملتزم) | إعادة اختبار |
| T09 | سند التحويل لا يظهر ولا أثر على المخزون | سلوك تصميمي مرحلي غير واضح (لا أثر قبل الإرسال) | `wh_transfer_service.dart:173,212` | قرار UX + إعادة إنتاج |
| T10 | آلية التصنيع غير واضحة | فجوة توثيق/واجهة (مساران متوازيان) | `manufacturing_dao.dart:369,477,1177` | مفتوح |
| T11 | حد الائتمان لا يُطبَّق | غير مثبت — الحارس موجود في 4 مواضع | انظر 2.8 | إعادة إنتاج بخطوات دقيقة |
| T12 | نقاط الولاء غير واضحة | فجوة وظيفية مؤكدة (لا استبدال، لا عكس) | انظر 2.19 | مفتوح |

## 4. عيوب مفتوحة أخرى من الوثائق الداخلية (حالتها عند HEAD غير محققة)
- `docs/plans/2026-10-31-master-audit-and-fix-plan.md` §10–§14: NOINV-01/04 (أُضيف سقف لاحقاً — يحتاج تأكيد)، VOID-02، RCV-02/03/04، F04–F09، FS-01/02/03/04/05/12/26، V3–V9، Y1، وردية بلا فرع، نافذة الإغلاق بيضاء في الوضع الداكن، ربط قالب بطابعة فرع، تاريخ إعادة طباعة المرتجع.
- `.agents/egm/cashier_phone_issues.md`: 4 مشكلات كاشير الهاتف.
- `.agents/invoice-designer/receipt_truncation.md`، `binding_not_applied.md`، `print_round_2026-11-12.md`: مسائل الطباعة.
- `.agents/permission_audit/report.md`: 36 صلاحية واجهة فقط، 22 شاشة بلا خريطة، `bookings_edit` و`tables_discount` غير منفّذين.
- ملاحظة صغيرة: تعليقات `test/scenarios/scenario_world.dart:39–40,73` تالفة الترميز (`???`) — لا أثر وظيفي.
