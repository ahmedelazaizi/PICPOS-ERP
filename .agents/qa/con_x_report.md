# CON-X — تقرير التسليم

الفرع `lane/conX` من `7c5773e4`. لا commit ولا push. لا مخطط، ولا رمز صلاحية، ولا ملف مجمَّد.

## 1) ما تغيّر

الجزء 1 — لقطة `ops.recent` في المكتب
- `lib/services/admin_snapshots/ops_recent_rows.dart` (جديد، 232 سطراً): يبني الصفوف.
- `lib/services/admin_snapshots/admin_snapshot_builder.dart`: `buildOpsRecent(at)` (لقطة موقَّعة لكل نطاق `all` و`branch:N`)، واستدعاؤها **في آخر** `buildAll` فلا يتغيّر ترتيب اللقطات القائمة.

الجزء 2 — دفعتا الورديات A وB (العيب 376)
- A: `shift_recovery_provider.dart` (مزوّد `shiftRecoveryFiguresProvider` يستدعي `computeShiftDrawerScope` نفسها لا معادلة جديدة)، `shift_recovery_figures_panel.dart` (جديد)، `shift_recovery_dialog.dart` (يعرض اللوحة، والسبب ≥ 3 أحرف)، `treasury_shift_recovery_dao.dart` (الثابت `kForceCloseReasonMinLength = 3` وفحص DAO)، `api_data_shift_recovery.dart` (422 للسبب الأقصر من 3)، `assets/i18n/en.json` (5 مفاتيح).
- B: `shift_close_picpos_screen.dart` يقرأ `requiresShiftRecoveryProvider` عند فتح الشاشة؛ `shift_recovery_notice.dart` (جديد): الرسالة + زر الاسترداد للمدير فقط (`pos_shift_force_close`)، ويُخفى زر «إغلاق الوردية» العادي.

## 2) قرارات وقراءات مثبتة

- **مرتجع الاستمارة لا يتكرر:** المرتجع المعتمد من الاستمارة (`return_drafts` ثم `markReturnDraftPosted`) ومرتجع الهاتف كلاهما ينتهيان صفاً في `sales_invoices` بـ`sale_type='return'`. لذلك يُقرأ المرتجع من `sales_invoices` **فقط** ولا يُقرأ `return_drafts` إطلاقاً؛ المفتاح `sale_return:<معرّف الفاتورة>`. الاختبار يضع مسودة `posted` وفاتورتها ويثبت صفاً واحداً.
- المصادر: `sale` فواتير غير محذوفة بحالة completed/partial_return/returned وليست return؛ `invoice_void` فواتير `status='voided'` (الوقت `deleted_at`، المنفِّذ `deleted_by`)؛ `shift_open/close` من `shifts` (المغلقة عادياً)؛ `shift_force_close` من `shifts` (`closing_method='force_close'`) واسم المنفِّذ من `activity_logs` بإجراء `shift_force_close`؛ `expense` من `op_expenses` بحالة approved/paid ووقتها `created_at` (لا `expense_date` لأنه تاريخ فقط).
- `note`: سبب الإغلاق القسري فقط، يُؤخذ من `shifts.notes` (الذي يكتبه `forceCloseShift` = السبب مقصوصاً) وليس من وصف سجل النشاط (يحوي أسماء الموظفين)؛ تُزال أحرف التحكم ويُطوى البياض ويُقصّ إلى 80 حرفاً.
- الترشيح: `all` = كل الصفوف؛ `branch:N` = `branch_id = N` فقط (صفوف بلا فرع تظهر في `all` فقط)، كما في لقطات الموافقات. الفروع من `db.branches` كما في `buildAll`.
- **المزامنة:** `cloud_sync_service.dart:200` يقطّع 200 لقطة لكل دفعة بلا افتراض على العدد أو الترتيب؛ اللقطات الجديدة 1 + عدد الفروع تُضاف في آخر القائمة فتبقى الدفعات السابقة سليمة أمام خادم قديم يرفض النوع. حد جسم الطلب على `/desktop/snapshots` هو 10 MiB (`body_limit.dart`) وحد الحمولة الواحدة 512 KB (`admin_service.dart:113`)؛ لقطة بـ50 صفاً نحو 10-15 KB. لم يُعدَّل شيء.
- **السبب الإلزامي:** كان الحوار والـDAO والمسار يرفضون السبب الفارغ فقط (`trim().isEmpty`). صار ≥ 3 أحرف في الحوار والـDAO ومسار `/api/shifts/force-close` (قرار المالك).
- **B دون مس المتحكم المشترك:** `pos_closing_controller.dart` **لم يُعدَّل** (أول محاولة أضافت حقلاً إلى `PosClosingState` فكسرت سقف `file_size_ratchet` بـ173 بايتاً، فتُراجعت). الكشف عند الفتح يتم في الشاشة عبر `requiresShiftRecoveryProvider` الموجود، ورفض `handleClosing` (`:428-435`) باقٍ دفاعاً. فلا أثر على أي مستهلك آخر للمتحكم.
- **المجمَّد:** لا ملف من الملفات المعدَّلة أو الجديدة في `FROZEN_KEEP.txt` (بحث بالأسماء بلا نتائج؛ و`verify_delivery.ps1 -FrozenFile` أدناه).

## 3) الاختبارات (تفشل ثم تمر)

جديدة:
- `test/unit/admin_snapshots/ops_recent_snapshot_test.dart` (8): نطاقات + توقيع يتحقق بالمفتاح القائم وأن `ops.recent` آخر `buildAll`؛ ظهور sale/sale_return/invoice_void/shift_open/shift_close/shift_force_close/expense بمفاتيحها ومبالغها ومستخدميها؛ الأحدث أولاً وسقف 50؛ مرتجع الاستمارة لا يتكرر؛ نطاق فرع بلا أحداث فرع آخر؛ مفاتيح الحمولة المسموحة فقط ولا اسم عميل/هاتف/ملاحظة فاتورة وملاحظة الإغلاق ≤ 80 بلا سطر جديد؛ ومحك الطفرتين.
- `test/widget/shift_recovery_figures_test.dart` (5): الأرقام الأربعة، التحذير عند السالب (ولا تحذير عند الموجب)، رفض السبب ''/'  '/'ab' وقبول ' abc '، رفض DAO للسبب القصير، والأرقام = `computeShiftDrawerScope` على SQLite (مرتجع نقدي 10 في درج فارغ ⇒ متوقع -10).
- `test/integration/shift_close_phone_shift_detected_test.dart` (4): وردية بعملية فتح `committed` تُكشف عند التحميل قبل أي محاولة إغلاق، والعادية لا، ورسالة الإشعار والزر للمدير فقط.
- `test/widget/shift_close_phone_shift_screen_test.dart` (3): الشاشة تعرض الرسالة وتخفي زر الإغلاق العادي، وزر الاسترداد للمدير فقط، ولا رسالة لوردية عادية.
- معدَّل: `test/widget/shift_recovery_dialog_test.dart` (إضافة override للمزوّد الجديد؛ الاختبار يبقى بمعناه).

الطفرات (نُفِّذت على المصدر ثم استُعيد المصدر وتحقق بالبايتات):
- اسم العميل (`adhocCustomerName` مكان `user`) ⇒ فشل اختبارا «المبالغ/المفاتيح» و«الحمولة».
- تكرار صفوف المرتجع ⇒ فشل اختبارا «ظهور الأنواع» و«المرتجع لا يتكرر».
- حذف شرط السبب (`false` بدل فحص الطول) ⇒ فشل «السبب الفارغ أو القصير».
- تعطيل كشف وردية الهاتف في الشاشة ⇒ فشل اختبارا الشاشة (رسالة/زر).

## 4) نتائج التشغيل

- المرتبطة (`snapshot|shift|recovery|closing`، 69 ملفاً بلا اختبارات PostgreSQL `http_e2e/pg`): 378 نجح، 24 تخطّي، 0 فشل (`flutter test`، خرج 0).
- `dart analyze lib`: 0 أخطاء (`^\s+error`). (7 ملاحظات info/warning قديمة؛ ملاحظة `prefer_null_aware_operators` في ملفي الجديد أُصلحت.)
- `dart run tool/gen_assistant_kb.dart --check`: خرج 0 (لم يُعدَّل `signoffs.json` ولا بطاقة).
- `test/security` + `test/structural` (مرة واحدة في النهاية مع اختباراتي): نجح كله ما عدا `test/security/pos_device_pairing_test.dart` («role-aware login…») الذي انتهت مهلته 30 ثانية في تشغيلين كاملين (حمل الجهاز المشترك)، ونجح (7/7) عند تشغيله منفرداً. لا صلة له بملفاتي. وقد فشل `file_size_ratchet` في تشغيل سابق بسبب محاولتي الأولى على المتحكم المشترك، ثم نجح بعد التراجع عنها.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conX -Base 7c5773e4 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (بلا `-Fix`): FAIL=0، WARN=1 (عمليات dart/flutter لعاملين آخرين). `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: 8 ملفات معدَّلة، 120 إضافة و7 حذف. نهايات الأسطر مطابقة للفهرس والجديد LF، بلا أحرف تحكم.

## 5) ما لم يتحقق / ملاحظات

- الاختبارات كلها على SQLite؛ لا اختبار على PostgreSQL ولا `http_e2e` (استُبعدت قصداً، وفيها `j22_repaired_shift_recovery_http_test.dart` الذي لم يُشغَّل ولا يُتوقع أن يتأثر: أسبابه ≥ 3 أحرف).
- قرار المحاسب «هل يرى المدير المتوقع قبل العدّ» مطبَّق كما طُلب (يراه). لم تُنفَّذ الدفعات C–G.
- بنية `at` للفواتير هي `invoice_date` كما يحفظها النظام؛ إن حُرّر تاريخ فاتورة يدوياً فستتبعه الصفوف.
- `ref` للمصروف هو حقل `reference` الحر؛ لا يُنقّى عدا الاقتطاع الفارغ.
- لا تحقّق على جهاز فعلي ولا على تطبيق الهاتف (`mobile_admin` خارج نطاقي).
- نشر: الخادم (مدموج) قبل المكتب؛ مكتب جديد على خادم قديم يرفض الدفعة التي فيها النوع (آخر دفعة فقط).
