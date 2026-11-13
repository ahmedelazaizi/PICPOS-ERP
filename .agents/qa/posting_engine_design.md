# تصميم محرّك القيد الموحّد (PostingEngine) — PicPos ERP

> **النطاق:** تصميم فقط (قراءة كود، بلا تعديل وبلا تشغيل اختبارات). HEAD `c71766b8`.
> **المراجع:** `decisions_memo.md` الجزء الثاني (R1–R5، R8، R9) والقرارات 2-ب و3-أ و3-ج و3-هـ و9؛ `recipes_manufacturing_v1_plan.md` (ب-2 v201، C1).
> **حقائق المالك:** لا عملاء (لا قيود توافق رجعي ولا ترحيل بيانات)، المتوسط المرجّح وحده، الدينار (3 منازل) افتراضياً، وضعان: مستقل وخادم/عميل.
> **حدود التحقق:** كل حكم أدناه من قراءة الكود. لم أشغّل أي اختبار. ما يحتاج تشغيلاً موسوم **(يحتاج تحقق بالتشغيل)**، وله مخطط اختبار في §A.7.

---

## الملخص التنفيذي

| الخطر | الحكم | جوهر الدليل |
|---|---|---|
| **R1** قيد بيع المعادلة على الخادم قبل خصم الخامات | **مؤكَّد** (+ موضع ثانٍ في الاستبدال) | `api_sales_handler.dart:276` بلا `deferAutoPost` ← قيد Phase 8 ← ثم الخصم `:331-338` ← ثم `autoPostCashSale` يعود فارغاً `accounting_autopost_cash_sale_dao.dart:44-46`. ونفس التسلسل في `:1131-1199` (شق البيع في الاستبدال). والآجل لا يقرأ `sale_bom_consumptions` أصلاً `accounting_autopost_documents_dao.dart:218-226` |
| **R2** الخصم المزدوج | **مؤكَّد** (حين `trackInventory=true`، وهو الافتراض) | `sales_mutations_dao.dart:409-441` + `manufacturing_dao.dart:1210-1211`؛ والمرتجع يعيد الاثنين `returns_repository_impl.dart:394-414,635-639` |
| **R3** محرّكان بقواعد متباعدة | **مؤكَّد مع تصحيحات** | ضريبة غير مربوطة: رفض مقابل طي. التوصيل: **كلاهما يطوي**. فحص الفترة: فحص المصنع زائد لا متعارض. وثلاث قواعد مختلفة لاختيار نقدي/آجل (N2) |
| **R4** نموذج الأغراض | **مؤكَّد** | سقوط مزدوج إلى رمز ثابت `accounting_dao_reads.dart:1004-1008,1014-1021`؛ تخطٍّ صامت `cash_sale_dao.dart:432`؛ ربط `view` يُعاد توجيهه للورقة الأولى بصمت `:1076-1093` |
| **R5** لاذرّية | **مؤكَّد جزئياً** | لاذرّية `createSalesInvoice` تقع فقط للمنادي بلا معاملة خارجية. وفي الإقفال والولاء ابتلاع للأخطاء. **أما «التداخل يسبب deadlock/517» فغير مؤكَّد:** Drift 2.32.1 يحوّل التداخل إلى SAVEPOINT على الاتصال نفسه في SQLite وPG، والكود يتداخل اليوم بثلاثة مستويات على المسار الساخن |
| **N1 (جديد، S1)** مرتجع مختلط يُسقط عكس تكلفة السطور العادية | **مؤكَّد** | `accounting_autopost_sales_return_dao.dart:328-330`: `effectiveCogs` = استهلاك الخامات **بدلاً من** `cogsAmount`، لا مضافاً إليه |
| **N2 (جديد، S2)** ثلاث قواعد لاختيار نقدي/آجل للفاتورة نفسها | **مؤكَّد** | `sales_mutations_dao.dart:629-637` (`paid==0`)، `autopost_repair_dao.dart:79-85` (أي باقٍ)، `sales_repository_impl.dart:824-845` (`paymentMethod=='cash'`) |
| **N3 (جديد، S3)** `deferAutoPost` يتخطى طلب الاعتماد | **مؤكَّد** | `sales_mutations_dao.dart:583-588` يعود قبل Phase 8.5 `:734-748`. فتمرير العلامة على الخادم (علاج R1) يُسقط الاعتماد ما لم يُعالَج |

**أعجل ترقيع:** WP2. على الخادم: `deferAutoPost: true` في موضعَي `createSalesInvoice` بمعالج الـAPI، ثم قيد واحد بعد الخصم بدالة الإرسال نفسها، ثم قراءة `sale_bom_consumptions` في الآجل. مع اختبار انحدار عبر `ApiSalesHandler.postSale`. ≈ 2 ساعة، 3 ملفات.

---

# (A) النتائج المتحقَّق منها

## A.1 — R1: قيد البيع على الخادم يسبق خصم الخامات

**الحكم: مؤكَّد من قراءة الكود.** وأوسع مما ورد في المذكرة: يقع في موضعين.

**تسلسل النداءات — `POST /api/sales` (بيع نقدي لوجبة بمعادلة):**
1. `api_sales_handler.dart:269` يفتح `db.transaction(...)`، وهي المعاملة الخارجية.
2. `:276-327`: `db.createSalesInvoice(...)` **بلا** `deferAutoPost` (الافتراض `false`، `sales_mutations_dao.dart:73`).
3. داخل الـDAO: `transaction(...)` في `:89-577` تصير **SAVEPOINT** تحت المعاملة الخارجية (§A.5). فيها يُخصم الصنف نفسه إن كان `trackInventory` (`:409-441`)، وتُكتب إيصالات الخزنة (`:484-571`).
4. `:589-638` (Phase 8) ← `autoPostCashSale(sale)` ← `transaction` (`accounting_autopost_cash_sale_dao.dart:39`) ← استعلام `sale_bom_consumptions` (`:392-400`) **فيعود صفراً**، لأن الصفوف لم تُكتب بعد.
   - تكلفة السطر تُحسب من `sales_invoice_items.cost_price` (`:402-417`). والاستثناء `NOT IN (consumptions)` لا يستثني شيئاً لأن الجدول فارغ.
   - إن كانت تكلفة الوجبة صفراً، فالسياسة الافتراضية `warn` لا ترمي (`sale_cost_resolver.dart:15`؛ `:369-378`)، فيخرج القيد «مدين نقدية / دائن مبيعات» بلا تكلفة.
   - **وإن كان للوجبة متوسط موجب** (أُنتجت سابقاً)، يحمل القيد تكلفة **التام** لا الخامات. فالقيمة خاطئة لا صفرية فقط.
5. `createJournalEntry` يكتب القيد بمعرّف `je-sale-<gid>-post` (`:452-471`)، ثم تُقفل الفاتورة (`:475-483`).
6. عودة إلى المعالج `:331-338` ← `_applyServerAutoDepleteForSale` (`api_sales_post_support.dart:252-301`) ← `applyAutoDepleteForSale` (`manufacturing_dao.dart:1132`)، فتُخصم الخامات وتُكتب صفوف الاستهلاك (`:1290-1302`).
7. `:341-348` ← `db.autoPostCashSale(createdInv)` ← `hasAutoPostEntry('sale', id)` = true (`cash_sale_dao.dart:44-46`) ← `return null`. **تكلفة الخامات لا تصل الأستاذ أبداً.**

**الموضع الثاني (جديد):** شق البيع في الاستبدال عبر الـAPI، `api_sales_handler.dart:1131-1199`: `createSalesInvoice` بلا `deferAutoPost` (`:1131-1160`)، ثم `applyAutoDepleteForSale` (`:1164-1193`)، ثم `autoPostCashSale` (`:1196-1199`). التسلسل نفسه حرفياً.

**البيع الآجل:** على الخادم، Phase 8 يختار `autoPostCreditSale` حين `paid == 0` (`sales_mutations_dao.dart:629-634`). استعلام تكلفته `SUM(quantity*quantity_in_base*cost_price)` على **كل** السطور (`accounting_autopost_documents_dao.dart:218-226`)، فلا يقرأ الاستهلاك ولا يستثني السطر المغطى. لذلك **حتى بعد تصحيح الترتيب** يبقى الآجل بلا تكلفة خامات. والاستثناء في `:180-189` يخص فحص التكلفة الصفرية وحده.

**لماذا لا يلتقطه اختبار قائم:** `test/integration/bom_sale_cogs_test.dart:276-395` يزرع صفوف الاستهلاك **يدوياً**، ثم ينادي `autoPostCashSale` مباشرة. فهو يثبت أن الدالة تقرأ الجدول، ولا يمر بتسلسل المعالج. ولا يوجد اختبار `postSale` لصنف بمعادلة: بحثت عن `ApiSalesHandler` في `test/`، ولا أحد منها يزرع BOM.

**الأثر:** في وضع الخادم/العميل، كل بيعة وجبة نقداً أو آجلاً: تكلفة المبيعات ناقصة بقيمة الخامات، ورصيد المخزون في الأستاذ أعلى من الفعلي.

## A.2 — R2: الخصم المزدوج لصنف المعادلة

**الحكم: مؤكَّد.** الشرط: `products.trackInventory = true`، وهو الافتراض (`product_tables.dart:109-110`)، مع BOM بسياسة `always_auto_deplete`.

**تسلسل البيع:**
1. `sales_mutations_dao.dart:409-441`: `adjustStock(-qty, type:'sale')` للصنف التام.
2. `manufacturing_dao.dart:1209-1212`: `fromAutoDeplete = item.qty` (الكمية كلها خامات)، ثم `consumeBomComponentsAtomic` (`:1265-1278`). الرد على التام موجود في `prefer_finished_stock` وحده (`:1213-1249`).
3. القيد يستثني تكلفة سطر التام المغطى: المصنع (`journal_entry_factory.dart:340-345`)، والـDAO (`cash_sale_dao.dart:343-352,410-416`).
4. ⇒ كمية التام تنقص **بلا رجل دائنة لقيمتها**. والاختبار `test/unit/auto_deplete_for_sale_test.dart:85-91` يقرّ النقص الكمي صراحة.

**المرتجع (`returns_repository_impl.dart`):** يعيد التام بتكلفة السطر المجمّدة (`:394-414`)، **ويعيد** الخامات بـ`reverseSaleConsumption` (`:635-639` ← `manufacturing_dao.dart:1358-1443`).

**N1 (جديد، S1): المرتجع المختلط يُسقط عكس تكلفة السطور العادية.**
- `totalCogsReturn` يجمع `item.costPrice × qty` لكل السطور، ومنها التام (`returns_repository_impl.dart:435`).
- `autoPostSalesReturn` يقرّر: `effectiveCogs = reversalCogs.isNotEmpty ? Σ reversalCogs : cogsAmount` (`accounting_autopost_sales_return_dao.dart:328-330`)، أي **استبدال لا جمع**.
- مثال: مرتجع فيه صنف عادي بتكلفة 10 ووجبة خاماتها 132.24. يُدين المخزون بـ132.24 فقط، والصنف العادي **عاد إلى الرف فعلاً**. فالأستاذ أقل من الفعلي بـ10.
- وهذا الخلل نفسه الذي أُصلح في البيع (`bom_sale_cogs_test.dart:127-183`)، باقٍ في المرتجع.

**عيب ثانوي (C5 في المذكرة):** `reverseSaleConsumption` لا يعلّم الصفوف إلا عند الإرجاع الكامل (`manufacturing_dao.dart:1435-1442`)، فإعادة محاولة مرتجع جزئي تعيد الخامات مرتين. ويُمرَّر `salesReturnId: invoice.id`، أي رقم **الفاتورة الأصلية** (`returns_repository_impl.dart:637`)، فلا يميّز حدث مرتجع عن آخر.

## A.3 — R3: محرّكان لنفس المستند

**الحكم: مؤكَّد**، مع تصحيح بندين في المذكرة وإضافة ثلاثة فروق.

| البعد | المصنع `JournalEntryFactory.generateSalesAccountingEntry` (المستقل) | الـDAO `autoPostCashSale`/`autoPostCreditSale` (الخادم، الإصلاح، التعديل، التوصيل) |
|---|---|---|
| ضريبة المخرجات غير مربوطة | **يرمي** (`journal_entry_factory.dart:475-479`) | **يطوي** في المبيعات مع تحذير (`accounting_autopost_dao.dart:66-80`) |
| إيراد التوصيل غير مربوط | **يطوي** مع تحذير (`:480-486`). تصحيح: المذكرة لم تذكره | يطوي (`:67-68,72`) |
| الخصم | من المنادي `salesDiscount`، ومبيعات إجمالية = الصافي + الخصم (`:515-538`) | مشتق `subtotal − net` حين الخصم > 0 والحساب مربوط (`:72-79`)، **وإلا لا رجل خصم** |
| تكلفة المعادلة | `cogsBreakdown` من الذاكرة (`:375-378,587-606`) | النقدي من الجدول (`cash_sale_dao.dart:392-400`)؛ **والآجل لا شيء** |
| حساب مخزون التكلفة | من `CogsLine.inventoryAccountId` (دائماً 1136، `manufacturing_dao.dart:1165-1177`) و`inventory` | `inventory` دائماً (`cash_sale_dao.dart:429-431`) |
| غياب حساب التكلفة/المخزون | `_requireAccount` يرمي (`journal_entry_factory.dart:124,438,573`) | **يتخطى الرجلين بصمت** (`cash_sale_dao.dart:432`؛ `documents_dao.dart:234`) |
| رجل النقدية | صفوف الخزنة للمستند، ثم السقوط إلى `cash`/`bank` العام (`:383-416`) | خزنة الإيصال، ثم افتراضي الفرع، ثم الإقليم، ثم العام (`accounting_autopost_dao.dart:84-121,147-170`) |
| `referenceType` | `'sales_invoice'` (`:637`) | `'sale'` (`cash_sale_dao.dart:464`) |
| المعرّف | عشوائي: لا `globalId` (`:217-226`) فيولّد الكاتب UuidV7 (`accounting_dao_writes.dart:93`) | حتمي `je-sale-<gid>-post` (`cash_sale_dao.dart:452-470`) |
| فحص الفترة | `fiscalYear.isClosed` فقط (`:231-245`) | الكاتب: `validateFinancialPeriod`، أي وجود السنة وإقفالها والشهر المقفل (`accounting_dao_reads.dart:119-158`) |
| حارس الازدواج | يمر بحارس الكاتب بالأسماء البديلة `sale↔sales_invoice` (`accounting_dao_writes.dart:127-161`) | `'sale'` **معفى** من حارس الكاتب لأنه في `kMultiJeReferenceTypes` (`database_sql_constants.dart:56-66`)؛ والحماية من `hasAutoPostEntry('sale')` وحده (`:44-46`) ومن `globalId` |

**تصحيح بند الفترة:** فحص المصنع **زائد لا متعارض**. الكاتب يفحص دائماً وبشروط أشد، و`createSalesInvoice` يفحص مرة ثالثة (`sales_mutations_dao.dart:98-101`). فهي ثلاث نقاط فحص لنفس الشيء، ولا تؤدي إلى نتيجتين مختلفتين.

**N2 (جديد): ثلاث قواعد لاختيار نقدي/آجل.**
- الإنشاء: آجل فقط إن `paid == 0` (`sales_mutations_dao.dart:629-631`).
- الإصلاح: آجل إن وُجد أي باقٍ (`autopost_repair_dao.dart:79-85`). فالبيعة **الجزئية** تُرحَّل عند الإصلاح بـ`autoPostCreditSale`، ورجل نقدها يُحلّ من خزنة `cash` حتى لو دُفعت بالبطاقة (`documents_dao.dart:94-104`).
- التعديل: `isCash = paymentMethod == 'cash'` (`sales_repository_impl.dart:824-845`). فبيعة بطاقة كاملة الدفع تُعاد بـ`autoPostCreditSale`.

**N4 (جديد): المستند يغيّر محرّكه عند التعديل.** فاتورة مستقلة رحّلها المصنع، تُعاد عند التعديل بالـDAO (`sales_repository_impl.dart:824-845`)، فيتغير شكل قيدها بين المحركين.

**كود ميت:** المصنع فيه `generatePurchaseAccountingEntry`/`generateReturnAccountingEntry`/`generateClosingAccountingEntry` (`journal_entry_factory.dart:651,759,879`). لا منادي لها في `lib/` إلا تمرير `accounting_service.dart:285,312,379`، فهي تُحذف مع WP9.

## A.4 — R4: نموذج أغراض الحسابات

**الحكم: مؤكَّد.**
- **سقوط مزدوج صامت:**
  - `getAccountByPurpose` يسقط إلى `accountPurposes[purpose]` إن لم يجد ربطاً (`accounting_dao_reads.dart:1004-1008`).
  - ثم `getMappedAccountCode` يعيد `defaultCode` إن جاء null (`:1014-1021`).
  - ثم `getAccountByCode` قد يعيد null، فيتخطى المنادي الرجل.
- **إعادة توجيه صامتة:** `getLeafAccountByPurpose` يحوّل الربط إلى حساب `view` نحو **أول ورقة** تحته، بسطر في السجل فقط (`:1076-1093`). فالقيد يقع على حساب لم يختره أحد.
- **أنماط متناقضة عند غياب حساب:**
  - رفض: `purchase_dao.dart:482-488`؛ `manufacturing_dao.dart:439-441,645-650,701-706`؛ `accounting_autopost_sales_return_dao.dart:232-238`.
  - طي: R3.
  - تخطٍّ: `cash_sale_dao.dart:432`؛ `documents_dao.dart:234`؛ `sales_return_dao.dart:344`؛ ضريبة المدخلات `purchase_dao.dart:538` (فيصل الكاتب إلى «المدين لا يساوي الدائن» برسالة مضللة).
  - طي حساب الخامات في المخزون إن غاب: `purchase_dao.dart:510-512`.
- **الغرض حسب نوع الصنف:** ثنائي فقط، `raw_material → raw_materials` وكل ما عداه `inventory` (`accounting_dao_reads.dart:35-36`). وأنواع الصنف المخزنة: `general/raw_material/finished_goods/service` (`product_tables.dart:129-131`)، فلا تغليف ولا نصف مصنّع.
  - 1132 «مواد التغليف» و1134 «تام الصنع» مزروعان (`database_seeder_accounts.dart:66,68`)، ولا غرض يشير إليهما.
  - الإتمام يدين `inventory` (`manufacturing_dao.dart:684-693`).
  - الصرف يدائن `raw_materials` لكل مكوّن (`:432-437`).
  - البيع والمرتجع والتحويل على `inventory` (`cash_sale_dao.dart:429-431`؛ `wh_transfer_service.dart:270-273,335-338`).
- **أغراض مختلفة على حساب واحد** (`accounting_dao_reads.dart:585-619`): `opening_equity`=`retained_earnings`=313، `cogs`=`purchases`=5211، `purchase_discount`=`discount_received`=4316، `op_expenses`=`misc_expense`=6214.
- **أغراض ناقصة:** التزام الولاء، وتام الصنع، والتغليف، ونصف المصنّع، وهالك المرتجعات، وخسائر الإنتاج غير الطبيعية، وفروق العملة (مكتوب ثابتاً 6313 بحسب المذكرة).
- **تناقض في البذرة:** 4211/4212 نوعهما `revenue` في `seedChartOfAccounts` (`database_seeder_accounts.dart:189-190`)، و`contra_revenue` في `syncDefaultAccounts` (`accounting_dao_writes.dart:1032-1033`). والكاتب يبني على `contra_revenue` إسناد مركز التكلفة (`:360-363`).

## A.5 — R5: اللاذرّية، وهل التداخل يسبب deadlock فعلاً؟

### A.5.1 ما تأكّد
1. **`createSalesInvoice`** يكتب القيد بعد إغلاق معاملته (`sales_mutations_dao.dart:577-589`)، ويبتلع الفشل إلى `failed_autoposts` مع إعادة محاولة بعد 150ms (`:640-731`).
   - **لكن:** حين يكون المنادي داخل معاملة خارجية (معالج الـAPI `:269`، والمنسّق `sales_transaction_orchestrator.dart:199`، وتعديل الفاتورة)، يعمل Phase 8 **داخل** المعاملة الخارجية. فاللاذرّية تخص المنادين بلا معاملة خارجية فقط، وقائمتهم الكاملة **(يحتاج حصراً)**.
   - **خطر إضافي (يحتاج تحقق بالتشغيل):** إغلاق إعادة المحاولة `unawaited(Future.delayed(...))` (`:663-730`) يُنشأ داخل منطقة (Zone) المعاملة الخارجية حين توجد. ويعمل بعد اكتمالها، فيستعمل `Transaction` مغلقة. والمتوقع أن Drift يرميها، فيقع الفشل في `catch (_)` صامتاً (`:726`).
2. **إقفال الوردية:** ثلاث خطوات منفصلة (`treasury_shift_dao.dart:201-331`):
   - فشل حركة الفرق في الخزنة **يُبتلع** (`:242-259`).
   - فشل قيد الفرق يُسجَّل، ثم تُعاد فتح الوردية ويُرمى الخطأ (`:262-315`). أي **تعويض لا ذرّية**، وحركة الفرق في الخزنة تبقى مكتوبة إن نجحت قبله.
3. **الولاء:** `awardLoyaltyForSale` يبتلع أي خطأ (`loyalty_flow_dao.dart:194-217`). ويُنادى بعد Phase 8 خارج معاملة الفاتورة (`sales_mutations_dao.dart:750-752`)، أو داخل معاملة المنسّق في مسار `deferAutoPost` (`:585-586`).
   - **خطر على PG:** `_loyaltyGidExists` (`:202`) تُنفَّذ **خارج** الـSAVEPOINT الداخلي (`:203`). فإن فشلت جملة SQL هنا داخل معاملة PG خارجية، تتسمم المعاملة (25P02). والـ`catch` يبتلع، ثم يفشل `COMMIT` برسالة غامضة. وتعليق الكاتب نفسه يحذّر من هذا النمط (`accounting_dao_writes.dart:592-598`).
4. **تالف المرتجع:** قيد مستقل بمرجع `sales_return_damaged` و`referenceId` الفاتورة الأصلية (`returns_repository_impl.dart:675-713`)، وهذا النوع ليس في `kMultiJeReferenceTypes` (`database_sql_constants.dart:56-131`). فالمرتجع التالف الثاني على الفاتورة نفسها يُبتلع قيده (R8).

### A.5.2 هل المعاملات المتداخلة تسبب deadlock في هذا الإعداد؟ **لا بطبيعتها (غير مؤكَّد).**
- **فتح الاتصال:**
  - SQLite: `NativeDatabase.createInBackground` باتصال واحد في isolate خلفي، WAL، و`busy_timeout=60000` (`connection_io.dart:66-121`)، و`AppDatabase` singleton (`database.dart:571-581`).
  - PG: `PgDatabase` من `drift_postgres` 1.3.1 بجلسة واحدة `isSequential: true` (`connection_io.dart:137-155`؛ `pg_database.dart:9-22`).
  - `AppDatabase.transaction` يلفّ `super.transaction` بعدّاد عمق فقط (`database.dart:620-633`).
- **دلالة Drift 2.32.1** (`pubspec.lock`؛ `drift/lib/src/runtime/api/connection_user.dart:478-500`): إن كان المحرّك المحلول `Transaction` وتدعم التداخل، يبدأ `beginTransaction()` متداخلاً. والمنفّذ القائم على الجمل يبني المتداخل بـ`savepoint(depth)` / `release(depth)` / `rollbackToSavepoint(depth)` (`engines.dart:207-211`، وفي `delegates.dart:6` `SAVEPOINT s$depth`)، و`supportsNestedTransactions => true` (`engines.dart:249-255`).
  - PG يستعمل `NoTransactionDelegate` (`pg_database.dart:51`)، أي هذا المنفّذ نفسه، فتعمل SAVEPOINT على PG.
  - NativeDatabase يدعم التداخل بنص التوثيق (`connection_user.dart:450-453`).
- **الدليل من الكود نفسه:** التداخل يعمل اليوم على المسارات الساخنة:
  - معالج الـAPI ← `createSalesInvoice` ← `autoPostCashSale` ← `createJournalEntry`، أربعة مستويات (`api_sales_handler.dart:269` ← `sales_mutations_dao.dart:89` ← `cash_sale_dao.dart:39` ← `accounting_dao_writes.dart:109`).
  - التصنيع (`manufacturing_dao.dart:372,443`).
  - المرتجع (`returns_repository_impl.dart:359,642`).
  - تعديل الفاتورة (`sales_repository_impl.dart:826-846`).
  - والكود يقرّ بأن التداخل SAVEPOINT (`database_numbering.dart:30-34`؛ `sales_transaction_orchestrator.dart:1071-1074`).
- **ما الذي يُنتج 517 إذن؟** `SQLITE_BUSY_SNAPSHOT` (517) خطأ **بين اتصالين** في WAL. اتصال بدأ معاملة مؤجلة (deferred) وقرأ، ثم حاول الترقية إلى كتابة بعد أن كتب اتصال **آخر**، فيرجع فوراً بلا انتظار `busy_timeout`. ولا ينتج من SAVEPOINT على الاتصال نفسه. فالأسباب المرجّحة **(يحتاج تحقق بالتشغيل)**:
  - (أ) اتصال/عملية ثانية على الملف نفسه. تعليق `busy_timeout` «Multi-client fix» (`connection_io.dart:111-112`) يوحي بوجودها.
  - (ب) معاملات طويلة تبدأ بقراءات ثم تكتب. مثال: `createSalesInvoice` يقرأ الفترة والحد الائتماني قبل أول كتابة (`:98-140`)، فتطول نافذة الترقية حين تُدمج الخطوات.
  - (ج) نداء HTTP داخل معاملة خارجية. `createJournalEntry` يرسل القيد للخادم في وضع العميل بعد «التزامه» (`accounting_dao_writes.dart:656-687`). لكن التزامه حين يكون متداخلاً `RELEASE` فقط، فيبقى قفل Drift الداخلي محجوزاً طوال زمن الشبكة. وهذا يُنتج **تعليقاً** (كما في «التجمّد» الموصوف `returns_repository_impl.dart:491-496`) لا 517.
- **الخلاصة التصميمية:** الإرجاع إلى معاملة واحدة آمن من جهة Drift، بثلاثة شروط:
  1. لا انتظار شبكة ولا `unawaited` يعمل بعد الإغلاق داخل المعاملة.
  2. أول جملة في معاملة المستند **كتابة** على SQLite (write-first)، فتأخذ قفل الكتابة مبكراً ويعمل `busy_timeout`.
  3. لا `try/catch` يبتلع خطأ SQL داخل معاملة PG إلا داخل SAVEPOINT خاص به.

## A.6 — جدول قابلية الإثبات بالاختبار

| البند | اختبار قائم يثبته؟ | اختبار جديد مطلوب |
|---|---|---|
| R1 نقدي | لا (`bom_sale_cogs_test.dart:358-394` يتجاوز التسلسل) | T-R1a |
| R1 آجل | لا | T-R1b |
| R1 الاستبدال | لا | T-R1c |
| R2 بيع | جزئياً (`auto_deplete_for_sale_test.dart:85-91` يقرّ النقص الكمي) | T-R2a (التقييم ≠ الأستاذ) |
| R2 مرتجع + N1 | لا | T-R2b |
| R3 ضريبة غير مربوطة | لا (يحتاج مقارنة المسارين) | T-R3a |
| N2 قواعد الإرسال | لا | T-R3b |
| R4 السقوط الصامت | لا | T-R4a |
| R5 تداخل SAVEPOINT | ضمنياً (كل اختبارات `postSale` تمر بأربعة مستويات) | T-R5a (صريح) |
| R5 مصدر 517 | لا | T-R5b |
| R5 إعادة المحاولة في منطقة مغلقة | لا | T-R5c |
| R8 تالف ثانٍ | لا | T-R8a |

## A.7 — مخططات الاختبارات الجديدة

كلها على `AppDatabase.forTesting()` + `syncDefaultAccounts()`، وعلى نمط `test/audit_repro/server_client/sp23_api_sales_test.dart:31-91` لمسار الـAPI. ملف مقترح: `test/integration/posting_characterization_test.dart`.

**مساعد مشترك `seedRecipeMeal()`:**
- خامة `RAW` (`productType: raw_material`, `costPrice 11.02`, رصيد 100 بـ`adjustStock(opening_stock, unitCost 11.02)`).
- وجبة `MEAL` (`trackInventory: true`, `costPrice 20`). الرقم 20 مقصود ليختلف عن تكلفة الخامات (درس `bom_sale_cogs_test.dart:379-382`).
- BOM `autoDepleteOnSale: true`, `depletionPolicy: 'always_auto_deplete'`, `expectedQuantity: 1`، ومكوّن 1×RAW.

- **T-R1a (API، نقدي):** `postSale` لـ12 وجبة بسعر 50، `globalId` موجود. المتوقع بعد الإصلاح:
  - قيد واحد `referenceType='sale'`.
  - `Σ debit(cogs) = 12×11.02 = 132.24`.
  - دائن المخزون (غرض الخامة) = 132.24.
  - لا تكلفة للوجبة (لا 240).
  - **اليوم:** يفشل (240 أو 0 حسب `costPrice`).
- **T-R1b (API، آجل):** نفسه بـ`paid: 0`، `paymentMethod: credit`، وعميل مسمّى. المتوقع: مدين الذمة 600، والتكلفة 132.24.
- **T-R1c (API، استبدال):** طلب الاستبدال (`postExchange`، الدالة المحيطة بـ`api_sales_handler.dart:1131`)، وشق البيع فيه وجبة. المتوقع: تكلفة شق البيع = Σ الخامات.
- **T-R2a (مستقل، المنسّق):** بيع وجبة عبر `SalesTransactionOrchestrator.createSalesInvoice`. المتوقع بعد الإصلاح: `MEAL.currentStock` لا يتغير، و`Σ(qty×WAC)` لكل غرض مخزون = رصيد حسابه في الأستاذ. **اليوم:** رصيد MEAL ينقص بلا قيد.
- **T-R2b (مرتجع مختلط):** فاتورة فيها صنف عادي (تكلفة 10) + وجبة، ثم مرتجع كامل عبر `ReturnsRepositoryImpl`. المتوقع: مدين المخزون = 10 + 132.24. **اليوم:** 132.24 فقط (N1).
- **T-R3a (تكافؤ المحركين):** فك ربط `output_vat` (حذف صف `account_mappings` وإعادة تسمية رمز 2121 لإبطال السقوط)، ثم بيعة خاضعة للضريبة عبر المنسّق المستقل وأخرى عبر `postSale`. المتوقع الموحَّد: **رفض في الاثنين**. **اليوم:** المستقل يرفض، والخادم يقبل ويطوي.
- **T-R3b (N2):** بيعة جزئية (100، مدفوع 40 بطاقة) عبر `createSalesInvoice`، ثم حذف قيدها وتشغيل `repostOrphanedSalesInvoices`. المتوقع: سطور القيد المعاد = سطور الأصلي. **اليوم:** رجل 40 على خزنة النقد لا البنك.
- **T-R4a:** ربط `inventory` بحساب `view` (113). بيعة صنف عادي. المتوقع: رفض برسالة «غرض مربوط بحساب تجميعي». **اليوم:** تُرحَّل على أول ورقة تحت 113، أي 1131 الخامات.
- **T-R5a (تداخل صريح):** `db.transaction(() async { await db.createSalesInvoice(... deferAutoPost:false); throw X; })`. المتوقع: لا فاتورة ولا قيد ولا حركة. يثبت أن قيد Phase 8 داخل المعاملة الخارجية يُرجع معها، أي أن SAVEPOINT يعمل. ونسخة PG في `test/integration_pg/`.
- **T-R5b (مصدر 517):** ملف مؤقت WAL، واتصالان `NativeDatabase(file)`. الاتصال A: `BEGIN` ثم `SELECT` ثم انتظار، والاتصال B: `INSERT` + commit، ثم A: `INSERT`، فالمتوقع `SqliteException(517)`. وفي النسخة الثانية اتصال واحد مع `transaction` متداخل ثلاثة مستويات: لا خطأ. يثبت أن 517 بين اتصالين.
- **T-R5c:** داخل `db.transaction` خارجية: `createSalesInvoice` مع حقن فشل في القيد (فك ربط `sales` بحذف 4121). انتظار 300ms بعد الاكتمال، ثم فحص هل بقي صف `failed_autoposts` وهل نجحت إعادة المحاولة. المتوقع اليوم: إعادة المحاولة تفشل صامتة.
- **T-R8a:** مرتجعان تالفان جزئيان على الفاتورة نفسها. المتوقع: قيدا تالف. **اليوم:** واحد.

---

# (B) التصميم المستهدف: محرّك قيد واحد

## B.1 المبادئ
1. **مصدر واحد للقواعد:** دوال نقية `PostingEngine.<doc>(snapshot, book) → PostingPlan`، بلا IO، تبني السطور من **المستند المحفوظ وحركاته**.
2. **نداء واحد لكل حدث مستند، داخل معاملته، بعد كتابة كل الحركات** (المخزون، الاستهلاك، الخزنة، الذمة).
3. **رفض صارم (fail-closed):** لا سقوط إلى رمز ثابت، ولا طي، ولا تخطٍّ صامت لرجل. غرض غير مربوط أو مربوط بحساب تجميعي ⇒ `PostingConfigException` ⇒ تُرجع المعاملة كلها.
4. **idempotency:** مفتاح القيد `(documentType, documentGlobalId, role, revision)` ⇒ `globalId` حتمي UUIDv5. الحارس الوحيد هو `globalId` الفريد، ويُلغى حارس `(referenceType, referenceId)` لأنواع المحرك.
5. **فحص فترة في نقطة واحدة:** `PostingWriter` ← `validateFinancialPeriod(postingDate)`. يُحذف `_checkPeriodLock` من المصنع وفحص `createSalesInvoice:98-101`، فيبقى فحص الكاتب ممراً واحداً.
6. **حساب بالوحدات الصغرى:** كل الأرجل `int` بـ`FinancialUtils.toMinorUnits`، والمحرك يضمن `Σd == Σc` حرفياً. سماحية الكاتب (`accounting_dao_writes.dart:203-317`) تبقى للقيود اليدوية فقط.

## B.2 البنية (ملفات جديدة بلا تغيير مخطط Drift)

```
lib/accounting/posting/
  posting_engine.dart          // نقي: salesInvoice, salesReturn, purchaseInvoice, purchaseReturn,
                               //       stockTransferDispatch/Receive, manufacturingIssue/Overhead/Receipt,
                               //       shiftClose, reverse(plan)
  posting_snapshots.dart       // SalesDocSnapshot, ReturnSnapshot, PurchaseSnapshot, ... (قيم غير قابلة للتعديل)
  posting_purposes.dart        // enum PostingPurpose + PurposeSpec(mandatoryWhen, expectedType, normalSide)
  account_book.dart            // AccountBook: purpose→Account محلول مرة واحدة لكل معاملة؛ يرمي عند الغياب
  posting_ids.dart             // PostingIds.journal(docType, docGid, role, rev) → UUIDv5
  posting_writer.dart          // غير نقي: load snapshot → engine → period gate → idempotent write
  posting_config_check.dart    // فحص الإقلاع
  consumption_mode.dart        // ConsumptionModeResolver (مشتق اليوم، عمود v201 لاحقاً)
```

**الواجهة:**
```dart
class PostingPlan {            // ناتج نقي
  final List<JournalDraft> entries;   // عادةً واحد؛ المرتجع قد يحمل إعادة تصنيف ضمن السطور نفسها
}
class JournalDraft {
  final String documentType;   // 'sales_invoice' | 'sales_return' | 'purchase_invoice' | ...
  final String documentGid;
  final String role;           // 'post' | 'deferred' | 'delivered' | 'void' | 'issue' | 'receipt' | ...
  final int revision;          // 0 أصلي؛ n لإعادة الترحيل بعد عكس
  final DateTime postingDate;
  final String referenceType;  // للتقارير فقط (يبقى 'sale' / 'sales_return' ...)
  final int referenceId;
  final List<PlannedLine> lines; // {purpose, accountId, debitMinor, creditMinor, partyId?, costCenterId?, memo}
}

abstract final class PostingEngine {
  static PostingPlan salesInvoice(SalesDocSnapshot s, AccountBook b);
  static PostingPlan salesReturn(ReturnSnapshot r, AccountBook b);
  static PostingPlan purchaseInvoice(PurchaseSnapshot p, AccountBook b);
  static PostingPlan purchaseReturn(PurchaseReturnSnapshot p, AccountBook b);
  static PostingPlan stockTransfer(TransferSnapshot t, TransferLeg leg, AccountBook b);
  static PostingPlan manufacturing(MfgSnapshot m, MfgEvent e, AccountBook b); // issue|overhead|receipt|abnormalLoss
  static PostingPlan shiftClose(ShiftSnapshot s, AccountBook b);
  static PostingPlan reverse(JournalSnapshot original, {required String role, required DateTime date});
}

class PostingWriter {          // في AppDatabase extension أو خدمة تأخذ db
  /// MUST be called inside the document's open transaction (asserts isInTransaction).
  Future<List<int>> postSalesInvoice(int invoiceId);   // يحمّل snapshot من الجداول نفسها
  Future<List<int>> postSalesReturn(String returnGid);
  ...
}
```

**`AccountBook`:** يُبنى مرة لكل معاملة من `account_mappings` (الربط العام + مركز التكلفة)، **بلا** `accountPurposes` الثابت. `book.require(purpose)` يرمي `PostingConfigException(purpose, reason)`، والأسباب: `unmapped | inactive | view | wrongType`. وحسابات الأطراف والخزائن تُحلّ عبر `book.partyAccount(partyId)` و`book.safeAccount(safeId)`، وترمي إن غاب `accountId`/`linkedAccountId`. لا سقوط إلى حساب المراقبة ولا إلى خزنة الفرع الافتراضية.

## B.3 نموذج الأغراض: غرض واحد ↔ حساب واحد

| الغرض | الحساب المزروع | إلزامي متى | يُشتق من |
|---|---|---|---|
| `inv_raw_materials` | 1131 | دائماً | `productType=raw_material` |
| `inv_packaging` | 1132 | دائماً | `productType=packaging` (قيمة جديدة في عمود نصي، بلا مخطط) |
| `inv_semi_finished` | **جديد** «مخزون نصف مصنّع»، رمز مقترح 1139 (يُتحقق من خلوّه) | التصنيع مفعّل | `productType=semi_finished` |
| `inv_finished_goods` | 1134 | دائماً | `productType=finished_goods` |
| `inv_trade_goods` (بديل `inventory`) | 1136 | دائماً | `productType=general` |
| `wip` | 1133 | التصنيع مفعّل | — |
| `goods_in_transit` | 1138 (عنوان «بضاعة بالطريق» فقط) | التحويل المرحلي | — |
| `cogs` | 5211 | دائماً | (حساب واحد في V1؛ فرعيات لكل نوع لاحقاً، قرار 4) |
| `sales` | 4121 | دائماً | (أو `revenueAccountId` للفاتورة، C2) |
| `sales_returns` (contra) | 4211 `contra_revenue` | دائماً | — |
| `sales_discount` (contra) | 4212 `contra_revenue` | دائماً | — |
| `delivery_revenue` | 414 | التوصيل مفعّل | — |
| `output_vat` | 2121 | الضريبة مفعّلة | — |
| `input_vat` | 1141 | الضريبة مفعّلة | — |
| `receivables` (مراقبة لإنشاء الفرعيات فقط) | 1121 | دائماً | — |
| `payables` (مراقبة) | 2111 | دائماً | — |
| النقدية/البنك/كليك | **حساب الخزنة** `safes.linkedAccountId` | لكل خزنة نشطة | الخزنة في `safe_transactions` |
| `customer_advances` | 2134 | الحجوزات/العربون | — |
| `deferred_revenue` | 2133 | التوصيل المؤجل | — |
| `loyalty_liability` | **جديد** (رمز تحت 213 يُتحقق منه) | الولاء مفعّل (قرار 8) | — |
| `rounding_difference` | 4319 | التقريب مفعّل | — |
| `inventory_shrinkage` | 6216 | دائماً | — |
| `return_spoilage` | **جديد** تحت مجموعة التكلفة | المعادلات مفعّلة | 3-هـ |
| `abnormal_production_loss` | **جديد** تحت 513 | التصنيع مفعّل | 2-ج |
| `applied_overhead` | 5138 | التصنيع مفعّل | — |
| `cash_shortage` / `cash_surplus` | 6217 / 4318 | الورديات | — |
| `purchase_settlement_discount` | 4316 | عند استعماله | (يُحذف `discount_received` المكرر، ويُحذف `purchases`) |
| `opening_equity` | **جديد** منفصل عن 313 | الأرصدة الافتتاحية | — |
| `fx_difference` | 6313 | تعدد العملات | (يُستبدل الرمز الثابت) |

**الدالة الوحيدة:**
```dart
PostingPurpose inventoryPurposeFor(String productType) => switch (productType) {
  'raw_material'   => PostingPurpose.invRawMaterials,
  'packaging'      => PostingPurpose.invPackaging,
  'semi_finished'  => PostingPurpose.invSemiFinished,
  'finished_goods' => PostingPurpose.invFinishedGoods,
  'general'        => PostingPurpose.invTradeGoods,
  _ => throw PostingConfigException.nonStockType(productType), // service لا يصل هنا
};
```
تحل محل `inventoryAccountPurposeForProduct` (`accounting_dao_reads.dart:35-36`). وتُستدعى في **كل** حركة تمس قيمة المخزون، والقيد يجمع الأرجل حسب الحساب (المصنع جاهز لهذا الشكل، `journal_entry_factory.dart:587-606`). و`kInventoryControlPurposes` يصبح الخمسة + WIP + العابر.

**قاعدة تغيير نوع الصنف:** يُمنع تغيير `productType` لصنف له رصيد غير صفري أو حركات في فترة مفتوحة، ما لم يصحبه قيد إعادة تصنيف تلقائي بين الحسابين بقيمة الرصيد. والبديل الأبسط الآن: منع مطلق (لا عملاء).

## B.4 فحص الإعداد عند الإقلاع
`PostingConfigCheck.run(db, features)` بعد `syncDefaultAccounts`. يعيد `PostingConfigStatus{ok, errors[], warnings[]}`، وفحوصه:
1. لكل غرض إلزامي بحسب الميزات المفعّلة: ربط عام موجود، والحساب موجود، و`isActive`، و`accountNature == 'detail'` (لا `view`)، و`accountType` = النوع المتوقع (مثلاً `sales_returns` ⇒ `contra_revenue`).
2. **تفرّد:** غرضان مختلفان على حساب واحد ⇒ خطأ، إلا من قائمة سماح صريحة (فارغة افتراضياً). وإن أراد المالك حساب مخزون واحد (القرار 4)، تُعلَّم أغراض المخزون الخمسة «قابلة للدمج».
3. كل خزنة نشطة لها `linkedAccountId` بحساب `detail` من نوع `asset`.
4. كل عميل/مورد نشط غير نظامي له `accountId` فرعي (عينة أو عدّ).

**السلوك:**
- المستقل والخادم: `errors.isNotEmpty` ⇒ **وضع «إعداد غير مكتمل»**. الإعدادات والربط والتقارير تعمل. البيع والشراء والمرتجع والتحويل والتصنيع والإقفال يرفض برسالة تسمّي الغرض. والـAPI يرد 503 `POSTING_CONFIG_INVALID`، **وهو قابل لإعادة المحاولة** (لا يذهب للرسائل الميتة).
- العميل: يقرأ حالة الخادم. ولا يُرحّل محلياً أصلاً (الخادم مصدر الحقيقة).
- و`PostingWriter` يعيد الفحص الجزئي لكل قيد عبر `AccountBook.require`، فالفحص عند الإقلاع تحسين تجربة لا الحارس الوحيد.

**البذرة:** حساب واحد بنوع واحد. يُوحَّد 4211/4212 على `contra_revenue` في `seedChartOfAccounts` (`database_seeder_accounts.dart:189-190`). تُضاف الحسابات الجديدة (نصف مصنّع، التزام الولاء، هالك المرتجعات، خسائر الإنتاج غير الطبيعية، الأرصدة الافتتاحية) وربطها في **قائمة واحدة** يقرؤها `syncDefaultAccounts` والـseeder معاً، بدل القائمتين اليوم. تُحذف من `accountPurposes` القيم المكررة (`purchases`، `discount_received`، `op_expenses`) وكل استعمال لها «كسقوط». **بلا تغيير مخطط Drift:** الحسابات والربط بيانات، والأغراض ثوابت كود.

## B.5 قواعد المبيعات `PostingEngine.salesInvoice`

**مدخلات `SalesDocSnapshot`** (يحمّلها `PostingWriter` من الجداول داخل المعاملة):
- الترويسة: `globalId` (إلزامي، يُرفض المستند بدونه)، والتاريخ، و`subtotalExVat`، و`discountExVat`، و`tax`، و`deliveryFee`، و`total`، و`roundingAdjustment`، و`customerId`، و`deliveryStatus`، و`revenueAccountId`، والفرع، ومركز التكلفة.
- السطور: `id`، والصنف، و`productType`، و`consumptionMode`، و`qtyBase`، و`frozenUnitCost`، و`taxAmount`.
- الإيصالات: صفوف `safe_transactions` للمستند (`referenceType='sales_invoice'`, `transactionType='receipt'`)، مع `safeId` و`amount`.
- الاستهلاك: صفوف `sale_bom_consumptions` غير المعكوسة، مع الخامة ونوعها و`consumedQty` و`unitCostAtSale`.

**الفحوص قبل البناء (الرفض بدل التخمين):**
1. `subtotalExVat − discountExVat + tax + deliveryFee == total` (± نصف وحدة صغرى). وإلا `PostingDocumentException('inconsistent totals')`. ويُلغى الاشتقاق الصامت `subtotal − net` (`accounting_autopost_dao.dart:72-79`)، وتُصلَح البيانات في مصدرها: الخادم يعيد بناء الإجماليات (`_verifySaleTotals`) ويخزّن الخصم **بلا ضريبة** (B2).
2. `Σ line.taxAmount == tax` (موجود في المصنع `:317-332`).
3. `remaining = total − Σreceipts − roundingAdjustment`. إن كان `> 0` يجب `customerId` مسمّى غير «عميل نقدي» (9-ج)، إلا فوترة شركة التوصيل.
4. لكل سطر `consumptionMode == self` ومتعقَّب: `frozenUnitCost > 0`، أو سياسة التكلفة الصفرية تسمح صراحة.
5. لكل سطر `recipe`: صفوف استهلاك موجودة. وإلا رفض: «صنف معادلة بلا استهلاك».

**السطور (بالوحدات الصغرى):**
| الرجل | الحساب | المبلغ |
|---|---|---|
| مدين | حساب كل خزنة إيصال | `Σ receipt.amount` لكل خزنة |
| مدين | الحساب الفرعي للعميل (أو شركة التوصيل) | `remaining` |
| مدين/دائن | `rounding_difference` | `roundingAdjustment` (موجب مدين) |
| مدين | `sales_discount` | `discountExVat` (إن > 0) |
| دائن | `sales` (أو `revenueAccountId`) | `subtotalExVat` (مبيعات إجمالية، القرار 3) |
| دائن | `output_vat` | `tax` |
| دائن | `delivery_revenue` | `deliveryFee` |
| مدين | `cogs` | `Σ cost` |
| دائن | `inventoryPurposeFor(productType)` مجمّعاً حسب الحساب | سطور `self`: `qtyBase × frozenUnitCost`. سطور `recipe`: `Σ consumedQty × unitCostAtSale` حسب **نوع الخامة**. سطور `none`: لا شيء |

**مصدر تكلفة واحد لكل سطر (يزيل ازدواج R2 بالبناء):**
- `self` ⇒ تكلفة السطر المجمّدة. والخصم من رصيده يجري في `createSalesInvoice`.
- `recipe` ⇒ صفوف الاستهلاك وحدها. **ولا يُخصم الصنف نفسه** (القرار 3-أ).
- `none` ⇒ لا تكلفة ولا حركة.

**ثابت (invariant) يُختبر:** لكل حركة مخزون للمستند، `Σ(|qty| × unit_cost)` حسب غرض المخزون = دائن ذلك الحساب في القيد. ويتطلب أن يمرّر `createSalesInvoice` الـ`unitCost: effectiveCostPrice` إلى `adjustStock` (`sales_mutations_dao.dart:431-440` لا يمرره اليوم).

**`ConsumptionModeResolver` (بلا مخطط الآن):** يُشتق اليوم:
- `recipe` ⇔ BOM نشطة `autoDepleteOnSale=1 AND depletionPolicy='always_auto_deplete'`.
- `none` ⇔ `trackInventory=false` ولا BOM.
- `self` لما عداهما.

وعند v201 (خطة المعادلات ب-2) يقرأ عمود `products.consumption_mode`. فالمحرك لا يتغير، ولا يحتاج هذا التصميم codegen.

**التوصيل المؤجل (APG-04):** `deliveryStatus` غير `delivered`، فيكون `role='deferred'`: الإيصالات والذمة مقابل `deferred_revenue`، **مع** التكلفة عند الخروج الفعلي للبضاعة (قرار تنفيذي: البضاعة خرجت إلى السائق). وعند التسليم `role='delivered'`: مدين `deferred_revenue` / دائن المبيعات والضريبة والتوصيل. حدثان بمعرّفين حتميين.

**الولاء (يتوقف على القرار 8):** إن فُعِّل الإيراد المؤجل، يدخل في **القيد نفسه**: مدين `sales` / دائن `loyalty_liability` بالقيمة العادلة للنقاط. والكتابة في `loyalty_transactions` داخل المعاملة **بلا ابتلاع**.

## B.6 المرتجع والاستبدال والإلغاء

**هوية حدث المرتجع:** `returnGid` UuidV7 يُولَّد في واجهة المرتجع (أو يصل من العميل، وهو موجود اليوم `returnGlobalId` في مسار العميل `returns_repository_impl.dart:325`). يُمرَّر إلى:
- `safe_transactions.globalId` للرد.
- `adjustmentEventGid` لحركات المخزون (المعامل موجود في `adjustStock`، انظر `wh_transfer_service.dart:248-249`).
- `sale_bom_consumptions.reversed_by_return_id`: يُكتب معرّف حدث لا معرّف الفاتورة. **يحتاج عموداً نصياً أو إعادة تعريف؛ يُؤجَّل إلى v201.** والبديل المؤقت: سجل عكس في جدول SQL خام بلا codegen.
- معرّف القيد: `PostingIds.journal('sales_return', returnGid, 'post', 0)`. وهذا يزيل `String.hashCode` (`accounting_autopost_sales_return_dao.dart:157`) والاعتماد على `originalInvoice.id` المحلي.

**`ReturnSnapshot`:** الفاتورة الأصلية (gid، والإيصالات، والسطور المجمّدة) وسطور المرتجع. لكل سطر: `qty` و`frozenUnitCost` و`taxShare` و`disposition ∈ {restock, damaged, recipe_restock, recipe_spoilage}`. والرد: صفوف الخزنة بـ`voucherNumber`/`returnGid`، و`arRefund`.

| الرجل | الحساب | المبلغ |
|---|---|---|
| مدين | `sales_returns` (أو حساب المبيعات المختار، C2) | الصافي بلا ضريبة |
| مدين | `output_vat` | الضريبة النسبية المجمّدة |
| دائن | حساب خزنة الرد الفعلية | لكل صف رد |
| دائن | فرعي العميل | `arRefund` |
| دائن/مدين | `rounding_difference` | عكس التقريب في المرتجع الكامل فقط (القاعدة القائمة `sales_return_dao.dart:370-387`) |
| مدين `inventoryPurposeFor(type)` / دائن `cogs` | — | `restock` لسطور `self`: `qty × frozenUnitCost` |
| مدين `inventory_shrinkage` / دائن `cogs` | — | `damaged`: بلا حركة دخول/خروج مزدوجة، **في القيد نفسه** (ينهي R8) |
| مدين `inventoryPurposeFor(rawType)` / دائن `cogs` | — | `recipe_restock` (صلاحية «لم يُحضَّر»): بتكلفة الاستهلاك المجمّدة لكل خامة |
| مدين `return_spoilage` / دائن `cogs` | — | `recipe_spoilage` (افتراض صنف `recipe`، 3-هـ): بتكلفة الاستهلاك المجمّدة، بلا حركة مخزون |

**القاعدة الحاكمة:** كل سطر له مصدر تكلفة واحد، والأرجل **تُجمع ولا يستبدل بعضها بعضاً**. وهذا ينهي N1.

**الاستبدال:** معاملة واحدة، فيها مستندان (مرتجع + فاتورة)، وقيدان مستقلان، لكل منهما معرّفه، مع ربط `exchangeKey` في الوصف/الملاحظة. صافي النقد يظهر من صفوف خزنة كل مستند. ولا «قيد صافٍ» يدمج الاثنين، لأن الضريبة والتكلفة تتبع كل مستند.

**الإلغاء/العكس:** `PostingEngine.reverse(original, role:'void', date)` = السطور نفسها بعكس المدين والدائن، ومعرّف `PostingIds.journal(docType, docGid, 'void', rev)`. يعكس **كل** القيود الفعّالة للمستند، بأدوار معروفة من المحرك (`post`, `deferred`, `delivered`)، لا بالبحث عن `(referenceType, referenceId)`. والتاريخ: القرار 6. وإعادة الترحيل بعد تعديل مُجاز: `revision+1`.

## B.7 المشتريات والتحويل والتصنيع والوردية
- **`purchaseInvoice`:** مدين `inventoryPurposeFor(type)` لكل سطر بصافيه بعد الخصم التجاري (IAS 2.11، المنطق القائم في `purchase_dao.dart:151-162,489-531`)، ومدين `input_vat`، ودائن فرعي المورد دائماً (البند 6). سطر البونص الموسوم (9-أ) بلا رجل. **وإعادة الترحيل بعد التعديل = عكس + `revision+1` بالمحرك نفسه.** يُحذف `autoPostPurchase` المتباعد (`documents_dao.dart:288-420`، الذي يدين `inventory` للكل ويدائن 4316).
- **`purchaseReturn`:** مدين فرعي المورد أو حساب خزنة الاسترداد الفعلية (9-د)، ودائن `inventoryPurposeFor(type)` بالتكلفة الصافية للسطر الأصلي، ودائن `input_vat`.
- **`stockTransfer`:** المرحلي بين الفروع: إرسال = مدين `goods_in_transit` / دائن `inventoryPurposeFor(type)`. استلام = العكس. العجز = مدين `inventory_shrinkage` / دائن `goods_in_transit`. والفوري داخل الفرع بلا قيد (القرار 4). يحل محل الـ`'inventory'` الثابت في `wh_transfer_service.dart:270-273,335-338` و`inventory_transfers_dao.dart:209-260`.
- **`manufacturing`:**
  - `issue` = مدين `wip` / دائن `inventoryPurposeFor(componentType)` مجمّعاً.
  - `overhead` = مدين `wip` / دائن `applied_overhead`.
  - `receipt` = مدين `inventoryPurposeFor(outputType)` (finished أو semi) / دائن `wip`.
  - `abnormalLoss` = مدين `abnormal_production_loss` / دائن `wip` (2-ج).
  - العكس = `reverse` بالتكلفة المجمّدة.
  - التاريخ = تاريخ المستند لا `DateTime.now()` (F4).
  - **يُحذف المسار الاحتياطي** الذي يعيد حساب الخامات من المعادلة الحالية (`manufacturing_dao.dart:522-541`)، ويحل محله رفض.
- **`shiftClose`:** في معاملة واحدة: التسوية، وحركة الفرق في الخزنة، والقيد (مدين `cash_shortage` / دائن حساب الدرج، أو العكس مع `cash_surplus`)، وإقفال الخزائن، والحالة. يحل محل الخطوات الثلاث غير القاتلة (`treasury_shift_dao.dart:201-331`) بعد التحقق من سبب 517 (WP7).

## B.8 المعرّفات الحتمية
```dart
// posting_ids.dart
static const _ns = 'urn:picpos:posting:v1';            // namespace ثابت للمنتج
static String journal(String docType, String docGid, String role, int rev) =>
    const Uuid().v5(Uuid.NAMESPACE_URL, '$_ns:$docType:$docGid:$role:$rev');
```
- UUIDv5 (SHA-1 على اسم ثابت). الحزمة مستعملة أصلاً (`uuid_v7.dart:38-47`). والحتمية لا تعتمد `hashCode`.
- `docGid` إلزامي لكل مستند يُرحَّل. أوامر التصنيع وجلسات الجرد بلا عمود `globalId` اليوم (`journal_entry_gid.dart:115-129`)، فتستعمل مؤقتاً `'<installGid>:order<id>'`، حيث `installGid` معرّف التنصيب المخزّن في الإعدادات، فيزول تصادم الأجهزة. والعمود الحقيقي مع v201/v202.
- الحارس: `journal_entries.globalId` فريد. يتحقق WP8 من وجود الفهرس على PG كما على SQLite **(يحتاج تحقق)**. و`PostingWriter`: إن وُجد قيد بالمعرّف ⇒ يعيد رقمه، وهذا التكرار الطبيعي لإعادة المحاولة.

## B.9 نقطة النداء الوحيدة (الأهم في التصميم)
- `createSalesInvoice` **لا يُرحّل أبداً**. يُحذف Phase 8 ومعه `deferAutoPost` وإعادة المحاولة الخلفية و`failed_autoposts` لهذا المسار.
- واجهة واحدة لإنشاء مستند بيع:
```dart
Future<int> SalesDocumentService.createAndPost(SaleRequest r) => db.transaction(() async {
  final id = await db.createSalesInvoice(...);           // مستند + سطور + مخزون self + خزنة + ذمة
  await db.applyAutoDepleteForSale(...);                  // استهلاك recipe (إن وُجد)
  await db.awardLoyaltyInTx(...);                         // بلا ابتلاع (أو داخل القيد، قرار 8)
  await postingWriter.postSalesInvoice(id);               // مرة واحدة، بعد كل الحركات
  await db.submitForApproval(...);                        // يحفظ السلوك (N3)
  return id;
});
```
- المنادون: المنسّق المستقل، و`postSale`، والاستبدال، وتحويل طلب البيع، والتوصيل، والتعديل (عكس + `rev+1`)، والإصلاح. **كلهم** عبرها أو عبر `postingWriter.post*` مباشرة داخل معاملة.
- `autoPost*` القديمة تصبح أغلفة رفيعة على `PostingWriter` (WP4–WP6)، ثم تُحذف (WP9).

---

# (C) خطة الترحيل: حزم صغيرة آمنة

**القواعد:** كل حزمة جلسة واحدة ≤ 2 ساعة تقريباً (إلا ما ذُكر)، ولها اختباراتها، وتترك الحزمة كلها خضراء. **لا تغيير مخطط Drift** في أي حزمة هنا. وما يتطلب عموداً يُترك لـv201 في خطة المعادلات. التراجع لكل حزمة: `git revert` للالتزام الواحد، لأن كل حزمة التزام مستقل.

| WP | المحتوى | ملفات تُمس | اختبارات | ساعات | يعتمد على | خطر |
|---|---|---|---|---|---|---|
| **WP2** ⚡ (الأول) | ترقيع R1: (1) `postSale` و`_postExchangeSaleLeg` يمرّران `deferAutoPost: true`. (2) دالة مشتركة `postSaleJournal(sale)` = منطق إرسال Phase 8 نفسه (الإرجاع، والآجل حين `paid==0`، والنقدي)، يناديها المعالج **بعد** الخصم. (3) المعالج ينادي `submitForApproval` للبيع غير المرتجع، حفظاً لسلوكه (N3). (4) `autoPostCreditSale` يقرأ الاستهلاك ويستثني السطور المغطاة: يُستخرج `_saleCogsAmounts(saleId)` من النقدي ويستعمله الاثنان | `api_sales_handler.dart`، `sales_mutations_dao.dart` (دالة الإرسال فقط)، `accounting_autopost_documents_dao.dart`، `accounting_autopost_cash_sale_dao.dart` | T-R1a/b/c جديدة + `bom_sale_cogs_test` + اختبارات `postSale` القائمة | 2 | — | منخفض: 3–4 ملفات، والمسار المستقل لا يُمس |
| **WP2b** | ترقيع R2 + N1 بلا مخطط: (1) `createSalesInvoice` يتخطى `adjustStock` لسطر `ConsumptionModeResolver==recipe` (مشتق). (2) مرتجع المعادلة لا يعيد التام. (3) `autoPostSalesReturn` يجمع `cogsAmount(self lines) + reversalCogs` بدل الاستبدال. (4) `returns_repository_impl` يحسب `totalCogsReturn` لسطور `self` فقط | `consumption_mode.dart` (جديد)، `sales_mutations_dao.dart`، `returns_repository_impl.dart`، `accounting_autopost_sales_return_dao.dart` | T-R2a، T-R2b؛ وتعديل `auto_deplete_for_sale_test.dart:85-91` بقرار موثّق | 2 | WP2 | متوسط: يغيّر سلوك مخزون الوجبات (مقصود، 3-أ) |
| **WP1a** | توصيف ذهبي، مستقل: `PostingGolden` (تسلسل نصي ثابت: `code|debit|credit` مرتب) + حالات المنسّق: نقدي، بطاقة، مختلط، جزئي، آجل، خصم، ضريبة، تقريب، توصيل، معادلة، مرتجع سريع، مرتجع حوار، استبدال، إلغاء | `test/support/posting_golden.dart`، `test/integration/posting_golden_standalone_test.dart` | ذهبيات (القيم الخاطئة موسومة `KNOWN-WRONG(Rx)`) | 2 | WP2b (ليُصوَّر الوضع بعد الترقيع) | منخفض |
| **WP1b** | توصيف ذهبي، خادم/API/إصلاح/تعديل: الحالات نفسها عبر `postSale` + `repostOrphanedSalesInvoices` + تعديل الفاتورة + `failed_autopost_retry` | `test/integration/posting_golden_server_test.dart` | ذهبيات + T-R3b | 2 | WP2 | منخفض |
| **WP3a** | نموذج الأغراض + الفحص: `PostingPurpose`/`PurposeSpec`، `inventoryPurposeFor` الخماسي، `AccountBook` (رفض صارم)، و`PostingConfigCheck` **في وضع تحذير فقط** | `lib/accounting/posting/posting_purposes.dart`, `account_book.dart`, `posting_config_check.dart`، نداء الإقلاع | وحدات للفحص (unmapped/view/wrongType/dup) + T-R4a على `AccountBook` | 2 | — (موازٍ لـWP1) | منخفض |
| **WP3b** | البذرة والفصل: الحسابات الجديدة، وقائمة بذرة واحدة، وتوحيد 4211/4212، وحذف الأغراض المكررة من `accountPurposes`، وعناوين شاشة الربط، و**تفعيل المنع** عند الإقلاع | `database_seeder_accounts.dart`، `accounting_dao_writes.dart` (`syncDefaultAccounts`)، `accounting_dao_reads.dart:556-631`، `account_mapping_purposes.dart` | اختبار «قاعدة جديدة ⇒ الفحص أخضر»، و«غرض مفكوك ⇒ وضع إعداد غير مكتمل»؛ تحديث ذهبيات تأثرت بالحسابات | 2 | WP3a، WP1a/b | متوسط: قد يكسر اختبارات تفترض الرموز المكررة |
| **WP4a** | محرك المبيعات النقي: `SalesDocSnapshot` + `PostingEngine.salesInvoice` + `PostingIds` + اختبارات وحدة على القواعد المقصودة | `posting_engine.dart`, `posting_snapshots.dart`, `posting_ids.dart` | وحدات نقية + خصائص Σd=Σc | 2 | WP3a | منخفض (لا منادي بعد) |
| **WP4b** | `PostingWriter.postSalesInvoice` + `SalesDocumentService.createAndPost`، وتحويل **المنسّق المستقل** إليه خلف مفتاح `posting_engine_v2` (افتراضه on في الاختبارات) | `posting_writer.dart`، `sales_transaction_orchestrator.dart`، `sales_mutations_dao.dart` | ذهبيات WP1a تُحدَّث عمداً (فروق موثقة) + ثابت «حركات المخزون = دائن المخزون» | 2 | WP4a، WP3b | متوسط: أسخن مسار (الكاشير) |
| **WP4c** | تحويل الخادم/الاستبدال/التعديل/الإصلاح/التوصيل/الإيراد المؤجل، وتحويل `autoPostCashSale`/`autoPostCreditSale` إلى أغلفة | `api_sales_handler.dart`، `sales_repository_impl.dart`، `autopost_repair_dao.dart`، `failed_autopost_retry.dart`، `accounting_autopost_delivery_repair_dao.dart`، و`cash_sale_dao`/`documents_dao` (أغلفة) | ذهبيات WP1b + **اختبار تكافؤ**: الفاتورة نفسها مستقلاً وعبر الـAPI ⇒ سطور متطابقة | 2 | WP4b | متوسط |
| **WP5a** | المرتجع: `ReturnSnapshot` + `PostingEngine.salesReturn` (الحالات الأربع) + `returnGid` + قيد التالف داخل القيد | `posting_engine.dart`، `returns_repository_impl.dart`، `accounting_autopost_sales_return_dao.dart` (غلاف)، مسار المرتجع السريع | T-R2b، T-R8a، ذهبيات المرتجع | 2 | WP4c | متوسط |
| **WP5b** | سياسة خامات المرتجع (3-هـ) + `return_spoilage` + صلاحية «لم يُحضَّر» (طرف الخدمة؛ والواجهة في خطة المعادلات) | `returns_repository_impl.dart`، `manufacturing_dao.dart` (`reverseSaleConsumption`) | مرتجع وجبة افتراضي ⇒ لا حركة خامات + إعادة تصنيف؛ وخيار «لم يُحضَّر» ⇒ عودة | 2 | WP5a، القرار 2 | متوسط |
| **WP5c** | الاستبدال والإلغاء: `reverse` لكل أدوار المستند + `revision` للتعديل | `sales_actions_dao.dart` (void)، `exchange_repository_impl.dart`، `accounting_dao_writes.dart` (cascade reverse) | void بعد مرتجع جزئي؛ تعديل مرتين ⇒ `rev2`؛ استبدال بنقاط | 2 | WP5a | متوسط |
| **WP6a** | المشتريات + مرتجعها على المحرك. حذف `autoPostPurchase` المتباعد | `purchase_dao.dart`، `purchase_update_dao.dart`، `accounting_autopost_documents_dao.dart`، `accounting_autopost_purchase_return_dao.dart`، `purchases_repository_impl.dart`، `api_purchase_handler.dart` | ذهبيات الشراء: إنشاء مقابل تعديل ⇒ الشكل نفسه | 2 | WP3b، WP4a | متوسط |
| **WP6b** | التحويل (المرحلي والفوري) | `wh_transfer_service.dart`، `inventory_transfers_dao.dart` | تحويل خامة ⇒ 1131↔1138 لا 1136 | 1.5 | WP3b | منخفض |
| **WP6c** | التصنيع (صرف، تحميل، إتمام، عكس) بالنوع وتاريخ المستند، وحذف المسار الاحتياطي | `manufacturing_dao.dart:369-873` | WIP=0 بعد الإتمام والعكس؛ نصف مصنّع ⇒ حسابه | 2 | WP3b | متوسط |
| **WP6d** | إقفال الوردية بمعاملة واحدة | `treasury_shift_dao.dart`، `treasury_shift_settlement_dao.dart` | حقن فشل في القيد ⇒ لا تسوية ولا حركة فرق | 1.5 | WP7a | متوسط |
| **WP7a** | سبب 517: T-R5a/b/c + مسح مصادر الاتصال الثاني + قاعدة write-first لمعاملات المستندات على SQLite + إخراج HTTP من داخل المعاملات (`createJournalEntry` يؤجل الإرسال إلى ما بعد اكتمال **المعاملة الخارجية**: قائمة انتظار بعد الالتزام) | `accounting_dao_writes.dart:656-687`، `database.dart` (خطاف post-commit)، اختبارات | T-R5a/b/c | 2 | — (موازٍ) | متوسط |
| **WP7b** | الذرّية: الولاء داخل المعاملة بلا ابتلاع (أو داخل القيد)، وحذف إعادة المحاولة الخلفية و`failed_autoposts` لمسار البيع، وحارس بنيوي: لا `catch` بلا إعادة رمي داخل `PostingWriter` ونداءاته | `loyalty_flow_dao.dart`، `sales_mutations_dao.dart` | حقن فشل: الولاء يفشل ⇒ البيعة ترجع | 2 | WP4c، WP7a | متوسط |
| **WP8** | المعرّفات الحتمية للمواقع القديمة: `hashCode` في المرتجعين، و`order<id>` بـ`installGid`، والجرد، والتحقق من فهرس `globalId` الفريد على PG | `accounting_autopost_*_return_dao.dart` (إن بقيت)، `journal_entry_gid.dart`، `database_pg_*` | اختبار ثبات المعرّف عبر تشغيلين؛ PG integration | 1.5 | WP5a | منخفض |
| **WP9** | الإزالة والحراس: حذف `generateSalesAccountingEntry` والمصنع الميت، و`autoPost*` بعد انتقال كل المنادين، و`deferAutoPost`، والسقوط في `getAccountByPurpose`، والتحويل التلقائي إلى الورقة. حارس بنيوي (grep): لا `createJournalEntry` لأنواع المستندات خارج `PostingWriter` | `journal_entry_factory.dart`، `accounting_service.dart`، `accounting_autopost_*`، `accounting_dao_reads.dart`، `test/structural/posting_single_engine_test.dart` | الحزمة كاملة + الحارس | 2 | كل ما سبق | متوسط (حجم الحذف) |

**الإجمالي:** 20 حزمة ≈ **38.5 ساعة ≈ 19–20 جلسة**.

**الترتيب والتوازي:**
- **المسار الحرج:** WP2 → WP2b → (WP1a ∥ WP1b) → WP3b → WP4a → WP4b → WP4c → WP5a → (WP5b ∥ WP5c ∥ WP8) → WP7b → WP9.
- **موازٍ من البداية:** WP3a ∥ WP7a ∥ WP1b (بعد WP2). وWP6b ∥ WP6c بعد WP3b. وWP6a بعد WP3b وWP4a. وWP6d بعد WP7a.
- **لا توازي** بين حزمتين تمسّان `sales_mutations_dao.dart` أو `api_sales_handler.dart` في الوقت نفسه (WP2، WP2b، WP4b، WP4c، WP7b).

**متطلبات سابقة لمحرك الاستهلاك في المعادلات V1.0** (`recipes_manufacturing_v1_plan.md`):
- **إلزامي قبل MVP المعادلات:** WP2 (تسلسل الخادم)، وWP2b (خصم المكوّنات فقط، الذي يصبح v201 `consumption_mode` لاحقاً عبر `ConsumptionModeResolver` نفسه)، وWP3a/b (حساب المخزون حسب نوع الخامة/التغليف/نصف المصنّع)، وWP4a–c (القيد يقرأ صفوف الاستهلاك من مصدر واحد)، وWP5a (مرتجع بمصدر تكلفة لكل سطر).
- **قبل إطلاق المرتجع للمعادلات:** WP5b.
- **مفيد لا مانع:** WP7، WP8، WP9.
- **التوازي مع WP1 للمعادلات (ترحيل v201 + codegen ≈ 2h45m):** ممكن مع WP1a/b وWP3a وWP7a لأنها لا تمس الجداول. **ولا يتوازى** مع WP2b/WP4b لأنها تمس `sales_mutations_dao.dart`. والأفضل أن يدخل v201 بعد WP4c، فيصير تبديل المحلّل المشتق بقراءة العمود سطراً واحداً.

---

# (D) استراتيجية الاختبار

1. **ذهبيات لكل نوع مستند ووضع:**
   - المصفوفة: {نقدي، بطاقة، مختلط، جزئي، آجل، توصيل مؤجل، معادلة، مختلط معادلة + عادي، تقريب صعوداً/هبوطاً، خصم، ضريبة، معفى} × {مستقل (المنسّق)، خادم (`postSale`)، إصلاح (`repostOrphanedSalesInvoices` بعد حذف القيد)، تعديل (`rev1`)}. ومثلها للمرتجع والاستبدال والشراء ومرتجعه والتحويل والتصنيع والوردية.
   - **التسلسل:** `documentType role rev | code debit credit` مرتب حسب الرمز ثم الجهة، بثلاث منازل. القيم الخاطئة الحالية تُوسم `KNOWN-WRONG(R1)` في WP1، وتنقلب بقرار في الحزمة التي تصلحها، فيصبح كل تغيير شكل قيد ظاهراً في الفرق.
   - **اختبار تكافؤ (WP4c فصاعداً):** المستند نفسه في المسارات الأربعة ⇒ سطور متطابقة حرفياً، وهو حارس R3 الدائم.
2. **اختبارات خصائص** (`Random(seed)` ثابت، 200 سلة):
   - لكل قيد: `Σdebit == Σcredit` بالوحدات الصغرى.
   - لا سطر سالب ولا سطران لنفس الحساب والجهة.
   - بعد سلسلة عمليات (شراء ← بيع ← مرتجع ← تحويل ← إنتاج): لكل غرض مخزون، رصيد الحساب = `Σ(qty × products.costPrice)` لأصناف نوعه (يتطلب القرار 2 بشأن C1).
   - تكلفة المبيعات = Σ قيم حركات `sale` + Σ الاستهلاك.
   - كل مستند مالي له قيد واحد فعّال لكل دور، بمطابقة يومية.
3. **التزامن وidempotency:**
   - `postSale` مرتين بالـ`globalId` نفسه، متتاليتين ومتوازيتين (`Future.wait`) ⇒ فاتورة واحدة وقيد واحد.
   - على PG في `test/integration_pg/`: `PostingWriter.post*` مرتين ⇒ يعيد الرقم نفسه.
   - مرتجعان جزئيان مختلفان ⇒ قيدان، وإعادة الأول ⇒ لا ثالث.
4. **حقن الفشل:**
   - خطاف اختبار `PostingFaults.throwAt(PostingStage.afterStock | afterConsumption | beforeJournal | afterJournal | loyalty)` (ساكن، `@visibleForTesting`). المتوقع: لا فاتورة ولا حركة ولا صف خزنة ولا قيد ولا ولاء، في SQLite وPG.
   - غرض مفكوك في منتصف التشغيل ⇒ رفض برسالة الغرض، والحالة كما كانت.
   - «انهيار بين المخزون والقيد» يصير مستحيلاً بالبناء (معاملة واحدة)، ويُثبَّت بالخطاف السابق مع إغلاق القاعدة وإعادة فتحها في ملف مؤقت.
5. **حراس بنيوية (grep):**
   - لا `createJournalEntry(` بأنواع المستندات خارج `lib/accounting/posting/`.
   - لا `getMappedAccountCode(` في `lib/accounting/posting/`.
   - لا `.hashCode` في توليد معرّفات القيود.
   - لا `deferAutoPost` بعد WP9.

---

# (E) المخاطر والقرارات

## المخاطر
| # | الخطر | التخفيف |
|---|---|---|
| K1 | انحدار في مسار الكاشير (WP4b) | ذهبيات WP1 قبله، ومفتاح `posting_engine_v2`، واختبار تكافؤ |
| K2 | الرفض الصارم يوقف البيع على إعداد ناقص | فحص الإقلاع برسالة تسمّي الغرض، وبذرة تربط كل الأغراض. لا عملاء، فالإعداد الأولي هو الوحيد |
| K3 | سبب 517 الحقيقي غير معروف، والدمج في معاملة واحدة قد يعيده | WP7a يسبق WP6d/WP7b. write-first، ولا شبكة داخل المعاملة |
| K4 | تعارض مع خطة المعادلات على `sales_mutations_dao.dart` وv201 | `ConsumptionModeResolver` كواجهة، وv201 بعد WP4c، ولا عمل متوازٍ على الملف |
| K5 | `adjustStock` لا يحمل تكلفة السطر في البيع، فيفترق الثابت | WP4b يمرّر `unitCost: effectiveCostPrice`، والثابت مختبر |
| K6 | معرّف حدث المرتجع بلا عمود | `returnGid` في `safe_transactions.globalId` و`adjustmentEventGid`، وسجل عكس خام بلا codegen حتى v201 |
| K7 | فهرس `globalId` الفريد على PG غير مؤكد | WP8 يتحقق، وإلا DDL خام عند الإقلاع (نمط `ensureInventoryLocationsV200`) |
| K8 | Drift يبقى على جلسة PG واحدة (`isSequential`)، فمعاملة طويلة تسلسل كل الطلبات | قيد واحد قصير بلا شبكة. وقياس زمن `postSale` قبل WP4c وبعده |

## القرارات الثمانية المطلوبة من المالك (مع التوصية)
1. **مصدر تكلفة سطر `self`:** التكلفة المجمّدة في `sales_invoice_items.cost_price` (وتُكتب نفسها في حركة المخزون)، أم `unit_cost` الحركة؟ **التوصية:** المجمّدة في السطر، والحركة تُطابقها بثابت مختبر.
2. **المرتجع:** (أ) خامات المعادلة: الافتراضي «لا تعود + هالك مرتجعات» مع صلاحية «لم يُحضَّر» (3-هـ). (ب) الوحدات المرتجعة لصنف `self`: تُدمج في المتوسط بتكلفتها المجمّدة، أم يبقى قرار «المرتجع لا يمس المتوسط» (`returns_repository_impl.dart:395-398`)؟ **التوصية:** (أ) نعم، و(ب) **الدمج**، لأن القرار الحالي يفصل التقييم عن الأستاذ بنيوياً (C1)، ويُبطل اختبار الخاصية «حساب المخزون = Σ الكمية × المتوسط».
3. **عرض الخصم:** مبيعات إجمالية + 4212 (الحالي في المصنع `journal_entry_factory.dart:460`) أم صافٍ؟ وفي الأسعار الشاملة للضريبة، هل يُخزَّن الخصم ويُقيَّد بلا ضريبة (B2)؟ **التوصية:** إجمالي + 4212، والخصم بلا ضريبة، والمستند غير المتسق يُرفض لا يُشتق.
4. **حسابات المخزون:** خمسة حسابات حسب النوع (1131، 1132، نصف مصنّع جديد، 1134، 1136) وتكلفة مبيعات واحدة 5211 في V1، أم تكلفة لكل نوع؟ **التوصية:** خمسة للمخزون وواحد للتكلفة الآن، وفرعيات التكلفة لاحقاً بلا تغيير كود (ربط فقط).
5. **صرامة فحص الإقلاع:** منع التشغيل التجاري (البيع والشراء...) عند غرض إلزامي مفكوك أو مربوط بحساب تجميعي، أم تحذير؟ **التوصية:** منع صارم في المستقل والخادم، والعميل يتبع حالة الخادم، والـAPI يرد 503 قابلاً لإعادة المحاولة.
6. **تاريخ قيد الإلغاء/العكس:** تاريخ الإلغاء أم تاريخ المستند الأصلي؟ **التوصية:** تاريخ حدث الإلغاء دائماً. يحفظ الفترات المقفلة ويطابق «المرتجع حدث لاحق» (`accounting_autopost_dao.dart:9-27`).
7. **فشل القيد عند البيع:** رفض البيعة كاملة (fail-closed) في كل الأوضاع، مع تصنيف أخطاء الإعداد «قابلة لإعادة المحاولة» في طابور العميل لا «ميتة»؟ **التوصية:** نعم. والاستثناء الوحيد «النقص المتأخر» أوفلاين بحسب 3-ج، وهو رفض للمخزون لا للقيد.
8. **الولاء محاسبياً:** إيراد مؤجل والتزام (IFRS 15) داخل قيد البيع نفسه الآن، أم يبقى بلا قيد حتى قرار 1-د؟ **التوصية:** يدخل المحرك دوراً اختيارياً من البداية، ويُفعَّل بعد موافقة المالك والمدقق. وفي كل الأحوال تُكتب حركة الولاء داخل المعاملة **بلا ابتلاع** (WP7b).

---

## ملحق — ما لم أتحقق منه
- لم أشغّل أي اختبار ولا `flutter`/`dart`. كل الأحكام من القراءة.
- قائمة كل منادي `createSalesInvoice` بلا معاملة خارجية (تحويل طلب البيع، التوصيل، الحجوزات) لم أحصرها.
- وجود اتصال/عملية ثانية على ملف SQLite (سبب 517) استنتاج.
- سلوك Drift عند استعمال `Transaction` مغلقة من إغلاق `unawaited` متوقَّع لا مقيس (T-R5c).
- وجود فهرس `journal_entries.global_id` الفريد على PG.
- الرموز المقترحة للحسابات الجديدة (1139 وما تحت 213 وغيرها) يجب التحقق من خلوّها في البذرة قبل WP3b.
