# بوابة المجموعة الكاملة — دليل مختصر

السكربت: `tool/qa/run_full_gate.ps1` (يأخذ قفل Flutter بنفسه؛ لا تغلّفه بـ`flutter_serial.ps1`).

| الأمر | ماذا يشغّل | متى |
|---|---|---|
| `-Brand default` | المجموعة كاملة بالعلامة الافتراضية UralCash (فيها اختبارات الوسم) | بوابة الإصدار الأولى |
| `-Brand picpos` | المجموعة كاملة بـ`APP_BRAND=picpos` **ما عدا** الوسم (`-x default-brand`) | بوابة PicPos |
| `-Brand default-only` | الاختبارات الموسومة `default-brand` وحدها (`-t default-brand`) بالعلامة الافتراضية | تحقق سريع بعد تغيير يمس العلامة |

`-Target <path>` يضيّق المسار (الافتراضي `test`).

## البيئة (يوفّرها السكربت)
- SQLCipher حقيقي عبر `tool/qa/with_sqlcipher.ps1` (فلا يُتخطّى `bookings_inventory_test`).
- PG الاختباري على `127.0.0.1:55432` فقط (`TEST_DB_*`)؛ ممنوع 5432/5433.
- السجل: `D:\qa\logs\full_gate_<brand>_<stamp>.log` وبجواره `.exit`.

## الوسم `default-brand`
- يُعلَن في `dart_test.yaml` (`tags: default-brand: {}`).
- يوسَم به ما يتحقق من سلوك UralCash الافتراضي ويفشل بالتصميم تحت picpos: ملف `test/unit/brand_isolation_test.dart` كاملاً (`@Tags`)، وحالة UralCash في `finance_performance_screen_wiring_test.dart` (`tags:`).
- قاعدة: لا نتخطى اختباراً بسبب البيئة؛ نوفّر البيئة الصحيحة له (العلامة الافتراضية لهذه الاختبارات).
- اختبار جديد خاص بالعلامة الافتراضية يُوسَم بنفس الوسم.