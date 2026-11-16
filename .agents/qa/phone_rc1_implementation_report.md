# تنفيذ هاتف RC1 والمحاسبة — استكمال Sol3، 2026-11-16

بدأ الاستكمال 00:19 (+02:00) من `HEAD da83d0ff`؛ شجرة الملفات المتتبعة كانت نظيفة، وعمل الهاتف السابق موجود في `0900052b`. النسخ الاحتياطية قبل التعديل في `D:\qa\backup-sol3\`. لا هاتف موصول؛ لا `adb`، ولا بناء APK أو ادعاء إعادة اختبار حقيقي. لم تتغير تعريفات Drift أو أي `pubspec` أو سقف الحجم، ولم يعمل `build_runner`. لم يُشغّل `flutter test test` الجامع. لم يُعدّل عمل Flutter 3.50 المعزول أو الملفات غير المتتبعة السابقة.

> تقرير نهائي بعد جمع النتائج، قبل حدّ 1h40m. لا إعادة اختبار على الهاتف؛ حدود الشهادة البنيوية والوظيفية موضحة صراحة أدناه.

## 1 — قيد البيع يتبع الخزنة المستقبلة

- [المحلل المشترك الجديد](<lib/services/sale_receiving_safe_accounts.dart>) يقرأ **كل سند قبض فعلي** مرجعه الفاتورة، ويستعمل مبلغ السند وحساب خزنته المرتبط؛ لا يستنتج الحساب من اسم وسيلة الدفع أو يجمع خزنتين من النوع نفسه في حساب أول خزنة. يحتفظ بحل الحساب التفصيلي القائم؛ الخزنة القديمة بلا رابط ترجع لغرض نوعها، والرابط المكسور يفشل صراحة.
- [DAO البيع النقدي](<lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>) و[DAO الآجل ذي الدفعة الجزئية](<lib/data/database/daos/accounting_autopost_documents_dao.dart>) يستهلكان التوزيع نفسه. حل `_resolveSaleLegAccount` القديم لم يعد يختار ساق البيع عند وجود سندات قبض؛ يبقى لمسار التوافق عند غياب السندات.
- [مستودع الخزينة](<lib/data/repositories/treasury_repository_impl.dart>) يفوض الاستعلام للمحلل نفسه، و[JournalEntryFactory](<lib/services/journal_entry_factory.dart>) يستعمل باني السطور المشترك لمسار POS المستقل.
- [اختبار المحركين](<test/qa_e2e/sale_receiving_safe_account_test.dart>): **27 حالة ناجحة ضمن QA المتسلسل الناجح**: نقد/بطاقة/Click/تحويل/`bank`/مختلط/آجل في DAO النقدي والمصنع وDAO الآجل الجزئي، وست حالات مدفوعة قبل التسليم؛ يقارن كل حساب خزنة ومبلغها، وذمة العميل، وΣمدين=Σدائن. المختلط يوزع على **خزنتَي بنك مختلفتين**، والبطاقة تدخل خزنة Click في حالة الاختبار.
- [j13 HTTP](<test/http_e2e/j13_phone_payments_http_test.dart>) نجح أولاً 9/9 ثم نجحت الحالات الموسعة الـ13 ضمن تشغيل HTTP الكامل (56/56). شمل Click=100 والمختلط=70 على حساب خزنة البنك، نقد الدرج، بطاقة/Click/تحويل إلى خزنة Click، وحساب ذمة الآجل.
- أثناء مراجعة المحاسبة، وُجدت قاعدة الحساب الافتراضي نفسها في [إيراد التوصيل المؤجل](<lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart>)؛ وُصل أيضاً بالمحلل المشترك وأضيفت ست حالات للقنوات المدفوعة. نجحت الحالات الست الإضافية مع الحالات الـ21 السابقة ضمن إعادة QA المتسلسلة (490 ناجحاً، 1 متجاوز).

## 2 — حالة متطلبات الهاتف

### A — الدفع والموافقات

- عمل الجولة السابقة موجود: [محدد الدفع](<mobile_pos/lib/screens/pos_payment_dialog.dart>)، [الحمولة](<mobile_pos/lib/sales/pos_payment.dart>)، [موافقة المدير](<mobile_pos/lib/screens/pos_manager_approval.dart>)، [مسار M1](<lib/services/api/routes/api_routes_m1_pos.dart>). الوسائل الست نقد/بطاقة/Click/تحويل/مختلط/آجل؛ الإتاحة من التهيئة، ورسالة/طلب موافقة المدير عند غياب المنحة؛ الآجل يحتاج عميلاً وحد ائتمان على الخادم.
- هذه الجولة تسمح باختيار خزنة `bank` **أو** `click` لكل جزء إلكتروني في الواجهة والخادم، مع بقاء النقد في خزنة نقدية. Click والتحويل يحتاجان مرجعاً، ومجموع المختلط يساوي الإجمالي.
- قاعدة الأوفلاين: النقد وحده يدخل الطابور الدائم. غير النقدي والآجل يحتاجان اتصالاً؛ الطلب الغامض يبقى في الذاكرة لإعادة المحاولة بمفتاحه، لا في طابور غير نقدي دائم.
- [الإيصال](<mobile_pos/lib/screens/sale_receipt_page.dart>) يعرض الأجزاء والمراجع؛ [الإغلاق](<mobile_pos/lib/screens/shift_report_page.dart>) يفصل النقد والبنك وClick والآجل.
- **حدّ صريح:** الحمولة الحالية قناة نقد واحدة وقناة بنك واحدة وقناة Click واحدة؛ يمكن استعمال خزنتين بنك عبر البنك وClick، لكن لا جزآن مستقلان كلاهما `card` أو كلاهما `transfer`. لا ادعاء دعم عدد غير محدود من الأجزاء.

### B — المرتجعات وقرار المالك الإضافي §2

- [واجهة المرتجع](<mobile_pos/lib/screens/returns_page.dart>) تبحث بالفاتورة/التاريخ/العميل وتختار كميات وسبباً ورداً نقدياً أو تخفيض ذمة. [مسار M1](<lib/services/api/routes/api_routes_m1_pos_returns.dart>) يأخذ حقائق الفاتورة الأصلية ويستعمل معالج المرتجع الموجود؛ الكمية الزائدة والتكلفة المزورة محميتان على الخادم.
- `HEAD da83d0ff` أزال منحة `sales_return_create` الافتراضية عن الكاشير الأساسي في المصفوفة وبذرتَي SQLite/PG؛ يبقى الكاشير المتقدم ومدير الفرع مخولين. الكاشير الأساسي يحتاج `X-Approval-Proof`. لم نُعد تطبيق تعديل موجود أصلاً، ولم نمس منح أدمن قائمة.
- لا مرتجع أوفلاين، ولا رد بنكي في شاشة الهاتف الحالية. تعرض الشاشة الكمية الأصلية؛ الخادم يفرض المتبقي الفعلي بعد المرتجعات السابقة.
- أصلح اختبار واجهة الموافقة انتظارَه غير الصحيح لـ`pumpAndSettle` أثناء استمرار شريط تقدم العملية؛ التأكيدات المالية والموافقة بقيت كما هي في [الاختبار](<mobile_pos/test/returns_page_test.dart>).

### C — رقم الجهاز على الإيصال

- [العداد الدائم](<mobile_pos/lib/store/pos_holds_store.dart>) و[قاعدة الترقيم المشتركة](<packages/picpos_api_client/lib/src/client_invoice_number.dart>) يخصصان `<BRANCH>-T<terminalId>-POS-n` قبل الطباعة/الإرسال؛ ليس `LOCAL-<hex>`. [البيع](<mobile_pos/lib/screens/sale_page.dart>) يرسل الرقم والطرفية، والخادم يتحقق من ارتباطها بالجهاز.
- [اختبار العداد](<mobile_pos/test/device_invoice_number_test.dart>) يغطي إعادة فتح المخزن وفصل عداد الفرع/الطرفية؛ HTTP يقارن رقم الطلب بالمخزن في الرد لكل بيع مقبول.
- **حدّ معروف:** عند تصادم رقم قائم فعلياً أو استعادة نسخة قديمة لعداد الجهاز، يبقى سلوك إعادة ترقيم الخادم التاريخي؛ لذلك لا ادعاء ضمان «المطبوع = المخزن» في هذه الحالة الاستثنائية. يلزم اختبار الهاتف الطبيعي المتصل والأوفلاين وجهازين قبل قبول RC1.

### D — البحث العربي والمحددات

- الكاشير والمندوب يستعملان [ProductSearchIndex](<packages/picpos_api_client/lib/src/product_search.dart>) نفسه للاسم والكود والباركود والأجزاء الداخلية: تجاهل التشكيل والتطويل، طي الهمزات/الياء/التاء المربوطة، والأرقام العربية/اللاتينية. [الكاشير](<mobile_pos/lib/screens/sale_page.dart>) و[المندوب](<mobile/lib/screens/sale_screen.dart>).
- أُغلقت فجوة المستودع: [المسار الجديد للصفحات والبحث المطبع](<lib/services/api/m1_wh/wh_item_catalog.dart>) يُستهلك من [قراءة المستودع](<lib/services/api/m1_wh/wh_read_handlers.dart>) و[قراءة مشتريات الهاتف](<lib/services/api/m1_wh/wh_purchase_invoice_handlers.dart>). الصفحات 200 صنف بترتيب المعرّف؛ نفس أذونات المسار قبل قراءة أي صفحة. بحث المورد مطبع أيضاً.
- [عميل الصفحات](<packages/picpos_api_client/lib/src/wh_item_catalog.dart>) و[كتالوج الهاتف](<mobile_warehouse/lib/store/wh_item_catalog.dart>) يحملان ويحفظان **هوية الأصناف فقط** في المخزن المشفر الموجود: بلا كميات أو تكلفة أو رصيد مخبأ. الاستعادة تعطي نتائج محلية فورية؛ تُظهر النتائج المحلية أنها مخبأة، ويظل الوسم بعد الاختيار ولا تُعرض كميات قديمة كأنها حية. رفض صلاحية الخادم لا يتحول إلى نجاح مخبأ في الاقتراحات. يبدأ تنزيل الكتالوج في أول بحث/فتح شراء، لا قبل اتصال أول ناجح.
- [اقتراحات المستودع](<mobile_warehouse/lib/widgets/item_suggest.dart>) تغطي [البحث](<mobile_warehouse/lib/screens/lookup_page.dart>) و[حقل المسح المشترك](<mobile_warehouse/lib/widgets/wh_widgets.dart>) المستعمل للسند/التحويل/الجرد ومحدد السطور. [بحث الشراء المحلي](<mobile_warehouse/lib/store/purchase_catalog_search.dart>) يحمّل بيانات الضريبة/الصلاحية/التكلفة المأذون بها من الخادم قبل إضافة نتيجة هوية محلية إلى الفاتورة؛ لا يُعامل القيم الافتراضية كحقائق شراء.
- [المحدد المشترك](<packages/picpos_ui/lib/src/widgets/searchable_picker.dart>) مستخدم للعملاء والخزن في الكاشير، وللمورد/المخزن/الخزنة في [شراء المستودع](<mobile_warehouse/lib/screens/purchase_invoice_page.dart>)، وللمخازن في [التحويل والسندات](<mobile_warehouse/lib/screens/transfer_pages.dart>). الرموز لا ترسلها كل العقود؛ البحث بالاسم/المعرف وبالرمز حين يتوفر، ولا اختراع لرمز مخزن غير موجود.
- أضيفت رسالة `totals_mismatch` المفقودة إلى أذونات/ترجمات أخطاء المستودع، دون تغيير حسابات الشراء. وأُدخلت ساعة الاختبار إلى [ماسح الكاشير](<mobile_pos/lib/scan/product_scanner_page.dart>) لمنع اعتماد [اختبار منع التكرار](<mobile_pos/test/product_scanner_test.dart>) على بطء ساعة الحائط؛ نافذة الإنتاج 1.2 ثانية لم تتغير.
- تطبيق الإدارة اختُبر بميزاته الحالية؛ تنفيذ الوظائف الجديدة في §4 من المتطلبات الإضافية **ليس ضمن هذا التكليف**.

### مواضع التغيير الأساسية (`file:line`)

| البند | الموضع | التغيير |
|---|---|---|
| 1 | [sale_receiving_safe_accounts.dart:8](<lib/services/sale_receiving_safe_accounts.dart#L8>) | استعلام القبض وحساب الخزنة وباني سطور مشترك |
| 1 | [accounting_autopost_cash_sale_dao.dart:52](<lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L52>)، [accounting_autopost_documents_dao.dart:93](<lib/data/database/daos/accounting_autopost_documents_dao.dart#L93>) | ربط النقد/الآجل الجزئي بالقبض الفعلي |
| 1 | [journal_entry_factory.dart:392](<lib/services/journal_entry_factory.dart#L392>)، [treasury_repository_impl.dart:675](<lib/data/repositories/treasury_repository_impl.dart#L675>) | المحلل نفسه لمسار POS المستقل |
| 1 | [accounting_autopost_delivery_repair_dao.dart:31](<lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart#L31>) | عدم الرجوع لخزنة افتراضية في القنوات المدفوعة قبل التسليم |
| 2A | [pos_payment_dialog.dart:60](<mobile_pos/lib/screens/pos_payment_dialog.dart#L60>)، [api_routes_m1_pos.dart:418](<lib/services/api/routes/api_routes_m1_pos.dart#L418>) | قبول خزنة بنك أو Click للمال الإلكتروني |
| 2D | [wh_item_catalog.dart:10](<lib/services/api/m1_wh/wh_item_catalog.dart#L10>)، [wh_item_catalog.dart:26](<lib/services/api/m1_wh/wh_item_catalog.dart#L26>) | صفحات الهوية وبحث الأصناف والموردين المطبع |
| 2D | [كتالوج الهاتف:7](<mobile_warehouse/lib/store/wh_item_catalog.dart#L7>)، [شراء المستودع:85](<mobile_warehouse/lib/screens/purchase_invoice_page.dart#L85>)، [شراء المستودع:146](<mobile_warehouse/lib/screens/purchase_invoice_page.dart#L146>) | الاستعادة والتنزيل وقراءة حقائق الشراء قبل الإضافة |
| 2D | [الجرد:127](<mobile_warehouse/lib/screens/count_pages.dart#L127>)، [الاستلام:160](<mobile_warehouse/lib/screens/receive_pages.dart#L160>) | اختيار نتيجة البحث بمعرّف الصنف حتى بلا باركود، مع الحفاظ على حصرها بسطور المستند |

أضيف [اختبار الأصناف بلا باركود](<mobile_warehouse/test/barcode_free_document_search_test.dart>) للجرد والاستلام: النتيجة العربية المحلية تفتح إدخال كمية السطر الصحيح بالمعرّف، ولا تُعاد كأنها مسح باركود غير موجود.

## 3 — أوامر الفحص ونتائجه

كل أمر Flutter مرّ بالقفل العام `D:\qa\tools\flutter_serial.ps1`، والحزم من مجلداتها. أوامر HTTP شُغّلت مباشرة بالسكربت الذي يأخذ القفل بنفسه. السجلات تحت `D:\qa\logs\sol3_*`.

- أول اختبار للمحلل المشترك توقف عند استيراد `JournalLine` الناقص `[exit code: 1]`؛ صُحح ثم نجحت الحالات الـ21. [سجل الإعادة](<D:/qa/logs/sol3_receiving_safe_r2.log>).
- أول محاولة j13 استعملت قاعدة صيانة غير موجودة `picpos_qa_http_admin` وفشلت قبل الاختبارات `[exit code: 1]`؛ أُعيدت بقاعدة صيانة QA موجودة. [سجل j13 الناجح](<D:/qa/logs/sol3_j13_runner_r2.log>).
- الجولة الأولى لكل حزمة: التحليل ناجح في الحزم الخمس، والاختبارات فاشلة `[exit code: 1]`: الكاشير انتظار واجهة الموافقة؛ المستودع ترجمة `totals_mismatch`؛ المندوب/الإدارة/عميل API فشل تهيئة cloud بسبب افتراضات `picpos_cloud`/المستخدم `picpos` على **55432** (رفض مصادقة، لا كتابة). ضُبطت الإعادة على `127.0.0.1:55432/picpos_qa_sol3_cloud` بالمستخدم `picpos_test`، دون استعمال 5432/5433. [ملخص الجولة الأولى](<D:/qa/logs/sol3_phone_checks_summary.log>).
- الجولة الثانية للكاشير كشفت اختبار الماسح المعتمد على ساعة الحائط `[exit code: 1]`؛ وللمستودع كشف غياب وسم النتائج المخبأة في مسار الكتالوج الجديد `[exit code: 1]`. صُحح السببان، وأُرسلت إعادة الحزمتين بالكامل، لا حذف أو تجاوز للتأكيدات.
- **HTTP الكامل ناجح:** السكربت المباشر في الأمر أدناه انتهى `EXIT=0`، **56 ناجحاً**، بينها j13 الموسع وj14. [سجل HTTP](<D:/qa/logs/http_e2e_20261116_004118.log>) و[ملخص السكربت](<D:/qa/logs/sol3_all_http_runner.log>). الزمن الفعلي للاختبارات 18:07؛ زمن السكربت 36:40 يتضمن انتظار القفل.
- التشغيل الجامع المطلوب لـQA والبنيوي والمنح والحراس والطباعة انتهى **1484 ناجحاً، 1 متجاوز، 1 فاشل** `[exit code: 1]`: timeout 30 ثانية في حالة DEFECT-022 القديمة أثناء التشغيل المتوازي. لا فشل تأكيد في البنيوي/المنح/الحراس/الطباعة، لكن لا تُعد المجموعة ناجحة؛ أُرسلت إعادة QA متسلسلة والبنيوي مستقلاً، دون تخفيف التأكيدات. [السجل الأول](<D:/qa/logs/sol3_root_checks.log>).

- **QA المتسلسل ناجح:** `flutter test test/qa_e2e --no-pub --concurrency=1 -r expanded` عبر القفل انتهى `EXIT=0`: **490 ناجحاً، 1 متجاوز**، زمن الاختبارات 19:56. [السجل النهائي](<D:/qa/logs/sol3_final_qa_e2e.log>). يشمل جميع الحالات الجديدة وحالة DEFECT-022 التي تجاوزت الوقت في التشغيل الأول.
- **تحليل `lib` للحالة الحالية:** معلومتان معروفتان فقط، لا أخطاء ولا تحذيرات؛ انتهى `[exit code: 1]` بسبب infos، ولا يُوصف بأنه أمر ناجح. الموضعان: [مرتجع الشراء:48](<lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart#L48>) و[مرتجع البيع:84](<lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart#L84>)، كلاهما `use_build_context_synchronously`. [السجل](<D:/qa/logs/sol3_analyze_lib.log>).
- **البوابات الصريحة ناجحة:** **103 ناجحة، `EXIT=0`**: سقف الحجم، جميع اختبارات المنح المذكورة أدناه، بوابتا تغطية الأذونات وgrep، توصيف الطباعة، قراءة المستودع ومشترياته، وحراس مصنع القيد. [السجل النهائي](<D:/qa/logs/sol3_explicit_gates.log>). لم يُرفع أي سقف، وبذرة PG لم تُعدّل في هذه الجولة.
- **حد الشهادة البنيوية:** كل `test/structural` نُفّذ في الأمر الجامع الأول بلا حالة فاشلة، لكن الأمر الجامع نفسه فشل بمهلة QA. أُلغيت إعادة البنيوي المستقلة **قبل بدء Flutter** بعد نجاح QA، التزاماً بموعد التسليم؛ لا ادعاء `EXIT=0` لأمر بنيوي مستقل. فحص سقف الحجم أُعيد مع البوابات الصريحة. أُلغيت أيضاً إعادة التحليل المكررة لأن التحليل أعلاه غطى آخر تعديل في `lib`.

### الحزم — من مجلد كل حزمة

| الحزمة | `flutter test --no-pub` عبر القفل | `flutter analyze --no-pub` عبر القفل | السجل |
|---|---|---|---|
| `mobile_pos` | 227 ناجحاً، 3 متجاوزة، `EXIT=0` | `EXIT=0` | [اختبارات](<D:/qa/logs/sol3_final_mobile_pos_test.log>)، [تحليل](<D:/qa/logs/sol3_final_mobile_pos_analyze.log>) |
| `mobile_warehouse` | 209 ناجحة، 1 متجاوز، `EXIT=0` | `EXIT=0` | [اختبارات](<D:/qa/logs/sol3_final_mobile_warehouse_test.log>)، [تحليل](<D:/qa/logs/sol3_final_mobile_warehouse_analyze.log>) |
| `mobile` | 118 ناجحاً، 1 متجاوز، `EXIT=0` | `EXIT=0` | [اختبارات](<D:/qa/logs/sol3_r2_mobile_test.log>)، [تحليل](<D:/qa/logs/sol3_r2_mobile_analyze.log>) |
| `mobile_admin` | 84 ناجحة، `EXIT=0` | `EXIT=0` | [اختبارات](<D:/qa/logs/sol3_final_mobile_admin_test.log>)، [تحليل](<D:/qa/logs/sol3_final_mobile_admin_analyze.log>) |
| `packages/picpos_api_client` | 189 ناجحة، 1 متجاوز، `EXIT=0` | `EXIT=0` | [اختبارات](<D:/qa/logs/sol3_r2_packages_picpos_api_client_test.log>)، [تحليل](<D:/qa/logs/sol3_r2_packages_picpos_api_client_analyze.log>) |

فشل E2E الإدارة أولاً لأنه توقّع أزرار اعتماد، بينما [منشئ الإنتاج:12](<mobile_admin/lib/screens/approvals_page.dart#L12>) يعطّلها عمداً، و[اختبار السياسة:187](<mobile_admin/test/approvals_page_test.dart#L187>) يثبت منعها افتراضياً. صُحّح [توقع E2E:333](<mobile_admin/test/e2e/admin_app_e2e_test.dart#L333>) ليحمي **القراءة فقط** حتى مع المنحة؛ لم تُفعّل إجراءات مالية، ولم يُحذف اختبار أو يُتجاوز. اختبارات الإجراءات بالمنشئ الاختباري الصريح بقيت كما هي. هذه حدود قائمة في تطبيق الإدارة وليست ميزة اعتماد جديدة بهذه الجولة.

**المتبقي:** إعادة الهاتف كاملة؛ لا رد بنكي للمرتجع ولا أجزاء غير محدودة من القناة نفسها؛ استثناء تصادم/استعادة عداد الرقم المذكور في C؛ لا تصحيح تلقائي لقيود تاريخية مرحّلة (تحتاج مراجعة وعكس/إعادة ترحيل معتمدة إن وُجدت). لم يُشغّل بناء APK أو الاختبار الجامع `flutter test test` أو أمر بنيوي مستقل ناجح؛ كل الاختبارات البنيوية نُفذت في الأمر الجامع الأول كما سبق.

بعد استقرار كل الوظائف، تأكدت من انعدام اتصالات قاعدة `picpos_qa_sol3_cloud` ثم حذفتها على 55432. إعادة اختبارات cloud تتطلب إنشاء قاعدة QA مؤقتة جديدة وضبط `TEST_DB_*` أولاً؛ قاعدة صيانة HTTP القائمة لم تُحذف. `git diff --check` نجح بعد حفظ نهايات الأسطر الأصلية للسجل خارج التعديلات المؤلفة.

الأوامر الأساسية الفعلية:

```powershell
# داخل كل من mobile_pos / mobile_warehouse / mobile / mobile_admin / packages/picpos_api_client
& D:\qa\tools\flutter_serial.ps1 flutter test --no-pub
& D:\qa\tools\flutter_serial.ps1 flutter analyze --no-pub
# متغيرات TEST_DB_* لإعادة مجموعات cloud: 127.0.0.1 / 55432 / picpos_qa_sol3_cloud / picpos_test
& .\tool\pg\run_http_e2e.ps1 -MaintenanceDatabase picpos_qa_phone
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e test/structural test/unit/role_grant_matrix_test.dart test/unit/role_grant_matrix_seeder_agreement_test.dart test/unit/role_grant_preflight_service_test.dart test/unit/role_grants_respect_operator_removal_test.dart test/unit/warehouse_role_grants_test.dart test/unit/api_sales_handler_perm_gates_test.dart test/unit/permission_enforcement_coverage_test.dart test/unit/api_handler_perm_gate_grep_test.dart test/unit/printing_characterization_test.dart test/integration/m1_wh_read_scope_test.dart test/unit/journal_entry_factory_guards_test.dart --no-pub -r expanded
& D:\qa\tools\flutter_serial.ps1 flutter test test/qa_e2e --no-pub --concurrency=1 -r expanded
& D:\qa\tools\flutter_serial.ps1 flutter test test/structural/file_size_ratchet_test.dart test/unit/role_grant_matrix_test.dart test/unit/role_grant_matrix_seeder_agreement_test.dart test/unit/role_grant_preflight_service_test.dart test/unit/role_grants_respect_operator_removal_test.dart test/unit/warehouse_role_grants_test.dart test/unit/api_sales_handler_perm_gates_test.dart test/unit/permission_enforcement_coverage_test.dart test/unit/api_handler_perm_gate_grep_test.dart test/unit/printing_characterization_test.dart test/integration/m1_wh_read_scope_test.dart test/integration/wh_purchase_invoice_test.dart test/unit/journal_entry_factory_guards_test.dart --no-pub --concurrency=1 -r expanded
& D:\qa\tools\flutter_serial.ps1 flutter analyze lib --no-pub
```

## سجل العيوب والعمل المتزامن

فُحص أعلى رقم قبل الإضافة: `073`. حُدثت حالات الهاتف `061` و`062` و`064` إلى «مُصلَح — بانتظار إعادة اختبار»، وأُضيف `074` للمحاسبة و`075` للكتالوج العربي في [سجل العيوب](<.agents/qa/defects_register.md>). لا نزاع ترقيم 064 في الحالة الحالية: المشتريات مسجلة 071. أُبقيت تغييرات `HEAD` للنسخة التجريبية والمنح وسلامة الخادم، والمجلدات غير المتتبعة السابقة، دون إرجاع أو تعديل.

## قائمة إعادة الاختبار على الهاتف الحقيقي — للمالك

- [ ] بناء APK من الحالة النهائية وإعادة اختبار نقد/بطاقة/Click/تحويل/مختلط/آجل؛ عرض المنح، المرجع الناقص والخزنة الناقصة، مجموع الأجزاء، الآجل بلا عميل وحد الائتمان.
- [ ] كاشير أساسي: الآجل والمرتجع مرفوضان بلا موافقة؛ طلب مدير صحيح، اعتماد مرفوض/ملغى، ثم نجاح بإثبات صحيح؛ الكاشير المتقدم والمدير حسب منحتهما.
- [ ] بيع Click/تحويل/بطاقة إلى بنك ثم خزنة Click؛ مختلط على خزنتين مستقلتين؛ SQL: حساب كل ساق هو `safes.linked_account_id`، المبلغ يساوي القبض، وΣمدين=Σدائن. لا يكتفى بفحص التوازن وحده.
- [ ] فصل الشبكة قبل/أثناء غير النقدي: لا طابور دائم، إعادة نفس الطلب بعد ضياع الرد بلا ازدواج؛ النقد الأوفلاين بعد قتل التطبيق وإعادة تشغيله يُصرف مرة واحدة.
- [ ] الإيصال Bluetooth/PDF/طابعة المكتب: الوسائل والمراجع كاملة؛ الرقم المطبوع = الرقم المخزن بعد التصريف، بصيغة الفرع والطرفية؛ جهازان وعدّاد دائم بعد إعادة التشغيل.
- [ ] مرتجع جزئي/كامل/متكرر؛ السبب، النقد/تخفيض الذمة، الكمية المتبقية، SQL للتكلفة الأصلية المجمدة والمخزون والقيد. الرد البنكي غير متاح حالياً.
- [ ] إغلاق وردية يفصل النقد والبنك وClick والآجل؛ مطابقة النقد المتوقع بدرج الخزنة.
- [ ] بحث أسماء عربية لم تُحمّل من قبل، التشكيل/الهمزات/الياء/التاء المربوطة والأرقام العربية، جزء الكود والباركود؛ الكاشير والمستودع والمندوب، وشراء/تحويل/سند/جرد المستودع.
- [ ] تنزيل كتالوج أكبر من 200 صنف، إعادة التشغيل أوفلاين، وسم النتائج المخبأة وعدم تقديم كميات قديمة كأنها حية؛ إلغاء الاقتران يمسح الكتالوج حتى لو كان تنزيل قيد التنفيذ.
- [ ] محددات مخازن/عملاء/موردين/خزن طويلة: بحث وتحديد، لوحة مفاتيح، RTL/LTR وخط 0.85 و1.0 و1.3 بلا قص أو overflow.
