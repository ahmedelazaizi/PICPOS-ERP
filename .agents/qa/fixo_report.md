# fixo — المركز المالي لسنة مقفلة يعدّ ربحها مرتين (ج‑1)

الفرع `lane/fixo` على `89e48ec58`. بلا commit/push، بلا مخطط ولا pubspec ولا نصوص ترجمة جديدة.

## السبب
أرصدة الميزانية كانت تضم قيد `fiscal_close` (المؤرخ بآخر يوم) في الأرباح المبقاة، ثم تضيف ربح الفترة نفسها من قائمة الدخل التي تستبعد القيد.
وظهر بالاختبار وجه ثانٍ: قيد الإقفال واحد للشركة كلها، على فرع واحد ومركز تكلفته (أو بلا فرع)، فكان عرض الفرع أو مركز التكلفة يختل في السنة التالية أيضاً.

## الإصلاح (عرض فقط)
- بلا فلتر: يُستبعد من الأرصدة إقفال الفترة المعروضة وحده (من بداية سنتها المالية). إقفالات السنوات الأقدم تبقى في الأرباح المبقاة.
- بفلتر فرع أو مركز تكلفة أو صلاحية فروع: تُستبعد كل قيود الإقفال، ونتيجة السنوات المقفلة تُحسب من حركة النطاق نفسه وتُدمج في سطر الأرباح المبقاة.
- بتاريخ آخر يوم بعد الإقفال يظهر المركز كما كان قبله: الربح في «صافي الأرباح (دوري)»، وليس في 313.
- قيود الإقفال والبيانات وأرقام قائمة الدخل لم تتغير.

## الملفات
- `lib/data/database/daos/accounting_reports_dao.dart`
- `lib/data/database/daos/accounting_reports_adjustments.dart` (المنطق الجديد)
- `lib/data/database/daos/accounting_fiscal_dao.dart` (نُقل جمع السنوات السابقة، وصار يخدم المفتوحة والمقفلة)
- `test/integration/balance_sheet_closed_year_test.dart`
- `test/integration_pg/balance_sheet_closed_year_pg_test.dart`
- `test/integration_pg/_support/balance_sheet_closed_year_cases.dart`

`database.dart` لا فرق فيه عن القاعدة (قد يظهر `M` في `git status` بسبب نهايات الأسطر؛ `git diff` لا يدرجه).

## المستهلكون
كلهم يستدعون `AppDatabase.getBalanceSheet` فيشملهم الإصلاح: شاشة القوائم المالية (ومنها تصديرها وطباعتها PDF)، مركز التقارير (`statement_source.dart`)، `reporting_repository_impl`، `drift_accounting_repository`، التحليلات المالية (`financial_analytics_provider`). الويب يبني من الشيفرة نفسها (لم أشغّل بناء ويب).
لقطات السحابة/تطبيق الإدارة (`admin_snapshot_builder`) لا ترسل ميزانية؛ تستعمل قائمة الدخل وميزان المراجعة، فلم تتأثر.

## الفحوص
- أحمر أولاً: الحالات الخمس فشلت على SQLite وعلى PostgreSQL (مثال: حقوق ملكية 2840 بدل 2170).
- أخضر: 5/5 على SQLite و5/5 على PostgreSQL.
- `verify_delivery.ps1`: ‏`FAIL=0`، تحذير واحد (عمليات dart/flutter كانت تعمل).
- `dart analyze lib test`: ‏482 ملاحظة، `exit=2`. تحليل `database.dart` (ويشمل أجزاءه) وملفات الاختبار الجديدة أعطى ملاحظة `info` واحدة في ملف الحالات، ثم أصلحتها.
- **بعد تشغيلات 5/5** نُقل المنطق من ملف جزء جديد إلى `accounting_reports_adjustments.dart` لأن سطر `part` في `database.dart` مسار محظور، وعُدّل سطر `expect` واحد في الاختبار. لم يُعد تشغيل PostgreSQL بعد النقل.
- الملفات المطابقة ومستهلكو الميزانية و`test/structural`: ‏1658 ناجحة، نحو 48 متخطاة، `exit=0` (اختبارات PG الموسومة متخطاة). النقل جرى أثناء هذا التشغيل.
- على الشيفرة النهائية: اختبار العيب على SQLite و`fiscal_close_no_double_balance` و`file_size_ratchet` و`analytics_parity`: ‏17/17 (`D:\qa\logs\fixo_final.log`).

## ملاحظات خارج النطاق (لم أصلحها)
- `loadAccountRecords` في `financial_analytics_provider.dart` لا يستبعد `fiscal_close`، فأرصدة الإيراد والمصروف التفصيلية لسنة مقفلة تظهر صفراً.
- `getYearSummary` لا يستبعد `fiscal_close` ولا المحذوف.
- `ClosingEntryService` لا مستدعي له؛ قيده (إن وُجد في بيانات قديمة) على سنة سابقة غير مقفلة يبقى يُعدّ مرتين في العرض بلا فلتر.
- صفّان مفتوحان لمدى سنة واحدة يعدّان ربحها مرتين في «سنوات سابقة غير مقفلة» (ظهر أثناء إعداد الاختبار؛ الإنشاء العادي يمنع التداخل).
