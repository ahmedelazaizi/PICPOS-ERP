# تقرير CON-G — تنفيذ جزئي، غير معتمد للتسليم

## السلوك كما يراه المستخدم
- 354: حفظ مسودة مرتجع جديدة أو تغيير فرعها أو إجماليها يطلب مزامنة عاجلة عبر المجدول القائم؛ إعادة حفظ لقطة لم تتغير لا تطلب دفعاً. اختبارات المستودع تغطي المبيعات والمشتريات، ولكن اتصال المزوّد بالمجدول لم يُختبر من طرف إلى طرف.
- 364: مسارا الكاشير والمخازن يفتحان حوار الاقتران المشترك. عند نجاح العرض نفسه يتحول الحوار كله إلى «تم الربط»، ومع انتهاء المدة يتاح إصدار رمز جديد. يحتفظ العرض بهويته داخل العملية، ولا يُنسب إليه اقتران عرض آخر.
- 356/357: النص السابق للمفتاح يذكر أنه مطفأ افتراضياً وأن المكتب يرفض أوامر الهاتف حتى تفعيله. لم تُغيّر قيمته أو سلوكه.

## الصلاحيات والقيود
الفرع `lane/conG` والرأس `e79ceb91`. لم تُعدّل قاعدة البيانات أو المخطط أو الملفات المجمّدة أو مدة الرمز أو عدد المحاولات أو مقارنة الرمز أو حمولة QR. لا صلاحيات جديدة ولا اتصال PostgreSQL ولا commit أو push. تسجيل الجهاز المرتبط خاص بهوية كائن العرض وفي الذاكرة فقط، بلا تسجيل للرمز.

## الحالات الطبيعية والاستثنائية
اختبار عرضين متزامنين فشل قبل الإصلاح لأن العرض الأول تلقى نجاح الثاني، ثم نجح بعد الإصلاح. ربط العرض لا يعتمد على مقارنة نصوص رموز الاقتران. لم تُختبر جميع المداخل فعلياً باختبارات جديدة ولم يُختبر تعطيل الربط وحفظ مسودتين عبر سلسلة المزوّد والمجدول كاملة. اختبارات الطفرات بتطابق SHA-256 لم تُنفّذ.

## نتائج الاختبار بالأوامر والأرقام
كل أوامر Flutter وDart الآتية عبر `powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1`، مع `--no-pub` للاختبارات:
- `flutter test --no-pub test/widget/lan_pairing_completion_cong_test.dart --plain-name "another offer pairing does not complete this dialog" --timeout 90s -r expanded`: قبل الإصلاح فشل 1 كما هو متوقع.
- `flutter test --no-pub test/widget/lan_pairing_completion_cong_test.dart test/widget/connection_code_panel_test.dart test/widget/lan_pairing_dialog_test.dart --timeout 90s -r expanded`: نجح 14.
- `flutter test --no-pub test/integration/return_draft_push_soon_test.dart test/unit/admin_push_soon_test.dart test/widget/settings_picpos/admin_remote_commands_switch_test.dart --timeout 90s -r expanded`: نجح 14.
- `flutter test --no-pub test/integration/cloud_sync_i3_test.dart test/integration/cloud_sync_mobile_k_test.dart test/widget/settings_picpos/linked_devices_admin_keys_test.dart test/widget/settings_picpos/linked_devices_collapsible_test.dart test/widget/settings_picpos/linked_devices_live_refresh_test.dart test/widget/settings_devices_section_test.dart test/widget/cashier_pairing_nested_navigator_test.dart test/widget/warehouse_pairing_nested_navigator_test.dart test/unit/lan_pairing_test.dart test/unit/lan_pairing_security_test.dart test/unit/lan_pairing_warehouse_kind_test.dart --timeout 120s -r compact`: نجح 64 وتجاوز 1.
- `flutter test --no-pub test/widget/settings_picpos --timeout 120s -r compact`: نجح 31؛ سجلت الاختبارات أخطاء `setState() callback argument returned a Future` في `_AdminDevicesBodyState._reload`، مسار قائم لم يُعدّل في هذه المهمة.
- `flutter test --no-pub test/security --timeout 120s -r compact`: نجح 194.
- `flutter test --no-pub test/structural --timeout 120s -r compact`: فشل؛ 1221 ناجحاً و7 متجاوزة وفشل واحد لم تظهر تفاصيله في المخرجات المختصرة. `flutter test --no-pub test/structural/file_size_ratchet_test.dart --timeout 90s -r expanded` منفرداً نجح 1، و`flutter test --no-pub test/structural/assistant_eval_gate_test.dart --timeout 120s -r expanded` منفرداً نجح 11؛ لم يُرفع السقف.
- `flutter test --no-pub test/unit/permission_audit_invariants_test.dart --timeout 90s -r expanded`: نجح 6. و`flutter test --no-pub test/unit/presentation_db_import_guard_test.dart --timeout 90s -r expanded`: نجح 2.
- `dart analyze lib`: صفر أخطاء وأربع ملاحظات `info` في ملفات أخرى. `dart analyze` للجذر في الجولة السابقة فشل بـ5265 ملاحظة، تتضمن حزم تطبيقات هاتف غير محلولة؛ لم يُنشأ خط أساس مقابل `D:\PICPOS-ERP`.
- `dart run tool/gen_assistant_kb.dart --check`: خروج 0.
- `git -c core.autocrlf=false diff --check`: خروج 0. `powershell -NoProfile -File D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-lanes\conG -Base e79ceb91 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt`: `FAIL=0 WARN=1` لوجود عمليات Dart/Flutter أخرى؛ لم تُنهَ عمليات الآخرين.

## الأثر وما لم يتحقق
لا فحص بصري ولا اختبار على هاتف. لا يمكن اعتماد المهمة قبل تحديد فشل الحارس البنيوي وإكمال اختبارات المزوّد والمداخل والطفرات ذات بصمات SHA-256. قد تحتاج `proc.link_cashier_phone` و`proc.link_warehouse_app` و`msg.pairing_code_expired` إلى مراجعة؛ لم تُعدّل البطاقات أو `signoffs.json`.
