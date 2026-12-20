# DEFECT-363 — تقرير التنفيذ

## الحالة
- الشجرة: `D:\PICPOS-lanes\def363`، الفرع `lane/def363`، الرأس قبل التعديل `5452bcb355d7713e3143fd67397255900f7f06e7`.
- قرأت `D:\qa\wave3_map\FROZEN_KEEP.txt`؛ ملفات `lib/presentation/screens/` مدرجة ومجمّدة. لم ألمسها.
- `country_profile.dart` يشتق `CountryProfile` عبر تبديل مستقل عند غياب `countryCode` (JOD→Jordan وEGP→Egypt)، ولا يستخدم كائن `FirstRunCurrencyDefaults` فعلياً. أبقيت هذا المعنى دون تغيير؛ تغيير `FirstRunCurrencyDefaults.eInvoice` يؤثر في معالج التشغيل الأول فقط عبر `selectCurrency`.

## التغييرات
- `lib/domain/models/first_run/first_run_currency.dart`: جعلت قيمة الفوترة الافتراضية `none` لكلا العملتين مع إبقاء VAT والدقة 16/3 و14/2.
- `lib/domain/models/first_run/first_run_invalidation.dart`: حدّثت وصف السلوك؛ يبقى `eInvoiceTouched` حاكماً، لذا لا يُمحى الاختيار اليدوي عند تبديل العملة.
- `test/unit/first_run/first_run_domain_test.dart`: غيّرت توقعات JOD وEGP في اختبار اشتقاق المعالج إلى `none`؛ أضفت تأكيد الدقة وتأكيد بقاء اختيار الأردن اليدوي بعد التحويل إلى EGP مع الضريبة 14.
- `test/widget/first_run/first_run_currency_test.dart`: غيّرت توقعات الحالة الافتراضية بعد اختيار JOD/EGP إلى `none` (السطران 55 و61)، وتوقع إعداد `show_eta_einvoice` بعد الإنهاء إلى `false` (السطر 81)، لأن EGP لم يعد يفعّل ETA تلقائياً.
- لم أغيّر `first_run_profile_roundtrip_test.dart` أو `first_run_server_paths_test.dart` لأن Jordan/Egypt فيها اختيارات صريحة يدوية وتختبر حفظها/تحويلها، لا افتراض المعالج.
- لم أغيّر `einvoice_country_profile_test.dart` لأن توقعاته تثبت ملف البلد الضريبي المستقل عن اختيار الفوترة الافتراضي في المعالج.
- لم تُعدّل أي ملفات تحت `lib/presentation/screens/` أو مخطط/قاعدة/ملفات مولّدة/اعتماديات.

## التحقق
- `flutter test --no-pub test/unit/first_run/first_run_domain_test.dart`: `All tests passed!` (23).
- `flutter test --no-pub test/unit/first_run/first_run_profile_roundtrip_test.dart`: `All tests passed!` (8). ظهرت رسائل تسجيل غير قاتلة `MissingPluginException` من النسخ الاحتياطي الاختباري لـ`path_provider`.
- `flutter test --no-pub test/unit/first_run/first_run_server_paths_test.dart`: `All tests passed!` (11).
- `flutter test --no-pub test/widget/first_run/first_run_currency_test.dart`: اجتاز بعد تحديث توقع ETA؛ `All tests passed!` (3).
- `flutter test --no-pub test/unit/einvoice_country_profile_test.dart`: `All tests passed!` (19)، مؤكداً استمرار اشتقاق ملف الدولة.
- المحاولة الأولى لاختبار الواجهة فشلت فقط عند توقع `show_eta_einvoice = true` القديم في السطر 81؛ بعد تصحيحه للاعتماد المغلق نجح الاختبار.
- `flutter test --no-pub test/unit/first_run/`: `All tests passed!` (62).
- `flutter test --no-pub test/widget/first_run/`: `All tests passed!` (160).
- بقيت ملفات الاسم المطابق الأخرى، والتحليل، اختبار الطفرة، `verify_delivery.ps1`، و`test/structural` غير منفذة بعد.
- سجلت المجموعتان رسائل/تحذيرات اختبارية غير قاتلة بشأن `path_provider`/binding وDrift، مع خروج ناجح.
