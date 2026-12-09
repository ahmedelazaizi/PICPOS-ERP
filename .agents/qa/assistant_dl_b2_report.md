# تقرير دفعة ب2 + ج1: الزر يفتح كشف حساب العميل/المورد بالفترة والطرف

> الشجرة: `D:\PICPOS-lanes\dl-b2` (فرع `lane/dl-b2` من `cfc8df88`). لا commit ولا push. لم أفتح `D:\qa\asst_heldout`. لم أمسّ الحزمة ولا `server` ولا `mobile` ولا Drift ولا `pubspec.yaml` ولا شاشات `lib/presentation/screens/**` ولا أي ملف في FROZEN_KEEP. لم أُنهِ أي عملية.

## 1. ما غُيّر وأين

| الملف | التغيير |
|---|---|
| `lib/presentation/providers/screen_prefill.dart` (جديد) | `ScreenPrefill {range?, asOf?, partyQuery?, partyKind?, accountQuery?, productQuery?, tab?, source:'assistant'}` + `ScreenPrefill.fromAction(AssistantAction)` (نص الطرف **الخام**؛ `asOf` لا يصير مدى). |
| `lib/presentation/providers/pending_picpos_report.dart` | `PicposReportRequest.prefill` و`request({…, prefill})` اختياريان؛ بلاهما السلوك كما كان (اختبار `pending_picpos_report_test` القائم أخضر بلا تعديل). |
| `lib/presentation/reports_picpos/screens/reports_picpos_data.dart` | `PicposReportEntry.actionWith` (اختيارية) + `open(ScreenPrefill?)`: تعبئة وُجدت و`actionWith` موجودة ⇒ `actionWith`، وإلا `action()` كما اليوم. |
| `…/reports_picpos_screen.dart` | سطر واحد في `_consumePending`: `entry.action()` ⇒ `entry.open(req.prefill)` (+ استيراد). |
| `…/reports_picpos_catalog_sales_inventory.dart` | مدخلا `cust_statement` و`sup_statement` يحملان `actionWith`؛ البناء عبر دالتين صغيرتين `_customerStatement`/`_supplierStatement` ليبقى عدد مواضع بناء `PartyStatementPicposScreen(` في الملف 2 كما يشترط `party_statement_picpos_wiring_test` (لم أعدّل ذلك الاختبار). |
| `lib/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart` | `prefill` اختياري؛ المدى من `prefill.range` (بداية اليوم ← 23:59:59)؛ في `_loadShell` مطابقة نص الطرف على القائمة المحصورة بنطاق الفروع (عبر `watchAllPartiesForBranches(scope)` القائمة)؛ `_pickParty({initialQuery})`. **نقلتُ `_PartyPickerDialog` كما هو إلى ملف part جديد** (الملف كان 33321 بايتاً بسقف 33411 فلا مجال للنمو؛ صار أصغر من السقف، لم يُرفع أي سقف). |
| `…/screens/party_statement_party_picker_picpos.dart` (جديد، part) | `_PartyPickerDialog` نفسه + `initialQuery` اختياري (يملأ الحقل ويُفعّل التطبيع **لهذا الحوار فقط**)؛ أضفتُ مفاتيح اختبار (`party_picker_search`, `party_picker_row_<id>`). بلا `initialQuery` البحث حرفاً بحرف كما كان. |
| `…/party_statement_picpos/party_assistant_match.dart` (جديد) | `assistantPartyMatches` تستعمل `ArabicUtils.normalize` القائمة (`lib/core/utils/arabic_utils.dart`: التشكيل، أ/إ/آ⇒ا، ة⇒ه، ى⇒ي) + خفض الحالة + طيّ المسافات؛ مطابقة العبارة أو كل كلماتها في الاسم، أو الكود، أو الهاتف. لم أكتب أداة تطبيع جديدة. |
| `lib/presentation/assistant_picpos/assistant_state.dart` | السياق للمحرك: `now: DateTime.now()` و`availableScreenRefs` = أسماء `ScreenId` لفهارس `userAllowedScreensProvider` (`assistantScreenRefsFor`). الحساب بسباق مؤقّت صفريّ: غير جاهز ⇒ `null` (بلا قيد، وحارس الفتح يحكم عند النقر)، لأن الانتظار الكامل علّق اختبارات اللوحة القائمة (لا يوجد DB في اختباراتها). |
| `…/assistant_action_support.dart` (جديد) | دوال خالصة: `assistantActionChips` (رقائق الفترة/الطرف/الحساب/الصنف)، `assistantPeriodText` (تواريخ صريحة دائماً)، `assistantIgnoredNote` (`action.ignored`)، `assistantHasUnconditional`، `assistantActionBlockMessage`، `assistantOpenedNotice`. |
| `…/assistant_answer_view.dart` | `onOpenAction`/`actionBlockMessage` اختياريان. حين يوجد `answer.action`: رقائق (نمط رقائق «المصدر») فوق الزر، والزر بنص `action.label` (المفتاح نفسه `assistant_open_screen_btn`)، وسطر «فُهم ولم يُطبَّق…» للمُهمَل، ولا زرّ مع سبب ظاهر (`assistant_action_blocked`) إن نقصت صلاحية المدخل. بلا `action` المسار القديم بلا تعديل. |
| `…/assistant_chat_panel.dart` | تمرير الوسيطين فقط. |
| `…/assistant_shell_host.dart` | `_openAction`: نوع (ب) (`reportId` غير فارغ) ⇒ فحص صلاحية المدخل ⇒ `_guardedOpen` (نفس حراسة الباقة/الصلاحية القديمة، استُخرجت من `_openScreen` بلا تغيير منطقي) ⇒ **تنقّل ثم** `pendingPicposReport.request(…prefill)` ⇒ إشعار «فُتح كشف حساب العميل · الفترة: … · العميل: …». غير ذلك ⇒ `_openScreen` كما كان. |
| `…/assistant_screen_access.dart` | صياغة الرفض بالصلاحية صارت «تحتاج صلاحية «…» — يمنحها مدير النظام.» (كانت «… من مدير النظام.») ليتّحد النص مع نص منع الإجراء؛ عُدّل اختباران قائمان يفحصان النص (`assistant_screen_access_test`, `assistant_shell_test`). رسالة «ليست ضمن باقتك الحالية» كانت قائمة أصلاً ومنفصلة عن الصلاحية. |
| `assets/i18n/en.json` | 9 مفاتيح جديدة يدوياً في آخر الملف (JSON سليم). المفتاحان القديمان للرفض بقيا (غير مستعملين الآن). |
| `assistant_providers.dart` و`assistant_kb_engine.dart` | لم يلزم تعديل: السياق يُبنى في `assistant_state.dart` والمحرك يمرّره كما هو. |

## 2. السلوك لكل حالة (الشاشة)

| الحالة | النتيجة (مُختبَرة في `party_statement_prefill_test`) |
|---|---|
| بلا prefill | لا حوار، لا استعلام، المدى الافتراضي، «اختر عميل لعرض كشف حسابه» — كما كانت. |
| مدى + مطابق واحد | يُختار الطرف فوراً، العنوان «عميل نقدي · 2026/10/01 — 2026/12/09»، و`getPartyStatement` يُستدعى بـ`2026-10-01` و`2026-12-09 23:59:59`. |
| أكثر من مطابق («أحمد») | المنتقي مفتوح والحقل «أحمد» والصفوف المطابقة فقط، **لا اختيار تلقائي**؛ باختيار المستخدم يظهر كشفه بالمدى المطلوب. |
| بلا مطابق | المنتقي مفتوح بالنص و«لا عميل يطابق البحث»، لا رسالة من المساعد؛ الإلغاء يُبقي الشاشة تطلب اختيار طرف. |
| كشف المورد | يبحث في الموردين فقط (نص عميل لا يجد مورداً). |
| نطاق الفروع | يُمرَّر نطاق `branchScopeProvider` للمستودع (`{7}` في الاختبار) فالبحث داخل القائمة المحصورة أصلاً. |
| منتقي المستخدم (بلا prefill) | بلا تطبيع: «احمد» لا تجد «أحمد» (اختبار حارس)، و«أحمد» تجده. |

**التطبيع:** «احمد» ⇒ «أحمد محمد»، «مؤسسه» ⇒ «مؤسسة»، «إبراهيم/ابراهيم»، «مصطفى/مصطفي»، التشكيل، ترتيب الكلمات، «عميل نقدي». لا يطبّع التطويل ولا الأرقام الهندية (الأداة القائمة لا تفعل).

## 3. قرار الصلاحية

الدراسة §3.5.2 تشترط صلاحية المدخل **بلا موافقة مدير**. `userHasUnconditionalPermission` دالة قاعدة بيانات (`lib/data/database/**`) فلا تُستورد من الواجهة؛ فاستعملتُ مقابلها في الواجهة بالنص نفسه الذي يفحصه `ensurePermission` قبل سؤال المسؤول: `!PermissionCodes.isConditionalIn(perms, code) && hasPermissionWithAdminBypass(perms, code)` على `action.requiresPermission` (`customers_view` للعميل، `reports_suppliers` للمورد؛ مدخل `cust_statement` نفسه بلا صلاحية في الكتالوج كما نبّهت الدراسة فاعتُمدت صلاحية البطاقة الأضيق). الفحص مرتان: عند العرض (لا زر + نص «تحتاج صلاحية «…» — يمنحها مدير النظام.») وعند النقر (بقراءة طازجة). المشروط (`cond:`) ⇒ ممنوع. لا رموز جديدة.

## 4. ترتيب «تنقّل ثم طلب»

نص المهمة ذكر الأمرين؛ اتّبعتُ العنوان وتعليل `_openReport` (`app_shell.dart:508-526`): التنقّل أولاً ثم `request(...)`. مُختبَر بتسجيل أحداث `['nav:<reports>', 'request']`.

## 5. الاختبارات (كلها شُغّلت)

| الملف | الجديد |
|---|---|
| `test/widget/party_statement_prefill_test.dart` | 10: بلا prefill (2)، مطابق/متعدد/بلا/تطبيع ×2/نطاق/مورد ×2. |
| `test/widget/assistant_action_button_test.dart` | 10: نص الزر من `action.label`، الرقائق، بلا onOpenAction، **بلا action المظهر القديم**، منع بسبب صلاحية، خارج الباقة، المُهمَل، ونسبة خط 1.3 × (فاتح/داكن) × (RTL/LTR). |
| `test/widget/assistant_action_host_test.dart` | 5 عبر `AppShell` + المحرك الحقيقي وكاش `kb.json`: السياق (`now`, `availableScreenRefs`)، الزر والرقائق والنقر (تنقّل ثم طلب + محتوى `prefill` + نص الإشعار)، صلاحية مشروطة ⇒ لا زر ولا طلب، وجهة خارج المسموح ⇒ لا إجراء، نسبة 1.3 وRTL. |
| `test/widget/reports_picpos_consume_prefill_test.dart` | 4 على `ReportsPicposScreen` الحقيقية: `_consumePending` يمرّر prefill (قبل البناء/والشاشة معروضة/مورد) وبلا prefill يفتح كما كان. |
| `test/unit/assistant_action_support_test.dart` | 24: رقائق، صلاحية، إشعار، `ScreenPrefill.fromAction`، مطابقة التطبيع، `request`/`open`. |

القائمة المحكومة بالمهمة: `run_full_gate.ps1 -Target` لكل ملف جديد/معدّل ولكل اختبار قائم يمسّ الملفات (40 ملفاً في الحلقة + ملف `reports_picpos_consume_prefill_test` + إعادة `party_statement_picpos_wiring_test`: `test/static` ثلاثة، `test/unit/*assistant*|party_statement*|pending_picpos_report|nav_search_reports|reports_hub*|report_filter_region_guard|statement_column_preference`، و`test/widget/assistant_*|party_statement_*|picpos_*reports*|reports_*|report_*|rep_reports*|p4f_party_duplicates*|task_12*|screens_*contrast*`) ⇒ **كلها exit=0** بعد معالجة اختبار واحد فشل (`party_statement_picpos_wiring_test` عدّ مواضع البناء 4 لا 2 ⇒ أعدتُ هيكلة الكتالوج فعاد أخضر بلا تعديل الاختبار). سجل الحلقة: `D:\qa\logs\dl_b2_gate_loop.txt`. ثم `-Target test/structural` كاملاً بعد آخر تعديل: 1149 ناجحاً و7 متخطاة (سابقة، كما في ب1). وإعادة تشغيل أخيرة مجمّعة (29 ملفاً: assistant_* و party_statement_* و reports_* و test/static) ⇒ **436 ناجحاً**.
`dart analyze lib` و`dart analyze test`: **0 أخطاء** (344 info/warnings سابقة؛ لا واحد منها في ملفاتي). `verify_delivery.ps1` بلا `-Fix`: `FAIL=0 WARN=0` (حوّلتُ ملفاتي المعدّلة من CRLF إلى LF يدوياً بعد أن اشتكى؛ الملفات الجديدة LF).

## 6. Mutation (`D:\qa\coord\dl_b2_mutate.ps1`، الناتج `dl_b2_mutation.txt`)

كل طفرة طُبّقت على الملف، شُغّل اختبار الملف المعني، ثم أُعيد الملف بنسخته البايتية وطابق SHA-256 (`restored=True` للـ12):

| الطفرة | النتيجة |
|---|---|
| تمرير prefill في المضيف (`prefill: null`) | KILLED |
| `_consumePending` يُسقط prefill (`open(null)`) | KILLED (3 اختبارات) |
| مطابق واحد لا يُختار | KILLED (4) |
| اختيار تلقائي مع التعدّد (`hits.isNotEmpty`) | KILLED (1) |
| المدى المطلوب يُتجاهل | KILLED (4) |
| إزالة شرط الصلاحية غير المشروطة | KILLED في اختبار الوحدة (2) وفي اختبار المضيف (1) |
| تعطيل التطبيع | KILLED في اختبار الشاشة (3) وفي الوحدة (2) |
| الزر لا يحمل `action.label` | KILLED |
| السياق بلا `availableScreenRefs` | KILLED |
| منتقي المستخدم يُطبِّع | KILLED |

SHA-256 الملفات الأصلية للطفرات الرئيسة: المضيف `84CE2EE9…`، `reports_picpos_screen` `636F3DEA…`، شاشة الكشف `0D16AE0D…`، دعم الإجراء `2228C2C5…`، المطابقة `43EABFDF…`، عرض الجواب `F9B882DA…`، الحالة `79DB2993…`، المنتقي `C34CFF2B…` (الكاملة في الناتج).

## 7. ما لم يتحقق / ملاحظات

- **الفحص البصري غير منفَّذ** (لم يُشغَّل التطبيق): الرقائق والزر والمنتقي مُختبَرة بـwidget tests فقط (RTL، 1.3، فاتح/داكن)، لا بعين.
- لم أشغّل `flutter test test` الكامل للمشروع، ولا `dart format`.
- `userAllowedScreensProvider` في السؤال الأول: إن لم يكن محمَّلاً بعد يُرسَل `availableScreenRefs = null` (بلا قيد) ويحكم حارس الفتح؛ ممارسياً الهيكل يحمّله للتنقّل أصلاً.
- نص الزر هو `action.label` كما يصل من المحرك (فيه الفترة: «افتح كشف حساب العميل: 1/10/2026 — 9/12/2026»)؛ والرقائق تكرّر الفترة بالتواريخ الصريحة عمداً.
- بلا فترة مستخرجة يُفتح الكشف على افتراضه (أول الشهر ← اليوم) بلا رقاقة فترة.
- الحزمة `picpos_assistant`: لم أجد حاجة لتغيير.
- لم يُلمس `flutter_serial` سوى للتشغيل؛ نُسخت `sqlite3.dll` للقراءة فقط من `D:\PICPOS-ERP\build\native_assets\windows\` إلى `build\native_assets\windows\` وإلى `build\windows\x64\plugins\sqlcipher_flutter_libs\Release\` (مجلد `build` غير متتبَّع)، وأُنشئ `.dart_tool` بـ`flutter pub get --offline` (غير متتبَّع).
- ملفات لم أُنشئها ولم أمسّها: لا تغييرات غريبة وُجدت على الملفات التي عدّلتها (الشجرة كانت نظيفة عند `cfc8df88`).
