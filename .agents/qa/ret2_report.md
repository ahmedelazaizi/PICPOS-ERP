# ret2 — المرتجع النقدي بفاتورة من شاشة «مرتجع المبيعات» (JOD، ٣ خانات)

الشجرة `D:\PICPOS-lanes\ret2` (`lane/ret2` من `81aaa2d3`). لا commit ولا نشر.

## ما حدث عند المالك فعلاً (دليل: لقطات المالك + سجلّ `picpos_login_log_standalone.txt` + صفوف القاعدة التي أرسلها المنسّق)
1. المرتجع **رُحِّل فعلاً** لحظة 00:04:43 (حركة `SRET-1` + قيد + `partial_return` على `SINV-1`)، لا مسودة فقط. المالك ضغط الزر الأساسي «اعتماد» الذي يحفظ المسودة ثم يرحّلها (`sales_returns_picpos_drafts.dart` `approveReturn`).
2. السجلّ يحمل: `Bad state: Using "ref" when a widget is about to or has been unmounted` من `approveReturn` سطر 202. أي أن الشاشة أُغلقت أثناء الترحيل؛ `processReturn` (`sales_returns_picpos_logic.dart` `if (!mounted) return false;` بعد النجاح) أعاد **false** رغم نجاح الترحيل، فتخطّى `approveReturn` ختم المسودة (`markPosted`)، ثم حاول حذفها بـ`ref` بعد الإغلاق فرمى. النتيجة: المسودة D-1 باقية «مسودة» بجانب مرتجع معتمد ⇒ صفّان لمرتجع واحد (المعتمد يأتي من `getSalesReturnHistoryEntries` شكل أ: الفاتورة الأصل بحالة `partial_return`، لا مستند مرتجع).

## الإجابات
**(1) هل أثّرت المسودة؟** لا. `saveReturnDraft` يكتب `return_drafts` فقط (`return_drafts_schema.dart:57`). اختبار: بعد «حفظ مسودة» لا يتغيّر شيء (حالة الفاتورة، المخزون، الخزنة، القيود، الكشف، المرتجعات صفر، سجلّ المرتجعات خالٍ). شارة «مرتجعة جزئياً» وإجمالي المرتجعات 10.000 في لقطة المالك كانت من **الترحيل** (`getReturnedAmountsForInvoices` يقرأ `safe_transactions` المرجع `sales_return`)، لا من المسودة. سلوك صحيح، لا تعديل.

**(2) ما يُكتب عند الاعتماد (مسار الشاشة = شكل أ):** لا مستند في `sales_invoices` (`sale_type='return'` صفر)؛ الفاتورة الأصل → `partial_return`؛ حركة خزنة واحدة `payment/sales_return` بمبلغ الرد (لا سند صرف ثانٍ)؛ قيد واحد `reference_type='sales_return'` متوازن بتسامح صفر؛ المخزون +1؛ الخزنة −10 مرة واحدة. **الخطأ:** `getPartyStatement` كان يتخطّى هذه الحركة (`category=='sales_return'` في قائمة التخطّي) فلا يظهر المرتجع ولا الرد؛ والمسار مختلف عن `returnRefundEntries` (شكل ب). 

**(3) ٣ خانات:** الحسابات الجديدة تقارن بـ`FinancialUtils.round` (JOD=3) لا بـ0.01؛ اختبار: متبقٍّ 0.010 يبقى «جزئي» لا «مدفوع». **ملاحظة غير مُصلَحة:** `isSettlementDust` / `kSettlementEpsilon = 0.01` (`sale_settlement_kind.dart:30`) يعدّ 0.010 دينار غبارًا (≤0.01) وهو 10 فلوس؛ عامّ ويمسّ مسار البيع (`system_parties_schema.dart:201`، `sales_transaction_orchestrator.dart:790`) فلم أغيّره بلا قرار. كذلك `SalesReturnRefundSplit` يعدّ المرتجع كاملاً عند `>= total − 0.01` (حين يوجد تقريب فقط).

## الإصلاحات (أضيق تغيير)
- `system_parties_schema.dart` (+`screenReturnRefundEntries`) و`party_transactions_dao.dart`: حركة `payment/sales_return` تظهر سطرين من الحركة نفسها (مرتجع دائن + رد نقدي/بنكي مدين، الصافي صفر، لا سند ثانٍ)، وكذلك الرصيد الافتتاحي (يطرح المرتجع كما يضيف الرد). المرتجع السريع `createSalesInvoice(saleType:'return')` لم يُمسّ (فئته `return` لا `sales_return`، ومرجعه الأصل).
- `domain/models/sales_invoice_net_settlement.dart` + `sales_invoices_table.dart` + `sales_invoices_picpos_screen.dart` (import): الفاتورة المرتجعة تُعرض حالتها من الصافي (مسدّد ⇒ «مدفوع» لا «غير مدفوع») والمتبقي `max(0, الإجمالي−المقبوض−المرتجع)` (المقاصّة من الذمّة لا تكون إلا لغير المقبوض). بلا مرتجع: السلوك كما كان.
- `sales_dao.dart` (+`refunded` في `SalesInvoiceSummary`) و`sales_returns_ledger_dao.dart` (+`refundedIn`): بطاقة «المتبقي» لا تعرض −10.000 (حجم `sales_dao.dart` 59536 ≤ سقف 59552).
- `sales_returns_picpos_logic.dart` و`sales_returns_picpos_drafts.dart`: `processReturn` يعيد `success` لا `false` بعد نجاح الترحيل إن أُغلقت الشاشة؛ `approveReturn` يلتقط المستودع والحاوية قبل الترحيل ويختم المسودة دون `ref` بعد الإغلاق.

## ما سيراه المالك الآن عند إعادة التجربة
بيع نقدي ← جديد بفاتورة ← اعتماد: صفّ واحد «معتمد» (المسودة تُختم؛ حتى لو أُغلقت الشاشة)؛ الفاتورة «مرتجعة جزئياً» بحالة «مدفوع»، المتبقي 0.000، المرتجعات 10.000، الصافي 24.650؛ كشف «عميل نقدي»: فاتورة 34.650 مدين، قبض 34.650 دائن، مرتجع 10.000 دائن، رد نقدي 10.000 مدين، الرصيد 0.000. «حفظ كمسودة» وحده: لا يتغيّر شيء. **بيانات المالك الحالية:** D-1 المعلّقة تبقى «مسودة» (لا ترحيل للقديم)؛ تُحذف يدوياً.

## الاختبارات
- جديدة: `test/accounting/ret2_screen_cash_return_cycle_test.dart` (12) و`test/structural/sales_return_approve_unmount_guard_test.dart` (2، حارس مصدر لأن الحالة تحتاج إغلاق شاشة وسط الترحيل — لا اختبار widget فعليًا لها). fail-first: اختبار الكشف فشل قبل الإصلاح (سطر المرتجع مفقود).
- طفرات (6، SHA-256 مطابق بعد كل استعادة، كلها قُتلت): إيقاف تفريع الكشف، SQL الافتتاحي، قصّ المتبقي عند صفر، حدّ الحالة، `refunded` في البطاقة، ساق الرد المدينة. **لم أُجرِ طفرة على إصلاح الإغلاق (`success`) لأنه حارس مصدر.**
- شُغّلت 120 اختبارًا قائمًا ذا صلة (cash_link، iss26، return_drafts_lifecycle_j2، sales_returns_history، client_issue_3/m6، cash_return_cash_customer، summary parity، shift/branch safe، return drawer، picpos_sales_invoices…): نجحت. `test/structural` كاملاً: 1169 ناجح، 7 متخطّاة. `dart analyze lib`: 0 أخطاء (4 infos قديمة). `dart analyze test`: 0 أخطاء (350 تنبيهًا سابقًا). `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (WARN واحد: عمليات dart أخرى تعمل). حوّلت الملفات إلى LF يدويًا؛ `numstat` = 8 ملفات معدّلة + 3 جديدة.

## لم يتحقق / قيود
- لا فحص بصري ولا PostgreSQL؛ لم أُشغّل كل `test/**` (ما يمسّ التغيير فقط + structural).
- الجدول التوأم في `presentation/screens/widgets/sales_invoices/` (مجمَّد) لم يُصلَح؛ وفلتر حالة الفواتير في المتحكم المجمَّد لا يعرف `partial_return`.
- إلغاء مرتجع شاشة المرتجعات لا يوسم حركته `deleted_at` (سلوك قائم)، فيبقى السطران في الكشف بصافٍ صفر.
- لم أقس شكل بطاقة المتبقي من الواجهة، فقط `getSalesInvoiceSummary`.
