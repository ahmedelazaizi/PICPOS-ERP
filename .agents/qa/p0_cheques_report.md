# تقرير الحزمة P-0: قلب ما نُفِّذ في 201 على الشيكات (قرارات المحاسب 28/29-11)

> يُكتب تدريجياً. الحالة: التنفيذ والبوابات منجزة (انظر «نتائج البوابات» و«ما لم يتحقق»). آخر commit عند البدء 7560dcab. لا commit ولا تغيير في مخطط/Drift/`*.g.dart`.

## ما وُجد قبل البدء (قراءة الكود)

- خريطة الانتقالات (`commercial_papers_dao.dart:208-217`): `bounced` ← `{deposited, deposited_for_collection, returned, cancelled}` فقط؛ **`bounced → in_portfolio` غير موجود فيها أصلاً** فيُرفض بـ`StateError` قبل أي أثر. زر «حافظة» من المرتد (`commercial_papers_screen.dart:594`) كان زراً ميتاً يفشل عند الضغط، لا ثغرة قيد (انظر ج).
- لا مسار في الواجهة ولا في أي مستدعٍ ينتج `endorsed → cashed/collected`: لا زر «تأكيد تحصيل المورد» في أي شاشة (الشاشة القديمة لا تعرض أزراراً لـ`endorsed`، وشاشة PicPos بلا مسار تحصيل لها)، ولا اختبار ولا كود (grep على `lib/` و`test/`: كل ورود `'endorsed'` تسمية/عرض/تظهير). لذلك **أُزيل `endorsed → collected/cashed` دون كسر شيء** (الشرط في التكليف للإبقاء لم يتحقق).
- الرفض 409 عند العميل: `offline_sync_worker_drain.dart` يطوي نص «409» إلى «نجاح» أو (للجداول المالية، ومنها `commercial_papers`) يتركه معلّقاً «للمراجعة» بلا نهاية إن لم يكن في `isTerminalBusinessConflict` (`offline_sync_worker.dart:51`) → أُضيف رمز `cheque_cancel_not_allowed` إليها فيدخل dead-letter ببيان السبب.

## البنود

### (أ) لا إلغاء لشيك مستلم — منجز
- **DAO** `commercial_papers_dao.dart` `changePaperStatus` (~:190): `if (newStatus == 'cancelled' && paper.direction == 'received') throw const ChequeCancelNotAllowedException();` قبل فحص الفترة وقبل الخريطة وقبل أي كتابة. الصنف والثابت `kChequeCancelNotAllowedCode = 'cheque_cancel_not_allowed'` معرَّفان في `commercial_paper_cash_account_dao.dart` (ملف part موجود: لا ملف part جديد ولا لمس `database.dart`). الرسالة: «لا يوجد إلغاء للشيك؛ خطأ الإدخال يُعالَج بعكس المستند حسب الصلاحية (قرار المحاسب) [cheque_cancel_not_allowed]». **الصادر لا يُمَس** (اختبار الصادرة باقٍ).
- **أُزيل من محرك القيد** (`commercial_paper_cash_account_dao.dart`): `_cpIsLiveCancel` و`_cpLiveReceivedStatuses` وقيد الإلغاء (مدين الذمة/دائن 1123) وأثر الرصيد (+المبلغ). **بقي** `_cpIsRedeposit` و`_cpRedepositCount` و`_cpJeVerb` وقيد إعادة الإيداع حتى CH-1. استدعاءات `_cpReceiptReversalLines`/`_cpApplyReceiptReversalBalance` في `commercial_papers_dao.dart` (~:640 و~:733) باقية لأنها تخدم إعادة الإيداع.
- **كشف الطرف** `party_transactions_dao.dart` (~:405): كان يستدعي `_cpIsLiveCancel` المحذوفة، فاستُبدل شرطها نصّاً مكافئاً مضمَّناً (received + cancelled + من الحالات الحيّة الأربع + وجود قيد الإلغاء) فيبقى عرض `cancel_reversal` للأوراق الملغاة القديمة كما كان (قراءة فقط).
- **الواجهة** `commercial_papers_screen.dart`: زر «إلغاء» صار `if (isIssued)` (للصادرة فقط). لا زر/حوار إلغاء في `cheques_picpos_screen.dart` أصلاً (فيها تسميات `cancelled` وعرض للقراءة فقط، لم تُمَس). المرشّح «ملغي» (`commercial_papers_screen.dart:145`) والتسميات في `commercial_papers_dialogs.dart:516` و`cheques_picpos_screen.dart:79,598` باقية.
- **المضيف** `api_data_commercial_papers.dart` `putCommercialPaperStatus`: `catch` يردّ `ApiErrors.failClean(..., code: 'cheque_cancel_not_allowed', statusCode: 409)` للاستثناء. (عميل 200/201 القديم الذي يرسل `cancelled` لمستلمة يُرفض: مقصود.)
- **العميل (الرفض النهائي)**: `offline_sync_worker.dart` `isTerminalBusinessConflict` يشمل `kChequeCancelNotAllowedCode` ⇒ 409 يُميَّت ببيانه بدل أن يُطوى أو يُعاد في حلقة؛ و`offline_sync_worker_replay_finance.dart` `update_status`: صف قديم في الصندوق الصادر يحمل `cancelled` لورقة محلية مستلمة **لا يُرسَل أصلاً** ويُرمى `StateError` بنص الرفض (يطابق الرمز ⇒ dead-letter فوري). (كما فعلنا لـ`partial_collect`.)
- **المعترض** `cwi_trading_papers.dart` `updateCommercialPaperStatus`: يقرأ اتجاه الصف المحلي ويرمي `ChequeCancelNotAllowedException` **قبل** `_tryOrQueueVoid` فلا صف في الصندوق الصادر.
- **الاختبارات**: انظر «الاختبارات المقلوبة».
- **السلوك القديم المُثبَت** (من اختبارات المجموعة قبل القلب، وتشغيل الاختبارات المقلوبة على الكود القديم أعطى فشلاً `Expected: throws ChequeCancelNotAllowedException / Actual: <Future<void>> emitted <null>` في 9 اختبارات: السبعة المقلوبة + «من bounced» + «ورقة ملغاة قديمة»؛ ونجح اختبار الصادرة كما هو. التشغيل: `[+10 -9]` ثم بعد الإصلاح `+19 All tests passed`): إلغاء شيك 400 من `pending`: الرصيد −400 ← 0، أوراق القبض 400 ← 0، قيدان (استلام + إلغاء). من `in_portfolio/deposited/deposited_for_collection` (250): −250 ← 0. **الجديد**: يُرفض بلا أثر: الرصيد يبقى −400/−250، أوراق القبض 400/250، قيد واحد، لا سطر تاريخ.

### (ب) انتقالات المظهَّر — منجز
- `commercial_papers_dao.dart` الخريطة (~:215): `'endorsed': {'bounced'}` (أُزيل `deposited`/`deposited_for_collection`/`cashed`/`collected`/`cancelled`). **أُبقي `endorsed → bounced` عمداً حتى CH-1** (الارتداد بعد التظهير).
- **`endorsed → collected/cashed` أُزيل** لأن تحقق «تأكيد تحصيل المورد» أثبت أنه لا يمر عبره ولا بديل مطلوب له الآن (لا زر ولا كود ولا اختبار؛ والمسار القديم كان يُدخل نقدنا خطأً: قيد مدين نقد/دائن 1123 وحركة خزنة نقدية وهو عكس م10). **«تأكيد تحصيل المورد» نفسه (تحديث حالة بلا حركة نقدية) غير مبني اليوم وسيُبنى مع CH-1**.
- الاختبار (`commercial_paper_p0_cheques_test.dart` مجموعة «ب»): 4 اختبارات رفض (`StateError`) لكل من `deposited/deposited_for_collection/cashed/collected` + `cancelled` (برمز الإلغاء) بلا أثر على: الحالة، رصيد العميل والمورد، أستاذهما، 1123، قيود الورقة، سطور التاريخ، رصيدي خزنتي النقد والبنك؛ واختبار أن `endorsed → bounced` ما زال مقبولاً؛ واختبار أن الصادرة `issued → cashed` لم تتأثر.
- السلوك القديم: كل الاختبارات الخمسة فشلت على الكود القديم (`Expected: throws StateError / Actual: <Future<void>>` emitted <null>) أي كانت الانتقالات تُقبل.

### (ج) «مرتد ← حافظة» — مُخفى (الانتقال مرفوض أصلاً)
- **التحقق أولاً**: `bounced → in_portfolio` غير موجود في الخريطة ⇒ يُرفض بـ`StateError` قبل أي كتابة؛ لا قيد ولا رصيد (اختبار «ج»: بعد deposited→bounced الرصيد 0، ثم الطلب يُرفض والرصيد والأستاذ و1123 وقيود الورقة وسطور التاريخ كما هي). لا قيد ناقص إذن، فالتكليف «إن كان فيه قيد فاذكر وتوقف» لم ينطبق، و«بلا قيد فعلاً» لم يتحقق بصيغته (الانتقال مستحيل لا بلا قيد). الزر كان يفشل بخطأ للمستخدم.
- **الفعل**: أُخفي الزر في `commercial_papers_screen.dart` (قسم `bounced`) مع تعليق مصدره. **إعادة الإيداع المباشرة `bounced → deposited*` باقية** (اختبار: −500 وأوراق القبض 500).

### (د) `reissueToParty` — منجز
- `commercial_papers_dao.dart` (~:1050): يمرر الآن `paper.copyWith(endorsedToPartyId: Value(newPartyId))` كما في `changePaperStatus:249-252`. حسابات القيد لم تتغير (مدين حساب الطرف/دائن 1123 كما يفعل `changePaperStatus` اليوم؛ صندوق الشيكات ينتظر CH-1).
- **السلوك القديم المُثبَت** (تشغيل الاختبار على الكود القديم بعد إعادة العيب مؤقتاً): ورقة 300 مستلمة من العميل أُعيد إصدارها للمورد: أستاذ المورد `Actual: 0.0` بدل 300 (فرق 300)، وسطرا القيد على حساب العميل الأصلي (رقم الحساب 193) لا حساب المورد (194)؛ فيصير أستاذ العميل 0 بدل −300 (يُدان بالتظهير). **الجديد**: المورد +300 (مدين)، العميل −300 (لا يُمَس)، 1123 = 0، ونتيجة `reissueToParty` تساوي `changePaperStatus(endorsed)` سطراً بسطر.
- **ما وجدته**: `parties.balance` لا يتحرك للمورد عند التظهير (لا `case 'endorsed'` في `_cpApplyBalanceSideEffects`): لم أغيّره (قيد فقط)، ويُعالج مع CH-1.

### (هـ) ساق «كليك» في مرتجع المبيعات — العيب ثبت وأُصلح
- **الإثبات (فشل قبل الإصلاح)**: `test/unit/sales_return_click_leg_p0_test.dart`: بيع بكليك 300 ثم مرتجع سريع بكليك 300 يفشل بـ`accounting_post_failed: خطأ في قيد اليومية: المدين (480.0) لا يساوي الدائن (180.0)` (480 = مردودات 300 + مخزون 180؛ دائن 180 = تكلفة فقط: لا ساق لكليك 300). والمختلط نقد 120 + كليك 175 (295): المدين 472 والدائن 297 (ناقص 175 = ساق كليك). أي أن المرتجع بكليك **يُرفض كله** (ولا يضيع مبلغ بصمت لأن تحقق التوازن يعترض).
- **الإصلاح (أصغر تغيير)**: معامل جديد `double clickRefund = 0` في `autoPostSalesReturn` (`accounting_autopost_sales_return_dao.dart`) يقيّد دائناً على حساب خزنة كليك (من حركة الخزنة الفعلية، وإلا خزنة كليك الفرع، وإلا المعيَّن `click`: كما `_resolveSaleLegAccount`)، ويُمرَّر من: `sales_mutations_dao.dart` (~:635: فرد `click` = المدفوع؛ مختلط = `clickAmount`)، و`sales_return_leg_posting.dart` (فرد = `ret.paid`؛ مختلط = `ret.clickPaid`)، و`failed_autopost_retry.dart` (إعادة ترحيل المرتجع السريع الفاشل، للاتساق). افتراضي 0 فلا يتغير أي منادٍ آخر.
- **الجديد**: المرتجع بكليك 300 يمر؛ أستاذ حساب كليك 300 ← 0، خزنة كليك 300 ← 0؛ والمختلط 120/175: كليك 175 ← 0 ونقد 120 ← 0.
- **ما لم أعالجه (ملاحظة)**: `created_return_loyalty.dart:97-100` يعامل `click` كبنك عند كتابة `bank_paid` على صف المرتجع السريع (يُسجَّل مبلغ كليك في `bank_paid`) — قد يؤثر على تجميع الوردية؛ ليس من نطاق P-0 وسيُعاد مع PP-1.

## الاختبارات المقلوبة/المضافة (بدليلها)

`test/unit/commercial_paper_p4b1a_test.dart` مجموعة «د-1» (كانت ست اختبارات، لم يُحذف منها شيء؛ كلها بتعليق مصدره «رد المحاسب 29-11 س-ج3 (summary.txt) و28-11 م1»):
1. «من pending: يعكس القيد والرصيد…» ← «يُرفض الإلغاء بلا قيد ولا رصيد» (400).
2. حلقة «من in_portfolio/deposited/deposited_for_collection» ← «يُرفض الإلغاء ولا حركة خزنة ولا قيد» (250) ×3.
3. «الأثر مرة واحدة: إعادة الإلغاء لا تكرر» ← «تكرار الطلب يُرفض في كل مرة ولا يترك أثراً».
4. «فشل أثر الرصيد يتراجع بالانتقال كله» ← «الرفض يسبق أي كتابة» (مع الإبقاء على حقن فشل `parties`: يُرمى رفض الإلغاء لا فشل الحقن).
5. «الإلغاء من endorsed لا يُمَسّ (ب-1ب)» ← يُرفض برمز الإلغاء بلا أثر.
6. «الورقة الصادرة (للمورد) لا تتأثر بالإلغاء»: **كما هو** (سؤال ج-1).
+ مضافة: «من bounced يُرفض»، «ورقة ملغاة قديمة تبقى مقروءة ويُرفض إلغاؤها بلا أثر».
لم تُمَس: `party_received_papers_test.dart:144` و`party_statement_uncollected_picpos_test.dart:236` و`party_balance_breakdown_test.dart:95` (أوراق `cancelled` تجهيزاً لقراءة قديمة).
ملفات جديدة (LF): `test/unit/commercial_paper_p0_cheques_test.dart` (ب/ج/د + حراسة الواجهة/المضيف/المعترض/العميل) و`test/unit/sales_return_click_leg_p0_test.dart` (هـ).

## نتائج البوابات (كلها بـ`tool/qa/run_full_gate.ps1` وبيئته: SQLCipher + PG 55432)

- **الملفات الجديدة/المعدَّلة، كلٌّ على حدة وتحت العلامتين** (`-Target <ملف>`): `commercial_paper_p4b1a_test.dart` **+19**، `commercial_paper_p0_cheques_test.dart` **+15**، `sales_return_click_leg_p0_test.dart` **+2**: كلها «All tests passed» تحت `picpos` و`default`.
- **المجموعات الواسعة** (486 ملفاً = كل ما اسمه يطابق `commercial_paper|cheque|party_|party_statement|party_balance|treasury|sales_return|return|journal|consistency_invariants|older_client_200|api_handler_perm_gate|endorse|reissue`، وكل ما يذكر في محتواه `changePaperStatus|reissueToParty|update_status|partial_collect|clickRefund|cashRefund|commercial_papers|CommercialPaper|autoPostSalesReturn|ChequeCancel`، **وكامل** `test/qa_e2e` و`test/scenarios` و`test/structural` (فيه `file_size_ratchet`) و`test/security` (فيه `older_client_200_compat_test`)؛ و`api_handler_perm_gate_grep_test` ضمنها). **تنبيه للأمانة:** البوابة الرسمية تأخذ `-Target` واحداً، فشغّلتها عبر **نسخة من السكربت** (`D:\qa\p0\gate_multi.ps1`: مطابقة حرفاً بحرف عدا أن `Target` مصفوفة) على أربع دفعات من 125 ملفاً (طول سطر الأوامر)، لا ملفاً ملفاً لهذه المجموعات الواسعة.
  - `picpos`: الدفعات: **+1127 ~64 −1** (الفشل: `test/qa_e2e/p0b_flows_test.dart` اختبار SAL-020 «150 قطعة بجملة واحدة وفي < 3 ثوانٍ»: `Expected: a value less than <3000>`، اختبار زمن ينهار تحت حمل الدفعة؛ **أعدتُه منفرداً: +12 All tests passed** ولا علاقة له بالأوراق)، ثم **+702 ~1** و**+1098 ~2** و**+914**: كلها «All tests passed» (بإجمالي ≈3841 ناجحاً).
  - `default`: الدفعات الأربع كلها «All (other) tests passed»: **+1128 ~64** و**+702 ~1** و**+1094 ~6** و**+914**، بلا أي فشل.
- **`tool/pg/run_http_e2e.ps1`** (بلا `-ProjectRoot`): `RESULT EXIT=0` — **+67 All tests passed** (J11.2 لم يتذبذب هذه المرة).
- **`dart analyze lib`: 0 أخطاء** (3 info قائمة في ملفات لم ألمسها). **`dart analyze test`: 0 أخطاء** (333 info قائمة، لا شيء في ملفاتي).
- أحجام الملفات (سقف file_size_ratchet) لم تُرفع: `commercial_papers_dao.dart` LF≈53185 ≤ سجل 54729، و`party_transactions_dao.dart` ≈30086 < 30720، و`sales_mutations_dao.dart` ≈66.9K ≤ 73590؛ ولم أعدّل `file_size_baseline.txt`.
- لم يُنهَ أي عمل dart/dartaotruntime، ولا `build_runner`، ولا لمس `*.g.dart`/جدول/ترحيل/`database.dart`/`database_startup`، ولا ملف part جديد، ولا commit/push.

## ما لم يتحقق / ملاحظات صريحة

- **لم أشغّل الجولة الكاملة `test/` كلها** (هي لدى القائد). لم أشغّل `test/pg_e2e` و`test/integration_pg` و`test/integration_devices` و`test/print_audit` (خارج عائلات التكليف).
- المجموعات الواسعة شُغّلت عبر **نسخة** من سكربت البوابة بأهداف متعددة (لا ملفاً ملفاً)؛ وملفاتي الثلاثة فقط شُغّلت منفردة بالبوابة الأصلية.
- **(ب)** «تأكيد تحصيل المورد» لا وجود له اليوم في الكود (لا زر ولا انتقال)، فلا يوجد ما يُكسَر بإزالة `endorsed → collected`؛ وبناؤه (تحديث حالة بلا حركة نقدية ويبقى «غير محصل» حتى التأكيد) **لم يُنفَّذ** (CH-1). كذلك `endorsed → bounced` باقٍ وقيده الحالي (مدين العميل/دائن 1123) ليس «مدين العميل/دائن المورد» المعتمد في م10: لم أمسّه.
- **(ج)** لم يتحقق وصف التكليف («الانتقال بلا قيد فعلاً»): الانتقال **مرفوض** في الـDAO أصلاً (الزر ميت). أخفيتُ الزر فقط.
- **(د)** القيد على المورد يستعمل نفس حسابات `changePaperStatus` (مدين حساب الطرف/دائن 1123) لا «صندوق الشيكات» (غير موجود)؛ ولا يتحرك `parties.balance` للمورد (DEFECT-163 الجزء غير المُصلَح).
- **(أ)** الصادرة (للمورد) تقبل `cancelled` كما كانت (سؤال ج-1). مسار الواجهة لشاشة PicPos لا زر إلغاء أصلاً؛ ولم أبنِ عكس السند/«سحب وتسليم للعميل» (CH-1).
- **(أ-المضيف)** لم أكتب اختبار HTTP مباشراً لاستجابة 409 (التحقق: اختبار فحص مصدر + اختبار الـDAO + اختبار تصنيف `isTerminalBusinessConflict`)؛ ولم يُختبر مسار إعادة التشغيل `update_status` (الرفض المحلي في `replay_finance`) بتشغيل فعلي، بل بقراءة المصدر والتحليل.
- **(هـ)** المسار الرئيسي لمرتجع فاتورة بـ«إرجاع من المرتجعات» (`returns_repository_impl.processSalesReturn` عبر `SalesReturnRefundSplit.from`) يعامل `click` كنقد (`else → cashRefund`)، وهو **خارج** ما حدّده التكليف (المواضع الثلاثة)، فلم أمسّه؛ يُعاد مع PP-1. سُجّل في DEFECT-165 جزئياً.
- سجل العيوب: أُضيفت `DEFECT-163..167` بالإلحاق بنهايات CRLF (لم يُحوَّل الملف ولا أُعيدت كتابته).
- ملفات لا تخصني في الشجرة: `docs/plans/scale_label_2026-11-03/scale_label_preview.pdf` (معدَّل لدى المالك)، و`.agents/qa/readiness_hr_van_restaurant.md` و`session_handoff_prompt.md` و`schema_202_design_v4.md` وغيرها غير متعقَّبة: لم تُمَس.
