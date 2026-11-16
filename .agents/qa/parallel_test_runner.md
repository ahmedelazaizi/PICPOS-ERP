# تشغيل مجموعة اختبارات سطح المكتب بالتوازي (Sharded Runner)

الأدوات: `tool/qa/run_suite_sharded.ps1` · `tool/qa/build_file_weights.ps1` · `tool/qa/prove_sharding.ps1`
السجلات: `D:\qa\logs\sharded_<timestamp>\` · مساحة العمل المؤقتة: `D:\qa\shards\run_<timestamp>\` (تُحذف آخر التشغيل).

## 1) السبب الجذري لخطأ `sqlite3.dll errno 183`

- كل تشغيل `flutter test` يُنفّذ hook الـ native assets الخاص بحزمة `sqlite3` ثم **ينسخ** الـ dll إلى مسارات **داخل المشروع**:
  `D:\PICPOS-ERP\build\native_assets\windows\sqlite3.dll` و `.dart_tool\lib\sqlite3.dll`
  (ويُنزّل/يخزّن نسخة في `.dart_tool\hooks_runner\shared\sqlite3\build\download-<hash>\`).
- عملية `flutter test` ثانية على **نفس مجلد المشروع** تحاول النسخ فوق ملف موجود/محمّل → `PathExistsException ... errno = 183`
  (الدليل: `D:\qa\logs\atom6_0.log`، المسار `_copyNativeCodeAssetsToBundleOnWindowsLinux` في `native_assets.dart`).
- إذن المشترَك هو **مجلد المشروع نفسه** (`build/` و `.dart_tool/`) وليس النظام. لا علاقة لـ `TEMP` أو `PUB_CACHE`.
- جانبي: `hooks_runner\shared\sqlite3\build` فيه مئات المجلدات `download-*` (≈1.6MB لكل واحد) تتراكم ولا تُنظَّف (يمكن تنظيفها يدويًا لاحقًا).

## 2) التوازي الموجود أصلًا

`flutter test` يشغّل **8 ملفات اختبار معًا** افتراضيًا: الافتراضي في `package:test` هو `numberOfProcessors ~/ 2`
والجهاز فيه i9-9980HK (8 أنوية / 16 معالج منطقي / 31.7GB RAM). لا يوجد `concurrency` في `dart_test.yaml`.
أي أن التشغيل الحالي ليس تسلسليًا بل 8-way داخل عملية واحدة؛ لذلك مكسب الـ sharding محدود ما لم يكن هناك جزء غير مستغلّ من الـ CPU.

## 3) التصميم

- `run_suite_sharded.ps1` يأخذ القفل `Global\PicposFlutterSerial` **مرة واحدة** للتشغيل كله (الـ shards لا تأخذه).
- يجمع ملفات `git ls-files 'test/*_test.dart'` ويستثني `integration_pg/` و `pg_e2e/` و `e2e/` (متخطّاة افتراضيًا بالوسوم في `dart_test.yaml`) إلا مع `-IncludeSkippedByDefault`.
- كل shard له **جذر مشروع خاص** `D:\qa\shards\run_<ts>\sN\` فيه: `.dart_tool` خاص و `build` خاص و `_tmp` (TEMP/TMP) خاص،
  + NTFS junctions لكل المجلدات العليا (lib, test, packages, assets, installer, docs ...) + نسخ من `pubspec.yaml` وملفات الجذر الصغيرة (مثل `logo.PNG`).
  `package_config.json` نسبي (`../`) فيُنسخ ويعمل مع `--no-pub`. لا يُكتب شيء مشترك وقت الإقلاع → لا تصادم.
- كل shard يُشغَّل بـ `dart.exe flutter_tools.snapshot test ...` مباشرة (وليس `flutter.bat`) لأن `cmd.exe` يرفض أكثر من 8191 حرفًا؛
  وتُقسَّم قائمة الملفات لـ chunks ≤ 24000 حرف تُشغَّل تباعًا داخل نفس الـ shard.
- الموازنة: LPT حسب `D:\qa\logs\sharded_file_weights.json` (مدة كل ملف بالثواني، تُبنى بـ `build_file_weights.ps1` من سجلات json لتشغيلات سابقة)، وإلا حسب حجم الملف (×1.8 لـ widget).
- **shard `seq` مخصص تسلسلي (concurrency=1)** للملفات التي تربط منفذًا ثابتًا أو تستعمل قاعدة PG مشتركة (`picpos_qa_*`, `:55432`, المنافذ 18443/18090/9191/55644, `HttpServer.bind(..., <رقم>)`).
- الدمج: `summary.json` + `failing_files.txt` + سجل/‏json لكل shard وchunk. shard فاشل لا يوقف الباقي. exit code = 1 إذا فشل أي شيء.
- `-Changed <ref>`: **FAST-CHECK فقط، وليس بديلًا عن التشغيل الكامل** — اختبارات `test/` الملامسة لأسماء ملفات `lib/` المتغيّرة + كل `structural/` و `static/`.

## 4) الأوامر

```powershell
# الكل (الافتراضي K=3)
powershell -NoProfile -File tool\qa\run_suite_sharded.ps1 -Shards 3
# مجموعة جزئية
powershell -NoProfile -File tool\qa\run_suite_sharded.ps1 -Shards 3 -Only 'test/structural/**','test/unit/api*'
# فحص سريع للتغييرات منذ commit (ليس بديلًا عن الكامل)
powershell -NoProfile -File tool\qa\run_suite_sharded.ps1 -Changed HEAD~5
# خطة التقسيم فقط
powershell -NoProfile -File tool\qa\run_suite_sharded.ps1 -Shards 3 -ListOnly
# بعد أي تشغيل: حسّن التوازن للتشغيل القادم
powershell -NoProfile -File tool\qa\build_file_weights.ps1 -Dirs D:\qa\logs\sharded_<ts>
```

## 5) النتائج المقيسة (مجموعة جزئية: 332 ملفًا = `test/structural` + 200 ملف `unit`، 3448 اختبارًا)

القياس تم والجهاز **محمّلًا 100% CPU** بسبب عمليات وكلاء آخرين، فالأرقام متحفّظة وغير مستقرة.

| التشغيل | الزمن | النتيجة |
|---|---|---|
| عملية واحدة (`flutter test` الافتراضي، 8-way) | 748s | +3448 passed |
| 3 shards + seq، التشغيل 1 | 861s | 3444 passed, 1 skipped, 1 failed (انظر أدناه) |

| 3 shards + seq، التشغيل 2 | 860s | نفس الفشل |
| 3 shards + seq، التشغيل 3 (مع أوزان مدد حقيقية وربط كل المجلدات) | 876s | 3446 passed, 1 failed |

**لا تسريع في القياس الحالي (748s مقابل 860-876s)** والأرقام 3446+1 = 3447 مقابل 3448 (فرق 1 اختبار غير مفسَّر حتى الآن). الفشل الوحيد في الثلاثة تشغيلات هو 	est/structural/brand_artifact_guard_test.dart (a): ينجح في التشغيل العادي وينجح داخل التشغيل أحادي العملية، ويفشل داخل جذر الـ shard — على الأرجح ملف/مجلد في جذر المشروع لا ينسخه الـ shard (استثنيت *.txt/*.bat/*.md/*.zip من نسخ ملفات الجذر). **هذه ثغرة معروفة في الأداة لم تُغلق بعد**: التشغيل الكامل بها غير موثوق حتى تُصلح (الحل المقترح: ربط/نسخ كل ملفات الجذر الصغيرة بلا استثناء ما عدا lutter_*.log).

أخطاء errno 183: 0 في التشغيلات الثلاثة بـ 4 عمليات flutter متزامنة (أثبت العزل).

**الاستنتاج المهم:** ملف واحد `test/structural/picpos_permission_parity_test.dart` يستغرق ≈ **840 ثانية** وحده (يحدد الزمن الكلي للمجموعة الجزئية).
زمن أي تشغيل متوازٍ لا يقل عن زمن أطول ملف. والمجموعة الكاملة فيها 45 ملفًا من 332 زادت مدتها عن 60s في هذا القياس.
لذلك: الـ sharding لا يعطي مكسبًا حقيقيًا قبل (أ) فحص سبب بطء هذا الملف (يمسح `lib/` كاملًا عبر `library_source` — يلزم تخزين مؤقت للقراءة)، و(ب) عدم وجود حمل CPU آخر على الجهاز.
فشل التشغيل 1 (`brand_artifact_guard_test`) سببه أن الإصدار الأول من الأداة لم يربط مجلد `installer/` داخل جذر الـ shard — أُصلح بربط كل المجلدات العليا.
لم أستنتج وجود أي `errno 183` أو مشكلة sqlite في أي تشغيل (فحص السجلات: 0 مرة).

## 6) القيود والمخاطر

- الاختبارات التي تكتب داخل مجلدات المشروع (عبر junction) تكتب في المجلد الحقيقي المشترك؛ لم أجد حالة، لكن لو ظهرت يجب نقل الملف لـ `seq`.
- الاختبارات التي تفحص `test/` ككل تعمل لأن `test` مربوط كاملًا (الاختيار على مستوى الملفات المُمرَّرة فقط).
- اكتشاف المنافذ/قواعد PG بالـ regex تقريبي؛ راجع `seq.files.txt` في مجلد السجلات. القاعدة: لا تُشغّل اختبارات `picpos_qa_*` إلا عبر `seq`، والـ PG المسموح `127.0.0.1:55432` فقط (لا 5432/5433).
- الإقلاع البارد لكل shard يعيد تشغيل hook الـ sqlite3 (قد يحتاج الشبكة لتنزيل الـ dll) ويكلّف عشرات الثواني.
- أكثر من 16 عملية اختبار متزامنة على 16 معالجًا منطقيًا لا تفيد؛ `--concurrency` لكل shard = `max(2, 16/K)`.
- الـ K الموصى به: **3** (K=2 لو الجهاز مشغول بوكلاء آخرين). لا تتوقع مكسبًا قبل حل الملف الطويل أعلاه.
- الأداة لا تعدّل `lib/` ولا الاختبارات؛ والقفل العام يبقى واحدًا لتشغيل الـ sharded كله.

