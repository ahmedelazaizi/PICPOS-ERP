# Phase 6C — القوائم والتقارير المالية

## (أ) قائمة التحقق

- ✔ البند 1/6 — FS-06: إصلاح قراءة بند الإهلاك في التقرير فقط؛ يعتمد الربط أولاً، ثم `6213` (حساب الترحيل الحالي)، ثم `5207` للتوافق القديم. اختبار المسار الحقيقي في `test/phase6/statements/fs06_depreciation_statement_test.dart`: فشل قبل الإصلاح بـ`Expected 100, Actual 0`، ونجح بعده. صافي الربح بقي عند `-1008.333`.
- ✔ البند 2/6 — FS-07: مبيعات VAT أصبحت مبيعات الأستاذ بعد طرح المرتجعات وخصومات الفواتير. خصم الفاتورة يجلب من `sales_invoices.discount` مع مراعاة التاريخ ومركز التكلفة والفرع ونطاق الصلاحيات والمخزن. إعادة تشغيل `fs_01` لم تعد تسجل فشل V5. لم أغير تسمية السطر المعروض أو أرقام المشتريات، لأن التدقيق يذكر قرار تسمية غير محسوم.
- ✔ البند 3/6 — FS-08: تصنيف سندات القبض والصرف والشيكات يجري بحسب أنواع المراجع الفعلية، وسند الصرف يُفصل عن الرواتب عبر الطرف المقابل `2131`؛ اختبار `fs08_cash_flow_classification_test.dart` نجح: مقبوضات العملاء `140`، الموردون `200`، الرواتب `1000`، الشيكات التمويلية `0`، ومجموع الأقسام يساوي `netChange`. البداية الحمراء كانت `0` بدل `140`، وظهر لاحقاً `1200` كموردين قبل فصل الرواتب.
- ✔ البند 4/6 — FS-10: الاستعلام المحسوب وإعادة التجميع يستبعدان القيود `is_deleted`; في مسار `DeltaPullService` الفعلي لـ`journal_entries`، يُطبّق `deleted_at` كوَسم حذف ناعم، ثم يُضبط `is_deleted = true` وتُعاد أرصدة حسابات أسطر القيد بدالة `JournalSyncStrategy` القائمة. `fs10_journal_soft_delete_sync_test.dart` يثبت الرصيد المخزّن والمحسوب صفراً بعد ورود الحذف؛ وY1 في `fs_03` ناجح.
- ✔ البند 5/6 — FS-26: مسارات trial balance/income statement/balance sheet باتت تمرر مجموعة `branchIds` في استعلام واحد بدلاً من جمع استعلام لكل فرع؛ التدفقات كانت تطبق ذلك مسبقاً. اختبار `fs_26_region_null_journal_test.dart` نجح: `expectedEach=10.0 actual={trialBalance.cashMovementDebit: 10.0, incomeStatement.totalRevenue: 10.0, balanceSheet.totalAssets: 10.0}`.
- ✔ البند 6/6 — FS-14/15/16/25: FS-14 قائم في كود المركز (`صافي مبيعات اليوم (بعد المرتجعات)` والمرتجعات موسومة بأنها مطروحة بالفعل)، وV8 ناجح. FS-15 يعرض هامش صافي الربح و`—` عند إيراد غير موجب؛ اختباره ناجح. FS-16 أبقى الربح التناسبي وأظهر حاشية تقديرية؛ القرار الأقل مخاطرة المسموح به، مع بقاء V9 العددي `136.24113475177302` مقابل `136.66700000000003` موثقاً كاختلاف تقديري لا يُخفى. FS-25 يعرض قسم التكلفة حتى عند الصفر ويوسع التصدير؛ اختباره ناجح.

## (ب) الأوامر والمخرجات الحرفية

- الأمر الأولي: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/financial_statements/fs_01_cycle_reconciliation_test.dart test/audit_repro/financial_statements/fs_03_journal_dashboard_test.dart test/audit_repro/financial_statements/fs_26_region_null_journal_test.dart -RunSkipped`
  - سجلت مخالفات V1–V9 وY1 وFS-26. FS-26 تعذر تحميله بخطأ `No named parameter with the name 'safeId'`.
- بعد الإصلاح الأولي: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase6/statements/fs06_depreciation_statement_test.dart`
  - قبل إصلاح الإنتاج: `Expected: ... <100> Actual: <0.0>` و`Some tests failed.`
  - بعد إصلاح الإنتاج: `00:03 +1: All tests passed!`
- أحدث FS-01: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/financial_statements/fs_01_cycle_reconciliation_test.dart -RunSkipped`
  - بقي V9 وحده: `Expected 136.66700000000003`, `Actual 136.24113475177302`; V3/V4/V5/V6/V8 لم تظهر ضمن الإخفاقات. النهاية: `00:03 +17 -1: Some tests failed.` حُفظ الاختلاف كحاشية تقديرية مرئية في FS-16 بدلاً من تغيير الربح التناسبي.
- FS-03 بعد تثبيت المعالجة: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/financial_statements/fs_03_journal_dashboard_test.dart -RunSkipped`
  - `00:08 +5: All tests passed!`; O1 يعرض `صافي الإيراد=-93.333`، والمرتجع الصحيح `100 - 20/3 = 93.333`. خصم المورد `10` مُرحّل إلى `4316` كدخل آخر فلا يدخل صافي المبيعات. حُدّث توقع O1 مع تعليق حسابي؛ لم يُحذف الاختبار.
- FS-26 بعد الإصلاح: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/financial_statements/fs_26_region_null_journal_test.dart -RunSkipped` — `00:02 +1: All tests passed!` ثم `expectedEach=10.0 actual={trialBalance.cashMovementDebit: 10.0, incomeStatement.totalRevenue: 10.0, balanceSheet.totalAssets: 10.0}`.
- FS-15: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase6/statements/fs15_dashboard_margin_test.dart` — `00:00 +2: All tests passed!`.
- FS-25: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase6/statements/fs25_income_statement_export_test.dart` — `00:00 +1: All tests passed!`.
- FS-08: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase6/statements/fs08_cash_flow_classification_test.dart` — `00:02 +1: All tests passed!`; asserts receipts `140`, supplier payments `200`, salaries `1000`, financing checks `0`, and operating+investing+financing equals `netChange`.
- FS-10: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase6/statements/fs10_journal_soft_delete_sync_test.dart` — `00:01 +1: All tests passed!` بعد نقل مسار الحذف إلى part مستقل؛ يثبت `isDeleted` والرصيدين المخزّن والمحسوب صفراً.
- PG FS-04: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/financial_statements/fs_04_pg_parity_pg_test.dart -PgDsn postgres://postgres@127.0.0.1:58500/postgres` — `00:34 +1: All tests passed!`; `PG1 closing→313 = 120.0`.
- تكافؤ Phase 6C: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase6/statements/phase6_statements_pg_parity_test.dart -PgDsn postgres://postgres@127.0.0.1:58500/postgres` — `00:31 +1: All tests passed!`، يشمل الحذف الوارد عبر المسار الحقيقي.
- Phase 4 PG: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase4/fiscal_overlap/fiscal_overlap_pg_reports_test.dart -PgDsn postgres://postgres@127.0.0.1:58500/postgres` — أخفق أول تشغيل على قاعدة شاركها `fs_04` (`Expected false, Actual true` لقيد السنة 2)؛ بعد إعادة إنشاء الحاوية النظيفة نجح `00:29 +1: All tests passed!`.
- اختبارات التكامل PG المطابقة: `pg_bank_statement_match_uniqueness_pg_test.dart` — `00:59 +2: All tests passed!`; `report_builder_structured_filter_pg_test.dart` — `00:30 +5: All tests passed!`; `reservation_parties_backfill_pg_test.dart` — `00:32 +2: All tests passed!`.
- التحليل النهائي على 16 ملفاً: `flutter analyze` — `No issues found! (ran in 46.4s)`. شمل DAO/part، sync service/part، الشاشات المعدّلة، واختبارات Phase 6C والـguards.
- `file_size_ratchet_test.dart` — `00:02 +1: All tests passed!`; `analytics_parity_test.dart` — `00:02 +6: All tests passed!`; لم يُرفع baseline.
- المحاولات الحمراء للـratchet: DAO بحجم `87,300` مقابل `87,078`، ثم `delta_pull_service.dart` بحجم `77,699` مقابل `76,374`. نُقل منطق التقارير إلى `accounting_reports_adjustments.dart`، ومعالجة حذف اليومية إلى `delta_pull_journal_soft_delete.dart`؛ نجح الفحص النهائي دون رفع baseline.
- فشل `analytics_parity` الأول لأنه بحث داخل DAO وحده بعد نقل منطق الإهلاك؛ عدّلت الاختبار ليفحص DAO وpart مع إبقاء assertion، ثم نجح (`00:02 +6`).
- `dark_mode_guard_test.dart` — `00:00 +3: All tests passed!`; `i18n_coverage_test.dart` و`i18n_runtime_safety_test.dart` — `00:05 +1: All tests passed!` لكل ملف.

## (ج) الملفات المعدلة

- `lib/data/database/database.dart` و`lib/data/database/daos/accounting_reports_adjustments.dart` (جديد): تسجيل part جديد ونقل استعلام خصومات الفواتير، اختيار حساب الإهلاك، واستعلام تصنيف التدفقات من ملف DAO المتجاوز للحجم.
- `lib/data/database/daos/accounting_reports_dao.dart`: قراءات FS-06/07/08، مع الحفاظ على هدف الاختبار البنيوي بأن كود الحساب المخصص يبقى في ملف extension.
- `lib/data/repositories/drift_accounting_repository.dart`: استبعاد المحذوف من الرصيد المحسوب وتمرير `branchIds` دفعة واحدة للتقارير الثلاثة؛ أزيلت فروع جمع غير قابلة للوصول بعد مسار DAO متعدد الفروع.
- `lib/data/database/daos/purchase_payments_dao.dart`: استبعاد القيود المحذوفة من إعادة تجميع الرصيد المخزَّن.
- `lib/services/sync/strategies/journal_sync_strategy.dart`, `lib/services/delta_pull_service.dart`, و`lib/services/delta_pull_journal_soft_delete.dart` (جديد): معالجة حذف `journal_entries` الوارد من `pullTable`; يُحفظ `deleted_at` typed، ويُضبط `is_deleted`، ثم تُعاد أرصدة الحسابات المتأثرة.
- `lib/presentation/dashboard_picpos/dashboard_profit_margin.dart` و`lib/presentation/dashboard_picpos/screens/dashboard_picpos_screen.dart`: عرض هامش صافي الربح وشرطة عند الإيراد غير الموجب.
- `lib/presentation/accounting_picpos/income_statement_export_rows.dart` و`lib/presentation/accounting_picpos/financial_statements_picpos_screen.dart`: أسطر التصدير الناقصة وإظهار قسم COGS عند الصفر.
- `lib/presentation/screens/reports/sales_report_screen.dart` و`assets/i18n/en.json`: حاشية تقديرية مرئية وترجمتها.
- الاختبارات الجديدة: `fs06_depreciation_statement_test.dart`, `fs08_cash_flow_classification_test.dart`, `fs10_journal_soft_delete_sync_test.dart`, `fs15_dashboard_margin_test.dart`, `fs25_income_statement_export_test.dart`, `phase6_statements_pg_parity_test.dart` تحت `test/phase6/statements/`.
- الاختبارات المعدلة: `test/structural/analytics_parity_test.dart` يفحص DAO وpart دون إزالة assertion؛ `fs_03_journal_dashboard_test.dart` يثبت أثر الخصم المورد الصحيح على صافي المبيعات.

أُخذت نسخ قبل التعديل عبر `Backup-ForTask phase6c` لكل ملف قائم عُدّل؛ الملفات الجديدة أُنشئت حديثاً. الفروق المقصودة فقط هي الأسطر أعلاه؛ لم أشغّل `dart format`.

## (د) التحقق

- التحليل النهائي: `flutter analyze` على 16 ملفاً معدّلاً — `No issues found! (ran in 46.4s)`.
- حزمة `test/audit_repro/financial_statements` شُغّلت ملفاً ملفاً مع `-RunSkipped`: `fs_00`, `fs_02`, `fs_03`, `fs_05`, `fs_26`, `bank_bounced_cheque` نجحت؛ `fs_04_pg_parity_pg_test.dart` نجح على PG؛ `fs_01` بقي فيه V9 وحده. تشغيل `fs_01`: `00:04 +17 -1`, والمتوقع `136.66700000000003` والفعلي `136.24113475177302`.
- Phase 2: كلا الملفين `fiscal_period_reopen_audit_test.dart` و`fiscal_statements_phase2_test.dart` نجحا (`+1`, `+6`). Phase 4: كل اختبارات credit-void/fiscal-overlap/no-invoice-cap/repository نجحت؛ اختبارات PG الثلاثة نجحت بعد تشغيل fiscal-overlap على حاوية نظيفة (`00:29 +1`, و`00:34 +1`, و`00:41 +1`).
- السيناريوهات المتاحة A/B/C/C2/C3/C4/D/F/H/J/K/L/N نجحت؛ `sc_m_bins_fefo_test.dart` skipped صراحةً لأنه مغطى بملفات أخرى؛ E/G/I غير موجودة.
- كل ملفات مجموعة report/statement/trial-balance/balance-sheet/income-statement/cash-flow/VAT/reconciliation/dashboard اكتملت invocation ملفاً ملفاً؛ 14 إخفاق تجميع من دفعة بدأت أثناء تحرير المصدر أُعيدت بعد الاستقرار ونجحت، ومعها PG reservation backfill `00:32 +2`. بقي إخفاقان في ملفات widgets غير المعدلة: `report_filter_bar_test.dart` لا يجد `ChoiceChip` لسابق «اليوم» (`Expected exactly one matching candidate`)، و`sales_by_classification_report_test.dart:200` يطلب تبويباً غير موجود (`RangeError: index 1`). أعيد تشغيلهما منفردين وبقي الفشلان؛ لم أغيرهما.
- الحراس `file_size_ratchet`, `analytics_parity`, `dark_mode_guard`, `i18n_coverage`, `i18n_runtime_safety` نجحت؛ baseline لم يُرفع. مخرجات الحراس الأخيرة: `file_size_ratchet` `00:02 +1`, `analytics_parity` `00:02 +6`, والباقي `All tests passed!`.
- اختبارات PG التابعة للمطابقة انتهت، والحاوية الخاصة على `127.0.0.1:58500` أزيلت (`docker rm -f phase6c-statements-pg`)، وتحقق `docker ps --filter name=phase6c-statements-pg` لم يُظهر حاوية.
- ملاحظة FS-16: V9 يظل فرقاً رقمياً مقصوداً موثقاً كحالة تقديرية ظاهرة، لا كتأكيد تطابق.

## (هـ) المخاطر والتراجع

- FS-06: قبلها يطابق التقرير `5207` فقط؛ بعدها يقرأ ربط الغرض ثم `6213` ثم `5207` legacy. التغيير للعرض فقط ولا يغير المصروف/الربح؛ التراجع: إرجاع `_resolveDepreciationReportCode` في part والنداء إلى النسخة الاحتياطية.
- FS-07: قبلها أساس VAT لا يخصم مرتجعات المبيعات أو خصم الفاتورة؛ بعدها يستخدم sales less returns وخصومات `sales_invoices.discount` ضمن نطاق التاريخ/مركز التكلفة/الفرع/الصلاحية/المخزن. لا تُعدل قيود أو فواتير؛ التراجع: استرجاع استعلام صافي المبيعات ومساعد الخصومات من النسخة الاحتياطية.
- FS-08: قبلها تجميع نوع السند وحده يخلط دفعة المورد والراتب؛ بعدها يُصنف السند بحسب الطرف `2131`، مع إبقاء إجمالي حركة النقد كما هو. التراجع: استرجاع `knownOperating` واستعلام/تصنيف الطرف المقابل من النسخة الاحتياطية.
- FS-10: قبلها مسار `DeltaPullService` يكتب `deleted_at` فقط ولا يعلّم قيد اليومية بـ`is_deleted` أو يعيد أرصدته؛ بعدها يُحفظ التاريخ typed، ويُعلّم القيد، وتُعاد أرصدة حسابات خطوطه بالدالة القائمة التي تستثني المحذوف. لم تُحذف أو تُعدل خطوط القيد؛ هذا مزامنة لوسم حذف صادر من الخادم. التراجع: استرجاع فرع `journal_entries` وpart `delta_pull_journal_soft_delete.dart`، وواجهة إعادة الحساب في strategy فقط.
- FS-26: قبلها كان هناك جمع فرع-بفرع يعيد تكرار القيود `branch_id IS NULL`؛ بعدها يُمرر `branchIds` لاستعلام واحد في DAO. حذف مسارات الدمج القديمة غير القابلة للوصول مكافئ بعد فروع empty/multi؛ التراجع: إعادة المقاطع من النسخة الاحتياطية.
- FS-16: قبلها الربح التناسبي مع احتمال تقديمه كمتحقق؛ بعدها بقيت المعادلة الأقل مخاطرة وأضيفت ملاحظة ظاهرة عند غياب بنود المرتجع؛ لا يُخفى اختلاف V9.
- لم يُحذف منطق أعمال، ولم تُعدّل مبالغ القيود المرحلة أو خطوطها، ولم يحدث commit/push/reset/checkout/stash أو تشغيل UI/فأرة.
## (و) ضغط التعليقات

لم أختصر تعليقات لتجاوز سقف الحجم؛ نقلت تعليق تفسير ترتيب الإهلاك verbatim مع المنطق إلى part الجديد. نصه الأصلي:

```dart
// Depreciation posting currently targets 6213. Honor an explicit purpose
// mapping first, then the posted-account code, and retain 5207 for legacy
// databases. This is report-only: the amount remains an expense once.
```

- Checkpoint: نقلت استعلامات الإهلاك/خصومات فواتير المبيعات والتدفقات المعروفة إلى `accounting_reports_adjustments.dart`; `file_size_ratchet` و`analytics_parity` نجحا دون تعديل baseline، والاختبار البنيوي يفتش DAO وpart.
- Checkpoint: O1 حُسم حسابياً؛ المرتجع `100 - 20/3 = 93.333`، وخصم المورد `10` إلى `4316` دخل آخر لا يخصم من المبيعات. الاختبار نجح بعد توثيق الحساب.
- Checkpoint: مسار DeltaPull الوارد لـ`journal_entries` يعلّم الحذف الناعم ويعيد أرصدة الحسابات؛ اختبارات SQLite وPG لهذا المسار نجحت.
- [2026-11-02 19:17] Checkpoint: أزلت انفجار الوسائط في استعلامَي التدفقات وخصومات الفواتير باستخدام records مسماة كطلب واحد، وأخرجت تطبيق الحذف الوارد إلى دوال قصيرة. دفعة الاختبارات المتزامنة رصدت أخطاء تجميع أثناء تحرير المصدر الجزئي؛ صُححت البنية، ولا أعدّ نتائج تلك الدفعة نهائية قبل إعادة التشغيل على الحالة المستقرة.
- [2026-11-02 19:38] Checkpoint: بعد نقل معالجة الحذف الناعم إلى part مستقل، نجح file_size_ratchet؛ تحليل 16 ملفاً انتهى بـ No issues found!؛ اختبار FS-10 على SQLite وPhase6 PG parity على PostgreSQL نجحا على المسار الفعلي.
- [2026-11-02 20:23] نقطة فحص نهائية: FS-06/07/08/10/26 وFS-14/15/16/25 مكتملة؛ اختبارات المطابقة والتحليل PG نجحت، baseline الحجمي لم يتغير، الحاوية الخاصة أُزيلت. استثناءات الاختبار الموثقة: V9 التقديري واختبارا widget غير المعدلين.

CHECKLIST: 6/6