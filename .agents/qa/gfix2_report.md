# gfix2 — إصلاح إخفاقات البوابة، الدفعة 2

الشجرة `D:\PICPOS-lanes\gfix2` · الفرع `lane/gfix2` · القاعدة `506538f44` · بلا commit ولا push.

## 1) حارس استيراد `data/database` من الواجهة

**لا تعديل: البند مُنجز في القاعدة نفسها.** الالتزام `d273f21e5` أزال استيرادات `data/database` من الملفات الثلاثة
(`purchase_order_link.dart`، `quotation_save_lines.dart`، `shift_drawer_gate.dart`)، وقائمة السماح لم تُمسّ.
`test/unit/presentation_db_import_guard_test.dart` نجح على القاعدة قبل أي تعديل (`+2: All tests passed!`).

ملاحظة: الملفان الأولان يأخذان الأنواع الآن من `data/providers/providers.dart` الذي يعيد تصدير حزمة القاعدة،
فالحارس (وهو نصّي) يقبلها، لكن أنواع القاعدة نفسها ما زالت مستعملة فيهما.

## 2) و3) `customer_refund` المشروطة

- `picpos_customer_receipt_button.dart`: تبويب الصرف لا يظهر لمن منحته مشروطة (`cond:customer_refund`).
  الزر يبقى إن كان له حق القبض، ويختفي إن لم يكن له إلا الصرف المشروط. ويشمل ذلك زر لوحة الدفع
  لأنه يستعمل `showPicPosCustomerVoucher` نفسها.
- `qs_customer_payment_test.dart`: حالة على مستوى القواعد — منحة مشروطة ⇒ `PermissionDeniedException` ولا يُكتب شيء.
- `qs_customer_voucher_dialog_test.dart`: حالة واجهة — لا تبويب صرف مع المنحة المشروطة. وعُدّل بذر الاختبار
  ليتخطى علامة `cond:` (ليست صفّ صلاحية). لم يتغير أي توقّع قائم.

**إثبات أن الحالتين تكشفان الخلل:** سقطتا معاً قبل الإصلاح: حالة الواجهة على الكود الأصلي
(`Expected: false, Actual: <true>`)، وحالة القواعد مع إضعاف مؤقت للفحص إلى `userHasPermission`
(أُعيد `pos_customer_payment_rules.dart` كما كان، ولا يظهر في `git status`).

## التشغيل

| الفحص | النتيجة |
|---|---|
| `flutter test` (القائمة أدناه + `test/structural`) عبر `with_sqlcipher.ps1` | `+1415 ~6: All tests passed!` (6 متخطاة) |
| `dart analyze lib test` | `exit=2`، `463 issues`: أخطاء 0، تحذيرات 56، ملاحظات 407؛ لا شيء في ملفاتي الثلاثة |
| `verify_delivery.ps1` (`-Base 506538f44` + `FROZEN_KEEP.txt`) | `FAIL=0 WARN=1` (عمليات dart/flutter أخرى تعمل على الجهاز) |

الاختبارات: `presentation_db_import_guard`، `po1_quotation_save_lines`، `shift_drawer_gate`، `switch_user_shift`،
`picpos_invoice_form`، `qs_side_panel`، `qs_customer_payment`، `qs_customer_voucher_dialog`،
`pos_customer_receipt_client`، `pos_customer_receipt_permission`، و`test/structural` (ومنه
`purchase_order_link_reaches_the_engine`).

`verify_delivery` أظهر أولاً `FAIL=3` (نهايات أسطر CRLF في الملفات الثلاثة؛ `core.autocrlf=true`)، فحُوّلت إلى LF
بـ`-Fix`. هذا التحويل جرى بعد تشغيل الاختبارات، وهو نهايات أسطر فقط. الفرق الحقيقي: 38+ / 3−.

## لم يُشغَّل

البوابة الكاملة، `test/e2e_fleet/po1_document_identity_test.dart`، `test/integration_pg/po1_purchase_order_pg_test.dart`،
`test/pg_e2e/qs_customer_payment_concurrency_pg_test.dart`، `test/http_e2e/j24_customer_refund_http_test.dart`،
`test/widget/design_b/bw1_invoice_shots_test.dart`.

## للمنسق (بالقراءة فقط، خارج النطاق، لم يُغيَّر)

- المضيف `POST /api/expenses`: بوابة `ApiUserCtx.requirePermission` تقبل للمنحة المشروطة إثبات موافقة موقّعاً
  (`X-Approval-Proof`)، ثم ترفضها `PosCustomerPaymentRules.pay` لأنها تشترط منحة غير مشروطة. فالموافقة لا
  تصرف أبداً من هذا المسار. إن كان المطلوب أن تصرف الموافقة فيلزم قرار وتعديل.
- `guardCustomerRefund` (`customer_refund_service.dart`) ما زال يستعمل `userHasPermission`، فالمشروطة تمر من هذه
  الطبقة؛ لم أفحص ما تطلبه شاشة سند الصرف في الخزينة قبل بلوغها.
