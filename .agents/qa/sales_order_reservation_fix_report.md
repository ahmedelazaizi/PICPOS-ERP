# إصلاح عيبي طلب البيع والحجز (DEFECT-110 و DEFECT-111)

> **تنبيه (24/11/2026):** أُزيل حجز المخزون عند اعتماد طلب البيع بقرار الشركة (ب-1). ما يخصّ الحجز والتحرير أدناه **تاريخي وملغى**؛ والباقي من هذا الإصلاح: التحديث الشرطي ضد التحويل المكرر وتحقق الانتقال على المضيف وحارس الصلاحية. انظر `sales_order_remove_reservation_report.md`.

المرجع: مراجعة خارجية §1-هـ و§2-ح، ومواصفة المخطط 201 الملحق أ (أ-2، أ-3). **لا مساس بالمخطط**: لا Drift ولا build_runner ولا أعمدة/جداول/ترحيل/pubspec/مزامنة. لا commit ولا push.

## 1. العيب الأول: التحويل يخصم قبل تحرير الحجز (DEFECT-110)

**السبب.** في `convertSOToInvoice` كان `createSalesInvoice` (الذي يخصم المخزون) يُنفَّذ أولاً (`sales_orders_dao.dart:295-312` قبل الإصلاح) ثم يُحرَّر الحجز (`:314-330`). وشرط الخصم الذرّي يطرح المحجوز: `(quantity - COALESCE(reserved_quantity,0)) + delta >= 0` (`inventory_dao.dart:572`). فطلب معتمَد حجز كل المتاح (available = 0) يُرفض بـ«الكمية المتوفرة … غير كافية» (`inventory_dao.dart:585`) رغم أن الكمية موجودة ومحجوزة له.

**الإصلاح** (`lib/data/database/daos/sales_orders_dao.dart`):
- إن كانت حالة الطلب `confirmed` يُحرَّر حجزه (`releaseStock` بكمية كل بند = ما حجزه `reserveStock` عند الاعتماد، لا أكثر) **قبل** `createSalesInvoice` وداخل `transaction` نفسها. فإن لم تكفِ الكمية فعلاً يفشل الخصم بالرسالة نفسها وترجع المعاملة كلها ومعها التحرير.
- حذف التحرير القديم بعد الفاتورة (كان سيحرّر مرتين).
- ربط الفاتورة صار تحديثاً شرطياً (أ-3): `WHERE id=? AND status=<المقروءة> AND converted_to_invoice_id IS NULL`؛ وإن كان `rowsAffected = 0` يُرمى «تم تحويل طلب البيع مسبقاً» فيرجع كل شيء. (التحويل المكرر المتسلسل يبقى يعيد الفاتورة نفسها كما كان، لأن اختبارات قائمة تعتمد ذلك.)
- `updateSalesOrderStatus`: أي خروج من `confirmed` يحرّر الحجز (كان فقط إلى `cancelled`/`draft`؛ فالانتقال confirmed→`sent` القديمة كان يترك الحجز ثم يتضاعف عند إعادة الاعتماد: اختبار 7ب).
- clamp في `releaseStock` قائم وتم التحقق منه (`inventory_dao.dart:1468-1469`: `clamp(0.0, infinity)`)؛ لا reserved سالب.

**إلغاء بعد التحويل:** حالة الطلب بعد التحويل `delivered` و`updateSalesOrderStatus` يرفض أي انتقال منها (قائم) فلا تحرير مزدوج (اختبار 4ب).

## 2. العيب الثاني: الخادم يعتمد بلا حجز (DEFECT-111)

**السبب.** `PUT /api/sales-orders/<id>/status` (`lib/services/api/data/api_data_documents.dart:242-257` قبل الإصلاح؛ المسار في `api_routes_write.dart:187`) كان يكتب `status` فقط: بلا تحقق انتقال ولا حجز، وبصلاحية `sales_edit`.

**الإصلاح.**
- ملف جديد صغير `lib/services/api/data/api_sales_order_status.dart` (لا زيادة على `api_data_documents.dart` الذي بقي تحت 30KB): `changeSalesOrderStatusOnHost` يتحقق من الحالة (400) ووجود الطلب (404) والانتقال بجدول `salesOrderTransitionAllowed` نفسه المستعمل في الواجهة (409)، ثم ينفّذ `AppDatabase.updateSalesOrderStatus` = **مسار الواجهة المحلية نفسه**: يحجز عند confirmed، ويحرّر عند مغادرته، في معاملة واحدة مع كتابة الحالة.
- **قاعدة الكمية (ب-1 مفتوحة):** لم تُفرض سياسة جديدة. سلوك الواجهة القائم: `reserveStock` **يرفض** إن كان `available = quantity − reserved` أقل من المطلوب (لا حجز جزئي)، ويتخطى بصمت إن لم يوجد سطر رصيد للمستودع. المضيف الآن مثلها حرفياً؛ الرفض 409 والطلب يبقى بحالته.
- المعالج في `api_data_documents.dart` صار يستدعي الدالة ويبثّ `broadcast('sales_orders')` عند 200 فقط (عدد استدعاءات البث في الملف كما هو).

**الصلاحية: مُبقاة `sales_edit`.** الكود `sales_orders_approve` غير معرَّف في `PermissionCodes` ولا `masterList` ولا البذرة (بحث: يظهر فقط في تعليق `sales_order_form_picpos.dart:71`). فلم يُضَف. الثغرة **ما زالت مفتوحة جزئياً**: من يملك `sales_edit` يعتمد (لكن الآن بحجز وتحقق حقيقيين).

## 3. ما يلزم لاحقاً لصلاحية `sales_orders_approve` (خطوة P1)

1. إضافة الكود إلى `PermissionCodes` و`masterList` و`role_grant_matrix*` والبذرة معاً (اختبار التطابق)، ومنحه لمدير النظام ومدير الفرع فقط (م-12)، وأدراجه في `permission_enforcement_registry` أو إثبات إنفاذه في `lib/presentation` أو `lib/core` وإلا `knownUnenforced`.
2. تبديل **سطرين**: `kSalesOrderApprovePermission` في `lib/services/api/data/api_sales_order_status.dart` (سطر `const String kSalesOrderApprovePermission = PermissionCodes.salesEdit;`) و`kExpectedSalesOrderApprovePermission` في `test/support/sales_order_approve_permission.dart` إلى `sales_orders_approve`. حارس `test/unit/sales_order_approve_permission_guard_test.dart` **يفشل عمداً** إن عُرِّف الكود في `masterList` ولم يُبدَّل الثابتان.
3. بوابة الصلاحية الحالية واحدة لكل الانتقالات (`putSalesOrderStatus`). المواصفة (أ-2) تقضي بـ`sales_orders_approve` عند confirmed وعند مغادرته، و«إرجاع إلى مسودة» تحتها، أما الانتقالات الأخرى (مسودة→ملغي) فتبقى تحت `sales_edit`: يلزم حينئذ بوابتان في المعالج حسب الانتقال، وإضافة اختبار 403 لكاشير/محاسب ولمدير فرع 200.
4. من خارج نطاق هذا الإصلاح وفق المواصفة: `approved_at/approved_by/reserved_qty` (أعمدة مخطط)، حصر الاعتماد بمستودعات المستخدم، وتفريغ `converted_to_sales_order_id` عند حذف طلب مشتق من عرض.

## 4. الاختبارات (فشلت أولاً بأرقام ثلاث خانات)

التشغيل عبر `tool\qa\run_full_gate.ps1` (هدف واحد لكل تشغيل، بعد حذف `sqlite3.dll` من `build\native_assets\windows`).

[test/scenarios/sales_order_reservation_convert_test.dart](<../../test/scenarios/sales_order_reservation_convert_test.dart>) — على الكود القديم (picpos): **2 نجحا و8 فشلا**:

| # | الحالة | قبل الإصلاح | بعده |
|---|---|---|---|
| 1 | حجز 10.000 من 10.000 | فشل: «الكمية المتوفرة … غير كافية» | مخزون 0.000، حجز 0.000، COGS 5211 مدين 600.000 و1136 دائن 600.000 و4121 دائن 1000.000 |
| 2 | آخر 4.000 + هذا 6.000 | فشل: غير كافية (available = 0) | الكمية 4.000 والحجز 4.000 (حجز الآخر كما هو) |
| 3 | مخزون فعلي 5.000 مع حجز 10.000 والطلب 6.000 | نجح (يفشل قبل التحرير أصلاً) | يفشل ويبقى `qty 5.000 / reserved 10.000`، لا فاتورة، الطلب `confirmed` (رجوع التحرير) |
| 4 | تحويل مرتين | فشل (الأول يفشل) | فاتورة واحدة، `4.000/4.000`، لا خصم ولا تحرير ثانٍ |
| 4ب | إلغاء بعد التحويل | فشل (الإعداد) | مرفوض، `4.000/4.000` |
| 5 | 1.400 متر | فشل: غير كافية | `0.000/0.000`، COGS 35.000 |
| 5ب | 1.400 + آخر 0.600 | فشل | `0.600/0.600` |
| 7 | اعتماد/إلغاء/اعتماد ثم تحويل | فشل عند التحويل | `10.000/0.000` ثم `10.000/10.000` ثم `0.000/0.000` |
| 7ب | confirmed→sent→confirmed | فشل: `reserved 6.000` بدل `0.000` | `0.000` ثم `6.000` |
| — | تحويل مسودة لا يمسّ حجز غيرها | نجح | نجح (`7.000/4.000`) |

[test/integration/sales_order_status_host_test.dart](<../../test/integration/sales_order_status_host_test.dart>) (8 حالات، (6) و(7) على المضيف: PUT عبر `ApiDataHandler.putSalesOrderStatus`): بلا الصلاحية 403 والحجز `0.000`؛ confirmed يرفع الحجز إلى `6.000` وcancelled يعيده `0.000`؛ كمية غير كافية 409 وحجز طلب آخر محسوب؛ اعتماد/إلغاء/اعتماد/اعتماد `1.400` فقط؛ انتقال من مفوتر 409؛ 404؛ 400. **لم أشغّلها على الكود القديم**: المعالج الجديد وملف الثابت لم يكونا موجودين فلم يُمكن إثبات فشلها رقمياً بالكود القديم إلا بالاستنتاج (القديم لا يحجز أصلاً، فكانت `reserved` تبقى `0.000` بدل `6.000`). هذا قيد صريح في التحقق.

[test/unit/sales_order_approve_permission_guard_test.dart](<../../test/unit/sales_order_approve_permission_guard_test.dart>) (3 حالات: ثابت lib = المتوقع، فشل عمدي إن عُرِّف الكود الجديد، المعالج يستعمل الثابت لا كوداً حرفياً).

### نتائج التشغيل بعد الإصلاح (العلامتان `picpos` و`default`، كلها `All tests passed`)
الأهداف الثلاثة الجديدة (10 و8 و3)، `qa_sales_order_flow_test` (8)، `defects_batch2_regression_test` (13)، `recipe_return_leftovers_test` (10)، `sales_order_quotation_draft_test` (20)، `pir_mandatory_5_tests` (7)، `delivery_note_draft_test` (45)، `cogs_by_inventory_type_test` (9)، `stock_adjustment_by_type_test` (2)، `consistency_invariants_test` (52)، `api_data_handler_perm_gates_test` (33)، `api_handler_perm_gate_grep_test` (12)، `permission_audit_invariants_test` (5)، `test/structural` كاملاً (940 — فيها file_size_ratchet والـgolden للمسارات)، `sales_order_form_picpos_test` (23)، `sales_order_form_b2_b4_test` (21)، وستة ملفات `sales_invoice*` في `test/widget` (4+3+10+2+11+22).
- `tool/pg/run_http_e2e.ps1` (PG 127.0.0.1:55432): **64 اختباراً نجحت**، EXIT=0، السجل `D:\qa\logs\http_e2e_20261124_083511.log`.
- `flutter analyze lib`: **ملاحظتان فقط** (المعروفتان: `purchase_returns_picpos_logic.dart:48` و`sales_returns_picpos_logic.dart:84`، `use_build_context_synchronously`).
- ملفات `test/structural/sales_invoice_*` ضمن تشغيل `test/structural` أعلاه.

## 5. ما لم يتحقق / قيود
- لم أشغّل `test/` كاملاً (المجموعة الكاملة) تحت العلامتين؛ فقط الأهداف المذكورة.
- اختبارات المضيف (6) لم تُجرَّب على الكود القديم (انظر أعلاه). اختبار (3) و«تحويل مسودة» ينجحان على القديم أيضاً (حراس انحدار لا اختبارات فاشلة أولاً).
- **التحرير بالكمية لا بعمود:** لا يوجد عمود يسجل ما حجزه كل طلب (`reserved_qty` على البند من أعمدة المخطط وممنوع هنا). التحرير بكميات البنود الحالية = ما حُجز عند الاعتماد؛ فلو عُدِّلت كميات بنود طلب معتمَد بعد الاعتماد أو خُصم المخزون بغير طريقه قد يُحرَّر أكثر مما حُجز (clamp يمنع السالب فقط ولا يمنع تحرير حجز طلب آخر في هذه الحالة النادرة). العلاج الكامل مرهون بـ`reserved_qty` في P1.
- **وضع العميل (client mode):** `updateSalesOrderStatus` المحلي يحجز في قاعدة العميل ثم يرسل الحالة للمضيف الذي صار يحجز هو أيضاً في قاعدته؛ لم أتحقق كيف يتعايش الحجزان عند المزامنة (جدول الأرصدة لا يُزامَن حسب علمي). لم أغيّر شيئاً في مسار العميل/المزامنة.
- لم أجرّب الواجهة يدوياً ولا أي هاتف ولا قاعدة المالك.
- مسار PG (`SELECT … FOR UPDATE` أ-4) خارج النطاق؛ والتحويل المكرر المتزامن على PG لم يُختبر (الشرط `rowsAffected` مضاف فقط).

## 6. الملفات
تعديل: `lib/data/database/daos/sales_orders_dao.dart`، `lib/services/api/api_data_handler.dart` (import)، `lib/services/api/data/api_data_documents.dart`. جديد: `lib/services/api/data/api_sales_order_status.dart`، `test/scenarios/sales_order_reservation_convert_test.dart`، `test/integration/sales_order_status_host_test.dart`، `test/unit/sales_order_approve_permission_guard_test.dart`، `test/support/sales_order_approve_permission.dart`. سجل العيوب: `.agents/qa/defects_register.md` (DEFECT-110 و111، إضافات فقط). لم أمسّ الملفات غير المتعقَّبة للمالك ولا `scale_label_preview.pdf`.
