# المرحلة 1 — حواجز API والإدخال

## قائمة التحقق
- ⚠ (1) SP-23 — تنفيذ الرفض الدائم اكتمل: ردود 422 برمزي `INSUFFICIENT_STOCK` و`ZERO_COST_BLOCKED` وتصنيفها إلى dead-letter. نجحت اختبارات الرفض ومسار idempotency الموجب؛ بقي فشل واحد في اختبار oversell المسموح، موضح أدناه، ولم ألمس DAO المحجوز.
- ✓ (2) UI-14 — رفض الأسعار السالبة برسالة حقلية، والسعر صفر مسموح؛ أضيفت حواجز insert/update بالـDAO.
- ✓ (3) فرق الإقفال — عنوان السبب يستخدم إشارة القناة الحاكمة، بينما حدّ طلب السبب بقي بالقيمة المطلقة.
- ✓ (4) UI-17 — تصنيفات التدفق المعروفة مترجمة، مع إبقاء أسماء التصنيفات المجهولة كما هي.
- ✓ (5) تباين ملخص الإقفال — الملصقات تستخدم ألوان النص/الحقل من سمة PicPos في الفاتح والداكن.

## SP-23: السلوك والتنبيه المتبقي
رفض نقص المخزون الصادر من `adjustStock` أصبح استثناءً مميزاً ورسالة 422 ذات رمز `INSUFFICIENT_STOCK`. رفض التكلفة الصفرية يُرجع 422/`ZERO_COST_BLOCKED`. يطابق العامل الرمزين والرسالة العربية القديمة كأخطاء دائمة، قبل مسار التعارض العام، ويحفظها في dead-letter بدلاً من إعادة المحاولة أو اعتبارها نجاحاً. لم أستخدم 409.

الأمر `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/server_client/sp23_api_sales_test.dart -RunSkipped` أعاد حرفياً:
```text
00:04 +1 -1: SP23 API permits oversell when server policy explicitly allows it [E]
  Expected: <200>
    Actual: <422>
00:10 +5 -1: Some tests failed.
[AUDIT-SP23-IDEM] statuses=200/200 rows=1
```
السبب: الاختبار يضبط `stock_shortage_policy=allow_negative`، لكن `postSale` يستدعي `db.createSalesInvoice` من دون تمرير `allowNegativeStock`؛ قيمة المعامل الافتراضية `false` في [sales_mutations_dao.dart](<lib/data/database/daos/sales_mutations_dao.dart>) تصل إلى `adjustStock` وتنتج 422. هذا ضمن منطقة السلوك المحجوزة (`enable_negative_sales`/أعلام المخزون السالب)، فلم أغيّرها. اختبار idempotency الموجب في الملف نفسه أعاد `statuses=200/200 rows=1`. يلزم مالك ذلك المسار ليحسم العلاقة بين إعداد الخادم ومعامل DAO ثم يعيد الاختبار.

## نتائج التحقق
الأوامر والنتائج الناجحة:

```text
. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/unit/offline_sync_sales_rejection_test.dart
00:02 +2: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase1/api_and_input_guards/product_price_validation_test.dart
00:02 +3: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase1/api_and_input_guards/signed_shift_diff_test.dart
00:00 +1: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase1/api_and_input_guards/cash_flow_category_label_test.dart
00:00 +1: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase1/api_and_input_guards/shift_summary_contrast_test.dart
00:01 +2: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/unit/excel_import_products_rerun_test.dart
00:13 +7: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/security/sync_unique_conflict_test.dart
00:00 +4: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/structural/file_size_ratchet_test.dart
00:00 +1: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/structural/dark_mode_guard_test.dart
00:00 +3: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/structural/i18n_coverage_test.dart
00:06 +1: All tests passed!

. D:\qa\luna_tools.ps1; flutter analyze lib/data/database/daos/inventory_dao.dart lib/data/database/daos/product_crud_dao.dart lib/data/database/daos/product_barcode_units_dao.dart lib/domain/models/quick_sale_policy.dart lib/domain/models/quick_sale_shift_variance.dart lib/presentation/products/widgets/product_form.dart lib/presentation/widgets/dialogs/add_product_dialog.dart lib/presentation/widgets/dialogs/product_form_helpers.dart lib/presentation/screens/products/widgets/product_edit_dialog.dart lib/presentation/pos/dialogs/quick_add_product_dialog.dart lib/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart lib/presentation/shift_close_picpos/widgets/shift_closing_summary_label.dart lib/presentation/treasury_picpos/screens/treasury_picpos_screen.dart lib/services/api/api_errors.dart lib/services/api/api_sales_handler.dart lib/services/offline_sync_worker.dart lib/services/offline_sync_worker/offline_sync_worker_drain.dart
Analyzing 17 items...
No issues found! (ran in 43.8s)

. D:\qa\luna_tools.ps1; flutter analyze test/unit/offline_sync_sales_rejection_test.dart test/phase1/api_and_input_guards/product_price_validation_test.dart test/phase1/api_and_input_guards/signed_shift_diff_test.dart test/phase1/api_and_input_guards/cash_flow_category_label_test.dart test/phase1/api_and_input_guards/shift_summary_contrast_test.dart
Analyzing 5 items...
No issues found! (ran in 7.4s)

. D:\qa\luna_tools.ps1; flutter analyze lib/presentation/widgets/dialogs/add_product_dialog.dart lib/presentation/widgets/dialogs/product_form_helpers.dart
Analyzing 2 items...
No issues found! (ran in 7.6s)

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase1/api_and_input_guards/product_price_validation_test.dart
00:03 +3: All tests passed!

. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/structural/file_size_ratchet_test.dart
00:00 +1: All tests passed!
```

اختبارات الإقفال/الوردية والمنتجات ذات الصلة شُغّلت ملفاً ملفاً بواسطة `Invoke-FlutterTest`؛ نجحت الاختبارات غير المتخطاة، وأُعيد اختبار Excel منفرداً بعد عارض DLL عابر ونجح. تخطّى المشغّل افتراضياً اختباري التدقيق اللذين يعلنان `pending owner approval` ([shift_close_audit_matrix_test.dart](<test/audit_repro/shift_close/shift_close_audit_matrix_test.dart>) و[f12_shift_close_api_test.dart](<test/audit_repro/server_client/f12_shift_close_api_test.dart>)). شغّلت اختبار Excel مباشرةً مرة للتشخيص، وفشل بسبب عدم تحميل `sqlite3_initialize` من `build/native_assets/windows/sqlite3.dll`؛ بعد إعادة التشغيل بالأداة المعتمدة نجح `+7`، لذلك لا أعدّ الفشل المباشر نتيجة كود.

تحقق JSON: الأمر `. D:\qa\luna_tools.ps1; Get-Content -Raw assets/i18n/en.json | ConvertFrom-Json | Out-Null; Write-Host 'en.json parses successfully'` أعاد `en.json parses successfully`. ظهر في اختبار تصنيفات التدفق تحذير harness `Missing English catalog entry: مبيعات` لأن الاختبار يستبدل catalog بمفاتيح قليلة؛ مفتاح `مبيعات` موجود في ملف الإنتاج.

## TDD والتغييرات
- اختبار السعر بدأ أحمر قبل إضافة الدالة (`Member not found: 'ProductFormHelpers.validateNonNegativePrice'`)، ثم صار أخضر مع اختبار الحقل المرئي وقبول الصفر ورفض sale/cost/special/wholesale في DAO. تشمل الحواجز أيضاً سعر الكيلو ووحدات التعبئة.
- اختبار الإشارة بدأ أحمر قبل إضافة دالة القناة الموقّعة؛ صار أخضر للعجز والفائض وقناة البنك الحاكمة، مع اختبار مفاتيح العنوان. نُقل المنطق الجديد إلى [quick_sale_shift_variance.dart](<lib/domain/models/quick_sale_shift_variance.dart>) حتى لا يزداد الملف الكبير.
- اختبار التسمية بدأ قبل وجود `cashFlowCategoryLabel`، وصار أخضر للمرتجع والمبيعات والعملاء/الموردين وfallback. بقيت تسميات `customer_payment` و`supplier_payment` الأصلية.
- اختبار التباين كشف أولاً `Bad state: No element` لغياب `Scaffold` في شجرة الاختبار؛ أُصلحت الشجرة، ثم نجح قياس الفاتح والداكن.
- حواجز الأسعار في [product_crud_dao.dart](<lib/data/database/daos/product_crud_dao.dart>) و[product_barcode_units_dao.dart](<lib/data/database/daos/product_barcode_units_dao.dart>) تمنع القيم السالبة عند الإدخال والتحديث. فحصت مسار Excel: `ExcelService.importProducts` يصل إلى `DriftProductRepository.insertProduct` ثم `db.insertProduct`؛ ومسار API المنتج يستخدم DAO نفسه. اختبار Excel rerun مرّ بعد إعادة التشغيل بالأداة المحددة.

## الملفات والحدود
أُجريت الفروق الإنتاجية والاختبارات المطلوبة في ملفات API/worker وDAO ونماذج المنتج وحوار الإقفال وشاشة الخزينة، مع اختبارات مرحلة 1 وملف الترجمة. الفروق الخاصة بالمهمة قورنت بنسخ `Backup-ForTask phase1-api-guards`؛ لا commits أو resets أو استعادة أو حذف تغييرات. لم أشغّل PicPos أو أستخدم الفأرة.

مقارنة [inventory_dao.dart](<lib/data/database/daos/inventory_dao.dart>) بنسخة المهمة أظهرت أيضاً حذفاً متزامناً لدالتي `getReturnedQuantityForInvoiceItem` و`getReturnedQuantitiesForInvoice` بعد النسخ الاحتياطي. هذان الحذفان ليسا من تغييري، فتركت الملف كما هو وأبلغ عنهما بدلاً من إرجاعهما.

## نقاط التحقق المرحلية والمخاطر
- Checkpoint SP-23: رمزا 422 وتصنيف dead-letter نجحا؛ بقي فشل oversell السالب في مسار DAO المحجوز.
- Checkpoint UI-14: helper/الحقل/DAO، صفر مسموح، واختبار Excel/API-path inspection.
- Checkpoint فرق الإقفال: الإشارة للعنوان فقط؛ حد السبب مطلق.
- Checkpoint UI-17: ترجمة المعروفة وfallback خام.
- Checkpoint contrast: اجتاز Light/Dark دون تعديل baseline.

المخاطر المتبقية: فشل oversell السابق أعلاه، وحذف دالتي إرجاع المخزون المتزامن المذكور. لا تراجع مطلوب؛ أقل خطوة تالية هي أن يعالج مالك [sales_mutations_dao.dart](<lib/data/database/daos/sales_mutations_dao.dart>) تمرير/قرار سياسة السماح السالب، ثم يعاد اختبار SP-23.

- [2026-11-01 13:07] Checkpoint final SP-23: stock/zero-cost 422 and outbox dead-letter tests passed; -RunSkipped suite still has the one allow-negative oversell failure documented above.
- [2026-11-01 13:07] Checkpoint final UI-14: product form widget error, zero acceptance, DAO guards, Excel rerun and production analyzer passed; file-size ratchet passed after extraction.
- [2026-11-01 13:07] Checkpoint final signed variance: negative deficit and positive surplus titles verified, absolute threshold unchanged; signed unit test passed.
- [2026-11-01 13:07] Checkpoint final UI-17: return and known category translations plus raw fallback passed; i18n coverage passed.
- [2026-11-01 13:07] Checkpoint final contrast: light/dark contrast test, dark-mode guard, and file-size ratchet passed.
- [2026-11-01 13:10] Checkpoint UI-14 follow-up: added save-time guard for base, platform, wholesale, kilo and packaged-unit prices; final product_price_validation_test, file_size_ratchet_test and analyze for add_product_dialog/product_form_helpers all passed.