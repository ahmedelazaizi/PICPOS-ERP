# تدقيق الخادم/العميل والعملات وBOM والتسوية البنكية — PicPos — 2026-11-01

> **النطاق:** قراءة وتشغيل اختبارات استنساخ سابقة وكتابة تقرير فقط. لم يُعدَّل كود إنتاجي ولم يُحذف منطق أعمال. لم تُشغّل واجهة PicPos الرسومية ولم تُستخدم فأرة أو لوحة مفاتيح. لم تُقرأ أو تُلمس قواعد المالك أو الحاويتان `ay-scan-postgres-v2` و`picpos-ui-audit`. استُخدمت حاوية PostgreSQL خاصة باسم `audit-pg-w4` على `127.0.0.1:56010` بكلمة مرور `auditpw`، وأُزيلت بعد الاختبارات.
>
> **الوسم:** ✔ تشغيل فعلي في هذه الجولة؛ 📖 قراءة الكود فقط؛ ◻ لم يُتحقق منه. الإخفاق في اختبار استنساخ يعني أن `expect` الذي يطلب السلوك الصحيح فشل، وليس أن تشغيل الاختبار نفسه لم يحدث.

## 1. الملخص التنفيذي

1. ✔ أُعيد تشغيل جميع ملفات الاستنساخ المطلوبة. الأعداد مطابقة للتقارير السابقة دون اختلاف: الورديات 13/7، القوائم 19/15، المبيعات والمشتريات a=5/4، b=20/11، c=11/13، d=7/6، e=3/4. الجدول والأوامر في [`test/audit_repro/rerun_matrix/README.md`](../../test/audit_repro/rerun_matrix/README.md).
2. ✔ اختبار PG1 أعاد `netProfit=120` و`revenue=300` و`VAT=42` و`bs=true` وترحيل 313 بقيمة 120. واختبارات PG في الملف e أعادت نجاح/إخفاق 3/4 كما سبق.
3. ✔ F04/F07 في إعادة تشغيل الورديات: الشاشة تعرض المتوقع 0 في F04 مقابل مخزّن −100؛ وF07 يعرض المتوقع 200 لبيع 100 وقبض 100 مقابل حركة درج 100.
4. ✔ Y1/Y2 في إعادة تشغيل FS: الحساب يشمل قيداً محذوفاً ناعماً بقيمة 70 بينما قائمة الدخل تعرض مصروفات صفر؛ وصافي المركز المالي Y2 هو أصول 380، خصوم 0، ملكية 300، `balanced=false`.
5. ⚠ FS-26 مستنسخ: في سيناريو region بفرعين وقيد واحد `branch_id IS NULL` بقيمة 10، `getTrialBalance.cashMovementDebit`, `getIncomeStatement.totalRevenue`, و`getBalanceSheet.totalAssets` أعادت كل منها 20 (تضاعف×2). الاختبار الحالي للتدفق النقدي D-03 نجح `2/2` وأثبت عدّ قيد NULL مرة واحدة؛ الخلل محصور في التقارير الثلاثة الأولى التي تجمع استعلاماً لكل فرع.
6. ⚠ FS-27 مستنسخ: تعديل شراء مرحّل 10→8 أبقى `stock=8`, `WAC=60`, `GL 1136=480`, `AP=-480`, المورد=480، لكن مسح القيد الأصلي ثم كتب قيداً جديداً واحداً (`jeBefore=1`, `after=1`), بلا قيد عكس وبلا سجل `activity_logs` مرتبط بالفاتورة.
7. ✔/⚠ أُضيفت تجارب F12 وSP-23 وFleet للبيع/المرتجع/الإلغاء؛ وشُغّلت outbox والمزامنة والصلاحيات وFX وBOM sale/production/WAC/shortage، ودورة مطابقة بنكية والشيك المرتد. بقيت منافسة خصم المخزون، الرسوم/الفروق البنكية غير الصفرية، وwaste خاص بالإنتاج غير متحققة.

## 2. مصفوفة إعادة التشغيل

| المجموعة | نجاح/فشل هذه الجولة | نتيجة التقرير السابق | الحالة |
|---|---:|---:|---|
| `test/audit_repro/shift_close` | 13/7 | 13/7 | مطابق |
| `test/audit_repro/financial_statements` (يشمل PG) | 19/15 | 19/15 | مطابق |
| sales_purchases a | 5/4 | 5/4 | مطابق |
| sales_purchases b | 20/11 | 20/11 | مطابق |
| sales_purchases c | 11/13 | 11/13 | مطابق |
| sales_purchases d | 7/6 | 7/6 | مطابق |
| sales_purchases e (PG) | 3/4 | 3/4 | مطابق |

الأمر المشترك لكل تشغيل:

```powershell
flutter test <المسار> --run-skipped --concurrency=1 --dart-define=APP_BRAND=picpos -r expanded
```

ولتشغيل PG:

```powershell
$env:PG_TEST_DSN='postgres://postgres:auditpw@127.0.0.1:56010/postgres'
```

تفاصيل الأدلة الرقمية وإشارات الإخفاق في README المرفق. لم يظهر `PathExistsException`، فلم تُحذف ملفات DLL ولم تُستهلك محاولة إعادة تشغيل احتياطية. ظهرت رسائل Flutter `Binding has not yet been initialized` في اختبارات محلية، وهي تحذيرات/فشل قناة تسجيل وتشغيل النسخ الاحتياطي في سياق الاختبار؛ الاختبارات واصلت التنفيذ. لا أعدّ هذه الرسائل نجاحاً ولا أخلطها بنتيجة assertion.

## 3. نتائج التدقيق التفصيلية

### AUD-F12 — عالٍ — فرق إقفال الوردية ونقل اللقطة عبر mirror — ✔/⚠ مستنسخ

- **الموضع:** [`lib/services/api/data/api_data_cash.dart:392-401`](../../lib/services/api/data/api_data_cash.dart#L392-L401)، [`lib/presentation/pos/providers/pos_closing_controller.dart:688-735`](../../lib/presentation/pos/providers/pos_closing_controller.dart#L688-L735).
- **الدليل بالقراءة:** `pos_closing_controller` ينشئ `ShiftClosingSnapshot` ويستدعي أولاً `ClientWriteInterceptor.closeShift` في client mode، ثم يغلق الوردية المحلية عبر `closeShiftWithAudit` مع `closingMethod` و`closingSnapshot`. لكن `ClientWriteInterceptor.closeShift` يرسل `actualCash`, `actualCard`, بيانات فتح الوردية وملاحظة نصية فقط؛ لا يرسل `actualClick`, `closingMethod` أو `closingSnapshot`. لذلك يحفظ الـDAO اللقطة محلياً، بينما HTTP writer لا ينقلها للخادم. POST المباشر الذي يضمّن الحقول يثبت قدرة الـAPI على تخزينها فقط، لا أن writer الحقيقي يرسلها.
- **✔ تشغيل فعلي في `test/audit_repro/server_client/f12_shift_close_api_test.dart`:** أنشأت قاعدتي `ScenarioWorld` مستقلتين كطرف خادم وطرف عميل محلي، ونفذت بيع 2×60، ومرتجع وحدة بقيمة 60، ثم سندي `safe_transactions` للمصروف 10 والسداد 15. `getShiftClosingAggregates` أعاد `expectedCash=35` للطرفين. أرسل الاختبار POST فعلياً إلى `ApiDataHandler.postCloseShift` بـ`actualCash=32`, `actualClick=7`, `closingMethod=audit-f12` ولقطة فيها `actualClick=7`. الناتج بعد الإقفال: الخادم والعميل `expectedCash=35`, `variance=-3`, `closingSnapshot` محفوظ، وحركة الدرج `safeBalance=0` لكل منهما، `stock=9` لكل منهما، `safe_transactions=7` لكل منهما، وإجمالي القيود `Dr=305/Cr=305` لكل منهما. إذن click=7 **لا يدخل** فرق النقد؛ فرق النقد يبقى `32−35=−3`.
- **✔ النقل الحقيقي عبر mirror/Fleet:** [`test/audit_repro/server_client/f12_mirror_close_fleet_test.dart`](../../test/audit_repro/server_client/f12_mirror_close_fleet_test.dart) نجح `+1`. فتح الاختبار وردية محلية في mirror ثم فتح نظير الخادم عبر `ClientWriteInterceptor.openShift`، وأغلقها عبر `ClientWriteInterceptor.closeShift` من mirror على HTTP loopback الحقيقي في `Fleet`، ثم حفظ لقطة الجهاز محلياً كما يفعل controller. الأرقام: `expectedCash=50` على الطرفين، `actualCash=45`, `variance=-5` على الطرفين؛ الخادم `closingSnapshot=null`, `closingMethod=normal` بينما mirror يحفظ `actualClick=11` و`closingMethod=audit-fleet`. `safe_transactions=0/0`, `journal_entries=1/1`, `stock_movements=0/0`, وأرصدة الحسابات متطابقة `1111:-5,6217:+5`. الاختبار يثبت أن المسار الشبكي الفعلي لا ينقل اللقطة أو الطريقة؛ لا يمرر API writer قيمة click رقمياً.
- **تفسير التوافق:** تجربة POST المباشرة تثبت أن API يستطيع حفظ snapshot/method إذا أُرسلا، لكن writer الحقيقي لا يرسلهما؛ تجربة Fleet هي الدليل الفاصل. حركات المصروف/السداد في سيناريو DAO الأول أُنشئت مباشرةً، وليست POST فعلية لـexpense/voucher.
- **إعادة الاحتساب:** `actualCash` وحده يحدد variance في الخادم؛ `actualClick` لا يدخل القيد. يتطلب إصلاح نقل اللقطة/الطريقة موافقة مالك الأعمال وتحديث DTO client/server؛ لم يُجر أي تغيير إنتاجي.
- **الإصلاح المقترح:** اختبار/توافق بروتوكول يرسل `actualCash`, `actualBank`, `actualClick`, `closingSnapshot`, `closingMethod`, `varianceReason`، ثم يطابق السجل واللقطة والقيد؛ بعد موافقة المالك، توحيد DTO والتسوية وإلزام الهوية العالمية للوردية. لا تُنفّذ هذه الجولة تغييراً.
- **مخاطر الإصلاح:** يمس بروتوكولاً وسلوك إقفال أعمال؛ التوافق العكسي مع عميل/خادم أقدم مطلوب. فقد اللقطة والطريقة مثبت باختبار Fleet/HTTP، بينما إعادة الاحتساب النقدي مثبتة بالـPOST وقيود الطرفين؛ يلزم موافقة مالك قبل أي تغيير DTO.

### AUD-SP-23 — عالٍ — POST البيع/سياسات المخزون/الخصم/المرتجعات — ⚠ عيوب API مستنسخة

- **الاختبارات:** [`test/audit_repro/server_client/sp23_api_sales_test.dart`](../../test/audit_repro/server_client/sp23_api_sales_test.dart) شُغّل بعد حل تعارض DLL، واكتمل بـ`3 نجاح / 3 إخفاق` مقصودة كاستنساخات عيوب. الاختباران المرجعيان [`test/integration/api_return_concurrency_test.dart`](../../test/integration/api_return_concurrency_test.dart) و[`test/integration/api_sale_price_discount_guard_test.dart`](../../test/integration/api_sale_price_discount_guard_test.dart) نجحا؛ الثاني `5/5`، والأول `4/4`.
- **سياسة المخزون:** مع الرصيد صفر و`stock_shortage_policy=block`, POST أعاد `500` لا خطأ عميل: `journal_entries=2`, `safe_transactions=0`, `stock_movements=2`, `accounts.balance={313:-10,6216:+10}`, لا فاتورة والرصيد بقي صفر. والأهم، مع `stock_shortage_policy=allow_negative` أعاد أيضاً `500` وبقي المخزون صفر؛ لذا سياسة السماح لا تعمل عبر POST. السبب الدقيق: [`api_sales_handler.dart:274-316`](../../lib/services/api/api_sales_handler.dart#L274-L316) يستدعي `createSalesInvoice` دون وسيط `allowNegativeStock`; الافتراضي `false` في [`sales_mutations_dao.dart:75-77`](../../lib/data/database/daos/sales_mutations_dao.dart#L75-L77)، فيُرفض الخصم داخل `:394-403` قبل أن يحل المعالج السياسة لاحقاً عند `api_sales_handler.dart:348-359`. الطلب المرفوض ما زال يترك أثر تعديل المخزون السابق فقط: JE=2, movements=2, safeTx=0, balances `313:-10,6216:+10`.
- **تكلفة صفر:** مع `zero_cost_policy=block` وPOST تكلفة 0، لم تُنشأ فاتورة، لكن الرد `500` بدلاً من `4xx`؛ `journal_entries=1`, `safe_transactions=0`, `stock_movements=1`, `accounts.balance={1136:+10,313:-10}`. النص الفعلي: الصنف متعقّب وتكلفته غير محددة. `postSale` يحول الاستثناء إلى `ApiErrors.fail` عام في [`api_sales_handler.dart:400-405`](../../lib/services/api/api_sales_handler.dart#L400-L405)، بينما DAO يرفضه أثناء إنشاء الفاتورة؛ فشل API ليس استجابة سياسة صالحة للمستهلك.
- **الحواجز التي نجحت:** السعر تحت التكلفة والخصم `40%` أعادا `403/403` ولم تُنشأ فاتورة؛ بعد بيانات التهيئة كان `journal_entries=1`, `safe_transactions=0`, `stock_movements=1`, `accounts.balance={1136:+10,313:-10}`. إعادة POST بمفتاح idempotency واحد أعادت `200/200` وأنشأت فاتورة واحدة؛ `journal_entries=2`, `safe_transactions=1`, `stock_movements=2`, `accounts.balance={1136:+5,313:-10,4121:-10,5211:+5,111-00001:+10}`.
- **المرتجعات:** POSTان متتاليان لوحدة واحدة على بيع وحدة أعادا `200/403` وعدد المرتجعات=1؛ `journal_entries=3`, `safe_transactions=1`, `stock_movements=3`, `accounts.balance={1121:-10,1136:+10,313:-10,4121:-10,4211:+10,111-00001:+10}`. اختبار API المتزامن المنفصل أكد في السباق على كامل المتبقي وفي سباق المرتجع/الاستبدال نجاح طلب واحد ورفض الآخر، وفي خمسة مرتجعات جزئية قبل اثنين فقط من خمسة (الكمية 8 من 10)، وكذلك تسلسل مرتجعين مشروعين؛ جميعها نجحت.
- **النطاق المتبقي:** `api_purchase_handler.dart:258-278` لم يُستدعَ عبر POST في هذه الجولة؛ نتيجة أسعار الشراء/التكلفة فيه ما تزال قراءة مصدر فقط. لا تغيير إنتاجي؛ أي إصلاح لتمرير السياسة أو ترجمة أخطاء التكلفة يحتاج موافقة مالك الأعمال. الثقة عالية في نتائج الطلبات المنفذة.

### AUD-FS-26 — متوسط — دمج التقارير متعددة الفروع — ⚠ مستنسخ

- **الموضع:** [`lib/data/repositories/drift_accounting_repository.dart:456-489`](../../lib/data/repositories/drift_accounting_repository.dart#L456-L489)، `:493-541`، `:545-586`؛ مقابل إصلاح التدفق النقدي في `:590-609`، وفلتر الفروع في [`lib/data/database/daos/accounting_reports_dao.dart:47-66`](../../lib/data/database/daos/accounting_reports_dao.dart#L47-L66).
- **الدليل التشغيلي:** [`test/audit_repro/financial_statements/fs_26_region_null_journal_test.dart`](../../test/audit_repro/financial_statements/fs_26_region_null_journal_test.dart) نفّذ region بفرعين وقيداً عالمياً واحداً قيمته 10. النتيجة الفعلية: `trialBalance.cashMovementDebit=20`, `incomeStatement.totalRevenue=20`, `balanceSheet.totalAssets=20`؛ المتوقع لكل منها 10. أخفق expectation المقصود في repro (ليس فشل إعداد/تشغيل).
- **التدفق النقدي:** [`test/unit/spec_151_d03_cashflow_region_null_test.dart`](../../test/unit/spec_151_d03_cashflow_region_null_test.dart) نجح `2/2`: قيد NULL العددي عُدّ مرة واحدة مع حفظ حركات الفرعين؛ مسار `branchIds` المفرد يعالج هذا التقرير فقط.
- **الأثر:** تكرار كل سطر عالمي بمقدار `عدد الفروع−1` في التقارير الثلاثة، فتتضخم الأرصدة/الحركة. مجموع القيد قد يبقى متوازناً إن تكرر طرفاه، لكن تفاصيل/إجماليات المنطقة خاطئة.
- **الإصلاح المقترح:** اتباع شكل `getCashFlowStatement`: استعلام واحد يمرر `branchIds` إلى كل DAO، لا تكرار كل فرع منفرداً. المخاطر: ترتيب/تجميع تفاصيل المخرجات وتوافق `regionId`; لا يحذف منطقاً لكنه يغير أرقام التقارير. الثقة عالية في إعادة الإنتاج؛ لا إصلاح إنتاجي قبل موافقة المالك.

### AUD-FS-27 — عالٍ في أثر التدقيق، منخفض في الأرصدة النهائية — حذف قيد شراء عند التعديل — ⚠ مستنسخ

- **الموضع:** [`lib/data/database/daos/purchase_payments_dao.dart:21-69`](../../lib/data/database/daos/purchase_payments_dao.dart#L21-L69)، والاستدعاء من [`lib/data/database/daos/purchase_update_dao.dart:178-186`](../../lib/data/database/daos/purchase_update_dao.dart#L178-L186).
- **الدليل التشغيلي:** شُغّل `PUR-08` وحده مع `--run-skipped --plain-name`. عدّل الاختبار فاتورة مرحّلة من 10 إلى 8 وحدات: `res=true`, `jeBefore=1`, `after=[{id:2,rt:purchase,d:0}]`; قُرئ `activity_logs` حسب `entity_type=purchase_invoice` و`entity_id` وكانت النتيجة `[]`. الاستنساخ متعمد أن يفشل شرط أثر عكسي `all.length>=3`؛ actual كان `1`.
- **الأرصدة بعد التعديل:** `stock=8`, `wac=60`, `value=480`, `inventory_balances={q:8,c:60}`, `GL 1136=480`, `GL 2111=-480`, `GL 5211=0`, `supplier=480`, `safe=0`. بذلك تنسجم الأرصدة الحالية مع الفاتورة المعدلة، لكن قيد الشراء الأصلي حُذف ولم يبق قيد عكس أو سجل نشاط.
- **المعيار:** الحذف الصلب لقيد مُرحّل يتعارض عادةً مع قابلية التدقيق وعدم محو الأثر المحاسبي (مبدأ trail/non-destructive corrections). لا أحكم على امتثال قانوني محلي دون تحديد الولاية/سياسة الاحتفاظ. سجل نشاط منفصل، إن وُجد، لا يعادل قيداً عكسياً في دفتر اليومية.
- **الإصلاح المقترح:** قيد عكسي مؤرخ ومترابط بالمصدر ثم قيد جديد بعد التعديل، مع حفظ المرجع الأصلي وسبب/مستخدم التعديل؛ لا حذف ولا تعديل قيود قديمة. المخاطر: يزيد القيود وحركة التقارير التاريخية؛ يمس سياسة محاسبية قائمة ويحتاج موافقة مالك، مع ترحيل تاريخي مستقل إن طُلب. الثقة عالية في أثر الحذف والنتيجة الرقمية المعزولة؛ لا تغييرات إنتاجية.

## 4. سيناريوهات التحقق ونتائجها وحدودها

صفوف SYNC-01/02 وFS-26 وFX-01 وBOM-01/02 وBANK-01 تتضمن نتائج تشغيل فعلية مميزة بعلامة ✔/⚠، مع حدود موضحة في عمود الإثبات. الأمثلة المقترحة التي لم تُنفّذ، مثل رسوم البنك والفرق غير الصفري، ليست أرصدة حقيقية. بقي استكمال هذه الحالات على بيانات اختبار وPG عند انطباقه.

| المعرف | الخطورة | السيناريو الواقعي | مقياس/أرقام اختبار مقترحة | ما لم يُتحقق ولماذا | اختبار/إصلاح مقترح ومخاطر الأعمال |
|---|---|---|---|---|---|
| SYNC-01 | عالٍ | بيع عميل على الجهاز، انقطاع قبل الإقرار، ثم إرسال outbox وإعادة الإرسال بنفس `globalId` | بيع 2×100، تكلفة 60: مرة واحدة فقط؛ النقد +200، المخزون −2، COGS 120. قارن قيود الخادم/العميل وخزائنهما | ✔ `test/e2e_fleet/f02_data_flow_test.dart` نجح `3/3`: بيع POS وظهوره للمحاسب بعد sync مع قبض تكميلي. ✔ `test/e2e_fleet/f03_offline_test.dart` نجح `4/4`: عمليتا بيع خارج الاتصال دخلتا outbox، وبعد عودة الخادم/replay بقي صف واحد لكل globalId حتى إعادة drain. لا يثبت الاختباران مخزون/GL على طرفي جهازين في سيناريو 2×100 | ما زالت مقارنة COGS/مخزون/قيود عبر SQLite وPG وخصم متزامن لآخر وحدة غير منفذة. لا تغيير لقاعدة idempotency قبل معرفة العقد؛ الثقة عالية في replay المنفذ فقط |
| SYNC-02 | عالٍ | جهازان يصدران رقم الفاتورة نفسه، delta pull، مرتجع/إلغاء، ومخزون وصلاحية مستخدم مسحوبة | فاتورتان بقيمة 100 لكل جهاز وGID مختلف: مستندان لا دمج خاطئ، إجمالي الإيراد 200، وإعادة كل مستند لا تضيف حركة ثانية. بعد سحب الصلاحية يجب أن يُرفض الطلب التالي | ✔ `test/integration/sync_client_server_test.dart` نجح `5/5`: رقم واحد مع globalId مختلف نتج صفين، وإعادة نفس globalId لم تكرر. ✔ `test/audit_repro/server_client/fleet_sales_return_void_sync_test.dart` نجح `1/1` عبر HTTP loopback: صفا البيع، POST مرتجع، POST إلغاء، `stock=10`, `stock_movements=5`, `safe_transactions=3`, `journal_entries=4`, `accounts.balance={1121:-10,4121:-10,4211:10,111-00001:10}`. ✔ F04 permissions `5/5` وF06 mirror `5/5`. لم يُتحقق من اكتمال delta pull المحلي للمرتجع/الإلغاء في السيناريو الجديد | مسارات الكتابة/رفض الصلاحية أثبتت؛ تبقى مقارنة طرف العميل بعد delta/replay ومزامنة PG. اختبار التزامن بين جهازين وقفل المخزون ما زال مطلوباً، ويلزم توافق قبل أي تغيير |
| SYNC-03 | عالٍ | تعارض مخزون بين جهازين وعودة المزمنة، SQLite مقابل PG | رصيد ابتدائي 1، طلبا بيع وحدة: يجب قبول واحد فقط؛ رصيد 0 وحركة واحدة وGL COGS واحدة. نفس الحزمة على SQLite وPG | اختبار API/جهاز لم ينفذ؛ اختبارات سابقة للـOrchestrator/PG لا تثبت تطابق خادم الأجهزة | اختبار تنافسي عبر HTTP وعميلين متزامنين، ثم مقارنة جداول ledger وstock. إصلاح القفل/المعاملة يمس سلوك قبول البيع، ثقة غير متاحة بعد |
| FX-01 | عالٍ | بيع فاتورة بعملة أجنبية، تحصيل بسعر مختلف، إعادة تقييم ذمم العملة وقيد فرق الصرف، تقريب العملة الوظيفية | مثال قياس منفذ: تسوية شراء/بيع عند 52 مقابل حجز 50 أنتجت خسارة 4 لكل حالة؛ ربح تسوية أعلى/أدنى سعر = 8؛ تسوية جزئية أنتجت خسارة 8. revaluation لشهر 2026-01 أعاد تعديل معاينة 4، وقيداً عكسياً متوازناً وإعادة تشغيل idempotent | ✔ `test/unit/phase9_fx_test.dart` نجح `8/8` على SQLite حقيقي. شمل خسارة/ربح بيع وشراء، تسوية جزئية، إعادة تقييم وعكسها والتراجع الذري عند فشل العكس، وعدم إنشاء FX للتسوية بالعملة المحلية. لم يُختبر PostgreSQL أو تدفق واجهة | الحسابات التنفيذية متوازنة في الاختبارات؛ اختيار حساب FX وسياسة rounding على بيانات إنتاج قرار مالك مستقل. لا إصلاح مطلوب مستنتج من هذه الجولة؛ تبقى سياسة العملة الوظيفية/التقريب للمراجعة |
| BOM-01 | عالٍ | استهلاك خامة تلقائي عند البيع، تصنيع/إكمال، تكلفة المنتج التام، ومرتجع يطابق WAC/GL | ✔ البيع الفعلي عبر `SalesTransactionOrchestrator` نجح `4/4`: وجبة بسعر 100 تستهلك 2×30، تنقص الخامة 100→98، تقيد COGS=60 والمخزون −60 والإيراد −100 مرة واحدة. ✔ `manufacturing_production_e2e_test.dart` نجح `5/5` لدورة المواد الخام/التام. ✔ B-02 WAC `1/1`: التكلفة الفعلية 130 للوحدة. ✔ مرتجع WAC/GL `2/2`: الرصيد العالمي والمخزني بعد الإرجاع WAC=15 وكمية=20 | اختبارات SQLite موجودة وأرقامها/assertions مرّت. اختبارات البيع والمرتجع على منتج BOM متكامل غير مترابطة في اختبار واحد؛ لا PG ولا واجهة | تحقق استهلاك البيع، قيد COGS/المخزون، إكمال الإنتاج وتكلفة WAC، ومرتجع مستقل. لا استنتاج عن دفاتر WIP/FG المعقدة أو PG |
| BOM-02 | عالٍ | نقص خامات/مخزون سالب وهدر تصنيع | ✔ اختبار `manufacturing_production_e2e_test.dart` `5/5`: نقص خامة عند توفر 1 من أصل 2 مطلوب منعت بدء الإنتاج ولم تغيّر رصيد المواد الخام (سياسة block). ✔ اختبار `inventory_waste_damage_je_test.dart` `5/5`: حركات مخزون `waste` و`damage` تُرحّل قيوداً مقابلة؛ والإعدادات تمنع الترحيل المكرر | لم يُختبر warn/allow/clamp أو استهلاك تصنيع سالب/تنافسي. مصدر `ManufacturingOrders` لا يحتوي حقلاً لكمية waste/scrap؛ لا توجد سياسة هدر تصنيع قابلة للقياس في النموذج الحالي | إثبات block وقيود هدر/تلف المخزون فقط. لا تغييرات أعمال؛ سياسات السماح والهدر الإنتاجي تحتاج قرار المالك وتصميماً/حقولاً منفصلة |
| BANK-01 | عالٍ | مطابقة كشف بنك، فرق، حركة معلقة، شيك مرتد وتسوية مكررة | ✔ دورة `bank_reconciliation_cycle_test.dart` `1/1`: كشف 500+300=800، الآلي طابق 500، اليدوي 300، `difference=0`, ثم completed. ✔ دفتر مرحّل/مطابقة `11/11`: المسودة/المحذوف لا يدخلان الرصيد، والقيد لا يغطي سطرين. ✔ قيد UNIQUE للمطابقة `5/5`: يمنع التكرار ويقبل NULL/unmatch. ✔ الشيك المرتد `bank_bounced_cheque_test.dart` `1/1`: `status=bounced`, قيدان متوازنان بقيمة 1,500 لكل منهما (استلام: مدين أوراق قبض/دائن ذمم؛ عكس: مدين ذمم/دائن أوراق قبض), صافي الحسابين `0`, `customer.balance=0`, `safeTransactions=0`; إعادة الحالة لا تضيف قيداً ولا تغيّر الرصيد. `commercial_papers_lifecycle_test.dart` نجح `8/8` | سيناريو كشف البنك والشيك المرتد منفصلان لا اختبار E2E واحد. لم تُختبر رسوم كشف أو حركة تُترك معلّقة عند إقفال المطابقة أو فرق غير صفري، ولا تسوية مماثلة على PG؛ نموذج إعادة الشيك اختبر قيد الدفتر وعدم تكرار الخزنة فقط | تم تحقق المسار الأساسي والمطابقة وتكرار الإسناد والشيك المرتد. لا تعميم على الرسوم والفروقات أو PG؛ أي auto-post/إلغاء تسوية عمل جديد يحتاج موافقة |

## 5. خطة تحقق وإصلاح مقترحة (لا تنفيذ قبل موافقة المالك)

1. **F12 وSP-23:** أُضيف وشُغّل POST API فعلي لـSP-23 واختبار close-shift عبر loopback لـFleet. ثبت فقد `closingSnapshot`/`closingMethod` في writer الحقيقي. لم يُشغّل POST مشتريات؛ لا تغيّر البروتوكول قبل توافق الإصدارات وموافقة المالك.
2. **FS-26:** تحقق التكرار `20/10` في Trial Balance وIncome Statement وBalance Sheet، مع سلامة Cash Flow `2/2`. اقتراح توحيد الاستعلامات قائم للتصويت/موافقة المالك؛ لم يُجر تعديل إنتاجي.
3. **FS-27:** PUR-08 أثبت حذف القيد وعدم وجود activity log؛ الأرصدة الحالية سليمة في السيناريو. قرار تسجيل التعديل بقيد عكسي/سجل نشاط يتطلب موافقة المالك وخطة ترحيل؛ لا تُجر تغييرات قبل ذلك.
4. **المزامنة:** F02/F03/F04/F06 وAPI identity test واختبار HTTP sale/return/void شُغّلت؛ لم تُثبت بعد مقارنة كاملة لخزائن/GL/مخزون جهاز بعد delta لكل من المرتجع والإلغاء، ولا منافسة جهازين أو PG.
5. **FX ثم BOM ثم البنك:** FX `8/8` متوازن؛ تأكيد سياسة العملة الوظيفية/التقريب باقٍ للمالك. BOM sale/production/WAC/shortage واختبار waste المخزني نجحت؛ لا يوجد نموذج لهدر تصنيع. دورة البنك والشيك المرتد نجحتا مع بقاء الرسوم/الفرق غير الصفري وPG خارج التشغيل؛ أي تعديل قواعد يتطلب موافقة.

## 6. الاختبارات والأوامر المنفذة وحدود التحقق

- كل تشغيل Flutter في هذه الجولة استخدم `--concurrency=1 --dart-define=APP_BRAND=picpos`؛ اختبارات audit repro استخدمت أيضاً `--run-skipped`.
- نتائج حديثة: F12 mirror/Fleet `1/1`; SP-23 API `3 passed / 3 failed` (الإخفاقات عيوب POST مستنسخة); F02 `3/3`, F03 `4/4`, F04 `5/5`, F06 `5/5`, `sync_client_server_test.dart` `5/5`, Fleet sale/return/void `1/1`; FS-26 actual `20` بدلاً من `10` في 3 تقارير، وD-03 Cash Flow `2/2`; PUR-08 قيد واحد وسجل نشاط فارغ؛ FX `8/8`; BOM sale `4/4`, production `5/5`, WAC `1/1` + returns `2/2`, inventory waste/damage `5/5`; bank cycle `1/1`, posted/match `11/11`, match uniqueness `5/5`, bounced cheque `1/1` (`customer.balance=0`, no duplicate on replay), commercial papers lifecycle `8/8`. لم تُختبر PG، bank fees/nonzero differences أو منافسة خصم المخزون.
- لم يُشغّل كامل `test/e2e_fleet` أو كامل `test/integration_pg` أو `flutter analyze`; F07 لم يُشغّل مستقلاً. لم يُنفذ POST مشتريات.
- لوحظت أخطاء/تحذيرات غير حاجبة في سجلات الاختبارات رغم نجاح assertions: Fleet يسجل `MissingPluginException` لـ`path_provider`; والاختبارات المحلية تسجل `Binding has not yet been initialized` عند إنشاء نسخة احتياطية/استدعاء `path_provider`، كما ظهرت في `bank_statement_match_uniqueness_test.dart` أعمال startup مؤجلة بعد إغلاق DB (`database has already been closed`). Fleet `/api/sync/pull` يعيد 500 لغياب جداول `modifier_groups`, `modifier_items`, `product_modifier_groups` في قاعدة الاختبار؛ و`warehouse_locations` اصطدم بقيد UNIQUE أثناء delta pull. ظهرت أيضاً اتصالات مرفوضة في سيناريو الانقطاع عمداً. لم تُصلح هذه المشكلات لأنها خارج نطاق التغيير المطلوب.
- Fleet sale/return/void أثبت POSTات الخادم عبر HTTP وأرصدة الخادم بعد التسلسل؛ لم يُتحقق من اكتمال مزامنة delta محلياً للمرتجع/الإلغاء. لم تُشغّل الشاشة/الواجهة أو أجهزة حقيقية.
- لم يُلمس PostgreSQL الخاص بالمالك/5432 ولا الحاويتان المحظورتان. هذه الجولة لم تنشئ حاوية PG؛ بيانات `audit-pg-w4` أعلاه تخص تشغيلات سابقة موثقة.
