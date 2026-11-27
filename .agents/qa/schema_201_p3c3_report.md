# تقرير schema 201 — P3-ج3 (قرارا المالك 2026-11-26)

## ما نُفِّذ
1. **التحويل الكلي يشترط الاعتماد**: `convertSOToInvoice` في `lib/data/database/daos/sales_orders_dao.dart:~285` صار `convertSalesOrderToInvoice(orderId, requireApproved: true)`. الرفض بالرسالة القائمة نفسها في الجزئي («لا يُحوَّل إلا طلب بيع معتمد (الحالة «…»)») بلا رسالة جديدة. الباقي كما هو: المفوتر كلياً يعيد فاتورته (الفحص يسبق التحقق من الاعتماد)، والملغى مرفوض، والمعتمد جزئياً يحوّل المتبقي فقط. المسار HTTP لم يُمسّ (كان `requireApproved: true`).
2. **الشاشة القديمة** `lib/presentation/screens/sales_orders_screen.dart`:
   - زر «تحويل إلى فاتورة» للمعتمد فقط: `salesOrderCanConvert` في `lib/domain/models/sales_order_flow.dart` صارت `confirmed` فقط (حُدِّث تعليق الملف).
   - في معالج `'convert'` حارس: غير المعتمد ⇒ رسالة «اعتمد الطلب أولاً» ثم رجوع. منطق الاعتماد (`confirm`/`sales_orders_approve`) لم يُمسّ.
   - `_getStatusInfo` استُخرجت إلى `lib/presentation/screens/sales_orders_status_ui.dart` (ملف جديد، <30KB). حجم الشاشة 34040 ← 33980 بايت (LF)، السقف 34205 لم يُرفع.
   - الواجهة المجرَّدة `ISalesOrdersRepository` احتفظت بـ`convertSOToInvoice` وأُضيف إليها `watchSalesOrderIdsWithInvoicedQty()` (تنفيذ في `DriftSalesOrdersRepository` وDAO بـ`customSelect` للقراءة فقط، بلا توليد).
3. **تسمية العرض**: دالة نقية واحدة `salesOrderDisplayStatus(status, hasInvoicedQty)` في `lib/domain/models/sales_order_display_status.dart` (ملف جديد، بلا تبعيات سوى `sales_order_flow`) مع `salesOrderDisplayStatusLabelAr`. تستعملها: `SalesOrderDraft.displayStatus` ← `_statusText()` في `sales_order_form_picpos.dart:~328` (cancelled+مفوتر ⇒ «مفوتر جزئياً»)، وشارة القائمة القديمة `salesOrderStatusInfo`. لا تغيير في `status` المخزَّن ولا الانتقالات.
4. **en.json**: أُضيف يدوياً في آخر الملف مفتاحان: «مفوتر جزئياً» و«اعتمد الطلب أولاً» (JSON صالح).
5. **قرار فلتر «ملغي»**: الفلتر يعتمد `status='cancelled'` المخزَّن، فالطلب المفوتر جزئياً (ملغى الباقي) يظهر تحته أصلاً دون أي تغيير، وبشارته الجديدة «مفوتر جزئياً»؛ فلم أعدّل الفلتر. اللون/الأيقونة: أخضر + `checkCircle` كشارة «محوَّل جزئياً» (= نمط المؤكد في الشاشة القديمة؛ في النموذج النقي الشارة نصية موحَّدة اللون أصلاً).
6. لا توجد قائمة طلبات PicPos مستقلة ولا طباعة/تصدير للحالة؛ النموذج النقي غير مربوط بالتنقل بعد. المواضع المعدَّلة هي كل ما وُجد.

## الاختبارات المحدَّثة (فشلت أولاً بسبب الرفض الجديد ثم نجحت)
قبل التعديل، مع الـDAO الجديد، فشلت: sales_order_status_host (1)، defects_batch2 (1)، recipe_return_leftovers (1)، qa_sales_order_flow (3)، sales_order_reservation_convert (1).
- `test/integration/sales_order_status_host_test.dart`: أُضيف اعتماد قبل التحويل في تجهيز «انتقال غير مسموح من مفوتر».
- `test/qa_e2e/defects_batch2_regression_test.dart`: اعتماد قبل تحويل بلا عميل (كي يختبر سبب العميل لا الاعتماد).
- `test/qa_e2e/recipe_return_leftovers_test.dart`: اعتماد قبل التحويل (الاستدعاء الثاني بعد الفاتورة يعيدها كما كان).
- `test/scenarios/qa_sales_order_flow_test.dart`: اعتماد في تجهيز التحويل المكرر وفي «مفوتر لا يُلغى»؛ `salesOrderCanConvert('draft')` صار `false` (+`sent`)؛ اختبار «تحويل بضغطة من مسودة» اختبر السلوك القديم الملغى فحُوِّل إلى «يُرفض بلا أثر وبعد الاعتماد يُحوَّل» (حذف: لا؛ تحويل بدليل قرار المالك).
- `test/scenarios/sales_order_reservation_convert_test.dart`: (10) «تحويل مسودة» اختبر السلوك القديم ⇒ صار «يُرفض بلا أثر، وبعد اعتمادها لا يتأثر بطلب آخر».
- `test/widget/sales_orders_screen_cancel_reason_test.dart`: أُضيف override للدالة الجديدة في المستودع الوهمي (وإلا تفشل noSuchMethod).
- لم تحتج تعديلاً (تعتمد/تستعمل الجزئي أصلاً، وأُثبت نجاحها قبل وبعد): `sales_order_partial_convert_test` (3)، `sales_conversion_routes_test` (1 ← أُضيف 008 للمسار HTTP)، `sales_order_cancel_reason_chain_test` (1).

## الاختبارات الجديدة
- `test/scenarios/sales_order_full_convert_requires_approval_test.dart` (6): مسودة ومرسَل ⇒ رفض بالرسالة بلا فاتورة/قيد/حركة/خصم؛ الرسالة مطابقة لرسالة الجزئي؛ بعد الاعتماد ينجح (6.000 من 10.000 ← 4.000)؛ التكرار يعيد الفاتورة؛ الملغى مرفوض؛ الكلي بعد جزئي 3 ⇒ 7.000 فقط. **أُثبت فشلها أولاً**: بإعادة `requireApproved:false` مؤقتاً فشلت 4 (+2 نجحت) ثم أُعيد الإصلاح.
- `test/unit/sales_conversion_routes_test.dart` 008: `POST /api/sales-orders/<id>/convert` مسودة ⇒ غير 200 بلا فاتورة، معتمد ⇒ 200 `delivered`.
- `test/unit/sales_order_display_status_test.dart` (5): الدالة النقية وزر التحويل ومشتقة المسودة.
- `test/widget/sales_order_display_status_widget_test.dart` (5): النموذج (ملغى مفوتر جزئياً/بلا مفوتر)، القائمة القديمة تحت فلتر «ملغي» على قاعدة حقيقية، وزر التحويل للمعتمد لا للمسودة.
- الاختبارات الجديدة الخاصة بالدالة/الويدجت كانت ستفشل بالترجمة قبل الإصلاح (الدالة غير موجودة).

## اللقطات (1366) — D:\qa\screens\p3c3\
- `D:\qa\screens\p3c3\order_cancelled_partially_invoiced_form_1366.png` (ملغى مفوتر جزئياً: «مفوتر جزئياً»)
- `D:\qa\screens\p3c3\order_cancelled_no_invoice_form_1366.png` (ملغى بلا مفوتر: «ملغى»)
- `D:\qa\screens\p3c3\old_orders_list_cancelled_filter_1366.png` (القائمة القديمة تحت فلتر «ملغي» بالحالتين). (مربعات الخط في شريط العنوان من خطوط الاختبار، لا من التعديل.)

## نتائج البوابات (run_full_gate، كل ملف على حدة، sqlite3.dll محذوف قبل كل تشغيل)
- `-Brand picpos`: `test/structural` كاملاً +956 نجح؛ و56 ملفاً (الثمانية المطلوبة + الجديدة + sales_order*/quotation*/delivery_note*/sales_invoice*/cogs/stock_adjustment/consistency_invariants (+52)/bookings_retired (+22)/nav*/sidebar*/*groups*) كلها نجحت بلا فشل (pg_modifier_groups تخطّى نفسه: 1 skipped، ومثله accounting_groups_layout 2 skipped).
- `-Brand default`: نفس القائمة (57 تشغيلاً بما فيها structural) كلها نجحت.
- `tool/pg/run_http_e2e.ps1`: EXIT=0، `+64 All tests passed` (log: D:\qa\logs\http_e2e_20261127_010627.log).
- `flutter analyze lib`: 3 info قديمة لا تخص ملفاتي، بلا أخطاء. `dart analyze test`: بلا أخطاء (تحذيرات/معلومات قديمة؛ أزلتُ الاستيرادات غير المستعملة من ملفيَّ الجديدين).

## ما لم يتحقق / ملاحظات
- لم أشغّل الجولة الكاملة test/ (مهمتك).
- ملفات الاختبار الأخرى التي قد تستدعي `convertSOToInvoice` عبر مسارات غير نصية (مثلاً خدمات) لا أضمنها خارج ما شُغِّل.
- لم أعد `flutter analyze lib` بعد آخر تعديل لأنه لم يعد هناك تعديل في lib بعده (التحليل جرى بعد آخر تعديل في lib).
- حالة `'deliver'` في معالج الشاشة القديمة شيفرة ميتة (لا عنصر قائمة يرسلها) وتبقى تستدعي التحويل الكلي المعتمِد؛ لم أحذفها (خارج النطاق).
- تعديل `sales_orders_screen.dart` أعاد كتابة الملف بنهايات CRLF كما كان؛ إعادة المسافات البادئة للكتلة المغلَّفة يدوياً دون dart format.
- لم أسجّل عيباً جديداً في defects_register (لم أجد عيباً؛ آخر رقم DEFECT-126 كما هو).
- لا commit ولا push.
