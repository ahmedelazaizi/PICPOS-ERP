# تقرير د-1: المساعد الذكي — قاعدة المعرفة والمولِّد (المرحلة 1 «إرشاد فقط»)

المنفِّذ: Avalon. لا commit ولا push. لا Drift ولا مخطط ولا `*.g.dart` ولا `build_runner` ولا `lib/presentation/**` ولا رموز صلاحية. لا قراءة لأي بيانات شركة أو قاعدة بيانات.

## 1. ما أُنجز

### نقطة توقف 1 — الحزمة والنموذج والمحمِّل
- `packages/picpos_assistant/` (Dart خالص، بلا أي اعتمادية تشغيل، `lib/` بلا `dart:io`/Flutter/Drift): `KbCard`، `KbAnchor`، `KbKind` (8 أنواع)، `KbRisk`، `KbSource` (`kb_card.dart`)؛ `KbIndex` و`encodeKb` و`kbContentHash` و`kbSchemaVersion = 1` (`kb_index.dart`)؛ SHA-256 نقي (`sha256.dart`) بدل اعتمادية `crypto`.
- `KbIndex` يرفض: معرّفاً مكرراً، `screenRef` بلا بطاقة شاشة، `requiresPermission` بلا بطاقة `perm.<code>`، حقلاً ناقصاً أو مجهولاً، بطاقة بلا مرسى، إصداراً/عدّاداً/بصمة خاطئة.
- fail-first: الاختبارات الثلاثة كُتبت قبل الكود وفشلت عند التحميل، ثم نجحت.
- `dart analyze` داخل الحزمة: No issues. `dart test`: **+35 كلها نجحت** (عبر `flutter_serial.ps1`).
- ملاحظة: خففتُ نمط المعرّف إلى `^[a-z][A-Za-z0-9_.]*$` ليقبل `screen.fiscalYear`.

### نقطة توقف 2 — المولِّد `tool/gen_assistant_kb.dart`
مصادر مغطاة (كلها استخراج نصي من الكود أو من السجلات النقية، بلا تخمين؛ كل جزء من قوالب الرسائل يُفحص حرفياً في مصدره وإلا يفشل التوليد):

| النوع | العدد | المصدر |
|---|---|---|
| شاشة | 86 | `app_main_screen_catalog.dart` (الاسم والمعرّف، وتسميات الـgetter المشتركة من `screen_id.dart`) + رقم من `app_screen.dart` + الصلاحية من `screenPermissionMap` وخرائطها المضمَّنة |
| صلاحية | 279 | السجل المركزي (الاسمان، الفئة، رقم المصفوفة أو المقترح، الحرجة) |
| غرض حساب | 58 | `kAccountPurposeRegistry` + الأسماء العربية من `account_mapping_purposes.dart` (44 اسماً؛ 14 غرضاً بلا اسم عربي يُعرض بمفتاحه) |
| رسالة | 13 | 5 من `friendly_error.dart` (مع شروط اختيارها المستخرجة) + 8 قوالب رفض بلا قيم (قيد غير متوازن مع جزأي التصنيف الحرفيين، تسلسل إقفال/فتح الفترة والسنة، رفض إعادة الفتح بلا صلاحية) |
| حالة | 10 | حالات مستند التحويل المخزني + موضعها في الشريط الخماسي |
| يدوية | 8 | انظر 2 |

الإجمالي **454** بطاقة (446 مولَّدة + 8 يدوية)، `kb.json` ≈ 327 KB.

**غير مغطى (وسببه)** — مثبت أيضاً في `assets/assistant/kb_coverage.md`:
- مسار الشاشة ومجموعة القائمة: التركيب ديناميكي موزَّع؛ لا استخراج نصي آمن.
- من يملك الصلاحية افتراضياً بحسب الدور (`RoleGrantMatrix`): ثوابت `Perm` وتوسعات وملف v201 داخل `lib/`؛ تُرك الحقل فارغاً ولم يُخترع.
- رسائل `en.json` الآلاف وربطها بالشاشة (`catalog_ar.json`): تصنيف «رسالة منع» بلا تخمين غير ممكن الآن.
- بنود كتالوج التقارير، حالات الفوترة الإلكترونية، مسارات التشغيل الأول، سلّم الضريبة، رسائل DAO الأخرى: لا تعريف مركزي آمن الاستخراج.
- الشاشة `dashboard` تسميتها في الكتالوج «Dashboard» بالإنجليزية (ملاحظة مسجَّلة في التغطية، لم أصلحها).

### نقطة توقف 3 — البطاقات اليدوية (8) في `packages/picpos_assistant/cards/`
`proc.close_month` (S01/S03)، `proc.reopen_period` (S04)، `concept.close_sequence_rule` (S03)، `concept.cost_hidden_from_cashier` (S28/S29)، `concept.tax_inclusive_prices` (S23)، `concept.minor_unit_balance` (S09/S10)، `limit.phase1_guidance_only` (S19/S59/S60)، `limit.no_legal_advice` (S27). لكل بطاقة 1–5 مراسٍ حقيقية؛ كل جملة مبنية على قراءة الكود (الأدلة: `fiscal_year_screen*.dart`، `accounting_fiscal_dao.dart:395-450`، `products_table_picpos.dart`، `settings_picpos_tiles.dart`، `financial_utils.dart`، `accounting_dao_writes.dart`، `app_constants.dart`). لم أكتب جملة بلا دليل؛ من لم أجد دليله (مثل خطوات «ابحث عن سطر مقرَّب» من وثيقة التصميم) حذفتُه.

### نقطة توقف 4 — `test/structural/assistant_kb_anchors_test.dart` (15 اختباراً) + `assistant_kb_ids.snapshot.txt` (454 معرّفاً)
- كل مرساة لكل بطاقة (مولَّدة ويدوية): الملف موجود والرمز/النص موجودان.
- `kb.json` و`kb_coverage.md` المُلتزَمان = إعادة التوليد (يفشل عند أي فرق) + LF فقط.
- المعرّفات فريدة ومرتبة؛ اللقطة: الحذف/إعادة التسمية تفشل، والإضافة تتطلب إلحاقها باللقطة.
- كل «تسمية» بين « » في بطاقة يدوية مفتاح في `en.json` أو نص بطاقة مولَّدة (يحرس التسميات الحرفية).
- لا اسم نموذج/أداة/فريق في البطاقات والتقارير؛ الحزمة بلا Flutter/Drift/`dart:io` ولا اعتماد تشغيل؛ لا حقل يحمل بيانات شركة؛ المراسي لا تشير لقواعد بيانات أو سجلات؛ الأصل مسجَّل مرة واحدة في `pubspec.yaml`.
- **fail-first:** أول تشغيل فشل في اختبار اللقطة وحده (الملف غير موجود)، ثم نجح بعد إنشائها.
- **mutation (أ):** غيّرتُ مرساة `proc.close_month` إلى `fiscalPeriodCloseGONE` وأعدتُ التوليد ⇒ فشل اختبار المراسي برسالة `proc.close_month: symbol "fiscalPeriodCloseGONE" not in lib/core/permissions/fiscal_permission_codes.dart`.
- **mutation (ب):** عدّلتُ `"count"` في `kb.json` يدوياً ⇒ فشل التحميل `KbFormatException: count 455 != 454 cards` (الحارس الأول يمنع الوصول لمقارنة التوليد). استُرجع الملفان بإعادة التوليد، و`--check` رجع 0 والاختبار أخضر (SHA-256 للأصل الحالي `3BA77520…` قبل تعديل المولِّد الأخير؛ لم ألتقط SHA قبل الطفرة لأن دالة `H` تعارضت مع `Get-History`، فالاسترجاع مثبت بمطابقة إعادة التوليد الحتمية لا بـSHA مسبق).

### نقطة توقف 5 — الأصل
- `assets/assistant/kb.json` مسجَّل بسطر واحد في `pubspec.yaml` (خ-6)؛ تبعية مسار `picpos_assistant` للجذر فقط.
- `pubspec.lock`: **+7 أسطر** (مقطع `picpos_assistant` فقط) عبر `flutter pub get`.
- الحارس `file_size_ratchet` يقيس `lib/**/*.dart` فقط ⇒ `kb.json` خارج القياس؛ لم أمسّ `file_size_baseline.txt` ولا أي سقف. ملفات الحزمة والمولِّد الجديدة غير داخلة في `lib/`.
- `.github/workflows/ci.yml`: سطران في مصفوفة `packages_and_mobile` (`dir: packages/picpos_assistant` / `tool: dart`) على نمط `picpos_api_client`؛ خطوات `pub get`/`analyze`/`test` عامة فتغطي الحزمة.
- الحزمة تحمل `pubspec.lock` خاصاً بها (نمط `picpos_api_client` الملتزم).

### نقطة توقف 6 — ربط السيناريوهات (§1) بالبطاقات
التفصيل الكامل لكل S01..S60 في `assets/assistant/kb_coverage.md` (مولَّد). الخلاصة:
- **مغطاة ببطاقات مولَّدة + يدوية الآن:** S01–S04 (إقفال/فتح/رسائل)، S09–S10 (وحدة صغرى)، S23، S28–S29، S27، وحدود S19/S59/S60.
- **مغطاة ببطاقات مولَّدة فقط (تحتاج يدوية في د-2):** S11–S12 (أغراض الحسابات وشاشة الربط)، S17 (شاشات التقارير المحاسبية)، S25–S26 (شاشة الفوترة)، S37–S39 (حالات التحويل)، S43–S47 و S49 (تنقل شاشات).
- **لا بطاقة بعد (د-2):** S05–S08، S13–S16، S18 (جزئي)، S20–S22، S24، S30–S36، S40–S42، S48، S50–S58.
- بطاقة S06 «الإقفال المرن غير مبني» لم تُكتب: لا مرسى كودي يمكن فحصه لغياب ميزة؛ تُكتب في د-2 بمرسى على وثيقة التصميم مع تنبيه.

## 2. التحقق (ما شُغِّل فعلاً)
- `dart analyze` الحزمة: No issues. `dart test` الحزمة: +35 نجح.
- `dart analyze lib`: 0 أخطاء (3 info سابقة). `dart analyze test`: 0 أخطاء (336 info سابقة). `dart analyze tool/gen_assistant_kb.dart`: 8 info (prefer_const) فقط.
- `run_full_gate.ps1 -Target test/structural/assistant_kb_anchors_test.dart`: نجح (+15).
- `run_full_gate.ps1 -Target test/structural`: **أول تشغيل فشل في اختبارين** سببهما واحد: المولِّد حمل 8 رموز صلاحية كنص حرفي (`permission_literal_guard_test`)؛ استبدلتُها بثوابت `Perm.*` وحذفتُ حقلاً غير مستعمل، ثم أعدتُ التوليد والتشغيل: **+1129 ~6 All other tests passed** (exit 0).
- لم أشغّل `test/` كاملاً (بتعليمات القائد).

## 3. نقاط للقائد
- `kb.json` ملف توليد: لا يُعدَّل يدوياً؛ الإصلاح `dart run tool/gen_assistant_kb.dart`.
- الصلاحيات الثلاث المقترحة تُسجَّل ولا تُضاف: `assistant_access` (استخدام المساعد الذكي: مدير النظام، مدير فرع، مدير مالي، محاسب، محاسب متقدم)، `assistant_manage` (إدارة المساعد الذكي: مدير النظام)، `assistant_log_view` (عرض سجل المساعد: مدير النظام)؛ مواضعها المقترحة M01 / «المساعد الذكي» (§4.4 من التصميم). لم يُلمس `lib/core/permissions/**` ولا `packages/picpos_permissions/**`.
- بطاقات الإقفال والضريبة والمطابقة عالية المخاطرة (`risk=high`) تنتظر توقيع محاسب (م-5) قبل نشرها للعملاء.
- ملف `.dart_tool` تحت الحزمة مُتجاهَل بالـgit.
