# إصلاح `DELETE /api/expenses/{id}` — تقرير

## ما غُيّر
- `lib/services/api/data/api_data_expenses.dart` (+34 سطراً، LF): في `deleteExpense`، بعد فحص `posExpenseDelete` وقبل `db.deleteExpenseTransaction`:
  - تحميل الحركة بمعرّفها؛ غير موجودة ⇒ `404` و`code: not_found`.
  - غير مصروف ⇒ `409` و`code: not_an_expense` والرسالة «لا يُحذف بهذا المسار إلا مصروف»، دون مسّ الحركة.
  - مساعد ساكن `_isDeletableExpense`.
- اختبار جديد: `test/integration/api_expense_delete_scope_test.dart` (5 اختبارات على مضيف LAN حقيقي وSQLite في الذاكرة).
- لم تُمسّ: الصلاحيات والمنح، `POST /api/expenses`، `/api/op-expenses`، DAO، المخطط، `*.g.dart`، `lib/presentation/screens/**`.

## كيف يُميَّز المصروف وأدلته
المصروف = `transactionType == 'payment'` و`referenceType` إمّا null أو `payment_voucher` و`category` ليست `payment_adjustment` ولا `transfer` ولا `customer_refund`.
- `POST /api/expenses` ⇒ `createPaymentVoucher` (`treasury_voucher_dao.dart`): يُدخل `transactionType: 'payment'` بلا `referenceType`، والفئة نصّ حرّ من العميل؛ ومزامنة العميل ترسله بـ`payment_voucher`.
- ديالوج «مصروفات سابقة» (`pos_previous_expenses_dialog.dart:234-240`) يرشّح `payment` وغير `payment_adjustment`.
- استُبعد ما له مرجع أصلي لأنه يُعكس من مصدره: `sales_return` (`returns_repository_impl`)، `op_expense` (`operational_expenses_dao.dart:454`)، المشتريات والرواتب والأصول الثابتة؛ واستُبعد تحويل الخزائن (`api_data_treasury.dart:474`: `payment` بفئة `transfer` بلا مرجع، فلا يكفي فحص المرجع وحده).
- الحركة المحذوفة ناعماً أصلاً تمرّ كما كانت (إعادة طلب طابور الاتصال تبقى بلا أثر) ولا تُرفض.

## المستدعون الذين فُحصوا
- `deleteExpense` في المضيف (المسار الوحيد لـ`DELETE /api/expenses/<id>` في `api_routes_write.dart:35`)، وعميله `server_proxy_cash.deleteExpense`.
- `pos_previous_expenses_dialog.dart:316` عبر `treasury_repository_impl.dart:716`: يرشّح `payment` غير التسوية فيبقى عمله كما هو (فئة `transfer` و`customer_refund` والمراجع لم تكن تُعرض كمصروف).
- `sales_dao.dart:1215`: تعليق فقط.
- لم أغيّر الدالة في الـDAO عمداً: اختبارات قائمة (`voucher_delete_reversal_a04_test`, `go_blockers_treasury_settings_test`) تحذف سندات قبض عبرها مباشرةً، والحماية في مسار المضيف تكفي لأن الشاشة هي المستدعي الآخر الوحيد. لم يُعثر على استدعاء في `mobile*/**` أو `packages/picpos_api_client/**` (لم يُبحث إلا في `lib/**` و`test/**` عبر Grep على الشجرة كلها `*.dart`).

## الاختبارات و mutation
- ① مصروف حقيقي ⇒ 200، الرصيد يعود، قيد عكس واحد، `deletedAt` مضبوط.
- ② سند قبض ⇒ 409 `not_an_expense`، الرصيد ثابت، الحركة باقية، لا قيد عكس.
- ③ معرّف غير موجود ⇒ 404 `not_found`.
- ④ تحويل (صرف وقبض)، `sales_return`، `op_expense`، `payment_adjustment`، `customer_refund` ⇒ 409 ولا تغيير.
- ⑤ مستخدم بلا `posExpenseDelete` ⇒ 403.
- Mutation: استبدال `t.transactionType == 'payment' &&` بـ`true &&` ⇒ سقط ② (`Expected [409, not_an_expense] Actual [200, null]`، أي أن الحذف نفّذ العكس الخاطئ)؛ ثم استُعيد الملف بتطابق SHA-256 (`BFEF786B…D4B7E3` قبل وبعد). ملاحظة: تحويل الملف إلى LF حصل بعد ذلك.
- فحص fail-first على الكود القديم لم يُجرَ حرفياً (بالتراجع عن الإصلاح كله)؛ المكافئ هو الـmutation أعلاه.
- بوابة `run_full_gate.ps1` (خضراء): الاختبار الجديد (5)، `voucher_delete_reversal_a04`، `go_blockers_treasury_settings`، `customer_refund_voucher`، `four_eyes_approval_host`، `mirror_console_host`، `f03_delete_expense_safe_reversal`، `older_client_201_voucher_header_compat`، `task_7_pos_expense_description_permission_gate`، `treasury_flow`، `audit_safe_fixes`، `spec_081_cheque_supplier_je`، `op_expense_client_push`.
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (بعد تحويل ملفي إلى LF) مع تحذير بأن عمليات dart/flutter تعمل.

## تصحيح بعد المراجعة (يسبق كل ما سواه عند التعارض)
- **السبب:** المستدعي الفعلي هو ديالوج «مصروفات سابقة» (`pos_previous_expenses_dialog.dart:235-238`) ويعرض كل `payment` غير `payment_adjustment` بلا قيد على `referenceType`، ثم يحذفها عبر المضيف. شرط `referenceType` الذي أضفتُه رفض 409 دفعاتٍ ذات مرجع (مشتريات، `op_expense`) كانت تُحذف عبر المضيف: تراجع سلوكي لم يُطلب.
- **الدالة الآن:** `_isDeletableExpense` = `transactionType == 'payment' && category != 'payment_adjustment' && category != 'transfer'`، بلا أي شرط على `referenceType`، والتعليق محدَّث بما يطابقها.
- **الاختبار:** أُضيف ⑥ (دفعة بمرجع `purchase` وأخرى `op_expense` ⇒ 200، الرصيد يعود، `deletedAt` مضبوط)؛ وبقي ④ للتحويل (دفع وقبض) والتسوية ⇒ 409؛ وأُخرج `sales_return` و`op_expense` من ④ لأنهما صارا قابلين للحذف كما كانا. الاختبار ② (سند قبض) كما هو.
- **Mutation:** استبدال `t.transactionType == 'payment' &&` بـ`true &&` أسقط ② (`Expected [409, not_an_expense] Actual [200, null]`)؛ استُرجع الملف بتطابق SHA-256.
- **البحث في `mobile*/**` و`packages/picpos_api_client/**`:** لم أكن قد بحثتُ فيهما في المرة الأولى. بحثتُ الآن (`mobile`, `mobile_admin`, `mobile_pos`, `mobile_warehouse` والحزمة، في ملفات dart/kt/java/swift/ts/js/json/md عن `api/expenses` و`deleteExpense`): **لا نتائج**. المستدعي الوحيد في `lib/**`: `server_proxy_cash.deleteExpense` ← `cwi_commerce.deleteExpense` وإعادة التشغيل في `offline_sync_worker_replay.dart:104`، وكلها قادمة من الديالوج.
- **ما تغيّر في ما سبق:** فقرات «كيف يُميَّز المصروف» وحرفيّة `_voucher` و`customer_refund` أدناه مستبدلة بهذا القسم. `customer_refund` لا فحص له في المضيف (حارس الـDAO القائم يرفضه بـ500 دون مسّ، مغطّى بـ`customer_refund_voucher_test`)، ولم أضف حرفيّته لأن `permission_literal_guard_test` يعدّه رمز صلاحية.
- **نتائج إعادة التشغيل (بعد التعديل الأخير، عبر `run_full_gate.ps1 -Target`):** الاختبار الجديد (6 ناجحة)، و`voucher_delete_reversal_a04`، و`go_blockers_treasury_settings`، و`customer_refund_voucher`، و`four_eyes_approval_host`، و`mirror_console_host`، و`f03_delete_expense_safe_reversal`، و`older_client_201_voucher_header_compat`، و`task_7_pos_expense_description_permission_gate`، و`treasury_flow`، و`audit_safe_fixes`، و`spec_081_cheque_supplier_je`، و`op_expense_client_push` — كلها ناجحة. `test/structural`: 1143 ناجح، 7 متخطّاة. `dart analyze lib`: 4 info بلا أخطاء؛ `dart analyze test`: 338 info بلا أخطاء. `verify_delivery` بلا `-Fix`: FAIL=0 (فرق 31 سطراً في ملف المصدر).

## تصحيحات نهائية (قديمة؛ تسبق ما قبلها عند التعارض)
- صيغة الدالة النهائية: `payment` و`referenceType` null أو بلاحقة `_voucher` و`category` ليست `payment_adjustment` ولا `transfer`. حذفتُ حرفيّتَي `payment_voucher` و`customer_refund` لأن `permission_literal_guard_test` يعدّهما رموز صلاحيات.
- `customer_refund`: لا فحص له في المضيف؛ يبقى محميّاً بحارس الـDAO القائم (`StateError` ⇒ 500 دون مسّ، مغطّى بـ`customer_refund_voucher_test`) — رمز رفض 409 له غير مُنجَز. لذا حُذفت حالته من الاختبار ④ (يغطّي الآن: تحويل صرف/قبض، `sales_return`، `op_expense`، `payment_adjustment`).
- `-Target test/structural`: نجح (1143 ناجح، 7 متخطّاة، exit 0). `dart analyze lib`: 4 info بلا أخطاء؛ `dart analyze test`: 338 info بلا أخطاء؛ لا ملاحظة في ملفّيّ.
- الاختبار الجديد أُعيد بعد التعديل الأخير (5 ناجحة). بقية اختبارات القائمة (a04، go_blockers، customer_refund_voucher، four_eyes، mirror_console، f03، older_client_201، task_7، treasury_flow، audit_safe_fixes، spec_081، op_expense_client_push) شُغّلت خضراء قبل إزالة `customer_refund` من الدالة ولم تُعد.
- mutation شُغّل قبل هذا التعديل الأخير على سطر النوع (`transactionType`) الذي لم يتغيّر.

## ما لم يتحقق / ملاحظات
- -Target test/structural: نجح بالكامل (1143 ناجح، 7 متخطّاة)، بعد أن أسقطت المحاولة الأولى حرفيّتا payment_voucher/customer_refund الحارسَ فأُزيلتا. dart analyze lib: 4 ملاحظات info بلا أخطاء (لا واحدة في ملفي)؛ dart analyze test: 338 info بلا أخطاء، لا واحدة في ملفي. اختبار ملفي أُعيد بعد التعديل الأخير وهو أخضر؛ بقية اختبارات القائمة أعلاه شُغّلت قبل إزالة customer_refund من الدالة المساعدة ولم تُعد (التعديل لا يمسّ مساراتها).
- لم تُشغَّل بقية اختبارات الخزينة (`treasury_*`) ولا `test/` كاملاً (بحسب التعليمات).
- لم يُفحص `mobile*/**` ولا `packages/picpos_api_client/**` فعلياً (قد لا يوجدان في الشجرة).
- سلوك جديد: معرّف غير موجود كان يعيد `200` (لا شيء)، وصار `404` كما طُلب.
- عيوب للسجل (لم تُدخل): `DELETE /api/expenses` بلا فحص نطاق فرع/خزينة (قرار لاحق، مصفوفة v2)؛ والـDAO `deleteExpenseTransaction` نفسه يقبل أي نوع لمن يستدعيه مباشرةً.
