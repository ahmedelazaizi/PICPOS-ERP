# RESTART-1: شاشة «البرنامج يعمل بالفعل» بعد «إعادة التشغيل الآن»

## السبب
`relaunchAfterCleanClose` كانت تشغّل النسخة الجديدة والعملية القديمة ما زالت تمسك `<db>.instance.lock`. النسخة الجديدة تحاول 5×400ms، وخروج القديمة قد يتأخر أكثر.

## الإصلاح
- `db_instance_guard.dart`: `releaseDbInstance()` (`unlock` ثم `close`، لا ترمي). حلّت محل `releaseDbInstanceForTests`.
- `first_run_restart.dart`: الترتيب close → release → spawn → quit. لا تحرير إن فشل الإغلاق.
- فشل التشغيل لا يعيد أخذ القفل: القاعدة أُغلقت، وdrift يرفض إعادة فتحها (`Can't re-open a database after closing it`)، و`AppDatabase()` يعيد النسخة المغلقة نفسها. وإعادة أخذه تحجب النسخة التي يفتحها المستخدم يدوياً.

## المستدعون
`first_run_self_check_screen` و`first_run_window_close` و`device_reprovision_tile` كلها تمر بـ`firstRunRestartProvider`. `Process.start` الوحيد للبرنامج نفسه في `lib` هو هذا المسار.

## الاختبارات
- جديد `test/unit/restart_instance_lock_test.dart`: المزوّد الإنتاجي مع ملف قفل حقيقي. قبل الإصلاح فشل (`Expected: true / Actual: false` عند لحظة التشغيل). وثبت أن مقبضاً ثانياً داخل العملية نفسها يتنازع على ويندوز. يُتخطى خارج ويندوز.
- اختبارات الترتيب تشمل `release`، وتؤكد أنه لا يحدث إن فشل الإغلاق.

## الفحوص
- اختبارات `restart|instance|first_run|reprovision|shutdown` مع `test/widget/first_run` (46 ملفاً، بلا pg/e2e/golden): 446 نجحت، 1 متخطى، 5 فشلت، كلها في `first_run_pairing_to_login_real_host_test.dart` (الأول بمهلة 30s). الملف وحده مع `--timeout 4x`: 5/5 نجحت.
- `test/structural`: 1242 نجحت، 6 متخطاة.
- `dart analyze lib`: exit 0، و10 `info` في ملفات لم أعدّلها.
- `verify_delivery.ps1`: `FAIL=0 WARN=1` (التحذير: عمليات dart/flutter أخرى تعمل على الجهاز).
- لم يُجرَّب على نسخة مبنية: يلزم إعادة سيناريو «فرع تابع» حياً.

## ملاحظة خارج النطاق (لم تُعدَّل)
في `first_run_self_check_screen` و`device_reprovision_tile` يُستدعى المزوّد بـ`unawaited` بلا معالجة: إن فشل الإغلاق أو التشغيل لا تظهر رسالة، وتبقى الشاشة (بعد فشل التشغيل على قاعدة مغلقة). ولا يمنعان الضغط المزدوج على الزر.
