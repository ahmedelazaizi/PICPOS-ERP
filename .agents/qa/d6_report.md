# د-6 ود-7: خدمات الفرعي البعيدة ومسار الدفع على الفرعي

الفرع `lane/d6`، الأساس `35b4a2f71`، بلا commit. بدء العمل 02:25.

## ما بُني

| الملف (`lib/services/tables_net/` ما لم يُذكر) | المحتوى |
|---|---|
| `remote_table_apis.dart` | واجهات العقد الثلاث عبر `ServerProxy`، و`resendUntilAnswered`: إعادة الأمر نفسه بمفتاحه (3 محاولات) |
| `branch_table_gateway.dart` | المعرّف المحلي ← العام، والإرسال ثم تحديث النسخة، و`isBranch` |
| `remote_table_session_service.dart` | خدمة الطاولات والدفع على الفرعي |
| `remote_restaurant_repository.dart`، `remote_kitchen_repository.dart` | المستودعان |
| `remote_table_kitchen_dispatch.dart` | `submitCart` و`reprint` و`cartLoaded` لكل جهاز |
| `table_replica_sync.dart` | سحب الجداول الستة ثم التشذيب، وتشذيب بعد أي سحب يجلب `table_orders` |
| `table_sale_outcome.dart` | مصير فاتورة ضاع ردها |
| `host_tables_feature.dart` | فحص `tables_host_v1` قبل كل أمر |
| `table_host_broadcast.dart` | بث ما تكتبه واجهة الرئيسي في الجداول الستة |
| `lib/services/server_proxy/server_proxy_tables.dart` | طلب واحد خام |

المعدَّل: ملفا المزوّدات، و`sale_server_verdict.dart` (اختيار طريق البيع)، و`sales_transaction_orchestrator.dart` (سطر واحد)، و`cwi_trading_sales.dart` (`submitTableSale`)، و`checkout_controller.dart` و`SaleRequest` (`tablePaymentGids`)، و`table_checkout_coordinator.dart`، و`split_settlement_runner.dart`، و`delta_pull_reconcile.dart`، و`api_rate_limiter.dart`، و`pos_controller.dart` (سطرا `cartLoaded`)، و`en.json` (6 نصوص).

**لمستُ شاشتي التقسيم** بما نصت عليه المهمة: `saleType: 'table'`، ونوع الاستثناء عند رفض البيع ليُحرَّر الحجز. لا شاشة طاولات غيرهما.

## كيف يعمل

1. **نقطة التبديل** داخل الخدمة عند كل نداء، لا عند بناء المزوّد: الوضع يتبدّل والتطبيق يعمل، ومزوّد بُني قبل ربط الجهاز كان سيبقى يكتب محلياً. الرئيسي والمستقل على كودهما السابق (`super`).
2. **قبل كل أمر** يُسأل `/api/health`. فشله يعني يقيناً أن الأمر لم يُرسل، فتصح رسالة «لم يُحفظ شيء». وما ضاع رده بعد الإرسال يُعاد بمفتاحه، وإلا فالرسالة «لم يتأكد التنفيذ».
3. **الدفع:** يحجز كل الحصص، ثم فاتورة بـ`tablePaymentGids` متصلة فقط. إن ضاع الرد يستعلم عن الدفعة: مثبَّتة ⇒ البيع ناجح؛ معلّقة ⇒ تُحرَّر، فلا تصدر الفاتورة ولو وصل الطلب متأخراً؛ تعذّر السؤال ⇒ «لا تحصّل مرة ثانية»، والمحاولة التالية على الطلب تستعلم أولاً وترفض إن صدرت الفاتورة.
4. **قبل الفاتورة** يُقارن إجمالي الطلب ومدفوعه على الرئيسي بما يعرضه الجهاز. إن اختلفا يُحرَّر الحجز ويُطلب إعادة الفتح، فلا تصدر فاتورة ناقصة.
5. مهلة أمر السلة وإعادة الطباعة 30 ث، وما زاد يُعاد بالمفتاح نفسه.

## عيوب قائمة أُصلحت في الطريق

- **دفعة مثبَّتة لا تصل الفرعي الذي أصدرها:** كانت تُسحب برقم فاتورة الرئيسي، والفاتورة محفوظة على الجهاز برقم آخر.
- **طلب فتحه مستخدم لا يعرفه الفرع** كان يسقط عند السحب، فتختفي الطاولة. يصل الآن بلا اسم النادل.
- **التقسيم على الرئيسي أيضاً:** رفض البيع أو غياب الوردية كان يترك الحجوز معلّقة. تُحرَّر الآن. وأي خطأ مجهول يُبقيها كما قرر د-1.

## ما يلزم د-8 بالضبط

| الموضع | المطلوب |
|---|---|
| `table_pos_kitchen_send.dart` | استبدال جسم `_sendToKitchen` بـ`ref.read(tableKitchenDispatchProvider).submitCart(orderId, lines, sendToKitchen: true, orderType, orderNote, userId, userName)`. `allPrinted == false` ⇒ تحذير وزر `reprint(ticket.workOrderGid, …)`. **حتى ذلك يُرفض الإرسال من الفرعي برسالة ولا يُحفظ شيء** |
| `table_pos_operations.dart` | `_handleBack` و`_handleClearTable` و`syncOrderToCart` في `_checkoutTable` بلا `try`: الرفض يصير خطأً غير ملتقط. تُعرض `e.message`، ويُسمح بالخروج |
| `_checkoutTable` | عند `aborted` تُعرض `outcome.message`، وهي «أُلغيت طريقة الدفع» حتى لو رُفض البيع: يُعرض `checkoutControllerProvider.error` إن وُجد، **إلا** إن كانت `outcome.message` هي رسالة `outcomeUnknown`. وعند `reconcileNeeded` بلا `invoiceId` تُعرض `outcome.message` |
| `kitchen_display_screen.dart` | التقاط الخطأ في الحالات الأربع، وإخفاء `markItemReady` على الفرعي (لا أمر له في العقد) |
| `table_sections_crud.dart`، `floor_plan_designer.dart`، `table_order_panel.dart` | إضافة الطاولات وتعديلها وحذفها وموضعها مرفوضة على الفرعي: تُعطَّل الأزرار وتُلتقط الأخطاء |
| شريط الانقطاع | `requireTablesHost()` يرمي `hostUnreachable` أو `hostTooOld` («حدّث الجهاز الرئيسي»). والاستطلاع كل 5 ث: `TableReplicaSync(db).refresh()` لا يرمي |
| حجز معلّق بقي من انهيار | لا زر له في أي شاشة (قائم على الرئيسي أيضاً): `releaseReservation(reservationId: row.id)` يعمل على الجهازين |

كل الأخطاء تحقق `TableTransitionException`، فمواضع الالتقاط القائمة تعرضها كما هي.

## حدود معروفة

- كل أمر من الفرعي نحو 11 طلباً صغيراً: فحص، والأمر، وسحب 7 جداول، وتشذيب. لم أقس زمنه على شبكة حقيقية.
- الأقسام (`table_sections`) ومخطط القاعة بقيا كما كانا على الفرعي.
- طلب محلي مفتوح من قبل الترقية لا يعرفه الرئيسي: لا يُحذف ولا يُعرض، وأوامره تُرفض. يغطيه ق-4.
- المرآة لا تشذّب: مساراتها محجوبة.
- لا أثر محلياً للحجز بعد إغلاق البرنامج أثناء الدفع: يظهر معلّقاً ويحسمه إنسان.

## التحقق

السجلات في `D:\PICPOS-lanes\d6\.dart_tool\d6` (خارج git). قاعدة PostgreSQL: `picpos_qa_conam_d6`.

| الفحص | النتيجة | السجل |
|---|---|---|
| `tables_branch_device_test.dart` على رئيسي SQLite، ومعه المستقل والاختبار البنيوي الجديد | 22 ناجحة | `final_sqlite.log` |
| الملف نفسه على رئيسي PostgreSQL | 15/15 ناجحة | `final_pg.log` |
| `split_settlement_runner_test.dart` (3 حالات جديدة) | ناجح | `green_unit.log` |
| `test/structural` | 1262 ناجحة، 6 متخطاة | `structural.log` |
| الجيران: أسماء فيها table أو sale أو sync أو kitchen أو split وما يشبهها (294 ملفاً) | 2341 ناجحة، 3 فاشلة (أدناه) | `neighbours_1..5.log` |
| `dart analyze lib` | exit 0، 12 ملاحظة `info` خارج ملفاتي | |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` بعد `-Fix` لنهايات الأسطر | |

**الفاشل من الجيران:**

- اختباران في `api_sales_concurrent_resend_test.dart`: «المحرّك المحمَّل ليس SQLCipher». سببه تشغيل عدة `flutter test` داخل غلاف واحد. أُعيد الملف وحده على المحرك العادي فنجح 2/2 (`resend_plain.log`)، ولم يُعد بـSQLCipher.
- `sale_hot_path_query_plan_guard_test.dart`: مسح كامل لـ`sales_invoices` في استعلام الفواتير المفتوحة (`open_remaining`). لم ألمس هذا الاستعلام، **ولم أشغّل الاختبار على الأساس**، فكونه قائماً من قبل استنتاج من القراءة.

**ترتيب التشغيل:** آخر تعديل في `lib` (`table_replica_sync.dart` و`branch_table_gateway.dart`) جاء 03:31، بعد `test/structural` وأثناء أول دفعة جيران. بعده أُعيد `final_*` والاختبار البنيوي الجديد وبقية دفعات الجيران، ولم تُعَد `test/structural` كاملة.

**الأحمر** (SQLite، بإبطال مؤقت في المكان ثم استرداد):

| الإبطال | النتيجة |
|---|---|
| الفرعي يكتب محلياً كما كان (`red_local_writes.log`) | 13 فاشلة، منها «الرئيسي منقطع» |
| الدفاعات مرفوعة: بيع الطاولة يُصفّ، ولا تشذيب ولا إعادة بالمفتاح ولا أساس للسلة ولا فحص للميزة… (`red_no_defences.log`) | 12 فاشلة |

بعض الفشل في الجولة الثانية متسلسل من اختبار سابق (حجز باقٍ أو عطل لم يُستهلك)، ومنه «تراجع الكاشير»، فلا يُعدّ كل سطر دليلاً مستقلاً. و«جهازان في اللحظة نفسها» نجح قبلها وبعدها لأن حارسه على الرئيسي من د-2.

مما تثبته الاختبارات على المحركين: جهازان يحصّلان الطاولة ⇒ فاتورة واحدة (تداخل بكود الجهاز، و15 جولة متزامنة عبر HTTP)؛ الرئيسي منقطع ⇒ 17 أمراً مرفوضاً ولا تغيير في الجداول الستة ولا `sync_outbox` ولا على الرئيسي؛ ضياع الرد بعد الالتزام ⇒ فاتورة واحدة؛ والمستقل يكتب في قاعدته بلا اتصال.

**لم يُختبر:** الشاشات نفسها ومنها حوارا التقسيم بدفع حقيقي (فحص نصي للكود فقط)، و`checkout_controller` بحمولة فرعي (كذلك)، وبث الرئيسي إلى جهاز عبر WebSocket، واستئناف تقسيم ناقص من فرعي. الاختبارات تشغّل الرئيسي والجهاز في عملية واحدة، فكود الجهاز لا يجري فيها أثناء خدمة طلب آخر. **لم يُشغَّل:** الحزمة الكاملة، واختبارات د-1 إلى د-4 على PostgreSQL (أُوقفت لضيق الوقت؛ نصفها على SQLite ضمن الجيران)، و`test/e2e_fleet` و`test/http_e2e`.
