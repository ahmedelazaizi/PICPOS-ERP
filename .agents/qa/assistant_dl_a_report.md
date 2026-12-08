# المساعد الذكي — التوجيه العميق، الدفعة أ (تقرير dl-a)

الشجرة: `D:\PICPOS-lanes\dl-a` (فرع `lane/dl-a`، من `a5351461`). بلا commit.

## ⚠️ ما لم يتحقق / ملاحظات أولية

- **لم أقرأ `.agents/qa/assistant_deeplinks_study.md`**: الملف غير متتبَّع ولا يوجد إلا في `D:\PICPOS-ERP`، والتعليمات تمنع دخولها. اعتمدتُ على نص المهمة (§1/§3.5/§4/§5 كما لُخّصت) وعلى `reachability.py` ونتائجه (`D:\qa\coord\scripts\deeplinks\`). إن خالفت الدراسةُ شيئاً مما أدناه (صياغة الرسالتين مثلاً) فالتعديل نصٌّ واحد في `assistant_screen_access.dart` + `en.json`.
- لم أُجرِ تجربة يدوية على التطبيق الحيّ؛ التحقق باختبارات widget/وحدة فقط.
- نُسخ `sqlite3.dll` من `D:\PICPOS-ERP\build\...` بقراءة فقط: ملف `native_assets` هناك 1.6MB (عادي) وملف الـplugin 5.4MB (SQLCipher)؛ البوابة قبلت الثاني في `build\windows\...\Release`.

## ما غُيّر

1. **المولِّد** `tool/gen_assistant_kb.dart`: دالة جديدة `picposUnreachableScreens(registryText, screenIdText)` تقرأ `screen_registry.dart` و`screen_id.dart` **نصياً** (نمط المولِّد؛ لا استيراد لـ`lib/` لأنه يسحب Flutter) وتحسب الشاشات التي لا تبلغها أيُّ باقة: (أ) المستبدَلة (`if (screen == ScreenId.X) ...[...] else screen` في `withPicposPartyScreens`/`withPicposRepDistribution`/`withPicposHr`)، (ب) المتقاعدة `picposRetired` بمقارنة **فهرس التنقّل** (`cycleCounting`/`fieldAudit` = 42)، (ج) التي لا تذكرها أي قائمة. لا بطاقة `screen.*` لها؛ وتُسجَّل في `kb_coverage.md` ضمن «ملاحظات التوليد». وانتقل ربط السيناريو `S43` من `parties` إلى `customers` (الجدول `_screenScenarios`، وإلا يرمي المولِّد).
2. **البطاقات اليدوية الثلاث** (كلها `screenRef: parties` ⇒ `customers`، والخطوات تصف المسار الفعلي: مجموعة «العملاء والموردين» ثم «العملاء» أو «الموردون» — الاسمان من `auth_providers.dart:750-752`):
   - `screen.party_statement` — سؤالها عن العميل والمورد معاً ⇒ `customers` + إشارة «أو الموردون» في الخطوة والنص.
   - `proc.add_party` — نفس المعالجة.
   - `proc.opening_balances` — نفس المعالجة (الخطوة الأولى).
3. **إعادة التوليد**: `assets/assistant/kb.json` و`kb_coverage.md` (601 ⇒ 594 بطاقة؛ مراجع الشاشات المميَّزة 86 ⇒ 79).
4. **الواجهة (س2، س10)**:
   - ملف جديد `lib/presentation/assistant_picpos/assistant_screen_access.dart` (`assistantDenialMessage`, `assistantShowsOpenButton`, `assistantScreenInPackage`، ونُقلت إليه `assistantScreenIdFor` وأُعيد تصديرها من المضيف).
   - `assistant_state.dart`: `assistantPackageScreensProvider` = `AppConfig.allowedScreenIds` (المصدر الذي يستعمله `userAllowedScreensProvider`؛ قابل للاستبدال في الاختبار).
   - `assistant_shell_host.dart`: يفرّق بين «خارج الباقة» ⇒ «هذه الشاشة ليست ضمن باقتك الحالية.» و«تنقصه صلاحية» ⇒ «تحتاج صلاحية «<الاسم العربي من `PermissionRegistry`>» من مدير النظام.» (الكود من `screenPermissionMap`؛ وإن لم يوجد ⇒ «تحتاج صلاحية من مدير النظام.»)؛ ويمرّر `canOpenScreen` للوحة فتُخفى «افتح الشاشة» لأي شاشة معروفة خارج الباقة. المجهول يبقى زره ظاهراً ورسالته «تعذّر فتح هذه الشاشة.».
   - `assistant_chat_panel.dart` / `assistant_answer_view.dart`: وسيط اختياري `canOpenScreen` (الافتراضي: يُعرض الزر).
   - `assets/i18n/en.json`: ثلاثة مفاتيح أُلحقت يدوياً في آخر الملف. المفتاح القديم «هذه الشاشة ليست متاحة لك.» لم يعد مستعملاً وتُرك (لا حذف).
5. **لقطة المعرّفات** `test/structural/assistant_kb_ids.snapshot.txt`: حُذف 7 معرّفات.

## البطاقات المحذوفة (7 مولَّدة) والمصحَّحة (3 يدوية)

| المعرّف | الإجراء | السبب |
|---|---|---|
| `screen.parties` | حُذفت | `withPicposPartyScreens` تستبدلها بـ`customers`/`suppliers` |
| `screen.hr` | حُذفت | `withPicposHr` تستبدلها بشاشات الموارد البشرية الثماني |
| `screen.distribution` | حُذفت | `withPicposRepDistribution` تستبدلها |
| `screen.cycleCounting` | حُذفت | في `picposRetired` (فهرس 42) |
| `screen.stockRequisitions` | حُذفت | في `picposRetired` (فهرس 38) |
| `screen.auditDashboard` | حُذفت | لا تذكرها أي قائمة باقة |
| `screen.syncConflicts` | حُذفت | لا تذكرها أي قائمة باقة |
| `screen.party_statement` | صُحّحت | `parties` ⇒ `customers` + مسار القائمة |
| `proc.add_party` | صُحّحت | نفسه |
| `proc.opening_balances` | صُحّحت | نفسه |

بطاقة `screen.customers` تحمل الآن السيناريو `S43` (كانت تحمله `screen.parties`).

## جدول الوصول بعد الإصلاح (79 مرجعاً مميَّزاً، من مخرجات الاختبار)

| الباقة | القابل للوصول |
|---|---|
| `unified` | **79/79** (قبل الإصلاح 79/86: 7 ميتة) |
| `commercial` | 43/79 |
| `supermarketPlus` | 45/79 |
| `supermarketPro` | 42/79 |
| `restaurant` / `cafe` | 34/79 |
| `supermarket` | 32/79 |
| `lite` | 29/79 |

(بطاقات الشاشات المعتمدة على الباقة بقيت كما هي بقرار س10؛ زرّها يُخفى في المضيف خارج الباقة. «القابل للوصول» = ضمن `ScreenRegistry.forProfile` لا ضمن القائمة الجانبية.)

## الأسئلة الذهبية

لا تغيير: لا سؤال في `packages/picpos_assistant/eval/golden_*.jsonl` يتوقع بطاقة محذوفة أو مرجعاً من الشاشات السبع (بحثتُ بالمعرّفات والأسماء). لم يُلمس المحرّك ولا المعجم.

## الاختبارات و mutation

- جديد `test/structural/assistant_screenrefs_reachable_test.dart` (6 اختبارات، يستعمل `ScreenRegistry` الفعلي): (أ) الأسماء صالحة؛ (ب) لا مرجع ضمن المستبدَل/المتقاعد (مسح المولِّد)؛ (ج) الميت في `unified` = 0؛ كاشف يلتقط 7 مراجع + اسماً مجهولاً؛ **تطابق مسح المولِّد النصي مع اتحاد `ScreenRegistry.forProfile` على كل الباقات**؛ ومعلومة وصول كل باقة.
- **فشل أولاً**: بـ`kb.json` الأصلي (من `HEAD`) فشل (ب) و(ج) و«الكاشف» (79/86 في `unified`، 7 ميتة) ثم نجح بعد الإصلاح.
- **mutation**: أعدتُ `screenRef: parties` إلى `proc.add_party` في `kb.json` ⇒ فشل (ب) و(ج) و«الكاشف»؛ أزلتُه (مطابقة بايتية مع النسخة المولَّدة).
- جديد `test/unit/assistant_screen_access_test.dart` (8): الرسائل الثلاث (خارج الباقة، تنقصه صلاحية، مجهول)، لا رفض عند السماح/تعذّر الحساب، وإخفاء الزر.
- `test/widget/assistant_shell_test.dart` (20 نجاح): «ضمن الباقة وتنقصه صلاحية» يظهر نصّ الصلاحية بالاسم العربي (بدّل اختبار «غير مسموحة» القديم)، و«خارج الباقة ⇒ لا زر ولا تنقّل»، و«مسموحة ⇒ تُفتح» (أُضيف `package:` للمساعد).
- عُدّل `test/unit/assistant_navigation_refs_test.dart`: العدد المثبَّت 86 ⇒ 79.

## نتائج التشغيل (بوابة `run_full_gate.ps1 -Target …`)

نجحت جميعها: `assistant_screenrefs_reachable_test` (6)، `assistant_kb_anchors_test` (15)، `assistant_eval_gate_test` (8)، `identity_scrub_guard_test` (1)، `test/structural` كاملاً (1140 نجاح، 7 تخطٍّ سابقة)، `assistant_shell_test` (20)، `assistant_screen_access_test` (8)، `assistant_navigation_refs_test` (4)، `assistant_panel_test` (16)، `assistant_wiring_test` (15)؛ `dart test` في `packages/picpos_assistant` (146)؛ `eval_runner` **PASS** (unknown 43/43، out-of-scope 20/20، permission 22/22، leaks 0). `dart analyze lib` و`dart analyze test`: 0 أخطاء (4 و336 info سابقة). `verify_delivery.ps1` بلا `-Fix` بعد تحويل ملفاتي إلى LF: **FAIL=0 WARN=0**. (أُعيدت بعد التحويل: anchors، reachable، shell، access، eval_gate ⇒ نجاح.)

## عيوب لوحظت (للسجل؛ لم أصلحها)

- `dart test` داخل `packages/picpos_assistant` يولّد `pubspec.lock` غير متتبَّع (حذفتُه؛ يخالف قاعدة `verify_delivery`).
- `assistant_shell_host.dart:100` تحذير `prefer_null_aware_operators` سابق.
- المفتاح `«هذه الشاشة ليست متاحة لك.»` في `en.json` صار بلا استعمال.
- جدول `ScreenId.cycleCounting`/`fieldAudit` باسمين لفهرس واحد (42) يتطلب مقارنة بالفهرس في أي فحص نطاق (طُبّق في المولِّد).
