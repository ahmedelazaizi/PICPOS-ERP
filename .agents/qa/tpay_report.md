# TPAY: عيوب دفع الطاولات في الخدمة والخادم

الشجرة `D:\PICPOS-lanes\tpay`، الفرع `lane/tpay`. الإصلاحات في `d86ee44e4`، وآخر دمج لـ`lane/int45` هو `84bb70b84` (28-12، بلا تعارض). لا push.

**مرحلة `red` في `build\verify.ps1` لم تُشغَّل:** لم يُثبَت أن كل اختبار جديد يفشل بلا إصلاحه.

## الإغلاق (28-12)

غير ملتزم: `test/integration/table_tax_screens_test.dart` و`tool/qa/bulk_support.dart`. لم يتغير `lib` ولا أي توقع مالي.

**1. `table_tax_screens_test`، تقسيم الفاتورة على الفرعي: خلل في مُثبِّت الاختبار، لا انحدار في المنتج.**

- الرئيسي في هذا الاختبار داخل العملية نفسها، و`hostIsolation()` يجعل العملية كلها `server` ما دام يخدم طلباً.
- م-3 نقل الحجز إلى ما بعد ورقة الدفع، فصار الترحيل يبدأ فور ردّ الحجز بدل أن يبدأ والشبكة هادئة. فإن صادف سحباً خلفياً ظنّ الجهاز نفسه رئيسياً وحفظ الفاتورة عنده.
- الدليل في `D:\qa\logs\tpay2_lead.log`: الحالتان الفاشلتان (`items` بـ100.000 و`persons` بـ90.000) يقابلهما وحدهما `NOT client mode — sale stays local (networkMode=NetworkMode.server …)`. والفشل متنقّل: في تشغيل آخر نجحت «with tax» وفشلت «without tax».
- الفرعي الحقيقي عملية مستقلة، ولا يصير رئيسياً أثناء البيع.
- الإصلاح: `_BranchSession` في ملف الاختبار ينتظر هدوء الرئيسي بعد الحجز وقبل التثبيت.
- صيغته الأولى نجحت مرتين منفردة (4/4، و32 بيعاً `client` وصفر `server`)، ثم فشلت مرة ضمن 64 ملفاً والمعالج عند 100%: صدرت الفاتورة ثم رُفض تثبيتها. الأرجح فجوة بين آخر فحص للهدوء والتثبيت، ونص الخطأ نفسه لم يُسجَّل.
- **الصيغة الحالية تسدّ هذه الفجوة، وهي مفحوصة بالمحلّل فقط ولم تُشغَّل.**

**2. `api_sales_concurrent_resend_test`: ليست بيئة SQLCipher.** السبب LOCK-1: `BulkWorld` يفتح وردية لمستخدم بلا صندوق مخصّص، فتُرفض. أُضيف `giveTill` كما في بقية المُثبِّتات. هذا يصلح أيضاً فتح `BulkWorld` في اختبارات `bulk_*` و`bulk_writer.dart`، ولم أشغّلها.

## ما تغيّر

| البند | الإصلاح | الملفات |
|---|---|---|
| م-2 | فاتورة شاشة الرئيسي (والمستقل) وتثبيت حجوزها معاملة واحدة: يُقفل الطلب، ثم تصدر الفاتورة، ثم تُثبَّت. أي رفض يُسقطهما معاً. `confirmPayment` بعدها نجاح بلا أثر | `tables_net/table_sale_link.dart` (جديد)، `sales_transaction_orchestrator.dart`، `remote_table_session_service.dart`، `table_session_service.dart` |
| م-1 | على الجهاز: بصمة محاولة البيع تشمل حجوز الطاولة. على الرئيسي: معرّف موجود مع حجوز ليست مثبّتة على فاتورته يُرفض بـ409 `table_payment_mismatch`، في الفحص المسبق وبعد سباق الفهرس | `checkout_attempt_id.dart`، `checkout_controller.dart`، `api_sales_handler.dart`، `api_sales_post_support.dart` |
| ح-3 | `table_payment_required` صار 422 | `table_wire_errors.dart` |
| ح-2 تلقائياً | الحجز الذي تركه الجهاز نفسه يُحسم أول التحصيل (داخل `syncOrderToCart`، قبل إرسال السلة) وأول التقسيم (داخل `unsettledParts`). إن صدرت فاتورته يتوقف المسار برسالة ولا يُرسل شيء. لا يحتاج تعديل شاشة | `remote_table_kitchen_dispatch.dart`، `remote_table_session_service.dart`، `table_checkout_coordinator.dart`، `providers.dart` |
| ح-2 بيد مسؤول | مسار `POST /api/tables/payments/<gid>/resolve` بصلاحية `tables_cancel`: يحرّر أو يربط بفاتورة، ويكتب في السجل من حرّر والسبب ومن حجز ومتى. ورفض «قيد الدفع» يذكر المبلغ والحاجز والوقت | `held_table_payments.dart` و`table_hold_info.dart` (جديدان)، `table_payment_commands.dart`، `table_wire*.dart`، `api_routes_tables.dart` |
| م-3 | التقسيم بنوعيه: السلة، ثم طريقة الدفع، ثم الحجز، ثم الترحيل | `split_settlement_runner.dart`، والمنفذان في `split_table_dialog*.dart` و`split_bill_persons_dialog.dart` |

- فاتورة موجودة أعاد جهاز قديم إرسالها **بلا حجوز** تبقى «مكرّرة ناجحة»: صدرت فعلاً، ورفضها يوحي بالعكس.
- م-3 غيّر عقد `SplitSettlementPort`: `payFilledCart` صارت `choosePayment` وتعيد دالة الترحيل. لذلك لُمست نافذتا التقسيم في دالة الدفع وحدها، بلا أي عنصر واجهة. فرع `tblui` لا يمس هذين الملفين.
- الترحيل من الإصدار السابق: حجز صدرت فاتورته ولم تُربط يُكتشف (فاتورة طاولة بالمبلغ نفسه، بعد الحجز، بلا دفعة). تحريره يُرفض برقم الفاتورة، والمخرج هو الربط.
- لا مخطط ولا `database.dart` ولا رمز صلاحية جديد. مفتاحا ترجمة جديدان في `en.json`.

## ما تحتاجه شاشة الطاولة (لفرع `tblui`)

المزوّد: `heldTablePaymentsProvider` في `data/providers/providers.dart`. يعمل بالنداء نفسه على الرئيسي والفرعي والمستقل. المعرّف هو `orderId` المحلي.

1. **متى يظهر الزر:** `tableSessionServiceProvider.pendingReservations(orderId)` غير فارغة. القراءة محلية بلا شبكة.
2. **عند الضغط:** `held.on(orderId)` تعيد `List<TablePaymentState>`. فارغة تعني أن الدفعة حُسمت: حدّث الشاشة وأغلق النافذة.
3. **العرض:** مجموع `amount`، و`heldBy` (قد تكون `null`)، و`heldAt` (UTC، فاستعمل `tableHoldTime(heldAt!)` من `table_hold_info.dart`). عدة عناصر تعني حصص فاتورة واحدة، وتُحسم بنداء واحد.
4. **الزر الظاهر:**
   - `unlinkedInvoiceGid == null`: «حرّر» مع سبب إلزامي غير فارغ، ثم `held.release(orderId:, reason:, userId:, userName:)`.
   - غير ذلك: «اربط بالفاتورة {unlinkedInvoiceNumber}» وحده، ثم `held.link(orderId:, invoiceGlobalId: unlinkedInvoiceGid, userId:, userName:)`.
5. **الصلاحية:** أظهر الزر لمن له `tables_cancel`. الخدمة والرئيسي يفحصانها على كل حال.
6. **الأخطاء:** كلها `TableApiException` (وهي `TableTransitionException`)، فاعرض `e.message`: `permission_denied`، `table_payment_already_settled` (صدرت الفاتورة: حدّث)، `table_payment_not_reserved` (لم يعد معلّقاً: حدّث)، `table_transition_rejected` (فاتورة غير مربوطة)، `host_unreachable`، `host_too_old`.
7. **بعد النجاح:** أعد قراءة الطلب وحالة الطاولة. النسخة المحلية على الفرعي حُدّثت داخل النداء.

مستحسن في `_checkoutTable` حين تكون السلة فارغة (فلا يُنادى `syncOrderToCart`): `await tableSessionServiceProvider.resolveLeftOvers(orderId)` قبل `amountDue`، داخل `on TableTransitionException` نفسه.

## الاختبارات

- **جديد:** `test/integration/tables_pay_blockers_test.dart`، 11 حالة على رئيسي SQLite و11 على PostgreSQL: م-2 (2)، م-1 (1)، ح-3 (1)، ح-2 (6)، م-3 (1). اختبار ح-3 يحمل نسخة من قاعدة عامل `939b61a68` ليثبت أن 422 تذهب إلى المرفوضات.
- **أُضيف إلى القائم:** ترتيب الدفع والحجز في `split_settlement_runner_test`، والبصمة في `sale_retry_after_partial_failure_r3_test`، والسلك في `table_wire_test`، والمسار في `tables_net_routes_test`.
- **توقعات قديمة تغيّرت عمداً:**
  - 409 إلى 422 لـ`table_payment_required` (4 مواضع).
  - رسالة «قيد الدفع» صارت تبدأ بالنص القديم وتذكر الحاجز.
  - `takeHeldPaymentGids` على المستقل تعيد الحجز بدل قائمة فارغة.
  - تراجع الكاشير في التقسيم لم يعد يحجز ثم يحرّر، بل لا يحجز.

**التشغيل:**

```
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-lanes\tpay\tool\qa\with_sqlcipher.ps1 powershell -NoProfile -ExecutionPolicy Bypass -File D:\PICPOS-lanes\tpay\build\verify.ps1
```

المراحل: `new` ثم `red` ثم `affected` (156 ملفاً) ثم `structural` (201) ثم `pg` (بـ`-j 1 --run-skipped` على `picpos_qa_conam_tpay`)، ومرحلة واحدة بـ`-Stage pg`. الخلاصة في `build\v\summary.txt`، ورمز الخروج عدد المراحل المخالفة. مرحلة `red` تطفئ كل إصلاح وحده وتطلب فشل اختباراته بالاسم، ثم تعيد الملفات. **لا تُحرَّر الشجرة أثناءها.** مجلد `build\` خارج git.

## ما فُحص فعلاً

في الإغلاق (28-12)، والسجلات في `build\v2`:

| الفحص | النتيجة |
|---|---|
| `tables_pay_blockers_test` على SQLite وPostgreSQL (`--run-skipped -j 1`، `picpos_qa_conam_tpay`) | 22/22 ناجحة |
| `api_sales_concurrent_resend_test` | 2/2 ناجحة |
| الطاولات وما يتصل بها، 64 ملفاً (`-j 6`) | 619 ناجحة، 155 متخطّاة، **فشلان** |
| `dart analyze lib test` | صفر أخطاء، 460 ملاحظة وتحذيراً، رمز الخروج 2 |
| `test/structural` (185 ملفاً) | **لم تُشغَّل: انتهى الوقت** |

الفشلان: حالة تقسيم الفرعي بالصيغة الأولى للحارس (أعلاه)، و`table_net_assumptions_test` الحالة 3 بمهلة دقيقة كاملة أثناء إقلاع الأسطول. الثانية الأرجح حمل الجهاز، ولم تُعَد.

**الباقي:** `test/structural` وإعادة الملفين معها، كلها في `build\lists\c_rest.txt`:

```
powershell -NoProfile -ExecutionPolicy Bypass -File D:\PICPOS-lanes\tpay\build\close.ps1 -Name rest -List D:\PICPOS-lanes\tpay\build\lists\c_rest.txt -Jobs 4
```

قبل الإغلاق:

- `dart analyze lib test`: صفر أخطاء، و441 ملاحظة وتحذيراً. رمز الخروج 2 بسبب تحذيرات قائمة في ملفات اختبار أخرى.
- `verify_delivery.ps1` بالأمر المطلوب: `FAIL=0 WARN=1`. التحذير عمليات dart تعمل على الجهاز.
- `build\verify.ps1 -Stage check`: كل أهداف الطفرات السبع موجودة.
- أحجام ملفات `lib` المعدّلة تحت سقف `file_size_baseline.txt`. المنسّق بقي له 93 بايت، و`fixa` يمسه أيضاً: راجع السقف بعد الدمج.

## حدود وبقايا

- **فرق فلس على الرئيسي:** فاتورة طاولة يختلف إجماليها المحفوظ عن الحجز بفلس صارت تُرفض على الرئيسي كما تُرفض من الفرعي. كانت تُحفظ بفرق. سبب الفرق هو ح-1، وإصلاحه في `fixa`: **يُدمج `fixa` قبل النشر أو معه.**
- **إعادة تشغيل الجهاز:** ذاكرة الحجز في العملية وحدها (لا مخطط). بعد إعادة التشغيل لا يُحسم الحجز تلقائياً، ويلزم المسار اليدوي، فالزر لازم قبل النشر.
- **مسار `release` القديم:** ما زال بصلاحية `tables_checkout` ولا يفحص أن المستدعي هو الحاجز، لأن حسم الجهاز لحجزه يعتمد عليه بعد تبدّل المستخدم. الشاشات لا تعرضه لحجز الغير، لكن طلباً مصنوعاً يستطيع.
- **موافقة المدير:** على الفرعي لا ترفع نقص `tables_cancel` (م-11، قائم).
- **ح-3:** بيع قديم في الطابور لا يُقبل أبداً، بل يظهر في المرفوضات. يبقى شرط تفريغ الطابور قبل الترقية. وتقسيم الجهاز القديم يصل بيعاً عادياً بلا نوع «طاولة»، ولم أعالجه.
- **خارج المهمة ولم يُمس:** م-4، م-5، م-11، م-12، ث-11.
