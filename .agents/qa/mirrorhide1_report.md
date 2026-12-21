# MIRROR-HIDE-1

- المطلوب: إخفاء مداخل وضع المرآة مع إبقاء دعم الأجهزة القائمة.
- الحالة: التنفيذ والتحقق لم يكتملَا؛ لا تُعد هذه التغييرات تسليماً.
- التفويض الإضافي: عُمّمت رسالة `stock_audit_screen.dart:405` دون تغيير شرط منع الجرد؛ وعُمّمت الرسالة في `cycle_count_picpos_screen.dart:200` وشرح إعادة التوفير للعميل. جاري فحص بقية المواضع.
- الأدلة: قُرئت خريطة الاعتماديات وقائمة التجميد؛ الفرع `lane/mirrorhide1` والرأس `e2d59378`، وكانت الشجرة نظيفة عند الفحص.
- التغييرات: اختبارات انحدار أولية وتحرير جزئي لبطاقات المساعد وحجب مقطع المرآة عن أجهزة غير المرآة في أدوات المطوّر.
- التحقق: المحاولتان السابقتان أُلغيتا بعد أكثر من 25 دقيقة دون خرج. أُعيد تشغيل كل منهما منفرداً بـ`--timeout=4m`: اختبار الإقران انتهى بالنتيجة الحرفية `00:18 +3: All tests passed!` ورمز الخروج 0 بعد انتظار القفل؛ اختبار المسودة انتهى بالنتيجة الحرفية `00:07 +6: All tests passed!` ورمز الخروج 0. بدأ اختبار الإقران بعد تعديل الإنتاج، فلا يثبت فشلاً سابقاً للتنفيذ. لم يسبق تعديل أدوات المطوّر تشغيل اختبار فاشل خاص بها.

| الموضع | ما تغير | مجمّد؟ |
|---|---|---|
| `lib/presentation/screens/developer_tools_screen.dart` | قصر مقطع المرآة على الوضع الحالي للمرآة؛ 5 أسطر محذوفة و6 مضافة | نعم، مفوّض |
| `lib/presentation/screens/stock_audit_screen.dart` | تعميم رسالة الجرد فقط مع إعادة استخدام مفتاح الترجمة؛ سطر محذوف و3 أسطر مضافة | نعم، مفوّض |
| `lib/presentation/screens/first_run/first_run_controller.dart` | إعادة مسودة المرآة للاختيار؛ سطر محذوف و3 مضافة | نعم، مفوّض |
| `lib/presentation/screens/first_run/first_run_setup_screen.dart` | منع متابعة اختيار المرآة المستعاد؛ سطر محذوف وسطران مضافان | نعم، مفوّض |
| `lib/presentation/screens/first_run/steps/step_mode.dart` | إزالة بطاقة المرآة وإظهار سبب إعادة المسودة؛ 21 سطراً محذوفاً و6 مضافة | نعم، مفوّض |
| `lib/presentation/cycle_count_picpos/screens/cycle_count_picpos_screen.dart` و`lib/presentation/settings_picpos/screens/device_reprovision_tile.dart` | تعميم الرسائل للعميل | لا |
| `lib/presentation/widgets/settings/lan_pairing_kind_dialog.dart` | استبعاد نوع المرآة من الخيارات الجديدة | لا |
| `test/widget/lan_pairing_kind_dialog_test.dart` | توقع إخفاء المرآة؛ الإنتاج لم يُعدّل | لا |
| `test/widget/first_run/first_run_stepper_resume_test.dart` | توقع إعادة المسودة؛ الإنتاج لم يُعدّل | لا |
| `test/widget/spec_097_dev_tools_change_mode_section_test.dart` | تحديث فحص ظهور المقطع | لا |
| `lib/presentation/settings_picpos/screens/settings_picpos_sections_core.dart` | إخفاء كلمة المرآة من فهرس البحث المعروض | لا |
| `test/widget/first_run/first_run_acceptance_branch_additional_and_mirror_test.dart` و`first_run_mirror_steps_render_test.dart` | إبقاء اختبارات مسار المرآة الداخلي دون مدخل جديد | لا |
| `assets/i18n/en.json` | إضافة ترجمة رسالة المسودة فقط، مع CRLF | لا |
| `packages/picpos_assistant/cards/concept.manager_approval.json`, `concept.ready_roles.json`, `concept.run_modes.json`, `msg.device_offline.json`, `msg.pairing_code_expired.json`, `proc.first_run_wizard.json`, `proc.stock_count.json` | تحرير أوصاف المستخدم مع إبقاء إرشاد الانقطاع للأجهزة القائمة | لا |
| `assets/assistant/kb.json` | توليد رسمي من البطاقات | لا |
| `.agents/qa/mirrorhide1_report.md` | تقرير المهمة | لا |

## ما لم يُشغّل أو لم يكتمل

اجتازت ملفات الاختبار المنفردة `lan_pairing_kind_dialog_test.dart` و`first_run_stepper_resume_test.dart` و`first_run_acceptance_branch_additional_and_mirror_test.dart` و`first_run_mirror_steps_render_test.dart` و`spec_097_dev_tools_change_mode_section_test.dart`. اجتاز أيضاً `first_run_server_render_sweep_test.dart` و`first_run_mirror_real_activation_test.dart` و`f06_mirror_test.dart` دون تعديل منطق التفعيل؛ دورة اختبارات الأسماء المطابقة لم تكتمل؛ بعد أكثر من ساعة من بدء الدفعة وتجاوز حد الساعتين أُوقفت أثناء `test/integration/first_run_pairing_to_login_real_host_test.dart`، فلا نتيجة لذلك الملف أو بقية القائمة. في الدفعة ظهر نجاح 8 ملفات قبل التوقف، منها `first_run_mode_persistence_test.dart` مع اختبار متخطّى. التشغيل الحرفي لكل `.dart` مطابق شمل ملفات مساعدة ليست اختبارات: `test/helpers/fake_user_branch_permissions_repo.dart` و`test/helpers/grant_sales_flow_permissions.dart` و`test/helpers/mirror_peer_harness.dart` فشلت كلّها بـ`Missing definition of main method`، ولم تُعدّل. اختبارات أدوات المطور الحالية مثبتة نصياً لا باختبار ودجت للوضع القائم. أظهر `f06_mirror_test.dart` أثناء نجاحه خطأً غير قاتل في `lib/services/api/routes/api_get_sync_pull.dart:257` بالنص `no such table: modifier_groups` (وكذلك `modifier_items` و`product_modifier_groups`)؛ لم يُعدّل منطق المخطط أو المزامنة.

ولّد الأمر `D:\qa\tools\flutter_serial.ps1 dart run tool/gen_assistant_kb.dart` قاعدة المعرفة وخرج برمز 0، واجتاز `dart run tool/gen_assistant_kb.dart --check` برمز 0. خرج `dart analyze lib` برمز 0، دون أخطاء ومع 10 ملاحظات info. اختبار `test/structural` فشل بسبب 3 مفاتيح ترجمة غير موجودة في `test/structural/i18n_coverage_test.dart:24`؛ عُدّلت الصيغ لاستخدام المفاتيح الموجودة وفق قيد `en.json`، وأُعيد اختبار الملف وحده بنتيجة `00:16 +1: All tests passed!` ورمز 0. لم يُعَد تشغيل المجموعة البنيوية كاملة بعد التصحيح. بقية الاختبارات تعمل أو تنتظر القفل ولا تُعد ناجحة حتى تظهر النتيجة. فحص `verify_delivery.ps1` خرج برمز 0 و`FAIL=0 WARN=1`؛ التحذير لوجود عمليات Flutter/Dart أخرى، ولم يعترض على الملفات المفوضة لأنها ليست في قائمة `FROZEN_KEEP.txt`. اجتاز `git -c core.whitespace=cr-at-eol diff --check`؛ يعترض `git diff --check` الافتراضي على CRLF في السطر الجديد للترجمة، وCRLF مطلوب لهذا الملف. أُخفي مدخل المعالج ونوع الإقران، ولم تُثبت الاختبارات الفشل قبل التعديل لأن القفل أخّر بدءها.

اختبار الطفرة الأول لم ينفذ: `The term 'pwsh' is not recognized`. والمحاولة بالمفسر المتوفر انتهت بـ`ParserError: An expression was expected after '('` قبل التنفيذ؛ لم تتغير البطاقة ولم تتحقق طفرة SHA-256. أعيد تحليل المكتبة بعد التعديل: 0 أخطاء و10 ملاحظات info ورمز الخروج 0.

صلاحية `mirror_console` بقيت معروضة: إحدى مصفوفات العرض في الملف المجمّد `lib/presentation/widgets/settings/permissions_management_widget.dart`، وتغيير مصدر الصلاحيات قد يغيّر المنح المحفوظة؛ يلزم تفويض وعزل للعرض فقط. الملف المجمّد `lib/presentation/screens/fatal_setup_error_screen.dart:145,281,346` يحتوي نصوص المرآة المقيدة بحالة تعارض مرآة أو قيمة وضع مخزّنة؛ لم يثبت وصولها لعميل عادي ولم يُعدّل. رسالة الطباعة `lib/presentation/screens/products/widgets/label_mirror_switch.dart:22` تخص عكس الملصق لا وضع التشغيل. `mirror_pairing_dialog.dart` مجمّد ولم يُعثر على مستدعٍ يعرضه، و`presetKind` المحدد الوحيد هو `pos`. شريط المرآة وتحذير الانقطاع والتدقيق مشروطة بالوضع القائم. لم يُعدّل أي ملف من قائمة `FROZEN_KEEP.txt`.
