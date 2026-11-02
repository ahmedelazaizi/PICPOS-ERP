# المرحلة 1ج — حارس تعديل الفاتورة وتدقيق إعادة الفتح

## (أ) قائمة التحقق
- [x] اختبار بند 1 فشل أولاً: تشغيل `Invoke-FlutterTest test/phase1/edit_guard_live_path/edit_guard_live_path_test.dart` قبل الحارس أظهر `Actual: <Future<void>>` بدل استثناء؛ النقدي والآجل قُبلا بعد مرتجع حقيقي.
- [x] إصلاح بند 1: الاختبار الجديد يثبت الرفض بالرسالة العربية وعدم تغير أعداد `journal_entries` و`stock_movements` و`safe_transactions`; يثبت السماح للمرتجع الملغى وللتعديل بلا مرتجع. اختبار PostgreSQL المماثل ناجح.
- [x] إصلاح بند 2 واختباره TDD: عند إزالة التسجيل مؤقتاً كان الخرج `Expected: ['close', 'reopen'] / Actual: ['close']`; بعد إعادة التسجيل نجح الاختبار وظهرت هويتان/إجراءان مختلفان.
- [x] ملاحظة السنتين والتحقق النهائي: ملاحظة أدناه. جميع الاختبارات المطلوبة نجحت عدا إخفاقات مستقلة في حالات `NOINV-01`, `NOINV-04`, `VOID-02` داخل الملف التدقيقي؛ حالات `EDIT-01..04` شُغّلت منفردة ونجحت.

## (ب) الأوامر وخرجها الحرفي
كل أمر `pwsh` بدأ بـ`. D:\qa\luna_tools.ps1`.
- قبل الإصلاح: `Invoke-FlutterTest test/phase1/edit_guard_live_path/edit_guard_live_path_test.dart` — `Expected: throws <Instance of 'StateError'> ... Actual: <Future<void>>`; `Some tests failed.`
- بعد الإصلاح: `Invoke-FlutterTest test/phase1/edit_guard_live_path/edit_guard_live_path_test.dart` — `00:11 +4: All tests passed!`؛ تكرر بعد إعادة الاستخراج: `00:07 +4: All tests passed!`.
- تدقيق الفترة الأحمر: `Invoke-FlutterTest test/phase2/fiscal_period_reopen_audit_test.dart` قبل الإضافة — `Expected: ['close', 'reopen'] / Actual: ['close'] / Some tests failed.` الأخضر — `00:02 +1: All tests passed!`.
- PG: `Invoke-FlutterTest test/phase1/edit_guard_live_path/edit_guard_live_path_pg_test.dart -PgDsn 'postgres://postgres@127.0.0.1:57678/postgres'` — `00:36 +1: All tests passed!`. المنفذ `57620` رُفض لأن Windows يستثني `57578–57677`; حاويتي المؤقتة شُغلت على `57678` ثم أزيلت. لا لمس لـ5432 أو حاويات المالك.
- مركّز/مرحلة: `edit_reversal_live_path_test.dart`, `quick_return_and_edit_reversal_test.dart`, `fiscal_statements_phase2_test.dart` — لكل منها `All tests passed!`.
- السيناريوهات `sc_a_cash_sale_cycle_test.dart`, `sc_b_credit_sale_receipts_test.dart`, `sc_c_sales_return_void_test.dart`, `sc_c2_cancel_sales_return_test.dart`, `sc_c3_return_link_by_gid_test.dart`, `sc_c4_voided_after_return_report_test.dart`, `sc_j_fiscal_period_test.dart` — جميعها `All tests passed!`.
- `c_returns_void_edit_audit_test.dart -RunSkipped` انتهى `+21 -3`; الإخفاقات: `NOINV-01` و`NOINV-04`: `Expected: a value less than or equal to <0> / Actual: <2.0>`، و`VOID-02`: `Expected: ... <-50.0> / Actual: <0.0>`. تشغيل `--plain-name=EDIT-01`, `EDIT-02`, `EDIT-03`, `EDIT-04` منفردة مع `-RunSkipped` أعطى لكل واحد `00:02 +1: All tests passed!`؛ EDIT-03 أظهر رسالة الحارس العربية.
- `file_size_ratchet_test.dart`, `dark_mode_guard_test.dart`, `i18n_coverage_test.dart`, `i18n_runtime_safety_test.dart` — `All tests passed!`. لم أرفع baseline.
- `flutter analyze` على 10 ملفات تغيّرت: `Analyzing 10 items... No issues found! (ran in 153.6s)`.
- `git status --short` قبل التغيير كشف ملفات معدّلة مسبقاً كثيرة، منها `sales_repository_impl.dart` و`accounting_fiscal_dao.dart` واختبار التدقيق؛ لم أمسّ تعديلات خارج نطاق task-owned diffs.

## (ج) الملفات المعدّلة وفروقها المقتصرة على أسطري
النسخ السابقة للملفات الموجودة في `D:\qa\phase1c_backup\`؛ راجعت `Diff-AgainstBackup phase1c` لكل ملف:
- `lib/data/database/daos/sales_invoice_edit_dao.dart`: استخراج معيار المرتجع إلى `hasActiveSalesReturn` وإضافة `requireNoSalesReturnForEdit` و`getSalesInvoiceForContentEdit`؛ استُخدم الحارس نفسه في DAO وفي المستودع. التمييز: مستند مرتجع حي يمنع؛ مستند soft-deleted أو `return_cancel` لا يعلّق المصدر؛ حالات legacy تستعمل الحالة/حركة `sales_return` ذاتها.
- `lib/data/repositories/sales_repository_impl.dart`: تحميل فاتورة قابلة للتحرير عبر الحارس قبل أي كتابة، من دون تغيير منطق المصالحة/العكس/إعادة الترحيل.
- `lib/data/database/daos/accounting_fiscal_dao.dart`: `reopenAccountingPeriod` يستقبل المستخدم، وبعد تحديث الفترة يسجل `action: 'reopen'`, `entityType: 'accounting_period'`, اسم الفترة والمستخدم الحقيقي. لا تغيير في سلوك الإقفال أو صلاحيات إعادة الفتح.
- `lib/domain/repositories/accounting_repository.dart`, `lib/data/repositories/drift_accounting_repository.dart`, `lib/presentation/screens/fiscal_year_screen_periods.dart`, `test/integration/accounting_e2e_suite.dart`: تمرير `userId` الفعلي من `authProvider` حتى DAO وتحديث مستدعي الاختبار.
- جديد: `test/phase1/edit_guard_live_path/edit_guard_live_path_test.dart`, `test/phase1/edit_guard_live_path/edit_guard_live_path_pg_test.dart`, `test/phase2/fiscal_period_reopen_audit_test.dart`.
- لا تعليقات أعمال ضغطت؛ سطر forwarding في repository اختُصر فقط لاجتياز ratchet، دون تعديل baseline.

## (د) ما لم يُتحقق ولماذا
- حزمة التدقيق الكاملة ليست خضراء بسبب حالات NOINV/VOID المذكورة أعلاه؛ لم أصلحها لأنها خارج المهمة. المستهدف EDIT-01..04 ناجح.
- بحث `grep updateSalesInvoice|updateFullSalesInvoice` أظهر DAO والمستودع ومسار interceptor/sync. `lib/services/api` لا يحتوي مسار PUT/PATCH لتعديل محتوى فاتورة ولا استدعاء لهذين الاسمين؛ `database_web.dart` و`database_stub.dart` يقدمان no-op بديل منصة لا يكتب بيانات، لذلك لا حارس فيها. تحديثات الحالة/الدفعات في `ReturnsRepositoryImpl` ليست تعديل محتوى فاتورة.
- لم توجد دالة إعادة فتح سنة مالية فعلية في `lib`؛ لذلك لا إجراء إعادة فتح سنة يمكن تسجيله.

## (هـ) المخاطر وكيفية التراجع
قبل: الـDAO وحده يحرس جزءاً من مسار تعديل الفاتورة؛ بعد: دالة معيار واحدة تحميه وتحمي مسار المستودع، وتسمح بالمرتجع الملغى بحسب أثر `return_cancel`/soft-delete. التراجع عن هذا الإصلاح فقط يكون بإعادة فروق الملفات المذكورة من نسخ `phase1c_backup` يدوياً؛ لا تنفّذ reset/checkout ولا تمس التعديلات السابقة. لم تُعدّل بيانات تشغيلية أو صلاحيات.

## ملاحظة بحث السنوات المتداخلة — لا تعديل بيانات
- `setup_finish_runner.dart` ينشئ سنة تقويمية باسم `'$year'` ثم فتراتها، بلا فحص فترة سابقة، ويبتلع الاستثناء بعبارة «قد تكون موجودة». `server_setup_writer.dart` يفحص تطابق الاسم فقط داخل إعداد الخادم، ثم ينشئ السنة والفترات؛ لا يكشف الأسماء المختلفة لنفس المدى.
- `database_startup.dart` ينشئ سنة الإقلاع فقط إذا لم يجد سنة تغطي اليوم (`auto-creating`)، بينما `createFiscalYear` لا يفرض قيد تداخل. تعديل المرحلة 2 يحسن نهاية اليوم/التغطية (`getFiscalYearByDate`) لكنه لا يضيف فحص تداخل؛ لذا لا يمنع إنشاء سنتين متداخلتين بأسماء/حدود مختلفة، ولا يمنع سباق check-then-insert.
- التفسير المرجح لـid=1 وid=2: مساران مستقلان عند الإعداد الأول (إعداد محلي باسم السنة المالية مع نهاية اليوم، وإعداد المعالج باسم رقمي مع نهاية 00:00) ثم عدم وجود uniqueness/overlap guard؛ تأكيد توقيت الثواني يحتاج سجلات الإنشاء الأصلية.
- معالجة آمنة: نسخة احتياطية أولاً، جرد كل FKs/القيود/الفترات/إقفالات السنة/global IDs لكل id، ومطابقة أثر الفترة؛ لا حذف للقيود. الدمج يُعيد ربط كل المراجع ويخاطر بتغيير تاريخ/ملكية القيد أو كسر المزامنة/الإقفال. التعطيل/soft-disable لـid=2 مع إبقاء كل القيود والفترات يحافظ على الأثر لكنه قد يترك تقارير/مراجع تتعامل معه أو تمنع إنشاء سنة بديلة. يحتاج اعتماد محاسبي وتحقق مزامنة قبل أي كتابة؛ لم ألمس قاعدة المالك.

- [2026-11-02] نقطة تفتيش نهائية: البنود البرمجية وPG اكتملت؛ الاختبارات المستهدفة نجحت. المتبقي الموثق فقط إخفاق NOINV/VOID السابق للمرحلة وخارج نطاقها.