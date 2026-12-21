# PGFIX-1 — تقرير التسليم

- النطاق: ثمانية ملفات اختبارات PostgreSQL؛ لم يُشغّل PostgreSQL ولم يُغيّر أي حارس إنتاجي.
- خط الأساس: الفرع `lane/pgfix1` والرأس `aba9f78e`؛ الشجرة نظيفة عند البدء. سجل المقارنة يبيّن فشل الملفات في النسخة السابقة والرأس الحالي.
- التشخيص: نقص صلاحيات الأدوار، واسم دور غير مزروع في مدخل إعداد المقر، وتعارض اختبار التعديل مع سياسة الفاتورة الصادرة، وقياس زمن متأثر بالحمل.
- التغيير: ستة ملفات اختبارات فقط؛ منح الأدوار الصلاحيات القائمة اللازمة، وتصحيح اسم الدور والتحقق منه، والتحقق من نجاح المرتجع قبل اختبار الحارس. لم يُحذف اختبار ولم يُخفّف تأكيد.
- التحقق: التحليل دون أخطاء؛ تشغيل الملفات الثمانية دون تفعيل `pg` تخطاها؛ الاختبارات الهيكلية نجحت مع حالات متخطاة. اختبار PostgreSQL الفعلي مؤجل للقائد، ولا يُستنتج نجاحه من التحليل أو التخطي.

| الملف | السبب بالأدلة وما تغيّر | التحقق |
|---|---|---|
| `test/audit_repro/sales_purchases/e_pg_parity_audit_test.dart` | السجل: `pos_payment_credit`؛ أُضيفت مع `pos_return` للمرتجعات وأُبقيت `voidPaidInvoice`. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/phase1/edit_guard_live_path/edit_guard_live_path_pg_test.dart` | السجل: `pos_return`؛ أُضيفت للدور مع تأكيد نجاح المرتجع. **تنبيه:** `sales_repository_impl.dart:717-718` يرفض تعديل الفاتورة تحت `locked` قبل حارس المرتجع المتوقع؛ قد يفشل الاختبار بعد الإصلاح، ويلزم قرار القائد بشأن التغطية. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/phase1/returns_cap/returns_cap_pg_test.dart` | السجل: `pos_return`؛ أُضيفت للدور المشترك بين الاتصالين. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/phase4/credit_void/credit_void_after_receipt_pg_test.dart` | السجل: `pos_payment_credit`؛ أُضيفت للدور. **تنبيه:** `sales_actions_dao.dart:176-179` يرفض إلغاء الفاتورة تحت `locked`؛ قد يظهر فشل تالٍ لأن الاختبار يتوقع الإلغاء. يلزم قرار القائد بشأن التغطية. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/phase6/postings/settlement_sales_discount_postings_pg_test.dart` | السجل: `pos_discount`؛ أُضيفت للدور. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/phase1/edit_reversal_live_path/edit_reversal_live_path_pg_test.dart` | يتوقع نجاح تعديل فاتورة صادرة. `invoice_edit_policy.dart:6-10,52-71` يسجل إلغاء `open` عمداً؛ `schema_201_spec_v2.md:682` يوثق قرار الشركة، وقرار المحاسب للمرتجعات بتاريخ 2026-12-19 يطلب قيوداً عكسية مع حفظ الأصل. لم نجد النص الحرفي «تعديل فاتورة صادرة» في ملفات `decisions_v6`؛ لا ننسب هذا النص للقرار الأخير. لم يُغيّر الاختبار: يلزم قرار القائد بشأن استبدال تغطيته بمسار تصحيح مسموح أو تقرير معالجة السلوك الملغى. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/integration_pg/first_run_hq_pg_test.dart` | المدخل يمرر `Cashier` دون رقم، بينما `database_seeder_postgres.dart:185-190` يزرع `كاشير` و`server_setup_writer.dart:355-359` يبحث بالاسم ثم الرقم. الواجهة `step_users_hq.dart:200-210` تختار الدور، و`first_run_finish_server.dart:62-71` تمرر الاسم والرقم؛ الدليل يشير إلى مدخل اختبار ناقص لا إلى عيب في المسار المعتاد. غُيّر الاسم إلى `كاشير` وأضيف تأكيد الدور. | تحليل وتخطي؛ PG لم يُشغّل |
| `test/integration_pg/pg_schema_parity_integration_test.dart` | السجل 2031ms مقابل `lessThan(2000)` على جهاز محمّل: زمن التشغيل غير حتمي. الاسم يذكر 500ms والحد الفعلي 2000ms. لم يُغيّر الحد أو الاسم؛ المقترح تسخين قبل القياس أو أخذ أقل ثلاث محاولات بعد تحديد ما إذا كان المراد قياس البدء البارد، لا رفع الحد بلا مبرر. | تحليل وتخطي؛ PG لم يُشغّل |

## التحقق المنفذ

- `D:\qa\tools\flutter_serial.ps1 dart analyze lib` متبوعاً بمسارات الملفات الثمانية أعلاه: الخروج 0، صفر أخطاء و9 ملاحظات `info` في ملفات أخرى.
- `D:\qa\tools\flutter_serial.ps1 flutter test --no-pub` متبوعاً بمسارات الملفات الثمانية أعلاه: الخروج 0؛ `All tests skipped`، أي ليس تحققاً سلوكياً من PostgreSQL.
- `D:\qa\tools\flutter_serial.ps1 flutter test --no-pub test/structural`: الخروج 0، `+1236 ~7`؛ حارس APK أفاد بعدم وجود APK مبني.
- `D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-lanes\pgfix1 -Base aba9f78e -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` بلا `-Fix`: الخروج 0، `FAIL=0 WARN=1`؛ التحذير عن عمليتَي Dart/Flutter قائمتين على الجهاز. استُخدم `TEMP` داخل الشجرة للملفات المؤقتة للمدقق.
- `git diff --check` نجح؛ `git ls-files --eol` أظهر `i/lf w/lf` للملفات الستة المعدلة.

## أوامر القائد للتحقق الفعلي

يضبط القائد `PG_TEST_DSN` إلى قاعدة اختبار مصرح بها ومعزولة ذات بادئة `picpos_qa_conam_`؛ تُشغّل الملفات تسلسلياً، ولا تُستخدم قاعدة إنتاجية. بعض هذه الاختبارات يحتفظ بأسباب تخطٍّ داخلية، و`--run-skipped` يتجاوزها أيضاً؛ يجب مراعاة موافقة المالك المذكورة فيها.

```powershell
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/audit_repro/sales_purchases/e_pg_parity_audit_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/phase1/edit_guard_live_path/edit_guard_live_path_pg_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/phase1/returns_cap/returns_cap_pg_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/phase4/credit_void/credit_void_after_receipt_pg_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/phase6/postings/settlement_sales_discount_postings_pg_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/phase1/edit_reversal_live_path/edit_reversal_live_path_pg_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/integration_pg/first_run_hq_pg_test.dart
flutter test --no-pub --tags pg --run-skipped --concurrency=1 test/integration_pg/pg_schema_parity_integration_test.dart
```
