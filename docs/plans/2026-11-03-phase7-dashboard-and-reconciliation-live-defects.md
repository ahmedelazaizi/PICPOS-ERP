# المرحلة 7 — عيبا التحقق الحي: مطابقة الخزائن (−10) ولوحة القيادة (0.00 / 85.86)

المصدر: `docs/plans/2026-11-03-final-live-verification-8.md` البندان 4 و6، واللقطتان `audit_ui_shots_2026-11-03_r11/safe-reconciliation-details.png` و`dashboard-refreshed.png`.

## نقاط التفتيش

- [01:20] قرأت الميثاق، المزوّد الجديد، اللقطتين، والتقرير الحي. استعلمت قاعدة الاختبار 56000 للقراءة فقط (`set default_transaction_read_only=on`).

### الدليل الأولي (قبل أي تعديل)

**أ) اللقطة لا تعرض المزوّد الجديد أصلاً.** النص الحرفي في تفصيل «الخزائن»: `مخزّن: 85.86 | محسوب: 95.86 | فرق: -10.00`. هذا النص من `lib/presentation/treasury_picpos/screens/treasury_picpos_screen.dart:597` داخل `_ReconciliationDialog` الذي ينادي `ReconciliationService.runFullReconciliation` (`:462`)، وقسم «الخزائن» هو `reconcileSafes()` (`lib/services/reconciliation_service.dart:152-170`): يقارن `safe.balance` من `_treasuryRepo.getSafesList()` بمجموع `safe_transactions`. أما `cashBoxLedgerReconciliationProvider` فـ`Grep` في `lib/` لا يجد له أي مستهلك غير تعريفه (`cash_box_ledger_reconciliation_provider.dart:29`) وإعادة تصديره في `treasury_providers.dart:5` ⇒ **لم يُوصل بأي شاشة في المرحلة 6ب**، ولذلك لا يظهر 1111 أبداً.

**ب) «المحسوب» 95.86 صحيح و«المخزّن» 85.86 قديم.** `safe_transactions` للصندوق 1 في القاعدة: `+34.95 −48.93 +90.87 +18.97 −10 +10 = 95.86`، و`safes.balance=95.86`. فالقيمة 85.86 لم تأتِ من القاعدة لحظة الفحص (00:47:55) بل من لقطة سابقة لسند القبض (00:43:48).

**ج) مصدر اللقطة القديمة:** `TreasuryRepositoryImpl.getSafesList()` (`treasury_repository_impl.dart:971-972`) = `db.watchAllSafes().first`. drift يشارك تيار الاستعلام المتطابق النشط ويعطي المشترك الجديد آخر قيمة مخزّنة. والتيار نفسه حيّ في تاب لوحة القيادة (`scopedSafesProvider` ← `watchSafesForBranches(null)` ← `watchAllSafes()`، `treasury_safe_queries_dao.dart:10-30`)؛ والتابات تبقى مبنية في `IndexedStack` (`app_main_screen_navigation.dart:163`). وكتابة الرصيد في سند القبض `adjustSafeBalance` (`treasury_voucher_dao.dart:245`) = `customStatement('UPDATE safes SET balance = balance + ? ...')` (`treasury_dao.dart:191-195`)، وكذلك فروع `createSafeTransaction` (`:228-243`). وتوثيق drift 2.30–2.32 حرفياً (`connection_user.dart:419-422`): «This method does not update stream queries on this drift database ... You can also call [markTablesUpdated] manually after awaiting [customStatement].» ⇒ لا إخطار لجدول `safes` ⇒ التيار يبقى على آخر قيمة.

**د) لوحة القيادة:** «إجمالي الصناديق والبنوك» = `dashboardCashBalanceProvider` (`treasury_providers.dart:114-123`) فوق نفس `scopedSafesProvider` ⇒ نفس اللقطة 85.86 (اللقطة نفسها في نظرة الخزينة 00:45:37). و«صافي الإيراد»/«عدد الفواتير» = `dashboardKpiProvider` (`dashboard_filter_provider.dart:95-139`): `FutureProvider.autoDispose` لا يراقب أي جدول، ولا يُبطله أحد (`Grep "dashboardKpiProvider"` في `lib/`: لا `invalidate`)، وتاب اللوحة حيّ منذ الدخول 00:20 في `IndexedStack` ⇒ النتيجة حُسبت مرة عند الدخول (قبل أول بيع 00:23:38) = 0.00 / 0 فاتورة وبقيت.

**هـ) الفرضية (د) «اليوم» محسوب مرة واحدة:** صحيحة كبنية (`DashboardFilterNotifier.build()` غير autoDispose يحسب `DateTime.now()` مرة، `dashboard_filter_provider.dart:32-42`) لكنها **ليست سبب هذا العيب**: الدخول 00:19:43/00:20 (تقرير التحقق السطران 8-9 وطابع `login.png`)، والمنطقة الزمنية للجهاز `Egypt Standard Time` +02:00، والفواتير `invoice_date=1793658218` = 2026-11-03 00:23:38 محلي و`1793658816` = 00:33:36 محلي؛ والشريط في اللقطة يعرض `٢٠٢٦/١١/٠٣ - ٢٠٢٦/١١/٠٣`. فالنطاق كان صحيحاً واليوم لم يتغير أثناء الجلسة.

- [01:45] نقطة تفتيش: الاختبار الأحمر كتبته وشغّلته (أدناه)، وأصلحت السببين؛ الاختباران أخضران. المتبقي: الحزم النهائية.

### Checkpoint ١ — السبب الجذري لـ−10 بالدليل ✔

**السبب:** كل كتابات رصيد الصندوق الروتينية (`adjustSafeBalance` وفروع `createSafeTransaction` في `treasury_dao.dart`) تستعمل `customStatement` الذي لا يُخطر تيارات drift. فتيار `watchAllSafes()` الحيّ (تاب اللوحة/الخزينة) يبقى على لقطة، و`ReconciliationService.reconcileSafes()` يقرأ «المخزّن» من `getSafesList()` = `watchAllSafes().first` ⇒ يأخذ اللقطة المشتركة القديمة (85.86، قبل سند القبض) بينما «المحسوب» استعلام مباشر على `safe_transactions` (95.86) ⇒ `85.86 − 95.86 = −10.00`. ليس المزوّد الجديد، وليس `accounts.balance`، وليس نطاق فرع/ترحيل، ولا مصروفاً مطروحاً.
**و1111 لا يظهر** لأن `cashBoxLedgerReconciliationProvider` بلا أي مستهلك في `lib/` (لم يُوصل بالحوار في 6ب).

**إعادة الإنتاج (أحمر، بالملفات الأصلية):** `test/phase7/live_dashboard_reconciliation_defects_test.dart` — صندوق نقدي افتراضي مرتبط بحساب فرعي، مزوّدات اللوحة/الخزينة مستمَع لها منذ البداية (تاب حيّ)، ثم بيع نقدي 100 ← مصروف (سند صرف) 10 ← سند قبض 10 مع قراءة بعد كل خطوة:
```text
'cash sale / scopedSafesProvider: actual=0.0 expected=100.0',
'cash sale / dashboard cash card: actual=0.0 expected=100.0',
'cash sale / reconcileSafes: stored=0.0 calculated=100.0 diff=-100.0',
'cash expense 10 / reconcileSafes: stored=0.0 calculated=90.0 diff=-90.0',
'cash receipt 10 / scopedSafesProvider: actual=0.0 expected=100.0',
'cash receipt 10 / reconcileSafes: stored=0.0 calculated=100.0 diff=-100.0',
'cash receipt 10 / ledger provider difference: actual=-100.0 expected=0.0'
```
(15 تعارضاً؛ المقتطف أعلاه حرفي.) الشكل نفسه للعيب الحي: «مخزّن» = لقطة التيار، «محسوب» = السجلّ الصحيح. في الجلسة الحية كانت اللقطة 85.86 (لا 76.89) لأن تيار `safes` تجدّد مرة ما بين 00:26 و00:43 من مسار لم أحدّده (لا سجل تشخيص في `D:\qa\ui_audit`)؛ هذا لا يغيّر السبب: سند القبض 00:43:48 كتب بـ`customStatement` فلم يتجدّد بعده، والشاشات الثلاث (نظرة الخزينة 00:45 والحوار 00:47 واللوحة 01:05) عرضت 85.86 نفسها.

### Checkpoint ٢ — إصلاح المطابقة باختبار ✔

1. `lib/data/database/daos/treasury_dao.dart`: `markTablesUpdated({safes})` بعد `customStatement` في `adjustSafeBalance`، وبعد سلسلة الفروع في `createSafeTransaction`. قبل: لا إخطار. بعد: إخطار `safes` (داخل المعاملة يؤجّله drift إلى الالتزام كما في كتابات API). SQL لم يتغيّر حرفاً ⇒ لا أثر على SQLite/PG في البيانات. لماذا: توصية drift الموثّقة نفسها. التراجع: حذف السطرين.
2. `lib/data/database/daos/commercial_papers_dao.dart`: `_cpCreditSafeForPaper`/`_cpDebitSafeForPaper` كانا ينسخان نفس `customStatement('UPDATE safes SET balance = balance ± ?')`؛ صارا `adjustSafeBalance(safe.id, ±paper.amount)` (نفس SQL؛ `balance + (−x)` ≡ `balance − x`) فيرثان الإخطار ويُضاف سطر `SAFE-MOVE` التشخيصي. الملف صغُر (سقفه 54729 لم يُمس). التراجع: إعادة الكتلتين من النسخة الاحتياطية.
3. عرض 1111: ملف جديد `lib/presentation/treasury_picpos/widgets/cash_box_ledger_reconciliation_card.dart` (بطاقة قراءة فقط داخل الحوار: لكل صندوق «الصندوق | الأستاذ | فرق» وسطر 1111 غير المرتبط)، و`treasury_picpos_screen.dart`: استيراد + إدراج البطاقة بعد بطاقات التقرير + `ref.invalidate(cashBoxLedgerReconciliationProvider)` داخل `if (mounted)` عند «إعادة الفحص». 3 مفاتيح جديدة في `assets/i18n/en.json` (والمفتاح `تم فحص {p0} — {p1} فرق{p2}` موجود أُعيد استعماله). بأرقام القاعدة الحية ستعرض: صندوق الكاشير — 111-00001: 95.86 | 144.79 | −48.93، و1111: 0.00 | −48.93 | 48.93. التراجع: حذف السطور الثلاثة والملف الجديد والمفاتيح.

الأخضر: `Invoke-FlutterTest test/phase7/live_dashboard_reconciliation_defects_test.dart` ⇒ `00:04 +2: All tests passed!`.
اختبار البطاقة `test/phase7/cash_box_ledger_reconciliation_card_test.dart`: أحمر مع ملف الشاشة الأصلي `00:01 +1 -1: treasury reconciliation dialog renders the card [E]  Expected: contains 'const CashBoxLedgerReconciliationCard()'`، وأخضر بعد الإدراج `00:00 +2: All tests passed!`. (ملاحظة صدق: ودجت البطاقة كُتب قبل اختبارها؛ الأحمر أُثبت بإعادة الشاشة الأصلية مؤقتاً.)

### Checkpoint ٣ — سبب لوحة القيادة بالدليل ✔

- «صافي الإيراد 0.00 / 0 فاتورة» = الفرضية (أ): `dashboardKpiProvider` `FutureProvider.autoDispose` لا يراقب أي جدول ولا يُبطَل من أي مسار حفظ، وتاب اللوحة حيّ في `IndexedStack` منذ الدخول 00:20 ⇒ نتيجة ما قبل أول بيع (00:23:38) بقيت. (ب) لا مرشّح يستثني: المزوّد المبنيّ من جديد يقرأ الرقم الصحيح (الضابط في الاختبار `freshKpi.invoiceCount == 1`، `revenue == 100`). (جـ) لا TTL في المسار (`getIncomeStatement`/`getSalesAnalytics` استعلامات مباشرة). (د) مرفوضة كسبب لهذه الجلسة (الدخول بعد منتصف الليل، انظر هـ أعلاه) وتبقى خطراً كامناً موثّقاً أدناه.
- «إجمالي الصناديق 85.86» = سبب العيب ١ نفسه (نفس تيار `safes`).
- الأحمر (الملف الأصلي): `dashboard KPIs refresh after a sale while the dashboard tab stays open [E]  Expected: <1>  Actual: <0>`، والضابط المبني من جديد اجتاز قبله (السطر 137 هو تأكيد التاب الحي).

### Checkpoint ٤ — إصلاح اللوحة باختبار ✔

`lib/data/providers/dashboard_filter_provider.dart`: مزوّد جديد `dashboardDataChangeProvider` (عدّاد فوق `db.tableUpdates(TableUpdateQuery.onAllTables([journalEntries, journalEntryLines, salesInvoices]))`) و`ref.watch(dashboardDataChangeProvider)` أول سطر في `dashboardKpiProvider`. قبل: حساب مرة. بعد: يعاد الحساب بعد كل التزام يمسّ القيود/الفواتير (يبقى العرض السابق أثناء إعادة التحميل). لم يتغيّر أي استعلام أو مرشّح. التراجع: حذف المزوّد والسطر والاستيرادين. بطاقة الصناديق أصلحها البند ٢ (لا تعديل عليها).
الأخضر: الاختبار نفسه `00:04 +2: All tests passed!`.

**خطر كامن غير مُصلح (الفرضية د):** `DashboardFilterNotifier.build()` غير autoDispose ويحسب «اليوم» مرة؛ تطبيق يبقى مفتوحاً عبر منتصف الليل يبقى على «أمس» حتى ينقر المستخدم «اليوم». لم أغيّره لأن الدليل ينفي أنه سبب هذا العيب ولأن تغييره يمسّ سلوك المرشّح المشترك مع شاشة التحليلات؛ اقتراح: إعادة حساب الحدود عند القراءة حين `_selectedPeriod=='today'`.

**مواضع مشابهة لم أُصلحها:** `lib/services/api/data/api_data_treasury.dart:301,417,440` (معالجات API في وضع الخادم، `customStatement` على `safes` بلا إخطار) — خارج المسار الحي ويستحق مهمة مستقلة بإضافة `db.markTablesUpdated({db.safes})`. ومزوّد 6ب لا يراقب القيود (يتجدّد مع تيار `safes` أو بالإبطال)؛ صار مقبولاً لأنه يُبنى عند فتح الحوار ويُبطَل عند «إعادة الفحص».

### Checkpoint — تكافؤ PostgreSQL (جولة التصحيح)

- اختبار جديد `test/phase7/live_safe_reconciliation_pg_test.dart` (`@Tags(['pg'])`) على حاويتي الخاصة `phase7-recon-parity` (`postgres:16-alpine`، `127.0.0.1:58710`). أول تشغيل فشل بسبب الـfixture لا الكود: `AppException(SHIFT_REQUIRED_FOR_CASH_REFUND) ... treasury_repository_impl.dart 320:9 TreasuryRepositoryImpl.createPaymentVoucher` لأن `drawerMovementAllowed` يسأل عن ورديّة على فرع الخزنة والمستخدم بلا `user_branch_access`؛ صُحّح الـfixture بـ`openShift(userId, 0, branchId: safe.branchId)` (معامل قائم في التوقيع).
- أحمر على PG بـ`treasury_dao.dart` الأصلي (أُعيد مؤقتاً ثم استُرجع وتطابقت البصمة `True`):
```text
00:38 +0 -1: PostgreSQL: safe watchers and reconcileSafes follow every live step [E]
  cash sale / reconcileSafes: stored=0.0 calculated=100.0
  cash expense 10 / reconcileSafes: stored=0.0 calculated=90.0
  cash receipt 10 / scopedSafesProvider: 0.0 vs 100.0
  cash receipt 10 / reconcileSafes: stored=0.0 calculated=100.0
```
- أخضر على PG بعد الإصلاح: `00:34 +1: All tests passed!`.
- اختبارات PG للمرحلة 6 على الحاوية نفسها: `cash_box_ledger_links_pg_test.dart` ⇒ `00:34 +1: All tests passed!`؛ `settlement_sales_discount_postings_pg_test.dart` ⇒ `00:41 +1: All tests passed!`؛ `phase6_statements_pg_parity_test.dart` ⇒ `00:32 +1: All tests passed!`.
- أُزيلت الحاوية: `docker rm -f phase7-recon-parity` ثم `docker ps -a --filter name=phase7-recon-parity` أعاد قائمة فارغة. لم تُمسّ 5432 ولا `ay-scan-postgres-v2`؛ و`picpos-ui-audit` قُرئت فقط.

### Checkpoint — سقوف الحجم والتحليل (جولة التصحيح)

- أحجام LF (طريقة `file_size_ratchet_test` نفسها) مقابل السقف: `treasury_dao.dart` 18503 / 30720 (غير مدرج)؛ `commercial_papers_dao.dart` 54414 / 54729 (صغُر من 54503 قبل تعديلي)؛ `dashboard_filter_provider.dart` 6055 / 30720؛ `treasury_picpos_screen.dart` 27419 / 30720؛ `cash_box_ledger_reconciliation_card.dart` 3050 / 30720. `git status --short test/structural/file_size_baseline.txt` فارغ ⇒ الـbaseline لم يُمسّ.
- **ضغط التعليقات:** لم أضغط ولم أحذف أي تعليق. الأسطر الوحيدة المحذوفة هي كتلتا `customStatement` في `commercial_papers_dao.dart` (منقولة حرفياً في قسم الفروق أعلاه)، وهما كود استُبدل بـ`adjustSafeBalance` بالـSQL نفسه، لا تعليقات.
- `flutter analyze` على الملفات الثمانية (5 في `lib/` و3 اختبارات في `test/phase7/`) ⇒ `No issues found! (ran in 46.8s)`.

### Checkpoint ٥ — الحزم النهائية ملفاً ملفاً (جولة التصحيح) ✔

الأمر لكل ملف: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest <ملف>` (و`-RunSkipped` لـ`financial_statements`)، والقائمة = كل `test/phase7` و`test/phase6` و`test/scenarios` و`test/phase1|3|4|5`، وكل ملف اسمه يحوي `dashboard|reconciliation|treasury_providers|cash_box|commercial_paper|paper_status|cheque`، والاختبارات البنيوية الخمسة. آخر سطر حرفي لكل ملف (التشغيل الجماعي، 91 ملفاً):
- `test/data/daos/commercial_papers_dao_test.dart` ⇒ `00:09 +5: All tests passed!`
- `test/integration/bank_reconciliation_cycle_test.dart` ⇒ `00:02 +1: All tests passed!`
- `test/integration/cheque_drawer_v186_test.dart` ⇒ `00:06 +4: All tests passed!`
- `test/integration/commercial_papers_lifecycle_test.dart` ⇒ `00:11 +8: All tests passed!`
- `test/integration/full_reconciliation_cutoff_test.dart` ⇒ `00:20 +20: All tests passed!`
- `test/integration/inventory_gl_reconciliation_test.dart` ⇒ `00:03 +3: All tests passed!`
- `test/integration/party_balance_reconciliation_test.dart` ⇒ `00:06 +6: All tests passed!`
- `test/integration/treasury_reconciliation_test.dart` ⇒ `00:00 +15: All tests passed!`
- `test/phase1/api_and_input_guards/cash_flow_category_label_test.dart` ⇒ `00:00 +1: All tests passed!`
- `test/phase1/api_and_input_guards/product_price_validation_test.dart` ⇒ `00:03 +3: All tests passed!`
- `test/phase1/api_and_input_guards/shift_summary_contrast_test.dart` ⇒ `00:00 +2: All tests passed!`
- `test/phase1/api_and_input_guards/signed_shift_diff_test.dart` ⇒ `00:00 +1: All tests passed!`
- `test/phase1/edit_guard_live_path/edit_guard_live_path_test.dart` ⇒ `00:08 +4: All tests passed!`
- `test/phase1/edit_reversal_live_path/edit_reversal_live_path_test.dart` ⇒ `00:13 +6: All tests passed!`
- `test/phase1/quick_return_and_edit_reversal/quick_return_and_edit_reversal_test.dart` ⇒ `00:10 +6: All tests passed!`
- `test/phase1/returns_cap/cumulative_returns_cap_test.dart` ⇒ `00:15 +10: All tests passed!`
- `test/phase3/negative_policy_and_payment_rejection_test.dart` ⇒ `00:00 +4: All tests passed!`
- `test/phase4/credit_void/credit_void_after_receipt_test.dart` ⇒ `00:09 +6: All tests passed!`
- `test/phase4/fiscal_overlap/fiscal_overlap_pg_reports_test.dart` ⇒ `00:00 +0 ~1: All tests skipped.`
- `test/phase4/fiscal_overlap/fiscal_year_overlap_test.dart` ⇒ `00:06 +4: All tests passed!`
- `test/phase4/fiscal_overlap/repository_fiscal_year_test.dart` ⇒ `00:06 +4: All tests passed!`
- `test/phase4/noinv_cap/no_invoice_return_cap_test.dart` ⇒ `00:13 +8: All tests passed!`
- `test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart` ⇒ `00:00 +0 ~1: All tests skipped.`
- `test/phase5/voucher_allocation_guard/voucher_allocation_guard_test.dart` ⇒ `00:00 +6: All tests passed!`
- `test/phase6/cash_links/cash_box_ledger_links_test.dart` ⇒ `00:00 +0 -6: Some tests failed.`
- `test/phase6/postings/settlement_sales_discount_postings_test.dart` ⇒ `00:04 +5: All tests passed!`
- `test/phase6/statements/fs06_depreciation_statement_test.dart` ⇒ `00:03 +1: All tests passed!`
- `test/phase6/statements/fs08_cash_flow_classification_test.dart` ⇒ `00:02 +1: All tests passed!`
- `test/phase6/statements/fs10_journal_soft_delete_sync_test.dart` ⇒ `00:02 +1: All tests passed!`
- `test/phase6/statements/fs15_dashboard_margin_test.dart` ⇒ `00:00 +2: All tests passed!`
- `test/phase6/statements/fs25_income_statement_export_test.dart` ⇒ `00:00 +1: All tests passed!`
- `test/phase7/cash_box_ledger_reconciliation_card_test.dart` ⇒ `00:01 +2: All tests passed!`
- `test/phase7/live_dashboard_reconciliation_defects_test.dart` ⇒ `00:04 +2: All tests passed!`
- `test/presentation/widgets/dashboard_widgets_test.dart` ⇒ `00:01 +11: All tests passed!`
- `test/scenarios/sc_a_cash_sale_cycle_test.dart` ⇒ `00:06 +3: All tests passed!`
- `test/scenarios/sc_b_credit_sale_receipts_test.dart` ⇒ `00:04 +2: All tests passed!`
- `test/scenarios/sc_c_sales_return_void_test.dart` ⇒ `00:21 +16: All tests passed!`
- `test/scenarios/sc_c2_cancel_sales_return_test.dart` ⇒ `00:02 +1: All tests passed!`
- `test/scenarios/sc_c3_return_link_by_gid_test.dart` ⇒ `00:02 +1: All tests passed!`
- `test/scenarios/sc_c4_voided_after_return_report_test.dart` ⇒ `00:02 +1: All tests passed!`
- `test/scenarios/sc_d_purchase_cycle_test.dart` ⇒ `00:00 +0 -4: Some tests failed.`
- `test/scenarios/sc_f_inventory_test.dart` ⇒ `00:09 +6: All tests passed!`
- `test/scenarios/sc_h_shift_test.dart` ⇒ `00:09 +5: All tests passed!`
- `test/scenarios/sc_j_fiscal_period_test.dart` ⇒ `00:07 +5: All tests passed!`
- `test/scenarios/sc_k_trial_balance_test.dart` ⇒ `00:18 +10: All tests passed!`
- `test/scenarios/sc_l_permissions_test.dart` ⇒ `00:13 +5: All tests passed!`
- `test/scenarios/sc_m_bins_fefo_test.dart` ⇒ `00:00 +0 ~1: All tests skipped.`
- `test/scenarios/sc_n_api_sale_test.dart` ⇒ `00:03 +2: All tests passed!`
- `test/unit/balance_reconciliation_service_test.dart` ⇒ `00:10 +13: All tests passed!`
- `test/unit/bank_reconciliation_posted_and_match_test.dart` ⇒ `00:10 +11: All tests passed!`
- `test/unit/bank_reconciliation_repository_test.dart` ⇒ `00:07 +7: All tests passed!`
- `test/unit/cheque_book_plan_test.dart` ⇒ `00:00 +27: All tests passed!`
- `test/unit/cheque_books_dao_test.dart` ⇒ `00:18 +19: All tests passed!`
- `test/unit/cheque_receipt_drift_repair_test.dart` ⇒ `00:15 +13: All tests passed!`
- `test/unit/cheque_receipt_leaves_a_voucher_test.dart` ⇒ `00:13 +12: All tests passed!`
- `test/unit/cheque_receipt_symmetry_test.dart` ⇒ `00:00 +6: All tests passed!`
- `test/unit/commercial_papers_repository_test.dart` ⇒ `00:14 +13: All tests passed!`
- `test/unit/commercial_papers_state_machine_test.dart` ⇒ `00:08 +8: All tests passed!`
- `test/unit/commercial_papers_usecase_test.dart` ⇒ `00:00 +5: All tests passed!`
- `test/unit/create_commercial_paper_action_test.dart` ⇒ `00:00 +5: All tests passed!`
- `test/unit/go_blockers_vat_reconciliation_test.dart` ⇒ `00:08 +8: All tests passed!`
- `test/unit/inventory_gl_reconciliation_alert_test.dart` ⇒ `00:00 +4: All tests passed!`
- `test/unit/paper_status_counter_account_test.dart` ⇒ `00:06 +5: All tests passed!`
- `test/unit/reconciliation_service_test.dart` ⇒ `00:00 +8: All tests passed!`
- `test/unit/spec_081_cheque_supplier_je_test.dart` ⇒ `00:03 +5: All tests passed!`
- `test/unit/spec_082_cheque_clearing_je_test.dart` ⇒ `00:03 +3: All tests passed!`
- `test/unit/spec_082b_cheque_diagnostics_test.dart` ⇒ `00:00 +3: All tests passed!`
- `test/unit/spec_101_purchase_excel_cheque_statement_test.dart` ⇒ `00:00 +1 -2: Some tests failed.`
- `test/unit/spec_150_dashboard_cash_scope_test.dart` ⇒ `00:00 +3: All tests passed!`
- `test/widget/bank_reconciliation_picpos_screen_test.dart` ⇒ `00:07 +30: All tests passed!`
- `test/widget/cheque_books_picpos_test.dart` ⇒ `00:03 +17: All tests passed!`
- `test/widget/cheques_picpos_actions_test.dart` ⇒ `00:04 +18: All tests passed!`
- `test/widget/cheques_picpos_create_test.dart` ⇒ `00:03 +12: All tests passed!`
- `test/widget/cheques_picpos_deposit_dialog_test.dart` ⇒ `00:02 +10: All tests passed!`
- `test/widget/cheques_picpos_screen_test.dart` ⇒ `00:03 +8: All tests passed!`
- `test/widget/cheques_picpos_selection_test.dart` ⇒ `00:03 +10: All tests passed!`
- `test/widget/dashboard_reports_test.dart` ⇒ `00:01 +5: All tests passed!`
- `test/widget/picpos_dashboard_gauge_test.dart` ⇒ `00:00 +4: All tests passed!`
- `test/widget/task_11_dashboard_permission_gates_test.dart` ⇒ `00:01 +8: All tests passed!`
- `test/structural/file_size_ratchet_test.dart` ⇒ `00:00 +1: All tests passed!`
- `test/structural/dark_mode_guard_test.dart` ⇒ `00:00 +3: All tests passed!`
- `test/structural/i18n_coverage_test.dart` ⇒ `00:06 +1: All tests passed!`
- `test/structural/i18n_runtime_safety_test.dart` ⇒ `00:05 +1: All tests passed!`
- `test/structural/analytics_parity_test.dart` ⇒ `00:03 +6: All tests passed!`
- `(RunSkipped) test/audit_repro/financial_statements/bank_bounced_cheque_test.dart` ⇒ `00:02 +1: All tests passed!`
- `(RunSkipped) test/audit_repro/financial_statements/fs_00_probe_dump_test.dart` ⇒ `00:03 +1: All tests passed!`
- `(RunSkipped) test/audit_repro/financial_statements/fs_01_cycle_reconciliation_test.dart` ⇒ `00:03 +17 -1: Some tests failed.`
- `(RunSkipped) test/audit_repro/financial_statements/fs_02_fiscal_close_test.dart` ⇒ `00:10 +6: All tests passed!`
- `(RunSkipped) test/audit_repro/financial_statements/fs_03_journal_dashboard_test.dart` ⇒ `00:09 +5: All tests passed!`
- `(RunSkipped) test/audit_repro/financial_statements/fs_05_format_currency_test.dart` ⇒ `00:00 +3: All tests passed!`
- `(RunSkipped) test/audit_repro/financial_statements/fs_26_region_null_journal_test.dart` ⇒ `00:02 +1: All tests passed!`

**إعادة التشغيل المنفرد للملفات الثلاثة التي فشلت في التشغيل الجماعي** (فشلت كلها عند `00:00` بـ`LateInitializationError: Local 'world' has not been initialized.` / `Local 'w' has not been initialized.`، أي أن `setUp` لم يكتمل، وفي الوقت نفسه طبعت الأداة `sqlite3.dll locked (attempt 1/20) - waiting 30s` لأن جلسة أخرى كانت تشغّل اختبارات):
- `test/phase6/cash_links/cash_box_ledger_links_test.dart` ⇒ `00:09 +6: All tests passed!`
- `test/scenarios/sc_d_purchase_cycle_test.dart` ⇒ `00:08 +4: All tests passed!`
- `test/unit/spec_101_purchase_excel_cheque_statement_test.dart` ⇒ `00:03 +3: All tests passed!`
⇒ الفشل كان بيئياً (تزاحم على `sqlite3.dll`) لا من الكود؛ والملف الأول نفسه اجتاز أيضاً في الجولة الأولى (`00:08 +6`).
- المتخطّاة بتصميمها (`~1: All tests skipped.`): `phase4/fiscal_overlap/fiscal_overlap_pg_reports_test.dart` و`phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart` و`scenarios/sc_m_bins_fefo_test.dart`.
- `financial_statements` بـ`-RunSkipped`: الفشل الوحيد هو V9 في `fs_01_cycle_reconciliation_test.dart` (`00:03 +17 -1`)، كما هو متوقع.

**اختبارات PG** (حاوية خاصة ثانية `phase7-pg-final` على `127.0.0.1:58711`، `-PgDsn postgres://postgres:***@127.0.0.1:58711/postgres`):
- `phase1/edit_guard_live_path/edit_guard_live_path_pg_test.dart` ⇒ `00:35 +1: All tests passed!`
- `phase1/edit_reversal_live_path/edit_reversal_live_path_pg_test.dart` ⇒ `00:42 +1: All tests passed!`
- `phase1/returns_cap/returns_cap_pg_test.dart` ⇒ `01:23 +2: All tests passed!`
- `phase4/credit_void/credit_void_after_receipt_pg_test.dart` ⇒ `00:36 +1: All tests passed!`
- `phase4/noinv_cap/no_invoice_return_cap_pg_test.dart` ⇒ `00:43 +1: All tests passed!`
- `audit_repro/financial_statements/fs_04_pg_parity_pg_test.dart` ⇒ `00:36 +1: All tests passed!`
- `phase7/live_safe_reconciliation_pg_test.dart` ⇒ `00:36 +1: All tests passed!`
- (اختبارات PG للمرحلة 6 في قسم التكافؤ أعلاه.) أُزيلت الحاوية: `docker ps -a --filter name=phase7-pg-final` فارغ.

## التسليم

**(أ) قائمة التحقق**
1. ✔ سبب الفرق −10 في مطابقة الخزائن بالدليل: Checkpoint ١ (`customStatement` بلا إخطار + `getSafesList()=watchAllSafes().first` يقرأ اللقطة المشتركة؛ والمزوّد 6ب غير موصول، ولذلك لا يظهر 1111).
2. ✔ إصلاحها باختبار: Checkpoint ٢ + التكافؤ (أحمر/أخضر على SQLite وPG).
3. ✔ سبب اللوحة بالدليل: Checkpoint ٣ (`dashboardKpiProvider` يُحسب مرة في تاب `IndexedStack` حيّ؛ بطاقة الصناديق سببها سبب البند ١ نفسه؛ والفرضية (د) مرفوضة بالطوابع الزمنية).
4. ✔ إصلاحها باختبار: Checkpoint ٤.
5. ✔ الحزم النهائية: Checkpoint ٥ وسقوف الحجم والتحليل.

**(ب) الأوامر وخرجها:** في كل Checkpoint أعلاه.
**(ج) الملفات:** معدّلة (النسخ الاحتياطية في `D:\qa\phase7_backup\` والفروق في Checkpoint ٢ وفي `D:\qa\phase7_diffs.txt`): `lib/data/database/daos/treasury_dao.dart`، `lib/data/database/daos/commercial_papers_dao.dart`، `lib/data/providers/dashboard_filter_provider.dart`، `lib/presentation/treasury_picpos/screens/treasury_picpos_screen.dart`، `assets/i18n/en.json`. جديدة: `lib/presentation/treasury_picpos/widgets/cash_box_ledger_reconciliation_card.dart`، `test/phase7/live_dashboard_reconciliation_defects_test.dart`، `test/phase7/cash_box_ledger_reconciliation_card_test.dart`، `test/phase7/live_safe_reconciliation_pg_test.dart`.
**(د) ما لم يُتحقق:** لم أشغّل واجهة PicPos (ممنوع)، فلم أرَ البطاقة والأرقام المصحّحة على الشاشة الحية، والتحقق آلي فقط. والمسار الذي جدّد تيار `safes` حياً بين 00:26 و00:43 (فصارت اللقطة 85.86 لا 76.89) لم يُحدَّد لعدم وجود سجل تشخيص في `D:\qa\ui_audit`.
**(هـ) المخاطر والتراجع:** إعادة حساب KPI بعد كل التزام يمسّ القيود/الفواتير تعني استعلامات إضافية أثناء البيع المتتابع ما دام تاب اللوحة مفتوحاً (من غير debounce). التراجع لكل ملف: نسخه من `D:\qa\phase7_backup\<المسار>` وحذف الملفات الجديدة. **توصيتان من غير تنفيذ:** (١) الخطر الكامن (د): «اليوم» في `DashboardFilterNotifier` يُحسب مرة واحدة؛ (٢) `lib/services/api/data/api_data_treasury.dart:301,417,440` فيها `customStatement` على `safes` من غير `markTablesUpdated`.
