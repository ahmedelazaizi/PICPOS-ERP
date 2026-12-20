# RET-ROUND-1 — مرتجع جزئي مرفوض بقيد غير متوازن (0.001)

الحالة: قيد التنفيذ (يُحدَّث بعد كل خطوة). الشجرة `D:\PICPOS-lanes\retfix1` (فرع `lane/retfix1`، الأساس `5452bcb3`). بلا commit.

## 1) ما فعلتُ
- تتبّعتُ المسار من الهاتف: `processSalesReturn` (وضع العميل) يبني الحمولة بضريبة خام `item.taxAmount * (qty / item.quantity)` ⇒ `ApiSalesHandler.postSalesReturn` ⇒ `createSalesInvoice(deferAutoPost)` ⇒ `reverseAndPostReturnLeg` ⇒ `autoPostSalesReturn` ⇒ `createJournalEntry`.
- **الجذر**: في `autoPostSalesReturn` (`lib/data/database/daos/accounting_autopost_sales_return_dao.dart`) كان `salesReturnNet = returnAmount - vatAmount` والضريبة `vatAmount` تصلان خامّتين (5.0 و0.6895 ⇒ الصافي 4.3105)، ثم يقرّب `createJournalEntry` **كل ساق على حدة** (`toStringAsFixed(3)`): الضريبة 0.6895→0.690 والصافي 4.3105→4.311 فمجموعهما 5.001 والصندوق 5.000.
- الإصلاح بقاعدة واحدة:
  1. `autoPostSalesReturn`: الضريبة تُقرَّب مرة واحدة بدقة العملة، والصافي يُشتقّ بالطرح من المبلغ المقرَّب (`_roundSalesReturnMoney`) — يحمي كل المنتجين (هاتف قديم، مكتب، سريع، مؤجل).
  2. منتجو الضريبة (`returns_repository_impl.dart` بفرعيه العميل/المستقل، و`api_routes_m1_pos_returns.dart`) صاروا يستعملون `returnLineTax` (ملف جديد `lib/domain/models/return_line_tax.dart` + `lib/data/database/return_line_tax_prorator.dart`): ضريبة المرتجع k = `round(T·cum_k/Q) − round(T·cum_(k−1)/Q)`؛ **المرتجع الأخير للسطر يأخذ ما تبقّى من الضريبة** فمجموع المرتجعات لا يتجاوز ضريبة السطر ولا صافيه.
- لا «سطر تسوية تقريب» ولا تعديل لمبلغ الاسترداد: مبلغ الصندوق ثابت 5.000 والضريبة والصافي يتقاسمانه بالضبط (0.690 + 4.310).
- لا مخطط/pubspec/صلاحيات/ملفات مجمَّدة/شاشات. حجم `returns_repository_impl.dart` (سقف 47048) بعد الإصلاح أقلّ من السقف (حذفتُ تعليقاً مكرَّراً طويلاً).

## 2) الأدلة
- الدليل الحي: `D:\qa\design_connect\phone_return_unbalanced_20261220.txt` (المدين 9.001 / الدائن 9.0 — الفرق وحدة صغرى).
- التكاثر على الشجرة قبل الإصلاح (HEAD): `test/integration/ret_round_1_sales_return_rounding_test.dart` ⇒ `POST /api/sales/return` بحمولة الهاتف يعطي بالنص نفسه `accounting_post_failed ... المدين (9.001) لا يساوي الدائن (9.0) ... الباقي بالوحدات الصغرى: 1` (فشل الاختبار «تكاثر RET-ROUND-1»). (9.0 = 5.000 استرداد + 4.000 تكلفة.) بعد الإصلاح ينجح.
- مصفوفة الحدّ (أسعار 5.000/3.333/0.001 × ضرائب 16/14/0/5 × كميات 1،2،3 من 3) ومرتجع على خصم سطر ومجموع المرتجعات المتتالية (1)،(2)،(3)،(1,1)،(1,2)،(2,1)،(1,1,1) عبر `/api/m1/pos/returns`: 26 اختباراً تنجح بعد الإصلاح. على HEAD فشلت 5 (التكاثر + 4 تراكمية: ضريبة تتجاوز/لا تُستكمل).
- المسارات الأخرى (`ret_round_1_other_return_paths_test.dart`، الحالة 5.000×2 شامل 16% مرتجع 1):
  | المسار | HEAD | بعد الإصلاح |
  |---|---|---|
  | استمارة المكتب (فوري) | **فشل** (نفس العيب) | نجح |
  | مرتجع سريع بلا فاتورة | نجح (الضريبة تُحسب مقرَّبة أصلاً) | نجح |
  | مسودة مؤجَّلة `deferred` (عبر `processSalesReturn(refundMode: deferred)` الذي يستدعيه منفِّذ الأوامر) | **فشل** | نجح |
  | عكس المرتجع `SalesReturnReversalService` | **فشل** (لأن المرتجع الأصلي فشل) | نجح |
  السجلات: `.agents/qa/_head_*.log` و`_fixed.log`.

## 3) نتائج الفحوص وما لم يتحقق
- اختباراي الجديدان: 30 اختباراً ناجحاً.
- ملفات المرتجعات/الاستبدال/الأوامر البعيدة (200 ملفاً بالنمط المطلوب، على 10 دفعات لأن سطر الأوامر يضيق): 9 دفعات ناجحة كلها. الدفعة 3 فيها 6 إخفاقات خارج نطاق المرتجع:
  - `tax_exempt_item_b3_test.dart` (فاتورة إلكترونية ETA/JoFotara، اختباران): **يفشل أيضاً على HEAD** بتبديل مصادري إلى الأساس (سابق للإصلاح، غير مرتبط).
  - `tax2_expense_scope_sync_report_test.dart` (4 إخفاقات ضمن الدفعة): ينجح منفرداً على الشجرة المُصلَحة وعلى HEAD؛ إخفاقه ضمن الدفعة تداخل/حمل (اختبار مصروفات لا يلمس المرتجع) — لم أحقق أكثر.
- `dart analyze lib`: 0 أخطاء (`^\s+error`)، 9 ملاحظات info/warning سابقة لا تخص ملفاتي.
- `dart run tool/gen_assistant_kb.dart --check`: خرج 0 (لاحظ: `--no-pub` غير مدعوم في `dart analyze`/`dart run` فشغّلتهما بدونه؛ flutter test بـ`--no-pub`).
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 WARN=1 (تحذير وجود عمليات dart أخرى — مسارات أخرى مشتركة). كان الفشل الأول بسبب CRLF في 3 ملفات أعدتُها LF يدوياً (`returns_repository_impl.dart` كان CRLF في الأساس فبقي).
- `test/security` + `test/structural` مرة واحدة: 1429 نجحوا و7 تخطّوا، وإخفاق وحيد `pos_device_pairing_test.dart` (role-aware login) بمهلة 30 ثانية تحت الحمل؛ **نجح منفرداً (7/7)**.
- طفرتان بتطابق SHA-256 (`FileHash256`) على `ret_round_1_sales_return_rounding_test`:
  1. إعادة التقريب المزدوج في `autoPostSalesReturn` (`returnAmount - vatAmount` خاماً و`debit: vatAmount`): الأصل `749B4576…0145` ← المطفَّر `14AF1697…F74E` ← المستعاد `749B4576…0145` (مطابق). النتيجة: يفشل اختبار «تكاثر RET-ROUND-1» (25 ناجحاً/1 فاشل) ⇒ الطفرة مقتولة.
  2. إسقاط «الأخير يأخذ المتبقي» (`returnLineTax` تقرّب كل مرتجع منفصلاً): الأصل `712A4AD8…1E80` ← المطفَّر `0D208142…FFB5` ← المستعاد `712A4AD8…1E80` (مطابق). النتيجة: 4 اختبارات تراكمية تفشل ⇒ مقتولة.
- لم يُشغَّل: اختبارات PostgreSQL (`pg_test`) و`http_e2e` (مستثناة بالتكليف)، ولا أي تجربة على قاعدة حية. مسار «اعتماد المسودة من الهاتف» اختُبر عبر `processSalesReturn(refundMode: deferred)` (الذي يستدعيه `admin_command_executor.dart:555`) لا عبر المنفِّذ الموقَّع نفسه؛ ولا عبر شاشات (ممنوعة بالتكليف).
- حدّ معروف: مرتجعات سابقة مخزَّنة بضريبة خام (قبل الإصلاح) لا تُعاد كتابتها؛ المرتجع اللاحق يحسب «المتبقي» على الكمية المرتجعة سابقاً بالتوزيع التسلسلي على أسطر الصنف نفسه، فقد يختلف بوحدة صغرى عن المتبقي الحقيقي إن اجتمعت مرتجعات قديمة مقرَّبة بطريقة قديمة.
## 4) الجذر بالأرقام
مرتجع 1 من 2: ضريبة السطر 1.379 ⇒ ضريبة الوحدة الخام 0.6895؛ المبلغ 5.000؛ الصافي الخام 4.3105. `toStringAsFixed(3)`: 0.690 و4.311 ⇒ 5.001 ≠ 5.000. بعد الإصلاح: الضريبة 0.690 (تقريب واحد) والصافي = 5.000 − 0.690 = 4.310 ⇒ 5.000.

## 5) ما تأثر
- `lib/data/database/daos/accounting_autopost_sales_return_dao.dart`، `lib/data/repositories/returns_repository_impl.dart`، `lib/services/api/routes/api_routes_m1_pos_returns.dart`، `lib/services/api/api_handler.dart` (import فقط)؛ جديد: `lib/domain/models/return_line_tax.dart`، `lib/data/database/return_line_tax_prorator.dart`، واختباران تحت `test/integration/ret_round_1_*`.
- تغيّر أرقام المرتجعات: الضريبة المخزَّنة لمرتجع جزئي صارت مقرَّبة إلى 3 خانات (كانت خاماً) والأخير يأخذ المتبقي؛ لا تغيّر لمبلغ الاسترداد ولا لقيد لم يكن يفشل إلا بهذا الفرق.
