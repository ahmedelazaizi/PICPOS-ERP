# تقرير الموجة P4-أ — «الشيكات غير المحصلة» + الأرقام الثلاثة (قراءة فقط)

المرجع: `.agents/qa/p4_balances_cheques_analysis.md` (§1-د، §2-ج/هـ، §3 صف «أ»، §5 العيوب 10-13) وقرارات المالك 1 و5 وقرار الشركة و-5.
لم أُنفّذ commit/push، ولم ألمس `*.g.dart` ولا `build_runner` ولا كلاسات Drift ولا `database.dart` ولا الترحيل،
ولا `commercial_papers_dao.dart` ولا `treasury_voucher_dao.dart`، ولا ملفات P4-و (`party_dao` وأخواتها).

## 1) ما نُفِّذ بند بند

1. **الدالة النقية** `partyBalanceBreakdown({balance, uncollectedAmounts})` — `lib/domain/models/party_balance_breakdown.dart`.
   - اصطلاح الإشارة مقروء من الكود: `parties.balance` **سالب = دائن للعميل** (`commercial_papers_dao.dart:764-766`: استلام الشيك `adjustPartyBalance(partyId, -amount)`؛ الارتداد `+amount` عند `:783-792`).
   - تعيد: الرصيد كما هو · غير المحصل (Σ) · العدد · المتاح للاستخدام (= الدائن كله، القرار 1) · المتاح للاسترداد = `max(0, max(0,−الرصيد) − غير المحصل)`. الحساب بأعداد صحيحة من الألف (ثلاث خانات JOD) فلا يتراكم خطأ `0.1+0.2`.
2. **حالات الورقة الواردة غير المحصلة** — ثابت واحد `kUncollectedChequeStatuses` + `isUncollectedChequeStatus` في نفس الملف النقي، بتعليق يوثّق المصدر (`commercial_papers_dao.dart:206-216` خريطة الانتقالات و`_cpApplyBalanceSideEffects:755+`، `commercial_finance_tables.dart:72`). المعتمد:
   - **غير محصل (تدخل):** `pending`، `in_portfolio`، `deposited`، `deposited_for_collection`، `endorsed` (القرار 5)، و`partially_cashed` (احتياطاً: مذكورة في تعليق العمود وتسمية الواجهة `commercial_papers_dialogs.dart:563` ولا يكتبها أي كود اليوم؛ ما بقي فيها لم يُحصَّل — قرار مني أوضّحه في «ما لم يتحقق»).
   - **لا تدخل:** `cashed`، `collected` (محصلة)، `bounced` (الدين عاد للرصيد)، `cancelled`، `returned`. و`partial_collected` ليست حالة (سطر تاريخ في `paper_status_history`؛ الحالة الفعلية تبقى والمبلغ = المتبقي، `:1015-1026`).
3. **استعلام القراءة** `getPartyReceivedPapers(partyId, {branchId})` — `party_profile_dao.dart:387` (+ الواجهة `parties_repository.dart:144` والتنفيذ `parties_repository_impl.dart:251`): `direction='received'` و`deletedAt IS NULL`، وعند اختيار فرع: `branch_id = الفرع أو NULL` (نمط فواتير الشراء في `getPartyStatement`؛ `commercial_papers.branch_id` موجود: `commercial_finance_tables.dart:95`)، ترتيب تصاعدي بالاستحقاق. الصادرة لا تظهر. **اخترتُ دالة جديدة لا تعديل `getPartyPapers`** لأن تبويبة «الأوراق» تعرض الاتجاهين عمداً (تعليق `party_statement_profile_picpos.dart:30-37`) وتغييرها كان سيكسرها ومزيَّفَي اختبارين. الاستعلام لا يصفّي الحالة (تُصفّى بالمجموعة الواحدة في النطاق النقي) فلا تتكرر القائمة، ولم أحتج لمس `database.dart`.
4. **الواجهة** — `party_statement_uncollected_picpos.dart` (ملف جديد 4.9KB، `part` من الشاشة) + `party_statement_ledger_picpos.dart:52-70,212,229`:
   - صف مؤشرات ثانٍ تحت صف الكشف (العميل فقط): **الرصيد** (مع الاتجاه) · **منها غير محصَّل** (مع عدد الشيكات) · **المتاح للاسترداد**.
   - قسم «الشيكات غير المحصَّلة» بعد جدول الكشف (الرقم · البنك · الاستحقاق · القيمة · حالة الشيك) بتذييل «N شيك» والإجمالي، بنمط `PicPosDataTable` القائم.
   - حالة الفراغ: يُعرض القسم بعبارة «لا شيكات غير محصَّلة» (غيابه كان سيُقرأ «لم يُحمَّل») والمتاح للاسترداد = الدائن كله.
   - المورد: لا قسم ولا مؤشرات ولا استعلام للواردة (اختبار يعدّ النداءات = 0).
   - **القسم لا يغيّر الرصيد ولا مجموع الكشف:** «الرصيد» في الأرقام الثلاثة = رصيد الكشف الختامي نفسه (`entries.last.balance`)، ولا يدخل القسم `entries` ولا مجاميع الجدول (اختبار: المؤشرات الخمسة قبل = بعد).
   - **عمود «حالة الشيك» لا «الحالة»:** اصطدم نص «الحالة» باختبار قائم (راجع §4).
   - **التصدير (Excel):** أضفتُ القسم بعد صف الإجمالي (`party_statement_export_picpos.dart:~165-210`) للعميل فقط. **الطباعة (PDF)**: لم أضفه — `InvoiceGenerator.printPartyStatement` يمر على منظومة قوالب خارج المجلد، وتعديله أكبر من «أقل تغيير». **لم أضفه لمسار الطباعة PDF.**
5. **العيب 10 (النصان)** — صُحّحا إلى «الشيك يُخفض الرصيد عند الاستلام ويُعاد عند الارتداد؛ والتحصيل يحرّك الخزنة فقط»: `party_statement_tabs_picpos.dart:230`، و`party_statement_profile_picpos.dart:85` (+ « · كل أوراق العميل بلا حصر بالمدى»). تحققتُ بالـgrep في `test/` و`lib/` و`en.json`: لا اختبار يثبّت النص القديم (التطابق الوحيد في `test/` تعليق غير ذي صلة في `cheques_picpos_actions_test.dart:20`). مفتاحان قديمان بقيا في `en.json` غير مستعملين (لم أحذفهما حذراً من الكتالوج المولَّد)، وأُضيفت مفاتيح جديدة في آخر الملف يدوياً (12 مفتاحاً).
6. **العيبان 11 و13:** مؤشر «الرصيد الختامي» (`party_statement_ledger_picpos.dart:101-109`) يطابق الإشارة: عميل «مدين على العميل/دائن للعميل/مسوّى»، ومورد «دائن لصالح المورد/مدين على المورد» (إشارة رصيد المورد = دائن − مدين). ومؤشر «محصَّلة/مخصومة» (`party_statement_profile_picpos.dart:28`) يعدّ `cashed` و`collected`.
7. **حذف الفرعين الميتين** `'send'` و`'deliver'` من `_handleAction` في `sales_orders_screen.dart` (−13 سطراً؛ **الحجم 34205 → 33969 بايت، ينقص**). لا استيراد صار غير مستعمل (`AppToast` ما زال مستعملاً؛ `flutter analyze lib` نظيف في الملف). حارس نصي جديد: `test/structural/sales_orders_screen_actions_match_menu_test.dart` (قيم PopupMenuItem ⊆ {confirm, convert, delete, cancel, reactivate} ولا فرع في `_handleAction` بلا عنصر قائمة ولا عنصر بلا معالج). مفتاح `en.json` «تم تسليم الطلب…» صار غير مستعمل (تُرك).

## 2) اللقطات (`D:\qa\screens\p4a\`، عرض 1366 و1920، RTL، Cairo+Phosphor، مولَّدة بـ`P4A_SNAPSHOTS=1`)
- `01_customer_credit_1000_two_uncollected_1366.png` / `05_…_1920.png`: دائن 1000 وشيكان غير محصلين (250+150): الأرقام الثلاثة (1000 دائن · 400 · 600) والقسم والتذييل «2 شيك / 400.000 JOD».
- `02_customer_no_papers_1366.png` / `06_…_1920.png`: بلا أوراق («لا شيكات غير محصَّلة»، المتاح 1000).
- `03_supplier_statement_1366.png` / `07_…_1920.png`: كشف مورد (لا قسم عملاء).
- `04_customer_debit_balance_1366.png` / `08_…_1920.png`: رصيد مدين 500 + شيك مظهَّر (المتاح للاسترداد 0، «مدين على العميل»).
عاينتُ بصرياً 01 و04 فقط (قبل تعديل عنوان العمود إلى «حالة الشيك» لـ01/04؛ ثم أُعيد توليد الثماني كلها ولم أُعيد معاينتها يدوياً).

## 3) الاختبارات الجديدة (كلها بأرقام ثلاث خانات) وإثبات الفشل أولاً
- `test/unit/party_balance_breakdown_test.dart` (11): (1000/400)⇒(1000،400،600)، (300/400)⇒0، مدين⇒0، بلا أوراق⇒الدائن كله، تقريب 3 خانات، مجموعة الحالات بالضبط. **فشل أولاً:** تشغيله قبل إنشاء الملف الحاكم فشل بـ«Error when reading 'lib/domain/models/party_balance_breakdown.dart': cannot find the file».
- `test/unit/party_received_papers_test.dart` (5، قاعدة في الذاكرة): واردة فقط، المحذوفة مستبعدة (العيب 12)، الفرع (بفرعه أو بلا فرع)، التتابع، ومثال الأرقام الثلاثة.
- `test/widget/party_statement_uncollected_picpos_test.dart` (17): القسم والتذييل والأرقام، **مؤشرات الكشف الخمسة قبل = بعد**، الفراغ، 300/400، المدين، المورد (0 نداءات)، الفرع يصل الاستعلام، العيوب 10/11/13، واللقطات.
- `test/structural/statement_cheque_text_matches_system_test.dart` (4): النصّان صحيحان + السلوك في الـDAO ما زال يخفض الرصيد عند الاستلام.
- `test/structural/sales_orders_screen_actions_match_menu_test.dart` (3).
- **إثبات الفشل أولاً للبقية:** (أ) حارس الفرعين فشل قبل الحذف: `Actual: Set:['send','deliver']`. (ب) بتطبيق «تحوير» مؤقت (إرجاع إشارة الختامي القديمة، `cashed` فقط، النصين القديمين، واستعلام بلا `direction/deletedAt`) فشلت الاختبارات الجديدة: widget 4 فاشلة (`Expected 'دائن للعميل' / Actual 'مدين على العميل'`، `Expected '2' / Actual '1'`، نص قديم موجود)، وstructural النصين، وDAO فشل في الصادر والمحذوفة (`['IN-1','OUT-1']` و`['LIVE','GONE']`)؛ ثم استُعيدت الملفات من نسخة احتياطية وأُعيدت الاختبارات خضراء.

## 4) الاختبارات القائمة المعدَّلة والسبب
- `test/widget/party_statement_picpos_test.dart` و`test/widget/party_statement_ledger_picpos_test.dart`: أُضيف override لـ`getPartyReceivedPapers` في المزيَّفين (الأول يرمي على أي نداء غير معلن عمداً، والثاني `noSuchMethod`). لم يُحذف ولم يُضعَّف أي تأكيد.
- لا اختبار قائم عدّلتُ تأكيده. اصطدام وحيد: `party_statement_ledger_picpos_test.dart` («إطفاء عمود يخرجه من الجدول» يتوقع غياب نص «الحالة») فشل بعد إضافة القسم لأن ترويسة قسمي كانت «الحالة»؛ **عدّلتُ الكود لا الاختبار** (العمود «حالة الشيك»).

## 5) نتائج البوابات (البوابة الرسمية `tool\qa\run_full_gate.ps1 -Target <ملف>`، كل ملف على حدة، أغلفتُها بـ`D:\qa\p4a_run.ps1` الذي يأخذ قفل Flutter لحظة حذف `sqlite3.dll`)
- **picpos:** `test/structural` كاملاً **963 نجاح** (آخر تشغيل بعد آخر تعديل في lib/)، ثم 91 ملفاً من القائمة (party_statement*، party_profile*، commercial_papers*، cheque*، party_balance*، credit_limit*، sales_order*، sales_orders_screen*، nav*/sidebar/*groups*… القائمة في `D:\qa\p4a_targets.txt`): **كلها خضراء** بعد إصلاح الاصطدام أعلاه (الأول `party_statement_ledger_picpos_test` فشل 1 ثم 16/16 بعد الإصلاح). ثلاثة ملفات خرجت 0 بلا سطر «All tests passed» (`bank_bounced_cheque_test`، `pg_modifier_groups_schema_pg_test`، `accounting_groups_layout_test`): تنتهي exit=0 (ربما تخطّي مقصود/PG).
- **default:** نفس القائمة: كلها خضراء؛ و`test/structural` فشل في أول تشغيل بـ3 حالات **كلها `sqlite3.dll` error 126** (تسابق مع حذفي للـDLL أثناء تشغيل ملف آخر؛ ليست من الكود)، وأُعيد تشغيله منفرداً: **963 نجاح**.
- `tool/pg/run_http_e2e.ps1`: **64 نجاح، exit=0** (لم يظهر J11.2).
- `flutter analyze lib`: 4 info قديمة/عامل آخر (`party_name_search.dart`، `purchase_returns_picpos_logic.dart`، `sales_returns_picpos_logic.dart`، `cwi_sync_orders.dart`)، **لا أخطاء ولا شيء في ملفاتي** (أُعيد بعد آخر تعديل).
- `dart analyze test`: 328 info قديمة، **0 أخطاء و0 تحذيرات**، ولا ملاحظة في ملفاتي.
- حدّ الحجم: `sales_orders_screen.dart` 33969 (< سقف 34205)، `party_statement_picpos_screen.dart` 33321 (< 33411)، ملفاتي الجديدة < 30KB. لم أرفع أي سقف ولا `dart format`.

## 6) ما لم يتحقق / قيود بصراحة
- **الطباعة PDF** لا تحمل القسم (فقط Excel).
- **تعارض نطاق الفرع:** التحليل (§2-هـ) يقول غير المحصل على مستوى الشركة لا الفرع، وتكليفك قال «مصفّاة بالفرع عند اختيار فرع». نفّذتُ تكليفك. و«الرصيد» في الأرقام الثلاثة = رصيد الكشف الختامي (يتبع الفرع والمدى) لا `parties.balance` الحي؛ فعند اختيار مدى منتهٍ قبل اليوم يُقارن رصيد نهاية المدى بغير المحصل الحالي. أرجّح أن تقرر: شركة أم فرع (سؤال ق-2).
- ورقة بلا فرع (`NULL`) تظهر في كل فرع (اختيار مني مطابق لنمط الشراء).
- `partially_cashed` مدرجة احتياطاً رغم أن لا كود يكتبها.
- **سطور الكشف نفسها** ما زالت تعرض أوراقاً محذوفة/من كل الفروع (`getPartyStatement`، DEFECT-130): القسم الجديد يستبعدها فقد يختلف عنها حتى ب-1.
- لم أُصلح نص الشيك المضلّل الثالث في `cheques_picpos_create_dialog.dart:346` (خارج النطاق، DEFECT-127)، ولا الكتالوجات المولَّدة (`catalog_ar.json`، `translation_review.csv`).
- أثناء العمل تسبّب حذفي لـ`sqlite3.dll` (كما يطلب الدليل) بخطأ 126 عابر في تشغيلات متزامنة لعامل P4-و (`p4f_party_name_search_test` في 091614) ولتشغيلي الخاص؛ عالجتُه بقفل الـmutex بعد ذلك، وأعدتُ التشغيلات المتأثرة.
- معاينة اللقطات بصرياً: 01 و04 فقط.

## 7) العيوب المسجَّلة (`defects_register.md`)
DEFECT-127 (النص المعكوس: مُصلح في موضعين، الثالث مفتوح) · DEFECT-128 (ختامي بلا إشارة، مُصلح) · DEFECT-129 (محصَّلة تُسقط collected، مُصلح) · DEFECT-130 (سطور الكشف تشمل المحذوفة وكل الفروع، مفتوح) · DEFECT-131 (فرعان ميتان في طلبات البيع، مُصلح).
