# تقرير الدفعة ب-4 من إصلاح ح-5 (التقريب): DEFECT-216 / 182 — مطابقة المخزون بصفر تام

> المنفِّذ: Avalon. الأساس: commit `871965b1` + تعديلات ب-3 غير المُلتزَمة (لم تُمَس). القرار الملزم للمحاسب (ح-5 البند 4): «مطابقة المخزون بصفر تام 0.000؛ يُمنع الترحيل أو الإقفال عند فروقات غير معالجة؛ ولا يُحمَّل المحاسب مسؤولية أخطاء برمجية».
> لم يُغيَّر: `balanceTolerance` و`balanceToleranceMinorUnits` والكاتب وحارسه، أي مسار ترحيل، أي جدول/عمود/`database.dart`/`*.g.dart`/`schemaVersion`/ترحيل، `lib/presentation/**`، `packages/**`، ولا commit.

## جملة للمحاسب

تُعدّ مطابقة المخزون متزنة فقط حين يتساوى رصيد الأستاذ وتقييم المخزون الدائم وقيمة دفتر الحركات بصفر تام.

## 1) قبل الإصلاح (fail-first): المخرج الفعلي

رُفع `skip:` عن المواصفتين في `test/integration/rounding_inventory_recon_test.dart` فقط ثم شُغّل بالبوابة قبل أي تعديل في `lib/` (السجل `D:\qa\logs\full_gate_picpos_20261206_012207.log`): نجح 4 وفشل 2.

| المواصفة | المخرج الفعلي |
|---|---|
| «أي فرق ≠ 0 بالوحدات الصغرى (0.009) ⇒ غير متزنة» (DEFECT-216) | `Expected: false  Actual: <true>` — `صفر تام 0.000: 9 وحدات صغرى فرق غير معالَج`؛ والطباعة `[ROUNDING-INV] R delta=-0.009 isBalanced=true` |
| «فجوة دفتر الحركات 50.000 ⇒ غير متزنة» (DEFECT-182) | `Expected: false  Actual: <true>` — `بعد إصلاح العمى: صفر تام بين دفتر الحركات والأستاذ`؛ والطباعة `[ROUNDING-INV] R blind: movements=150.0 gl=100.0 gap=50.0 delta=0.0 isBalanced=true` |

## 2) أنواع الحركات وتقييم دفتر الحركات

**مبدأ التقييم.** قيمة دفتر الحركات = `Σ quantity × unit_cost` من `stock_movements` للأصناف `track_inventory = 1` وصفوف `deleted_at IS NULL` (كما يقرأ `cost_t0_baseline_test` وبقية القرّاء)، **الكمية بإشارتها**: وارد (+) يُدين المخزون وصادر (−) يُدائنه، وهو اتجاه القيود الفعلية (شراء: Dr مخزون؛ بيع: Cr مخزون؛ مرتجع بيع: Dr مخزون؛ تسوية: Dr/Cr مخزون). تُقارَن بالأستاذ = Σ(مدين−دائن) على `kInventoryControlPurposes` (1131/1132/1133/1134/1136/1139؛ يشمل تحت التشغيل 1133). المقارنة بعد جمع النوع كله ثم تقريب الحاصل بـ`FinancialUtils.writerMinorUnits`، ولا حد.

القرار لكل نوع مبني على قراءة الكود (مراجعة المسارات الكاملة لا الاختبار وحده؛ **لم أشغّل كل نوع على بيانات حقيقية**):

| النوع | يُقيَّم؟ | السبب |
|---|---|---|
| `purchase` (إنشاء/تعديل) | نعم | قيد الفاتورة Dr مخزون بصافي السطر و`unit_cost = net/qty`. فروق معروفة تظهر **فجوة حقيقية لا تُخفى**: تقريب الوحدة، أسطر لا حركة لها، حساب مُبدَّل (J1b)، تسوية مخزون سالب (DEFECT-183/184) |
| `purchase_return` / `purchase_return_reverse` | نعم | Cr/Dr مخزون بـ`Σ qty × unit_cost` للصف (المرجَّع بتكلفة الحالية في العكس) |
| `void_reversal` (بيع وشراء) | نعم | عكس قيد الأصل؛ فجوة إن اختلف المبلغ عن `qty×unit_cost` (يرث نقص الأصل) |
| `sale`, `return`, `return_cancel`, `edit_reversal`, `edit_adjustment` | نعم | ساق المخزون/التكلفة من لقطة السطر؛ الاختلاف عن `unit_cost` للحركة (تكلفة المنتج الحالية) فجوة تُقاس لا تُخفى |
| `adjustment`, `cycle_count`, `waste`, `damage`, `write_off`, `loss` | نعم | القيد داخل `adjustStock` بـ`|qty|×(unitCost ?? costPrice)` نفس تعبير الصف؛ تكلفة صفر ⇒ لا قيد ولا قيمة (متسق) |
| `opening_stock` | نعم | Dr مخزون / Cr أرصدة افتتاحية بـ`qty×cost` حين `qty>0 && cost>0`؛ غياب القيد (غير قاتل) فجوة حقيقية |
| `transfer_in` / `transfer_out` | نعم | الساقان على المخزون بنفس `sourceUnitCost` (وسيط `goods_in_transit`)؛ صافيهما صفر وانقطاع أحدهما فجوة حقيقية |
| `bond_in` / `bond_out` | نعم | Dr/Cr مخزون بـ`qty×cost` |
| `manufacturing_out/in/reverse` | نعم | `manufacturing_out` بتكلفة الخام و`manufacturing_in` بتكلفة الأمر؛ تحت التشغيل 1133 داخل النطاق. الحالة المعروفة: مسار BOM-fallback بلا حركة خام يترك فجوة (تظهر) |
| `butchery_out/in/reverse` | نعم | `unit_cost = القيمة/الوزن` مطابق للقيد حتى التقريب |
| `sale_auto_deplete` / `sale_auto_deplete_return` | نعم | تكلفة الخام لحظة البيع تُجمَّد في `unit_cost_at_sale` وتدخل القيد |
| `bin_move` | **لا** (لا تُعدّ غير قابلة للقياس) | نقل بين مواقع المستودع نفسه: صافي كميته صفر و`unit_cost` الافتراضي 0 وبلا قيد |
| `sale_finished_refund` | **غير قابل للقياس** | يغيّر الكمية بـ`adjustStock` بنوع خارج الأنواع المُرحَّلة فلا ساق في الأستاذ (DEFECT-223) |
| `legacy_sale` | **غير قابل للقياس** | `insertSalesInvoiceLegacy` لا يرحّل قيداً داخلياً ولم يُتتبَّع مستدعيه (DEFECT-223) |
| أي نوع مجهول | **غير قابل للقياس** | لا أخترع قاعدة تقييم لنوع لم أتحقق من قيده |

**غير القابل للقياس لا يُعدّ متزناً صامتاً:** يُسجَّل اسمه في الحقل `unmeasurableMovementTypes` (مرتَّبة)، ويكفي وجود صف له ليكون `isBalanced = false`. ولا يدخل قيمته في `movementBookValue`. القائمتان في `lib/core/constants/stock_movement_types.dart` (`kValuedMovementTypes` و`kZeroNetMovementTypes`) والتقييم في الدالة النقية `valueMovementBook`.

ملاحظات قياس: (أ) الاستعلام يقرأ `deleted_at IS NULL` ولا أثر محلياً يضبطه؛ (ب) ترميم الإقلاع `backfillStockMovementUnitCost` يرفع `unit_cost` الصفري بلا قيد فقد يُظهر فجوة بعد الإقلاع (DEFECT-225؛ من قراءة الكود لا قياس)؛ (ج) تقريب الحاصل بوحدة صغرى ليس حداً: هو تمثيل الأستاذ نفسه (قيد مقرَّب لكل حساب) أمام جمع عائم لتكلفة بأكثر من 3 خانات.

## 3) التعريف الجديد وسبب كل قرار

في `InventoryGlReconciliation` (إضافة لا استبدال؛ كل الحقول والمُنشئ القديم كما هي):

- حقول جديدة بقيم افتراضية في المُنشئ (فلا ينكسر من يبني الكائن): `movementBookValue` (0) و`movementVsGlDeltaMinor` (0) و`unmeasurableMovementTypes` (`const []`).
- `int get ledgerVsValuationDeltaMinor => FinancialUtils.writerMinorUnits(delta)` (`delta` القديم دون تغيير).
- `bool get isBalanced => ledgerVsValuationDeltaMinor == 0 && movementVsGlDeltaMinor == 0 && unmeasurableMovementTypes.isEmpty`. بلا أي حد.

**لماذا `writerMinorUnits(delta)` لا فرق الجانبين مقرَّبين:** نصّ المهمة، وهو الأشد (فرق 0.0008 يصير 1 لا 0).
**لماذا الدالة في `accounting_reports_dao.dart` والتصنيف في `stock_movement_types.dart`:** الملف جزء (`part of database.dart`) لا يستورد، و`database.dart` ممنوع؛ و`stock_movement_types.dart` مستورد أصلاً في `database.dart` فتصل إليه الدالة بلا لمس `database.dart`. حاجة الحجم (§6) ألزمت ذلك أيضاً.
**`reconciliation_service.dart`:** رسالة التنبيه تحمل الآن `movementBook` و`movementVsGlMinor` و`unmeasurable` (نصّ التنبيه القديم كما هو + إضافات)؛ لا تغيير في منطق.

## 4) أثر التشديد على كل مستدعٍ حقيقي

بحث `isBalanced` و`.delta` و`getInventoryGlReconciliation` و`InventoryGlReconciliation` في `lib/` و`test/`:

| المستدعي | الأثر |
|---|---|
| `ReconciliationService.scheduleInventoryGlReconciliationCheck` (`reconciliation_service.dart`) | يقرأ `isBalanced`: صار يُنبّه (سجل تشخيصي `INVENTORY-GL-RECON` فقط) عند أي فرق وحدة صغرى أو فجوة حركات أو نوع غير قابل للقياس. **لا يمنع ترحيلاً ولا إقفالاً**: لا يقرؤه أي مسار ترحيل أو إقفال |
| `inventoryGlReconciliationCheckProvider` ← `reports_picpos_support.dart:298-370` (شاشة تسوية المخزون) | المستهلك الوحيد: يعرض `delta` ويبرز الفرق/التحذير عند `!isBalanced`. **تغيير سلوك العرض:** قد تُظهر «يوجد فرق» والفرق المعروض 0.000 عند فجوة حركات بلا شرح (DEFECT-224؛ `lib/presentation/**` محظور فلم يُمَس) |
| `fiscal close` / الكاتب / أي ترحيل | **لا يقرأون** هذه الدالة. فلا يُمنع الإقفال أو الترحيل الآن في أي سيناريو اختباري أو إنتاجي |
| القرار «يُمنع الترحيل أو الإقفال عند فروقات غير معالجة» | **لم يُنفَّذ هنا** (خارج نطاق ب-4: الخطوة (ج)/حراس الإقفال لاحقاً). أصبح القياس الذي يستند إليه جاهزاً بحقوله الدقيقة |
| اختبارات تعتمد على `isBalanced == true` لـ`InventoryGlReconciliation` | اثنان فقط: `rounding_inventory_recon_test` و`inventory_gl_reconciliation_alert_test`. بقية الاختبارات (`cost_t0_baseline`، `go_blockers_wac_gl_tie`، `inventory_gl_reconciliation`، `inv_cost_b10`، `cost_t0_concurrency_pg`) تقرأ `delta`/`glBalance` فقط فلم تتأثر |

**ما عُدِّل في الاختبارات (وسبب كل تعديل):**

- `rounding_inventory_recon_test.dart`: (1) حُذفت الحالة الملزِمة «فرق 9 وحدات صغرى (0.009) يُعدّ متزناً»: **تصف DEFECT-216 نفسه وتغطيها المواصفة المرفوع `skip:` عنها بنفس المدخل تماماً** (وعزّزتُ المواصفة بتأكيد −9 بالوحدات الصغرى). (2) الحالة الملزِمة «فجوة 50.000 تبقى متزنة» **عُدِّلت ولم تُحذف**: تؤكد الآن `delta == 0.0` (القديم لم يتغيّر) و`movementBookValue == 150` و`movementVsGlDeltaMinor == 50000` و`isBalanced == false`، لأنها تحمل خط الأساس `before.isBalanced` وتأكيد عدم تغيّر `delta` اللذين لا تغطيهما المواصفة. (3) حالة «11 وحدة غير متزن» وحالة القاعدة الفارغة أبقيتا بلا تغيير.
- `inventory_gl_reconciliation_alert_test.dart`: حالة «balanced (|delta| < 0.01)» كانت «متزنة» بالتسامح: غُيّر مدخلها إلى `delta: 0` (التأكيدات نفسها)، **وأُضيفت** حالة `delta 0.005 ⇒ غير متزن ⇒ تنبيه (DEFECT-216)` وحالة الفجوة/النوع غير القابل للقياس (DEFECT-182). تعليق حالة الحد 0.01 حُدِّث؛ تأكيدها لم يتغيّر. لم تُضعَف أي تأكيدات.
- `cost_t0_baseline_test` (ت0-4 وت0-6 يثبّتان `delta = 0.000` والفجوة −400): **لم يُمسّ ويمرّ** لأن `delta` لم يتغيّر.

## 5) الاختبارات الجديدة والانحدار

كلها في `rounding_inventory_recon_test.dart` (المجموعة «ب-4: الأقسام الثلاثة»)، مسارات حقيقية (`createPurchaseInvoice`، `createSalesInvoice`، `ReturnsRepositoryImpl.processSalesReturn`):

1. **سيناريو سليم** (شراء 10×10 ثم بيع 4 ثم مرتجع 1): `[ROUNDING-INV] B4 clean: gl=70.0 report=70.0 book=70.0 dMinor=0 mMinor=0 unmeasurable=[]` ⇒ `isBalanced = true` (الأقسام الثلاثة 70000 وحدة صغرى).
2. **`bin_move` بصافي صفر** لا يُفقد الاتزان ولا يُعدّ غير قابل للقياس.
3. **فجوة وحدة صغرى واحدة في الأستاذ** ⇒ −1 في القسمين ⇒ غير متزنة.
4. **فجوة وحدة صغرى واحدة في دفتر الحركات وحده** (حركة 0.001×1) ⇒ `movementVsGlDeltaMinor = 1` و`ledgerVsValuationDeltaMinor = 0` و`delta ≈ 0` ⇒ غير متزنة.
5. **نوع غير قابل للقياس** (`sale_finished_refund` و`type_from_the_future`) ⇒ غير متزنة والأنواع مسجَّلة مرتبة، والقيمة لم تتأثر.
6. **انحدار `delta`**: `reportValue` = الاستعلام القديم نفسه، و`delta == reportValue − glBalance`، −9 للمدخل نفسه؛ إضافة إلى `cost_t0_baseline_test` الذي يمرّ كما هو.

## 6) أحجام الملفات (سقف `file_size_ratchet`)

`accounting_reports_dao.dart`: سقف `file_size_baseline.txt` = 87078 بايت (LF). **قبل البدء 87067** (هامش 11 بايت فقط، أثر سطر ب-3)، وإضافة الحقول والاستعلام وحدها كانت ستعطي 88393 (فوق السقف)؛ فنُقل التصنيف والتقييم إلى `stock_movement_types.dart` (ملف صغير مستورد) واختُصرت تعليقات الدالة والصنف القديمة بلا حذف معلومة، فصار **86999** (تحت السقف بـ79). **لم يُرفع أي سقف ولم يُمَس `file_size_baseline.txt`.** `reconciliation_service.dart` ظلّ دون 30KB (غير مسجَّل). اختبار `test/structural` كاملاً يمرّ (§7).

## 7) أوامر التحقق ونتائجها (كلها بـ`powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target <ملف>`)

- `dart analyze lib`: 0 أخطاء و0 تحذيرات (3 info سابقة في `presentation/` و`services/interceptor`). `dart analyze test`: 0 أخطاء (تحذيرات/info سابقة لا تخصّ الملفات المعدَّلة).
- ملخص السجلات في `D:\qa\logs\b4_runs.txt` (كلها `exit=0`): `rounding_inventory_recon_test` (11 نجاح؛ السجل `full_gate_picpos_20261206_012528.log`)، `inventory_gl_reconciliation_alert_test` (+6)، `rounding_inventory_{sales,stock,ledger,mutation,close_assets,fx,hr}_test`، `rounding_fix_b1_vouchers_test` (+29)، `rounding_fix_b2_regression_test` (+34)، `rounding_writer_baseline_test` (+12)، ب-3: `quick_sale_rounding_autopost_test` (+5) و`round_wiring_endtoend_test` (+23) و`rounding_account_seed_test` (+4)، `cost_t0_baseline_test` (+19 ~8 المتخطّاة قديمة)، `inventory_gl_reconciliation_test` و`go_blockers_wac_gl_tie_test` و`inv_cost_b10_test` و`reconciliation_service_test` و`balance_reconciliation_service_test` و`ledger_balance_gaps_test` و`account_subtree_rollup_test` و`product_cache_transaction_test` و`live_dashboard_reconciliation_defects_test` و`picpos_new_reports_test`؛ واختبارا PG (`cost_t0_concurrency_pg_test` و`live_safe_reconciliation_pg_test`) **متخطّيان (skipped) لأن PG لم يكن يعمل** فلم يتحقق منهما.
- `test/structural` كاملاً: `+1035 ~6: All other tests passed!` (يشمل `file_size_ratchet`).
- كل ملف `*_test.dart` تحت `test/` (حتى عمق ثلاثة مجلدات) يذكر `stock_movements`/`stockMovements` ولم يُشغَّل أعلاه: **98 ملفاً**، كل منها بالبوابة منفردةً (القائمة `D:\qa\logs\b4_sm_list.txt` والنتائج `D:\qa\logs\b4_sm_runs.txt`): **98 من 98 `exit=0`**، منها 11 «All tests skipped» (اختبارات PG والـ PG غير مشغَّل فلم تُنفَّذ فعلياً). الملفات الأعمق من ثلاثة مجلدات أو التي ليست `*_test.dart` (مساعدات) لم أشغّلها.

### Mutation (بايت بنسخة مؤقتة، استرجاع بتطابق SHA-256 بعد كل واحدة)

النسخ الاحتياطية في `D:\qa\backups\b4_mut`. SHA-256 الأصلي: `accounting_reports_dao.dart` = `077F80E5…73AF82` و`stock_movement_types.dart` = `46C573B8…CE51` و`reconciliation_service.dart` = `A3A686A0…14E184`؛ وبعد كل تجربة «restored sha ok? True».

| الطفرة | النتيجة (البوابة على `rounding_inventory_recon_test`) |
|---|---|
| M1: `isBalanced` يعود إلى `delta.abs() < 0.01` | يفشل 6: المواصفتان (0.009 و50.000) وحالة 50.000 المعدَّلة وثلاث من المجموعة الجديدة (الأستاذ ±1، فجوة الحركات، النوع غير القابل للقياس) — `…log\full_gate_picpos_20261206_014011.log` |
| M2: `movementVsGlDeltaMinor` يُثبَّت 0 (العمى) | يفشل 4: مواصفة 50.000 وحالتها المعدَّلة وحالتا وحدة الأستاذ ووحدة الحركات — `…014045.log` |
| M0: الملفات الثلاثة تعود إلى `HEAD`/ب-3 (الدالة بنسخة ب-3 = `HEAD` + سطر `cash_rounding`) | `exit=1`: الملف لا يُحمَّل (الحقول الجديدة غير موجودة) — فشل تجميع لا فشل تأكيد، فلذلك أضفت M1/M2 لإثبات أن التأكيدات نفسها تقيس — `…014128.log` |

### نهايات الأسطر

`powershell -NoProfile -File D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-ERP -Fix` أعاد `exit 0` و`FAIL=0 WARN=0`؛ وأصلح إلى LF: `stock_movement_types.dart` و`reconciliation_service.dart` و`inventory_gl_reconciliation_alert_test.dart` (كانت CRLF والأساس LF). بعده أعدتُ تشغيل `rounding_inventory_recon_test` (+11) و`inventory_gl_reconciliation_alert_test` (+6) و`file_size_ratchet_test` (+1) فمرّت؛ حجم `accounting_reports_dao.dart` النهائي 86999 بايت. سجل العيوب بقي CRLF (الإضافات 223-225 بـCRLF)؛ والتقرير والملفات الجديدة LF.

## 8) الانحدار وسلامة ب-3

ملفات ب-3 غير المُلتزَمة لم تُعدَّل (باستثناء `accounting_reports_dao.dart` الذي تحمل نسخته سطر ب-3 `cash_rounding` ولم أمسّ ذلك السطر). اختبارات ب-3 تمرّ (§7). `financial_utils.dart` لم يُمَس.

## 9) العيوب المسجَّلة

- 182 و216: «مُصلَح» (في موضعهما، CRLF).
- جديدة (في آخر السجل): **223** (`sale_finished_refund`/`legacy_sale` بلا ساق قيد)، **224** (الشاشة لا تعرض الحقول الجديدة)، **225** (ترميم الإقلاع يرفع `unit_cost` بلا قيد). 223 و225 من قراءة الكود لا قياس.

## 10) ما لم يتحقق

- لم أشغّل نوع حركة على بيانات حقيقية ما عدا الشراء/البيع/المرتجع/التسوية/`bin_move`/المزيَّف؛ تصنيف بقية الأنواع من قراءة الكود (جدول §2).
- اختبارا PG لم يعملا (PG غير مشغَّل).
- لم يُنفَّذ «منع الترحيل/الإقفال عند الفرق» (خارج النطاق وفق التعليمات).
- DEFECT-213 مؤجَّل بقرار المالك ولم يُمَس.
