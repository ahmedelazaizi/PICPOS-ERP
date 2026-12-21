# REMAIN-1 — تقرير العمل

## الخماسي
1. **المطلوب:** تصحيح المتبقي لفاتورة البيع عند احتساب المرتجع النقدي المربوط عبر `original_invoice_id`، مع الحفاظ على سيناريوهات المرتجع القائمة.
2. **السبب المؤكد بالأدلة:** قيمة `totalReturns` تضم مستند المرتجع حسب التاريخ بغض النظر عن ربط الأصل، لكن `refundedIn` يستدعي `getReturnedAmountsForInvoices` حسب أرقام فواتير المبيعات. `_salesReturnDocLinkSql` كان يستبعد المستند قبل الربط بشرط `notes LIKE 'Return for invoice #%`، ويعتمد لاحقاً على الملاحظة/global ID؛ لم يكن يقرأ `original_invoice_id`. الإخفاقات قبل الإصلاح: النقدي الجزئي `-5.000`، المزيج `5.000` مع `totalReturns=5.000`، الكامل `-10.000`؛ غير المسدد بقي `5.000`. إذن السبب هو مسار الرابط/قيد إدخال الملاحظة، لا شرط حالة `refundedIn` ولا غياب أرجل سند الاسترداد.
3. **التغيير المنفذ:** أضيف `original_invoice_id` إلى SQL المشترك `_salesReturnDocLinkSql` كخيار ربط، وسُمح للمستند المرتبط بالمرور حتى إن لم يحمل ملاحظة الصيغة القديمة. أبقيت تطابق الملاحظات وglobal ID/legacy ID.
4. **التحقق:** اختبار SQLite قبل الإصلاح وصل إلى assertions وأثبت القيم أعلاه. بعد الإصلاح نجحت الحالات الأربع في `flutter test --no-pub test/integration/sales_summary_return_remaining_test.dart -r expanded` (All tests passed)، بما فيها إنشاء سند قبض وتخصيصه عبر `recordVoucherAllocations`. فشل تشغيل التحقق قبل ذلك مرةً عند إعداد مستخدم بلا دور؛ أُصلح إعداد الاختبار، وليس كود الإنتاج.
5. **ما لم يُشغّل:** فحص الطفرة الواحدة مع SHA-256 غير منفذ؛ لم أبدّل مؤقتاً مصدر الإنتاج حفاظاً على سلامة التعديلات المتزامنة. مجموعة المستهلكين: المحاولة الأولى اختارت 53 ملفاً منها fixtures/goldens غير Dart وفشلت بـ16 `Missing definition of main`؛ الإعادة بمرشح `.dart` نجحت (`All tests passed`). `dart analyze lib`: بلا `error`، مع 10 ملاحظات `info` غير مرتبطة. فحص KB (`dart run tool/gen_assistant_kb.dart --check`) انتهى بلا خطأ ظاهر. `verify_delivery.ps1`: `FAIL=0 WARN=1` بسبب عمليات Dart/Flutter جارية (واحدة عُرّفت كخادم `bin/server.dart` قديم). `flutter test --no-pub test/structural`: `All tests passed!` (1,236 passed، 7 skipped).

## ملاحظة تشغيل الاختبار
- بدأت رسائل اختبار SQLite بـ`MissingPluginException` لمسار `path_provider` أثناء أعمال النسخ الاحتياطي التشخيصية في startup؛ لم تمنع ذلك اكتمال الاختبار الأخضر، ولا علاقة لها بتعديل REMAIN-1.

## الحالة والملاحظات
- الفرع `lane/remainfix1`، الرأس `7c038261593286dbb5cdb41ee8ed90fb81807aaf`؛ حالة Git كانت نظيفة عند بدء العمل.
- قُرئت `D:\qa\wave3_map\FROZEN_KEEP.txt`، ولن تُمس الملفات المدرجة فيها أو أي ملف تحت `lib/presentation/screens/`.
- ملف DAO تغيّر من `w/crlf` الأولي إلى `w/lf` المطابق للفهرس (`i/lf`)، وملف الاختبار والتقرير الجديدان LF.
- أُنجزت اختبارات السيناريوهات ومجموعة المستهلكين والتحليل وفحص KB وفحص التسليم و`test/structural` مرة واحدة. `git diff --check` بلا مخرجات، وDAO حالياً `i/lf w/lf`. فحص mutation/SHA-256 وحده غير منجز.
