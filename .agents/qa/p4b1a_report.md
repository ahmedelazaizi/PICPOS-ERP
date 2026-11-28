# تقرير P4-ب1أ — إصلاح ثلاثة عيوب مالية في شيكات القبض (للأمام فقط)

التاريخ: 2026-11-27. المرجع: `.agents/qa/p4_balances_cheques_analysis.md` §2-(د) (د-1/د-2/د-3) و§5 العيوب 1-4 و§3 صف «ب-1».
لم يُمسّ أي صف أو رصيد أو قيد قائم؛ لا ترحيل ولا migration ولا build_runner ولا `*.g.dart` ولا `database.dart` ولا كلاس جدول. لا commit ولا push.

## 1. ما نُفِّذ (بالملف:سطر)

| البند | الملف:سطر |
|---|---|
| بوابة التحصيل الجزئي (رفض بأول سطر + مفتاح `_cpPartialCollectionEnabled` + الرسالة) | `lib/data/database/daos/commercial_papers_dao.dart:1000-1015`، الثابت `commercial_paper_cash_account_dao.dart:80`، المفتاح `:85` |
| التنفيذ القديم للجزئي محفوظ حرفياً لـ202 | `commercial_paper_cash_account_dao.dart` `_cpPartialCollectionLegacy` |
| فعل القيد الحتمي المرقَّم بالدورة (`redeposit_<n>`، `<verb>_c<k>`) | `commercial_paper_cash_account_dao.dart:125` (`_cpJeVerb`)، واستعماله `commercial_papers_dao.dart:634` |
| قيد الإلغاء/إعادة الإيداع العكسي | `commercial_paper_cash_account_dao.dart:165` (`_cpReceiptReversalLines`)، ربطه `commercial_papers_dao.dart:637-642` |
| أثر الرصيد مرة واحدة (بعد إدراج قيد جديد فقط، داخل المعاملة نفسها) | `commercial_paper_cash_account_dao.dart:223`، استدعاؤه `commercial_papers_dao.dart:727` |
| كشف الحساب: حركة الإلغاء (مدين) وإعادة الإيداع (دائن) | `lib/data/database/daos/party_transactions_dao.dart:332-339` و`:399-420` |
| إخفاء زرَّي «تحصيل جزئي» من الشاشة القديمة | `lib/presentation/screens/commercial_papers_screen.dart` (حالتا pending و deposited*) |
| المضيف يعيد 409 برسالة عربية للجزئي | `lib/services/api/data/api_data_commercial_papers.dart` (`postPartialCollection`) |

**الاستخراج:** الشيفرة الجديدة في `commercial_paper_cash_account_dao.dart` (كان جزءاً من المكتبة أصلاً: ملف `part` قائم). **لم أنشئ ملف `part` جديداً** لأن ذلك يستلزم سطراً في `database.dart` (ممنوع)، والدوال الخاصة `_cp…` لا تُرى من مكتبة أخرى. حجم `commercial_papers_dao.dart` نزل تحت سقفه (`file_size_ratchet` يمر؛ لم يُرفع أي سقف)، و`party_transactions_dao.dart` تحت 30KB.

**الواجهة:** لا زر جزئي في `cheques_picpos_screen` أصلاً (لا يستدعي `partialCollection`)؛ والشاشة القديمة `commercial_papers_screen.dart` أُخفي منها الزران. `mobile/` و`server/` لا يستدعيان الدالة (grep). مسارا العميل `cwi_trading_papers.dart` وطابور `partial_collect` لم يُغيَّرا: يصلان إلى المضيف فيُرفضان بـ409 (انظر «لم يتحقق»).

## 2. العيوب: السلوك القديم المُثبَت والجديد والقيود

الاختبارات في `test/unit/commercial_paper_p4b1a_test.dart` (17 اختباراً). شُغّل قبل الإصلاح: **12 فشلاً و4 نجاحات** (النجاحات اختبارات توصيف لسلوك لا يتغير: إلغاء endorsed، الصادر ×2، معرّفات الدورة الأولى)، ثم بعده **17/17**. السجل: `D:\qa\logs\full_gate_picpos_20261127_232354.log` (قبل) و`..._232831.log` (بعد).

### د-1 إلغاء ورقة مستلمة (DEFECT-136)
- **قديم (فشل أولاً):** شيك 400 من `pending` ثم إلغاء: `parties.balance` = **−400** (المتوقع 0)؛ من `in_portfolio` و`deposited` و`deposited_for_collection` (250): −250؛ إعادة الإلغاء: −400. أوراق القبض تبقى مدينة والكشف يعرضها دائنة.
- **جديد:** بعد الإلغاء `parties.balance` = ختامي الكشف = أستاذ العميل = **0** (وقبله −400 للثلاثة)، أوراق القبض 0، الخزنة لا تتحرك، القيود: قيد الاستلام + قيد الإلغاء فقط (الإيداع بلا قيد وسيط أصلاً: `commercial_papers_dao.dart:442-450,532-540` فلا شيء يُعكس له).
- **القيد المكتوب (`je-cp-<gid>-cancelled`):** مدين حساب العميل الفرعي (الذمة) 400 / دائن أوراق القبض (1123) 400، `adjustPartyBalance(+400)` مرة واحدة.
- **ضمانات:** إعادة الإلغاء لا تكرر (قيد واحد)؛ فشل تحديث الرصيد (trigger مُحقَن على `parties`) يتراجع بالحالة والقيد والتاريخ ويبقى −400؛ الإلغاء من `endorsed` لم يُمسّ (لا قيد ولا رصيد)؛ الصادر لا يتأثر.

### د-3 إعادة إيداع المرتد (DEFECT-137)
- **قديم (فشل أولاً):** الحالة أ (استلام 500 → ارتداد → إعادة إيداع → تحصيل): `parties.balance` = **0** بدل **−500** (العميل مدين بشيك محصَّل). ارتدادان بينهما إعادة إيداع: قيد ارتداد واحد فقط (`…-bounced_c1` غير موجود). إعادة تشغيل الانتقالات: الكشف الختامي **+500** مقابل الرصيد 0 (الكشف يعدّ ارتدادَي التاريخ). كشف الحساب لا يعرض إعادة الإيداع (0 سطر).
- **جديد:** الحالة أ: الثلاثة (`balance`/الكشف/الأستاذ) = **−500**، أوراق القبض 0، البنك +500 مرة واحدة، الأستاذ متزن. ارتدادان: `bounced` و`bounced_c1` و`redeposit_0` موجودة، ثم إعادة إيداع ثانية وتحصيل: `redeposit_1` و`collected_c2` والثلاثة −500. إعادة تشغيل الانتقال نفسه: قيد إعادة إيداع واحد والثلاثة 0. الكشف يعرض إعادة الإيداع **دائناً 500** بالتاريخ.
- **القيد (`je-cp-<gid>-redeposit_<n>`):** مدين أوراق القبض 500 / دائن حساب العميل 500، `adjustPartyBalance(−500)` مرة واحدة. الدورة الأولى تحتفظ بمعرّفاتها (`pending`، `collected`…) — مُثبَت باختبار.
- **انحراف عن المطلوب (مبرَّر):** `JournalEntryGid.compute` يمنع الشرطة `-` في الفعل (assert) فاستعملتُ `redeposit_<n>` و`bounced_c<k>` بدل `redeposit-<n>`. و n = عدد مرات إعادة الإيداع السابقة (الأولى `redeposit_0`) كما طُلب.
- **«الحالة ب» (تحصيل ثم ارتداد ثم إعادة إيداع) غير قابلة للبلوغ — التحليل أخطأ:** خريطة الانتقالات (`commercial_papers_dao.dart:208-217`) بلا مفتاح للمصدر `collected` ولا `cashed`، فالانتقال `collected→bounced` يرمي `StateError` قبل أي أثر (الاختبار الفاشل الأول أظهر: «انتقال ورقة القبض من "collected" إلى "bounced" غير مسموح»). استبدلتُ الحالة ب باختبارين: إثبات الرفض للحالتين النهائيتين، وحالة ب معدَّلة (إيداع ببنك محدَّد → ارتداد → إعادة إيداع → تحصيل: البنك +500 مرة واحدة والثلاثة −500). تفاصيل في DEFECT-139.

### د-2 التحصيل الجزئي (DEFECT-138)
- **قديم:** يقبل ويخفض 900 (مثلاً) ويكتب القيد.
- **جديد:** يرمي `Exception('التحصيل الجزئي للشيك غير مفعَّل حالياً')` في أول سطر؛ الورقة 900 كما هي، لا قيد، لا خزنة، لا سطر تاريخ. الدالة والعمود والحالة باقية؛ العيوب 3 و4 باقية في الكود المحفوظ لـ202.
- **اختبارات قائمة حُوِّلت (لا حذف):** `commercial_papers_state_machine_test.dart` («Partial collection updates amount and records history» كان يثبت amount=6000 وسطر `partial_collected` ← صار يثبت الرفض وamount=10000 وغياب السطر)، `commercial_papers_repository_test.dart` (اختباران: كانا يثبتان 7000 وسطر التاريخ ← صارا يثبتان الرفض و10000 وغياب السطر)، واختبار «Cannot partial-collect a cashed paper» بقي كما هو بتعليق (يمر لأن الميزة معطَّلة).
- **حارس جديد:** `test/structural/partial_collection_disabled_in_ui_test.dart` (لا زر في الشاشة؛ الرفض قبل التنفيذ القديم).

## 3. ما يحتاج اعتماد المحاسب
1. **إلغاء:** مدين الذمة (حساب العميل الفرعي) / دائن أوراق القبض بمبلغ الورقة + `balance +مبلغ`، لأوراق `pending/in_portfolio/deposited/deposited_for_collection` فقط (الإلغاء من `bounced` بلا أثر لأن الارتداد عكس أصلاً؛ من `endorsed` مؤجل لـب-1ب).
2. **إعادة إيداع:** مدين أوراق القبض / دائن الذمة + `balance −مبلغ` عند `bounced→deposited|deposited_for_collection` (الفعل المرقَّم `redeposit_<n>`).
3. **كشف الحساب:** الإلغاء حركة مدينة وإعادة الإيداع حركة دائنة بتاريخ الانتقال. **قرار تصميمي أحتاج اعتماده:** يُعرض الأثر العكسي فقط إن وُجد قيده الحتمي، حتى لا يفترق كشف أوراق **ملغاة قبل الإصلاح** عن `parties.balance` (تبقى كما كانت: دائنة وهمية في الرصيد والكشف معاً) — تصحيح القديم قرار ب-2 لا هذه الموجة.
4. إعادة إيداع ورقة سبق تظهيرها (`endorsedToPartyId != null`) لا قيد لها عمداً (ب-1ب).

## 4. اللقطات
**لم تُلتقط.** الشاشة الوحيدة المتغيرة هي `commercial_papers_screen.dart` (الشاشة القديمة؛ حذف زرين فقط بلا تغيير تخطيط) ولا اختبار ولا مولّد لقطات قائماً لها (آلية D:\qa\screens تعتمد اختبارات widget مخصَّصة لكل شاشة وهي غير موجودة لهذه). التغطية: الحارس البنيوي أعلاه.

## 5. نتائج البوابات (بالأرقام)
بالبوابة الرسمية `tool\qa\run_full_gate.ps1` كل ملف على حدة، بعد حذف `sqlite3.dll`، تحت `-Brand picpos` ثم `-Brand default`، سجلاتها في `D:\qa\logs`، وملخصاتها `D:\qa\p4b1a_gate_results2.txt` و`..._results3.txt`:
- **الدفعة 1 (15 ملفاً × علامتين = 30 تشغيلاً، كلها `exit=0`):** `commercial_paper_p4b1a_test` (17)، `commercial_papers_state_machine_test` (8)، `commercial_papers_repository_test` (13)، `paper_autopost_idempotency_test` (5)، `spec_082_cheque_clearing_je_test` (3)، `phase3_treasury_inventory_papers_test` (10)، `integration/commercial_papers_lifecycle_test` (8)، `data/daos/commercial_papers_dao_test` (5)، `paper_status_counter_account_test` (5)، `party_statement_reaches_paper_test` (16)، `ledger_balance_gaps_test` (14)، `qa_e2e/consistency_invariants_test` (52)، `cheque_receipt_symmetry_test` (6)، `party_statement_queries_test` (10)، `structural/partial_collection_disabled_in_ui_test` (2).
- **الدفعة 2 (28 هدفاً × علامتين = 56 تشغيلاً، كلها `exit=0`):** **`test/structural` كاملاً: 965 اختباراً ناجحاً تحت picpos و965 تحت default** (يشمل `file_size_ratchet` و`no_idem_marker_in_new_code` و`statement_cheque_text_matches_system` و`cheque_carries_its_voucher`)، و`spec_082b`، `spec_081`، `commercial_papers_usecase`، `manage_paper_usecase`، `cheque_receipt_leaves_a_voucher`، `cheque_receipt_drift_repair`، `account_balance_parity_stress/property`، `audit_safe_fixes`، `voucher_books_and_coa_vouchers_phase_e`، `party_balance_breakdown`، `party_statement_print`، `party_statement_branch_scope`، `create_commercial_paper_action`، `phase6/cash_links/cash_box_ledger_links`، `party_balance_reconciliation`، `picpos_safe_ledger_agreement`، `treasury_flow`، اختبارات `cheques_picpos_*` الخمسة (widget)، `journal_balance`، `safes_balance_atomic`، `treasury_reports_consistency`، `presentation_db_import_guard`.
- **`flutter analyze lib`** (بعد آخر تعديل في lib): 3 تنبيهات `info` قديمة في ملفات لم ألمسها (`purchase_returns_picpos_logic`، `sales_returns_picpos_logic`، `cwi_sync_orders`)، لا أخطاء ولا تحذيرات ولا شيء في ملفاتي. **`dart analyze test`:** 0 أخطاء و0 تحذيرات (328 `info` قديمة)، لا شيء في ملفاتي.
- **`tool/pg/run_http_e2e.ps1`:** 63 نجاح، **1 فشل = J11.2** (المتذبذب المعروف: «الصنف "صنف أ" غير متوفر في أي مستودع»، لا علاقة له بالشيكات) — `D:\qa\logs\http_e2e_20261128_002405.log`.

## 6. ما لم يتحقق (بصراحة)
- لم أشغّل الجولة الكاملة `test/` (بطلبك)، ولم أشغّل **كل** ملفات الشيكات/الكشف/الخزنة/القيود بالبوابة منفردةً: من القوائم المطلوبة (~140 ملفاً بالأنماط) نُفِّذ نحو 40 ملفاً أعلاه؛ **لم تُشغَّل منفردةً** مثلاً: بقية اختبارات `treasury_*` و`safe_*` و`journal_*` في `test/unit` و`test/integration`، واختبارات `test/phase6` و`test/phase7` و`test/integration_pg` (تحتاج PG) وبقية `widget/cheque_books_*`. (دخلت `test/structural` كاملةً.)
- **PG:** منطق الإلغاء/إعادة الإيداع اختُبر على SQLite فقط؛ e2e الـHTTP لا يغطي مسار الشيكات. الاستعلامات المضافة عادية (select على `journal_entries`/`paper_status_history`) لكن لم تُجرَّب على PG.
- **الاختبار النهائي لتراجع الفشل** (trigger على `parties`) لم يُشغَّل على الكود القديم بصيغته النهائية؛ صيغته الأولى (تعطيل حساب) فشلت على القديم لسبب مختلف ثم استُبدلت. منطقياً يفشل على القديم لأنه لا يكتب أثراً ليتراجع.
- **طابور العميل غير المتصل** (`partial_collect`): لم أتحقق من سلوكه عند رفض 409 (DEFECT-140).
- لا لقطات (انظر §4). لم أُجرِ اختبار واجهة للشاشة القديمة.
- لم أتحقق من أثر الإلغاء/إعادة الإيداع على تقارير أخرى تقرأ حالة الورقة (قسم «غير المحصل» في P4-أ يستبعد `cancelled` أصلاً؛ لم أعدّل شيئاً هناك).
- **عيوب مسجَّلة ولم تُصلَح:** DEFECT-139 (الحالة ب غير قابلة للبلوغ + فرع ارتداد بعد التحصيل ميت وخاطئ لو فُتح) و DEFECT-140. وما في §2-د-4/§5 (6-7: التظهير) باقٍ لـب-1ب.
- لم أمسّ ملفات المالك (`scale_label_preview.pdf` وغير المتعقَّبة).
