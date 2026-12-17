# CON-AC — تقرير التسليم

الفرع `lane/conAC` من `3f85bcbe`. لا commit. لم يُلمس `D:\PICPOS-ERP` (حالته فيها تعديلات الآخرين فقط).

## 1) ما نُفِّذ (ملفات)
- `treasury_shift_models.dart`: `ShiftExpectedNegativeException` + الرمز `shift_expected_negative` والنص العربي المطلوب حرفياً.
- `treasury_shift_settlement_dao.dart` (`_settleShift`): الحارس في أدنى طبقة مشتركة؛ يرمي قبل أي كتابة إن `round(expected) < 0` ما لم يُمرَّر `allowNegativeExpected`.
- `treasury_shift_dao.dart` (`closeShiftWithAudit`): وسيط `allowNegativeExpected` (افتراضه false). **لا يُشتق من `closingMethod`** القادم من العميل (اختبار يثبت أن `closingMethod: 'force_close'` لا يرفع الحارس).
- `treasury_shift_recovery_dao.dart`: سطر واحد `allowNegativeExpected: true` في `forceCloseShift` (الطريق الوحيد؛ سبب ≥ 3 أحرف كما هو، لا تغيير آخر).
- `api_data_cash.dart` (`/api/shifts/close`): 409 `{code/error: shift_expected_negative, message, expectedCash}` قبل الإغلاق.
- `api_data_m1_pos_shifts.dart` (`/api/m1/pos/shifts/close`): 409 `shift_expected_negative` قبل أي صف عملية أو تغيير حالة (تبقى `open`).
- `pos_closing_controller.dart`: **لم يُلمس** (صفر بايت). المتحكم يعيد رمي الاستثناء كما يفعل لأخطاء الإغلاق؛ نص الاستثناء هو الرسالة العربية.
- الدفعة C: `presentation/widgets/shift_live_figures_section.dart` (جديد، 34 سطراً) داخل «تفاصيل الوردية» لوردية غير مغلقة (`shifts_report_screen.dart`): وسم «أرقام حية غير نهائية» + الأرقام الأربعة + تحذير ملوّن للسالب، عبر `ShiftRecoveryFiguresPanel`/`shiftRecoveryFiguresProvider` الموجودين (من `computeShiftDrawerScope`، لا معادلة ثانية). الشاشة تبقى بالحارس الذي تصل به اليوم.
  - **نُقل** `shift_recovery_figures_panel.dart` من `shift_close_picpos/widgets/` إلى `presentation/widgets/` (تعديل استيراد واحد في `shift_recovery_dialog.dart`): لازم لأن `web_entry_scope_test` يمنع وصول مسار الويب إلى أي مجلد يبدأ بـ`shift_close_picpos`.
- الدفعة 5: `shift_close_picpos_screen.dart`: أُزيل حارس الشاشة كلها؛ «فتح وردية» محروس بـ`pos_shift_open` و«إغلاق الوردية» بـ`pos_shift_close` (كلاهما `allowManagerOverride` + `onGranted`، فمن لا يملك الكود يُطلب منه مدير عند الضغط). الحارس لم يُنقل إلى تبويب «ورديات سابقة»: التبويبان يظهران الآن لمن بلغ الشاشة.
- `assets/i18n/en.json`: «أرقام حية غير نهائية».
- ملفات FROZEN_KEEP: لم يُلمس منها شيء (بحث `shift|treasury|api_data_cash|…` في الملف بلا نتائج، و`verify_delivery.ps1` بلا `-Fix`: FAIL=0).

## 2) الاختبارات الجديدة (كلها نجحت: 17)
- `test/integration/shift_expected_negative_guard_test.dart` (9): DAO: -10 مرفوض بالاستثناء والرسالة، الوردية `open`، لا `expected_cash`/`end_time`، رصيد الخزنة وعدد حركاتها لم يتغيرا؛ `closingMethod:'force_close'` لا يرفع الحارس؛ 0 (رصيد 10 − دفع 10) و0 بلا حركة وموجب (115) يمرّان؛ الإغلاق القسري بـ-10 وسبب صالح يمر (`force_close`، متوقع -10، فرق +10، ملاحظة=السبب، سجل `shift_force_close`)؛ سبب أقصر من 3 يُرفض؛ مسار المكتب: -10 ⇒ 409 بالرمز والنص ووردية `open`، والصفر والموجب 200.
- `test/integration/shift_expected_negative_phone_test.dart` (2، `LanHost` مع SQLite): مسار الهاتف -10 ⇒ 409 `shift_expected_negative`، الوردية `open`، لا صف عملية close؛ ثم يصبح المتوقع 0 فيمر؛ موجب (20) يمر.
- `test/widget/shift_live_figures_test.dart` (2): الأرقام الأربعة + الوسم بلا تحذير للموجب؛ تحذير ملوّن للسالب.
- `test/widget/shift_screen_button_guards_test.dart` (4): مستخدم بـ`pos_shift_open` وحدها يرى «فتح وردية» ويضغطه بلا حوار مدير؛ بلا `pos_shift_open` يظهر حوار المدير؛ التبويبان يُرسمان؛ زر الإغلاق بلا `pos_shift_close` يطلب مدير عند الضغط.

## 3) الطفرات (SHA-256 قبل/بعد مطابق بعد الاستعادة)
- حذف شرط السالب من الـDAO (`9B13C10B…4251` → `FFA2B55B…890E` → استُعيد `9B13C10B…4251` ✔): فشل 2 (DAO -10، و`closingMethod` لا يرفع).
- إزالة `allowNegativeExpected: true` من الإغلاق القسري أي تطبيق الحارس عليه (`389676A5…EEF5` → `702F96E7…4007` → استُعيد ✔): فشل 1 (القسري بـ-10).
- استبدال شاشة الوردية بنسخة `HEAD` (حارس الشاشة كلها) (`A08A7597…D280` → `994DB643…E9B9` → استُعيد ✔): فشل 2 من 4 في اختبار الأزرار.
- الاختبارات «تفشل أولاً»: عبر الطفرات (النسخة السابقة/المعطوبة) لا عبر تشغيلها على `HEAD` المجرّد.

## 4) الفحوص المشغَّلة
- `integration/widget/unit` بأسماء `*shift*|*treasury*|*closing*` (75 ملفاً): `+417` كلها نجحت.
- إضافية متأثرة بالإغلاق (audit_repro، phase0، scenarios، qa_e2e/drawer_shift_open، data/daos/treasury، phase1 signed_shift_diff): `+21 ~21` (المتخطّى سابق).
- `test/structural` كاملاً + 5 اختبارات ودجت (`shift_live_figures`، `shift_recovery_figures`، `shift_recovery_dialog`، `shift_screen_button_guards`، `reports_screens_smoke`): `+1259 ~7` بلا فشل — بعد إصلاح فشلين أحدثهما تصميمي الأول (`report_screens_resolve_branch_scope_test` و`web_entry_scope_test`) بنقل المكوّنين إلى `presentation/widgets/`.
- `test/security`: في التشغيل الكامل فشل واحد `pos_device_pairing_test.dart` (انتهاء مهلة 30 ثانية تحت ازدحام الجهاز، `Expected 403 Actual 500`)؛ **نجح منفرداً** عند إعادته. لم أعد تشغيل `test/security` كاملاً بعد ذلك.
- `dart analyze lib`: 0 أخطاء (`^\s+error`)، 6 info سابقة في ملفات لم ألمسها.
- `dart run tool/gen_assistant_kb.dart --check`: exit 0 (لم أعدّل `signoffs.json` ولا بطاقة).
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAC -Base 3f85bcbe -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` بلا `-Fix`: `FAIL=0 WARN=1` (تحذير عمليات dart لآخرين). نهايات الأسطر: LF للكل (طبّعت الملفات التي كانت CRLF في النسخة العاملة إلى LF كما في الفهرس)؛ لا أحرف تحكم؛ `git diff --ignore-cr-at-eol --numstat HEAD` يطابق: 11 ملفاً (103+/115−).
- بعد آخر تشغيل للاختبارات لم يتغير سوى تطبيع EOL لثلاثة ملفات (دون تغيير محتوى)؛ لم أعد التشغيل بعده.

## 5) ما لم يتحقق / قيود / ملاحظات للقرار
- **المدخل للشاشة**: ما زال القائمة/التوجيه (`auth_providers.dart:799,1064`) يشترط `pos_shift_close` للوصول إلى الشاشة؛ فمستخدم بـ`pos_shift_open` وحدها يرى زر الفتح بلا مدير *داخل الشاشة* (مثبت بالاختبار) لكنه لا يبلغها من القائمة. لم ألمسه (اختبارات تكافؤ الصلاحيات/القائمة تحرسه وتغييره قرار مستقل).
- **حوار الإغلاق العادي** (`PicposCashierClosingDialog`): لم أختبر عرض الرسالة فعلياً في ودجت؛ اعتمدتُ على قراءة الكود: المتحكم يعيد الرمي والحوار يلتقط `catch (e)` (سطر 1302). والاختبارات تثبت رمي الـDAO ونصه.
- **سباق** (DAO يرفض بعد أن مرّ فحص المسار): في مسار الهاتف يقع في `catch` العام فيصبح `shift_needs_reconciliation` 503؛ لم أضف معالجة خاصة (نادر؛ لا كتابة تبقى).
- إعادة تشغيل الإغلاق المخزَّنة في طابور العميل (`/api/shifts/close` من عميل بلا اتصال) لوردية متوقعها سالب على الخادم ستُرفض 409 الآن (سلوك مقصود بقرار المالك؛ ينتبه له من يراجع الطابور الميت).
- حدّة السالب: الحارس `round(expected) < 0` (`FinancialUtils.round`)، بينما `ShiftRecoveryFigures.expectedNegative` يستعمل `< -0.0005`؛ فرق ميكروي لا أثر عملي له، لم أوحّده.
- `pos_device_pairing_test` (انظر أعلاه): لم يُتحقق من استقراره تحت تشغيل `test/security` كاملاً مرة ثانية.
- F وG لم تُنفَّذا (قرارات منتظرة). لم تُشغَّل اختبارات PG/`http_e2e`.
- الملف المؤقت الوحيد الذي أنشأته وحذفته: سجلات `.agents/qa/_*.log` (محذوفة). `.dart_tool/package_config.json`/`package_graph.json` و`build/native_assets/windows/sqlite3.dll` منسوخة من `D:\PICPOS-ERP` كما أُذن (مُتجاهَلة في git).
