# بوابة المجموعة الكاملة — دليل مختصر

الأمر الواحد الذي يشغّل الكل (لا تغلّفه بـ`flutter_serial.ps1`؛ كل دفعة تأخذ قفل Flutter بنفسها فيتناوب العمال):

```
powershell -NoProfile -File tool\qa\run_full_gate.ps1
```

البوابة تختبر البناء الحقيقي (PicPos، قرار المالك 2026-12-02)؛ لا معامل علامة.

## ما يُشغَّل
الملفات **تُكتشف** من `test/` ولا تُسرد: مجلد جديد يدخل تلقائياً في الهدف `misc`. `-List` يطبع الخطة بلا تشغيل.

| الهدف | المجلدات تحت `test/` |
|---|---|
| `structural` | `structural`, `static` |
| `security` | `security` |
| `money` | `integration`, `scenarios`, `qa_e2e`, `phase0`…`phase7`, `audit_repro`, `accounting`, `assessment` |
| `services` | `services`, `core`, `data`, `domain`, `tool` |
| `unit` | `unit` |
| `widget` | `widget`, `presentation` |
| `devices` | `e2e_fleet`, `integration_devices`, `device_lab`, `phone_e2e` |
| `misc` | كل ما عدا ذلك (`perf`, `print_audit`, `rc1_arabic`, `spike`, `e2e` بلا PostgreSQL، والجذر) |
| `timing` | الملفات الموسومة `timing` (حدّ زمني بالساعة): وحدها وبلا توازٍ (`-j 1`) |
| `pg` | كل ملف PostgreSQL أينما كان (الوسمان `pg` و`needs_postgres`، و`integration_pg`، و`pg_e2e`) |

هدف منفرد أو أكثر، أو اسم مجلد، أو مسار:

```
powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target money
powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target scenarios,security
powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test/unit/brand_picpos_test.dart
```

## البيئة (يوفّرها السكربت)
- SQLCipher حقيقي عبر `tool/qa/with_sqlcipher.ps1`. في شجرة عمل جديدة: يستعير DLL الشجرة الرئيسية ويبني hook الحزمة `sqlite3` باختبار صغير (كان غيابه يوقف التشغيل قبل أول اختبار).
- PostgreSQL: `PG_TEST_DSN` إن ضبطه المستدعي (`127.0.0.1:55432/picpos_qa_*` فقط)، وإلا حاوية `picpos-cloud-test-postgres-1` بقاعدة مؤقتة تُنشأ وتُحذف. ممنوع 5432/5433.
- الملفات الموسومة تعمل بـ`--run-skipped`. غير الموسومة (`pg_env`) بلا هذا الخيار، لأن فيها أدوار حمل ثقيل تقررها متغيرات البيئة.
- لا خادم PostgreSQL، أو `-NoPg`: تُسرد الملفات تحت `NOT RUN` في الملخص. `-RequirePg` يجعل ذلك فشلاً.
- دفعات من 4000 حرف كحد أقصى (`flutter.bat` يمر بـ`cmd.exe` وحدّه 8191).

## المخرجات
- `D:\qa\logs\full_gate_picpos_<stamp>.log`: الملخص (سطر لكل دفعة، كل فشل، أسباب التخطي وعددها، ما لم يُشغَّل).
- `D:\qa\logs\full_gate_picpos_<stamp>\<batch>.log`: السجل الكامل لكل دفعة.
- `D:\qa\logs\full_gate_picpos_<stamp>.exit`: ‏0 = كل الدفعات خضراء. دفعة بلا سطر نتيجة = فشل.

## خارج `all`
- `golden` (لقطات معالج البدء): خاصة بخط ويندوز وتنعيمه، فتفشل على جهاز آخر بلا عيب في المنتج. `-Target golden` (يضبط `PICPOS_GOLDENS=1`).
- `http_e2e` (17 ملفاً): أسطول أجهزة عبر HTTP حقيقي على PostgreSQL، طويل ومتسلسل. `-Target http_e2e`.
- اختبارات الحمل والقياس (`QA_BULK_LOAD`, `QA_PGPERF`, `QA_SOAK`, `PG_L2_ROLE`, `PG_L6_ROLE`, `QA_STAB_PG`): تبقى متخطاة بسببها المعلن، ويعدّها الملخص.

## قاعدة
لا نتخطى اختباراً بسبب البيئة؛ نوفّر البيئة الصحيحة له.
