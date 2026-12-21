# RCPT-ALLOC-1 — العيب 392

## 1. المطلوب والنطاق

- تم العمل في `D:\PICPOS-lanes\rcptalloc1` على `lane/rcptalloc1` عند `b768e6905fc61adbde81251df2bbb69e962fa758`. كانت الشجرة نظيفة عند بدء العمل، ولا توجد تغييرات أخرى ظاهرة خارج المهمة.
- قُرئت `D:\qa\wave3_map\FROZEN_KEEP.txt`: لا يتضمن أيّاً من ملفات الشاشات والودجت المعدّلة. لم يُمسّ `lib/presentation/screens/`، ولا المخطط والهجرات و`database.dart` و`*.g.dart` و`pubspec`.

## 2. التنفيذ

- استُخرج القسم إلى `lib/presentation/treasury_picpos/widgets/voucher_allocation_section.dart`، وفحص التخصيص وحفظه إلى `lib/services/voucher_allocation_save.dart`، ويستعملهما نموذج الشاشة والحوار. بقي سلوك التوزيع اليدوي الاختياري للشاشة الكاملة، بما فيه تحذير العميل الشبكي.
- يظهر القسم في الحوار عند تحصيل من عميل محلي واختيار طرف وإدخال مبلغ. توزّع `voucher_allocation_fifo.dart` الصافي على الأقدم أولاً بوحدات العملة الصغرى، ويمكن تعديل الحقول أو إعادة التوزيع أو تصفيره؛ يظهر الزائد غير مخصَّص. لا يظهر القسم للفئات الأخرى أو في وضع العميل.
- يُفحَص التوزيع قبل إنشاء السند، ويُسجَّل بعد مسار الحفظ القائم بمعرّف محلي موجب فقط؛ التسجيل لا ينشئ حركة مال ثانية. إن فشل تسجيل التوزيع بعد حفظ السند، يذكر الحوار أن السند حُفظ ويغلقه لتجنب إنشاء سند ثانٍ عند إعادة المحاولة. مسار الشاشة الكاملة بقي منفصلاً بعد حفظ السند كما كان.
- نُقلت مراجع عنوان القسم في بطاقتَي المعرفة إلى موضعه المشترك وأُعيد توليد `assets/assistant/kb.json`؛ لم تتغير نصوص البطاقات المعتمدة. حُدّث حارس توصيل الشاشة للتحقق من الاستدعاء المشترك وحارس المعرّف.

## 3. الاختبارات السلوكية والطفرات

- فشل اختبار FIFO أولاً عند التحميل لعدم وجود الدالة، قبل إنشائها. اختبارا الوحدة يغطيان 5 لفاتورتين 3 و4، والزيادة، وإسقاط الفاتورة المغلقة. اختبار SQLite منفصل يؤكد أن استعلام الفواتير يستثني مستند مرتجع موجب الإجمالي عبر `sale_type`.
- `flutter test --no-pub test/integration/receipt_voucher_dialog_allocation_test.dart test/widget/receipt_voucher_dialog_cheque_atomic_test.dart -r expanded` عبر `flutter_serial.ps1`: `+8: All tests passed!`. اختبار SQLite يحفظ من الحوار بيعاً آجلاً 5.000 وسنداً، ويتحقق من `paid=5` و`paid` حالةً ومتبقي موجز صفر وقيد واحد بسطر Dr الخزينة وسطر Cr العميل بلا ازدواج؛ ثم يختبر حفظ تخصيص يدوي 1 و4 على فاتورتين. اختبار الودجت يقيس FIFO والزيادة والتعديل وإعادة التوزيع وإخفاء القسم لفئات أخرى ولعميل الشبكة.
- تشغيل ثمانية ملفات بعد مشاركة الفحص المسبق: `flutter test --no-pub test/integration/receipt_voucher_dialog_allocation_test.dart test/widget/receipt_voucher_dialog_cheque_atomic_test.dart test/widget/voucher_form_picpos_test.dart test/widget/voucher_screen_finishes_its_save_test.dart test/phase5/voucher_allocation_guard/voucher_allocation_guard_test.dart test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart test/unit/receipt_voucher_fifo_allocation_test.dart test/unit/presentation_db_import_guard_test.dart --concurrency=2 -r expanded`: `+48 ~1: All tests passed!`؛ التخطي لاختبار PostgreSQL المعلَّم في المشروع، ولم يُشغَّل PostgreSQL.
- طفرة FIFO في نسخة معزولة: الأمر `flutter --packages=.dart_tool/rcptalloc1_reverse_fifo_package_config.json test --no-pub test/unit/receipt_voucher_fifo_allocation_test.dart -r expanded` انتهى برمز 1 كما يُتوقّع: المتوقع `[(1, 3.0), (2, 2.0)]` والفعلي `[(2, 4.0), (1, 1.0)]`.
- طفرة إسقاط التسجيل في نسخة معزولة عبر `flutter --packages=.dart_tool/rcptalloc1_drop_current_package_config.json test --no-pub .dart_tool/rcptalloc1_mutants/drop_current/receipt_mutation_test.dart -r expanded` انتهت برمز 1 كما يُتوقّع: اختبار الحوار توقّع `paid=5` ووجد `0.0`. حمل الغلاف DLL المحلية لأن إعداد الحزم المعزول لا يربط أصل SQLite تلقائياً.
- `FileHash256` قبل الطفرات وبعدها: `receipt_dialog_allocations.dart` = `A7AB6C4EA39E977A0A56F2629C7DB68271B06578928F90CB1042F24F684F0DA7`؛ `voucher_allocation_fifo.dart` = `A0F83BD8017CE0C5242DDB5D3DB2EAE8397FE14AEBABDD07C91603C36C9B04A8`؛ والحوار النهائي = `85BFC290AF1DB84E5878FC9B01AAAE1234756113002B6929B6E451F12EA73ECF`، وتطابق مع ظلّه قبل طفرة التسجيل. لم تُعدّل الأصول أثناء الطفرات.

## 4. الفحوص العامة والنتائج غير الخضراء

- جُمعت 78 ملف اختبار مطابقاً للاسم خارج `test/structural`، مع استبعاد PostgreSQL و`http_e2e`، وشُغّلت عبر `flutter test --no-pub ... --concurrency=2 -r expanded`: `+607 ~1 -1: Some tests failed.` الفشل في `test/qa_e2e/trial_transfer_vouchers_test.dart:165` في اختبار حصة سند التحويل: `Expected: <200> Actual: <403>`. هذا الاختبار يستهدف مسار التحويل الذي لم يُعدّل؛ لم يُثبت تشغيلٌ على الرأس الأصلي سبب الفشل. شُغّلت المجموعة قبل توحيد الفحص المسبق الأخير؛ أُعيدت بعدها الاختبارات المتأثرة المذكورة أعلاه لا المجموعة كاملة.
- `dart analyze lib` عبر القفل: رمز 0، صفر أسطر `error`، و10 ملاحظات `info`؛ إحداها `use_build_context_synchronously` في `receipt_voucher_dialog_picpos.dart:1159`، والبقية خارج التغيير. تُسجَّل الدفعة حتى لو أُغلقت الواجهة، ويُفحَص `context.mounted` قبل الإبلاغ.
- `dart run tool/gen_assistant_kb.dart --check` عبر القفل: رمز 0 بعد تحديث البطاقات والمخرجات.
- `flutter test --no-pub test/structural --concurrency=2 -r expanded` شُغّل مرة واحدة: `+1235 ~7 -1: Some tests failed.` الفشل كان مرجعَي عنوان التوزيع القديمين في `assistant_kb_anchors_test.dart`؛ حُدّثا وأُعيد الملف وحده عبر `flutter test --no-pub test/structural/assistant_kb_anchors_test.dart -r expanded`: `+21: All tests passed!`. لم تُعد المجموعة البنيوية كاملة بعد التعديلات اللاحقة، احتراماً لقيد تشغيلها مرة واحدة.
- `D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-lanes\rcptalloc1 -Base b768e690 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` بلا `-Fix`: رمز 0 و`FAIL=0 WARN=1`؛ التحذير وجود عمليتَي dart/flutter على الجهاز المشترك. فحص `git -c core.whitespace=cr-at-eol diff --check` نجح؛ الإعداد ضروري لأن `en.json` يحتفظ بـCRLF الفهرس. قياس الحوار النهائي `57137` بايت مقابل سقف `57329`.
- سجل اختبارات SQLite أظهر إخفاق الخدمات المؤجلة في الوصول إلى `path_provider` داخل بيئة الاختبار، رغم نجاح التأكيدات. محاولة الطفرة الأولى تعطلت بـ`Bad state: No element` قبل الاختبار؛ حُفظ سجلها وآثارها تحت `.dart_tool/rcptalloc1_mutants`، ثم نجحت تجربة الطفرة المعزولة الموضحة أعلاه.

## 5. ما لم يُشغّل والقيود المتبقية

- لم يُشغّل PostgreSQL أو التطبيق، ولم يُنفَّذ commit أو push. لم تُعد مجموعة 78 ملفاً ولا مجموعة البنية كاملة بعد آخر تعديل؛ نتائج تشغيلهما السابقة موضحة أعلاه، وليست نجاحاً كاملاً. اختبار PostgreSQL المعلَّم تخطّاه مشغّل الاختبار.
- حفظ السند وتسجيل التوزيع عمليتان متتاليتان كما في الشاشة الأصلية، وليستا معاملة واحدة؛ الإخفاق اللاحق يُبلَّغ بوضوح في الحوار، لكنه قد يتطلب معالجة التوزيع يدوياً. مسار الشاشة الكاملة يحتفظ بسلوكه السابق عند هذا الإخفاق.
