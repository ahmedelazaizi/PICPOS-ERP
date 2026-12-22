# WIZ-5 — لقطات ذهبية لمعالج «إعداد البدء» (التقرير)

الحالة: **مكتمل** — 66 لقطة مولَّدة ومراجَعة بالعين، ثابتة (تشغيلان متتاليان بلا فروق)، وكل البوابات المطلوبة شُغِّلت (النتائج أدناه). العيوب البصرية **لم تُصلَح** (ملفات الواجهة خارج النطاق) وهي مدوَّنة للمالك.

## الخماسي
- الشجرة: `D:\PICPOS-lanes\wizard5` · الفرع `lane/wizard5` · القاعدة `970cfa96`.
- لا تعديل تحت `lib/` ولا مخطط ولا هجرات ولا `pubspec`؛ لا commit/push؛ لم تُلمس `lib/core/design_system/**` ولا `lib/core/theme/**` ولا `test/structural/**`.
- الملفات الجديدة بنهايات LF. `dart_test.yaml` (متتبَّع، الفهرس LF) أُضيف إليه تعريف الوسم فقط وحُفظ بـLF كاملاً (كان نسخة العمل CRLF بفعل `autocrlf`؛ البايتات الآن مطابقة للفهرس). `.agents/qa/refs/` غير متتبَّع وسابق لعملي (لم ألمسه).
- أسماء الاختبارات لا تبدأ بـ`fix_`؛ لا ملف اختبار جديد > 30KB (أكبرها `first_run_goldens_rig.dart` ≈ 9KB)؛ لا أسرار ولا أسماء أدوات/مزوّدين.

## ما أُنجز
| الملف | الغرض |
|---|---|
| `test/widget/first_run/golden/first_run_goldens_test.dart` | الاختبار (`@Tags(['golden'])`)؛ يلتقط كل مشهد بـ`matchesGoldenFile` |
| `test/widget/first_run/golden/first_run_goldens_manifest.dart` | قائمة المشاهد/الأسماء (بيانات خالصة) — مصدر وحيد للاختبارين |
| `test/widget/first_run/golden/first_run_goldens_rig.dart` | المسودات الثابتة والأسرار الوهمية والنقرات الحقيقية عبر `FirstRunHarness` |
| `test/widget/first_run/first_run_goldens_manifest_test.dart` | عدد PNG الموجودة = المتوقع (لا يتيم ولا ناقص) + حدّا الحجم؛ يعمل على أي نظام (خارج مجلد `golden`) |
| `test/widget/first_run/golden/goldens/*.png` | 66 لقطة مرجعية |
| `dart_test.yaml` | `golden: {}` فقط (لا `skip` على الوسم) |

**التخطّي (قرار):** الاختبار نفسه يُتخطّى (`group(skip:)`) ما لم تكن `Platform.isWindows` **و** `PICPOS_GOLDENS=1`. تحقّقتُ: بلا المتغيّر → `~66 skipped`. لم أغيّر `skip` الافتراضي لأي وسم قائم، ولا يدخل في `flutter test test/widget` العادي بنتيجة فشل على جهاز آخر.

**الثبات:** السنة المالية مثبتة (2026) ومعرّف المسودة ثابت؛ المؤشر حتميّ (`EditableText.debugDeterministicCursor`)؛ شريط DEBUG مُخفى (`WidgetsApp.debugAllowBannerOverride`)؛ الشعار يُحمَّل مسبقاً (`precacheImage`)؛ خط Cairo الحقيقي (`loadRealCairoFont`) + خط أيقونات Material الحقيقي (بدونه تظهر الأيقونات مربعات فارغة وهذا ما ظهر في أول تشغيل)؛ الشجرة تُفكّ في النهاية فلا مؤقتات؛ الحجم الفعلي و`devicePixelRatio = 1` عبر `FirstRunHarness.pump` ويُعاد ضبطهما بـ`addTearDown(view.reset)`.

**التحديث** (بعد تغيير بصري مقصود، ثم راجع الصور بالعين): اللقطات خاصة بويندوز (الخط والتنعيم)
`$env:PICPOS_GOLDENS='1'; flutter test --update-goldens --tags golden test/widget/first_run/golden/first_run_goldens_test.dart`

## جدول اللقطات (66 ملفاً، المجموع 6001KB من 6144KB، الأكبر 145KB من 150KB)
| المجموعة | الملفات (`<الاسم>_<العرض>.png`) | العدد |
|---|---|---|
| المستقل (7 صفحات × 1920/1366) | `standalone_1_mode` · `2_company_p1` · `2_company_p2` · `3_storage` · `4_users` · `5_prep` · `6_review` | 14 |
| مقرّ السيرفر الرئيسي (8 × 2) | `hq_1_mode` · `2_company_p1` · `2_company_p2` · `3_storage` · `4_users_p1` · `4_users_p2` · `5_prep` · `6_review` | 16 |
| الفرع التابع (6 × 2) | `branch_1_mode` · `2_link` · `3_storage` · `4_sync` · `5_account` · `6_review` | 12 |
| صفحة المقرّ بعد التمرير (جدول الفروع تحت الطيّة) | `hq_2_company_p1_scrolled_1366` | 1 |
| أخطاء | `err_password_short` (مستقل/المسؤول) · `err_currency_missing` (مستقل/العملة) · `err_postgres_failed` (مقرّ/PG) · `err_sync_interrupted` (فرع/مزامنة) × 2 | 8 |
| فشل مرحلة الإنهاء | `finish_failed_standalone` · `finish_failed_hq` × 2 | 4 |
| النجاح | `success_standalone` · `success_hq` · `success_branch` × 2 | 6 |
| الداكن للمستقل (1366 فقط) | `dark_standalone_1_mode` · `2_company_p1` · `2_company_p2` · `4_users` · `6_review` | 5 |

قرارات الحجم: الداكن بدقة 1366 فقط وبلا صفحتَي «حفظ البيانات» و«تجهيز النشاط» (لأن 1920 الداكن يضيف نحو 0.7MB فيتجاوز حدّ 6MB، وهاتان أقل الصفحات معلومةً)؛ لقطة جدول الفروع بعد التمرير أُضيفت لأن الجدول يقع تحت الطيّة في اللقطة العادية فلا يحرسه شيء. الدقة لم تُصغَّر في أي لقطة.

## العيوب البصرية (لم تُصلَح — القرار للمالك)
(الشدّة: عالية = تمنع القراءة/الفهم، متوسطة = تشوّه واضح، منخفضة = تحسين.)

| # | اللقطة | العيب | الملف المرجّح | الاقتراح | الشدّة |
|---|---|---|---|---|---|
| 1 | كل الصفحات (مثل `standalone_1_mode_1920/1366`) | عدّاد «N من 6» وزر الدليل يطفوان في منتصف الترويسة بدل طرفها: يبقى فراغ كبير على الطرف. السبب `Flexible` لنص المسار + `Spacer` يتقاسمان الفراغ ولا يُعاد توزيع ما لا يستهلكه النص | `first_run_header.dart:55,63` | `Expanded` للنص بدل `Flexible`+`Spacer` | متوسطة |
| 2 | `dark_standalone_*` | زرّ «التالي» (نصّه وسهمه) وأرقام/علامات شارات الخطوات بلون كحلي داكن على خلفية زرقاء: شبه غير مقروء. المستعمل `colorScheme.onPrimary` للوضع الداكن فوق `AppColors.primary` الثابت | `first_run_setup_screen.dart:307`، `first_run_stepper.dart:179,186` | لون محتوى صريح (أبيض) فوق ملء `AppColors.primary` | عالية (داكن) |
| 3 | `dark_standalone_*` | حروف الشعار الكحلية (P وI وPOS) تختفي على الترويسة الداكنة فلا يظهر إلا نصف الشعار | `first_run_header.dart:36` (`Brand.logoAsset`) | نسخة فاتحة من الشعار للداكن أو خلفية بيضاء خلفه | متوسطة (داكن) |
| 4 | `finish_failed_hq_1366` (و`finish_failed_standalone_1366` مقطوعة جزئياً) | عند فشل الإنهاء يقع بانر الفشل `first_run_failure` داخل جسم المراجعة المُمرَّر أسفل الطيّة ولا يُمرَّر إليه: على 1366×768 لا يرى المستخدم إلا تبدّل نص الزرّ إلى «إعادة المحاولة» | `step_review.dart:122` (+ منطقة الخطأ في التذييل `first_run_setup_screen.dart:~255`) | نقل الفشل إلى منطقة الخطأ الثابتة في التذييل أو `Scrollable.ensureVisible` عند الفشل | متوسطة |
| 5 | `standalone_6_review_1920/1366` (+`finish_failed_standalone_*`، `dark_standalone_6_review_1366`) | «مكان البيانات»: المسار يلتفّ بعدم تناسق — `C:` وحدها في سطر (1920)، وعلى 1366 ينكسر اسم الملف نفسه (`picpos_lite.d` / `b`) | `step_review.dart:75`، `first_run_summary.dart:69-70` | اتجاه LTR للقيمة مع تقصير وسطي/توسيع عمود القيمة | متوسطة |
| 6 | `standalone_5_prep_*`، `hq_5_prep_*` | بطاقات «طريقة خدمة المطعم» الثلاث عالية وفارغة النصف السفلي: وصفٌ فارغ `subtitle: ''` ما زال يحجز سطره | `step_prep.dart:55` ← `first_run_choice_card.dart:86` | إخفاء الوصف الفارغ أو كتابة وصف | منخفضة |
| 7 | `err_password_short_*`، `err_currency_missing_*`، `err_postgres_failed_*`، `err_sync_interrupted_*` | الرسالة نفسها تتكرر 3–4 مرات: عند الحقل (أحمر)، ونص المساعدة تحت حقل التأكيد (غامق غير أحمر)، وبانر التذييل، وسطر التلميح بجانب «التالي» (وهذا السطر يزيح زرّ «التالي» أفقياً) | `step_users_local.dart:74-83`، `first_run_setup_screen.dart:273,296` | اكتفِ بالخطأ عند الحقل + بانر واحد؛ أخفِ `first_run_blocked_hint` حين يظهر `first_run_error` | منخفضة |
| 8 | `finish_failed_*` | زرّ «إعادة المحاولة» يحتفظ بأيقونة ✓ الخضراء (أيقونة النجاح)؛ والبانر يعرض نص الاستثناء الخام بالإنجليزية (`Bad state: ...`) | `first_run_setup_screen.dart:~308`؛ `first_run_controller.dart` (`failureMessage`) | أيقونة تحديث، وعرض رسالة مترجمة مع التفصيل الخام مطويّاً | منخفضة |
| 9 | 1366: `standalone_2_company_p1/p2`، `standalone_4_users`، `standalone_5_prep`، `hq_2_company_p1`، `hq_4_users_p2`، `hq_6_review`، `*_6_review` | المحتوى المُمرَّر يُقصّ في منتصف حقل/بطاقة عند حافة التذييل دون أي إشارة تمرير؛ وعناوين «ملاحظات هذه الخطوة» تبقى يتيمة ببطاقتها المخفية (`standalone_1_mode_1366`، `hq_3_storage_1366`) | `first_run_setup_screen.dart` (`_form` — `Expanded`+`SingleChildScrollView`) | تدرّج/ظلّ فوق التذييل أو حدّ فاصل | منخفضة |
| 10 | `standalone_2_company_p1_1920`، `hq_2_company_p1_1920` | نص «الباقة تضبط الأقسام الظاهرة…» يظهر مرتين: بانر داخل النموذج وبطاقة في عمود الملاحظات | `steps/step_company.dart`، `first_run_step_notes.dart` | إبقاء واحد | منخفضة |
| 11 | `standalone_3_storage_1920`، `branch_*_1920` (صفحات قصيرة) | فراغ كبير (≈ 60–70% من العمود) تحت محتوى قصير | الإطار `first_run_setup_screen.dart` | ملاحظة تصميمية فقط؛ النموذج المرجعي فيه فراغ مشابه | ملاحظة |

فروق عن النموذج `A_1920_mode.png` (للعلم لا عيوب مؤكدة): الشريط الجانبي لا يعرض وصفاً تحت الخطوة الحالية، وبطاقات الاختيار بأيقونة وراديو بدل لوح الأيقونة وعلامة الدائرة، والترويسة «1 من 6» بلا كلمة «الخطوة»، والتذييل بلا شريط فاصل. قارنتُ بصرياً مع `A_1920_mode.png` فقط؛ لم أفتح بقية `A_*.png` (`A_1366_*`، `A_1920_review`) واكتفيتُ بمراجعة كل لقطة على حدة.

**ليست عيوباً (مواد اختبار):** نصوص إنجليزية مثل `paired` و`no route to host` و`password authentication failed` و`Bad state: disk full` تأتي من المزيّفات في `first_run_test_kit.dart`/الحاضنة لا من الواجهة.

**فحص كل لقطة (بالعين):** لا تراكب بين عناصر، لا نص مقطوع خارج منطقة التمرير، اتجاه RTL سليم (الشريط الجانبي على اليمين، «التالي» على الطرف الأيسر، الأسهم صحيحة)، الشريط الجانبي والبطاقات وخطأ الحقل بجانب الحقل واضحة؛ الاستثناءات هي العيوب أعلاه.

## نتائج التشغيل (كلها فعلية على هذه الشجرة)
| الفحص | الأمر | النتيجة |
|---|---|---|
| اللقطات (توليد) | `flutter test --no-pub --timeout=5m --update-goldens --tags golden …/first_run_goldens_test.dart` (مع `PICPOS_GOLDENS=1`) | 66/66 نجح |
| اللقطات (مقارنة، تشغيل 1) | `flutter test --no-pub --timeout=5m --tags golden …` | 66/66 نجح بلا فروق |
| اللقطات (مقارنة، تشغيل 2) | نفسه | 66/66 نجح بلا فروق (ثبات) |
| اللقطات بلا `PICPOS_GOLDENS` | `flutter test --no-pub --timeout=5m …/first_run_goldens_test.dart` | `~66 skipped` (لا فشل) |
| `*first_run*` (35 ملفاً، عدا المستثنى والمجلد `golden`) | `flutter test --no-pub --timeout=5m <ملف>` لكل ملف | **35 نجح / 0 فشل** (تشمل `first_run_goldens_manifest_test.dart`: 3/3) |
| `dart analyze lib` | `dart analyze lib` | exit 0، 10 ملاحظات `info` قائمة سلفاً (لم أعدّل `lib/`) |
| تحليل الملفات الجديدة | `dart analyze test/widget/first_run/golden test/widget/first_run/first_run_goldens_manifest_test.dart` | No issues found |
| قاعدة المساعد | `dart run tool/gen_assistant_kb.dart --check` | exit 0 |
| `test/structural` (مرة واحدة) | `flutter test --no-pub --timeout=5m test/structural` | 1237 نجح، 7 متخطّاة، exit 0 (يشمل `file_size_ratchet_test`) |
| `verify_delivery.ps1` (بلا `-Fix`) | `-Repo D:\PICPOS-lanes\wizard5 -Base 970cfa96 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` | **FAIL=66، كلها «new file has CR» على ملفات PNG** (انظر أدناه) + WARN=1 (عمليات dart/flutter لعامل آخر). لا فشل لمسار محظور ولا ملف مجمَّد ولا قلب نهايات ولا سرّ. الفرق الفعلي: ملف واحد، 4 أسطر (`dart_test.yaml`) |

**فحص `verify_delivery.ps1` والـPNG:** الفحص يعدّ بايت `0x0D` في كل ملف جديد تحت `test/` ويعدّه CRLF، وكل PNG يبدأ بتوقيعه `89 50 4E 47 0D 0A 1A 0A` (فيه CR/LF حتماً)، فيفشل كل ملف PNG جديد تحت `test/` مهما فعلنا. لم أشغّل `-Fix` لأنه سيعيد كتابة ثنائيات PNG كنصّ ويُتلفها. ملفاتي النصية الجديدة (`.dart`, `.md`) و`dart_test.yaml` فيها CR=0 (قِيس بالبايتات). **المقترح للمنسِّق:** استثناء `.png` من فحص «new file has CR» (الامتداد موجود أصلاً في `$binExt` لكنه لا يُطبَّق على الملفات غير المتتبَّعة).

## ما لم يُشغَّل / حدود
- لم أشغّل `flutter test test/widget` كاملاً ولا `test/integration_pg` ولا PostgreSQL ولا التطبيق (حسب التكليف).
- اللقطات تُحقِّق على هذه الآلة فقط (ويندوز)؛ لم تُجرَّب على جهاز آخر (الخط والتنعيم قد يختلفان؛ لذلك الاختبار مقيَّد بويندوز + المتغيّر).
- المجموع 6001KB من 6144KB: الهامش ≈ 143KB فقط. أي توسّع في الواجهة سيُظهره `first_run_goldens_manifest_test.dart` فيلزم حينها إسقاط لقطة أو تصغير صفحة مصوَّرة.
- لا تغطية للإنجليزية/LTR ولا لعرض 700 ولا 125%/150% DPI في اللقطات (مغطّاة باختبارات `render_sweep` غير البصرية).
- الأجزاء تحت الطيّة غير ملتقَطة عدا جدول فروع المقرّ (لقطة التمرير الوحيدة).
- مقارنة بصرية مع النموذج لـ`A_1920_mode.png` فقط (انظر أعلاه).
