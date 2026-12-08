# تقرير تنظيف أسماء النماذج والأدوات من الوثائق المتتبَّعة

الفرع `lane/id-scrub` من `d3f0dcc7`. لا commit ولا push. لا تغيير لسلوك أي كود: تعليقات `.dart` فقط. (الأسماء الممنوعة لا تُكتب هنا؛ يُرمَز لها بحرفها الأول: F وO وS وC وA وN وL وG وZ.)

## 1) الجرد قبل (إعادة قياس بسكربت يطبع ملفاً وسطراً وسياقاً، case-sensitive وبحدود كلمات)

**92 سطراً في 29 ملفاً** (يطابق القياس المعطى؛ و `.md` 85 و`.dart` 6 و`.diff` 1). أثبت الحارس الجديد العدد نفسه على شجرة `d3f0dcc7` المستخرجة: «92 occurrences in 29 files». أعداد الظهورات (قد تتعدد في السطر) وأرقام الأسطر الأصلية:

| الملف | الظهورات | الحرف الأول × العدد | الأسطر |
|---|---|---|---|
| `.agents/qa/defects_register.md` | 2 | F×1 L×1 | 814, 965 |
| `.agents/qa/e2e_visual_and_devices_plan.md` | 11 | L×3 O×8 | 248, 249, 250, 251, 252, 253, 254, 255, 258 |
| `.agents/qa/free_workers_routine.md` | 1 | N×1 | 1 |
| `.agents/qa/phone_apps_rc1_requirements.md` | 1 | L×1 | 3 |
| `.agents/qa/rc1_gate_status.md` | 2 | O×2 | 12, 269 |
| `.agents/qa/rc1_gate_status_verified.md` | 1 | O×1 | 431 |
| `.agents/qa/real_db_upgrade_runbook.md` | 1 | O×1 | 3 |
| `.agents/qa/sale_scaling_analysis.md` | 1 | O×1 | 422 |
| `.agents/qa/sales_order_reservation_fix_report.md` | 1 | F×1 | 5 |
| `.agents/qa/schema_201_spec.md` | 5 | F×5 | 36, 82, 174, 314, 650 |
| `.agents/qa/schema_201_spec_changelog.md` | 1 | F×1 | 3 |
| `.agents/qa/schema_201_spec_v2.md` | 1 | F×1 | 259 |
| `.agents/qa/schema_201_spec_v2_changelog.md` | 40 | F×40 | 3, 7, 11, 18, 28, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 67, 69, 71, 72, 73, 79 |
| `.agents/qa/trial_gaps_correction_report.md` | 1 | O×1 | 3 |
| `docs/handoff/HANDOFF-PICPOS-DESIGN.md` | 1 | C×1 | 8 |
| `docs/handoff/HANDOFF-POS-DARK-QUICK-SALE.md` | 1 | C×1 | 134 |
| `docs/integration/NEXT-SESSION-PROMPT.md` | 7 | A×1 G×1 L×4 Z×1 | 3, 13, 25 |
| `docs/plans/2026-10-18-tables-reservations-permissions-plan.md` | 1 | S×1 | 5 |
| `docs/plans/2026-10-23-warehouse-app-plan.md` | 1 | S×1 | 25 |
| `docs/superpowers/plans/2026-08-01-permissions-enforcement.md` | 16 | C×8 O×8 | 254, 460, 589, 751, 850, 944, 1018, 1226 |
| `docs/superpowers/plans/2026-08-01-shift-per-cashier.md` | 6 | C×3 O×3 | 225, 357, 462 |
| `docs/superpowers/specs/2026-08-22-bookings-ui-design.md` | 1 | C×1 | 6 |
| `lib/presentation/invoice_form_picpos/picpos_invoice_form.dart` | 1 | C×1 | 4 |
| `lib/presentation/picpos_shell/picpos_dialog.dart` | 1 | C×1 | 3 |
| `lib/services/api/data/api_sales_order_status.dart` | 1 | F×1 | 1 |
| `patches-for-uralcash/product-category-autocomplete-fix.diff` | 2 | C×1 O×1 | 33 |
| `test/integration/sales_order_status_host_test.dart` | 1 | F×1 | 1 |
| `test/unit/backup_review_fixes_test.dart` | 1 | O×1 | 1 |
| `test/unit/ledger_fast_sum_guards_test.dart` | 1 | O×1 | 1 |

وملف واحد باسمه كلمة: `.agents/qa/fable_review_and_decisions.md` (محتواه لا يحوي أي اسم ممنوع بحسب القياس؛ لم يحتج تنظيفاً داخلياً).

## 2) السياسة وما استُبدل
- «مراجعة <اسم>» و«<اسم> §…» ⇒ «مراجعة خارجية» (و«مراجعة خارجية §…»)؛ «تقرير/توصية/مسودة <اسم>» ⇒ «… المراجِع الخارجي»؛ «(خطة <اسم>)» ⇒ «(خطة المراجِع الخارجي)»؛ «reviewed by <اسم>» ⇒ «reviewed by an external reviewer».
- نموذج بوصفه منفِّذاً/عاملاً ⇒ «Avalon» (جدول خطة e2e، متطلبات الهاتف، روتين العمّال، متابعة بعد المنفِّذ في سجل العيوب، تكليفات NEXT-SESSION-PROMPT، «المنفّذ (Avalon)» في خطتَي docs/plans). في جدول خطة e2e صار المراجِع «المراجِع الخارجي».
- أداة التصميم ⇒ «أداة التصميم الخارجية» (3 وثائق + تعليق `picpos_invoice_form.dart`)؛ وفي `picpos_dialog.dart` كُتب «تصميمٌ خارجي» اختصاراً لأن الصيغة الأطول رفعت حجم الملف فوق سقف `file_size_baseline.txt` (32905 بايت) وكسرت `file_size_ratchet_test`؛ لم يُعدَّل أي سقف.
- اسم بيئة العمل (Z) في `NEXT-SESSION-PROMPT.md` كان جزءاً من مسار `AppData\Roaming\…\harness\…` فكُتب `<بيئة العمل>` في موضعه (المسار صار نمطاً لا مساراً حرفياً).
- أسطر `Co-Authored-By` حُذفت وحدها: 11 سطراً في خطتَي `docs/superpowers/plans` (قوالب رسائل commit)، وسطر واحد في `patches-for-uralcash/product-category-autocomplete-fix.diff` (السطر 33؛ لم يُمَس غيره، فبقي الـpatch بنيته نفسها: الرأس ثم `---` ثم التغييرات).
- تعليقات `.dart`: السطر النصي للتعليق فقط في 6 ملفات؛ لا كود.

## 3) ما بقي بقرار
- لا شيء بحسب الأنماط الحارسة (الحارس يمر).
- **خارج النمط عمداً (أحرف صغيرة/معرّفات):** `claude` بحروف صغيرة في أسماء فروع ومسارات `.claude/worktrees` في `docs/handoff/*` (65 ملفاً تقريباً)، واسم ملف أداة محلية في `D:\qa` يبدأ بـl في وثائق `docs/integration` و`docs/plans`، وسطران في `HANDOFF-POS-DARK-QUICK-SALE.md` يذكران اسم أداة MCP ورابط نطاق المزوّد. هذه معرّفات حقيقية (فروع/مسارات/ملفات) ولا يطابقها القياس case-sensitive؛ لم أغيّرها لأن تغييرها يكسر مرجعاً فعلياً. أوصي بقرار مالك إن أُريد تنظيفها.
- «Sol» (اسم فريق منفِّذ آخر) يرد في 7 ملفات نصية؛ ليس ضمن قائمة المهمة فلم يُمَس. أوصي بإضافته إلى قرار لاحق.
- لم أجد أيّاً من الأسماء C وH وO وG (بصيغة GPT-n) في سياق تقنية مشروعة غير ذكائية؛ لا شيء استُثني.

## 4) إعادة التسمية
`git mv .agents/qa/fable_review_and_decisions.md .agents/qa/external_review_and_decisions.md`. بحث case-insensitive عن الاسم القديم في كل الملفات المتتبَّعة: إشارة واحدة فقط، في `.agents/qa/schema_202_generation_report.md:37`، حُدِّثت إلى الاسم الجديد. بعدها لا يظهر جذر الاسم القديم في أي ملف متتبَّع خارج الحارس.

## 5) الحارس `test/structural/identity_scrub_guard_test.dart`
يمسح `.md` و`.dart` و`.txt` و`.diff` تحت جذر المشروع دون git، متخطياً `.git` و`build` و`.dart_tool` و`node_modules` وغيرها من مجلدات غير متتبَّعة، و`*.g.dart` و`assets/i18n/` ونفسه. الأنماط: الأسماء المذكورة case-sensitive بحدود كلمات و`GPT-\d`. قائمة الاستثناءات الصريحة `_allowedFiles` **فارغة** (لا حاجة). قبل: «92 occurrences in 29 files» (على استخراج `d3f0dcc7` بمنطق الحارس نفسه). بعد: يمر.
**mutation:** إعادة اسم واحد في `test/unit/ledger_fast_sum_guards_test.dart`: SHA-256 قبل `A31F9445…938417C` ، أثناء `48005A95…49163A`، بعد الاسترجاع `A31F9445…938417C` (مطابق). فشل الحارس: «1 occurrences in 1 files» عند `ledger_fast_sum_guards_test.dart:1`، exit=1.

## 6) الأوامر ونتائجها
- `flutter pub get` (عبر flutter_serial): exit 0. نُسخ `sqlite3.dll` من `build` شجرة المشروع الأصل (قراءة فقط منه) إلى `build` هذه الشجرة لأن البوابة تشترطه، وشُغّل `flutter test` مرة لتهيئة الـhook.
- `run_full_gate.ps1 -Target test/structural/identity_scrub_guard_test.dart`: exit 0، نجح (بعد التنظيف).
- `-Target test/structural` (الجولة الأولى): 1110 ناجح و1 فاشل هو `file_size_ratchet_test` بسبب تعليق `picpos_dialog.dart` (+27 بايت)؛ عُولج بتقصير التعليق، ثم `file_size_ratchet_test` وحده: نجح.
- الاختبارات التابعة للملفات المعدَّلة: `backup_review_fixes_test` (7 ناجح) و`ledger_fast_sum_guards_test` (6) و`sales_order_status_host_test` (8): كلها exit 0. ملفا `picpos_invoice_form.dart` و`api_sales_order_status.dart` و`picpos_dialog.dart`: تعليقات فقط؛ لا اختبار خاص بها غير ratchet.
- `dart analyze lib`: 0 أخطاء (3 ملاحظات info). `dart analyze test`: 0 أخطاء (336 info/warning سابقة).
- `-Target test/structural` بعد الإصلاح: exit 0، كل الاختبارات نجحت.
- `verify_delivery.ps1 -Fix`: حوّل بنفسه 27 ملفاً (CRLF→LF لتطابق الـblobs). **النتيجة النهائية FAIL=2 (exit 2) ولم تبلغ 0**: `.agents/qa/sale_scaling_analysis.md` و`.agents/qa/schema_202_generation_report.md` **مختلطا النهايات في القاعدة نفسها** (`d3f0dcc7`: 34 و2 سطراً CRLF بين أسطر LF). تعديلي فيهما سطر واحد لكلٍّ (diff من سطر واحد). جرّبتُ: توحيدهما CRLF ⇒ البوابة FAIL=0 لكن الـdiff يتضخم إلى ~880 و~450 سطراً؛ وتوحيدهما LF ⇒ تشتكي من «EOL flip». أعدتُهما إلى حالة القاعدة + السطر الواحد. القرار للقائد: قبول FAIL=2 كخلل سابق، أو تطبيع هذين الملفين بالتزام مستقل.

## 7) ما لم يتحقق
- تجاوز الوقت (انتظار قفل flutter ~48 دقيقة خلف بوابة كاملة أخرى).
- `verify_delivery` لم يبلغ FAIL=0 (انظر أعلاه).
- لم أشغّل الاختبارات الكاملة خارج `test/structural` وثلاثة اختبارات التعليقات.
- نُسخ `sqlite3.dll` إلى `build` الشجرة (غير متتبَّع)، و`pub get` لم يغيّر ملفاً متتبَّعاً.