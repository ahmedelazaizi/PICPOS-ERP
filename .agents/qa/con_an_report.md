# CON-AN: نواة «عكس مرتجع مبيعات مرحَّل» (الدفعة 2، الشكل أ، الخياران ج ود)

> تقرير تدريجي. الحالة تُحدَّث بعد كل خطوة؛ ما لم يُشغَّل مذكور صراحةً في القسم 4.

## 1. ما تغيّر (ملفات جديدة فقط، لا تعديل لأي ملف قائم)
- `lib/domain/models/return_reversal_request.dart` (97 سطراً): الطلب والنتيجة والاستثناءات (`ReturnAlreadyReversedException`، `ReturnReversalUnsupportedException`، `ReturnReversalSurplusExceededException`).
- `lib/services/returns/sales_return_reversal_service.dart` (248): `SalesReturnReversalService.reverse` في معاملة واحدة تحت `ReturnInvoiceLock`: صلاحيتا المنفِّذ (`sales_return_delete`) والمعتمِد (`approve_journal`)، رفض المنفِّذ = المعتمِد وسبباً أقصر من 5 أحرف، R1 مرآة حرفية بـ`global_id='<gid>-rev'`، حركة `return_cancel` بتكلفة الحركة الأصلية و`reference_id` = الأصل و`postAdjustmentJournal:false` و`reverses_movement_global_id`، R2، سجل `activity_logs` (`sales_return_reversed` + JSON رقابي)، `created_by` و`approved_by/approved_at` على القيدين.
- `lib/services/returns/sales_return_reversal_target.dart` (184): تحديد السند `SRET-N` بعينه (القيد بالمفتاح المشتق، صف الخزنة بالسند، الحركات).
- `lib/services/returns/sales_return_reversal_cash.dart` (137): خطة R2: (ج) مدين حساب `cash_shortage` (6217) / دائن صندوق الدرج، (د) مدين 4318 / دائن الصندوق بحدّ الفائض المتبقي في قيد `shift_close` للوردية (مطروحاً منه ما سُوّي سابقاً بقيود `-revcash`).
- `test/integration/sales_return_reversal_test.dart` (227) و`test/integration_pg/sales_return_reversal_pg_test.dart` (205).
- ملفان مساعدان جديدان (target وcash) بسبب سقف 250 سطراً؛ كلاهما ملف عادي.

## 2. كيف / قرارات
- **الاستهداف بلا `[SRET-N]` في notes** (ليس لي): الحركات تُقسَّم على أحداث المرتجع بالترتيب بمطابقة ساق المخزون في كل قيد بتكلفة الحركات (لا بالتوقيت لأن الثواني تتطابق)؛ إن ظهر الوسم `[SRET-N]` في `notes` يُفضَّل. عدم التطابق ⇒ رفض «تعذّر تحديد حركة المخزون». لم أستعمل `return_drafts.lines_json`.
- **افتراضات تعتمد على الرأس القديم `606618c4`** (لا دمج `main`): بنية `processSalesReturn` (حركة بمرجع `('sales_return', الأصل)` بلا وسم) وعدّاد `SRET-` المشترك، وتوقيع `adjustStock`. إن غيّرت الدفعات المدموجة (مثل لاحقة `[SRET-N]` أو `refundMode`) ذلك فأعد تشغيل الاختبارات بعد الدمج.
- شكل (ب): إن وُجد مستند `sale_type='return'` رقمه = السند ⇒ `ReturnReversalUnsupportedException('… غير مدعوم بعد')`.
- مفتاح R2 `-revcash`؛ قيدا العكس `reference_type='reversal'` و`reference_id` = id القيد الأصلي، `is_auto_posted=false`.

## 3. التحقق (ما شُغّل فعلاً حتى الآن، الجولة الأولى)
- `dart analyze` على الملفات الجديدة: No issues.
- SQLite `sales_return_reversal_test.dart`: **9 اختبارات، All tests passed** (سيناريو SRET-3 بالخيار د، المحاولة الثانية ترمي ولا تغيّر عدداً، استهداف السند لا الأحدث، حدّ الفائض والحدّ التراكمي، الذرية، الرفض، حارس المصدر، شكل ب). الخيار (ج) على 6217 مغطّى في اختبار «targets the exact voucher».
- الأرصدة المتوقعة مقابل الفعلية (سعر 5 + ضريبة 14% = 5.7؛ تكلفة 4): 4211: −5.000 / −5.000؛ 2121: −0.700 / −0.700؛ 111-00001: 0 / 0؛ 1136: −4.000 / −4.000؛ 5211: +4.000 / +4.000؛ 4318: +5.700 / +5.700؛ مخزون الصنف 3: −1 / −1؛ حركة −1 بتكلفة 4 (والتكلفة الحالية 9 لا تُستعمل)؛ حدّ الكمية بعد العكس {p1:1, p3:1} (قبله p3:2). (ملاحظة: الأرقام الحرفية للتصميم 4.31/0.69 تقابل ضريبة 16% ومبلغاً 5.000؛ السيناريو هنا بضريبة 14% فالمبلغ 5.7.)
- PostgreSQL (قاعدة مؤقتة، حُذفت بعد التشغيل): `sales_return_reversal_pg_test.dart` **2 اختبار، All tests passed** (السيناريو الرئيسي + المحاولة الثانية، والذرية).
- الطفرات (SHA-256 قبل/بعد، المصدر يُستعاد ويتطابق): كلها تُسقط اختباراً: M1 سطر واحد (5 اختبارات)، M2 تكلفة حالية (1)، M3a حذف `postAdjustmentJournal:false` (يُقتل فقط بحارس المصدر لأن `return_cancel` أصلاً ليس ضمن أنواع الترحيل: مكافئ سلوكياً)، M3b نوع `adjustment` بلا العلم (3)، M4 `reference_id`=id الحدث (2)، M5 تخطٍّ صامت (1)، M6 R2 بلا حدّ الفائض (2). (دالة التجزئة آنذاك سُمّيت `Sha`؛ إعادة بـ`FileHash256` مطلوبة: انظر 4.)

## 4. ما لم يتحقق بعد (يُحدَّث)
- إعادة تشغيل SQLite/PG/الطفرات في هذه الجولة التصحيحية، ملفات المرتجعات والاستبدال (129 ملفاً)، `dart analyze lib`، `gen_assistant_kb --check`، `test/security` و`test/structural`: **قيد التنفيذ وقت كتابة هذا القسم.**
- `verify_delivery.ps1` (جولة أولى): FAIL=0 WARN=1 (عمليات dart/flutter ليست لي).
- لم أتحقق: مزامنة `global_id` بالشكل `<uuid>-rev` للحركات، أثر `return_cancel` على المتوسط/FIFO، حالة الفاتورة الأصلية بعد العكس (لا أغيّرها)، الخيارات (أ) و(ب)، وضع العميل (لا حارس له في الخدمة).
- ملف PG بلا `PG_TEST_DSN` يفشل/يُتخطى كلياً وهذا ليس نجاحاً.

## 5. التسليم
- الفرع `lane/conAM` من `606618c4` بلا commit. ملفات جديدة فقط (6).
