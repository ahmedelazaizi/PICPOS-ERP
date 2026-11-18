# تقرير Sol — ترقيم الدفع وإيصال الولاء واستكمال 036/045/046

المرجع: HEAD `7e1fcbcf` عند بدء العمل، 2026-11-18. لا commit/push.

> هذا القسم يوثّق الجولة الأولى المقيدة بمنع تعديل قاعدة البيانات. حالة الاستكمال بعد رفع المنع وأوامره ونتائجه في قسم «استكمال 036/045/046» أدناه؛ وهي التي تُعتمد للحالة الحالية.

## نتيجة الجولة الأولى ونطاقها

- DEFECT-034: أُصلح توليد `PAY<millis>` في شاشة الصرف والحوارين. المصدر [payment_numbering.dart](<../../lib/data/repositories/payment_numbering.dart>) يستعمل مُخصِّص الوثائق القائم، ببذرة أكبر لاحقة تسلسلية، وحارس تصادم، وعدّاد لكل بادئة فرع/محطة. الأرقام التاريخية و`PMT` لا تُعاد كتابتها. الشاشة تجمع حجز الرقم وإدراج توزيع الدفع داخل معاملة واحدة؛ الحواران يحجزان رقم العرض/الطباعة.
- DEFECT-036: بقي مفتوحاً. خطاف إنشاء المرتجع وعكس الولاء المشترك يقع في `lib/data/database` المحظور. لا تصحيح مالي موازٍ بعد إنشاء المستند ولا قبول لقيمة عجز من العميل. أصغر خطوة لاحقة: تكليف مالك هذا المسار بإصلاحه مع اختبار API/مرتجع سريع أحمر ثم أخضر، أو تصريح منفصل بتعديل المسار.
- DEFECT-037: أُصلح مبلغ الرد على الإيصال وفق العجز المسجّل فعلاً، عبر [return_receipt_loyalty.dart](<../../lib/data/repositories/return_receipt_loyalty.dart>). لا إعادة حساب من رصيد لاحق؛ يشمل انعدام حركة الخزنة عند خصم الرد كله. هذا لا يغلق DEFECT-036، ولا يضيف حقولاً جديدة لعرض تفصيل النقاط المكتسبة/المستعملة.
- DEFECT-045 وDEFECT-046: لم يُعدّلا؛ موضعاهما في `lib/data/database` المحظور، و046 يحتاج أيضاً عقد ذرّية واضحاً وفق السجل.
- DEFECT-028 لم يُمسّ. لا تعديل تكلفة/متوسط مرجّح أو مخطط أو pubspec أو build_runner أو سقوف حجم. لا استيراد database جديد في الواجهة، ولا نصوص ترجمة جديدة.

## الأوامر والنتائج المثبتة

جميع أوامر Flutter وDart أدناه عبر `& D:\qa\tools\flutter_serial.ps1`، إلا سكربت HTTP الذي يأخذ القفل بنفسه.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/payment_numbering_regression_test.dart --reporter compact
```

أحمر: فشلان بقيم `PAY<millis>` بدلاً من `PAY-8` و`PAY-1`، `[exit code: 1]`. الاختبار يقيس صيغة التوليد القديمة المستخرجة إلى الدالة الجديدة، ثم الدالة المصحّحة نفسها.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/payment_numbering_regression_test.dart test/structural/file_size_ratchet_test.dart --reporter compact
```

الجولة الأولى: اختبارا الترقيم نجحا، وحارس الحجم فشل بزيادة 13 بايت في الحوار القديم، `[exit code: 1]`. أُزيل تعليق زائد دون رفع السقف. الإعادة نجحت 3/3، [السجل](<D:/qa/logs/sol_payment_green2.log>).

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/return_receipt_loyalty_regression_test.dart --reporter compact
```

أحمر: فشلت حالتا الرصيد 200 و0 (النقد 100 بدلاً من 20 و0)، ونجحت حالة الرصيد الكافي، `[exit code: 1]`، [السجل](<D:/qa/logs/sol_receipt_red.log>).

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/return_receipt_loyalty_regression_test.dart test/qa_e2e/loyalty_phase3_test.dart test/qa_e2e/loyalty_redeem_test.dart test/integration/sales_return_shift_and_branch_safe_test.dart --reporter compact
```

نجح 64/64، [السجل](<D:/qa/logs/sol_receipt_green.log>). الاختبار الجديد يغيّر رصيد الولاء بعد المرتجع للتأكد من أن الإيصال لا يتغير معه.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/structural test/unit/permission_enforcement_coverage_test.dart test/unit/api_handler_perm_gate_grep_test.dart test/unit/printing_characterization_test.dart test/widget/payment_voucher_draws_from_book_test.dart test/widget/voucher_screen_finishes_its_save_test.dart test/widget/phase9_fx_voucher_dialog_test.dart --reporter compact
```

نجح 958/958، [السجل](<D:/qa/logs/sol_required_checks.log>). لا تحديث goldens أو baselines.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter analyze lib
```

الجولة الأولى: استيراد غير مستخدم في مستودع المرتجعات أُزيل، إضافة إلى ملاحظتي `use_build_context_synchronously` المعروفتين، `[exit code: 1]`، [السجل](<D:/qa/logs/sol_analyze.log>). الإعادة انتهت بـ`[exit code: 1]` أيضاً، لكن بملاحظتي `use_build_context_synchronously` المعروفتين فقط، بلا warning/error جديد: [purchase_returns_picpos_logic.dart:48](<../../lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart#L48>) و[sales_returns_picpos_logic.dart:84](<../../lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart#L84>)، [السجل النهائي](<D:/qa/logs/sol_analyze_final.log>). ليست نتيجة تحليل خالية من الملاحظات.

```powershell
& .\tool\pg\run_http_e2e.ps1 -KeepDatabase
```

المحاولة الأولى توقفت قبل الاختبارات بـ`FATAL: the database system is starting up`، `[exit code: 1]`. فحص `pg_isready` أكد أولاً `rejecting connections` ثم لاحقاً `accepting connections` على `127.0.0.1:55432`. أُعيد السكربت مباشرة بعد الجاهزية؛ النتيجة `+31 -13`، `[exit code: 1]`، [السجل](<D:/qa/logs/http_e2e_20261118_104018_readable.log>). أخطاء التجهيز الأولى هي `57P03: the database system is in recovery mode` أو عدم بلوغ الحالة المتسقة، وتبعتها أخطاء teardown بسبب عدم اكتمال fixture؛ لا شهادة نجاح للمجموعة. نجح J11.2 داخل هذه الجولة (انتقال العداد من +4 إلى +5)، ثم أُعيد ملفه منفرداً بعد فحص جاهزية جديد:

```powershell
& .\tool\pg\run_http_file.ps1 -Name j11_delta_pull_http_test.dart
```

الإعادة المنفردة لم تصل إلى J11.2: فشل `setUpAll` بـ`57P03: the database system is in recovery mode` وتبعه `tearDownAll`، فكانت `+0 -2` و`EXIT=1` داخل [السجل](<D:/qa/logs/http_j11_delta_pull_http_test.dart.log>). السكربت نفسه أعاد exit 0 لأنه لا يمرّر كود Flutter؛ ليست هذه شهادة نجاح، ونتيجة الفحص الفعلية `[exit code: 1]`. لم يُرسل أمر تشغيل/إيقاف PostgreSQL. أُبقيت قاعدة `picpos_qa_http` عبر `-KeepDatabase` لإعادة الملف، دون حذف قاعدة مشتركة محتملة.

```powershell
& D:\qa\tools\flutter_serial.ps1 dart format lib/data/repositories/payment_numbering.dart lib/data/providers/payment_numbering_provider.dart lib/data/repositories/return_receipt_loyalty.dart test/qa_e2e/payment_numbering_regression_test.dart test/qa_e2e/return_receipt_loyalty_regression_test.dart
```

نجح تنسيق الملفات الخمسة. أُعيد تنسيق حارس الإيصال بعد المراجعة، ثم شُغّل:

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/payment_numbering_regression_test.dart test/qa_e2e/return_receipt_loyalty_regression_test.dart test/structural/file_size_ratchet_test.dart --reporter compact
```

نجح 6/6 على النسخة النهائية، [السجل](<D:/qa/logs/sol_final_regressions.log>).

`git diff --check` كشف تحويل نهايات أسطر غير مقصود في السجل؛ أُعيدت نهايات الأسطر الأصلية خارج التعديلات المقصودة، ثم نجح الفحص على الملفات المتعقبة المعدلة لهذه المهمة.

## تغييرات الآخرين وحدود التحقق

حُفظت تغييرات الجوال الجارية في `mobile_admin/` و`mobile_warehouse/`، ولاحقاً ظهرت تغييرات في `mobile/`؛ لم تُعدّلها هذه الجلسة. كذلك حُفظ [scale_label_preview.pdf](<../../docs/plans/scale_label_2026-11-03/scale_label_preview.pdf>) و[bulk_load_results_round2.md](<bulk_load_results_round2.md>)، وكل الملفات والمجلدات غير المتعقبة غير التابعة لهذه المهمة. التغييرات المتزامنة خارج نطاق المهمة ليست سبباً لإيقاف العمل.

لم يُنجز إصلاح/اختبار أحمر-أخضر لـDEFECT-036 أو 045 أو 046. لم يُختبر هاتف أو طابعة فعلية. اختبار PG الخاص بـSAVEPOINT في قراءة الإيصال لم يُشغّل منفرداً في هذه الجلسة. HTTP الكامل أخفق كما سبق، وJ11 المنفرد تعطل في التجهيز بسبب استرداد PG؛ لا يُعدّ أيهما ناجحاً. التحليل النهائي عند خط أساس الملاحظتين فقط. المطلوب لإكمال التحقق: نافذة استقرار لـPG على 55432 لإعادة HTTP وJ11 دون اختبارات انهيار متزامنة. لا تُنسب إخفاقات التجهيز هذه إلى نجاح أو فشل إصلاح الولاء نفسه.

## استكمال 036/045/046 — Sol، 2026-11-18

### النطاق والتنفيذ

- رُفع منع تعديل قاعدة البيانات لهذه المهمة. كانت ملفات قاعدة البيانات المستهدفة نظيفة عند البداية على `7e1fcbcf`؛ لم تُمسّ ملفات تقوية النسخ الاحتياطي أو الترحيلات أو الاتصال أو WAL. لا جداول Drift جديدة، ولا build_runner أو pubspec أو رفع سقوف الحجم، ولا commit/push. DEFECT-028 خارج التغيير.
- 036: [created_return_loyalty.dart](<../../lib/data/database/created_return_loyalty.dart>) يحسب العجز من دفتر الخادم قبل حركة المال داخل معاملة الإنشاء، بعد احتساب النقاط المستخدمة التي ستعود. يخصم نقداً ثم بنكاً ثم ذمّة، ويحفظ `paid` وتقسيم الرد الفعلي وعكس النقاط. [القيد المؤجل](<../../lib/data/database/daos/sales_return_leg_posting.dart>) يقرأ العجز المحفوظ وقيمة `reverse_redeem`، فلا يضيّع خصم العجز ولا قيد إعادة التزام النقاط. بقي حساب المتوسط المرجّح وقواعد الضريبة دون تغيير.
- الإيصال: [return_receipt_loyalty.dart](<../../lib/data/repositories/return_receipt_loyalty.dart>) يقرأ مبالغ مستند المرتجع المحفوظ ويعرض عدد وقيمة نقاط الأصل المكتسبة والمستخدمة، والمعكوسة والمعادة، والمعلّقة الملغاة، وعجز النقاط والقيمة المخصومة. [ReturnPrintData](<../../lib/domain/repositories/returns_repository.dart>) يجمعها مع السبب في `notesFor`؛ الشاشة القديمة وPicPos وإعادة الطباعة تمرّرها إلى القالب والمولّد الاحتياطي. تُعرض مبالغ الرد حتى لوسيلة واحدة، و`paid` المرسل للقالب هو النقد والبنك الفعليان. ينتظر العميل صفوف الخادم قبل طباعة تفاصيل الولاء؛ لا يعيد تسعير النقاط من رصيد لاحق. ربط الأصل في التفاصيل يفضّل GID على الرقم المحلي.
- 045: [lookup فرع الشراء](<../../lib/data/database/daos/purchase_dao.dart#L251-L257>) صار داخل `runNonFatal` فقط؛ بقيت أعمال الشراء الإلزامية قابلة لإرجاع المستند كله عند فشلها.
- 046: [تنظيف البذور](<../../lib/data/database/database_seeder.dart>) يحافظ على العقد المتسامح القائم تجاه FK: SAVEPOINT لكل واحدة من الخطوات الإحدى عشرة، مع معاملة أم تجمع الناجح وتُرجعه عند فشل المزامنة المحيطة. صُحّح الوعد القديم الخاطئ بالتنظيف الكامل ورسالة النجاح المطلقة؛ شروط الحذف وترتيبه لم تتغير.

### إثبات الأحمر ثم الأخضر

الأوامر التالية عبر `& D:\qa\tools\flutter_serial.ps1`، إلا سكربتات HTTP المباشرة. PostgreSQL حصراً على `127.0.0.1:55432`، في قاعدة أُنشئت لهذه الجلسة باسم `picpos_qa_sol_036_045_046_20261118`.

```powershell
$env:PG_TEST_DSN='postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_sol_036_045_046_20261118'
& D:\qa\tools\flutter_serial.ps1 flutter test test/pg_e2e/sol_purchase_seed_pg_test.dart --no-pub --tags needs_postgres --run-skipped --concurrency=1 -r expanded
```

أول محاولة كانت خطأ تجهيز الاختبار (`unitCost` و`symbol`)، وليست إثباتاً أحمر للمنتج. بعدها منع `57P03` التجهيز؛ انتظرت دقيقة وأعدت دون تشغيل/إيقاف PostgreSQL. الإعادة [الحمراء](<D:/qa/logs/sol_purchase_seed_red3.log>) أثبتت فشل 045 و046 بـ`25P02` بعد SQL حقيقي فاشل. [الخضراء](<D:/qa/logs/sol_purchase_seed_green2.log>) نجحت `2/2`: الشراء يحفظ المخزون والمتوسط والمورد والقيد والمعاملة الأم؛ والبذور المحمية تبقى فيما يُحذف المستقل وتستمر المعاملة. أُضيف لاحقاً تأكيد تسجيل خطأ lookup، وتأكيد رجوع التنظيف الناجح إذا فشلت المعاملة الأم.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/return_api_loyalty_regression_test.dart --no-pub -r expanded
```

[الأحمر المالي](<D:/qa/logs/sol_return_api_red.log>): `+2 -4`؛ السريع والمؤجل أعادا `100` بدلاً من `20` و`0` عند نقص الرصيد. [أحمر تفاصيل الإيصال](<D:/qa/logs/sol_return_receipt_details_red.log>): `+0 -6` بسبب غياب نص النقاط، بعد نجاح التأكيدات المالية السابقة له. لم تُخفَّف التأكيدات.

المحاولتان الوسيطتان كشفتا خطأ promotion بسبب تعديل متغيرَي الدفع، ثم استيراد الامتداد المستخرج؛ أُصلحا. حارس الحجم رفض نمو ملف الولاء فوق 30KB؛ استُخرجت مسؤولية التسوية إلى الملف الجديد دون تعديل baseline.

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e/return_api_loyalty_regression_test.dart test/qa_e2e/return_receipt_loyalty_regression_test.dart test/structural/file_size_ratchet_test.dart --no-pub -r expanded
```

نجح `11/11` في [السجل](<D:/qa/logs/sol_loyalty_receipt_green1.log>)، بما فيه استدعاء `/api/sales/return` الحقيقي عبر `ApiSalesHandler`، عودة النقاط المستخدمة، 4213/2136، تجاهل حقل عجز مزوّر وإعادة المحاولة بلا صرف مكرر، وثبات الإيصال بعد تغيير الرصيد.

### الفحوص الأوسع المثبتة حتى الآن

```powershell
& D:\qa\tools\flutter_serial.ps1 flutter test test/structural test/unit/permission_enforcement_coverage_test.dart test/unit/api_handler_perm_gate_grep_test.dart test/unit/printing_characterization_test.dart --no-pub -r expanded
```

نجح `945/945`، [السجل](<D:/qa/logs/sol_required_checks_continuation.log>). لا تحديث baselines أو goldens.

أول تشغيل للاختبارات المتأثرة الأوسع أعطى `+85 -3`، [السجل](<D:/qa/logs/sol_affected_green1.log>): الإخفاقات الثلاثة في تجهيز [اختبار المختلط بلا أصل](<../../test/qa_e2e/quick_return_loyalty_split_test.dart>)؛ رفض حارس سبق البيع صنفاً لم يُبع. أُضيفت بيعة حقيقية للتجهيز قبل إنشاء برنامج الولاء؛ لم يُعطّل الحارس. الإعادة نجحت `88/88` في [السجل](<D:/qa/logs/sol_affected_final.log>). وتشغيل اختبارات الوصفات/الترحيل/الذرّية نجح `35/35` في [السجل](<D:/qa/logs/sol_posting_affected.log>). بعد إصلاح اختلاف معرّفات دفتر الولاء نجح انحدار الإيصال والسريع وحارس الحجم `14/14` في [السجل](<D:/qa/logs/sol_final_receipt_regressions.log>)، بما فيه حالة تغيّر `sale_id` في الدفتر عن رقم الأصل المحلي.

```powershell
& .\tool\pg\run_http_e2e.ps1 -KeepDatabase
```

الجولة الأولى للاستكمال: `+30 -12`، `[exit code: 1]`، [السجل](<D:/qa/logs/http_e2e_20261118_113014_readable.log>). J11.2 نجح داخلها، ثم أخفق J11.4 وتجهيز الملفات اللاحقة بـ`57P03` وتبعات teardown. وأخفق J8.5 الجديد فعلياً: الخادم وفرق أرصدة الخزائن كلاهما `181`، لكن الإيصال عرض `190`؛ تحديد التأكيد عند سطر الاختبار 150 صحّح التشخيص الأولي الذي نسب `190` إلى الخزائن. لا يُنسب هذا الإخفاق إلى recovery. السبب اختلاف رقم الأصل المحلي عن `sale_id` القادم في الدفتر؛ عولج بربط مستند المرتجع وحدث الولاء عبر GID، وقراءة مصدر نقاط الأصل من الحدث نفسه. أُعيد ملفا J8 وJ11 منفردين بعد انتظار دقيقة للتشخيص والتحقق؛ النتائج النهائية تُسجّل أدناه.

لا تشغيل/إيقاف PostgreSQL، ولا اتصال بـ5432/5433، ولا حذف قاعدة HTTP المشتركة. لم تُختبر طابعة أو هاتف فعليان. تفاصيل النتيجة النهائية وحدودها تُستكمل بعد جمع الأوامر الجارية.
