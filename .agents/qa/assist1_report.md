# ASSIST-1: آلية اعتماد بطاقات المساعد (م-ح-46)

الفرع `lane/assist1` من `7276d0bb`. لا commit ولا push. أُكملت المهمة المستأنفة بعد مراجعة عمل العامل السابق بالقراءة والتشغيل (لم يُعتمد ادعاؤه).

## 1. التصميم

- **السجل** `packages/picpos_assistant/signoff/signoffs.json`: كائن `{ "<معرّف البطاقة>": {status, text_sha256?, signed_by, signed_on, doc_ref, reason?} }` ومفتاح `_comment` للتوثيق. `status` = `signed` أو `withheld`.
  - `signed` يتطلب `text_sha256` (64 خانة سداسية صغيرة) ويمنع `reason`؛ `withheld` يتطلب `reason` ويمنع `text_sha256`.
  - `signed_by` = «المحاسب» فقط (`kSignoffAuthority`، `kb_signoff.dart:36`)؛ غيره يُرفض في `parseSignoffRegistry` (`kb_signoff.dart:89`).
  - الحالي: 15 سطراً كلها `withheld` (تطابق `D:\qa\assistant_acct92\withheld_ids.txt` حرفياً، يثبّته `assistant_signoff_test`)، ولا `signed` واحدة.
  - ملف بطاقة يدوية (`cards/*.json`) لا يحمل `signoff` أبداً (يرفضه المولِّد `tool/gen_assistant_kb.dart:717` ويفحصه الاختبار).
- **البصمة** `kbTextSha256` (`kb_signoff.dart:46`): SHA-256 لنص UTF-8 ثابت: `picpos.kb.signoff.v1\n` ثم كل حقل بصيغة `وسم + مسافة + عدد بايتات UTF-8 + \n + النص + \n` بالترتيب `title` ثم `body` ثم `steps <العدد>` ثم كل خطوة بوسم `step`. بلا تطبيع ولا قص: أي حرف يتغير تتغير البصمة. لا تتأثر بتنسيق JSON. تحرسها اختبارات بصمة ذهبية.
- **السياسة** `UnsignedHighRiskPolicy { warn, neutral }` (`kb_signoff.dart:17`). الثابت `kUnsignedHighRiskPolicy = warn` (`:28`): **الافتراضي لم يُغيَّر إلى `neutral`**. `LocalRetrievalEngine(index, unsignedHighRisk: ...)` يقبل السياسة.
  - `kbIsBlocked` (`:80`): `withheld` تُحجب دائماً؛ وتحت `neutral` تُحجب أيضاً كل بطاقة `risk: high` بلا توقيع صالح. التوقيع الصالح (`kbHasValidSignoff`, `:68`) = سجل `signed` وبصمته تطابق النص الحالي؛ نص تغيّر بعد التوقيع = غير موقَّعة (`kbSignoffIsStale`, `:76`).
- **نص الحياد** `kWithheldNeutralText` (`:32`): «لم يُعتمد شرح هذا الموضوع بعد. راجع المحاسب أو مدير النظام.» ثابت لكل المحجوبات: بلا عنوان ولا استشهاد ولا بدائل ولا خطوات ولا `action` ولا `suggestedScreenRef`. `AssistantAnswer.withheld(cardId)` (`engine_api.dart:~205`) يحمل `withheldCardId` للسجل فقط.
- **سجل الأسئلة غير المجابة** `lib/services/assistant/assistant_question_log.dart`: نوع جديد `AssistantAnswerKind.withheld` (`:27-28`, `:33`) ويُسجَّل معرّف البطاقة في `topCardId` (`:56`) ليُعرف ما يُسأل عنه ولم يُعتمد.
- **المولِّد** `tool/gen_assistant_kb.dart:724-738`: يقرأ السجل، يرفض معرّفاً غير موجود، وينقل `signoff` إلى كل بطاقة في `assets/assistant/kb.json` (حقل `signoff` اختياري، يُحذف من التسلسل عند null فلا يتغير شكل بقية البطاقات). `--check` يمر.
- **الأداة** `packages/picpos_assistant/tool/signoff_fingerprint.dart`: للقراءة فقط (تطبع إلى stdout بصمة البطاقة وسطر السجل الجاهز للصق؛ لا تكتب ملفاً). `<id>...` أو `--all-high`.
- لم يُعدَّل أي نص بطاقة (`cards/**` و`kb.json` فيه فقط حقل `signoff` لـ15 بطاقة: 16 سطراً = 15 + سطر البصمة الكلية).

## 2. مسارات استهلاك البطاقات وحالة الحجب

المستهلك الوحيد لنص البطاقات خارج الحزمة هو `lib/services/assistant/assistant_kb_engine.dart` (يبني المحرك من `kb.json`) و`lib/data/providers/assistant_providers.dart` (يحمّل الأصل)؛ باقي واجهة `lib/presentation/assistant_picpos/**` تتلقى `AssistantAnswer` فقط. يحرس ذلك اختبار بنيوي جديد (لا ملف في `lib/` يلمس `KbCard`/`KbIndex`/`kb.json` غير الاثنين).

| المسار | الموضع | الحجب |
|---|---|---|
| بناء الفهرس: مجموعة المحجوبة | `local_retrieval_engine.dart:204-208` | تُحسب مرة عند البناء بحسب السياسة |
| `rank()` العام (ترتيب/تقييم/اقتراحات/deep-link) | `:422-426` | يستثني كل محجوبة |
| الجواب المباشر `answerPlain` | `:575-577` | أول بطاقة محجوبة ⇒ نص الحياد وحده، قبل أي استعمال لنصها |
| «ربما تقصد» tentative | `:578-580` + `answer_decision.dart:75-81` | الأولى محجوبة ⇒ لا تُعرض؛ الثانية/الثالثة المحجوبة تُتخطى (`held`) |
| دمج بطاقة ثانية «انظر أيضاً» | `:597` | `if (isBlocked) continue` |
| التثبيت `pinnedCardId` (اختيار بديل) | `:569-577` | تثبيت محجوبة ⇒ أول البطاقات محجوبة ⇒ حياد |
| الصلاحية الناقصة `permissionAnswer` | `:662-669` | عنوان بطاقة `perm.*` محجوبة لا يُعرض؛ يُكتفى برمز الصلاحية/اسم احتياطي |
| الشاشة المقترحة `suggestedScreenRef` | `:624-633` | تُحسب من بطاقات `used` وهي غير محجوبة؛ جواب الحياد بلا شاشة |
| deep-link الجواب الكامل | `deep_link.dart:35,41,52` | جواب محجوب يُعاد كما هو بلا `action` ولا توجيه، ولا يُنقض بتصحيح اللوحة |
| deep-link اختيار البطاقة صاحبة الإجراء `_pickActionable`/`_accountCard` | `deep_link.dart:57,86` | تعمل على `rank()` المصفّى |
| تعبئة مسبقة/روابط الانتقال (`action`) | تأتي من `KbCard.action` لبطاقة `used` فقط | لا تُبنى لمحجوبة (الحياد بلا `action`) |
| تصحيح لوحة المفاتيح | `deep_link.dart:41` | الجواب المحجوب لا يُضاف له مقدمة تفسير |
| سجل الأسئلة | `assistant_question_log.dart:33,56` | نوع `withheld` + المعرّف |
| تقييم golden | `golden_eval.dart` (`outcomeOf`, `runGoldenQuestion`) | نتيجة `withheld` ويُشترط نص الحياد بلا استشهاد/خطوات/إجراء/بدائل |
| واجهة `assistant_picpos/**` (نص، خطوات، بدائل، استشهاد، زر الشاشة) | `assistant_answer_view.dart`, `assistant_chat_panel.dart` | تعرض ما في `AssistantAnswer` فقط؛ في الحياد الحقول فارغة |

لم أجد مساراً يتجاوز الحجب. تحذير صادق: `AssistantAnswer.text` للحياد يعرض كنص عادي؛ إن أُضيف مسار جديد يقرأ البطاقات مباشرة فلن يفرض الحجب إلا اختبار `only the engine plumbing touches the knowledge base in lib/` الذي يفشل ويُنبّه.

## 3. قبل/بعد

- قبل: لا حقل اعتماد؛ كل البطاقات الـ92+ (606 بطاقة اليوم) تُعرض بنصوصها القديمة لأي مستخدم، و`risk: high` يضيف سطر تنبيه فقط.
- بعد (السياسة `warn`): البطاقات الـ15 «لا تنشر» لا تُعرض ولا تُرجَع بأي مسار (بحث/اقتراحات/تثبيت/deep-link/صلاحية ناقصة)، ويُعاد نص الحياد ويُسجَّل السؤال بنوع `withheld`. باقي البطاقات سلوكها كما كان (تنبيه المخاطرة العالية).
- تحت `neutral` (اختبارياً): 67 من 606 محجوبة.

## 4. التحقق (كله شُغّل عبر `flutter_serial.ps1`)

| الأمر | النتيجة |
|---|---|
| `dart test` من `packages/picpos_assistant` (كل اختبارات الحزمة) | 456 نجحت، الخروج 0 |
| `flutter test`: `assistant_kb_anchors_test` + `assistant_eval_gate_test` + `assistant_signoff_test` + `assistant_screenrefs_reachable_test` + `test/unit/assistant_*` (5 ملفات) | 96 نجحت، الخروج 0 |
| `dart run tool/gen_assistant_kb.dart --check` | الخروج 0 |
| `flutter test` لكل `test/structural` على 3 دفعات (56+56+55 ملفاً) | الخروج 0 للثلاث |
| `dart analyze lib` | 0 أخطاء و0 تحذيرات (4 info قديمة خارج نطاقي) |
| `dart analyze test` | 0 أخطاء و0 تحذيرات (info قديمة، منها في `unit/assistant_action_support_test.dart` ولم أمسّه) |
| `dart analyze packages/picpos_assistant` | No issues found |
| `verify_delivery.ps1` بلا `-Fix` | FAIL=0 (تحذير واحد: عملية dart/flutter أخرى على الجهاز ليست لي) |
| `git diff --ignore-cr-at-eol --numstat HEAD` | 15 ملفاً معدَّلاً + 5 جديدة، تطابق ما هو مذكور |

بعد ما سبق أعدتُ تشغيل الحزمة والمساعد و`gen --check` وتحليل الثلاثة بعد إصلاح نهايات الأسطر (انظر 7) فنجحت كلها.

### الطفرات (شُغّلت هنا، التقطّع بتطابق SHA-256 قبل/بعد لكل ملف: `restored sha-equal: True` للأربع)

| الطفرة | الاختبار الذي أسقطها |
|---|---|
| إزالة فحص `withheld` من `kbIsBlocked` (`if (false) return true;`) | الحزمة (`kb_signoff_test`: 3+ فشلاً) و`assistant_signoff_test` البنيوي |
| إزالة مقارنة البصمة من `kbHasValidSignoff` | `kb_signoff_test`: «a signed card shows only while its fingerprint matches… one changed character after signing». (البنيوي لا يسقطها لأنه لا توجد بطاقة موقَّعة بعد: متوقع) |
| سياسة `neutral` ⇒ `warn` في الاختبار البنيوي | `assistant_signoff_test` («every unsigned high-risk card is blocked») |
| سياسة `neutral` ⇒ `warn` في `kb_signoff_test` | `kb_signoff_test` («matching fingerprint / one changed character…») |

## 5. تغييرات golden (39 سطراً: 13 في `golden_a.jsonl`، 18 في `golden_c.jsonl`، 8 في `golden_questions.jsonl`)

راجعتها سطراً سطراً برمجياً (مقارنة JSON الأصلي من `HEAD` بالجديد): **الفرق الوحيد في كل سطر إضافة `"withheld":"true"`**؛ لم يتغير `expect` ولا `q` ولا `action` ولا `missing` ولا `known`، ولم يُحذف أي سؤال (العدد 177/171/131 كما كان). الوسم يعني: المتوقع نص الحياد وحده، ومعرّف البطاقة المحجوبة أحد `expect`.

- `golden_a` (13): `GA-negstock-{fu,eg,jo,iq}` (`proc.negative_stock_setting`)، `GA-markall-{fu,eg,iq}` (`concept.sync_mark_all`)، `GA-vanrejected-{fu,eg,jo}` (`msg.van_docs_rejected`)، `GA-unlink-{fu,eg,jo}` (`proc.unlink_device`).
- `golden_c` (18): `GC-close_types-{fu,eg,eg2}`، `GC-einvoice_activation-{fu,eg,eg2,jo}`، `GC-c_einvoice_send_cancel-{fu,eg,iq}`، `GC-not_tax_receipt-{fu,eg,iq}`، `GC-einvoice_buyer_rules-{fu,eg,eg2,fu2}`، و`GC-close_year-eg` (مختلط، انظر أدناه).
- `golden_questions` (8): `G-S02-eg`، `G-S03-jo`، `G-S03-iq`، `G-S03-msg-jo`، `G-S25-{fu,eg,jo,iq}`.
- السبب: كل سؤال منها كان يتوقع جواباً من بطاقة مدرجة في «لا تنشر»؛ البطاقة محجوبة الآن فالجواب الصحيح هو نص الحياد.
- **تنبيه: 8 أسئلة بتوقع مختلط** (`expect` يجمع بطاقة محجوبة مع بطاقات غير محجوبة بـ`|`): `GC-close_year-eg`، `G-S02-eg`، `G-S03-jo`، `G-S03-iq`، `G-S25-{fu,eg,jo,iq}`. بوسمها لا يقبل المقياس بعدها إلا نص الحياد؛ أي أنها لم تعد تقبل جواباً من البطاقات غير المحجوبة في `expect` (مثل `proc.close_year`، `screen.eInvoice`، `proc.close_month`). لم أضعف توقع أي بطاقة غير محجوبة في سؤال غير مختلط، لكن هذه الأسئلة الثمانية تفقد قبول البدائل غير المحجوبة في الحالة العامة. يمرّ المقياس اليوم لأن المحرك يعيد الحياد فيها فعلاً. أسئلة مختلطة أخرى (`G-S02-{fu,jo,iq}`، `G-S03-{fu,eg}`) لم تُوسم لأن المحرك يجيب فيها ببطاقة غير محجوبة ضمن `expect`. إن أراد القائد إبقاء هذه الثمانية دون وسم يلزم قرار (تقسيمها إلى سؤالين)؛ لم أفعل لأنه تغيير بنيوي لمجموعة الأسئلة.

## 6. البطاقات عالية المخاطرة غير الموقَّعة اليوم

طبعه `assistant_signoff_test` (`ASSIST1:` في الخرج): **64 بطاقة `risk: high` غير موقَّعة** (12 منها محجوبة ضمن الـ15، و**52 تنتظر توقيعاً**)؛ المحجوبة الإجمالية 15 (3 منها ليست `high`)؛ تحت `neutral` تُحجب 67 من 606. شرط الانتقال إلى `neutral` عند التسليم: أن تصل الـ52 إلى 0 (توقيع أو تخفيض مخاطرة بقرار) أو أن يقبل المالك حجبها. الثابت `kUnsignedHighRiskPolicy` لا يُغيَّر دون قرار.

## 7. خطوات تفعيل بطاقة بعد توقيع المحاسب

1. عدّل نص البطاقة (المصدر: مولِّد `tool/gen_assistant_kb.dart` للمولَّدة، أو `packages/picpos_assistant/cards/<id>.json` لليدوية) ثم `dart run tool/gen_assistant_kb.dart` لتحديث `kb.json`.
2. احسب البصمة: `dart run packages/picpos_assistant/tool/signoff_fingerprint.dart <id>` (تطبع البصمة وسطر السجل؛ لا تكتب شيئاً).
3. في `signoffs.json` استبدل سطر البطاقة (كان `withheld`) بسطر `signed`: `{"status":"signed","text_sha256":"<البصمة>","signed_by":"المحاسب","signed_on":"yyyy-mm-dd","doc_ref":"<مرجع وثيقة التوقيع>"}` (بلا `reason`).
4. أعد `dart run tool/gen_assistant_kb.dart` (ينقل السجل إلى `kb.json`) ثم `--check` وشغّل `assistant_signoff_test`. أي تعديل لاحق على نص موقَّع دون إعادة التوقيع يُسقط `no edit of a signed text without re-signing` ويُعامل غير موقَّعة.
5. إن أضيفت أسئلة golden لبطاقة فُعّلت: أزل وسم `withheld` من أسئلتها.

## 8. ما لم يتحقق / قيود

- لم أغيّر الافتراضي إلى `neutral`؛ اختبار ما بعد التحويل يعمل فقط باستعمال السياسة صراحةً.
- `dart analyze test` يخرج برمز 2 بسبب 351 `info` قديمة (لا أخطاء ولا تحذيرات)؛ لم أمسّها.
- `--check` للمولِّد لا يطبع رسالة نجاح (الخرج 0 فقط).
- لا توجد بطاقة `signed` فعلية بعد، فمسار «موقَّعة وصالحة تُعرض تحت neutral» مغطى باختبارات الحزمة ببيانات اصطناعية لا ببيانات حقيقية.
- لم أختبر واجهة المساعد على جهاز/نافذة فعلية (اختبارات widget الموجودة لم تُشغَّل كلها؛ شغّلتُ `test/structural` و`unit/assistant_*` فقط، لا `test/widget`).
- إصلاح نهايات الأسطر: ملفات `lib/` و`packages/` المعدَّلة كانت CRLF بينما أصلها LF؛ حوّلتها إلى LF (ما عدا `picpos_assistant.dart` الذي أصله CRLF فأبقيته CRLF) دون `-Fix`. بعدها `verify_delivery` FAIL=0.
- حُذف `packages/picpos_assistant/pubspec.lock` (ناتج `pub get` السابق، ويعيده `dart test` كلما شُغّل؛ حُذف بعد آخر تشغيل). لم أستعمل `pub get`.
- لم أنسخ `sqlite3.dll` (لم تلزم الاختبارات المشغَّلة).
