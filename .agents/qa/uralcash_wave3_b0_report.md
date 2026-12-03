# تقرير الدفعة B0 (تحضير، بلا حذف) من الموجة ع-3 «حذف الكود الميت»

المنفِّذ: Avalon. الأساس: HEAD `26f45ca0`. لم يُحذف أي ملف ولم يُنقل غير `permission_categories.dart`. لم يُعدَّل `picpos_permission_parity_test.dart` إلا في سطر الاستثناء `:51` (مسار الملف المنقول). لا commit ولا push.

سكربتاتي ومخرجاتي خارج المستودع في `D:\qa\wave3_map\`: `b0_extract.dart` و`b0_i18n.dart` و`b0_ambiguous.py` و`b0_gen_test.py`، والمخرجات `out_b0\parity_baseline.json` و`out_b0\ambiguous.json` و`i18n_keys_before.txt` و`b0_ambiguous.csv`.

## 1. خط الأساس لحارس التكافؤ

### 1-أ. كيف يحسب الحارس الحالي (مقروء ومُشغَّل: 22 اختباراً أخضر قبل أي تعديل)

- `_currentGaps()` يبني «سطح PicPos» = اتحاد إغلاق الاستيراد من كل مجلدات التوائم الأربعة (`pos_picpos`، `products_picpos`، `settings_picpos`، `treasury_picpos`) ومن ملفات الفوركات الـ41 (`_routerPairClasses`). الإغلاق يتبع `import`/`part` فقط إن ذكر المستورِد رمزاً معرَّفاً في المستورَد، بعد تجريد التعليقات، وبلا الملفات التعريفية (`permission_codes`، `role_grant_matrix`، `permission_enforcement_registry`، `screen_access_resolver`، `permission_categories`، البذور).
- ثم لكل «أصل» (4 مجلدات قديمة + ملفات الأصول المفردة لأزواج الموجّه) يأخذ الأكواد التي **يذكرها نص ملف الأصل** (سلسلة خام `'x'` أو `PermissionCodes.x`) ويضيف للفجوات ما لا يذكره السطح كله. مقياسه إذن مجموعٌ لا زوجاً بزوج.
- `picposParityGaps` (10 أكواد) يجب أن تساوي الناتج تماماً؛ و`_absenceWitness`/`_witnessExempt` شواهد غياب لها.

### 1-ب. القياس (سكربت `b0_extract.dart`، يعيد نفس قواعد الحارس)

| البند | القيمة |
|---|---|
| ملفات مصدر مقروءة (بعد استبعاد التعريفية) | 2,643 |
| أكواد في `permission_codes.dart` | 271 |
| أزواج الموجّه المُحلّة إلى ملفَّين | 41 من 41 (لا غموض في أي صنف) |
| مفاتيح خط الأساس | 45 (41 فورك + 4 مجلدات توأم) |
| «القاسم المشترك» لكل سطح كبير | 83 كوداً (في 34 مفتاحاً من 45) |
| إدخالات زائدة على القاسم | 268 |
| الأكواد المحروسة في مجموع سطح PicPos | **191** من 271 |
| أكواد يذكرها الأصل ويحرسها التوأم (للتوثيق) | **66** |
| فجوات (يذكرها الأصل ولا يذكرها سطح PicPos) | **10** |
| فجوات غير مسجّلة في `picposParityGaps` | **0** |
| مسجّلة وصارت منفَّذة (بائتة) | 0 |

الفجوات العشر (كلها مسجّلة): `pos_deleted_items`، `pos_keyboard`، `pos_low_stock_alert`، `pos_notifications`، `pos_offers`، `pos_table_bill`، `pos_table_select` (تحرسها ملفات ميتة فقط: `pos/widgets/pos_header.dart` و`pos_deleted_items_dialog.dart`)، و`tables_add_items`، `tables_cancel`، `tables_checkout` (تحرسها ملفات حيّة مشتركة: `table_pos_summary.dart` و`screens/tables/table_order_dialogs.dart` و`table_operations.dart`).

**ما كشفه القياس عن الحارس نفسه:** الأصول المفردة تذكر أكواداً قليلة جداً في نصها (11 زوجاً من 41 فقط يذكر أصلُها أي كود؛ المجلد القديم `pos/` 48 كوداً و`treasury/` 4 و`products/` و`settings/` صفر)، فمعلومة الحارس عن الأصول ضيقة أصلاً. وهو لا يقرأ أجزاء (`part`) الأصل المفرد ولا يتتبّع استيراد `show` الذي يستهدف نوعاً معرَّفاً في جزء. نتيجة قياسية: `tables_merge` و`tables_print_bill` محروسان فعلاً في أجزاء `tables_screen.dart` ويستعملهما فورك الطاولات عبر `TableActionsRunner`، لكنهما خارج إغلاق الفورك وخارج تسجيل الفجوات (لا يراهما الحارس أصلاً). ليسا ثغرة صلاحيات، لكنه عيب في الحارس: سُجّل **DEFECT-188** في `.agents/qa/defects_register.md` (S4). ثبّتّ حراسة الكودين وكودي الفجوات الثلاثة في الملفات الحيّة بالاسم في خط الأساس (`_liveSharedGuards`).

جدول الأزواج التي يذكر أصلُها أكواداً في الملحق 3 آخر التقرير. لا فجوة غير مسجّلة، فلا عيب إضافي بهذا الشأن.

### 1-ج. الملف الجديد `test/structural/picpos_permission_baseline_test.dart` (58 اختباراً، LF)

- لا يقرأ أي أصل قديم. السطح المقيس هو إغلاق الفورك نفسه بنفس قواعد الحارس (نسخة مستقلة داخل الملف، فلا يتأثر بإعادة تصميم الحارس لاحقاً). كل فورك حيّ، فإغلاقه لا يضم ملفاً ميتاً، فيبقى صالحاً بعد أي حذف.
- يثبّت لكل مفتاح من الـ45 أكواده (القاسم المشترك + الزائد)، ويفشل لو سقط أحدها. ويتحقق أن الأكواد الـ66 «المحروسة أصلاً» ما زالت مذكورة في مجموع السطح، وأن كل كود في الخط ما زال معرَّفاً في `PermissionCodes`، وأن المجموع لا ينقص عن 191، وأن كل صنف فورك يُحَلّ إلى ملفه (لا انكماش صامت)، وحراسة الطاولات في ملفاتها الحيّة.
- اختبارات آليّة المطابقة الذاتية (ذكر خام/مؤهَّل، لون متصادم الاسم لا يُحتسب، التعليق لا يُحتسب) ضد الأخضر الكاذب.
- `_gapsAtFreeze` يوثّق الفجوات العشر (للعلم).

### 1-د. تجربة البقاء (الحارس يفشل لو أُزيل كود محروس)

تعديل مؤقت: في `lib/presentation/e_invoicing_picpos/screens/e_invoicing_picpos_screen.dart` استُبدل `PermissionCodes.einvoiceCancel` بـ`PermissionCodes.einvoiceSubmit` (الموضع الوحيد في التوأم).
- النتيجة: **فشل حقيقي** `[E] EInvoicingPicposScreen` مع `Actual: ['einvoice_cancel']`، والرسالة تسمّي الكود والملف؛ `[gate] exit=1`.
- ثم **التراجع بـEdit** وإعادة التشغيل: `+58: All tests passed!`، `[gate] exit=0`، وبقي `git diff` على ذلك المسار فارغاً. لا تعديل مؤقت متروك.

## 2. `permission_categories.dart`: القرار والنقل

**الدليل:** الملف فهرس ثابت (11 مجموعة) يربط كل كود بتسميته العربية وأيقونته ولونه، مصدرٌ لـ«قابلية المنح» عند الاختبارات الحارسة. نظيره في `settings_picpos/widgets/permissions_matrix_picpos.dart` ليس بديلاً: يبني قائمته من صفوف قاعدة البيانات وأسماء المجموعات من `PermissionCodes.categoryNames` ولا يحمل خريطة ثابتة كود ← تسمية. فالملف هو المرجع الوحيد، لا نظير له. (لا يُستعمل في الواجهة الحيّة؛ مستورداه في `lib/` ملفان قديمان ميتان.)

**التنفيذ:** `git mv lib/presentation/screens/role_management/data/permission_categories.dart lib/core/permissions/permission_categories.dart` (يظهر `R` في git؛ 315 سطراً بدل 312).

الاستيرادات والمسارات المحدَّثة (كلها بـEdit، بلا تغيير نهايات):
- ملفا `lib/`: `enhanced_role_management_screen.dart` و`role_management/widgets/permissions_panel.dart` (ميتان؛ تعديل سطر الاستيراد فقط).
- الاختبارات الثلاثة المستوردة: `sidebar_nav_permissions_grant_test` و`table_action_permissions_test` و`zero_cost_policy_permission_test`.
- المسار النصي: `structural/hr_payroll_nav_wiring_test.dart:58` وسطر الاستثناء `picpos_permission_parity_test.dart:51` (صار `lib/core/permissions/permission_categories.dart`).
- **ملفان لم يذكرهما التكليف ولزم تحديثهما:**
  - `test/unit/permission_enforcement_coverage_test.dart:19` (قائمة الملفات التعريفية). بدونه يصير الملف داخل `lib/core` فيُحتسب «موضع إنفاذ» لكل كود فيه، فتنقلب نتيجة «السجل يتقلّص» ويفقد الحارس معناه.
  - `test/unit/picpos_bookings_retired_surfaces_test.dart:229` (ثابت استثناء مسار؛ المسح هناك على `lib/presentation` فقط، فالتحديث لسلامة المسار).
- `tool/permission_audit.dart:88` يستثني بـ`endsWith('permission_categories.dart')` فلا يحتاج تعديلاً.
- لم أعدّل: وثائق `docs/` التاريخية التي تذكر المسار القديم، ولا `assets/i18n/catalog_ar.json` (خريطة تطوير غير مشحونة، مراجعها `file:line` بائتة أصلاً ويُعيد توليدها `tool/i18n/extract_catalog.dart`).

**ارتباط مؤقت يجب أن تعرفه (B3b):** الملف يستورد نموذج `PermissionCategory` (15 سطراً) من `presentation/screens/role_management/models/permission_category.dart` بمسار package. هذا **أول استيراد من `core` إلى `presentation` في `lib/core`** (قيس بـGrep). لم أنقل النموذج لأن التكليف يحصر النقل في ملف واحد. وهو الآن الحافة الوحيدة من ملف ميت غير قديم إلى ملف قديم ميت (الرسم أدناه). **عند B3b يُنقل النموذج إلى `core/permissions/` ويُحدَّث استيراد واحد** (وإلا يفشل تحليل `lib` عند حذف `role_management/**`). وضعتُ تعليقاً بذلك في رأس الملف.

`file_size_baseline.txt`: لم يتغيّر. الملف 18,191 بايتاً (دون عتبة 30KB) وليس مدخلاً فيه، فلا شيء لنقله. `file_size_ratchet_test` أخضر ضمن `test/structural`.

## 3. لقطة مفاتيح الترجمة المستعملة قبل الحذف

بـ`extractCatalogFromSources` (`tool/i18n/extract_catalog.dart`) على مصادر `lib/` كما يفعل `i18n_coverage_test`: **11,900 مفتاحاً** من 2,654 ملفاً.
- `D:\qa\wave3_map\i18n_keys_before.txt` (مفتاح لكل سطر، مفروز، مع تهريب `\n`).
- `D:\qa\wave3_map\i18n_keys_before_with_first_use.tsv` (أول موضع استعمال لكل مفتاح؛ يفيد B7).
اللقطة بعد النقل (لا أثر للنقل على المفاتيح).

## 4. إعادة تشغيل الرسم (`build_graph.py` بعد النقل)

الناتج: `files 2654 reach 2314 strong 2306 legacy 617 dead 340 unresolved 0`.

الفرق الوحيد عن المتوقع: **legacy 617 بدل 618**. التفسير: الملف المنقول صار تحت `lib/core/permissions/` فخرج من «المجموعة القديمة» (الميتة القديمة 201 ← 200، والميتة غير القديمة 139 ← 140) بينما بقي ميتاً، فالمجموع `dead 340` ثابت. الحافة الجديدة الوحيدة: ملف ميت غير قديم (المنقول) ← ملف قديم ميت (النموذج). نسخة الرسم السابقة محفوظة في `D:\qa\wave3_map\out_before_b0\`.

## 5. فحص «الغامض» للملفات القديمة الميتة (201 ملفاً، الـ201 تضم المنقول بحكم الأصل)

الجدول الكامل: `D:\qa\wave3_map\b0_ambiguous.csv` (عمود لكل نوع ذكر: شيفرة `lib/` وتعليقات وأصول وملفات منصّة وأدوات واستيراد اختبار وحرفية اختبار وكتالوج وصنف بين علامتي اقتباس، مع عيّنات المواضع). النطاق الممسوح: `lib/` و`assets/` و`windows/` و`web/` و`.github/` و`scripts/` و`tool/` و`test/` و`integration_test/` و`pubspec.yaml` (5,397 ملفاً). البحث: اسم الملف المجرّد بحدود كلمة، وكل صنف عام معرَّف فيه بين علامتي اقتباس. توجيهات الاستيراد داخل `lib/` مستبعدة (هي حواف الرسم).

| الحالة | عدد | المعنى |
|---|---|---|
| **آمن** (لا ذكر نصياً إطلاقاً خارج الاستيراد) | 13 | قائمة في الملحق 2 |
| **يُراجَع** (ذكر في تعليق/اختبار/كتالوج فقط، غير ديناميكي) | 179 | تعليقات «فورك من …»، ومسارات في الاختبارات (ما يغطيه §7 من الخريطة)، وكتالوج `catalog_ar.json` |
| **يُراجَع يدوياً** (ذكر في شيفرة/أصول/أدوات) | 9 | فُحصت واحداً واحداً أدناه |

المراجعة اليدوية للتسعة (**لا خطر استدعاء ديناميكي في أي منها**):
- `pos/pos.dart` و`products/products.dart` و`screens/inventory/inventory.dart` و`settings/settings.dart`: أسماء عامة؛ التطابق مقاطع مسارات واجهة برمجية (`'/api/products'`…) وليس استيراداً.
- `screens/inventory/widgets/stock_balances_table.dart` و`screens/products/widgets/products_table.dart`: وسوم نصية لعدّاد أداء (`PerfRebuildCounter('products_table')`) في التوأم، لا مرجع ملف.
- `screens/widgets/sales_invoices/sales_invoice_dialogs.dart`: تعليق نهاية سطر في `sales_invoices_picpos_screen.dart:208`.
- `screens/settings_screen.dart`: اختبار تكامل `integration_test/j09_settings_drawer_test.dart` يذكر الاسم نصاً (تحت `integration_test/`، يعتمد واجهة التطبيق لا الملف).
- `widgets/touch_keyboard.dart`: `tool/i18n/wrap_arabic_literals.dart` يذكر **مجلد** `widgets/touch_keyboard/` في قائمة استثناءات (مجلد مختلف).
- `core/permissions/permission_categories.dart` (المنقول): `tool/permission_audit.dart:88` بالاسم فقط (يعمل بعد النقل).
- ولا شيء في `assets/` ولا `windows/` ولا `web/` ولا `.github/` ولا `scripts/` يذكر أي ملف منها (سوى حقول `catalog_ar.json`: 139 ملفاً من الـ201 لها مرجع `file:line` هناك). تطابق وحيد في `.github/workflows/ci.yml:145` مع المقطع `/pos/` لـ`pos.dart` هو ضجيج: السطر يذكر `pos_table_service_screen.dart` وهو **ملف حيّ**، وليس من الـ201. وفي `lib/` كله لا `@pragma` لملف قديم ولا مسارات مسمّاة ولا `dart:mirrors` (الأعلام `routeName` في `lib/` حقول مسار توزيع، لا مسارات تنقل).

**من الـ139 غير القديمة تستورد أحداً من الـ201؟** لا أحد منها. (الاستثناء المنقول نفسه: الملف الميت غير القديم `permission_categories.dart` يستورد النموذج `role_management/models/permission_category.dart` وهو من الـ201؛ مفسَّر في §2.) أما الـ139 فلم ألمسها.

**تصنيف «شاشة PicPos مخصصة غير مربوطة» أم «قديم صرف»** (استدلال آلي بالاسم والاستيراد؛ **للتقدير لا للحكم**):

| التصنيف | عدد | الدليل |
|---|---|---|
| قديم صرف له توأم PicPos | 32 | زوج موجّه، أو توأم باسم مطابق في مجلد `*_picpos` |
| قديم صرف يُذكر في رؤوس PicPos («فورك من») | 2 | رأس ملف PicPos يذكره |
| **مرشّح «شاشة PicPos غير مربوطة»** | **69** | ميت قديم لكنه يستورد `picpos_shell/*` (أغلبها `picpos_surface.dart`). أمثلة: `screens/budget_screen.dart`، `dashboard_screen.dart`، `sod_matrix_screen.dart`، `compliance_dashboard_screen.dart`، `approval_dashboard_screen.dart`، `journal_templates_screen.dart`، `reports/{ar_aging,consumption,delivery,tax}_report_screen.dart`، `pos/widgets/cart/*` (القائمة كاملة في الملحق 1) |
| قديم صرف بلا توأم ظاهر | 98 | لا توأم بالاسم ولا استيراد PicPos؛ **قد تكون ميزة غير متاحة اليوم** (ميتة أي غير قابلة للوصول أصلاً) وتحتاج قراءة المالك |

تنبيه: تعريف الغامض أوسع من الواقع (الاسم وحده لا يجد توأماً لشاشات مثل `customers_screen` التي تغطيها `parties_picpos`). فلا يُحذف شيء من الصنفين الأخيرين بحكم هذه القائمة قبل مراجعة المالك لدفعته؛ والـ69 الأولى هي الأحق بفحص بصري قبل حذفها (بتوجيه المالك «لا حذف بحكم الرسم وحده»).

## 6. أوامر التحقق ونتائجها

| الأمر | النتيجة |
|---|---|
| `dart analyze lib` | 0 أخطاء، 0 تحذيرات، 3 معلومات سابقة (لا صلة لها بتعديلي) |
| `dart analyze test` | 0 أخطاء، 0 تحذيرات (معلومات `prefer_const_constructors` وغيرها سابقة) |
| `dart analyze test/structural/picpos_permission_baseline_test.dart` | No issues found |
| `run_full_gate.ps1 -Target test/structural/picpos_permission_parity_test.dart` (قبل أي تعديل) | +22 أخضر |
| `run_full_gate.ps1 -Target test/structural/picpos_permission_baseline_test.dart` | +58 أخضر؛ ومع التعديل المؤقت: فشل عمداً؛ بعد التراجع: +58 أخضر |
| `run_full_gate.ps1 -Target test/structural` (كامل، يشمل `file_size_ratchet` و`hr_payroll_nav_wiring` والتكافؤ والخط الجديد) | **+1027 أخضر** (969 + 58) |
| `-Target test/unit/sidebar_nav_permissions_grant_test.dart` | +7 أخضر |
| `-Target test/unit/table_action_permissions_test.dart` | +5 أخضر |
| `-Target test/unit/zero_cost_policy_permission_test.dart` | +7 أخضر |
| `-Target test/unit/permission_enforcement_coverage_test.dart` | +5 أخضر |
| `-Target test/unit/picpos_bookings_retired_surfaces_test.dart` | +22 أخضر |
| `-Target test/unit/api_handler_perm_gate_grep_test.dart` | +12 أخضر |
| إضافية: `test/static` | +128 أخضر |
| إضافية: `test/unit/permission_audit_invariants_test.dart` و`test/integration/api_permission_guards_test.dart` | +6 و+22 أخضر |

نهايات الأسطر (مقيسة بعدّ البايت 13 مقابل HEAD): كل الملفات المعدَّلة بقيت كما كانت. `permission_enforcement_coverage_test.dart` (180 CR/180 LF) و`table_action_permissions_test.dart` (67/67) CRLF في الشجرة (الفهرس LF بسبب `core.autocrlf=true`) وبقيا كذلك، وسطر واحد معدَّل في كل منهما. الباقي LF بلا CR. `defects_register.md` ظل CRLF خالصاً (1190/1190 بعد إضافة DEFECT-188 فقط). الملف الجديد وهذا التقرير LF. `git -c core.autocrlf=false diff --numstat` يُظهر لكل ملف أسطره المعدَّلة فقط (1/1 لسطر الاستيراد أو المسار) عدا هذين الملفين اللذين يُظهران كامل الملف بسبب فارق الفهرس/الشجرة المذكور وحده، و`git diff --numstat` العادي يعطي 1/1 لهما.

## ما لم يتحقق، وما يجب أن تعرفه لـB2/B3

- **لم أشغّل الجولة الكاملة `test/` ولا `flutter analyze` الكامل** (بتعليماتك). شغّلت `dart analyze` و`test/structural` و`test/static` وما ذُكر.
- **توقّع (لم يُشغَّل؛ مستنبط من نص الاختبار):** عند حذف `pos/widgets/pos_header.dart` و`pos_deleted_items_dialog.dart` (B2) تفقد الأكواد السبعة `pos_keyboard`، `pos_table_bill`، `pos_table_select`، `pos_offers`، `pos_low_stock_alert`، `pos_notifications`، `pos_deleted_items` **نقطة الإنفاذ الوحيدة في `lib/`**. فيفشل `permission_enforcement_coverage_test` («مفيش كود بلا إنفاذ ومش مسجّل») ما لم تُنقل إلى `PermissionEnforcementRegistry.knownUnenforced` (أو يُقرَّر إلغاؤها) في الكوميت نفسه، إضافةً إلى شطبها من `picposParityGaps` و`_absenceWitness`/`_witnessExempt` المذكورة في §7-أ-4 من الخريطة. الخريطة لم تذكر `permission_enforcement_coverage_test` في هذا الصدد.
- خط الأساس يثبّت «ما يبلغه الفورك برسم الاستيراد»، وبالتالي يرث حدود رسم الحارس (الاستيراد بـ`show` لنوع معرَّف في `part`). عالجتُ الحالة المعروفة (الطاولات) بملفات حراسة مسمّاة؛ وقد توجد حالات أخرى لم أقِسها.
- تصنيف «شاشة PicPos غير مربوطة» آلي بالاسم والاستيراد؛ يلزمه فحص بصري/قرار المالك.
- ارتباط `permission_categories.dart` بنموذج في `presentation` مؤقت (B3b).
- لم أُحدّث `catalog_ar.json` ولا وثائق `docs/` التاريخية التي تذكر المسار القديم.
- لم أفتح قاعدة المالك ولا PG ولا هاتفاً، ولم أنهِ أي عملية dart.

## الملحقات

### ملحق 1: الملفات الميتة القديمة المرشّحة «شاشة PicPos غير مربوطة» (تستورد مكوّنات `picpos_*` أو `PicPosSurface`) — 69

- `pos/dialogs/invoice_lookup_dialog.dart` (200 سطر؛ دفعة: pos)
- `pos/dialogs/weight_input_dialog.dart` (247 سطر؛ دفعة: pos)
- `pos/widgets/cart/cart_delivery_panel.dart` (122 سطر؛ دفعة: pos)
- `pos/widgets/cart/cart_payment_selector.dart` (459 سطر؛ دفعة: pos)
- `pos/widgets/cart/cart_totals_panel.dart` (738 سطر؛ دفعة: pos)
- `pos/widgets/cart/total_row.dart` (117 سطر؛ دفعة: pos)
- `pos/widgets/cart_item_tile.dart` (824 سطر؛ دفعة: pos)
- `pos/widgets/cart_view.dart` (499 سطر؛ دفعة: pos)
- `pos/widgets/cart_widgets.dart` (136 سطر؛ دفعة: pos)
- `pos/widgets/pos_cart_panel.dart` (112 سطر؛ دفعة: pos)
- `pos/widgets/pos_cashier_closing_dialog.dart` (1075 سطر؛ دفعة: pos)
- `pos/widgets/pos_deleted_items_dialog.dart` (110 سطر؛ دفعة: pos)
- `pos/widgets/pos_offers_dialog.dart` (253 سطر؛ دفعة: pos)
- `products/widgets/product_card.dart` (151 سطر؛ دفعة: products)
- `products/widgets/product_form.dart` (535 سطر؛ دفعة: products)
- `products/widgets/product_list_tile.dart` (193 سطر؛ دفعة: products)
- `screens/approval_dashboard_screen.dart` (285 سطر؛ دفعة: screens:reports)
- `screens/budget_details_dialog.dart` (246 سطر؛ دفعة: screens:accounting)
- `screens/budget_screen.dart` (538 سطر؛ دفعة: screens:accounting)
- `screens/compliance_dashboard_screen.dart` (266 سطر؛ دفعة: screens:reports)
- `screens/create_budget_dialog.dart` (472 سطر؛ دفعة: screens:accounting)
- `screens/customers_screen.dart` (380 سطر؛ دفعة: screens:other)
- `screens/dashboard_screen.dart` (1114 سطر؛ دفعة: screens:reports)
- `screens/deferred_schedule_screen.dart` (258 سطر؛ دفعة: screens:other)
- `screens/enhanced_role_management_screen.dart` (362 سطر؛ دفعة: screens:settings-users)
- `screens/inventory/inventory_summary_card.dart` (74 سطر؛ دفعة: screens:inventory-products)
- `screens/inventory/widgets/inventory_filters_bar.dart` (137 سطر؛ دفعة: screens:inventory-products)
- `screens/inventory/widgets/inventory_header.dart` (53 سطر؛ دفعة: screens:inventory-products)
- `screens/inventory/widgets/stock_balances_table.dart` (716 سطر؛ دفعة: screens:inventory-products)
- `screens/inventory/widgets/stock_movements_table.dart` (571 سطر؛ دفعة: screens:inventory-products)
- `screens/invoice_designer/invoice_designer_properties.dart` (1289 سطر؛ دفعة: screens:sales-purchases)
- `screens/journal_templates_screen.dart` (357 سطر؛ دفعة: screens:accounting)
- `screens/products/widgets/product_search_header.dart` (694 سطر؛ دفعة: screens:inventory-products)
- `screens/products/widgets/products_table.dart` (1006 سطر؛ دفعة: screens:inventory-products)
- `screens/purchase_invoices/widgets/purchase_invoice_form.dart` (720 سطر؛ دفعة: screens:accounting)
- `screens/purchase_invoices/widgets/purchase_invoice_items_table.dart` (268 سطر؛ دفعة: screens:accounting)
- `screens/reports/ar_aging_report_screen.dart` (321 سطر؛ دفعة: screens:settings-users)
- `screens/reports/consumption_report_screen.dart` (441 سطر؛ دفعة: screens:settings-users)
- `screens/reports/delivery_report_screen.dart` (663 سطر؛ دفعة: screens:settings-users)
- `screens/reports/tax_report_screen.dart` (876 سطر؛ دفعة: screens:settings-users)
- `screens/role_management/widgets/permission_category_card.dart` (182 سطر؛ دفعة: screens:settings-users)
- `screens/role_management/widgets/role_list_panel.dart` (109 سطر؛ دفعة: screens:settings-users)
- `screens/role_management_screen.dart` (485 سطر؛ دفعة: screens:settings-users)
- `screens/sales_invoices/widgets/sales_invoices_dashboard.dart` (460 سطر؛ دفعة: screens:sales-purchases)
- `screens/sales_invoices/widgets/sales_items_table.dart` (290 سطر؛ دفعة: screens:sales-purchases)
- `screens/sod_matrix_screen.dart` (291 سطر؛ دفعة: screens:other)
- `screens/suppliers_screen.dart` (538 سطر؛ دفعة: screens:other)
- `screens/tables/qr_menu_dialog.dart` (198 سطر؛ دفعة: screens:pos-tables)
- `screens/tables/table_order_dialog.dart` (201 سطر؛ دفعة: screens:pos-tables)
- `settings/widgets/settings_widgets.dart` (145 سطر؛ دفعة: settings)
- `shared_widgets/customer_picker/customer_picker_field.dart` (332 سطر؛ دفعة: shared_widgets)
- `shared_widgets/dashboard_widgets.dart` (219 سطر؛ دفعة: shared_widgets)
- `shared_widgets/form_components.dart` (131 سطر؛ دفعة: shared_widgets)
- `widgets/advanced_filter_bar.dart` (244 سطر؛ دفعة: widgets)
- `widgets/app_empty_state.dart` (117 سطر؛ دفعة: widgets)
- `widgets/auth/session_timeout_wrapper.dart` (434 سطر؛ دفعة: widgets)
- `widgets/branch_pl_filter.dart` (138 سطر؛ دفعة: widgets)
- `widgets/common_widgets.dart` (238 سطر؛ دفعة: widgets)
- `widgets/dashboard_kpi_widgets.dart` (377 سطر؛ دفعة: widgets)
- `widgets/help_panel_overlay.dart` (305 سطر؛ دفعة: widgets)
- `widgets/inventory_aging_report.dart` (189 سطر؛ دفعة: widgets)
- `widgets/invoice_currency_selector.dart` (166 سطر؛ دفعة: widgets)
- `widgets/invoice_safety_guards.dart` (269 سطر؛ دفعة: widgets)
- `widgets/period_close_checklist.dart` (333 سطر؛ دفعة: widgets)
- `widgets/settings/backup_settings_widget.dart` (460 سطر؛ دفعة: settings)
- `widgets/settings/mirror_pairing_dialog.dart` (240 سطر؛ دفعة: widgets)
- `widgets/settings/permissions_management_widget.dart` (1182 سطر؛ دفعة: screens:settings-users)
- `widgets/settings/receipt_settings_widget.dart` (666 سطر؛ دفعة: settings)
- `widgets/summary_card.dart` (142 سطر؛ دفعة: widgets)

### ملحق 2: الملفات التي تُصنَّف «آمن» (لا ذكر نصياً خارج الاستيراد إطلاقاً) — 13

- `pos/dialogs/print_success_dialog.dart`
- `pos/widgets/header/pos_header_button.dart`
- `pos/widgets/header/pos_status_indicators.dart`
- `pos/widgets/pos_notification_handler.dart`
- `pos/widgets/pos_widgets.dart`
- `screens/purchase_invoices/widgets/purchase_invoice_form_totals.dart`
- `screens/role_management/models/permission_category.dart`
- `screens/sales_invoices/widgets/sales_widgets.dart`
- `widgets/app_loading_skeleton.dart`
- `widgets/base_form_dialog.dart`
- `widgets/field_geo_link.dart`
- `widgets/settings/backup_status_strip.dart`
- `widgets/touch_text_field.dart`

### ملحق 3: الأزواج التي يذكر أصلُها أكواداً (القياس بنص ملف الأصل وحده كما يفعل حارس التكافؤ)

| الفورك | الأصل | أكواد الأصل | محروسة في الفورك نفسه |
|---|---|---|---|
| OffersPicPosScreen | OffersScreen | `offers_create` | كلها |
| TablesPicposScreen | TablesScreen | `tables_manage` | كلها |
| PurchasesPicposScreen | PurchaseInvoicesScreen | `purchases_edit`، `purchases_print` | كلها |
| ReportsPicposScreen | ReportsScreen | `reports_category_profit`، `reports_sales`، `reports_suppliers`، `reports_taxes`، `reports_treasury` | كلها |
| SettingsPicposScreen | SettingsScreen | `delivery_manage`، `kds_settings`، `modifiers_manage`، `roles_manage`، `settings_backup`، `settings_printer`، `users_manage` | كلها |
| BranchesPicposScreen | BranchManagementScreen | `warehouses_view` | كلها |
| ActivityLogPicposScreen | ActivityLogScreen | `pos_add_product`، `pos_barcode_scan`، `pos_discount`، `pos_item_minus`، `pos_item_plus`، `pos_quick_pay`، `pos_search` | كلها |
| EInvoicingPicposScreen | EInvoiceDashboardScreen | `einvoice_cancel`، `einvoice_submit` | كلها |
| JournalEntriesPicPosScreen | JournalEntriesScreen | `accounting_journal` | كلها |
| FixedAssetsPicposScreen | FixedAssetsScreen | `assets_depreciation`، `assets_manage` | كلها |
| ShiftClosePicposScreen | ShiftCloseScreen | `pos_shift_close` | كلها |
| (مجلد) pos_picpos | مجلد pos/ | 48 كوداً (منها 10 فجوة مسجَّلة) | — |
| (مجلد) products_picpos | مجلد products/ | 0 كوداً (منها 0 فجوة مسجَّلة) | — |
| (مجلد) settings_picpos | مجلد settings/ | 0 كوداً (منها 0 فجوة مسجَّلة) | — |
| (مجلد) treasury_picpos | مجلد treasury/ | 4 كوداً (منها 0 فجوة مسجَّلة) | — |
