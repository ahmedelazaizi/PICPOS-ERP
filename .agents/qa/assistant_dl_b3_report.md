# تقرير DEFECT-310 و311 (المساعد)

الشجرة: `D:\PICPOS-lanes\dl-b3` (فرع `lane/dl-b3`، الأساس `2acf0db9`). بلا commit.

## العيب 310 (المحرك)

**السبب:** في `answerPlain` من `packages/picpos_assistant/lib/src/local_retrieval_engine.dart` تضيف حلقة `used` بطاقة ثانية قريبة. وتُدرج عنوانها خطوةً (`— ${c.title}:`) وتلحق نصها بـ«انظر أيضاً». للبطاقتين `report.customer_statement` و`report.supplier_statement` وحدهما `action` في الـKB، وكانت `screen.party_statement` تُدمج معهما.

**التغيير (ملف واحد):**
- (أ) إذا كان `top.card.action != null` فلا تُدمج بطاقة ثانية. «ربما تقصد» لم تتغير، فمسارها منفصل في `tentativeAnswer`.
- (ب) دالة `_stepsMostlyDuplicate`: تُتخطّى البطاقة الثانية إذا كان أكثر من نصف خطواتها موجوداً في خطوات الأولى بعد `normalizeArabic`.

**قرار (ب):** أبقيته. قارنت قبل/بعد (أ) وحده ثم (أ)+(ب): لا فرق في أي جواب (0 فرق على 670 جواباً). فهو شبكة أمان بلا كلفة ولا يمسّ الذهبية. الشرط الذي وضعتَه للتراجع عنه (أن يغيّر أجوبة قائمة) لم يتحقق.

**مقارنة الأجوبة قبل/بعد:** النص الكامل والخطوات والاستشهادات والتنبيهات (`unknown` و`outOfScope` و`tentative` و`missing` و`confidence` و`screen` و`risk` و`interpretedAs`) وحقل الإجراء، لكل أسئلة `golden_*.jsonl` (668 محسوبة + سؤالان من الفجوات المعروفة = 670).
- تغيّر 23 جواباً فقط، كلها `GD-stmt-*` (18 للعميل و5 للمورد): `GD-stmt-01..22` و`GD-stmt-25`.
- الفرق الوحيد فيها: حذف «انظر أيضاً: أين أجد كشف حساب العميل أو المورد؟» وحذف خطوة العنوان `— أين أجد…:` وخطوات `screen.party_statement` الثلاث. الاستشهاد صار `report.*` وحده.
- التنبيهات والإجراء والثقة والشاشة والمخاطرة: صفر فرق في الـ670 كلها.
- لم يتغير أي سؤال خارج كشوف الحساب. أسئلة `GB-party_statement-*` الأربعة بقيت بلا تغيير.

**الاختبارات:** `packages/picpos_assistant/test/action_card_no_merge_test.dart` (9 اختبارات).
- Fail-first: فشلت 5 اختبارات قبل الإصلاح (الأسئلة الثلاثة المنقولة من اللقطة وافتح كشف حساب العميل والمورد).
- Mutation:
  - `mergeable = true` فشل الاختبار.
  - `_stepsMostlyDuplicate` ترجع `false` فشل الاختبار.
  - بعد كل طفرة تطابق SHA-256 للملف الأصلي.

## (ج) البطاقات المتنافسة

- لا توجد بطاقة `screen.supplier_statement`. `screen.party_statement` وحدها تغطي العميل والمورد معاً.
- `report.customer_statement` و`report.supplier_statement` تتنافسان مع `party_statement` على الكلمات «كشف حساب» و«افتح/اعرض كشف حساب»، وعلى لهجات «عاوز/بدي/شلون اشوف كشف».
- في الذهبية تقبل 26 سؤال `GD-stmt` أيّاً من البطاقتين. المنتصر فيها `report.*` للأسئلة التي فيها طرف أو فترة. أسئلة «أين أجد…» تذهب إلى `party_statement`.
- ملاحظة خارج النطاق ولم أغيّرها: `party_statement` تشترط `customers_view` حتى لسؤال المورد. المحاسب الذي يملك `reports_suppliers` فقط قد يُحجب عن «أين أجد كشف المورد». يُنصح بفحصه.
- **التوصية: إبقاء الثلاث.**
  - البطاقتان `report.*` تحملان الزر وتفتح الكشف بالفترة والطرف.
  - `party_statement` تجيب «أين أجده» بلا فترة وطرف، وتشرح المكان الثاني (من شاشتي العملاء والموردون). وهو سؤال يُسأل فعلاً.
  - لا يلزم دمج الآن. إن أُريد لاحقاً دمج، فالأنسب إضافة بطاقة `screen.supplier_statement` أو فصل شرط الصلاحية، لا حذف بطاقة.

## العيب 311 (الواجهة)

**الفحص بالكود:** الزر العائم `AssistantFloatingEntry` يُبنى فقط في `assistant_shell_host.dart` (≈ السطر 180)، تحت `available && !open && !assistantFabHiddenFor(currentIndex)`.
- إذن هو **مخفيّ فعلاً** حين تكون اللوحة مفتوحة، ولا يبقى فوقها.
- `AssistantEntryButton` لا يُستعمل في أي مكان آخر. وليس في `assistant_picpos` أي `Positioned` أو `Overlay` أو دائرة عائمة غير دوائر أرقام الخطوات (24×24 داخل `assistant_answer_view.dart`، بلا نصف قطع).
- **لم أغيّر أي كود واجهة** (لا موضع محفوظ ولا سحب ولا إخفاء `ScreenId.pos`).
- ما لم أستطع تحديده: مصدر الدائرة الرمادية في اللقطة. الأرجح أنها من نسخة سابقة، أو عنصر خارج `assistant_picpos` مثل مؤشّر Tooltip أو ظل نظام. ولا أستطيع الجزم بلا اللقطة نفسها.

**اختبارات (هـ):** مجموعة (ك) الجديدة في `test/widget/assistant_shell_test.dart` (5 اختبارات؛ المجموع 25).
- الزر ظاهر قبل الفتح، ومخفي واللوحة مفتوحة، وظاهر بعد الإغلاق.
- نسبة الخط 1.0 و1.3، ولغة `ar` (RTL) و`en` (LTR)، بلا استثناءات.
- وكذلك Ctrl+Shift+A تفتح وتغلق والزر يتبعها.
- لا إصلاح كودياً هنا، فهي اختبارات حماية وليست fail-first. بدلاً من ذلك أثبتُّ فعاليتها بطفرة حذف `!open &&` من `assistant_shell_host.dart`، ففشلت 5 اختبارات، ثم استُعيد الملف بتطابق SHA-256.

## نتائج التحقق (نُفّذت فعلاً)

- `eval_runner`: PASS، 668 سؤالاً 100% (top1 وtop3 والنتيجة)، سلبيات مجابة 0، حجب الصلاحية 23/23، تسرّب 0، قيم خاطئة 0. وحُذف `pubspec.lock` و`.dart_tool` من الحزمة بعده.
- `dart test` داخل `packages/picpos_assistant`: 379 ناجح.
- `run_full_gate.ps1 -Target` (كلها `exit=0`):
  - كل `test/widget/assistant_*` (8 ملفات).
  - كل `test/unit/*assistant*` (4 ملفات).
  - `assistant_eval_gate_test` و`assistant_kb_anchors_test` و`assistant_screenrefs_reachable_test` و`identity_scrub_guard_test`.
  - `test/unit/presentation_db_import_guard_test.dart`.
  - `test/structural` كاملاً.
- `dart analyze lib` و`dart analyze test`: 0 أخطاء (ملاحظات `info` قديمة فقط). `dart analyze packages/picpos_assistant`: بلا مشاكل.
- `verify_delivery.ps1`: فشل أولاً بقلب نهايات الأسطر LF→CRLF في ملفين، أصلحه `-Fix`، ثم اجتاز بلا `-Fix` (FAIL=0، WARN=0؛ الفرق الحقيقي: 73 إضافة، سطر واحد محذوف).

## ما لم يتحقق / قيود

- لم أرَ لقطة المالك، فمصدر الدائرة الرمادية غير مؤكَّد (انظر أعلاه).
- `test/structural/` أُجري بحالة الخروج فقط (`exit=0`) دون سطر ملخص نصي.
- لم أشغّل المجموعة الكاملة `test` (خارج المطلوب).
- نسخت `sqlite3.dll` (قراءة فقط من `D:\PICPOS-ERP\build`) إلى `build\native_assets\windows\` وإلى `build\windows\x64\plugins\sqlcipher_flutter_libs\Release\` (ملف المكتبة هناك هو النسخة الأكبر، SQLCipher). وشغّلت `flutter pub get --offline` في الجذر (لا تغيير تتبّعه git).
- لم أرفع أي سقف في `file_size_ratchet` (لم يُمسّ ملف `lib` للواجهة).

## الملفات

- `packages/picpos_assistant/lib/src/local_retrieval_engine.dart` (معدّل)
- `packages/picpos_assistant/test/action_card_no_merge_test.dart` (جديد)
- `test/widget/assistant_shell_test.dart` (معدّل: مجموعة (ك))
- `.agents/qa/assistant_dl_b3_report.md` (هذا التقرير)
