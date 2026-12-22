# THEME-1 QA

- أُضيفت ألوان `FilledButton` في الوضع الداكن: خلفية `AppColors.primary` ونص أبيض؛ لا تغيير على `colorScheme.primary` أو الثيم الفاتح.
- حافظت مواضع tonal الستة في `lib/` على `secondaryContainer` و`onSecondaryContainer` عبر تنسيق محلي.
- `flutter test --no-pub test/widget/dark_filled_button_contrast_test.dart`: نجح 3/3؛ تحقق الاختبار من التباين المرسوم، الزر المعطّل، tonal، FAB والفاتح.
- `dart analyze lib`: انتهى بـ10 ملاحظات `info` قائمة في ملفات أخرى، دون أخطاء. تحليل ملف الاختبار: لا مشكلات.
- `flutter test --no-pub test/structural`: انتهى بفشل واحد من أصل 1237 اختباراً؛ خرج الملخص الملتقط لا يبيّن اسم الاختبار الفاشل.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\theme1 -Base HEAD -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt`: `FAIL=0`، وتحذير بوجود عمليات Flutter ظاهرة.
- لم تُشغّل مجموعة كل ملفات `test/` المحتوية على `theme|contrast|dark`؛ يلزم تشغيلها لاحقاً. لا تغيير في goldens.
- ملاحظة نطاق: `dart format` أعاد تنسيق مقاطع قديمة غير مرتبطة في أربعة ملفات tonal؛ أُبقيت كما هي ولم تُحذف تغييراتها في هذا التقرير.
