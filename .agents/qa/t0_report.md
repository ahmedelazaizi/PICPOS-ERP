# د-0: العقد وحزمة الأسطول (الطاولات على الشبكة)

الفرع `lane/t0`، بلا commit. التصميم المرجعي `D:\qa\restaurant_net\design.md`.

## ما بُني

| الملف | المحتوى |
|---|---|
| `lib/services/tables_net/table_wire.dart` | المدخل الوحيد: رأسٌ بالقواعد وحسم الافتراضات، `tables_host_v1`، الترويسة، حقل `tablePaymentGids`، `paymentGid`، `TableOp` (المسار والفعل والصلاحية ومسار الهاتف) |
| `table_wire_errors.dart` | `TableErrorCode` برسائل `tr()`، و`TableApiException` |
| `table_wire_commands.dart` | 19 عملية كاتبة، و`TableCommand.parse` و`fingerprint` |
| `table_wire_results.dart` | اللقطة الحية ونتائج الطاولة والدفع والمطبخ |
| `table_apis.dart` | `TableCommandsApi` و`TablePaymentApi` و`TableKitchenApi`، وخطّاف الفاتورة `TableSaleLink`، و`TableHostServices`، وفتحة طابعة الاختبار |
| `test/support/fleet_harness.dart` | `TableFleet`: رئيسي SQLite أو PG، وفرعيان مثبَّتان بمسار الإنتاج، وهاتف `pos`، و`dropRequest`/`dropResponse`، وبذرة مطعم، وفاحص ثوابت §5 |
| `test/support/fleet_harness_smoke_test.dart` | اختبار الدخان على المحركين |
| `test/support/table_net_assumptions_test.dart` | تثبيت الافتراضات الثلاثة وسلوك «حجز معلّق واحد» |
| `test/unit/table_wire_test.dart` | ذهاب وإياب تسلسل الأوامر والنتائج والأخطاء |

وسّعتُ الهيكل القائم ولم أنسخه: `Fleet.startMain` صار يقبل `mainDb` و`outerShim`، و`PgLanHost implements LanHost`. وأضفت 21 ترجمة إلى `assets/i18n/en.json`.

ملفات ملفوفة (PG) تُسقط مخطط القاعدة نفسها، فتُشغَّل بـ`-j 1`.

## حسم الافتراضات

1. **مزوّد الخدمة:** `tableSessionServiceProvider` (`lib/data/providers/providers.dart:185`)، ومنه يأخذ المنسّق. تبديله **لا يغطي كل الكتابة**: `tableKitchenDispatchProvider` و`restaurantRepositoryProvider` و`kitchenRepositoryProvider` تكتب مباشرة.
2. **`global_id`:** افتراض التصميم خاطئ على المحركين. لا مشغّل SQLite ولا PG يختمه، ولا يمرّره أي مسار إدراج؛ فصفوف الجداول الستة تولد `NULL`. المشغّلان يختمان `last_modified_at` فقط.
3. **`saleType='table'`:** يصل من التحصيل الكامل. **لا يصل** من التقسيم: `split_table_dialog.dart` و`split_bill_persons_dialog.dart` لا يمرّرانه (بالقراءة).

## تعديلات لازمة على خطة §4

1. **`global_id` (قبل أي دفعة تعتمد على السلك):** د-1 يولّده عند الإدراج في `tables_dao.dart` و`table_session_service.dart` (ومنه `paymentGid` في `_reserve`)، ويملأ القائم الفارغ (NULL فقط) عند إقلاع الرئيسي. **`data/database/daos/kitchen_dao.dart` بلا مالك**: يُضاف إلى د-1 أو د-3. بعدها تُقلب توقعات البند 2 في `table_net_assumptions_test.dart` (ملكيتها لـد-1).
2. **ملفات بلا مالك تكتب على الفرعي:** `presentation/pos/providers/pos_controller.dart` (‏`createTableOrder`)، و`presentation/screens/tables/widgets/table_order_panel.dart` (‏`updateTableStatus`): تُضاف إلى د-8. ومسارا «الخروج بسلة فارغة» و«مسح الطاولة» في `table_pos_operations.dart` صار لهما أمر `discardEmptyOrder`.
3. **التقسيم:** تُضاف `split_table_dialog.dart` و`split_table_dialog_widgets.dart` و`split_bill_persons_dialog.dart` إلى د-7 لتمرير `saleType: 'table'` والحجز دفعةً واحدة.
4. **حجز متعدد:** `_reserve` يرفض حجزاً معلّقاً ثانياً، و`SplitSettlementRunner._runSingleInvoice` يحجز كل الحصص قبل الفاتورة. لذلك `reserve` في العقد يقبل قائمة حصص ذرّياً، وعلى د-2 تنفيذ الإدراج المجمَّع. وهو عيب قائم على الرئيسي اليوم أيضاً (انظر «نتيجة المسبار»).
5. **`tablePaymentGids` قائمة** بدل `tablePaymentGid` المفرد في §1.6، فتُثبَّت كل الحصص داخل معاملة الفاتورة. `confirm` باقٍ للاستئناف.
6. **إضافتان لم يذكرهما التصميم:** `base` في أمر السلة يمنع سلةً قديمةً من حذف ما أضافه جهاز آخر (`table_order_changed`)، و`discardEmptyOrder`.
7. **ثابت §5-1:** «عدد فواتير `table` = عدد الدفعات `settled`» لا يصح في التقسيم بالتساوي (فاتورة وعدة دفعات). الفاحص يقارن الربط والمجاميع.
8. **ربط المضيف:** د-4 يقبل `TableHostServices` (بدائل في اختباره)، وسطر بناء الخدمات الحقيقية يُضاف عند الدمج (د-12) بعد د-1 ود-2 ود-3.

## الملفات المتداخلة

- `assets/i18n/en.json`: كل دفعة تضيف نصوصاً ستمسّه؛ التعارض إضافة أسطر في آخر الملف.
- `test/helpers/fleet_harness.dart` و`pg_lan_host_harness.dart`: تعديلي إضافي فقط؛ من يعدّلهما غيري يدمج معه.
- `sales_transaction_orchestrator.dart` و`api_sales_handler.dart` و`delta_pull_service.dart`: كما نبّه التصميم.

## ملاحظة خارج النطاق

مصمّم المخطط (floor plan) على الفرعي يكتب `restaurant_tables` محلياً. التصميم لا يغطيه.

## خطأ مني في الشجرة الرئيسية

أول `apply_patch` بمسارات نسبية كتب في `D:\PICPOS-ERP\test\helpers\` (الملفين أعلاه). عكستُ أسطري بـ`git apply -R`. محتوى الملفين يطابق `HEAD`. بقي فرق واحد: `pg_lan_host_harness.dart` كان فيه 24 سطراً بنهاية LF وصار كله CRLF، فيظهر `M` في `git status` بلا فرق محتوى. لم ألمسه بعدها.

## التحقق

| الفحص | النتيجة |
|---|---|
| `dart analyze lib` | exit 0، ‏10 ملاحظات `info` خارج ملفاتي |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` (بعد `-Fix` لنهايات أسطر ملفي الحزمة) |
| `test/unit/table_wire_test.dart` | ‏4/4 ناجحة |
| `test/structural` | ‏1251 ناجحة، 6 متخطاة، 2 فاشلتان في `import_purchase_keeps_its_rate_test` (علامة مصدر في شيفرة المشتريات، لم ألمسها) |
| اختبارا `test/support` | **لم ينجحا في آخر تشغيل مرصود**: ‏4 فشل في الدخان (المحركين) و1 في الافتراض 3. أسبابها في الحزمة، وأُصلحت، **ولم يُعَد تشغيلها** |

أسباب الفشل الخمسة وإصلاحها: النسخة الفرعية بلا طاولات بعد التثبيت (أضيف `deltaPull`)؛ بيع بضريبة صفر رُفض 403 (أصناف البذرة معفاة)؛ قراءة `faults.log.last` لطلب خلفي (تُقرأ طلبات `/api/sales`)؛ البيع النقدي يطلب وردية (`cashOutsideDrawer`). `dart analyze test/support` نظيف بعدها.

الناجح في ذلك التشغيل: `/api/health` من الفرعيين والهاتف على SQLite وعلى PG، والافتراضان 1 و2 (SQLite وPG)، وسلوك الحجز المعلق. **إسقاط الطلب والرد لم يثبته تشغيل بعد، ووصول `saleType` لم يثبته اختبار بعد (بالقراءة فقط).**

للإعادة (بقاعدة `picpos_qa_conam_t0`): `powershell -NoProfile -File D:\qa\logs\t0_run.ps1 test/support/fleet_harness_smoke_test.dart test/support/table_net_assumptions_test.dart` ويكتب `D:\qa\logs\t0_test.log`.

### نتيجة المسبار (مؤقت، حُذف)

التقسيم بالتساوي على حصتين بالخدمة الحقيقية: `status=aborted posted=0`، «حصّةُ ضيف 2 رُفضت قبل الترحيل: على هذا الطلب حجزٌ معلّقٌ». أي أن التقسيم بالتساوي لأكثر من حصة لا يُحصَّل اليوم على الرئيسي ولا على المستقل. لم أصلحه.