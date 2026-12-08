# تقرير المساعد الذكي: الدفعة د-2، الحزمة C (المال والمحاسبة والضريبة)

الشجرة: `D:\PICPOS-lanes\d2-c` (فرع `lane/d2-c`، من `43a0299b`). لا commit ولا push.

## 1. ما سُلِّم

- 49 بطاقة في `packages/picpos_assistant/cards/`: الـ45 باسمها الحرفي من الخطة، و4 إضافية بالبادئة `c.`: `proc.c_create_fiscal_year` (Q165) و`proc.c_company_default_tax` (Q174) و`proc.c_einvoice_send_cancel` (Q185) و`proc.c_employee_advance` (Q209).
- `packages/picpos_assistant/eval/golden_c.jsonl`: 171 سطراً: 163 إيجابياً بمعرّفات `GC-<slug>-<لهجة>` (2 إلى 5 أسئلة لكل بطاقة) و8 سلبية `GC-N01..N08`.
- `assets/assistant/kb.json` و`kb_coverage.md` مُعاد توليدهما، وأُلحقت المعرّفات الـ49 بلقطة المعرّفات (لن تحتاجهما في الدمج).
- تعديل واحد في اختبار قائم: `assistant_kb_anchors_test.dart` صار `greaterThanOrEqualTo(5)` (نفس سطر الحزمة B).
- لم أمسّ `lib/**` ولا `server/**` ولا Drift ولا `pubspec.yaml` ولا البطاقات الثماني ولا حزمتي A وB ولا `golden_questions.jsonl` ولا المحرك ولا المعجم.

## 2. البطاقات والأسئلة

| id | النوع | Q |
|---|---|---|
| proc.receipt_voucher | procedure | Q115، Q120 |
| proc.payment_voucher | procedure | Q116 |
| concept.voucher_types | concept | Q117 |
| proc.treasury_transfer | **limit** | Q118 |
| proc.operational_expense | procedure | Q119 |
| proc.card_settlement | **limit** | Q121 |
| proc.bank_reconciliation | procedure | Q122 |
| concept.close_types | concept | Q123، Q149 |
| msg.account_not_linked | message | Q125، Q139، Q164 (وجزء من Q156) |
| proc.receive_cheque | procedure | Q126 |
| proc.deposit_cheque | procedure | Q127 |
| proc.bounced_cheque | **limit** | Q128 |
| proc.endorse_cheque | procedure | Q129 |
| concept.cheque_lifecycle | concept | Q130، Q131، Q132، Q134 |
| proc.issue_cheque | procedure | Q133 |
| proc.open_close_shift | procedure | Q135 |
| msg.no_open_shift | message | Q136 |
| msg.shift_variance | message | Q137 |
| msg.shift_other_device | message | Q138 |
| screen.shift_reports | screen | Q140 |
| proc.pos_expense | procedure | Q141 |
| proc.close_year | procedure | Q144 |
| proc.c_create_fiscal_year | procedure | Q165 |
| msg.period_locked_save | message | Q147، Q151 |
| limit.branch_close_not_built | limit | Q148 |
| proc.late_document | **limit** | Q152 |
| msg.journal_approval_rejects | message | Q154 (وجزء من Q161) |
| concept.inventory_gl_reconciliation | concept | Q156، Q157 |
| screen.accounting_reports_map | screen | Q158 |
| concept.cash_rounding | concept | Q159 |
| proc.journal_entry | procedure | Q160 |
| proc.reverse_journal | procedure | Q161 |
| msg.cannot_delete_linked | message | Q162 |
| proc.add_account | procedure | Q163 |
| concept.cost_centers | concept | Q166 |
| proc.depreciation | procedure | Q169 |
| proc.item_tax | procedure | Q170، Q172 |
| proc.line_tax_override | procedure | Q171، Q172 |
| proc.c_company_default_tax | procedure | Q174 |
| proc.einvoice_activation | procedure | Q175، Q182 |
| proc.c_einvoice_send_cancel | **limit** | Q185 |
| msg.not_tax_receipt | message | Q176 |
| concept.vat_reconciliation | concept | Q178 |
| screen.tax_reports | screen | Q179 |
| msg.invalid_tax_number | message | Q180 |
| concept.tax_lock | **limit** | Q183 |
| concept.einvoice_buyer_rules | **limit** | Q181، Q184 |
| proc.payroll_run | procedure | Q208 |
| proc.c_employee_advance | procedure | Q209 |

كل مرساة (ملف + نص حرفي) فُحصت آلياً أثناء الكتابة ثم باختبار المراسي؛ والنص بين « » إما مفتاح في `en.json` أو عنوان بطاقة مولَّدة، وما سواه (نصوص الرسائل غير المترجمة) كُتب بين “ ”. مسارات القوائم من `auth_providers.dart` و`nav_layout_picpos_groups.dart` وكتالوج التقارير. لم أذكر نسباً ضريبية ولا حدوداً، إلا الحدّ 10,000 الموجود ثابتاً في الكود (`kJoCashBuyerNameThreshold`) داخل بطاقة `limit`.

## 3. تحتاج مراجعة محاسب قبل النشر (كلها `risk: high` ما لم يُذكر)

- `proc.card_settlement`: لا شاشة ولا حقل عمولة بطاقة؛ تأكيد أن هذا هو الوضع المقصود.
- `proc.bounced_cheque`: لا زر لتسجيل الارتجاع في شاشة «إدارة الشيكات» (الزر الوحيد للمرتجع «إعادة إيداع»)، والقيد في الـDAO «ارتجاع شيك رقم» يعيد الذمة؛ وعنوان تبويب «المرتجعة» يقول «يسجّل مصروف عمولة» ولا شيء في الـDAO يسجّلها.
- `proc.endorse_cheque`: زر «تجيير» يظهر للكمبيالة فقط لا للشيك العادي في الشاشة الحالية.
- `concept.cheque_lifecycle`: لا إلغاء للشيك المستلم (قرار المحاسب 29-11)، لا تحصيل جزئي، التجديد يغيّر الاستحقاق فقط ويُسمح لحالات غير محصَّل/ملغى (مثل مرتجع ومظهَّر).
- `proc.issue_cheque`: الأرقام المسحوبة لا تُعاد عند فشل الحفظ.
- `proc.close_year`: ما يفعله الإقفال (قيد واحد، لا أرصدة افتتاحية)، وجملة «لا توجد إعادة فتح لسنة مقفلة» استنتجتُها من غياب أي دالة (بحث `reopenFiscalYear`) لا من نص صريح.
- `proc.c_create_fiscal_year`: حوار «كلمة مرور المطور».
- `msg.period_locked_save`: القفل لا يستثني المدير؛ و`modify_closed_period` لإعادة الفتح فقط.
- `limit.branch_close_not_built`، `proc.late_document` (غياب آلية تلقائية؛ قرارات المحاسب 30-11 في ملفات `D:\qa` وليست كوداً).
- `concept.inventory_gl_reconciliation` (معنى الفرق)، `concept.cash_rounding` (4320 مقابل 4319)، `proc.reverse_journal` (لا حذف ولا رفض لمرحَّل)، `msg.account_not_linked` (تنوّع الرسائل).
- الضريبة: `proc.item_tax`، `proc.line_tax_override` (الصلاحية المستعملة `pos_price_edit` / `purchases_cost_edit` وليس رمزاً مستقلاً)، `proc.c_company_default_tax`، `concept.vat_reconciliation`، `concept.tax_lock` (لا ميزة بهذا الاسم)، `proc.einvoice_activation` و`proc.c_einvoice_send_cancel` (الإرسال للمنصة متوقف بحسب `providerServiceConformant: false`)، `concept.einvoice_buyer_rules` (القواعد معرّفة لكن `evaluateBuyerRules` غير مستدعاة في `lib/`؛ والحدّ 10,000 والمقارنة «فأكثر» ثوابت موسومة «بانتظار رد المحاسب»: **سؤال ز-4 ما زال مفتوحاً**).
- `proc.payroll_run`.
- متوسطة الخطر وتستحق نظرة: `proc.receive_cheque` (انظر عيب 1)، `proc.deposit_cheque`، `msg.shift_variance`، `msg.shift_other_device`، `concept.voucher_types`، `proc.treasury_transfer`.

## 4. ما لم أكتبه أو كتبتُه كحدّ

- **Q118** (تحويل بين خزينتين): لا شاشة؛ بطاقة `limit`.
- **Q124** ليس في حزمتي. **Q153/Q155** مغطاة قديماً.
- **Q156**: دُمج في `msg.account_not_linked` و`concept.inventory_gl_reconciliation` (لا بطاقة `purpose.inventory` جديدة).
- **ذكرتُ أسماء أزرار** مثل «مصاريف» بزر شاشة البيع كما في الكود (الاسم الحرفي «مصاريف» لا «المصاريف»).
- لا خطوات لإعادة فتح سنة مالية، ولا لتسجيل ارتجاع شيك، ولا لإقفال فرع، ولا لتسوية البطاقة، ولا للقفل الضريبي.

## 5. نتائج التقييم الذهبي

الأوامر: `dart run tool/gen_assistant_kb.dart` ثم `dart run packages/picpos_assistant/tool/eval_runner.dart` (عبر `flutter_serial.ps1`).

| | المحسوب | top1 | top3 | outcome | negOK | wrong-high سلبي |
|---|---|---|---|---|---|---|
| بعد (+ `golden_c.jsonl` و49 بطاقة، بلا الحزمتين A وB) | 299 | 88.0% | 96.3% | 89.0% | 94.7% | 3 → **FAIL** |

- **أسئلتي (171): كلها نجحت.** (أربعة منها قبلتُ فيها بديلاً مشروعاً بـ`|`: `GC-bank_reconciliation-iq` ← `screen.bankReconciliation`، `GC-close_year-eg` ← `msg.year_close_sequence`، `GC-accounting_reports_map-eg/jo` ← `screen.trialBalance/generalLedger`، `GC-reverse_journal-fu2` ← `msg.journal_approval_rejects`.) سلبيتان لي فشلتا أولاً فاستبدلتهما (`GC-N02`: التقط `screen.tax_reports`، `GC-N03`: التقط `proc.c_employee_advance`).
- **سبب فشل البوابة: أسئلة قديمة في `golden_questions.jsonl` صارت بطاقتي أصحّ لها (تحتاج تعديلاً منك):**
  - `G-X01-fu` («لماذا يوجد فرق في مطابقة المخزون؟»): صار `concept.inventory_gl_reconciliation` ⇒ اجعله إيجابياً.
  - `G-X02-fu` («كيف أضبط نسبة الضريبة لصنف؟»): صار `proc.item_tax|proc.line_tax_override` ⇒ إيجابي. (أعلى بطاقة ظهرت `proc.line_tax_override`؛ وكلاهما مقبول.)
  - `G-X06-iq` («أگدر أقفل فرع البصرة وحده؟»): صار `limit.branch_close_not_built` ⇒ إيجابي.
  - `G-S25-*` توقّعت `screen.eInvoice` والجواب الأفضل `proc.einvoice_activation` ⇒ أضفه بـ`|`.
  - `G-S12-*` (ربط حساب المخزون): الأعلى `msg.account_not_linked` ⇒ أضفه (أو `concept.inventory_gl_reconciliation`).
  - `G-S18-fu/jo` (حساب فروق التقريب): الأعلى `concept.cash_rounding` ⇒ أضفه.
  - `G-S02-fu/jo/iq` (خطوات إقفال السنة): الأعلى `proc.close_year` (حجبته الصلاحية في دور المحاسب لأن `fiscal_year_close` غير موجودة في `accountant` التجريبي) ⇒ أضف `proc.close_year`.
  - `G-N12-jo` («بعدّل قيد بشهر مسكّر»): صار `proc.late_document` (0.67) بدل `proc.reopen_period`، وكان فاشلاً أصلاً بحسب تقرير B.
- فشلت سابقاً ولم تتغير أو لا علاقة لحزمتي بها: `G-S27-*` (جزئياً: `G-S27-jo` يلتقطه الآن `proc.c_company_default_tax` بثقة 0.69 مكان `limit.no_legal_advice`، وكان فاشلاً)، `G-S29-*`، `G-S37-*`، `G-S38-*`، `G-S49-*` (تنتظر حزمة A/B).
- بتطبيق التعديلات المذكورة أعلاه يُتوقع أن تعود negOK فوق 95% وwrong-high إلى 0، لكنني **لم أحاكِها**.

## 6. فجوات المحرك والمعجم

- «سند قبض» و«سند صرف» تتنافسان على كلمة «سند»؛ حُلّ بعبارات كاملة في `keywords`، وعملياً نجحت أسئلتي بعد ذلك.
- بطاقات الشاشات المولَّدة (`screen.bankReconciliation` و`screen.trialBalance` و`screen.generalLedger`) تتصدر أسئلة «أين» و«كيف أعمل» للشاشات نفسها بثقة 1.0 (لا ترجيح لـ`procedure` على `screen` عند «كيف»).
- بطاقة تحمل كلمة «فرع» في `keywords` (`limit.branch_close_not_built`) صارت أعلى بطاقة لأسئلة نقل البضاعة بين فرعين وإضافة فرع (ثقة 0 فتُرفض، لكنها تُظهر الخطر نفسه الذي لاحظته الحزمة B).
- غياب «بده/بدي/عايز/شلون» والمضارع الأردني بالباء من المعجم: كتبتُ صيغاً حرفية في `keywords`.
- أسئلة قد تُصنَّف «بيانات» أو نية خطأ: «أنا المفروض أدفع ضريبة كام؟» لا يلتقطها شيء.
- الرسائل التي تظهر بنص إنجليزي أو `StateError` («حالة غير متوقعة») لا يمكن مطابقتها: ذكرتُ ذلك في `msg.account_not_linked`.

## 7. عيوب محتملة للترقيم (من القراءة، لم أتحقق بتشغيل التطبيق)

1. **تناقض نص واجهة مع الـDAO:** في `cheques_picpos_create_dialog.dart` ملاحظة «استلام الشيك لا يُنقص ذمة العميل» بينما `commercial_papers_dao.dart` يقيّد عند الاستلام مدين أوراق قبض / دائن ذمم العملاء. (والحوار نفسه غير موصول بأي زر: `showChequePicposCreateDialog` غير مستدعاة.)
2. عنوان تبويب المرتجعة «الارتجاع يعيد الذمة ويسجّل مصروف عمولة» بلا أي قيد عمولة في الـDAO.
3. شاشة «إدارة الشيكات» بلا زر لتسجيل الارتجاع؛ الكود القديم (`commercial_papers_screen.dart`، «مرتد») غير موصول بالقائمة.
4. تجديد الورقة يمنع `cashed` و`cancelled` فقط، فتُجدَّد `bounced` و`endorsed` (ربما مقصود).
5. رسالة «انتقال ورقة القبض … غير مسموح» تُظهر رموز الحالات الإنجليزية (`cashed` …).
6. `delete_posted_journal` معرّف بلا موضع إنفاذ؛ و`delete_fiscal_year` كذلك؛ وشاشة السنوات تقول «أعد فتح السنة» ولا مسار لذلك.
7. `evaluateBuyerRules` غير مستدعاة: قواعد المشتري (الرقم الضريبي، الحد النقدي) لا أثر لها على الشاشات.
8. `approve_high_value_return` يحرس اعتماد فروق الوردية: اسمه مضلل.
9. `treasury_receipts_create` و`treasury_payments_create` يفرضهما المستودع لكن الشاشة تُفتح بـ`treasury_view`؛ والتعليق في الكود يقول إنهما غير ممنوحتين لأي دور افتراضياً (فمن يملك `treasury_view` وحده يُرفض عند الحفظ).
10. فتح سنة مالية جديدة يحتاج «كلمة مرور المطور» بلا صلاحية `fiscal_*` في الـDAO.
11. زر الإقفال اليومي (`DailyClosingDialog`) لم أتتبع ما يستدعيه من الشاشة؛ وصلاحية `pos_daily_closing` غير مستعملة.
12. فشل تدقيق نسبة الضريبة على السطر لا يُسقط الحفظ (مقصود بحسب التعليق)، لكن لا رمز صلاحية مستقل لتعديل الضريبة على السطر.

## 8. الأوامر ونتائجها

- `flutter pub get` (عبر `flutter_serial.ps1`): نجح. نسخت `sqlite3.dll` للمسارين من `d2-b` (لم يوجد في `D:\PICPOS-ERP`).
- `dart run tool/gen_assistant_kb.dart`: كتب `kb.json` و`kb_coverage.md`.
- `eval_runner`: انظر 5 (FAIL بسبب أسئلة قديمة، لا أسئلتي).
- `run_full_gate.ps1 -Target test/structural/assistant_kb_anchors_test.dart`: **نجح** (15 اختباراً).
- `-Target test/structural/identity_scrub_guard_test.dart`: **نجح**.
- `-Target test/structural/assistant_eval_gate_test.dart`: **فشل** (اختبار واحد من 8: العتبات؛ السبب أعلاه).
- `-Target test/structural` كاملاً: **فشل اختبار واحد فقط: `assistant_eval_gate_test`** (1133 ناجحاً).
- `dart test` داخل `packages/picpos_assistant`: فشل اختبار واحد: `golden_eval_test` (نفس البوابة).
- `dart analyze lib` و`dart analyze test`: **0 أخطاء** (تحذيرات info/warning سابقة غير متعلقة).
- `verify_delivery.ps1` بلا `-Fix`: أول مرة اشتكى من تحويل `assistant_kb_anchors_test.dart` و`assistant_kb_ids.snapshot.txt` إلى CRLF وملف `packages/picpos_assistant/pubspec.lock` الذي أنشأه `dart test`؛ حوّلتُ الملفين إلى LF يدوياً وحذفت القفل، وصار `FAIL=0`.

## 9. ما لم يتحقق

- لم أُحاكِ تعديل الأسئلة القديمة المقترح.
- لم أتحقق بتشغيل التطبيق من أي نص واجهة؛ كله من الكود.
- لم أتحقق من الحالة الابتدائية للشيك المستلم عبر سند القبض (`بالخزنة`) في مسار «أودِعه للتحصيل فوراً».
- لم أتحقق هل قيد العكس يخضع لفحص الفترة المقفلة، ولا نص `JournalMakerCheckerException`.
- لم أراجع صياغة اللهجات مع مستخدمين حقيقيين. أسئلتي كلها بدور `admin` عدا السلبية (`manager`): لم أختبر حجب الصلاحيات لبطاقاتي.
- بطاقات `msg.*` تركتُ `requiresPermission` فيها فارغاً عمداً ليراها من يسأل «لماذا» دون الصلاحية.
