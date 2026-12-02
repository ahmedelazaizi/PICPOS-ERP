# بوابة المجموعة الكاملة — دليل مختصر

السكربت: `tool/qa/run_full_gate.ps1` (يأخذ قفل Flutter بنفسه؛ لا تغلّفه بـ`flutter_serial.ps1`).

بوابة واحدة (قرار المالك 2026-12-02: المشروع كله PicPos؛ أُزيل معامل `-Brand` والبوابتان الأخريان):

```
powershell -NoProfile -File tool\qa\run_full_gate.ps1
```

يشغّل `flutter test test` مرة واحدة **بلا** `--dart-define=APP_BRAND`، لأن افتراض `Brand.id` صار `picpos` (`lib/core/config/brand.dart`) فالبوابة تختبر الافتراض الحقيقي.

`-Target <path>` يضيّق المسار (الافتراضي `test`)، مثلاً:
`powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test/unit/brand_picpos_test.dart`

## البيئة (يوفّرها السكربت)
- SQLCipher حقيقي عبر `tool/qa/with_sqlcipher.ps1` (فلا يُتخطّى `bookings_inventory_test`).
- PG الاختباري على `127.0.0.1:55432` فقط (`TEST_DB_*`)؛ ممنوع 5432/5433.
- السجل: `D:\qa\logs\full_gate_picpos_<stamp>.log` وبجواره `.exit`.

## الوسم `default-brand` (أُلغي)
- حُذف من `dart_test.yaml`؛ لا اختبار يعتمد على علامة غير PicPos. لا تُضِف وسماً ولا `skip` مشروطاً بالعلامة.
- قاعدة: لا نتخطى اختباراً بسبب البيئة؛ نوفّر البيئة الصحيحة له.