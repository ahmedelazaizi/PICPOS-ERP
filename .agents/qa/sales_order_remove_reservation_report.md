# إزالة حجز المخزون عند اعتماد طلب البيع (قرار الشركة 24/11/2026، ب-1)

المرجع: `company_reply3_impact_analysis.md` §1-ب-1 و§5؛ نص القرار `D:\qa\company_reply_3\ans.txt:224,258`. التزام مستقل بموافقة المالك. **بلا** Drift ولا build_runner ولا حذف عمود/جدول ولا ترحيل مخطط ولا pubspec ولا تغيير مزامنة. لا commit ولا push؛ لم تُفتح قاعدة المالك. الأساس: `566fbd1d`، ولم يُعكَس منه شيء.

## 1. ما حُذف

| الملف | الحذف |
|---|---|
| `lib/data/database/daos/sales_orders_dao.dart` | فرع الحجز عند الانتقال إلى confirmed، وفرع التحرير عند الخروج منه، و`reserveStockForOrder` (لا مستدعٍ، تحققت بالبحث في كل `*.dart`)، وتحرير الحجز قبل `createSalesInvoice` في `convertSOToInvoice`. |
| `lib/data/database/daos/inventory_dao.dart` | `reserveStock` و`releaseStock` (80 سطراً). بحثت في `lib/` و`test/` وكل شجرة المشروع (`mobile/` و`packages/` ضمنها) فلم يبقَ لهما أي مستدعٍ حقيقي بعد حذف مستدعيّ الـDAO (الذكر الوحيد: نص حارس `delivery_note_draft_test.dart:578` وتعليق في `exchange_repository_impl.dart`). `releaseReservation(s)` للطاولات/التقسيم **لم تُمسّ** (دوال أخرى). |
| `sales_order_form_cards.dart` | ملاحظة «يُحجز المخزون عند اعتماد الطلب…» (مع المفتاح `so_stock_note`). |
| `sales_order_form_picpos.dart` | رسالة الاعتماد صارت `tr('تم اعتماد الطلب.')` (مفتاح قائم في `en.json`). |
| `assets/i18n/en.json` | حُذف مفتاحان يتيمان (سطران) كانا للعبارتين؛ لم أُضف مفاتيح. لا حارس يتيم، وحارس «كل مفتاح في lib موجود» ناجح. |

تعليقات حُدّثت: رأس `api_sales_order_status.dart`، رأس `sales_order_form_picpos.dart`، `sales_order_flow.dart:5`، وتعليق في الـDAO. وضعت تنبيهاً في رأس `sales_order_reservation_fix_report.md`.

## 2. ما بقي (عمداً)

- من `566fbd1d`: تحقق الانتقال على المضيف (400/404/409)، التحديث الشرطي ضد التحويل المكرر في `convertSOToInvoice`، وحارس الصلاحية بثابت واحد `kSalesOrderApprovePermission` (3 حالات، ناجحة).
- شرط خصم البيع `(quantity - COALESCE(reserved_quantity, 0)) + $quantity >= 0` في `inventory_dao.dart` (آمن بعد التصفير) — ويثبّته حارس بنيوي جديد. وفحص الاستبدال `exchange_repository_impl.dart:524-527` وعروض «المحجوز» (بطاقة الصنف، `wh_read_handlers.dart`، `api_get_documents.dart`) تعرض القيمة (صفراً).
- العمود `reserved_quantity` (ومرآة `location_stock`) في المخطط كما هما. تعليق العمود في `inventory_tables.dart:126` («المحجوزة لطلبات البيع») لم أغيّره كي لا ألمس ملف جداول Drift؛ صار قديماً لفظياً فقط.
- التحقق من توفر المخزون عند إصدار الفاتورة كما هو (`createSalesInvoice` لم يُمسّ).

## 3. تصفير البيانات القائمة

- الدالة `zeroSalesOrderReservationsOnce()` في `lib/data/database/database_startup_data_repairs.dart` (ملحق جزئي موجود، فلا استيراد جديد في `database.dart`)، تُستدعى من `_scheduleDeferredTasks` في `database_startup.dart` داخل `try/catch` غير قاتل.
- تنفّذ `UPDATE inventory_balances SET reserved_quantity = 0 WHERE reserved_quantity <> 0` ثم الأمر نفسه على `location_stock` (محمي بـ`try`: الجدول اختياري).
- **تعمل على المضيف/المستقل فقط**: تخرج بـ`-1` إن كان `network_mode` = `client` أو `mirror`، فلا تلمس العلم.
- العلم `so_reservation_zeroed_done` (في `settings`) يُضبط بعد نجاح التصفير فقط؛ وإن فشل تحديث الأرصدة يُعاد في الإقلاع التالي.
- السجل (`DiagnosticLogger` وسم `SO-RESERVATION-ZEROED`) يحمل عددين: صفوف `inventory_balances` وصفوف `location_stock`؛ بلا أسماء ولا كميات.
- **كيف يُتحقق على قاعدة حقيقية:** `SELECT COUNT(*) FROM inventory_balances WHERE reserved_quantity <> 0` ⇒ 0 بعد أول إقلاع، وسطر `SO-RESERVATION-ZEROED` في سجل التشخيص، و`SELECT value FROM settings WHERE key='so_reservation_zeroed_done'` ⇒ `true`. (لم أفتح قاعدة المالك؛ لم يُجرَّ هذا الفحص على بياناتها.)
- ملاحظة: `ScenarioWorld.create()` يشغّل الإقلاع المؤجَّل فعلاً فيضبط العلم على القاعدة الفارغة؛ لذلك يعيد اختبار التصفير ضبطه لمحاكاة قاعدة قديمة.

## 4. الاختبارات (بوابة رسمية `run_full_gate.ps1`، تحت العلامتين)

**فشل أولاً:** استبدلت مؤقتاً `sales_orders_dao.dart` و`inventory_dao.dart` بنسخة `HEAD` وشغّلت `sales_order_reservation_convert_test.dart` الجديد: نجح 2 وفشل 10 (مثلاً اعتماد 10.000 يترك محجوزاً 10.000 بدل 0.000)، ثم أعدت ملفاتي (تحققت أن الفرق هو نفسه).

| الملف | الحالة |
|---|---|
| `test/scenarios/sales_order_reservation_convert_test.dart` | أُعيدت كتابة الحالات العشر القديمة كلها وصارت **12**: (أ) اعتماد بلا تغيير/قيد/حركة، (ب) إلغاء المعتمد، (ج) اعتماد→إلغاء→اعتماد، sent، اعتماد فوق المتاح، (د) 10.000/6.000 ⇒ 4.000 وCOGS 360.000 وفشل 5.000/6.000 بـ«غير كافية» بلا أثر، (هـ) 8.000+8.000 على 10.000: الأول ينجح ويبقى 2.000 والثاني يفشل عند الفاتورة، (و) تحويل مكرر، (ز) كسري 1.400 (COGS 35.000) و0.600. |
| `test/integration/sales_order_status_host_test.dart` | 4 من 8 أُعيدت (اعتماد/إلغاء بلا حجز؛ فوق المتاح ⇒ 200 بدل 409؛ طلبان 7+4 ⇒ 200؛ اعتماد-إلغاء-اعتماد) والأربعة الباقية (403، انتقال من مفوتر 409، 404، 400) كما هي. (الوثيقة قدّرت 6 من 8؛ العدّ الفعلي لما يحمل منطق حجز: 4.) |
| `test/scenarios/qa_sales_order_flow_test.dart` | حالتان مُعدّلتان من 8 (مسودة→مؤكد→ملغي بلا حجز ومخزون 50.000؛ مؤكد→فاتورة). |
| `test/widget/sales_order_form_b2_b4_test.dart` | حالة واحدة صارت تتحقق من غياب نص الحجز (ليست ضمن العدّ الأصلي). |
| `test/integration/so_reservation_zeroing_test.dart` (جديد، 4) | (ح1) محجوز 6.000/كمية 10.000 ⇒ 0.000/10.000 والتشغيل الثاني `-1` بلا أثر؛ (ح2) client وmirror لا يعملان ولا يضبطان العلم؛ (ح3) مرآة `location_stock`؛ (ح4) بنيوي: الإقلاع المؤجَّل يستدعي الدالة. |
| `test/structural/sales_order_no_reservation_guard_test.dart` (جديد، 3) | غياب `reserveStock/releaseStock/reserveStockForOrder` في `lib`، وخلوّ `sales_orders_dao.dart` من `reserved_quantity`، وبقاء شرط الخصم. |

النتائج بالأرقام (نجحت كلها تحت picpos **وdefault**): reservation_convert +12، host +8، qa_sales_order_flow +8، zeroing +4، `test/structural` كاملاً +943 (فيه `file_size_ratchet` وحارس الحجز الجديد)، `sales_order_form_b2_b4` +21، `sales_order_form_picpos` +23، `sales_order_quotation_draft` +20، `sales_order_approve_permission_guard` +3، `delivery_note_draft` +45، `cogs_by_inventory_type` +9، `stock_adjustment_by_type` +2، `consistency_invariants` +52، `defects_batch2_regression` +13، `recipe_return_leftovers` +10، `picpos_bookings_retired_surfaces` +31، `startup_oneshot_flags` +3، وستة ملفات `sales_invoice_*` للواجهة (10+4+3+2+11+22).

- `flutter analyze lib`: ملاحظتان معروفتان فقط (`purchase_returns_picpos_logic.dart:48` و`sales_returns_picpos_logic.dart:84`).
- حجم الملفات: لم أرفع أي قيمة في `file_size_baseline.txt`؛ `database_startup.dart` زاد 6 أسطر ضمن هامشه المسجَّل.
- `tool/pg/run_http_e2e.ps1` (PG 127.0.0.1:55432): نجح +64، EXIT=0 (`D:\qa\logs\http_e2e_20261124_132359.log`).

## 5. ما لم يتحقق

- **وضع عميل الشبكة والمرآة**: لم يُشغَّل فعلياً. ما أثبتّه أن الدالة لا تعمل على `client`/`mirror` وأن التصفير ينتقل بمزامنة الأرصدة (`inventory_balance_sync_strategy.dart:94`) استناداً إلى قراءة الكود لا إلى تشغيل مزامنة.
- مزامنة الأرصدة بعد التصفير بين مضيف وعميل حقيقيين، وPG مضيفاً للتصفير (الاستعلام معياري ولم يُشغَّل على PG إلا عبر مسار e2e إن مرّ بالإقلاع).
- قاعدة المالك (لم تُفتح) وهاتف.
- حذف الطلب على المضيف `DELETE /api/sales-orders/<id>` ما زال بلا فحص حالة (مخالفة `wf:62` قائمة سابقاً وخارج هذا النطاق).
- الشاشة القديمة `SalesOrdersScreen`: لم أراجع نصوصها؛ البحث لم يجد فيها عبارة حجز.
- لم أحدّث الوثائق الأخرى (`spec` المذكورة في التحليل) إذ لا توجد في `docs/` مطابقات؛ إن كانت في مسار آخر فهي خارج ما بحثت.

## 6. ملفات غيري لم أمسّها

ملفات المالك غير المتعقَّبة و`docs/plans/scale_label_2026-11-03/scale_label_preview.pdf`، وملفات سند الصرف/الأوراق التجارية (`treasury_voucher_dao.dart` وغيرها). `en.json` مشترك: لم أعدّله إلا بحذف السطرين الخاصين بي.
