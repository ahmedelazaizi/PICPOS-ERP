# إصلاحات الانحدار — المرحلة 6D

## سجل نقاط التحقق

### نقطة التحقق 1 — خط الأساس وعزل تعديلات الآخرين
- قُرئ `D:\qa\luna_charter.md` كاملاً قبل التعديل. بدأ كل أمر PowerShell بـ`. D:\qa\luna_tools.ps1`.
- شُغّلت الملفات الخمسة المطلوبة قبل الإصلاح. النتائج الحرفية الأولى:
  - `test/unit/presentation_db_import_guard_test.dart`: `Actual: ['lib/presentation/treasury_picpos/screens/payment_voucher_picpos_screen.dart', 'lib/presentation/treasury_picpos/screens/receipt_voucher_picpos_screen.dart']`.
  - `test/unit/voucher_numbering_grep_guard_test.dart`: `fixed_asset_cash_routing_dao.dart:92: voucherNumber: await generateInvoiceNumber('PV')` خارج معاملة.
  - `test/unit/audit_b_pg_backup_script_test.dart`: `Expected: contains 'KeepDays'`; والـrunbook `Expected: contains 'operator'`.
  - `test/unit/paper_status_counter_account_test.dart`: `Expected: <4> Actual: <181>` في حالتي بلا override وstale ID.
  - `test/integration/cloud_sync_i3_test.dart`: `Expected: <27.93> Actual: <35.53>` في `_expectTaxSale`، السطر 436.
- تعارض قائم يمنع تعديل `lib/data/database/daos/fixed_asset_cash_routing_dao.dart`: الملف غير متعقّب ويحوي مباشرةً التغيير المستهدف للبند (٢)؛ لم ألمسه ولم أضع استثناءً بلا إثبات من المستدعين. بقية التعديلات السابقة في الشجرة تُركت كما هي.

### نقطة التحقق 2 — حدّ المستودع
- نُقلت قراءة الفواتير المؤهلة للتخصيص إلى `ITreasuryRepository` عبر DTO لا يكشف صفوف Drift؛ استعملتها شاشتا القبض والصرف في العرض والفحص المسبق، وأزيل استيراد `data/database` من الشاشتين.
- `Invoke-FlutterTest test/unit/presentation_db_import_guard_test.dart` بعد الإصلاح: `00:00 +2: All tests passed!`.
- `Invoke-FlutterTest test/phase5/voucher_allocation_guard/voucher_allocation_guard_test.dart`: `00:00 +6: All tests passed!`.
- `Invoke-FlutterTest test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart`: `00:00 +0 ~1: All tests skipped.`؛ اختبار PostgreSQL يحتاج `-RunSkipped` و`-PgDsn`.
- `flutter analyze` على عقد المستودع والتنفيذ وشاشتي السند: `No issues found! (ran in 16.5s)`.

### نقطة التحقق 3 — إصلاح توقعات السلوك المعتمد وتوافق النسخ
- اختبار الشيك: قبل FS-05 كان النقدي يرحّل على حساب الغرض `1111` (المعرّف `4`) حتى إن أُضيفت الحركة لصندوق مربوط. بعد FS-05 صار الحساب المرتبط للصندوق المستلم هو الهدف (`181`). عُزلت حالة fallback بصندوق بلا ربط، وأضيفت حالة صريحة للربط؛ override المختار بقي كما هو، وحالة stale ID تختبر fallback القديم بصندوق غير مربوط. `Invoke-FlutterTest test/unit/paper_status_counter_account_test.dart`: `00:06 +5: All tests passed!`.
- اختبار البيع يقيس `credit('4121')` وحده عند السطر 436. حسب FS-09 أصبح 4121 إجمالياً: `35.53` بدلاً من `27.93`، والخصم المدين في 4212 يساوي `7.60`؛ الصافي `35.53 - 7.60 = 27.93` لم يتغير. أُضيفت assertions الثلاث مع تعليق يشرح القرار. `Invoke-FlutterTest test/integration/cloud_sync_i3_test.dart`: `00:11 +6 ~1: All tests passed!` (اختبار CLOUD_URL تخطّى لغياب البيئة).
- أضيف `-KeepDays` alias قديم على معامل `KeepDaily` مع بقاء `KeepWeekly`، ووُثّقت المسؤولية وتمرين الاستعادة ومسار السكربت في `docs/ops/POSTGRES-BACKUP.md`. قبول alias تحقّق في `-PruneOnly` دون اتصال. بعد إضافة المسار `scripts/backup_postgres.ps1` وعبارة `off the server`، انتهى الاختبار النهائي `Invoke-FlutterTest test/unit/audit_b_pg_backup_script_test.dart` بـ`00:00 +3: All tests passed!`.
- `scripts/test_postgres_backup_scripts.ps1` شُغّل بعد قراءة فرع الاتصال الذي يمرر `-Port 1`، بينما `-WhatIf` لا يتصل بقاعدة البيانات؛ النتيجة `ALL PASSED` مع نجاح parse/retention/WhatIf. فُحصت استدعاءات سكربت إصلاح تداخل السنوات، وظل `-KeepDaily 3650 -KeepWeekly 520` كما هو. لم ألمس حاويتي `picpos-ui-audit` و`ay-scan-postgres-v2`.
- اختبار الحارس النهائي `test/unit/audit_b_pg_backup_script_test.dart`: `00:00 +3: All tests passed!`. واختبار alias بـ`-PruneOnly -KeepDays 0 -KeepWeekly 0` قبل اتصال قاعدة البيانات طبع `KeepDays alias accepted in PruneOnly mode`.
- اختبار allocation PG النهائي بعد نقل implementation: `Invoke-FlutterTest test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart -RunSkipped -PgDsn postgres://postgres:phase6dtest@127.0.0.1:58631/postgres`: `00:02 +1: All tests passed!`. حاوية `phase6d-regression-pg` الخاصة أزيلت بعد التشغيل.
- تحقق Ratchet: المحاولة الأولى كشفت أن تنفيذ المستودع تجاوز السقف بـ525 بايت (`39100 > 38575`)، ثم نُقل التنفيذ إلى `treasury_open_invoice_reads.dart`، وأعاد `test/structural/file_size_ratchet_test.dart` أخيراً `00:00 +1: All tests passed!` دون تغيير baseline. ضغطت التعليق `/// Repository for treasury operations` إلى `/// Treasury.` وحذفت التعليق الوصفي بعده ليتسع حد الملف؛ وضغطت نص التعليق `/// Issue 14 — branch-scoped recent transactions. `branchIds == null``؛ `/// means full access (admin). The mapping body mirrors`; `/// [watchRecentTransactions] so consumers don't need to special-case`; `/// the scoped path.` إلى `/// Branch-scoped records; mapping mirrors [watchRecentTransactions].`
- إضافة غير موثقة قبل التعديل: فاتني أخذ `Backup-ForTask phase6d` لـ`lib/data/repositories/base_repository.dart` قبل أول تعديل، ثم أُخذت نسخة احتياطية لاحقاً قبل الخطوة التالية؛ أسجل ذلك كخرق إجرائي، لا كنسخة سابقة صالحة. لم يُرفع baseline.
- المراحل المحلية التي اجتازت حتى الآن: phase3 negative payment `+4`; phase4 credit void `+6`, fiscal overlap `+4`, no-invoice cap `+8`, fiscal repository `+4`; phase6 settlement postings `+5`, cash links `+6`, FS08 `+1`, FS06 `+1`, FS15 `+2`, FS25 `+1`, FS10 `+1`. `test/structural/analytics_parity_test.dart`: `+6`; `file_size_ratchet_test.dart`: `+1`.
- فحص callers للبند (٢): `_recordFixedAssetCashPayment` يُستدعى مرة واحدة من `createFixedAsset` داخل `transaction(() async {...})`؛ إثبات القراءة موجود في `fixed_assets_dao_ext.dart:155,266`. لا تعديل للملف المتعارض ذي الصلة.

### نقطة التحقق 4 — مصفوفة التحقق النهائي
- **خمسة ملفات الانحدار:** `presentation_db_import_guard_test.dart` `+2 PASS`; `audit_b_pg_backup_script_test.dart` `+3 PASS`; `paper_status_counter_account_test.dart` `+5 PASS`; `cloud_sync_i3_test.dart` `+6 PASS, 1 CLOUD_URL skipped`; `voucher_numbering_grep_guard_test.dart` يبقى الفشل المسجل: `fixed_asset_cash_routing_dao.dart:92: voucherNumber: await generateInvoiceNumber('PV')` خارج `transaction(...)`. لم يُعَد تشغيله بعد لأن الملف المستهدف متعارض وغير متعقّب، ولا يجوز تعديل منطقة عمل صاحبه.
- **phase5:** `voucher_allocation_guard_test.dart` `+6 PASS`; الأمر `Invoke-FlutterTest test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart -RunSkipped -PgDsn postgres://postgres:phase6dtest@127.0.0.1:58631/postgres` `+1 PASS` على الحاوية الخاصة.
- **phase3:** `negative_policy_and_payment_rejection_test.dart` `+4 PASS`.
- **phase4 local:** `credit_void_after_receipt_test.dart` `+6 PASS`, `fiscal_year_overlap_test.dart` `+4 PASS`, `no_invoice_return_cap_test.dart` `+8 PASS`, `repository_fiscal_year_test.dart` `+4 PASS`.
- **phase4 PG:** `credit_void_after_receipt_pg_test.dart` `+1 PASS`, `fiscal_overlap_pg_reports_test.dart` `+1 PASS`, `no_invoice_return_cap_pg_test.dart` `+1 PASS`، كلها عبر `-RunSkipped -PgDsn` على المنفذ 58631.
- **phase6 local:** `settlement_sales_discount_postings_test.dart` `+5 PASS`; `cash_box_ledger_links_test.dart` `+6 PASS`; `fs08_cash_flow_classification_test.dart` `+1 PASS`; `fs06_depreciation_statement_test.dart` `+1 PASS`; `fs15_dashboard_margin_test.dart` `+2 PASS`; `fs25_income_statement_export_test.dart` `+1 PASS`; `fs10_journal_soft_delete_sync_test.dart` `+1 PASS`.
- **phase6 PG:** `settlement_sales_discount_postings_pg_test.dart`, `cash_box_ledger_links_pg_test.dart`, `phase6_statements_pg_parity_test.dart` كلٌّ منها `+1 PASS` بواسطة `-RunSkipped -PgDsn` على المنفذ 58631.
- **scenarios:** شُغّلت منفردة `sc_a_cash_sale_cycle_test.dart +3`, `sc_b_credit_sale_receipts_test.dart +2`, `sc_c_sales_return_void_test.dart +16`, `sc_c2_cancel_sales_return_test.dart +1`, `sc_c3_return_link_by_gid_test.dart +1`, `sc_c4_voided_after_return_report_test.dart +1`, `sc_d_purchase_cycle_test.dart +4`, `sc_f_inventory_test.dart +6`, `sc_h_shift_test.dart +5`, `sc_j_fiscal_period_test.dart +5`, `sc_k_trial_balance_test.dart +10`, `sc_l_permissions_test.dart +5`, `sc_n_api_sale_test.dart +2`؛ كلها `All tests passed!`. `sc_m_bins_fefo_test.dart` تخطّى افتراضياً؛ `Invoke-FlutterTest test/scenarios/sc_m_bins_fefo_test.dart -RunSkipped` أعاد `+1: All tests passed!`.
- **structural:** الأربع `dark_mode_guard_test.dart`, `dark_mode_surface_tokens_test.dart`, `i18n_coverage_test.dart`, `i18n_runtime_safety_test.dart` اجتازت؛ `analytics_parity_test.dart` `+6 PASS`; `file_size_ratchet_test.dart` `+1 PASS`.
- **إعادة إنتاج البيانات المالية:** `Invoke-FlutterTest test/audit_repro/financial_statements/fs_01_cycle_reconciliation_test.dart -RunSkipped` أعاد `+17 -1`، V9 وحدها: `Expected: a numeric value within <0.01> of <136.66700000000003> / Actual: <136.24113475177302>`، الفرق `0.4258652482270122`؛ مطابق لقيد FS-16 خارج هذا الإصلاح.
- **تحليل Dart النهائي:** `flutter analyze lib/domain/repositories/treasury_repository.dart lib/data/repositories/base_repository.dart lib/data/repositories/treasury_open_invoice_reads.dart lib/data/repositories/treasury_repository_impl.dart lib/presentation/treasury_picpos/screens/payment_voucher_picpos_screen.dart lib/presentation/treasury_picpos/screens/receipt_voucher_picpos_screen.dart test/unit/paper_status_counter_account_test.dart test/integration/cloud_sync_i3_test.dart` أعاد `No issues found! (ran in 7.7s)`.
- **غير متحقق بسبب تعارض:** تعذّر إصلاح `voucher_numbering_grep_guard_test.dart` لأن تعديل `fixed_asset_cash_routing_dao.dart` يتداخل مع ملف غير متعقّب من عمل سابق، وحسب قاعدة المالك لم أعدله. `scripts/test_postgres_backup_scripts.ps1` اجتاز `ALL PASSED` (فرع الاتصال موجّه إلى المنفذ 1). لم تُمس قواعد/حاويات المالك أو المنفذ 5432؛ حاوية الاختبار الخاصة على 58631 أزيلت.

## فروق الملفات واستعادة التغيير
- `treasury_repository.dart`: إضافة `OpenInvoiceSnapshot` وعقد `getOpenInvoicesForParty`؛ التنفيذ في `treasury_open_invoice_reads.dart`، و`treasury_repository_impl.dart` يضيف mixin؛ الشاشتان تستخدمان المستودع في العرض والفحص المسبق بدلاً من قراءة قاعدة البيانات مباشرة، مع `isClientModeProvider` بدلاً من استيراد `sync_interceptor.dart`.
- `paper_status_counter_account_test.dart`: fixture صندوق مرتبط لإثبات `181`، واختبارات fallback قديم `4` بصندوق غير مربوط، وبقي اختبار override الصريح.
- `cloud_sync_i3_test.dart`: 4121 يساوي الإيراد الإجمالي `35.53`, 4212 المدين `7.60`, والصافي المؤكد `27.93`.
- `backup_postgres.ps1`: `KeepDays` alias إلى `KeepDaily` فقط؛ تبقى معاملات retention الحديثة دون تغيير. `POSTGRES-BACKUP.md`: مسؤولية operator وتمرين الاستعادة والمسار النصي للاختبار.
- استُخدم `Diff-AgainstBackup phase6d <path>` للملفات القائمة ذات النسخ الاحتياطية؛ `treasury_open_invoice_reads.dart` ملف جديد. ملف `base_repository.dart` أُخذت نسخته بعد أول تعديل نتيجة سهو موثق في نقطة 3، لذلك لا تمثل نسخة الأساس قبيل التعديل. التراجع: استعادة هَنكات هذه المهمة يدوياً من `D:\qa\phase6d_backup` وفق نسخة كل مسار، لا استبدال ملفات كاملة؛ لا تعِد ملفات المستودع أو DAO إلى نسخة كاملة لأن لديها تغييرات متزامنة.
- بقيت التعديلات الأولية غير التابعة كما ظهرت في `git status --short` عند البدء؛ لم تُحذف أو تُسترجع. لا commit ولا push.

## قائمة التحقق
- [x] (1) فحص فواتير التخصيص عبر Repository مُحقن؛ SQLite وPG phase5 أخضران.
- [ ] (2) حارس ترقيم السندات: caller مثبت داخل transaction، لكن تغيير marker/DAO محجوب بتعارض الملف غير المتعقّب؛ guard لم يُصلح.
- [x] (3) `KeepDays` alias والـrunbook متوافقان؛ اختبار audit أخضر.
- [x] (4) الصندوق المرتبط `181` والـfallback القديم `4` والـoverride موثقة باختبارات خضراء.
- [x] (5) FS-09 موثق رقمياً: `4121 35.53 - 4212 7.60 = net 27.93`؛ الاختبار الأخضر.
