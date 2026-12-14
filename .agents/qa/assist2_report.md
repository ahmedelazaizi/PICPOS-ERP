# ASSIST-2: تطبيق نصوص البطاقات العشرين الموقَّعة وتسجيل توقيعها

الفرع `lane/assist2` من `52187db0`. لا commit ولا push. المنفِّذ: Avalon.

المصدر: `D:\qa\assistant_acct92\round2_results.json` (`approved` = 20، `not_approved` = 7). وُقِّع على «النص الجديد» (`signed_new_text`) لا على الملاحظات؛ ولم يُنفَّذ شيء من الملاحظات في الكود.

## 1. جدول البطاقات العشرين

كلها الآن بطاقة يدوية (`packages/picpos_assistant/cards/<id>.json`، `source: manual`) وكلها `signed` في `signoffs.json` بتاريخ `2026-12-14`، `signed_by: المحاسب`، `doc_ref: replies_12_12/signoff_round2_final.docx`. البصمة = `kbCardTextSha256` (محسوبة بأداة `signoff_fingerprint.dart`، ويطابقها اختبار بنيوي على نص kb.json).

| المعرّف | الأصل قبل | كيف طُبِّق النص | البصمة (SHA-256) | المرساة |
|---|---|---|---|---|
| `msg.journal_unbalanced` | مولَّدة | بطاقة يدوية بالمعرّف نفسه تغلب المولَّدة؛ قالب رسالة منقول حرفياً؛ `steps` فارغة | `b7ebd33e9e62d0d510fc34e310a277740a4aee26d7477e3d1abcefbc150e0d75` | المراسي كما كانت (5) سليمة |
| `perm.override_credit_limit` | مولَّدة | كالسابقة: نص كامل في `body`؛ `steps` فارغة | `a7040b630d76a9f9c8c64f93bae166016b48f3875222c4ef806dd9f6dbc7e7b3` | سليمة (سجل الصلاحيات، قراءة فقط) |
| `concept.db_recovery_code` | يدوية | نص كامل بديل في `body`؛ حُذفت `steps` القديمة (ولا خطوات في النص الموقَّع) | `1bbbd6cfc07fe43d2c4cc4f3f1b43df4efc21316ef15cef3fc14ddbed5a26c1f` | سليمة |
| `msg.backup_failed` | يدوية | نص كامل بديل؛ حُذفت `steps` | `77bdd55767bb935e8828f2acc11c07fa3300756ada846345b65c1e2ed561fbf0` | سليمة |
| `proc.company_logo_info` | يدوية | نص كامل بديل (الخطوات مضمّنة داخل النص الموقَّع «الخطوات: …») فصارت `steps` فارغة كي لا تتكرر | `bbacd6e0803cbae14b9b453c6006c95aad090270ab4a55e623710996f3fa532f` | سليمة |
| `concept.zero_cost_policy` | يدوية | نص كامل بديل؛ حُذفت `steps` (علاج الصنف المرفوض داخل النص) | `01797e58fc92747255f8d846f8c3cf1c3cf8e0e8427f9aa94ccfa673779a8844` | سليمة |
| `limit.branch_close_not_built` | يدوية | نص كامل بديل؛ لم تكن لها `steps` | انظر `signoffs.json` | سليمة |
| `proc.card_settlement` | يدوية | نص كامل بديل (كان النص القديم ينتهي بـ«؛» ناقصة) | انظر `signoffs.json` | سليمة |
| `msg.currency_change_blocked` | يدوية | نص كامل بديل؛ حُذفت `steps` | انظر `signoffs.json` | المراسي سليمة؛ انظر §3 لعبارة «مقفولة بعد تسجيل حركات مالية» |
| `msg.reopen_permission_denied` | مولَّدة | بطاقة يدوية بالمعرّف نفسه تغلب المولَّدة؛ قالب رسالة؛ `steps` فارغة | انظر `signoffs.json` | سليمة |
| `concept.minor_unit_balance` | يدوية | نص كامل بديل؛ لم تكن لها `steps` | انظر `signoffs.json` | سليمة؛ انظر §3 |
| `msg.payment_exceeds_remaining` | يدوية | نص كامل بديل؛ حُذفت `steps` | انظر `signoffs.json` | سليمة |
| `proc.collect_on_invoice` | يدوية | نص كامل بديل (فيه المسار وخطواته)؛ حُذفت `steps` | انظر `signoffs.json` | سليمة |
| `proc.create_purchase_invoice` | يدوية | نص كامل بديل؛ حُذفت `steps` | انظر `signoffs.json` | سليمة |
| `proc.operational_expense` | يدوية | نص كامل بديل؛ حُذفت `steps` | انظر `signoffs.json` | سليمة |
| `proc.receipt_voucher` | يدوية | (ب) بقي النص الحالي وخطواته؛ أُضيفت في آخر `body` الجملة «يلزم لحفظ السند صلاحية «إنشاء سند قبض».» (أُضيفت النقطة الختامية) | انظر `signoffs.json` | سليمة |
| `proc.credit_sale` | يدوية | (ب) بقي النص وخطواته؛ أُدرجت «ولا تُحوَّل الفاتورة الآجلة إلى نقدية عند الدفع اللاحق.» بعد جملة «ويُحصَّل لاحقاً بسند قبض.» مباشرة (أُضيفت النقطة الختامية) | انظر `signoffs.json` | سليمة |
| `concept.return_vs_exchange` | يدوية | (ب) في `body` استُبدلت العبارة «ويُسوّى بوسيلة دفع الفرق (نقداً أو بطاقة أو تحويل أو آجل).» بـ«ويُسوّى: إن كان الفرق على العميل يُحصَّل نقداً أو ببطاقة أو بتحويل أو آجلاً على حسابه (ويلزم للآجل اختيار عميل)، وإن كان الفرق له يُرد نقداً من درج الوردية.»؛ الحرف «:» وحده رابط مني، والباقي حرفي | انظر `signoffs.json` | سليمة |
| `proc.payment_methods_setup` | يدوية | (ب) أُضيفت في آخر `body` «البيع بطريقة «آجل» يتطلب عميلاً مسجّلاً، وتحصيله لاحقاً بسند قبض.» (أُضيفت النقطة الختامية) | انظر `signoffs.json` | سليمة |
| `screen.profit_reports` | يدوية | (ج) لا تغيير على النص؛ وُقِّعت بحالتها الحالية (ملف البطاقة لم يُمسّ) | انظر `signoffs.json` | سليمة |

البصمات الكاملة للعشرين في [signoffs.json](D:/PICPOS-lanes/assist2/packages/picpos_assistant/signoff/signoffs.json) (هي المرجع)؛ ملاحظتان في «كيف طُبِّق النص»:

- في بطاقات (ب) الإضافة في آخر `body` لا بعد `steps`؛ إن قصد المحاسب «آخر النص المعروض» بعد الخطوات فيلزم قرار (يغيّر البصمة).
- ما أضفتُه على نص (ب) هو النقطة الختامية فقط (والنقطتان في `return_vs_exchange`)؛ لا شيء غيرها.

## 2. المولِّد والمحرك

- `tool/gen_assistant_kb.dart` (10 أسطر): عند قراءة `cards/*.json` اليدوية، إن وُجدت بطاقة **مولَّدة** بالمعرّف نفسه تُستبدل باليدوية (تغلب)؛ وإن كانت الموجودة يدوية أيضاً يُرمى خطأ «duplicate card id». لم يكن الدعم موجوداً قبلاً (كانت المعرّفات المتكررة تسقط عند `KbIndex.parse`). لا تغيير في المحرك ولا في `packages/picpos_permissions`.
- المولِّدات نفسها لم تُعدَّل: `msg.journal_unbalanced` و`msg.reopen_permission_denied` ما زال لهما مواصفات في المولِّد (تُنشئ بطاقة تُستبدل)، و`perm.override_credit_limit` من سجل الصلاحيات. العدّ في `kb_coverage.md` تغيّر تبعاً (مولَّدة −3، يدوية +3).
- اختبار بنيوي («a signed card text in kb.json equals its hand-written card file») يتحقق لكل موقَّعة: `source == manual`، وأن `title` و`body` و`steps` في kb.json تساوي ملف بطاقتها، والبصمتان تتساويان.

## 3. المراسي والعبارات بين «» (لم يُعدَّل نص موقَّع)

`assistant_kb_anchors_test` («every «label» quoted is a real UI label or a known card title») فشل بعد التطبيق لثلاث عبارات في النصوص الموقَّعة ليست مفتاح ترجمة كاملاً ولا عنوان بطاقة مولَّدة:

- `concept.minor_unit_balance`: «الباقي بالوحدات الصغرى» (موجودة في `accounting_dao_writes.dart` كرسالة؛ كانت تُغطّى سابقاً بنص بطاقة مولَّدة صارت يدوية) و«الوحدة الصغرى» (مصطلح مفسَّر لا اسم عنصر واجهة؛ لا وجود لها في الكود).
- `msg.currency_change_blocked`: «مقفولة بعد تسجيل حركات مالية» (جزء من عنوان فرعي في `general_settings_widgets_picpos.dart`، وليست مفتاحاً كاملاً).

المعالجة: أبقيتُ النص كما وقّع عليه المحاسب، وأضفتُ إلى الاختبار قائمة استثناءات صريحة (بطاقة|عبارة) تتحقق من وجود العبارة في الملف حيث وُجد. لم تُحذف مراسي البطاقات. تنبيه: «الوحدة الصغرى» بلا أي مرجع في الكود وهي تبقى بحسب توقيع المحاسب.

## 4. golden

- لا تغيير على أي `golden_*.jsonl` ولا على توقعاتها. `assistant_eval_gate_test` أخضر (45 اختباراً في الملفات الثلاثة).
- لقطة المعرّفات `assistant_kb_ids.snapshot.txt` لم تتغير (لا معرّف أُضيف أو حُذف).
- **انحدار وُجد وعولج:** `packages/picpos_assistant/test/golden_action_eval_test.dart` (`golden_d.jsonl`) فشل في 5 أسئلة كشف حساب (`GD-stmt-07-jo`, `-09-iq`, `-16-jo`, `-17-iq`, `-22-iq`: ضاع زر الإجراء). السبب (مُعزول بالتبديل: كل بطاقة وحدها): الجملة الموقَّعة المضافة إلى `proc.payment_methods_setup` تحوي «عميلاً» فتزيد تكرار هذا الجذر في الفهرس، فنزلت درجة `report.customer_statement` من 15.448 إلى 15.416 فصارت نسبتها إلى أعلى بطاقة 0.8488 أي دون `kSecondCardRatio = 0.85` (كانت 0.8506)، فلا تُختار بطاقة الإجراء. الهامش هش (0.0006). **العلاج:** إضافة كلمة مفتاحية واحدة «كشف حساب الزبون» إلى `cards/report.customer_statement.json` (حقل `keywords` فقط؛ نصها وعنوانها وخطواتها لم تتغير ولا تدخل في البصمة). لم أعدّل أي توقع golden ولا ثابت المحرك. هذه بطاقة خارج العشرين: لم يتغير نصها المعروض، وأُعلن هنا لأنها تغيير ترتيب.
- بعد ذلك: اختبارات الحزمة 456 نجحت.

## 5. غير الموقَّعة عالية المخاطرة بعد الدفعة

الاختبار البنيوي يطبع (تحت سياسة `neutral` تجريبية فقط، والافتراضي `warn` لم يُغيَّر):
`ASSIST2: signed high-risk among the 20 = 8; unsigned high-risk now = 56 (was 64; expected 56)`.
الـ8 عالية المخاطرة من العشرين، فيبقى **56** (منها 12 محجوبة ضمن الـ15، فتنتظر **44** توقيعاً). والبطاقات الموقَّعة بصحة تُعرض تحت `neutral` (يتحقق منه الاختبار).

## 6. الاختبارات الجديدة/المعدَّلة

- `test/structural/assistant_signoff_test.dart`: الـ20 موقَّعة بالمعرّفات المحددة وبصمتها تطابق النص (والجهة والتاريخ والمرجع)؛ الـ7 غير الموافق عليها بلا توقيع وليست في السجل؛ الـ15 محجوبة فقط؛ نص kb.json = ملف البطاقة اليدوي؛ طفرات: حرف واحد في `body` ⇒ توقيع باطل وstale، نص قديم (قطع آخر جملة، والنص المولَّد القديم لـ`journal_unbalanced`) ⇒ باطل، وإزالة سطر التوقيع ⇒ غير موقَّعة ومحجوبة تحت `neutral` إن كانت عالية المخاطرة؛ طباعة العدد الباقي. `no edit of a signed text without re-signing` يعمل على الـ20 الآن.
- `test/structural/assistant_kb_anchors_test.dart`: قائمة استثناءات المصطلحات الموقَّعة (§3).
- `packages/picpos_assistant/test/kb_signoff_test.dart`: «the real registry» يحدد الآن 15 محجوبة + 20 موقَّعة بدل «لا موقَّعة».
- **fail-first:** كتبتُ الاختبارات بعد التطبيق لا قبله؛ تحققتُ بطفرة حقيقية: تغيير حرف واحد في `proc.credit_sale.json` ثم إعادة التوليد أسقط 3 اختبارات في `assistant_signoff_test` (بصمة الـ20، الطفرات، «no edit of a signed text»)، ثم أُعيد الملف والمخرجات وتطابقت SHA-256 قبل/بعد للملفات الثلاثة (`restored sha-equal: True`). لم أشغّل طفرة إزالة سطر السجل فعلياً في الملف (يغطيها الاختبار بتجريد `signoff` من البطاقة).

## 7. التحقق (كله عبر `flutter_serial.ps1`)

| الأمر | النتيجة |
|---|---|
| `dart run tool/gen_assistant_kb.dart` ثم `--check` | الخروج 0 |
| `dart test` في `packages/picpos_assistant` | 456 نجحت |
| `flutter test` لـ`test/structural/assistant_*` و`test/unit/assistant_*` (9 ملفات) | 100 نجحت |
| `flutter test test/structural` كاملاً (167 ملفاً: 56+56+55) | الثلاث نجحت (378 و400 و422 اختباراً؛ بعضها مُتخطّى) |
| `dart analyze lib` | 4 info قديمة، 0 أخطاء |
| `dart analyze test` | 351 info (كما قبل الدفعة)، 0 أخطاء و0 تحذيرات؛ لا شيء في ملفاتي |
| `dart analyze packages/picpos_assistant` | No issues found |
| `verify_delivery.ps1` بلا `-Fix` | FAIL=0 (تحذير واحد: عملية dart/flutter أخرى ليست لي) |
| `git diff --ignore-cr-at-eol --numstat HEAD` | 21 معدَّلاً + 3 جديدة (ملفات البطاقات) |

## 8. ما لم يتحقق / ملاحظات

- `dart analyze tool` ظهرت فيه أخطاء `uri_does_not_exist` في `phone_e2e/*` (حزم `picpos_cloud` و`picpos_pos`...)؛ لا صلة لها بعملي ولم أمسّها.
- لم أشغّل `test/widget` ولا واجهة المساعد على نافذة فعلية.
- `pubspec.lock` غير المتعقَّب في `packages/picpos_assistant` (ناتج `dart test`) حُذف بعد آخر تشغيل؛ لم أستعمل `pub get`.
- ملفات `cards/*.json` و`signoffs.json` وغيرها المعدَّلة حُوِّلت إلى LF (أصلها في الفهرس LF، والشجرة CRLF).
- الافتراضي `kUnsignedHighRiskPolicy` ما زال `warn`. الـ7 غير الموافق عليها (`msg.period_locked_save`, `concept.tax_lock`, `proc.customer_refund`, `perm.customer_refund`, `concept.return_approval`, `msg.no_invoice_return_cap`, `limit.no_legal_advice`) لم تُمسّ ولا سُجِّلت.
- بصمات §1 المختصرة بـ«انظر signoffs.json» لتفادي نسخ يدوي خاطئ؛ المرجع الملزم هو السجل والاختبار.
