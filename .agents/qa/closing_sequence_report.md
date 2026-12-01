# تقرير ت-2: الإقفال بالتسلسل وإعادة الفتح بالتسلسل العكسي

المنفِّذ: Avalon. التاريخ: 30-11-2026. القرار الملزم: المحاسب س-4 («نعتمد التوصية»).
نطاق: كود بلا مخطط ولا توليد. لا commit.

## 1. ما قُرئ من القائم (قبل التعديل)

| الدالة | ما تفحصه قبل التعديل | الموضع |
|---|---|---|
| `closeAccountingPeriod` | صلاحية `fiscalPeriodClose` وأن السنة غير مقفلة فقط | `accounting_fiscal_dao.dart:387-416` |
| `reopenAccountingPeriod` | `modifyClosedPeriod` (بلا تجاوز) وأن السنة غير مقفلة | `accounting_fiscal_dao.dart:419-452` |
| `reopenAccountingPeriodWithAudit` | الصلاحية نفسها وسبب إلزامي وتحديث خام بـ`customStatement`. **لا يفحص السنة ولا التسلسل** | `accounting_dao_reads.dart:1083-1122` |
| `closeFiscalYear` | **يشترط فعلاً** أن كل فترات السنة مقفلة (`WHERE year BETWEEN … AND is_closed = false`، السطر ~151-166) ولا يفحص السنة الأسبق | `accounting_fiscal_dao.dart:138-166` |
| الشاشة | تستدعي `repo.closeAccountingPeriod` و`repo.reopenAccountingPeriod` (بلا سبب) ولا تلتقط الاستثناء | `fiscal_year_screen_periods.dart:41,76` |

لماذا دالتان: `reopenAccountingPeriodWithAudit` (F-16) مسار «تدقيق» أضيف مع أعمدة `reopen_reason/reopened_by/reopened_at`
(`go_blockers_period_reopen_columns_test`)، **ولا يستدعيه أي كود في lib/ ولا server/** (البحث: لا نداء خارج الاختبارات؛
مذكور في `docs/handoff/2026-09-01-next-session-prompt.md:189` «بلا نداء، كامن»). الواجهة والمستودع
(`drift_accounting_repository.dart:703-707`) يمرّان بـ`reopenAccountingPeriod`.

مسارات المضيف/السحابة: `lib/services/api` فيه `GET /api/accounting-periods` للقراءة فقط
(`api_routes_read.dart:64`، `api_get_system.dart:272-291`)؛ لا مسار HTTP يكتب `is_closed`. ولا `server/` يستدعي أياً من الدوال.
**المسار الوحيد الآخر الذي يكتب `is_closed` هو المزامنة** (`accounting_period_sync_strategy.dart:58,88`: `insertOnConflictUpdate`)،
وهو نسخ لحالة قررها عميل/مضيف سبق أن مرّ بالقاعدة، لا إجراء مستخدم. **أبقيته عمداً** (انظر §6).

## 2. القاعدة المنفَّذة وحدّها

المنطق كله في `accounting_fiscal_dao.dart` (قبل `closeAccountingPeriod`):

- `periodChangeBlockReason(periodId, reopen:)` ← سبب المنع أو `null`.
- `assertPeriodChangeAllowed(periodId, userId, reopen:)` ← يسجّل الرفض ثم يرمي `Exception(reason)`.
- `assertFiscalYearCloseAllowed(yearId, userId)` ← نظيرها للسنة.
- `_firstCompanyActivity()` ← أقدم نشاط.

**الإقفال:** تُرفض الفترة P إن وُجدت فترة غير محذوفة **مفتوحة** `startDate < P.startDate` (عبر كل السنوات المالية)
**ليست «افتتاحية فارغة»**. الرسالة: «لا يمكن إقفال الفترة X قبل الأسبق منها (الإقفال بالتسلسل الزمني). أقفل أولاً: <اسم أقدم فترة مفتوحة تمنع>».
بقي فحص «السنة مقفلة» بنصه القديم.

**إعادة الفتح:** تُرفض P إن وُجدت فترة غير محذوفة **مقفلة** `startDate > P.startDate` (السنة نفسها أو اللاحقة).
الرسالة: «لا يمكن إعادة فتح الفترة X وفترة لاحقة مقفلة (إعادة الفتح بالتسلسل العكسي). أعد فتح <اسم **أحدث** فترة مقفلة> أولاً».
اخترت تسمية الأحدث لا الأقرب لأنها أول ما يلزم فتحه فعلاً (لو كانت آذار وأيار مقفلتين فالمطلوب أيار أولاً).
فحص «السنة مقفلة» بنصه القديم يسبق التسلسل.

**إقفال السنة:** يُرفض إن وُجدت سنة غير محذوفة غير مقفلة `startDate < fy.startDate` ليست افتتاحية فارغة؛
الرسالة «… أقفل أولاً: <اسم السنة>». (شرط «كل فترات السنة مقفلة» قائم أصلاً.)

## 3. الاستثناء (الفترات الافتتاحية الفارغة) وقراره

فترة/سنة أسبق مفتوحة **لا تمنع** إن كان `endDate` لها يسبق أول نشاط في الشركة، أي لا نشاط فيها ولا فيما قبلها.
النشاط = أقدم تاريخ من: قيد يومية `is_posted` وغير محذوف (`entry_date`)، حركة مخزون غير محذوفة (`stock_movements.created_at`)،
سند/دفعة غير محذوفة (`payments.payment_date`). **بلا أي نشاط في الشركة** تُعامل كل الفترات الأسبق كفارغة.
فترة فارغة بين فترتين فيهما نشاط تمنع (لأن أول نشاط يسبقها). هذا يطابق «ولا فترة أسبق منها فيها قيد».
قرار: تاريخ الحركة المخزنية هو `created_at` (لا عمود تاريخ حركة آخر في الجدول)، والسند هو جدول `payments` (قبض/صرف).

## 4. المسارات التي وُحِّدت

`closeAccountingPeriod` · `reopenAccountingPeriod` · `reopenAccountingPeriodWithAudit` · `closeFiscalYear`: كلها تستدعي القاعدة نفسها
**بعد فحص الصلاحية وقبل فتح معاملة الكتابة**، فلا يُلغى سجل الرفض بالتراجع. لم يعد في `reopenAccountingPeriod` فحص سنة مكرر.
`reopenAccountingPeriodWithAudit` اكتسب فحص السنة المقفلة (كان ينقصه). لم يُحتج ملف جديد: الملف الجديد خارج `part` لا يستطيع `database.dart`
استيراده (ممنوع تعديله)، فالقاعدة في `accounting_fiscal_dao.dart` (29827 بايت LF < 30KB فلا سقف في الـratchet)،
و`accounting_dao_reads.dart` زاد سطرين فقط (+172 بايت، تحت سقفه 54731).

## 5. سجل التدقيق

الناجح: `logActivity` القائم (`close`/`reopen`/`reopen_period`) بلا تغيير. الرفض: `activity_logs` بـ`action = period_close_blocked`
أو `period_reopen_blocked`، `entity_type = accounting_period` (أو `fiscal_year` لرفض إقفال سنة، بنوع `period_close_blocked`)،
`entity_id` = الفترة، و`description` = نص السبب. لا جدول جديد. فشل التسجيل نفسه لا يرفع المنع.

## 6. ما أُبقي عمداً

- المزامنة (`accounting_period_sync_strategy`) تنسخ `is_closed` كما وردت بلا فحص تسلسل: هي استنساخ لقرار سابق لا إجراء، وفحصها قد يُسقط صفوفاً شرعية عند وصولها بترتيب مختلف.
  بيانات قديمة «شهر مقفل في الوسط» تبقى كما هي (الخطة: تقرير عند الترقية، §5-6 بند 7، خارج المهمة).
- لا فحص داخل المعاملة نفسها بعد الفحص الأول (نافذة سباق نظرية بين عميلين على المضيف نفسه في اللحظة ذاتها).
- لا شيء من: الأجهزة غير المزامنة، مهام التكلفة، الأرصدة السالبة، مطابقة المخزون/الأستاذ، القفل الضريبي. لا خطافات ميتة.
- `closeFiscalYear` يحدد فترات السنة بسنوات التقويم (`year BETWEEN`) كما كان؛ لم يُلمس.
- لا مفاتيح ترجمة جديدة: رسائل المنع نص عربي يرمى من الـDAO (نمط الرسائل القائمة)، وتعرضها الشاشة كما هي.

## 7. الواجهة

`fiscal_year_screen_periods.dart`: لُفّ زرّا الإقفال وإعادة الفتح بـ`on Exception catch` يعرض `AppToast` خطأ بنص الاستثناء بلا بادئة `Exception: `
(كان الاستثناء يتسرب بلا عرض). لم يتغير التصميم ولا استيراد `lib/data/database/`. (إقفال السنة في `fiscal_year_screen.dart` يعرض الخطأ أصلاً.)

## 8. الاختبارات

ملف جديد `test/phase2/period_closing_sequence_test.dart` (17 اختباراً): أ (تسلسل شباط/آذار/أيار) · ب (الفارغة الافتتاحية، فجوة بين نشاطين، سند)
· ج (سنتان 2031/2032 وإقفال السنة) · د (كل مسارات الفتح: الدالتان + السنة المقفلة) · هـ (سجل الرفض).
**الفشل أولاً (قبل أي تعديل في lib/):** `+4 -13` من 17 (الأربعة الناجحة هي ما لا يتطلب منعاً). السجل: `D:\qa\logs\full_gate_picpos_20261130_232502.log`.
**بعد الإصلاح:** `00:10 +24: All tests passed!` على `test/phase2` (17 جديدة + 7 قائمة)، السجل `full_gate_picpos_20261130_233346.log`.

تعديل اختبار قائم واحد: `test/integration/accounting_e2e_suite.dart` (AC8 «reopening a period allows new entries again»): كان يقفل آذار مباشرة؛
صار يقفل كانون الثاني وشباط ثم آذار بترتيب القاعدة. (يفشل بعدها بـ`permission_denied:modify_closed_period` عند إعادة الفتح، وهو **سابق** للمهمة: DEFECT-180؛ الملف ليس `_test.dart`.)
باقي الاختبارات القائمة لم تحتج تعديلاً (استثناء الفترات الفارغة يغطيها).

## 9. نتائج البوابات

كل بوابة بملف/مجلد واحد في كل مرة (`tool/qa/run_full_gate.ps1 -Brand <علامة> -Target <هدف>`؛ السكربت لا يقبل أهدافاً متعددة فعلياً، فشغّلتها تباعاً). السجلات تحت `D:\qa\logs\full_gate_<brand>_*.log` مع `.exit`.

**picpos (كلها exit=0):** `test/phase2` (+24)، `defect_026_service_enforcement` (+10)، `p0c_p0_gaps` (+11)، `sc_j_fiscal_period`، `test/scenarios`،
`test/audit_repro/financial_statements`، `fiscal_close_no_double_balance` (+5)، `fiscal_year_close_e2e` (+2)، `pir_fiscal_period_blocking` (+4)،
`go_blockers_period_reopen_columns` (+3)، `period_close_direct_writers` (+17)، `master_data_gid_convergence` (+11)، `task_6a_fiscal_year_reopen_permission` (+3)،
`accounting_double_entry`، `accounting_service` (+39)، `phase4/fiscal_overlap`، **`test/qa_e2e` كاملاً (+677 ~10 skipped، يشمل consistency_invariants)**،
`accounting_edge_cases`/`accounting_validator`/`sync_accounting_period_orphan`/`commercial_papers_state_machine`/`wp3b_account_purposes`/`go_blockers_account_mapping_uniqueness`،
`account_subtree_rollup`/`p1_rep_issue_date`/`safe_transaction_period_host`/`safe_transfer_period_host`/`tax_exempt_item_b3`/`wh_error_classification`،
`widget/accounting_picpos_forks`، **`test/structural` كاملاً (+969، فيه file_size_ratchet)**.
(ملاحظة: سطر الملخص في سكربتي المساعد التقط أحياناً سطراً قديماً من داخل السجل؛ الاعتماد على `.exit=0` وعلى آخر سطر مراسل: qa_e2e = `+677 ~10`, structural = `+969`.)

**default (كلها exit=0):** `test/phase2` (+24)، `defect_026`، `p0c_p0_gaps`، `consistency_invariants` (+52)، `test/scenarios`،
`audit_repro/financial_statements`، الاختبارات الستة المفردة أعلاه، `accounting_double_entry`، `accounting_service`، `phase4/fiscal_overlap`،
`test/qa_e2e` كاملاً، `test/structural` كاملاً (+969).

**فشل مُعلَن:** `test/integration/accounting_e2e_suite.dart` AC8 «reopening a period…» (سابق للمهمة، DEFECT-180، الملف خارج الجولة الكاملة) — 19 نجحت وواحد فشل.

**HTTP e2e:** `tool/pg/run_http_e2e.ps1` (بلا -ProjectRoot، PG 55432): `20:55 +67: All tests passed!`، EXIT=0، السجل `D:\qa\logs\http_e2e_20261201_003233.log`
(لم أمسّ أي مسار مضيف، فهو فحص انحدار فقط؛ J11.2 لم يتذبذب).

**التحليل:** `dart analyze lib` = 0 أخطاء (3 info سابقة في ملفات لم ألمسها). `dart analyze test` = 0 أخطاء (337 info سابقة؛ حذفت استيراداً زائداً في ملفي الجديد).

**قياس نهايات الأسطر مقابل HEAD** (HEAD كله LF؛ شجرة العمل CRLF بفعل autocrlf=true لكل الملفات الأربعة CRLF أصلاً قبل تعديلي):
`accounting_fiscal_dao.dart` CR=LF=655 (كان 564)، `accounting_dao_reads.dart` CR=LF=1241 (كان 1239)، `accounting_e2e_suite.dart` CR=LF=821 (كان 814)،
`fiscal_year_screen_periods.dart` CR=0 LF=101 (كان 90 بلا CR)، `defects_register.md` CR=LF=1157 (كان 1105 + 41 للمالك، CRLF خام). لا سطر مختلط النهاية في أي ملف.
`git diff --numstat` (الافتراضي، النهايات مطبَّعة): الـDAO الأول +101/-10، reads +2، الشاشة +11، suite +8/-1، السجل +53/-1 (منها 41 قبلي للمالك/الجولات السابقة). أما `-c core.autocrlf=false` فيعرض الملفات المحمَّلة CRLF كاملة مختلفة وهو أثر الخروج لا تعديلي.
الملفان الجديدان (الاختبار، هذا التقرير) نهاياتهما LF. لم ألمس `*.g.dart` ولا `database.dart` ولا الجداول ولا سقف file_size_ratchet.

## 10. ما لم يتحقق

- لا تشغيل للواجهة فعلياً (لا اختبار widget لسلوك الـtoast الجديد في `fiscal_year_screen_periods.dart`؛ التحليل ثابت فقط).
- لم أقِس سلوك القاعدة على PG حقيقي لدالة `closeAccountingPeriod` نفسها (اختباراتها sqlite)؛ الاستعلامات drift عادية بلا SQL خاص، لكن لم تُجرَّب على PG.
- `older_client_200_compat_test` و`api_handler_perm_gate_grep_test` لم تُشغَّل لأني لم أمسّ مساراً مضيفاً.
- J11.2 لم يظهر تذبذبه في تشغيلي الوحيد.
- عرض كل أسباب المنع دفعة واحدة (بند 5 من §5-6) غير منفَّذ: الرسالة تسمّي أول سبب فقط حسب المطلوب.
- إقفال سنة بشرط «كل الفترات مقفلة» يتحقق بسنوات التقويم؛ سنة مالية غير تقويمية لم تُختبر.
- `tool/synthetic_db/sd_ops.dart` يقفل الفترات مرتبة بـ`startDate` تصاعدياً (السطر 70-88) فيوافق القاعدة؛ لم أشغّله.
