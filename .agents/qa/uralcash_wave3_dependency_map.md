# خريطة الاعتماد لموجة ع-3 «حذف الكود الميت» (إزالة uralcash)

المنفِّذ: Avalon. تحليل قراءة فقط للشجرة العاملة فوق `d63ce9aa` (مع تعديلات ع-2 غير الملتزم بها).

## 0. المنهج والسكربتات

- كل الأرقام في هذه الوثيقة مقيسة بسكربتات محفوظة في `D:\qa\wave3_map\` (خارج المستودع)، ومخرجاتها الخام في `D:\qa\wave3_map\out\`:
  - `build_graph.py`: يمسح كل `.dart` في `lib/`، ويحلّل `import`/`export`/`part`/`part of` (المسارات `package:picpos_erp/...` والنسبية، والتعليمات متعددة الأسطر، وكل فروع الاستيراد الشرطي `if (dart.library...)`)، ويبني الرسم الموجّه، ويحسب الوصول بـBFS من نقاط الدخول، ويصنّف، ويطبقّن الملفات الميتة. مخرجاته: `graph.json` (الرسم كاملاً)، و`rows.json` (سطر لكل ملف قديم أو ميت فيه المستوردون والمسار من نقطة الدخول والطبقة ومراجع الاختبارات)، و`summary.json`، و`ext_refs.json`.
  - `stats.py` ← `out/stats.txt`؛ و`q1.py` وسكربتات `q*.py` اللاحقة للاستعلامات (كل سكربت يُذكر باسمه بجانب الرقم الذي أنتجه).
- **قاعدة المحافظة:** الحكم «حيّ» يُبنى على الرسم الكامل (أي استيراد يكفي). تحليل «الاستيراد غير المستعمل» (مطابقة أسماء الرموز المعرَّفة في المستورَد مع نص المستورِد) مساعد فقط، ولا يُنقل به ملف إلى «يتيم».
- **حلّ المسارات:** النسبية التي فيها `..` زائدة (مثل `'../../../../../../core/constants/app_constants.dart'` في `lib/presentation/treasury/widgets/payment_voucher_dialog.dart`) تُحلّ كما يحلّها Dart لعناوين `package:`، أي تُقصّ عند جذر `lib/`. بعد هذا التصحيح: صفر استيرادات غير محلولة (قيس بالسكربت `build_graph.py`: `unresolved=[]`).
- **الإرسال الديناميكي:** لا يوجد `pushNamed` ولا `onGenerateRoute` بأسماء ولا `routes:` ولا `dart:mirrors` في `lib/` (بحث نصي؛ النتيجة الوحيدة `onGenerateRoute` في `lib/presentation/shell/app_shell.dart:1295`، وهي تبني `MaterialPageRoute` ثابتاً). لذلك الوصول عبر الاستيراد هو الدليل الكافي. أما `routeName` الموجودة في الكود فهي حقل بيانات (مسارات التوزيع)، لا اسم مسار تنقّل.

## 1. رسم الاستيراد الكامل ونقاط الدخول

(قيس بالسكربت `build_graph.py`)

| المقياس | القيمة |
|---|---|
| ملفات `.dart` في `lib/` | 2,654 |
| أضلاع الرسم | 11,316: `import` 10,543، `import` شرطي 26، `part` 556، `export` 249، `export` شرطي 21 |
| ملفات `part` | 556 (555 مكتوبة يدوياً و1 `.g.dart`)؛ منها 77 في المجموعة القديمة |
| نقاط الدخول | `lib/main.dart`، `lib/main_desktop.dart`، `lib/main_web.dart`، `lib/main_web_entry.dart`، `lib/app_main_screen.dart`، `lib/app_main_screen_catalog.dart` (لا يوجد `main()` آخر في `lib/`: فقط `lib/main.dart:85` و`lib/main_web_entry.dart:26`) |
| ملفات يصل إليها شيء من نقاط الدخول | **2,314** |
| ملفات لا يصل إليها شيء (ميتة) | **340** (17,741 سطراً منها خارج المجموعة القديمة، انظر §3-هـ) |
| أضلاع مشبوهة بأنها «استيراد غير مستعمل» | 22 (تحليل مساعد، قائمتها في `out/stats.txt`)؛ ملف واحد فقط يصل إليه شيء عبرها وحدها: `lib/presentation/screens/sales_orders_status_ui.dart` (عبر `lib/presentation/screens/sales_orders_screen.dart:19`) |

**الاستيراد الشرطي:** كل الفروع أضلاع، فكلا الطرفين حيّ متى كان المستورِد حيّاً. الأزواج التي تمسّ المجموعة القديمة:
- `lib/presentation/settings_picpos/screens/branches_picpos_screen.dart:65` ← `lib/presentation/screens/pos_terminals_screen.dart` (فرع io) / `settings_picpos/widgets/terminals_body_web.dart` (فرع web).
- `lib/presentation/shared_widgets/open_shift_prompt.dart:28` ← `lib/presentation/pos/widgets/pos_opening_balance_dialog.dart` / `shared_widgets/shift_unavailable_dialog_web.dart`.
- `lib/presentation/widgets/settings/backup_restore_widget.dart:1` و`company_info_widget.dart:1` ← نسختا `_io`/`_web`.
- `lib/presentation/shell/app_shell.dart:34` و`lib/app_main_screen.dart:110` و`lib/main.dart:57` ← `main_desktop.dart`/`main_web.dart`.

**بنية الكتالوج بعد ع-2:** لم يبق «كتالوج قديم». `lib/app_main_screen_catalog.dart` (وهو `part of 'app_main_screen.dart'`) كتالوج واحد شاشاته PicPos (مثلاً `AppScreen.pos` ← `PicPosPosScreen` في `lib/app_main_screen_catalog.dart:14-19`)، **لكنه ما زال يبني 13 شاشة من المجلدات القديمة مباشرة** (مستوردة في `lib/app_main_screen.dart:65-109`):

| سطر في الكتالوج | الشاشة القديمة | `AppScreen` |
|---|---|---|
| `app_main_screen_catalog.dart:137` | `RegionManagementScreen` | `regions` |
| `:143` | `KitchenDisplayScreen` | `kitchen` |
| `:158` | `HRScreen` | `hr` |
| `:313` | `StockRequisitionsScreen` | `stockRequisitions` |
| `:331` | `LoyaltyScreen` | `loyalty` |
| `:365` (وأيضاً `app_main_screen_lifecycle.dart:120`) | `FiscalYearScreen` | `fiscalYear` |
| `:371` | `StockMovementsScreen` | `stockMovements` |
| `:377` | `PurchaseOrdersScreen` | `purchaseOrders` |
| `:441` | `SalesOrdersScreen` | `salesOrders` |
| `:447` | `BranchPerformanceScreen` | `branchPerformance` |
| `:453` | `HelpCenterScreen` | `helpCenter` |
| `:591` | `SyncConflictsScreen` | `syncConflicts` |
| `:597` | `AuditDashboardScreen` | `auditDashboard` |

هذه شاشات **تعرضها PicPos اليوم** (لا توجد لها نسخة picpos في الكتالوج). لذلك يُعدّ الكتالوج نقطة دخول PicPos مشروعة، ولا يمكن استبعاد الوصول عبره. فكل ملف قديم يصل إليه شيء من نقاط الدخول هو فئة (أ). ملاحظة: `lib/presentation/sales_orders_picpos/sales_order_form_picpos.dart` ونظيره `quotations_picpos/quotation_form_picpos.dart` ميتان (§3-هـ)، أي أن «أوامر البيع» تُعرض بالشاشة القديمة.

## 2. المجموعة القديمة (المجلدات الفعلية)

**التعريف المطبّق (في `build_graph.py`، الدالة `is_legacy`):** كل ملف تحت `lib/presentation/` لا يحوي أيّ مقطع من مساره المجلدي كلمة `picpos`، يضاف إليه `lib/core/theme/app_theme.dart` و`lib/core/theme/app_colors.dart`. المجموع **618 ملفاً / 206,694 سطراً** (قيس بالسكربت `stats.py`). الرقم «92» الوارد في التكليف يقلّ كثيراً عن الواقع.

| المجلد | ملفات حيّة | ملفات ميتة | أسطر حيّة | أسطر ميتة |
|---|---|---|---|---|
| `lib/presentation/screens` | 203 | 124 | 66,727 | 60,084 |
| `lib/presentation/widgets` | 106 | 27 | 24,953 | 8,817 |
| `lib/presentation/pos` | 52 | 34 | 16,164 | 10,108 |
| `lib/presentation/shared_widgets` | 13 | 8 | 1,871 | 1,106 |
| `lib/presentation/shell` | 12 | 0 | 3,282 | 0 |
| `lib/presentation/treasury` | 11 | 0 | 5,414 | 0 |
| `lib/presentation/products` | 3 | 4 | 964 | 883 |
| `lib/presentation/user_branch_permissions` | 5 | 0 | 1,242 | 0 |
| `lib/presentation/exchange` | 3 | 0 | 1,284 | 0 |
| `lib/presentation/providers` | 3 | 0 | 920 | 0 |
| `lib/presentation/kitchen` | 2 | 0 | 1,178 | 0 |
| `lib/presentation/settings` | 0 | 3 | 0 | 489 |
| `lib/presentation/dialogs` | 0 | 1 | 0 | 657 |
| `lib/presentation/db_key` | 1 | 0 | 337 | 0 |
| `lib/presentation/touch_keyboard` | 1 | 0 | 50 | 0 |
| `lib/core/theme` (`app_theme`، `app_colors`) | 2 | 0 | 164 | 0 |
| **المجموع** | **417** | **201** | **124,550** | **82,144** |

**السمات بعد ع-2:**
- `lib/core/theme/app_theme.dart` (18 سطراً): واجهة رقيقة فقط، فيها `lightTheme`/`darkTheme` تحيلان إلى `PicPosTheme` (`app_theme.dart:14,16`). مستورِدها الوحيد `lib/main.dart:32`. **حيّ**، ويمكن طيّه لاحقاً بأن يستعمل `main.dart` `PicPosTheme` مباشرة.
- `lib/core/theme/app_colors.dart` (144 سطراً، `class AppColors` في `app_colors.dart:14`): **ليس قديماً فعلاً**. يستورده 568 ملفاً: 219 من PicPos و14 من النواة و201 من القديم، و`picpos_theme.dart:25` نفسه يعتمد عليه. **يبقى** (§5).
- بقية ملفات `lib/core/theme/` (`picpos_theme*.dart`، `core_surface_colors.dart`، `readable_colors.dart`، `mono_text_style.dart`، `table_status_*.dart`) مشتركة أو PicPos، وخارج المجموعة.

**«التخطيطات»:** لم يبق ملف تخطيط قديم خاص بالعلامة. `lib/core/config/pos_layout_policy.dart` نواة (§6)، و`lib/presentation/widgets/touch_keyboard/layouts/{arabic,english,numeric}_layout.dart` تخطيطات لوحة مفاتيح اللمس (§3).

ملف واحد في مجلد قديم يحمل اسم picpos: `lib/presentation/providers/pending_picpos_report.dart` (حيّ).

## 3. التصنيف إلى أربع فئات

(قيس بالسكربتين `build_graph.py` و`q1.py`/`q2.py`. القوائم الكاملة ملف ملف في الملاحق أ وب وج آخر الوثيقة.)

| الفئة | ملفات | أسطر | الدليل |
|---|---|---|---|
| **(أ) حيّ، تستعمله PicPos أو نواة حيّة** | **417** | 124,550 | يصل إليه شيء من نقاط الدخول؛ أقصر مسار BFS لكل ملف في `rows.json` (الحقل `path`) |
| ↳ أ-1: يستورده مباشرة ملف غير قديم حيّ (PicPos أو نواة أو جذر `lib/`) | 209 | 73,570 | منها 175 يستوردها ملف `presentation/*picpos*` مباشرة، و39 يستوردها جذر `lib/` (`main.dart` أو `app_main_screen.dart`) |
| ↳ أ-2: لا يصل إليه شيء إلا عبر ملفات قديمة حيّة (تبعية تابعة) | 208 | 50,980 | تبقى ما بقي مستورِدها في أ-1 |
| **(ب) يتيم تماماً: لا مستورِد له إطلاقاً في `lib/`** | **79** | 31,515 | درجة الدخول صفر (الطبقة 0) ولا يصل إليه شيء من نقاط الدخول |
| **(ج) يتيم بالسلسلة: مستوردوه كلهم ميتون** | **122** | 50,629 | الطبقات 1 إلى 4؛ منها 44 ملف `part` يُحذف مع مالكه |
| **(د) غامض** | انظر القائمة أدناه | — | — |

**توزيع طبقات الحذف للقديم الميت** (الطبقة ك = لا يستورده بعد حذف الطبقات السابقة إلا ما هو فيها؛ حُسبت على كل الملفات الميتة قديمها ونواتها معاً، ولا دورات):

| الطبقة | ملفات قديمة | أسطر |
|---|---|---|
| 0 (= فئة ب) | 79 | 31,515 |
| 1 | 96 | 42,211 |
| 2 | 18 | 4,889 |
| 3 | 6 | 2,582 |
| 4 | 2 | 947 |

الحذف في دفعة واحدة لطبقات متعددة آمن من ناحية الترجمة ما دامت كلها ميتة. الترتيب يهمّ فقط إن قُسّمت الدفعات، فعندها تُحذف الطبقة 0 أولاً، ثم 1، وهكذا. وملف `part` يُحذف دائماً في دفعة مالكه.

**أبرز ما يقوله الرسم:**
- شاشات البيع القديمة `lib/presentation/pos/screens/pos_main_screen.dart` و`table_pos_screen.dart` وأجزاؤهما ميتة (§6).
- `lib/presentation/screens/dashboard_screen.dart` و`analytics_dashboard_screen.dart` و`branch_management_screen.dart` ميتة، ومعها ملفات الطبقات التابعة لها (الملحق ب).
- 52 ملفاً من `lib/presentation/pos/` حيّة (§6).

### (د) الحالات الغامضة وما يحسمها

1. **حيّ عبر استيراد شرطي فقط** (5 ملفات، تُعدّ حيّة، فئة أ):
   - `lib/presentation/shared_widgets/shift_unavailable_dialog_web.dart` (فرع web في `open_shift_prompt.dart:28`).
   - `lib/presentation/widgets/settings/backup_restore_widget_{io,web}.dart` و`company_info_widget_{io,web}.dart` (عبر `export` شرطي في السطر 1 من الملف الأب).
   - **الحسم:** لا تُحذف إلا مع الملف الأب. فرع web حيّ لأن `main_web_entry.dart` نقطة دخول.
2. **حيّ عبر استيراد يبدو غير مستعمل فقط:** `lib/presentation/screens/sales_orders_status_ui.dart` (المستورِد الوحيد `sales_orders_screen.dart:19`، ولم يُعثر فيه على أي رمز من رموزه).
   - **الحسم:** `flutter analyze`، فإن ظهر `unused_import` يُحذف الاستيراد ثم الملف. لم أشغّله لأنه ممنوع في هذا التكليف.
3. **ميت لكن `test/` يستورده:** 39 ملفاً قديماً ميتاً (الملحق ب، عمود «اختبارات تستورده»).
   - لا يستعمله التطبيق، فحذفه آمن للتطبيق، لكنه يكسر هذه الاختبارات.
   - **الحسم:** فرز كل اختبار بين «شاشة قديمة صرف» تُحذف و«حارس سلوك» يُعاد توجيهه إلى نظير PicPos (§7).
4. **ميت ويُذكر اسمه نصاً في `test/` دون استيراد:** 148 ملفاً قديماً. هذه في الغالب اختبارات بنيوية تقرأ الملف من القرص بمساره، مثل `File('lib/presentation/...')`، وستفشل بـ«ملف غير موجود» أو تفقد خط أساسها (§7).
5. **مذكور اسمه في تعليقات ملفات PicPos حيّة:** مثلاً `lib/presentation/pos_picpos/screens/picpos_pos_operations.dart:6,23,26` يذكر `pos_main_operations.dart`، و`categories_picpos_screen.dart:2,5,44` يذكر `categories_screen.dart`. هذه رؤوس «فورك من …».
   - بالمجمل 75 ملفاً قديماً حيّاً و87 ميتاً لها ذكر نصي داخل `lib/` (قيس بالسكربتين `q2.py` و`q4_appendices.py`). القائمة في `rows.json`، الحقل `lib_string_refs`، وفيها ضجيج من مطابقة أسماء عامة مثل `pos.dart` و`settings.dart`.
   - لا أثر لها في الترجمة، لكن حارس الفورك قد يعتمد عليها (§7).
6. **`part`:** 77 ملف `part` في المجموعة القديمة، وحكم كلٍّ منها حكم مالكه آلياً، فلا غموض.
7. **reflection وأسماء المسارات النصية:** لا يوجد شيء منها (§0)، فلا ملف ينتمي إلى (د) لهذا السبب.
8. **`mobile*/` و`packages/` و`server/`:** لا تستورد شيئاً من `lib/` (§4).

### هـ. ميتات خارج المجموعة القديمة (خارج نطاق ع-3 لكنها تظهر في الرسم)

هي 139 ملفاً / 17,741 سطراً (قيس بالسكربت `stats.py`): 119 في النواة (`core`/`data`/`domain`/`services`/`web`) و20 في مجلدات picpos. أبرزها:
- **سلسلة `lib/domain/usecases/**`** كاملة (عبر البرميل `usecases.dart`)، و`lib/domain/entities/*`، و`lib/core/core.dart`، و`lib/domain/domain.dart`.
- **`lib/presentation/sales_orders_picpos/{sales_order_form_picpos,picpos_doc_*}.dart` و`quotations_picpos/quotation_form_picpos.dart`:** نماذج PicPos جديدة لم تُربط بعد. هي ميتة لكنها **ليست قديمة، فلا تُحذف في ع-3**، ويقرّر المالك مصيرها.
- `lib/core/strategies/industry_mode_strategy.dart`: مستوردها الوحيد `lib/presentation/pos/widgets/pos_header.dart:8`، وهو ميت. سيصير يتيماً تماماً بعد حذفه.
- 6 ملفات ميتة لكن `tool/` يستوردها (§4)، فلا تُحذف.

## 4. الاعتماد الخارجي (mobile*/packages/server/tool)

(قيس بالسكربتين `build_graph.py` ← `ext_refs.json` و`q3.py`. يشمل الاستيراد بـ`package:picpos_erp/` وبالمسار النسبي إلى `lib/`.)

| المجلد | ملفات `.dart` | تستورد من `lib/` | ملفات `lib/` المستوردة | منها قديمة | منها ميتة |
|---|---|---|---|---|---|
| `mobile/`، `mobile_admin/`، `mobile_pos/`، `mobile_warehouse/` | 72 + 49 + 97 + 86 | 0 | 0 | — | — |
| `packages/` | 113 | 0 | 0 | — | — |
| `server/` | 46 | 0 | 0 | — | — |
| `web_app/` | 23 | 0 | 0 | — | — |
| `tool/` | 77 | 29 | 59 | 0 | 6 (كلها نواة) |
| `scripts/` | 4 | 1 | 1 | 0 | 0 |
| `integration_test/` | 13 | 6 | 14 | 4 (كلها حيّة أصلاً) | 0 |
| `test/` | 2,245 | 1,998 | 1,266 | (§7) | (§7) |

ولا يذكر أي `pubspec.yaml` تحت `mobile*/` أو `packages/` الحزمةَ `picpos_erp` (بحث نصي).

- **قديم يستورده `integration_test/support/visual_harness.dart`:** `lib/presentation/screens/first_run/first_run_finish.dart` و`provisioning_providers.dart` و`lib/presentation/screens/setup_wizard/setup_finish_runner.dart` و`setup_persistence_riverpod.dart`. الأربعة حيّة في فئة أ أصلاً (مسار الإعداد الأول من `lib/main.dart:38` ← `provisioning_gate.dart`).
- **ميت يستورده `tool/` (حيّ بحكم الاعتماد الخارجي، لا يُحذف):**
  - `lib/core/edition/license_issue_args.dart` و`license_payload.dart` و`lib/core/utils/license_encoding.dart` ← `tool/license/issue_license.dart`، و`generate_keypair.dart`.
  - `lib/data/database/extensions/loyalty_dao.dart` ← `tool/synthetic_db/sd_ops3.dart`.
  - `lib/domain/usecases/offers/apply_offers_usecase.dart` ← `tool/synthetic_db/sd_sales.dart`.
  - `lib/services/scale_xls_writer.dart` ← `tool/gen_nvk_sample.dart`.
- **الخلاصة لـع-3:** لا يمسّ أيُّ اعتماد خارجي غيرَ `test/` ملفاً قديماً ميتاً.

## 5. جدول الملفات القديمة الحيّة التي تستعملها PicPos (فئة أ)

(قيس بالسكربتات `q4_appendices.py` و`q6.py`. **الجدول الكامل لكل الملفات الـ417 في الملحق أ.**)

**أرقام مرجعية مصحَّحة:**
- عدد الملفات القديمة المختلفة التي يستوردها ملف واحد على الأقل من مجلدات picpos هو **175** لا 130. كلها حيّة، و540 تعليمة استيراد تشير إليها.
- الفارق عن رقم التكليف سببه تعريف المجلد هنا: كل مقطع مسار فيه `picpos`، ويشمل ذلك `picpos_shell`.

**الملفات التي ذكرها التكليف:**

| الملف | أسطر | كل المستوردين | منهم picpos حيّ | نواة حيّ | قديم حيّ | قديم ميت |
|---|---|---|---|---|---|---|
| `widgets/permission_guard.dart` | 680 | 117 | 55 | 0 | 35 | 27 |
| `widgets/report_components.dart` | 388 | 24 | 8 | 0 | 12 | 4 |
| `widgets/branch_warehouse_filter.dart` | 181 | 15 | 2 | 0 | 11 | 2 |
| `widgets/report_filter_bar.dart` | 85 | 13 | **0** | 0 | 11 | 2 |
| `widgets/dialogs/app_confirm_dialog.dart` | 132 | 18 | 2 | 0 | 7 | 9 |

(الجذر `lib/presentation/`. عمود «قديم ميت» محسوب بالطرح، أي هو «مستوردون ميتون» من أي مجموعة.)

أما `report_filter_bar.dart` فلا يستورده أي ملف picpos مباشرة. هو حيّ عبر 13 تقريراً قديماً تحت `lib/presentation/screens/reports/` (أ-2). أقصر مسار له: `lib/app_main_screen.dart` ← `reports_picpos/screens/reports_picpos_screen.dart` ← `screens/reports/category_profit_report_screen.dart:16` ← `widgets/report_filter_bar.dart`. معنى ذلك أن **تقارير PicPos تعرض تقارير قديمة** كما هي.

**ملخص الحكم على الـ417:**

| الحكم | ملفات |
|---|---|
| نقل إلى `lib/presentation/shared/` (مكوّن واجهة تستورده PicPos مباشرة) | 120 |
| نقل إلى `lib/application/` أو `core/` (provider/controller/notifier/service تستورده PicPos) | 23 |
| يبقى مؤقتاً: شاشة قديمة تستوردها شاشة picpos (أصل فورك يُستعمل فعلاً، مثل `settings_screen.dart` و`reports_screen.dart`). يُطوى في نظيره لاحقاً | 31 |
| يبقى: شاشة يعرضها الكتالوج أو الإقلاع (§1) | 15 |
| يبقى: مكوّن قشرة أو إقلاع (`shell/*`، أشرطة `main.dart`) | 17 |
| يبقى: نواة سمة (`app_colors`، `app_theme`) | 2 |
| يبقى: تستورده النواة فقط | 1 |
| يتبع مستورده القديم الحيّ (أ-2) | 208 |

**المضلِّل:** 174 ملفاً يستوردها ملف picpos مباشرة وتقع في مجلد يوحي بأنها قديمة. هذه **أولوية النقل قبل أي حذف** (§8، الدفعة 0).

**الأعلى أثراً** (أعلى 20 حسب مستوردي PicPos الحيّين):

| الملف | أسطر | picpos / نواة / قديم (حيّون) | المقترح |
|---|---|---|---|
| `core/theme/app_colors.dart` | 145 | 219 / 14 / 201 | يبقى (نواة سمة، `picpos_theme.dart:25` يعتمد عليه) |
| `presentation/widgets/permission_guard.dart` | 680 | 55 / 0 / 35 | نقل إلى `shared/` |
| `presentation/pos/providers/cart_controller.dart` | 1,410 | 9 / 2 / 21 | نقل إلى `application/` (يستورده أيضاً `lib/app_main_screen.dart:41`) |
| `presentation/widgets/report_components.dart` | 388 | 8 / 0 / 12 | نقل إلى `shared/` |
| `presentation/screens/reports/report_export_guard.dart` | 64 | 7 / 0 / 12 | نقل إلى `shared/` |
| `presentation/widgets/print_decision_toast.dart` | 21 | 6 / 0 / 0 | نقل إلى `shared/` |
| `presentation/screens/inventory/inventory_notifier.dart` | 162 | 5 / 0 / 0 | نقل إلى `application/` |
| `presentation/pos/providers/pos_closing_controller.dart` | 828 | 4 / 0 / 0 | نقل إلى `application/` |
| `presentation/pos/providers/pos_notification_provider.dart` | 208 | 4 / 0 / 4 | نقل إلى `application/` |
| `presentation/shared_widgets/return_draft_support.dart` | 100 | 4 / 0 / 3 | نقل إلى `shared/` |
| `presentation/widgets/common/common.dart` (برميل) | 13 | 4 / 0 / 1 | نقل إلى `shared/` |
| `presentation/widgets/compact_date_picker.dart` | 76 | 4 / 0 / 0 | نقل إلى `shared/` |
| `presentation/products/providers/products_controller.dart` | 589 | 3 / 0 / 3 | نقل إلى `application/` |
| `presentation/screens/coa/coa_shared.dart` | 30 | 3 / 0 / 2 | نقل إلى `shared/` |
| `presentation/screens/providers/distribution_controller.dart` | 101 | 3 / 0 / 0 | نقل إلى `application/` |
| `presentation/touch_keyboard/providers/touch_mode_provider.dart` | 50 | 3 / 1 / 2 | نقل إلى `application/` |
| `presentation/pos/providers/checkout_controller.dart` | 555 | 2 / 0 / 4 | نقل إلى `application/` |
| `presentation/pos/providers/pos_controller.dart` | 357 | 2 / 0 / 5 | نقل إلى `application/` |
| `presentation/screens/products/widgets/product_edit_dialog.dart` | 1,822 | 2 / 0 / 1 | نقل إلى `shared/` |
| `presentation/screens/purchase_orders_screen.dart` | 822 | 2 / 2 / 0 | يبقى (في الكتالوج `:377`) |

**قاعدة عمود «المقترح» (آلية، في الدالة `verdict` من `q4_appendices.py`):**
- لا مستورد غير قديم ← «يتبع».
- مستورَد من جذر `lib/` فقط ← «يبقى».
- مستورَد من picpos وهو provider/controller ← `application/`.
- شاشة `*_screen.dart` تحت `screens/` ← «يبقى مؤقتاً».
- غير ذلك ← `shared/`.

**تحذير:** النقل (إعادة التسمية) يغيّر مسارات تعليمات الاستيراد ومسارات الاختبارات البنيوية التي تقرأ الملفات نصاً (§7). لذلك يُقترح ألّا يُنقل شيء في ع-3 إلا ما يلزم لتوضيح الحدود، وأن يُكتفى في ع-3 **بعدم حذف أي ملف من الملحق أ**.

## 6. مفاهيم نقطة البيع السريع

(قيس بالسكربتين `q7_pos.py` ← `out/q7_pos.txt` و`q8_pos.py`.)

**الجواب المختصر:**
- شاشة «البيع السريع» المعروضة في الكتالوج (`lib/app_main_screen_catalog.dart:14-19`: `AppScreen.pos` ← `const PicPosPosScreen()`) هي **نسخة picpos مستقلة الهيكل**: `class PicPosPosScreen` في `lib/presentation/pos_picpos/screens/picpos_pos_screen.dart:129`.
- لكنها **ليست مستقلة الاعتماد**. ملفات `lib/presentation/pos_picpos/**` (51 ملفاً) تستورد مباشرة **28 ملفاً قديماً**: **21 من `lib/presentation/pos/`** و7 من غيره (`exchange/exchange_flow.dart`، `shared_widgets/open_shift_prompt.dart`، `widgets/permission_guard.dart`، `widgets/dialogs/app_confirm_dialog.dart`، `widgets/print_decision_toast.dart`، `widgets/invoice_ref_text.dart`، `core/theme/app_colors.dart`).
- شاشة البيع القديمة نفسها `PosScreenV2` (`lib/presentation/pos/screens/pos_main_screen.dart:66`) **ميتة** (طبقة 0، بلا أي مستورد)، ومعها أجزاؤها `pos_main_dialogs`/`pos_main_operations`/`pos_main_print_ops` (طبقة 1).
- أما `TablePosScreen` (`lib/presentation/pos/screens/pos_table_service_screen.dart:41`) فهي **حيّة**، وطريقها: `app_main_screen.dart` ← `tables_picpos/screens/tables_picpos_screen.dart` ← `screens/tables_screen.dart:20` ← `pos_table_service_screen.dart`. أي أن شاشة الطاولات في PicPos تفتح شاشة بيع الطاولات القديمة.
- لا يوجد `lib/presentation/screens/pos*` إلا `pos_terminals_screen.dart`، وهي حيّة عبر الاستيراد الشرطي في `branches_picpos_screen.dart:65` وعبر `pos_terminals_picpos_screen.dart:6`.

**الجدول: الملف القديم ← مستوردوه من PicPos البيع السريع ← الحكم**

| الملف القديم | أسطر | مستوردوه من `pos_picpos/**` (ملف:سطر) | الحكم |
|---|---|---|---|
| `presentation/pos/providers/cart_controller.dart` | 1,410 | 9 ملفات، منها `picpos_pos_screen.dart:50` و`providers/picpos_search_controller.dart:45` و`widgets/picpos_invoice_header.dart:10` و`widgets/picpos_items_table.dart:13` (+ `lib/app_main_screen.dart:41`) | **يُنقل** (قلب السلة؛ منطق لا واجهة) |
| `presentation/pos/providers/checkout_controller.dart` | 555 | `picpos_pos_screen.dart:51`، `providers/picpos_last_invoice_provider.dart:4` | يُنقل |
| `presentation/pos/providers/pos_controller.dart` | 357 | `picpos_pos_screen.dart:52`، `widgets/picpos_last_invoice_dialog.dart:10` | يُنقل |
| `presentation/pos/providers/pos_notification_provider.dart` | 208 | `picpos_pos_screen.dart:53`، `widgets/picpos_items_table.dart:16`، `widgets/picpos_last_invoice_dialog.dart:11` | يُنقل |
| `presentation/pos/services/scale_barcode_handler.dart` | 397 | `picpos_pos_screen.dart:55`، `providers/picpos_search_controller.dart:44` | يُنقل |
| `presentation/pos/services/pos_shortcut_visibility.dart` | 59 | `widgets/picpos_pos_shortcuts.dart:6` | يُنقل |
| `presentation/pos/logic/open_shift_gate.dart` | 52 | `widgets/picpos_switch_user_dialog.dart:10` | يُنقل |
| `presentation/pos/dialogs/quick_add_product_dialog.dart` | 243 | `picpos_pos_screen.dart:56` | يبقى/يُنقل |
| `presentation/pos/dialogs/unit_selection_dialog.dart` | 163 | `picpos_pos_screen.dart:57` | يبقى/يُنقل |
| `presentation/pos/widgets/held_orders_dialog.dart` | 311 | `picpos_pos_screen.dart:58` | يبقى/يُنقل |
| `presentation/pos/widgets/pos_cash_tendering_dialog.dart` | 337 | `picpos_pos_screen.dart:59` | يبقى/يُنقل |
| `presentation/pos/widgets/pos_customer_selection_dialog.dart` | 42 | `picpos_pos_screen.dart:60` (يجرّ `customer_selector_v2.dart`) | يبقى/يُنقل |
| `presentation/pos/widgets/pos_dialogs.dart` | 302 | `picpos_pos_screen.dart:61` | يبقى/يُنقل |
| `presentation/pos/widgets/pos_edit_invoice_dialog.dart` | 416 | `picpos_pos_screen.dart:62` | يبقى/يُنقل |
| `presentation/pos/widgets/pos_previous_expenses_dialog.dart` | 347 | `picpos_pos_screen.dart:63` (يجرّ `pos_expense_dialog.dart`) | يبقى/يُنقل |
| `presentation/pos/widgets/pos_previous_invoices_dialog.dart` | 567 | `picpos_pos_screen.dart:64` | يبقى/يُنقل |
| `presentation/pos/widgets/pos_product_selection_panel.dart` | 124 | `picpos_pos_screen.dart:65` (يجرّ `product_grid.dart` و`product_card.dart` و`pos_layout_policy`) | **يبقى/يُنقل: لوحة الأصناف نفسها قديمة** |
| `presentation/pos/widgets/pos_opening_balance_dialog.dart` | 156 | `picpos_pos_screen.dart:28` (+ `lib/app_main_screen.dart:120`، وفرع io في `shared_widgets/open_shift_prompt.dart:28`) | يبقى/يُنقل |
| `presentation/pos/widgets/pos_invoice_items_view.dart` | 137 | `widgets/picpos_last_invoice_dialog.dart:12` | يبقى/يُنقل |
| `presentation/pos/widgets/modifier_selection_dialog.dart` | 635 | `widgets/picpos_items_table.dart:14` | يبقى/يُنقل |
| `presentation/pos/widgets/cart/cart_discount_dialog.dart` | 288 | `widgets/picpos_invoice_discount_dialog.dart:4` | يبقى/يُنقل |
| `presentation/exchange/exchange_flow.dart` | 275 | `picpos_pos_screen.dart:49` | يبقى/يُنقل |
| `presentation/shared_widgets/open_shift_prompt.dart` | 123 | `picpos_pos_screen.dart:94` | يبقى/يُنقل |
| `presentation/widgets/permission_guard.dart` | 680 | `picpos_pos_screen.dart:26`، `widgets/picpos_cart_permissions.dart:31`، `widgets/picpos_last_invoice_dialog.dart:13`، `widgets/picpos_top_bar.dart:12` | يُنقل إلى `shared/` |
| `presentation/widgets/dialogs/app_confirm_dialog.dart` | 132 | `picpos_pos_screen.dart:48` | يُنقل إلى `shared/` |
| `presentation/widgets/print_decision_toast.dart` | 21 | `picpos_pos_screen.dart:18`، `widgets/picpos_last_invoice_dialog.dart:14` | يُنقل إلى `shared/` |
| `presentation/widgets/invoice_ref_text.dart` | 10 | `picpos_pos_screen.dart:17`، `widgets/picpos_last_invoice_dialog.dart:16` | يُنقل إلى `shared/` |
| `core/theme/app_colors.dart` | 145 | 16 ملفاً، منها `picpos_pos_screen.dart:12` | يبقى |

«يبقى/يُنقل» = لا يُحذف في ع-3 أبداً. نقله إلى `lib/presentation/pos_picpos/` أو `shared/` قرار تنظيمي اختياري.

**بقية `lib/presentation/pos/`:**
- **52 ملفاً حيّاً** (16,164 سطراً): الـ21 من `pos/` في الجدول أعلاه، و31 تابعاً لها أو لشاشة الطاولات. كلها داخل الإغلاق المتعدّي لـ`pos_picpos/**` (قيس بالسكربت `q8_pos.py`: صفر ملفات حيّة من `pos/` خارج هذا الإغلاق).
  - أمثلة مسارات: `product_grid.dart` ← عبر `pos_product_selection_panel.dart:8`. `payment_sheet.dart` و`pos_search_controller.dart` و`table_pos/*` و`table_pos_*.dart` ← عبر `TablePosScreen`. `hold_cart_before_leaving.dart` ← `lib/presentation/shell/app_shell_cart_gate.dart:12`.
- **34 ملفاً ميتاً** (10,108 أسطر)، **آمنة للحذف**:
  - `pos_main_screen.dart` وأجزاؤه الثلاثة، و`pos_header.dart` و`header/*`، و`pos_cart_panel.dart`، و`cart_view.dart`، و`cart_item_tile.dart`، و`cart_item_modifier_panel.dart`، و`cart/cart_totals_panel.dart`، و`cart/cart_payment_selector.dart`، و`cart/total_row.dart`.
  - و`pos_cashier_closing_dialog.dart` (1,075 سطراً؛ نظيرها الحيّ `shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart`)، و`pos_offers_dialog.dart`، و`dialogs/*` ما عدا `quick_add_product_dialog` و`unit_selection_dialog`، والبرميلان `pos.dart` و`pos_widgets.dart`.
  - القائمة الكاملة بطبقاتها في الملحق ب.
- **تنبيه للمراجعة:** ملفات PicPos حيّة تذكر في تعليقاتها أسماء ملفات قديمة ميتة، مثل `pos_picpos/screens/picpos_pos_operations.dart:6,23,26` و`picpos_pos_decisions.dart:4,16,194` (تذكر `pos_main_operations.dart`)، و`widgets/picpos_payment_panel.dart:6` (يذكر `cart_payment_selector.dart`/`cart_totals_panel.dart`). هذا يعني أن **منطق هذه الملفات القديمة نُسخ (فورك) إلى PicPos ولم يُستورد**. حذف الأصل لا يكسر الترجمة، لكنه يكسر أي اختبار تكافؤ يقارن الفورك بأصله (§7).

**`lib/core/config/pos_layout_policy.dart` بعد ع-2:**
- لا يستورد أي ملف من `lib/` (قيس بالسكربت `q7_pos.py`: أضلاعه الصادرة فارغة، فيه `package:flutter/widgets.dart` فقط في السطر 1). `current` يعيد `picpos` (`pos_layout_policy.dart:90`).
- مستورداه الوحيدان **ملفان قديمان حيّان**: `presentation/pos/widgets/pos_product_selection_panel.dart:4` و`product_grid.dart:8`.
- بقايا يمكن طيّها لاحقاً (ليست حذف ملفات): الثابت `stacked` (`:55`) و`forBrand` (`:86`).
- **الحكم:** يبقى. لا يعتمد على قديم، والقديم الحيّ يعتمد عليه.

## 7. الاختبارات

(قيس بالسكربت `q9_tests.py` ← `out/q9.txt` و`out/tests_importing_dead.json` و`out/tests_literal_dead.json` و`out/parity_pairs.json`. مسح `test/**` كله: 2,245 ملفاً.)

**الأرقام:**
- **41 ملف اختبار يستورد ملفاً قديماً ميتاً**: 29 في `widget/`، و10 في `unit/`، و2 في `presentation/`. القائمة الكاملة في `tests_importing_dead.json`، وعمود «اختبارات تستورده» في الملحق ب.
- **37 ملف اختبار يذكر مسار ملف قديم ميت نصاً** (`lib/...dart` أو `presentation/...dart`): 11 `structural`، و6 `static`، و10 `unit`، و10 `widget`.
- **148 ملفاً قديماً ميتاً يُذكر اسمه** (لا مساره الكامل) في ملف اختبار واحد على الأقل (عمود «تذكره نصاً» في الملحق ب). هذا قياس واسع فيه ضجيج.

### 7-أ. `test/structural/picpos_permission_parity_test.dart`: الأكثر تأثراً، ويجب تعديله في نفس دفعة الحذف

- **أزواج `_routerPairClasses` (`:273-315`)، 41 زوجاً:**
  - **4 أصولها حيّة فتبقى:** `TablesScreen` ← `screens/tables_screen.dart`، و`TreasuryScreen` ← `screens/treasury_screen.dart`، و`EInvoiceDashboardScreen` ← `screens/e_invoice_dashboard_screen.dart`، و`ReportBuilderScreen` ← `screens/report_builder_screen.dart`.
  - **37 أصولها ميتة**، وهي 32 ملفاً مختلفاً، لأن `ProductsScreen` مكرر مرتين و`InventoryScreen` 3 مرات و`FinancialStatementsScreen` 3 مرات.
  - **الأزواج التي سيُحذف أصلها:** `PosScreenV2`، `OffersScreen`، `ProductsScreen`×2، `CategoriesScreen`، `UnifiedPartiesScreen`، `InventoryScreen`×3، `PurchaseInvoicesScreen`، `ReportsScreen`، `SettingsScreen`، `BranchManagementScreen`، `AnalyticsDashboardScreen` (L1)، `SalesInvoicesScreen`، `ActivityLogScreen` (L1)، `InventoryBondsScreen`، `StockTransferScreen`، `ScalePluExportScreen`، `DistributionScreen`، `ManufacturingScreen`، `OperationalExpensesScreen`، `ChartOfAccountsScreen`، `AccountMappingSettingsScreen` (L1)، `JournalEntriesScreen`، `CostCentersScreen`، `CommercialPapersScreen`، `FixedAssetsScreen`، `GeneralLedgerScreen`، `LandedCostScreen`، `CycleCountScreen`، `SalesReturnsScreen` (L1)، `PurchaseReturnsScreen`، `ShiftCloseScreen`، `FinancialStatementsScreen`×3 (L1). الباقي L0.
  - مسار كل أصل وطبقته في `out/parity_pairs.json`.
- **اختبارات ستفشل عمداً عند حذف الأصول:**
  1. «كلُّ زوجٍ مثبَّتٍ يُحَلّ» (`:603-617`): يفشل شرط التساوي إلى أن تُحذف الأزواج، **ثم يفشل الشرط `greaterThanOrEqualTo(20)` (`:614`) نهائياً** لأنه لن يبقى إلا 4 أزواج.
  2. «والفوركاتُ الخمسُ الجديدةُ داخلَ المدى» (`:634-651`): يتطلب `landed_cost_picpos` و`fixed_assets_picpos` و`analytics_picpos` ضمن الأزواج، وأصولها ميتة، فيفشل.
  3. «كلُّ توأمٍ في المجلدات موجودٌ فعلاً» (`:654-667`): `_twins` (`:35-40`) يضم `settings`، ومجلد `lib/presentation/settings/` **ميت كله** (3 ملفات). حذفه يُسقط الاختبار. أما `pos` و`treasury` و`products` فتبقى مجلداتها، وإن كان في `products/` 4 ملفات ميتة من 7.
  4. «والسجلُّ يتقلّص» (`:760-776`) ومعه «ولا شاهدَ بائت» (`:709-724`): من أكواد `PermissionEnforcementRegistry.picposParityGaps` (`lib/core/permissions/permission_enforcement_registry.dart:162-347`) لا يذكر **7** منها في نطاق الأصول إلا ملفان ميتان:

     | الكود | يذكره (بعد تجريد التعليقات) |
     |---|---|
     | `pos_keyboard`، `pos_table_bill`، `pos_table_select`، `pos_offers`، `pos_low_stock_alert`، `pos_notifications` | `pos/widgets/pos_header.dart` فقط (ميت) |
     | `pos_deleted_items` | `pos/widgets/pos_deleted_items_dialog.dart` فقط (ميت) |
     | `tables_add_items`، `tables_cancel`، `tables_checkout` | `pos/widgets/table_pos/table_pos_summary.dart` (حيّ، فيبقى) |

     حذف `pos_header.dart` و`pos_deleted_items_dialog.dart` يُخرج الأكواد السبعة من «الفجوات». عندها يجب حذفها من `picposParityGaps` ومن `_absenceWitness` (`:428-432`) و`_witnessExempt` (`:485-488`) **في الكوميت نفسه**.
- **خطر جوهري (حكم):** آلية هذا الحارس تستمد معرفتها من الأصول القديمة: «كود يذكره الأصل ولا يذكره التوأم». بحذف 32 أصلاً يفقد الحارس مصدر معلومته **بصمت**، فأي صلاحية كانت محروسة في الأصل الميت فقط ولم تُنقل إلى التوأم تختفي من الرادار.
  - **المقترح قبل الحذف (الدفعة 0):** تشغيل `_currentGaps()` ومقارنته الآن، ثم تجميد «قائمة الأكواد المحروسة في التوأم» خطَّ أساس إيجابياً (كل كود منها يجب أن يبقى مذكوراً في سطح PicPos). بعد ذلك يُعاد تصميم الحارس ليقيس على خط الأساس بدل الأصل.

### 7-ب. حراس بنيوية أخرى

| الاختبار | الأثر |
|---|---|
| `test/static/picpos_screen_fork_guard_test.dart` (التوأمان `TablesPicposScreen`↔`TablesScreen` و`ProductsPicposScreen`↔`ProductsScreen`، `:17-20`) | يقرأ `lib/app_main_screen.dart` فقط، ويؤكد أن الأصل **لا يُبنى** (`isFalse`، `:27-31`). حذف `products_screen.dart` (ميت) لا يكسره. **يبقى كما هو**، ويُبسَّط لاحقاً. |
| `test/structural/brand_artifact_guard_test.dart` | قائمة السماح `_libLiteralAllowList` (`:40-42`) فيها ملف واحد غير قديم (`lib/data/database/daos/api_key_dao.dart`). يمسح `lib/` بحثاً عن نص علامة أخرى، والحذف يقلّل المخالفات فقط. **لا أثر**. |
| `test/structural/file_size_ratchet_test.dart` + `file_size_baseline.txt` (169 مدخلاً) | الحذف **لا يُفشله** (`:4`: «تصغير الملف أو حذفه … لا يفشل»). لكن **29 مدخلاً تشير إلى ملفات قديمة ميتة** ستصير بائتة، وتُنظَّف بـ`dart run tool/update_file_size_baseline.dart` (`:5`). و32 مدخلاً لملفات قديمة حيّة: **نقلها (إعادة تسميتها) يُفشله** لأن المسار الجديد فوق 30KB غير مسجَّل، فيجب تحديث الخط مع النقل. |
| `test/widget/picpos_report_bar_test.dart:234-246` | يَعُدّ ملفات `lib/presentation/screens/reports/` التي تذكر `ReportFilterBar` ويشترط ≥ 13. اليوم 13 بالضبط، منها 2 ميتان: `delivery_report_screen.dart` و`tax_report_screen.dart` (قيس بالسكربت `q10.py`). **حذفهما ينزل العدد إلى 11 فيفشل**، فيجب خفض العتبة في الدفعة نفسها. و`:216-232` (≤ 11 شاشة ترسم `AppBar`) ينخفض فقط. |
| `test/structural/report_screens_all_smoked_test.dart` | يطابق شاشات `screens/reports/*_screen.dart` مع `test/widget/reports_screens_smoke_test.dart`، وهذا الأخير **يستورد 4 تقارير ميتة** (`ar_aging_report_screen`، `consumption_report_screen`، `delivery_report_screen`، `tax_report_screen`). يجب حذفها من قائمة الدخان مع الملفات. |
| `test/structural/dark_mode_guard_test.dart` | **سيفشل.** خريطة `_allowlistedFiles` (`:14`) فيها 18 مدخلاً لملفات ميتة (الأسطر 29، 35، 53، 55، 75، 81، 91، 93، 95، 97، 99، 101، 103، 111، 113، 121، 125، 127؛ قيس بالسكربت `q11.py`)، والاختبار يشترط `File(entry.key).existsSync()` (`:328`). كل مدخل يُحذف في دفعة ملفه. |
| `dark_mode_surface_tokens_test`، `coa_panel_replaces_the_dialogs_test`، `journal_balance_single_rule_test`، `manual_journal_sources_test`، `partial_collection_disabled_in_ui_test`، `pos_button_visibility_coverage_test`، `print_decision_hooks_test`، `report_screens_resolve_branch_scope_test`، `hr_payroll_nav_wiring_test` (كلها `structural/`) | تذكر مسارات ملفات ميتة نصاً، فيلزم حذف المدخل أو إعادة توجيهه إلى نظير picpos. تفصيل الملفات لكل اختبار في `out/q9.txt`. |
| `test/structural/i18n_runtime_safety_test.dart:94` | فحص خاص بـ`lib/presentation/dialogs/daily_cash_closing_dialog.dart` (ميت). لا يفشل عند الحذف (المسح على الموجود)، لكنه يصير شرطاً ميتاً يُحذف. |
| `test/static/{activity_log_tables_category_parity,invoice_form_scope_parity,mode_change_single_entry,reports_picpos_forks,sales_summary_twins_parity,settings_panels}_test.dart` | اختبارات تكافؤ «أصل↔فورك» تقرأ الأصل الميت نصاً. **تُعاد كتابتها** على الفورك وحده أو تُحذف إن كان غرضها التكافؤ فقط. |

**المفاتيح اليتيمة في الترجمة:**
- **لا يوجد فحص للمفاتيح اليتيمة.**
  - `test/structural/i18n_coverage_test.dart:8-24` يفحص الاتجاه المعاكس فقط: كل مفتاح `tr()` في `lib/` موجود في `assets/i18n/en.json`.
  - `test/unit/i18n_catalog_quality_test.dart` يفحص جودة القيم (`:51-86`).
  - `test/structural/i18n_runtime_safety_test.dart` يفحص سياق `tr()`.
- النتيجة: حذف الشاشات **لا يكسر** أي اختبار ترجمة، لكنه يترك مفاتيح بلا مستعمل في `en.json`/`ar.json`. تنظيفها مهمة منفصلة بعد ع-3، باستخراج `extractCatalogFromSources` من `tool/i18n/extract_catalog.dart` (يستعمله `i18n_coverage_test.dart:5`) ثم أخذ الفرق. **لم أحسب عددها.**

### 7-ب-2. الاختبارات الـ37 التي تذكر مسار ملف ميت نصاً: نمط الفشل المتوقع

(قيس بالسكربت `q12.py`، وهو تصنيف آلي تقريبي: «فشل مؤكد» = `File('<المسار>')` أو `readLibrarySource('<المسار>')` حرفياً؛ «فشل مرجَّح» = الملف يستعمل `existsSync`/`readAsStringSync` على قائمة فيها المسار؛ «مراجعة» = غير ذلك.)

- **فشل مؤكد (5):**
  - `test/static/settings_panels_test.dart` (مساران).
  - `test/structural/partial_collection_disabled_in_ui_test.dart` (`commercial_papers_screen.dart`).
  - `test/widget/sales_returns_leftovers_test.dart`.
  - `test/widget/spec_097_dev_tools_change_mode_section_test.dart`.
  - `test/structural/dark_mode_guard_test.dart`، مؤكد يدوياً (أعلاه).
- **فشل مرجَّح (28):**
  - **الأثقل:** `test/unit/presentation_db_import_guard_test.dart` (27 مساراً ميتاً)، و`test/widget/screens_theme_contrast_round7a_test.dart` (40)، و`round6b` (22)، و`round6a` (18)، و`round5b` (8)، و`test/unit/report_filter_region_guard_test.dart` (6)، و`test/unit/party_statement_picpos_wiring_test.dart` (4).
  - والبقية بمسار أو ثلاثة: `static/{activity_log_tables_category_parity,invoice_form_scope_parity,mode_change_single_entry,reports_picpos_forks,sales_summary_twins_parity}`، و`structural/{coa_panel_replaces_the_dialogs,dark_mode_surface_tokens,hr_payroll_nav_wiring,i18n_runtime_safety,journal_balance_single_rule,manual_journal_sources,pos_button_visibility_coverage,print_decision_hooks,report_screens_resolve_branch_scope}`، و`unit/{client_issues_4_5_7_investigation,commercial_paper_p0_cheques,permission_enforcement_coverage,picpos_bookings_retired_surfaces,read_filter_gate_predicate,spec_085_cancel_dialog_mounted,stock_shortage_picker_effective_default}`.
  - (`i18n_runtime_safety` لن يفشل فعلاً، كما بيّنته أعلاه.)
- **مراجعة (4):** `test/widget/screens_picpos_theme_contrast_round{2,3,4}_test.dart` و`screens_theme_contrast_round5a_test.dart`.

قائمة المسارات لكل اختبار في `out/tests_literal_dead.json`. **القاعدة لـع-3:** كل دفعة تحذف ملفاً تمسح هذه الخريطة بحثاً عن مساره، وتعدّل الاختبار في الكوميت نفسه.

### 7-ج. الاختبارات التي تستورد ملفات قديمة ميتة: حذف أم تعديل

| النوع | الاختبارات | الإجراء |
|---|---|---|
| **شاشة/مكوّن قديم صرف** | `widget/task_6a_{distribution,fixed_assets,manufacturing}_permission_gate*`، `widget/task_6b_offer*`، `unit/task_6b_offer_cards_edit_delete_permission_test`، `widget/task_7_*` (5 ملفات على `pos_main_screen`/`cart_view`/`pos_header`/`cart_item_tile`)، `unit/task_7_pos_{weight_dialog,work_order}_permission_test`، `unit/pos_cart_item_note_wiring_test`، `widget/task_8_products_grid_permission_gates_test`، `widget/task_9_sales_documents_permission_gates_test`، `widget/pos_buttons_visibility_widget_test`، `widget/pos_cart_test`، `widget/pos_keyboard_and_safety_test`، `widget/status_badge_test`، `widget/summary_card_test`، `presentation/widgets/{dashboard_widgets,form_components}_test`، `widget/customer_picker_{card_masking,field}_test`، `widget/purchase_invoice_{branch_scope,form_displayed_total_matches_saved,form_edit_scope}_test`، `unit/spec_151_e02_sales_form_display_net_base_test`، `unit/create_commercial_paper_action_test`، `widget/inventory_and_cart_test` | تُحذف مع الملف. **لكن** اختبارات صلاحيات `task_6/7/8/9` تحرس أكواداً: قبل حذفها يُتحقق من أن كل كود فيها له اختبار مقابل على توأم picpos (§7-أ). |
| **اختبار PicPos يعتمد على أصل ميت** (يُعدَّل، لا يُحذف) | `widget/picpos_shift_close_screen_test.dart` و`widget/open_shifts_screen_test.dart` (يستوردان `screens/shift_close_screen.dart`)، `widget/sales_returns_leftovers_test.dart` (`shared_widgets/cancel_return_reason_dialog.dart`)، `widget/reports_screens_smoke_test.dart` (4 تقارير)، `widget/dark_mode/dark_mode_smoke_test.dart`، `widget/screens_contrast_audit_test.dart`، `widget/purchases_returns_treasury_test.dart`، `unit/database_test.dart` (يستورد `widgets/form_components.dart` و`status_badge.dart` و`summary_card.dart`) | يُزال الاستيراد والحالة الخاصة بالقديم، وتبقى حالات PicPos. |
| **فهرس صلاحيات ميت تستعمله اختبارات وحراس** | `unit/sidebar_nav_permissions_grant_test.dart` و`unit/table_action_permissions_test.dart` و`unit/zero_cost_policy_permission_test.dart` (تستورد `screens/role_management/data/permission_categories.dart`)، و`structural/hr_payroll_nav_wiring_test.dart` (يذكره نصاً)، و`picpos_permission_parity_test.dart:51` (يستثنيه بالاسم) | **غامض (فئة د):** `permission_categories.dart` ميت في التطبيق، والاختبارات تعامله فهرساً مرجعياً. **الحسم:** مقارنته بنظيره في `settings_picpos/widgets/permissions_matrix_picpos.dart`، فإما يُنقل إلى `core/permissions/` إن كان المرجع، أو تُعاد الاختبارات إلى النظير. |

## 8. خطة الدفعات المقترحة لـع-3

(قيس بالسكربتين `q13_batches.py` ← `out/q13.txt` و`out/batches.json`، و`q14.py`.)

**مبدأ التقسيم المضمون الترجمة:**
- الملفات القديمة الميتة الـ201 تتجمع في **74 مكوّناً مترابطاً**. أكبرها 30 ملفاً، شاشة البيع القديمة وتوابعها، ثم 20 ملفاً حول `reports_screen`/`settings_screen`/`analytics_dashboard_screen`.
- كل دفعة أدناه **اتحاد مكوّنات كاملة**. لا يستورد ملف حيّ أي ملف ميت (بالتعريف)، ولا يوجد ضلع من ملف ميت غير قديم إلى ملف قديم ميت (قيس بالسكربت `q13_batches.py`: صفر). وبين B3 وB3b لا أضلاع (فحص صريح).
- **لذلك كل دفعة تُترجم وحدها بأي ترتيب.** الترتيب المقترح يتبع الأمان وأثر الاختبارات لا قيود الترجمة.

| الدفعة | المحتوى | ملفات | أسطر | اختبارات تستورد منها | اختبارات تذكر مسارها | مداخل `file_size_baseline` بائتة | مداخل `dark_mode_guard` يجب حذفها |
|---|---|---|---|---|---|---|---|
| **B0 (تحضير، بلا حذف)** | تجميد خط أساس حارس التكافؤ (§7-أ)؛ حسم `role_management/data/permission_categories.dart` (§7-ج)؛ لقطة مفاتيح الترجمة المستعملة قبل الحذف؛ **لا نقل لملفات فئة أ** إلا إن قرّر المالك تنظيم المجلدات | 0 | 0 | — | — | — | — |
| **B1** | `widgets/` الميتة (22 مكوّناً منفرداً) + `shared_widgets/` الميتة + `dialogs/daily_cash_closing_dialog.dart` + `products/` الميتة | 34 | 8,957 | 10 | 5 | 0 | 1 |
| **B2** | شاشة البيع القديمة: 34 ملفاً من `pos/` + 5 ملفات في مكوّنها (`screens/sales_returns_screen.dart` وجزآه، `screens/shift_close_screen.dart`، `shared_widgets/cancel_return_reason_dialog.dart`) | 39 | 12,582 | 16 | 10 | 5 | 3 |
| **B3** | `settings/` (المجلد كله) + مكوّن `reports_screen`/`settings_screen`/`activity_log_screen`/`account_mapping_settings_screen`/`analytics_dashboard_screen`/`screens/reports/{ar_aging,consumption,delivery,financial_statements,tax}*` + `branch_management*` | 29 | 19,071 | 2 | 16 | 10 | 4 |
| **B3b** | `role_management_screen.dart` + `enhanced_role_management_screen.dart` + `screens/role_management/**` (بعد حسم B0) | 7 | 1,630 | 3 | 6 | 0 | 0 |
| **B4** | المحاسبة والمالية: `commercial_papers*`، `purchase_invoices*`، `operational_expenses`/`opex_*`، `chart_of_accounts_screen`، `journal_*`، `cost_centers_screen`، `general_ledger_screen`، `fixed_assets*`… | 32 | 13,421 | 5 | 15 | 5 | 4 |
| **B5** | المخزون والأصناف والتصنيع (`inventory/inventory_screen` وتوابعه، `products_screen`، `categories_screen`، `manufacturing*`، `scale_plu*`، `stock_transfer_screen`، `cycle_count_screen`، `landed_cost_screen`…) + ملفّا طاولات + 3 تقارير منفردة | 28 | 13,754 | 3 | 6 | 5 | 5 |
| **B6** | المبيعات والمشتريات والأطراف والتوزيع (`sales_invoices_screen` وتوابعه، `sales_invoices/*`، `distribution*`، `offers_screen`، `unified_parties_screen`، `customers/suppliers/parties_screen`…) | 32 | 12,729 | 6 | 12 | 4 | 1 |
| **B7 (تنظيف)** | `dart run tool/update_file_size_baseline.dart`؛ مراجعة مفاتيح `en.json`/`ar.json` اليتيمة؛ رؤوس التعليقات «فورك من …» التي تشير إلى ملفات محذوفة (§3-د-5)؛ طيّ `AppTheme` و`PosLayoutPolicy.stacked/forBrand`؛ قرار المالك في الميتات غير القديمة (§3-هـ، ومنها `core/strategies/industry_mode_strategy.dart` الذي يتيتّم بحذف `pos_header.dart`) | — | — | — | — | 29 تُنظَّف | — |
| **المجموع** | | **201** | **82,144** | | | 29 | 18 |

**قائمة الملفات لكل دفعة:** `out/batches.json` (مفتاح لكل حاوية: `widgets`، `shared_widgets`، `dialogs`، `products`، `pos`، `settings`، `screens:*`). التسمية بالمجال آلية تقريبية، ووحدة الأمان هي المكوّن لا الاسم.

**مخاطر كل دفعة:**
- **B1:**
  - `widgets/invoice_safety_guards.dart` مدرج في `dark_mode_guard` (`:75`) ويستورده `test/widget/pos_keyboard_and_safety_test.dart`.
  - `widgets/{status_badge,summary_card,form_components}.dart` يستوردها `test/unit/database_test.dart` (اختبار واسع يُعدَّل لا يُحذف).
  - `shared_widgets/customer_picker/*` لها اختباران مخصصان يُحذفان.
- **B2 (الأعلى خطراً في الحراس):**
  - تعديل `picpos_permission_parity_test.dart`: حذف أزواج `PosScreenV2` و`SalesReturnsScreen` و`ShiftCloseScreen` (أصولها في مكوّن B2، قيس بالسكربت `q13_batches.py` مع `parity_pairs.json`)، وحذف 7 أكواد من `picposParityGaps` و`_absenceWitness`/`_witnessExempt` في الكوميت نفسه (§7-أ-4).
  - حذف أو تعديل 16 اختباراً مستورداً، أغلبها `task_7_*` و`pos_*`.
  - `test/widget/picpos_shift_close_screen_test.dart` و`sales_returns_leftovers_test.dart` **اختبارا PicPos يُعدَّلان**.
  - `print_decision_hooks_test` و`pos_button_visibility_coverage_test` يقرآن `pos_main_*`.
- **B3:**
  - حذف مجلد `lib/presentation/settings/` يُسقط اختبار `_twins` (`picpos_permission_parity_test.dart:654-667`)، فيجب حذف `'settings'` من `_twins` (`:38`).
  - حذف `delivery_report_screen`/`tax_report_screen` يُسقط `picpos_report_bar_test.dart:242` (≥ 13 ← 11).
  - `reports_screens_smoke_test` يستورد 4 تقارير منها.
  - أزواج التكافؤ لـ`ReportsScreen`/`SettingsScreen`/`BranchManagementScreen`/`AnalyticsDashboardScreen`/`ActivityLogScreen`/`AccountMappingSettingsScreen`/`FinancialStatementsScreen`×3 تُحذف.
  - **بعد B3 يسقط شرط `≥ 20` زوجاً وشرط «الفوركات الخمس» حتماً**، فيجب تنفيذ إعادة تصميم الحارس (المقترحة في B0) هنا على أبعد تقدير.
- **B3b:** يتوقف على حسم B0. ثلاثة اختبارات `unit/*permission*` و`structural/hr_payroll_nav_wiring_test` و`picpos_permission_parity_test.dart:51`.
- **B4:**
  - 15 اختباراً تذكر المسار، منها `structural/{coa_panel_replaces_the_dialogs,journal_balance_single_rule,manual_journal_sources,partial_collection_disabled_in_ui}`، وهي حراس **قواعد محاسبية** يجب إعادة توجيهها إلى نظائر picpos لا حذفها.
  - و`static/invoice_form_scope_parity_test`.
- **B5:**
  - `presentation_db_import_guard_test` وجولات `screens_theme_contrast_round*` تذكر مسارات كثيرة.
  - أزواج `InventoryScreen`×3 و`ProductsScreen`×2 و`CategoriesScreen` و`ScalePluExportScreen` و`StockTransferScreen` و`CycleCountScreen` و`LandedCostScreen` و`ManufacturingScreen` و`InventoryBondsScreen` تُحذف.
- **B6:** `task_9_sales_documents_permission_gates_test`، و`purchase_invoice_*` (3 اختبارات widget)، و`spec_151_e02_*`، و`task_6a_distribution_*`، و`task_6b_offer*`.
- **في كل دفعة:**
  - أي حذف لمسار مذكور في `out/tests_literal_dead.json` يتطلب تعديل الاختبار في الكوميت نفسه.
  - البوابة الكاملة لكل دفعة إلزامية، لأن `flutter analyze` و`flutter test` وحدهما يكشفان الاستيرادات الشرطية وأي استعمال لم يلتقطه التحليل النصي.
  - **مفاتيح الترجمة:** لا اختبار يفشل بسبب يتيمها (§7-ب). الخطر الوحيد عكسي: حذف مفتاح ما زال مستعملاً، وهذا يمنعه `i18n_coverage_test`.

**تقدير الجلسات:**
- **حد أدنى 5 جلسات:** B0؛ B1+B2؛ B3+B3b؛ B4+B5؛ B6+B7.
- **حد أعلى 10 جلسات:** B0؛ B1؛ B2؛ B3؛ B3b؛ B4؛ B5؛ B6؛ B7؛ وجلسة احتياط لإعادة تصميم حارس التكافؤ.
- الفارق يحدده أساساً زمن البوابة الكاملة لكل دفعة وعدد الاختبارات البنيوية التي تحتاج إعادة توجيه لا حذفاً (B2 وB4).

## 9. ما لم أتحقق منه

- **[لم أتحقق] الترجمة الفعلية:** لم أشغّل `flutter analyze` ولا `flutter test` ولا البوابة ولا `build_runner` (ممنوعة في هذا التكليف). كل أحكام «حيّ/ميت» مصدرها التحليل النصي لتعليمات `import`/`export`/`part`. يوجد ما يرجّح صحة المحلّل: صفر استيرادات غير محلولة، ونتيجتا الحسابين الكامل والمساعد متطابقتان تقريباً (2,314 مقابل 2,306)، **لكن إثبات أن حذف دفعة يمرّ يبقى للبوابة.**
- **[لم أتحقق] الاستيراد المعطّل بالتعليق** داخل تعليق كتلي يبدأ وسط سطر: المحلّل يتجاهل التعليقات السطرية والكتلية التي تبدأ أول السطر فقط. أي خطأ هنا يجعل ملفاً **يبدو حيّاً** (الاتجاه الآمن).
- **[لم أتحقق] الاستعمال الفعلي للرموز:** فحص «الاستيراد غير المستعمل» تقريبي (مطابقة أسماء تصريحات المستوى الأعلى). لم يُبنَ عليه أي حكم بالحذف. الحالة الوحيدة التي أبرزها (`sales_orders_status_ui.dart`) تحتاج `flutter analyze`.
- **[لم أتحقق] الظهور الفعلي في واجهة PicPos** للشاشات القديمة الـ13 في الكتالوج (§1). الكتالوج يبنيها، وهي مسجّلة في `lib/core/navigation/screen_id.dart` و`screen_registry.dart` و`lib/data/providers/auth_providers.dart`. لكن ظهورها في الشريط الجانبي يتوقف على الصلاحيات وتخطيط التنقل وقت التشغيل. الحكم «حيّ» صحيح للترجمة بغضّ النظر عن ذلك.
- **[لم أتحقق] عدد مفاتيح الترجمة التي ستتيتّم** بعد كل دفعة (§7-ب). لم أشغّل `tool/i18n/extract_catalog.dart`.
- **[لم أتحقق] نمط فشل كل اختبار من الـ37** التي تذكر مسارات ميتة. التصنيف «مرجَّح/مراجعة» في §7-ب-2 آلي. ما تحققت منه يدوياً: `dark_mode_guard_test` و`picpos_report_bar_test` و`report_screens_all_smoked_test` و`i18n_runtime_safety_test` و`picpos_permission_parity_test` و`picpos_screen_fork_guard_test` و`brand_artifact_guard_test` و`file_size_ratchet_test` و`i18n_coverage_test` و`i18n_catalog_quality_test`.
- **[لم أتحقق] الـ148 ملفاً المذكورة بالاسم في الاختبارات:** مطابقة اسم الملف أو مساره نصاً واسعة، وفيها ذكر في تعليقات ووثائق داخل الاختبارات.
- **[لم أتحقق] مجلدات خارج `lib/`** لم تُمسح: `web/`، `windows/`، `installer/`، `scripts/*.sh|.ps1`، `.github/`. مسحت فقط ملفات `.dart` في `test`، `integration_test`، `tool`، `tools`، `scripts`، `mobile*`، `packages`، `server`، `web_app`. سكربت غير Dart يشير إلى مسار ملف Dart بعينه (في CI مثلاً) لم يُفحص.
- **[لم أتحقق] أرقام التكليف** (92 قديماً، 130 مستورداً، `permission_guard` 74 مرة…): لم أعرف طريقة عدّها. أرقامي وتعريفاتها في §2 و§5، والفرق يفسَّر بتعريف المجلد القديم وبعدّ الملفات مقابل تعليمات الاستيراد.
- **[لم أتحقق] أن الشجرة لم تتغير أثناء التحليل:** قُرئت الشجرة العاملة كما هي فوق `d63ce9aa`، مع 103 مسارات معدّلة أو جديدة غير ملتزم بها وقت البدء (`git status --short`)، بينما عامل البوابة يعمل. إعادة تشغيل `D:\qa\wave3_map\build_graph.py` تعيد بناء كل الأرقام في دقائق، وتُنصح قبل بدء ع-3.

## ملخص تنفيذي

- **618** ملفاً قديماً (206,694 سطراً)، منها **417 حيّة (فئة أ) لا تُحذف**، و**201 ميتة (ب: 79، ج: 122) آمنة للحذف** في 7 دفعات مضمونة الترجمة (82,144 سطراً).
- **شاشة البيع السريع** المعروضة نسخة picpos (`PicPosPosScreen`) لكنها تستورد مباشرة **21 ملفاً من `lib/presentation/pos/`** و7 ملفات قديمة أخرى (28 إجمالاً). وكل الملفات الحيّة في `pos/` (52) داخل إغلاقها المتعدّي. أما شاشة البيع القديمة `PosScreenV2` فميتة مع 33 ملفاً آخر في `pos/`.
- **أكبر خطر في الاختبارات:** `picpos_permission_parity_test` يستمد معرفته من الأصول القديمة، وسيفشل (شرط ≥ 20 زوجاً، الفوركات الخمس، `_twins: settings`، 7 أكواد فجوة) ويفقد قدرته على الرصد. يجب تجميد خط أساس إيجابي قبل الحذف (B0).
- **حراس سيفشلون حتماً ويجب تعديلهم مع الحذف:** `dark_mode_guard_test` (18 مدخلاً)، `picpos_report_bar_test` (≥ 13)، `reports_screens_smoke_test` (4 تقارير). ولا فحص للمفاتيح اليتيمة في الترجمة.

---

## الملحق أ: كل الملفات القديمة الحيّة (فئة أ، 417 ملفاً)

مولَّد بالسكربت `q4_appendices.py`. «مستوردون حيّون» = عدد الملفات (لا عدد أسطر الاستيراد) التي يصل إليها شيء من نقاط الدخول وتستورد الملف مباشرة. عمود «المقترح» قاعدة آلية (موضّحة في §5) تحتاج مراجعة بشرية قبل النقل. الترتيب تنازلي حسب عدد مستوردي PicPos.

| # | الملف | أسطر | مستوردون حيّون picpos / نواة / قديم | أ-1/أ-2 | مضلِّل؟ | المقترح |
|---|---|---|---|---|---|---|
| 1 | `core/theme/app_colors.dart` | 145 | 219 / 14 / 201 | أ-1 | لا | يبقى (نواة سمة) |
| 2 | `presentation/widgets/permission_guard.dart` | 680 | 55 / 0 / 35 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 3 | `presentation/pos/providers/cart_controller.dart` | 1410 | 9 / 2 / 21 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 4 | `presentation/widgets/report_components.dart` | 388 | 8 / 0 / 12 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 5 | `presentation/screens/reports/report_export_guard.dart` | 64 | 7 / 0 / 12 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 6 | `presentation/widgets/print_decision_toast.dart` | 21 | 6 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 7 | `presentation/screens/inventory/inventory_notifier.dart` | 162 | 5 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 8 | `presentation/pos/providers/pos_closing_controller.dart` | 828 | 4 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 9 | `presentation/pos/providers/pos_notification_provider.dart` | 208 | 4 / 0 / 4 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 10 | `presentation/shared_widgets/return_draft_support.dart` | 100 | 4 / 0 / 3 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 11 | `presentation/widgets/common/common.dart` | 13 | 4 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 12 | `presentation/widgets/compact_date_picker.dart` | 76 | 4 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 13 | `presentation/products/providers/products_controller.dart` | 589 | 3 / 0 / 3 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 14 | `presentation/screens/coa/coa_shared.dart` | 30 | 3 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 15 | `presentation/screens/providers/distribution_controller.dart` | 101 | 3 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 16 | `presentation/touch_keyboard/providers/touch_mode_provider.dart` | 50 | 3 / 1 / 2 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 17 | `presentation/pos/providers/checkout_controller.dart` | 555 | 2 / 0 / 4 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 18 | `presentation/pos/providers/pos_controller.dart` | 357 | 2 / 0 / 5 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 19 | `presentation/pos/services/scale_barcode_handler.dart` | 397 | 2 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 20 | `presentation/providers/purchase_return_provider.dart` | 398 | 2 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 21 | `presentation/providers/sales_return_provider.dart` | 470 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 22 | `presentation/screens/coa/coa_dialogs.dart` | 522 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 23 | `presentation/screens/inventory/providers/stock_transfer_controller.dart` | 183 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 24 | `presentation/screens/pos_terminals_screen.dart` | 365 | 2 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 25 | `presentation/screens/products/widgets/barcode_print_dialog.dart` | 108 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 26 | `presentation/screens/products/widgets/product_edit_dialog.dart` | 1822 | 2 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 27 | `presentation/screens/purchase_orders_screen.dart` | 822 | 2 / 2 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 28 | `presentation/screens/reports/shifts_report_screen.dart` | 778 | 2 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 29 | `presentation/screens/settings/work_holidays_screen.dart` | 410 | 2 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 30 | `presentation/screens/tables/widgets/table_status_info.dart` | 63 | 2 / 0 / 3 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 31 | `presentation/shared_widgets/open_shift_prompt.dart` | 123 | 2 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 32 | `presentation/shared_widgets/return_records_view.dart` | 317 | 2 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 33 | `presentation/shared_widgets/sales_return_details_dialog.dart` | 147 | 2 / 0 / 3 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 34 | `presentation/shared_widgets/whatsapp_send_dialog.dart` | 335 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 35 | `presentation/treasury/widgets/payment_voucher_dialog.dart` | 1108 | 2 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 36 | `presentation/treasury/widgets/receipt_voucher_dialog.dart` | 1256 | 2 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 37 | `presentation/widgets/async_value_widget.dart` | 197 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 38 | `presentation/widgets/branch_warehouse_filter.dart` | 181 | 2 / 0 / 11 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 39 | `presentation/widgets/dialogs/app_confirm_dialog.dart` | 132 | 2 / 0 / 7 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 40 | `presentation/widgets/enhanced_components.dart` | 843 | 2 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 41 | `presentation/widgets/invoice_ref_text.dart` | 10 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 42 | `presentation/widgets/settings/lan_pairing_dialog.dart` | 214 | 2 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 43 | `presentation/widgets/settings/pairing_countdown.dart` | 81 | 2 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 44 | `presentation/widgets/unified_product_search_field.dart` | 319 | 2 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 45 | `presentation/exchange/exchange_flow.dart` | 275 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 46 | `presentation/pos/dialogs/quick_add_product_dialog.dart` | 243 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 47 | `presentation/pos/dialogs/unit_selection_dialog.dart` | 163 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 48 | `presentation/pos/logic/open_shift_gate.dart` | 52 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 49 | `presentation/pos/services/pos_shortcut_visibility.dart` | 59 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 50 | `presentation/pos/widgets/cart/cart_discount_dialog.dart` | 288 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 51 | `presentation/pos/widgets/held_orders_dialog.dart` | 311 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 52 | `presentation/pos/widgets/modifier_selection_dialog.dart` | 635 | 1 / 1 / 3 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 53 | `presentation/pos/widgets/pos_cash_tendering_dialog.dart` | 337 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 54 | `presentation/pos/widgets/pos_customer_selection_dialog.dart` | 42 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 55 | `presentation/pos/widgets/pos_dialogs.dart` | 302 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 56 | `presentation/pos/widgets/pos_edit_invoice_dialog.dart` | 416 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 57 | `presentation/pos/widgets/pos_invoice_items_view.dart` | 137 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 58 | `presentation/pos/widgets/pos_opening_balance_dialog.dart` | 156 | 1 / 1 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 59 | `presentation/pos/widgets/pos_previous_expenses_dialog.dart` | 347 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 60 | `presentation/pos/widgets/pos_previous_invoices_dialog.dart` | 567 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 61 | `presentation/pos/widgets/pos_product_selection_panel.dart` | 124 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 62 | `presentation/products/providers/categories_controller.dart` | 349 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 63 | `presentation/providers/pending_picpos_report.dart` | 52 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 64 | `presentation/screens/branch_performance_screen.dart` | 602 | 1 / 1 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 65 | `presentation/screens/coa/coa_rollup.dart` | 75 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 66 | `presentation/screens/coa/coa_tree_node.dart` | 292 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 67 | `presentation/screens/commercial_papers/deposit_papers_action.dart` | 82 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 68 | `presentation/screens/commercial_papers/paper_status_actions.dart` | 122 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 69 | `presentation/screens/create_journal_template_dialog.dart` | 621 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 70 | `presentation/screens/cycle_count/cycle_count_controller.dart` | 87 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 71 | `presentation/screens/delivery_management_screen.dart` | 858 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 72 | `presentation/screens/developer_tools_screen.dart` | 1343 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 73 | `presentation/screens/e_invoice_dashboard_screen.dart` | 884 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 74 | `presentation/screens/exchange_rate_screen.dart` | 357 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 75 | `presentation/screens/first_run/provisioning_providers.dart` | 64 | 1 / 0 / 3 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 76 | `presentation/screens/first_run/reprovision_confirm_dialog.dart` | 32 | 1 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 77 | `presentation/screens/first_run/widgets/first_run_callout.dart` | 112 | 1 / 0 / 17 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 78 | `presentation/screens/inventory/providers/inventory_bonds_controller.dart` | 213 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 79 | `presentation/screens/inventory/widgets/inventory_summary_card.dart` | 67 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 80 | `presentation/screens/invoice_designer_screen.dart` | 259 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 81 | `presentation/screens/landed_cost/landed_cost_controller.dart` | 253 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 82 | `presentation/screens/parties/party_data_gate.dart` | 37 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 83 | `presentation/screens/parties/party_dialogs.dart` | 1036 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 84 | `presentation/screens/parties/party_groups_screen.dart` | 44 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 85 | `presentation/screens/parties/party_helpers.dart` | 66 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 86 | `presentation/screens/parties/providers/party_groups_controller.dart` | 222 | 1 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 87 | `presentation/screens/plu_manager_screen.dart` | 419 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 88 | `presentation/screens/printers_screen.dart` | 605 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 89 | `presentation/screens/products/widgets/product_delete_dialog.dart` | 164 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 90 | `presentation/screens/products/widgets/products_bulk_action_bar.dart` | 144 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 91 | `presentation/screens/purchases/purchase_invoices_controller.dart` | 841 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 92 | `presentation/screens/quotations/quotations_controller.dart` | 125 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 93 | `presentation/screens/quotations/quotations_tab.dart` | 539 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 94 | `presentation/screens/report_builder_screen.dart` | 628 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 95 | `presentation/screens/reports/category_profit_report_screen.dart` | 489 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 96 | `presentation/screens/reports/expenses_report_screen.dart` | 945 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 97 | `presentation/screens/reports/inventory_report_screen.dart` | 765 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 98 | `presentation/screens/reports/purchase_returns_report_screen.dart` | 385 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 99 | `presentation/screens/reports/purchases_report_screen.dart` | 749 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 100 | `presentation/screens/reports/sales_by_classification_report.dart` | 917 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 101 | `presentation/screens/reports/sales_report_screen.dart` | 1276 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 102 | `presentation/screens/reports/sales_returns_report_screen.dart` | 380 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 103 | `presentation/screens/reports/tables_report_screen.dart` | 649 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 104 | `presentation/screens/reports/top_products_report_screen.dart` | 388 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 105 | `presentation/screens/reports/treasury_report_screen.dart` | 893 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 106 | `presentation/screens/reports/vat_reconciliation_screen.dart` | 262 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 107 | `presentation/screens/sales_invoices_controller.dart` | 1110 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 108 | `presentation/screens/settings/widgets/add_user_dialog.dart` | 619 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 109 | `presentation/screens/settings/widgets/branch_access_dialog.dart` | 173 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 110 | `presentation/screens/settings/widgets/edit_user_dialog.dart` | 169 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 111 | `presentation/screens/settings/widgets/reset_password_dialog.dart` | 261 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 112 | `presentation/screens/settings/widgets/security_alerts_panel.dart` | 175 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 113 | `presentation/screens/settings/widgets/server_perms_toggle_dialog.dart` | 312 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 114 | `presentation/screens/settings/widgets/set_pin_dialog.dart` | 160 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 115 | `presentation/screens/settings/widgets/warehouse_access_dialog.dart` | 175 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 116 | `presentation/screens/stock_audit_screen.dart` | 454 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 117 | `presentation/screens/stock_movements_screen.dart` | 754 | 1 / 1 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 118 | `presentation/screens/tables/floor_plan_designer.dart` | 727 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 119 | `presentation/screens/tables/providers/tables_state_provider.dart` | 64 | 1 / 0 / 5 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 120 | `presentation/screens/tables/widgets/table_actions_menu.dart` | 163 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 121 | `presentation/screens/tables/widgets/table_card.dart` | 295 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 122 | `presentation/screens/tables_screen.dart` | 324 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 123 | `presentation/screens/treasury_screen.dart` | 697 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 124 | `presentation/screens/units_management_screen.dart` | 167 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 125 | `presentation/screens/warehouse_locations_screen.dart` | 215 | 1 / 0 / 0 | أ-1 | نعم | يبقى مؤقتاً (أصل فورك مستعمل)، يُطوى في نظيره picpos لاحقاً |
| 126 | `presentation/screens/widgets/dialogs/branch_edit_dialog.dart` | 229 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 127 | `presentation/screens/widgets/dialogs/cost_center_edit_dialog.dart` | 230 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 128 | `presentation/screens/widgets/dialogs/warehouse_edit_dialog.dart` | 218 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 129 | `presentation/screens/widgets/sales_invoices/sales_invoice_form.dart` | 1061 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 130 | `presentation/shared_widgets/credit_limit_indicator.dart` | 129 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 131 | `presentation/shared_widgets/default_screen_dropdown.dart` | 191 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 132 | `presentation/shared_widgets/purchase_return_save.dart` | 81 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 133 | `presentation/shared_widgets/return_saved_confirmation.dart` | 98 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 134 | `presentation/shared_widgets/sale_approval_retry.dart` | 34 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 135 | `presentation/shared_widgets/sales_invoice_returns_link.dart` | 93 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 136 | `presentation/shared_widgets/sales_return_filters_bar.dart` | 184 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 137 | `presentation/treasury/widgets/daily_closing_dialog.dart` | 493 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 138 | `presentation/treasury/widgets/safe_management_dialog.dart` | 955 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 139 | `presentation/treasury/widgets/treasury_closing_tab.dart` | 299 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 140 | `presentation/user_branch_permissions/user_branch_permissions_entry.dart` | 33 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 141 | `presentation/widgets/activity_timeline.dart` | 633 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 142 | `presentation/widgets/any_permission_masked_text.dart` | 69 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 143 | `presentation/widgets/bold_markup_spans.dart` | 15 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 144 | `presentation/widgets/branch_chip.dart` | 100 | 1 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 145 | `presentation/widgets/category_card.dart` | 543 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 146 | `presentation/widgets/category_icon_picker.dart` | 305 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 147 | `presentation/widgets/dialogs/add_product_dialog.dart` | 2062 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 148 | `presentation/widgets/dialogs/import_result_feedback.dart` | 162 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 149 | `presentation/widgets/dialogs/product_import_progress_dialog.dart` | 70 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 150 | `presentation/widgets/export_figures_gate.dart` | 25 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 151 | `presentation/widgets/field_audit_history_widget.dart` | 175 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 152 | `presentation/widgets/getting_started_checklist.dart` | 346 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 153 | `presentation/widgets/manager_approval_dialog.dart` | 225 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 154 | `presentation/widgets/masked_financial_figure.dart` | 6 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 155 | `presentation/widgets/notifications/providers/notification_provider.dart` | 73 | 1 / 2 / 3 | أ-1 | نعم | نقل إلى `lib/application/` أو `core/` (منطق لا واجهة) |
| 156 | `presentation/widgets/sales_invoice_figures.dart` | 145 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 157 | `presentation/widgets/searchable_unit_selection_dialog.dart` | 128 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 158 | `presentation/widgets/settings/activation_dialog.dart` | 352 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 159 | `presentation/widgets/settings/backup_restore_widget.dart` | 3 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 160 | `presentation/widgets/settings/branch_scope_admin_dialog.dart` | 1610 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 161 | `presentation/widgets/settings/cheque_receipt_drift_admin_dialog.dart` | 405 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 162 | `presentation/widgets/settings/company_info_widget.dart` | 3 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 163 | `presentation/widgets/settings/database_settings_widget.dart` | 510 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 164 | `presentation/widgets/settings/fingerprint_settings_widget.dart` | 459 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 165 | `presentation/widgets/settings/hardware_settings_widget.dart` | 363 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 166 | `presentation/widgets/settings/kds_settings_widget.dart` | 323 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 167 | `presentation/widgets/settings/keep_awake_toggle_tile.dart` | 50 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 168 | `presentation/widgets/settings/mirror_parity_audit_dialog.dart` | 364 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 169 | `presentation/widgets/settings/modifier_management_widget.dart` | 626 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 170 | `presentation/widgets/settings/pairing_qr_image.dart` | 21 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 171 | `presentation/widgets/settings/party_balance_repair_dialog.dart` | 158 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 172 | `presentation/widgets/settings/pos_settings_widget.dart` | 258 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 173 | `presentation/widgets/settings/scale_barcode_settings_panel.dart` | 387 | 1 / 0 / 0 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 174 | `presentation/widgets/settings/settings_permission_tiles.dart` | 269 | 1 / 0 / 1 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 175 | `presentation/widgets/user_language_selector.dart` | 101 | 1 / 0 / 2 | أ-1 | نعم | نقل إلى `lib/presentation/shared/` |
| 176 | `core/theme/app_theme.dart` | 19 | 0 / 1 / 0 | أ-1 | لا | يبقى (نواة سمة) |
| 177 | `presentation/db_key/db_key_blocked_screen.dart` | 337 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 178 | `presentation/exchange/exchange_draft.dart` | 289 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 179 | `presentation/exchange/exchange_screen.dart` | 720 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 180 | `presentation/kitchen/screens/kds_stats_screen.dart` | 416 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 181 | `presentation/kitchen/screens/kitchen_display_screen.dart` | 762 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 182 | `presentation/pos/logic/hold_cart_before_leaving.dart` | 54 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 183 | `presentation/pos/providers/cart_customer_switch.dart` | 20 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 184 | `presentation/pos/providers/cart_invoice_discount.dart` | 32 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 185 | `presentation/pos/providers/cart_note_helpers.dart` | 61 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 186 | `presentation/pos/providers/cart_return_lines.dart` | 70 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 187 | `presentation/pos/providers/cfd_controller.dart` | 32 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 188 | `presentation/pos/providers/checkout_attempt_id.dart` | 44 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 189 | `presentation/pos/providers/pos_closing_variance_notes.dart` | 42 | 0 / 2 / 1 | أ-1 | لا | يبقى (تستورده النواة) |
| 190 | `presentation/pos/providers/pos_search_controller.dart` | 697 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 191 | `presentation/pos/screens/pos_table_service_screen.dart` | 174 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 192 | `presentation/pos/screens/table_pos_dialogs.dart` | 201 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 193 | `presentation/pos/screens/table_pos_kitchen_send.dart` | 191 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 194 | `presentation/pos/screens/table_pos_operations.dart` | 559 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 195 | `presentation/pos/services/ean13_modules.dart` | 41 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 196 | `presentation/pos/widgets/customer_selector_v2.dart` | 516 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 197 | `presentation/pos/widgets/payment_sheet.dart` | 549 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 198 | `presentation/pos/widgets/pos_barcode_input.dart` | 350 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 199 | `presentation/pos/widgets/pos_dialog_models.dart` | 108 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 200 | `presentation/pos/widgets/pos_expense_dialog.dart` | 539 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 201 | `presentation/pos/widgets/pos_payment_dialogs.dart` | 771 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 202 | `presentation/pos/widgets/pos_product_search_field.dart` | 107 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 203 | `presentation/pos/widgets/pos_scale_input.dart` | 215 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 204 | `presentation/pos/widgets/product_card.dart` | 547 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 205 | `presentation/pos/widgets/product_card_shimmer.dart` | 80 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 206 | `presentation/pos/widgets/product_grid.dart` | 931 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 207 | `presentation/pos/widgets/product_pricing_inquiry.dart` | 456 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 208 | `presentation/pos/widgets/table_pos/table_pos_cart_item.dart` | 198 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 209 | `presentation/pos/widgets/table_pos/table_pos_cart_panel.dart` | 138 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 210 | `presentation/pos/widgets/table_pos/table_pos_header.dart` | 171 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 211 | `presentation/pos/widgets/table_pos/table_pos_summary.dart` | 336 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 212 | `presentation/products/providers/category_delete_message.dart` | 26 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 213 | `presentation/screens/audit/audit_dashboard_screen.dart` | 387 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 214 | `presentation/screens/developer_categories/category_delete_reasons.dart` | 49 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 215 | `presentation/screens/developer_categories/developer_categories_section.dart` | 221 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 216 | `presentation/screens/developer_tools_reclass_panel.dart` | 516 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 217 | `presentation/screens/e_invoice_config_forms.dart` | 152 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 218 | `presentation/screens/e_invoice_widgets.dart` | 214 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 219 | `presentation/screens/fatal_setup_error_screen.dart` | 350 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 220 | `presentation/screens/first_run/first_run_controller.dart` | 257 | 0 / 0 / 18 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 221 | `presentation/screens/first_run/first_run_draft_store.dart` | 135 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 222 | `presentation/screens/first_run/first_run_facts.dart` | 68 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 223 | `presentation/screens/first_run/first_run_finish.dart` | 124 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 224 | `presentation/screens/first_run/first_run_finish_server.dart` | 193 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 225 | `presentation/screens/first_run/first_run_finish_tail.dart` | 59 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 226 | `presentation/screens/first_run/first_run_guide_dialog.dart` | 59 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 227 | `presentation/screens/first_run/first_run_ops.dart` | 300 | 0 / 0 / 5 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 228 | `presentation/screens/first_run/first_run_providers.dart` | 128 | 0 / 0 / 5 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 229 | `presentation/screens/first_run/first_run_self_check_screen.dart` | 231 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 230 | `presentation/screens/first_run/first_run_setup_screen.dart` | 374 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 231 | `presentation/screens/first_run/first_run_success_info.dart` | 111 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 232 | `presentation/screens/first_run/first_run_success_page.dart` | 139 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 233 | `presentation/screens/first_run/first_run_texts.dart` | 129 | 0 / 0 / 4 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 234 | `presentation/screens/first_run/first_run_window_close.dart` | 151 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 235 | `presentation/screens/first_run/provisioning_gate.dart` | 45 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 236 | `presentation/screens/first_run/steps/step_account.dart` | 160 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 237 | `presentation/screens/first_run/steps/step_company.dart` | 191 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 238 | `presentation/screens/first_run/steps/step_company_finance.dart` | 163 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 239 | `presentation/screens/first_run/steps/step_company_hq_branches.dart` | 134 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 240 | `presentation/screens/first_run/steps/step_first_sync.dart` | 177 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 241 | `presentation/screens/first_run/steps/step_link.dart` | 182 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 242 | `presentation/screens/first_run/steps/step_mode.dart` | 121 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 243 | `presentation/screens/first_run/steps/step_prep.dart` | 95 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 244 | `presentation/screens/first_run/steps/step_review.dart` | 119 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 245 | `presentation/screens/first_run/steps/step_review_server.dart` | 111 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 246 | `presentation/screens/first_run/steps/step_storage_branch.dart` | 62 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 247 | `presentation/screens/first_run/steps/step_storage_local.dart` | 89 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 248 | `presentation/screens/first_run/steps/step_storage_pg.dart` | 205 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 249 | `presentation/screens/first_run/steps/step_users_hq.dart` | 287 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 250 | `presentation/screens/first_run/steps/step_users_local.dart` | 130 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 251 | `presentation/screens/first_run/widgets/first_run_choice_card.dart` | 95 | 0 / 0 / 6 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 252 | `presentation/screens/first_run/widgets/first_run_field.dart` | 107 | 0 / 0 / 10 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 253 | `presentation/screens/first_run/widgets/first_run_stepper.dart` | 147 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 254 | `presentation/screens/first_run/widgets/first_run_summary.dart` | 87 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 255 | `presentation/screens/fiscal_year_screen.dart` | 631 | 0 / 2 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 256 | `presentation/screens/fiscal_year_screen_periods.dart` | 102 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 257 | `presentation/screens/help_center_screen.dart` | 289 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 258 | `presentation/screens/hr/hr_notifier.dart` | 363 | 0 / 0 / 9 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 259 | `presentation/screens/hr/widgets/attendance_tab.dart` | 304 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 260 | `presentation/screens/hr/widgets/hr_contracts_tab.dart` | 381 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 261 | `presentation/screens/hr/widgets/hr_dashboard_tab.dart` | 534 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 262 | `presentation/screens/hr/widgets/hr_dialogs.dart` | 489 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 263 | `presentation/screens/hr/widgets/hr_performance_tab.dart` | 354 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 264 | `presentation/screens/hr/widgets/hr_widgets.dart` | 10 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 265 | `presentation/screens/hr/widgets/leaves_tab.dart` | 568 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 266 | `presentation/screens/hr/widgets/overtime_tab.dart` | 366 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 267 | `presentation/screens/hr/widgets/payroll_tab.dart` | 466 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 268 | `presentation/screens/hr/widgets/staff_list_tab.dart` | 375 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 269 | `presentation/screens/hr_screen.dart` | 102 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 270 | `presentation/screens/inventory/providers/stock_audit_controller.dart` | 241 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 271 | `presentation/screens/inventory/providers/stock_requisitions_controller.dart` | 219 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 272 | `presentation/screens/inventory/stock_requisition_create_screen.dart` | 366 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 273 | `presentation/screens/inventory/stock_requisitions_screen.dart` | 340 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 274 | `presentation/screens/invoice_designer/invoice_designer_canvas.dart` | 687 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 275 | `presentation/screens/invoice_designer/invoice_designer_templates.dart` | 547 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 276 | `presentation/screens/invoice_designer/invoice_designer_toolbar.dart` | 139 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 277 | `presentation/screens/invoice_designer/invoice_designer_ui.dart` | 433 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 278 | `presentation/screens/invoice_designer/invoice_preview_dialog.dart` | 675 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 279 | `presentation/screens/invoice_designer/invoice_section_editor.dart` | 1684 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 280 | `presentation/screens/login/login_password_change_flow.dart` | 45 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 281 | `presentation/screens/login_screen.dart` | 1006 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 282 | `presentation/screens/loyalty_help_panel.dart` | 134 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 283 | `presentation/screens/loyalty_points_tab.dart` | 440 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 284 | `presentation/screens/loyalty_programs_tab.dart` | 396 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 285 | `presentation/screens/loyalty_reports_tab.dart` | 241 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 286 | `presentation/screens/loyalty_screen.dart` | 108 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 287 | `presentation/screens/loyalty_transactions_tab.dart` | 179 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 288 | `presentation/screens/parties/party_excel_actions.dart` | 70 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 289 | `presentation/screens/parties/party_groups_tab.dart` | 880 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 290 | `presentation/screens/party_statement/party_statement_dialogs.dart` | 429 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 291 | `presentation/screens/party_statement/party_statement_table.dart` | 451 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 292 | `presentation/screens/party_statement_screen.dart` | 347 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 293 | `presentation/screens/plu_manager/plu_auto_assign_mixin.dart` | 164 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 294 | `presentation/screens/plu_manager/plu_csv_mixin.dart` | 171 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 295 | `presentation/screens/plu_manager/plu_scale_upload_mixin.dart` | 266 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 296 | `presentation/screens/plu_manager/plu_table_mixin.dart` | 175 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 297 | `presentation/screens/printer_paper_width_fields.dart` | 87 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 298 | `presentation/screens/products/widgets/barcode_label_batch_dialog.dart` | 798 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 299 | `presentation/screens/products/widgets/label_mirror_switch.dart` | 30 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 300 | `presentation/screens/products/widgets/label_template_preview.dart` | 156 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 301 | `presentation/screens/products/widgets/scale_label_availability.dart` | 60 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 302 | `presentation/screens/products/widgets/unit_edit_dialog.dart` | 97 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 303 | `presentation/screens/providers/plu_manager_controller.dart` | 71 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 304 | `presentation/screens/provisioning_reset_done_app.dart` | 113 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 305 | `presentation/screens/purchase_orders_widgets.dart` | 104 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 306 | `presentation/screens/region_management_screen.dart` | 280 | 0 / 2 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 307 | `presentation/screens/reports/inventory_report_table_source.dart` | 78 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 308 | `presentation/screens/reports/report_scaffold.dart` | 50 | 0 / 0 / 7 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 309 | `presentation/screens/reports/sales_by_classification_report_async.dart` | 119 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 310 | `presentation/screens/reports/sales_report_detail_widgets.dart` | 103 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 311 | `presentation/screens/sales_order_cancel_action.dart` | 17 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 312 | `presentation/screens/sales_orders_screen.dart` | 654 | 0 / 2 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 313 | `presentation/screens/sales_orders_status_ui.dart` | 48 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 314 | `presentation/screens/settings/widgets/add_role_dialog.dart` | 177 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 315 | `presentation/screens/setup_wizard/setup_client_branch.dart` | 50 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 316 | `presentation/screens/setup_wizard/setup_finish_runner.dart` | 597 | 0 / 0 / 7 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 317 | `presentation/screens/setup_wizard/setup_persistence_riverpod.dart` | 217 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 318 | `presentation/screens/stock_movements_screen_rows.dart` | 176 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 319 | `presentation/screens/sync/sync_conflicts_screen.dart` | 408 | 0 / 1 / 0 | أ-1 | لا | يبقى (شاشة يعرضها الكتالوج/الإقلاع) |
| 320 | `presentation/screens/tables/merge_table_dialog.dart` | 180 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 321 | `presentation/screens/tables/split_bill_entry.dart` | 80 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 322 | `presentation/screens/tables/split_bill_persons_dialog.dart` | 678 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 323 | `presentation/screens/tables/split_table_dialog.dart` | 860 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 324 | `presentation/screens/tables/table_action_gate.dart` | 65 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 325 | `presentation/screens/tables/table_log_sheet.dart` | 295 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 326 | `presentation/screens/tables/table_operations.dart` | 835 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 327 | `presentation/screens/tables/table_order_dialogs.dart` | 670 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 328 | `presentation/screens/tables/table_sections_crud.dart` | 669 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 329 | `presentation/screens/tables/tables.dart` | 7 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 330 | `presentation/screens/tables/transfer_dialog.dart` | 199 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 331 | `presentation/screens/tables/widgets/table_order_panel.dart` | 328 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 332 | `presentation/screens/tables/widgets/table_section_chip.dart` | 55 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 333 | `presentation/screens/tables/widgets/tables_filter_bar.dart` | 145 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 334 | `presentation/screens/tables/widgets/tables_top_bar.dart` | 273 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 335 | `presentation/screens/widgets/dialogs/region_edit_dialog.dart` | 153 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 336 | `presentation/screens/widgets/sales_invoices/sales_invoice_form_totals.dart` | 51 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 337 | `presentation/shared_widgets/shift_unavailable_dialog_web.dart` | 39 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 338 | `presentation/shell/app_shell.dart` | 1352 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 339 | `presentation/shell/app_shell_cart_gate.dart` | 151 | 0 / 1 / 1 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 340 | `presentation/shell/app_shell_close_action.dart` | 169 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 341 | `presentation/shell/db_startup_notices.dart` | 101 | 0 / 2 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 342 | `presentation/shell/nav_widgets.dart` | 420 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 343 | `presentation/shell/no_screens_available_view.dart` | 56 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 344 | `presentation/shell/report_category_nav.dart` | 217 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 345 | `presentation/shell/screen_breadcrumbs.dart` | 170 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 346 | `presentation/shell/screen_tabs_bar.dart` | 250 | 0 / 1 / 1 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 347 | `presentation/shell/sidebar_footer_actions.dart` | 177 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 348 | `presentation/shell/sidebar_mode.dart` | 134 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 349 | `presentation/shell/theme_toggle_tile.dart` | 85 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 350 | `presentation/treasury/screens/treasury_closing_screen.dart` | 484 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 351 | `presentation/treasury/widgets/treasury_bank_tab.dart` | 117 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 352 | `presentation/treasury/widgets/treasury_cash_tab.dart` | 118 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 353 | `presentation/treasury/widgets/treasury_metrics_panel.dart` | 136 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 354 | `presentation/treasury/widgets/treasury_safe_card.dart` | 130 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 355 | `presentation/treasury/widgets/treasury_transactions_list.dart` | 318 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 356 | `presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart` | 424 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 357 | `presentation/user_branch_permissions/widgets/permission_branch_switcher.dart` | 72 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 358 | `presentation/user_branch_permissions/widgets/permission_code_list.dart` | 305 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 359 | `presentation/user_branch_permissions/widgets/permission_dialogs.dart` | 408 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 360 | `presentation/widgets/admin_elevation_banner.dart` | 111 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 361 | `presentation/widgets/auth/security_gate_wrapper.dart` | 183 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 362 | `presentation/widgets/clock_skew_banner.dart` | 67 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 363 | `presentation/widgets/common/app_card.dart` | 89 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 364 | `presentation/widgets/common/app_data_table.dart` | 192 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 365 | `presentation/widgets/common/app_kpi_card.dart` | 271 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 366 | `presentation/widgets/common/sync_pending_banner.dart` | 127 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 367 | `presentation/widgets/connection_health_wrapper.dart` | 18 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 368 | `presentation/widgets/connection_reason_line.dart` | 38 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 369 | `presentation/widgets/dialogs/app_form_dialog.dart` | 129 | 0 / 0 / 11 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 370 | `presentation/widgets/dialogs/cart_not_empty_close_dialog.dart` | 93 | 0 / 1 / 3 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 371 | `presentation/widgets/dialogs/force_change_password_dialog.dart` | 197 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 372 | `presentation/widgets/dialogs/product_form_helpers.dart` | 276 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 373 | `presentation/widgets/dialogs/product_tax_fields.dart` | 180 | 0 / 0 / 2 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 374 | `presentation/widgets/dialogs/saving_data_dialog.dart` | 60 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 375 | `presentation/widgets/dialogs/trial_limit_dialog.dart` | 40 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 376 | `presentation/widgets/fiscal_year_gate_dialog.dart` | 298 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 377 | `presentation/widgets/inactivity_detector.dart` | 337 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 378 | `presentation/widgets/legacy_db_key_banner.dart` | 58 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 379 | `presentation/widgets/mirror_badge.dart` | 142 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 380 | `presentation/widgets/mirror_offline_banner.dart` | 126 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 381 | `presentation/widgets/mirror_status_strip.dart` | 209 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 382 | `presentation/widgets/notifications/notification_bell.dart` | 95 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 383 | `presentation/widgets/notifications/notification_panel.dart` | 275 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 384 | `presentation/widgets/offline_login_expiry_banner.dart` | 75 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 385 | `presentation/widgets/omnibox/global_search_omnibox.dart` | 231 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 386 | `presentation/widgets/plain_number_text.dart` | 8 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 387 | `presentation/widgets/remote_print_bridge_host.dart` | 45 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 388 | `presentation/widgets/report_filter_bar.dart` | 85 | 0 / 0 / 11 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 389 | `presentation/widgets/searchable_dropdown.dart` | 526 | 0 / 0 / 4 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 390 | `presentation/widgets/settings/backup_restore_widget_io.dart` | 239 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 391 | `presentation/widgets/settings/backup_restore_widget_web.dart` | 13 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 392 | `presentation/widgets/settings/company_info_widget_io.dart` | 562 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 393 | `presentation/widgets/settings/company_info_widget_web.dart` | 332 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 394 | `presentation/widgets/settings/hardware/hardware_scale.dart` | 359 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 395 | `presentation/widgets/settings/lan_pairing_kind_dialog.dart` | 114 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 396 | `presentation/widgets/settings/lan_transport_section.dart` | 79 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 397 | `presentation/widgets/settings/legacy_token_section.dart` | 110 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 398 | `presentation/widgets/settings/pairing_terminal_picker.dart` | 148 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 399 | `presentation/widgets/settings/pos_buttons_visibility_section.dart` | 165 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 400 | `presentation/widgets/settings/pos_settings_widget_design.dart` | 348 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 401 | `presentation/widgets/settings/pos_settings_widget_main_section.dart` | 526 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 402 | `presentation/widgets/settings/pos_settings_widget_other_sections.dart` | 421 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 403 | `presentation/widgets/settings/pos_settings_widget_storage.dart` | 531 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 404 | `presentation/widgets/settings/pos_settings_widget_tax.dart` | 79 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 405 | `presentation/widgets/settings/scale_barcode_preview.dart` | 137 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 406 | `presentation/widgets/shell_banners.dart` | 17 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 407 | `presentation/widgets/stranded_outbox_banner.dart` | 36 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 408 | `presentation/widgets/sync_management_dialog.dart` | 729 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 409 | `presentation/widgets/sync_status_badge.dart` | 79 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 410 | `presentation/widgets/touch_keyboard/layouts/arabic_layout.dart` | 83 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 411 | `presentation/widgets/touch_keyboard/layouts/english_layout.dart` | 112 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 412 | `presentation/widgets/touch_keyboard/layouts/numeric_layout.dart` | 99 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 413 | `presentation/widgets/touch_keyboard/touch_keyboard_controller.dart` | 275 | 0 / 1 / 4 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 414 | `presentation/widgets/touch_keyboard/touch_keyboard_key.dart` | 74 | 0 / 0 / 3 | أ-2 | لا | يتبع مستورده القديم الحيّ |
| 415 | `presentation/widgets/touch_keyboard/touch_keyboard_overlay.dart` | 97 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 416 | `presentation/widgets/trial_usage_banner.dart` | 99 | 0 / 1 / 0 | أ-1 | جزئياً | يبقى (مكوّن قشرة/إقلاع) |
| 417 | `presentation/widgets/unified_search_barcode_hook.dart` | 10 | 0 / 0 / 1 | أ-2 | لا | يتبع مستورده القديم الحيّ |

## الملحق ب: كل الملفات القديمة الميتة (فئتا ب وج، 201 ملفاً) مرتبة بطبقة الحذف

مولَّد بالسكربت `q4_appendices.py`. «اختبارات تستورده» من `ext_refs.json`. «اختبارات تذكره نصاً» عدد ملفات `test/` التي تذكر مساره أو اسم ملفه دون استيراده.

| # | الملف | أسطر | الطبقة | فئة | مستوردوه (كلهم ميتون) | اختبارات تستورده | اختبارات تذكره نصاً |
|---|---|---|---|---|---|---|---|
| 1 | `presentation/dialogs/daily_cash_closing_dialog.dart` | 657 | 0 | ب | — | — | 1 |
| 2 | `presentation/pos/dialogs/dialogs.dart` | 11 | 0 | ب | — | — | 0 |
| 3 | `presentation/pos/pos.dart` | 4 | 0 | ب | — | — | 0 |
| 4 | `presentation/pos/screens/pos_main_screen.dart` | 488 | 0 | ب | — | `unit/pos_cart_item_note_wiring_test.dart`، `unit/task_7_pos_weight_dialog_permission_test.dart`، `unit/task_7_pos_work_order_permission_test.dart`، `widget/dark_mode/dark_mode_smoke_test.dart`، `widget/task_7_fix_pos_ensure_permission_wrappers_test.dart` | 3 |
| 5 | `presentation/pos/widgets/cart/cart_delivery_panel.dart` | 122 | 0 | ب | — | — | 1 |
| 6 | `presentation/pos/widgets/cart/cart_payment_selector.dart` | 459 | 0 | ب | — | — | 2 |
| 7 | `presentation/pos/widgets/pos_shortcut_bar.dart` | 96 | 0 | ب | — | `widget/pos_keyboard_and_safety_test.dart` | 0 |
| 8 | `presentation/products/products.dart` | 4 | 0 | ب | — | — | 0 |
| 9 | `presentation/products/widgets/product_card.dart` | 151 | 0 | ب | — | — | 5 |
| 10 | `presentation/products/widgets/product_form.dart` | 535 | 0 | ب | — | — | 1 |
| 11 | `presentation/screens/approval_dashboard_screen.dart` | 285 | 0 | ب | — | — | 1 |
| 12 | `presentation/screens/branch_management_screen.dart` | 426 | 0 | ب | — | — | 1 |
| 13 | `presentation/screens/budget_screen.dart` | 538 | 0 | ب | — | — | 2 |
| 14 | `presentation/screens/categories_screen.dart` | 1239 | 0 | ب | — | — | 1 |
| 15 | `presentation/screens/chart_of_accounts_screen.dart` | 642 | 0 | ب | — | — | 2 |
| 16 | `presentation/screens/commercial_papers_screen.dart` | 648 | 0 | ب | — | — | 4 |
| 17 | `presentation/screens/compliance_dashboard_screen.dart` | 266 | 0 | ب | — | — | 1 |
| 18 | `presentation/screens/cost_centers_screen.dart` | 770 | 0 | ب | — | — | 2 |
| 19 | `presentation/screens/cycle_count_screen.dart` | 627 | 0 | ب | — | — | 1 |
| 20 | `presentation/screens/dashboard_screen.dart` | 1114 | 0 | ب | — | — | 2 |
| 21 | `presentation/screens/deferred_schedule_screen.dart` | 258 | 0 | ب | — | — | 1 |
| 22 | `presentation/screens/distribution_screen.dart` | 101 | 0 | ب | — | `widget/task_6a_distribution_permission_gate_test.dart` | 0 |
| 23 | `presentation/screens/enhanced_role_management_screen.dart` | 362 | 0 | ب | — | — | 2 |
| 24 | `presentation/screens/fixed_assets_screen.dart` | 656 | 0 | ب | — | `widget/task_6a_fixed_assets_permission_gates_test.dart` | 1 |
| 25 | `presentation/screens/general_ledger_screen.dart` | 603 | 0 | ب | — | — | 0 |
| 26 | `presentation/screens/inventory/inventory.dart` | 2 | 0 | ب | — | — | 0 |
| 27 | `presentation/screens/inventory/inventory_bonds_screen.dart` | 463 | 0 | ب | — | — | 1 |
| 28 | `presentation/screens/inventory/inventory_screen.dart` | 759 | 0 | ب | — | — | 1 |
| 29 | `presentation/screens/inventory/stock_transfer_screen.dart` | 438 | 0 | ب | — | — | 1 |
| 30 | `presentation/screens/inventory/widgets/inventory_filters_bar.dart` | 137 | 0 | ب | — | — | 2 |
| 31 | `presentation/screens/inventory/widgets/inventory_header.dart` | 53 | 0 | ب | — | — | 1 |
| 32 | `presentation/screens/invoice_designer/invoice_designer_properties.dart` | 1289 | 0 | ب | — | — | 2 |
| 33 | `presentation/screens/journal_entries_screen.dart` | 1058 | 0 | ب | — | — | 3 |
| 34 | `presentation/screens/landed_cost_screen.dart` | 486 | 0 | ب | — | — | 1 |
| 35 | `presentation/screens/manufacturing_screen.dart` | 160 | 0 | ب | — | `widget/task_6a_manufacturing_permission_gate_test.dart` | 3 |
| 36 | `presentation/screens/offers_screen.dart` | 303 | 0 | ب | — | `unit/task_6b_offer_cards_edit_delete_permission_test.dart`، `widget/task_6b_offer_cards_menu_permission_gate_test.dart`، `widget/task_6b_offers_create_permission_gate_test.dart` | 2 |
| 37 | `presentation/screens/operational_expenses_screen.dart` | 92 | 0 | ب | — | — | 3 |
| 38 | `presentation/screens/parties_screen.dart` | 106 | 0 | ب | — | — | 0 |
| 39 | `presentation/screens/products_screen.dart` | 161 | 0 | ب | — | — | 0 |
| 40 | `presentation/screens/purchase_invoices_screen.dart` | 938 | 0 | ب | — | — | 1 |
| 41 | `presentation/screens/purchase_returns_screen.dart` | 379 | 0 | ب | — | — | 4 |
| 42 | `presentation/screens/reports_screen.dart` | 1905 | 0 | ب | — | — | 4 |
| 43 | `presentation/screens/role_management_screen.dart` | 485 | 0 | ب | — | — | 1 |
| 44 | `presentation/screens/sales_invoices/widgets/sales_widgets.dart` | 4 | 0 | ب | — | — | 0 |
| 45 | `presentation/screens/sales_invoices_screen.dart` | 232 | 0 | ب | — | `widget/task_9_sales_documents_permission_gates_test.dart` | 3 |
| 46 | `presentation/screens/scale_plu_export_screen.dart` | 118 | 0 | ب | — | — | 1 |
| 47 | `presentation/screens/settings_screen.dart` | 1416 | 0 | ب | — | `widget/dark_mode/dark_mode_smoke_test.dart` | 4 |
| 48 | `presentation/screens/shift_close_screen.dart` | 394 | 0 | ب | — | `widget/open_shifts_screen_test.dart`، `widget/picpos_shift_close_screen_test.dart` | 1 |
| 49 | `presentation/screens/sod_matrix_screen.dart` | 291 | 0 | ب | — | — | 1 |
| 50 | `presentation/screens/tables/qr_menu_dialog.dart` | 198 | 0 | ب | — | — | 2 |
| 51 | `presentation/screens/tables/table_order_dialog.dart` | 201 | 0 | ب | — | — | 2 |
| 52 | `presentation/screens/unified_parties_screen.dart` | 519 | 0 | ب | — | — | 2 |
| 53 | `presentation/settings/settings.dart` | 4 | 0 | ب | — | — | 0 |
| 54 | `presentation/shared_widgets/customer_picker/customer_picker_field.dart` | 332 | 0 | ب | — | `widget/customer_picker_field_test.dart` | 0 |
| 55 | `presentation/shared_widgets/shared_widgets.dart` | 4 | 0 | ب | — | — | 0 |
| 56 | `presentation/widgets/advanced_filter_bar.dart` | 244 | 0 | ب | — | — | 1 |
| 57 | `presentation/widgets/app_dialogs.dart` | 671 | 0 | ب | — | — | 0 |
| 58 | `presentation/widgets/app_empty_state.dart` | 117 | 0 | ب | — | — | 2 |
| 59 | `presentation/widgets/app_loading_skeleton.dart` | 241 | 0 | ب | — | — | 0 |
| 60 | `presentation/widgets/auth/session_timeout_wrapper.dart` | 434 | 0 | ب | — | — | 1 |
| 61 | `presentation/widgets/base_form_dialog.dart` | 183 | 0 | ب | — | — | 0 |
| 62 | `presentation/widgets/branch_pl_filter.dart` | 138 | 0 | ب | — | — | 1 |
| 63 | `presentation/widgets/common_widgets.dart` | 238 | 0 | ب | — | `widget/purchases_returns_treasury_test.dart` | 1 |
| 64 | `presentation/widgets/dashboard_kpi_widgets.dart` | 377 | 0 | ب | — | — | 1 |
| 65 | `presentation/widgets/field_audit_viewer.dart` | 449 | 0 | ب | — | — | 1 |
| 66 | `presentation/widgets/form_components.dart` | 108 | 0 | ب | — | `unit/database_test.dart` | 2 |
| 67 | `presentation/widgets/help_panel_overlay.dart` | 305 | 0 | ب | — | — | 1 |
| 68 | `presentation/widgets/inventory_aging_report.dart` | 189 | 0 | ب | — | — | 1 |
| 69 | `presentation/widgets/invoice_currency_selector.dart` | 166 | 0 | ب | — | — | 1 |
| 70 | `presentation/widgets/invoice_safety_guards.dart` | 269 | 0 | ب | — | `widget/pos_keyboard_and_safety_test.dart` | 2 |
| 71 | `presentation/widgets/period_close_checklist.dart` | 333 | 0 | ب | — | `widget/screens_contrast_audit_test.dart` | 1 |
| 72 | `presentation/widgets/settings/backup_settings_widget.dart` | 460 | 0 | ب | — | — | 1 |
| 73 | `presentation/widgets/settings/mirror_pairing_dialog.dart` | 240 | 0 | ب | — | — | 2 |
| 74 | `presentation/widgets/settings/receipt_settings_widget.dart` | 666 | 0 | ب | — | — | 1 |
| 75 | `presentation/widgets/settings/user_management_widget.dart` | 698 | 0 | ب | — | — | 1 |
| 76 | `presentation/widgets/status_badge.dart` | 88 | 0 | ب | — | `unit/database_test.dart`، `widget/purchases_returns_treasury_test.dart`، `widget/status_badge_test.dart` | 0 |
| 77 | `presentation/widgets/summary_card.dart` | 142 | 0 | ب | — | `unit/database_test.dart`، `widget/screens_contrast_audit_test.dart`، `widget/summary_card_test.dart` | 1 |
| 78 | `presentation/widgets/touch_keyboard.dart` | 482 | 0 | ب | — | — | 0 |
| 79 | `presentation/widgets/touch_text_field.dart` | 288 | 0 | ب | — | — | 0 |
| 80 | `presentation/pos/dialogs/edit_cart_item_dialog.dart` | 197 | 1 | ج | `presentation/pos/dialogs/dialogs.dart` | — | 1 |
| 81 | `presentation/pos/dialogs/invoice_lookup_dialog.dart` | 200 | 1 | ج | `presentation/pos/dialogs/dialogs.dart` | — | 1 |
| 82 | `presentation/pos/dialogs/print_success_dialog.dart` | 92 | 1 | ج | `presentation/pos/dialogs/dialogs.dart` | — | 0 |
| 83 | `presentation/pos/dialogs/quick_delivery_dialog.dart` | 343 | 1 | ج | `presentation/pos/dialogs/dialogs.dart` | — | 0 |
| 84 | `presentation/pos/dialogs/weight_input_dialog.dart` | 247 | 1 | ج | `presentation/pos/dialogs/dialogs.dart` | — | 2 |
| 85 | `presentation/pos/logic/pos_credential_handler.dart` | 190 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart` | — | 0 |
| 86 | `presentation/pos/screens/pos_main_dialogs.dart` | 320 | 1 | ج (part) | `presentation/pos/screens/pos_main_screen.dart` | — | 0 |
| 87 | `presentation/pos/screens/pos_main_operations.dart` | 1049 | 1 | ج (part) | `presentation/pos/screens/pos_main_screen.dart` | — | 2 |
| 88 | `presentation/pos/screens/pos_main_print_ops.dart` | 160 | 1 | ج (part) | `presentation/pos/screens/pos_main_screen.dart` | — | 1 |
| 89 | `presentation/pos/widgets/pos_cart_panel.dart` | 112 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart` | — | 1 |
| 90 | `presentation/pos/widgets/pos_cashier_closing_dialog.dart` | 1075 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart`، `presentation/screens/shift_close_screen.dart` | — | 1 |
| 91 | `presentation/pos/widgets/pos_deleted_items_dialog.dart` | 110 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart` | — | 1 |
| 92 | `presentation/pos/widgets/pos_header.dart` | 454 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart` | `widget/pos_buttons_visibility_widget_test.dart`، `widget/task_7_pos_header_display_gates_test.dart` | 2 |
| 93 | `presentation/pos/widgets/pos_offers_dialog.dart` | 253 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart` | — | 1 |
| 94 | `presentation/pos/widgets/pos_widgets.dart` | 11 | 1 | ج | `presentation/pos/pos.dart` | — | 0 |
| 95 | `presentation/products/widgets/product_list_tile.dart` | 193 | 1 | ج | `presentation/products/products.dart` | — | 2 |
| 96 | `presentation/screens/account_mapping_settings_screen.dart` | 874 | 1 | ج | `presentation/screens/settings_screen.dart` | — | 3 |
| 97 | `presentation/screens/activity_log_screen.dart` | 617 | 1 | ج | `presentation/screens/reports_screen.dart` | — | 3 |
| 98 | `presentation/screens/analytics_dashboard_screen.dart` | 1502 | 1 | ج | `presentation/screens/reports_screen.dart` | — | 3 |
| 99 | `presentation/screens/branch_management_dialogs.dart` | 493 | 1 | ج (part) | `presentation/screens/branch_management_screen.dart` | — | 1 |
| 100 | `presentation/screens/budget_details_dialog.dart` | 246 | 1 | ج | `presentation/screens/budget_screen.dart` | — | 1 |
| 101 | `presentation/screens/commercial_papers/create_paper_action.dart` | 84 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | `unit/create_commercial_paper_action_test.dart` | 0 |
| 102 | `presentation/screens/commercial_papers/widgets/create_paper_dialog.dart` | 266 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | — | 1 |
| 103 | `presentation/screens/commercial_papers/widgets/deposit_for_collection_dialog.dart` | 156 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | — | 1 |
| 104 | `presentation/screens/commercial_papers/widgets/endorse_paper_dialog.dart` | 89 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | — | 1 |
| 105 | `presentation/screens/commercial_papers/widgets/reissue_paper_dialog.dart` | 118 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | — | 1 |
| 106 | `presentation/screens/commercial_papers/widgets/renew_paper_dialog.dart` | 95 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | — | 0 |
| 107 | `presentation/screens/commercial_papers/widgets/status_change_dialog.dart` | 133 | 1 | ج | `presentation/screens/commercial_papers_screen.dart` | — | 1 |
| 108 | `presentation/screens/commercial_papers_dialogs.dart` | 530 | 1 | ج (part) | `presentation/screens/commercial_papers_screen.dart` | — | 1 |
| 109 | `presentation/screens/create_budget_dialog.dart` | 472 | 1 | ج | `presentation/screens/budget_screen.dart` | — | 1 |
| 110 | `presentation/screens/customers_screen.dart` | 380 | 1 | ج | `presentation/screens/parties_screen.dart` | — | 2 |
| 111 | `presentation/screens/distribution/distribution_collections_tab.dart` | 342 | 1 | ج (part) | `presentation/screens/distribution_screen.dart` | — | 0 |
| 112 | `presentation/screens/distribution/distribution_routes_tab.dart` | 333 | 1 | ج (part) | `presentation/screens/distribution_screen.dart` | — | 0 |
| 113 | `presentation/screens/distribution/distribution_targets_tab.dart` | 275 | 1 | ج (part) | `presentation/screens/distribution_screen.dart` | — | 0 |
| 114 | `presentation/screens/distribution/distribution_visits_tab.dart` | 354 | 1 | ج (part) | `presentation/screens/distribution_screen.dart` | — | 0 |
| 115 | `presentation/screens/fixed_assets_dialogs.dart` | 1493 | 1 | ج (part) | `presentation/screens/fixed_assets_screen.dart` | — | 1 |
| 116 | `presentation/screens/inventory/inventory_summary_card.dart` | 74 | 1 | ج | `presentation/screens/inventory/inventory.dart` | `widget/inventory_and_cart_test.dart` | 1 |
| 117 | `presentation/screens/inventory/widgets/inventory_summary_row.dart` | 61 | 1 | ج | `presentation/screens/inventory/inventory_screen.dart` | — | 0 |
| 118 | `presentation/screens/inventory/widgets/stock_balances_table.dart` | 716 | 1 | ج | `presentation/screens/inventory/inventory_screen.dart` | — | 1 |
| 119 | `presentation/screens/inventory/widgets/stock_movements_table.dart` | 571 | 1 | ج | `presentation/screens/inventory/inventory_screen.dart` | — | 1 |
| 120 | `presentation/screens/journal_entry_create_dialog.dart` | 534 | 1 | ج (part) | `presentation/screens/journal_entries_screen.dart` | — | 3 |
| 121 | `presentation/screens/journal_entry_widgets.dart` | 314 | 1 | ج (part) | `presentation/screens/journal_entries_screen.dart` | — | 2 |
| 122 | `presentation/screens/journal_templates_screen.dart` | 357 | 1 | ج | `presentation/screens/journal_entries_screen.dart` | — | 1 |
| 123 | `presentation/screens/offers/offer_cards.dart` | 584 | 1 | ج (part) | `presentation/screens/offers_screen.dart` | — | 1 |
| 124 | `presentation/screens/offers/offer_dialogs.dart` | 1099 | 1 | ج (part) | `presentation/screens/offers_screen.dart` | — | 1 |
| 125 | `presentation/screens/opex_categories_tab.dart` | 222 | 1 | ج (part) | `presentation/screens/operational_expenses_screen.dart` | — | 2 |
| 126 | `presentation/screens/opex_expenses_tab.dart` | 293 | 1 | ج (part) | `presentation/screens/operational_expenses_screen.dart` | — | 2 |
| 127 | `presentation/screens/products/widgets/product_search_header.dart` | 694 | 1 | ج | `presentation/screens/products_screen.dart` | — | 1 |
| 128 | `presentation/screens/products/widgets/products_table.dart` | 1006 | 1 | ج | `presentation/screens/products_screen.dart` | `widget/task_8_products_grid_permission_gates_test.dart` | 2 |
| 129 | `presentation/screens/purchase_invoices/purchase_invoice_crud.dart` | 274 | 1 | ج (part) | `presentation/screens/purchase_invoices_screen.dart` | — | 0 |
| 130 | `presentation/screens/purchase_invoices/purchase_invoice_details.dart` | 166 | 1 | ج (part) | `presentation/screens/purchase_invoices_screen.dart` | — | 0 |
| 131 | `presentation/screens/purchase_invoices/widgets/purchase_invoice_form.dart` | 720 | 1 | ج | `presentation/screens/purchase_invoices_screen.dart` | `widget/purchase_invoice_branch_scope_test.dart`، `widget/purchase_invoice_form_displayed_total_matches_saved_test.dart`، `widget/purchase_invoice_form_edit_scope_test.dart` | 3 |
| 132 | `presentation/screens/purchase_returns/return_details_panel.dart` | 303 | 1 | ج (part) | `presentation/screens/purchase_returns_screen.dart` | — | 3 |
| 133 | `presentation/screens/purchase_returns/return_logic.dart` | 731 | 1 | ج (part) | `presentation/screens/purchase_returns_screen.dart` | — | 2 |
| 134 | `presentation/screens/reports/ar_aging_report_screen.dart` | 321 | 1 | ج | `presentation/screens/reports_screen.dart` | `widget/reports_screens_smoke_test.dart` | 6 |
| 135 | `presentation/screens/reports/consumption_report_screen.dart` | 441 | 1 | ج | `presentation/screens/reports_screen.dart` | `widget/reports_screens_smoke_test.dart` | 2 |
| 136 | `presentation/screens/reports/delivery_report_screen.dart` | 663 | 1 | ج | `presentation/screens/reports_screen.dart` | `widget/reports_screens_smoke_test.dart` | 2 |
| 137 | `presentation/screens/reports/financial_statements_screen.dart` | 1596 | 1 | ج | `presentation/screens/reports_screen.dart` | — | 4 |
| 138 | `presentation/screens/reports/tax_report_screen.dart` | 876 | 1 | ج | `presentation/screens/reports_screen.dart` | `widget/reports_screens_smoke_test.dart` | 2 |
| 139 | `presentation/screens/role_management/widgets/permissions_panel.dart` | 164 | 1 | ج | `presentation/screens/enhanced_role_management_screen.dart` | — | 1 |
| 140 | `presentation/screens/role_management/widgets/role_list_panel.dart` | 109 | 1 | ج | `presentation/screens/enhanced_role_management_screen.dart` | — | 2 |
| 141 | `presentation/screens/sales_invoices/widgets/sales_invoice_form.dart` | 411 | 1 | ج | `presentation/screens/sales_invoices/widgets/sales_widgets.dart` | — | 6 |
| 142 | `presentation/screens/sales_invoices/widgets/sales_invoices_dashboard.dart` | 460 | 1 | ج | `presentation/screens/sales_invoices/widgets/sales_widgets.dart` | — | 1 |
| 143 | `presentation/screens/sales_returns_screen.dart` | 522 | 1 | ج | `presentation/pos/screens/pos_main_screen.dart` | `widget/task_9_sales_documents_permission_gates_test.dart` | 2 |
| 144 | `presentation/screens/scale_plu/scale_logic.dart` | 964 | 1 | ج (part) | `presentation/screens/scale_plu_export_screen.dart` | — | 0 |
| 145 | `presentation/screens/scale_plu/scale_panels.dart` | 676 | 1 | ج (part) | `presentation/screens/scale_plu_export_screen.dart` | — | 2 |
| 146 | `presentation/screens/settings/admin_home_settings.dart` | 395 | 1 | ج (part) | `presentation/screens/settings_screen.dart` | — | 1 |
| 147 | `presentation/screens/settings/cfd_settings_card.dart` | 1006 | 1 | ج (part) | `presentation/screens/settings_screen.dart` | — | 1 |
| 148 | `presentation/screens/settings/general_settings_widgets.dart` | 707 | 1 | ج (part) | `presentation/screens/settings_screen.dart` | — | 2 |
| 149 | `presentation/screens/settings/network_mode_settings.dart` | 827 | 1 | ج (part) | `presentation/screens/settings_screen.dart` | — | 2 |
| 150 | `presentation/screens/settings/scale_barcode_settings.dart` | 269 | 1 | ج (part) | `presentation/screens/settings_screen.dart` | — | 0 |
| 151 | `presentation/screens/settings/touch_input_settings.dart` | 69 | 1 | ج (part) | `presentation/screens/settings_screen.dart` | — | 0 |
| 152 | `presentation/screens/suppliers_screen.dart` | 538 | 1 | ج | `presentation/screens/parties_screen.dart` | — | 2 |
| 153 | `presentation/screens/users_management_screen.dart` | 854 | 1 | ج | `presentation/screens/reports_screen.dart`، `presentation/screens/settings_screen.dart` | — | 0 |
| 154 | `presentation/screens/widgets/dialogs/opex_category_edit_dialog.dart` | 239 | 1 | ج | `presentation/screens/operational_expenses_screen.dart` | — | 1 |
| 155 | `presentation/screens/widgets/dialogs/opex_record_edit_dialog.dart` | 275 | 1 | ج | `presentation/screens/operational_expenses_screen.dart` | — | 0 |
| 156 | `presentation/screens/widgets/dialogs/quick_cost_center_dialog.dart` | 80 | 1 | ج | `presentation/screens/branch_management_screen.dart` | — | 0 |
| 157 | `presentation/screens/widgets/manufacturing/bom_tab.dart` | 1096 | 1 | ج (part) | `presentation/screens/manufacturing_screen.dart` | — | 2 |
| 158 | `presentation/screens/widgets/manufacturing/production_dialog_analytics.dart` | 459 | 1 | ج (part) | `presentation/screens/manufacturing_screen.dart` | — | 1 |
| 159 | `presentation/screens/widgets/manufacturing/production_orders_tab.dart` | 730 | 1 | ج (part) | `presentation/screens/manufacturing_screen.dart` | — | 2 |
| 160 | `presentation/screens/widgets/sales_invoices/sales_batch_action_bar.dart` | 163 | 1 | ج (part) | `presentation/screens/sales_invoices_screen.dart` | — | 1 |
| 161 | `presentation/screens/widgets/sales_invoices/sales_filter_bar.dart` | 272 | 1 | ج (part) | `presentation/screens/sales_invoices_screen.dart` | — | 2 |
| 162 | `presentation/screens/widgets/sales_invoices/sales_invoice_dialogs.dart` | 458 | 1 | ج (part) | `presentation/screens/sales_invoices_screen.dart` | — | 13 |
| 163 | `presentation/screens/widgets/sales_invoices/sales_invoice_save_edit.dart` | 987 | 1 | ج (part) | `presentation/screens/sales_invoices_screen.dart` | — | 3 |
| 164 | `presentation/screens/widgets/sales_invoices/sales_invoices_table.dart` | 418 | 1 | ج (part) | `presentation/screens/sales_invoices_screen.dart` | — | 2 |
| 165 | `presentation/screens/widgets/sales_invoices/sales_summary_cards.dart` | 132 | 1 | ج (part) | `presentation/screens/sales_invoices_screen.dart` | — | 3 |
| 166 | `presentation/settings/providers/settings_controller.dart` | 340 | 1 | ج | `presentation/settings/settings.dart`، `presentation/widgets/settings/backup_settings_widget.dart`، `presentation/widgets/settings/receipt_settings_widget.dart` | — | 0 |
| 167 | `presentation/settings/widgets/settings_widgets.dart` | 145 | 1 | ج | `presentation/settings/settings.dart` | — | 1 |
| 168 | `presentation/shared_widgets/customer_picker/customer_picker_card.dart` | 160 | 1 | ج | `presentation/shared_widgets/customer_picker/customer_picker_field.dart` | `widget/customer_picker_card_masking_test.dart` | 0 |
| 169 | `presentation/shared_widgets/customer_picker/customer_picker_results.dart` | 138 | 1 | ج | `presentation/shared_widgets/customer_picker/customer_picker_field.dart` | — | 0 |
| 170 | `presentation/shared_widgets/customer_picker/customer_picker_value.dart` | 33 | 1 | ج | `presentation/shared_widgets/customer_picker/customer_picker_field.dart` | `widget/customer_picker_field_test.dart` | 0 |
| 171 | `presentation/shared_widgets/dashboard_widgets.dart` | 219 | 1 | ج | `presentation/shared_widgets/shared_widgets.dart` | `presentation/widgets/dashboard_widgets_test.dart` | 1 |
| 172 | `presentation/shared_widgets/form_components.dart` | 131 | 1 | ج | `presentation/shared_widgets/shared_widgets.dart` | `presentation/widgets/form_components_test.dart` | 2 |
| 173 | `presentation/widgets/field_geo_link.dart` | 38 | 1 | ج | `presentation/screens/distribution_screen.dart` | — | 0 |
| 174 | `presentation/widgets/settings/backup_status_strip.dart` | 71 | 1 | ج | `presentation/widgets/settings/backup_settings_widget.dart` | — | 0 |
| 175 | `presentation/widgets/settings/permissions_management_widget.dart` | 1182 | 1 | ج | `presentation/screens/settings_screen.dart` | — | 2 |
| 176 | `presentation/pos/widgets/cart_view.dart` | 499 | 2 | ج | `presentation/pos/widgets/pos_cart_panel.dart`، `presentation/pos/widgets/pos_widgets.dart` | `widget/task_7_pos_grid_toggle_permission_gate_test.dart` | 1 |
| 177 | `presentation/pos/widgets/cart_widgets.dart` | 136 | 2 | ج | `presentation/pos/widgets/pos_widgets.dart` | — | 1 |
| 178 | `presentation/pos/widgets/header/pos_header_button.dart` | 60 | 2 | ج | `presentation/pos/widgets/pos_header.dart` | — | 0 |
| 179 | `presentation/pos/widgets/header/pos_low_stock_indicator.dart` | 152 | 2 | ج | `presentation/pos/widgets/pos_header.dart` | `widget/task_7_pos_header_display_gates_test.dart` | 1 |
| 180 | `presentation/pos/widgets/header/pos_notification_bell.dart` | 161 | 2 | ج | `presentation/pos/widgets/pos_header.dart` | `widget/task_7_pos_header_display_gates_test.dart` | 1 |
| 181 | `presentation/pos/widgets/header/pos_status_indicators.dart` | 66 | 2 | ج | `presentation/pos/widgets/pos_header.dart` | — | 0 |
| 182 | `presentation/pos/widgets/pos_notification_handler.dart` | 6 | 2 | ج | `presentation/pos/logic/pos_credential_handler.dart` | — | 0 |
| 183 | `presentation/screens/activity_log/activity_log_filters.dart` | 409 | 2 | ج (part) | `presentation/screens/activity_log_screen.dart` | — | 2 |
| 184 | `presentation/screens/activity_log/activity_log_items.dart` | 457 | 2 | ج (part) | `presentation/screens/activity_log_screen.dart` | — | 1 |
| 185 | `presentation/screens/purchase_invoices/widgets/purchase_invoice_form_totals.dart` | 132 | 2 | ج | `presentation/screens/purchase_invoices/widgets/purchase_invoice_form.dart` | — | 0 |
| 186 | `presentation/screens/purchase_invoices/widgets/purchase_invoice_items_table.dart` | 268 | 2 | ج | `presentation/screens/purchase_invoices/widgets/purchase_invoice_form.dart` | — | 1 |
| 187 | `presentation/screens/role_management/data/permission_categories.dart` | 312 | 2 | ج | `presentation/screens/enhanced_role_management_screen.dart`، `presentation/screens/role_management/widgets/permissions_panel.dart` | `unit/sidebar_nav_permissions_grant_test.dart`، `unit/table_action_permissions_test.dart`، `unit/zero_cost_policy_permission_test.dart` | 4 |
| 188 | `presentation/screens/role_management/widgets/permission_category_card.dart` | 182 | 2 | ج | `presentation/screens/role_management/widgets/permissions_panel.dart` | — | 1 |
| 189 | `presentation/screens/sales_invoices/widgets/sales_items_table.dart` | 290 | 2 | ج | `presentation/screens/sales_invoices/widgets/sales_invoice_form.dart`، `presentation/screens/sales_invoices/widgets/sales_widgets.dart` | — | 1 |
| 190 | `presentation/screens/sales_returns/return_details_panel.dart` | 818 | 2 | ج (part) | `presentation/screens/sales_returns_screen.dart` | — | 3 |
| 191 | `presentation/screens/sales_returns/return_logic.dart` | 651 | 2 | ج (part) | `presentation/screens/sales_returns_screen.dart` | — | 2 |
| 192 | `presentation/screens/widgets/dialogs/party_edit_dialog.dart` | 201 | 2 | ج | `presentation/screens/customers_screen.dart`، `presentation/screens/suppliers_screen.dart` | — | 0 |
| 193 | `presentation/shared_widgets/cancel_return_reason_dialog.dart` | 89 | 2 | ج | `presentation/screens/sales_returns_screen.dart` | `widget/sales_returns_leftovers_test.dart` | 0 |
| 194 | `presentation/pos/widgets/cart/cart_totals_panel.dart` | 738 | 3 | ج | `presentation/pos/widgets/cart_view.dart` | `widget/pos_buttons_visibility_widget_test.dart`، `widget/screens_contrast_audit_test.dart` | 1 |
| 195 | `presentation/pos/widgets/cart_auto_scroll.dart` | 252 | 3 | ج (part) | `presentation/pos/widgets/cart_view.dart` | — | 1 |
| 196 | `presentation/pos/widgets/cart_display_settings.dart` | 274 | 3 | ج (part) | `presentation/pos/widgets/cart_view.dart` | — | 0 |
| 197 | `presentation/pos/widgets/cart_item_tile.dart` | 824 | 3 | ج | `presentation/pos/widgets/cart_view.dart`، `presentation/pos/widgets/pos_widgets.dart` | `widget/screens_contrast_audit_test.dart`، `widget/task_7_pos_note_add_permission_gate_test.dart` | 3 |
| 198 | `presentation/screens/role_management/models/permission_category.dart` | 16 | 3 | ج | `presentation/screens/role_management/data/permission_categories.dart` | — | 0 |
| 199 | `presentation/screens/sales_invoices/sales_invoices_notifier.dart` | 478 | 3 | ج | `presentation/screens/sales_invoices/widgets/sales_invoice_form.dart`، `presentation/screens/sales_invoices/widgets/sales_invoices_dashboard.dart`، `presentation/screens/sales_invoices/widgets/sales_items_table.dart` | `unit/spec_151_e02_sales_form_display_net_base_test.dart` | 0 |
| 200 | `presentation/pos/widgets/cart/total_row.dart` | 117 | 4 | ج | `presentation/pos/widgets/cart/cart_totals_panel.dart` | `widget/pos_cart_test.dart` | 1 |
| 201 | `presentation/pos/widgets/cart_item_modifier_panel.dart` | 830 | 4 | ج (part) | `presentation/pos/widgets/cart_item_tile.dart` | — | 1 |

## الملحق ج: ملفات ميتة خارج المجموعة القديمة (139 ملفاً؛ للعلم، خارج نطاق ع-3)

| الملف | مجموعة | أسطر | الطبقة | يستورده من خارج `lib/` |
|---|---|---|---|---|
| `core/core.dart` | core | 8 | 0 | — |
| `core/edition/license_issue_args.dart` | core | 84 | 0 | `test/unit/license_issue_args_test.dart`، `tool/license/issue_license.dart` |
| `core/edition/license_payload.dart` | core | 20 | 0 | `test/unit/license_claims_test.dart`، `tool/license/issue_license.dart` |
| `core/enums/stock_adjustment_reasons.dart` | core | 56 | 0 | — |
| `core/errors/failure.dart` | core | 54 | 1 | — |
| `core/errors/result.dart` | core | 188 | 0 | `test/core/result_test.dart` |
| `core/l10n/app_localizations.dart` | core | 131 | 0 | — |
| `core/permissions/permission_enforcement_registry.dart` | core | 421 | 0 | `test/structural/picpos_permission_parity_test.dart`، `test/unit/permission_enforcement_coverage_test.dart`، `test/unit/permission_nontoggleable_registry_test.dart` |
| `core/services/backup_service.dart` | core | 101 | 0 | — |
| `core/strategies/industry_mode_strategy.dart` | core | 186 | 2 | — |
| `core/trial/trial_guard.dart` | core | 183 | 0 | — |
| `core/utils/license_encoding.dart` | core | 7 | 0 | `test/unit/license_claims_test.dart`، `test/unit/license_verifier_test.dart`، `tool/license/generate_keypair.dart` +1 |
| `core/validators/input_validators.dart` | core | 274 | 0 | `test/unit/security_validators_test.dart` |
| `core/widgets/app_form_dialog.dart` | core | 174 | 0 | `test/widget/app_form_dialog_test.dart` |
| `core/widgets/warehouse_dropdown.dart` | core | 84 | 0 | — |
| `data/database/daos/dao_extensions.dart` | core | 11 | 0 | — |
| `data/database/daos/parties_dao_ext.dart` | core | 165 | 1 | `test/integration/system_cash_parties_j3_test.dart` |
| `data/database/database_web.dart` | core | 498 | 0 | — |
| `data/database/db_connection_strategy.dart` | core | 175 | 0 | `test/unit/db_connection_strategy_test.dart` |
| `data/database/extensions/loyalty_dao.dart` | core | 266 | 0 | `tool/synthetic_db/sd_ops3.dart` |
| `data/database/migrations/fiscal_year_overlap_repair.dart` | core | 229 | 0 | `test/phase4/fiscal_overlap/fiscal_year_overlap_test.dart`، `test/phase4/fiscal_overlap/repository_fiscal_year_test.dart` |
| `data/providers/optimized_providers.dart` | core | 92 | 0 | — |
| `data/providers/supabase_providers.dart` | core | 25 | 0 | — |
| `data/repositories/party_repository.dart` | core | 57 | 0 | — |
| `data/repositories/product_repository.dart` | core | 152 | 0 | — |
| `data/repositories_impl/repositories_impl.dart` | core | 6 | 0 | — |
| `domain/domain.dart` | core | 5 | 0 | — |
| `domain/entities/branch_entity.dart` | core | 36 | 2 | `test/domain/entities/domain_entities_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/entities/category_entity.dart` | core | 50 | 2 | `test/domain/entities/domain_entities_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/entities/entities.dart` | core | 13 | 1 | — |
| `domain/entities/party_entity.dart` | core | 82 | 2 | `test/domain/entities/entities_test.dart`، `test/unit/domain_data_classes_test.dart`، `test/unit/domain_entities_test.dart` +1 |
| `domain/entities/purchases_state.dart` | core | 122 | 0 | `test/integration/purchase_flow_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/entities/safe_entity.dart` | core | 47 | 2 | `test/domain/entities/domain_entities_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/entities/transaction_entity.dart` | core | 54 | 2 | `test/domain/entities/domain_entities_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/entities/user_entity.dart` | core | 66 | 2 | `test/domain/entities/domain_entities_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/entities/warehouse_entity.dart` | core | 36 | 2 | `test/domain/entities/domain_entities_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/models/booking_overlap.dart` | core | 32 | 0 | `test/unit/booking_overlap_test.dart` |
| `domain/models/picpos_booking_view.dart` | core | 474 | 0 | `test/unit/picpos_booking_view_test.dart` |
| `domain/models/quotation_draft.dart` | core | 275 | 2 | `test/helpers/sales_doc_fakes.dart`، `test/unit/sales_doc_b_domain_test.dart`، `test/unit/sales_order_quotation_draft_test.dart` +4 |
| `domain/models/report_scope_filter.dart` | core | 34 | 3 | — |
| `domain/models/sales_document_line.dart` | core | 226 | 3 | `test/helpers/sales_doc_form_harness.dart`، `test/unit/sales_doc_b_domain_test.dart`، `test/unit/sales_order_display_status_test.dart` +8 |
| `domain/models/sales_order_draft.dart` | core | 257 | 2 | `test/helpers/sales_doc_fakes.dart`، `test/unit/sales_doc_b_domain_test.dart`، `test/unit/sales_order_display_status_test.dart` +6 |
| `domain/models/self_approval.dart` | core | 45 | 0 | `test/domain/self_approval_test.dart` |
| `domain/repositories/products_repository.dart` | core | 115 | 3 | — |
| `domain/repositories/quotations_repository.dart` | core | 23 | 0 | — |
| `domain/repositories/repositories.dart` | core | 7 | 1 | — |
| `domain/usecases/accounting/cashflow_forecast_usecase.dart` | core | 25 | 1 | — |
| `domain/usecases/auth/assign_role_usecase.dart` | core | 21 | 2 | — |
| `domain/usecases/auth/auth_usecases.dart` | core | 3 | 1 | — |
| `domain/usecases/auth/register_user_usecase.dart` | core | 44 | 2 | — |
| `domain/usecases/budget/budget_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/budget/create_budget_usecase.dart` | core | 55 | 2 | — |
| `domain/usecases/commercial_papers/commercial_papers_usecases.dart` | core | 7 | 1 | — |
| `domain/usecases/commercial_papers/manage_paper_usecase.dart` | core | 149 | 2 | `test/unit/commercial_papers_usecase_test.dart`، `test/unit/manage_paper_usecase_test.dart` |
| `domain/usecases/create_sales_invoice_usecase.dart` | core | 69 | 1 | — |
| `domain/usecases/delivery/assign_delivery_usecase.dart` | core | 38 | 2 | — |
| `domain/usecases/delivery/delivery_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/e_invoicing/e_invoicing_usecases.dart` | core | 7 | 1 | — |
| `domain/usecases/e_invoicing/submit_einvoice_usecase.dart` | core | 57 | 2 | `test/unit/domain_entities_test.dart`، `test/unit/e_invoicing_usecase_test.dart` |
| `domain/usecases/fixed_assets/fixed_assets_usecases.dart` | core | 8 | 1 | — |
| `domain/usecases/fixed_assets/manage_asset_usecase.dart` | core | 124 | 2 | `test/unit/domain_entities_test.dart`، `test/unit/fixed_assets_usecase_test.dart`، `test/unit/manage_asset_usecase_test.dart` |
| `domain/usecases/fixed_assets/run_depreciation_usecase.dart` | core | 40 | 2 | `test/unit/domain_data_classes_test.dart`، `test/unit/fixed_assets_usecase_test.dart` |
| `domain/usecases/hr/hr_usecases.dart` | core | 8 | 1 | — |
| `domain/usecases/hr/manage_employee_usecase.dart` | core | 152 | 2 | `test/unit/domain_entities_test.dart`، `test/unit/hr_usecase_test.dart`، `test/unit/manage_employee_usecase_test.dart` |
| `domain/usecases/hr/payroll_usecase.dart` | core | 98 | 2 | `test/unit/domain_entities_test.dart`، `test/unit/hr_usecase_test.dart`، `test/unit/payroll_usecase_test.dart` |
| `domain/usecases/inventory/adjust_stock_usecase.dart` | core | 127 | 2 | `test/unit/adjust_stock_usecase_test.dart` |
| `domain/usecases/inventory/inventory_usecases.dart` | core | 3 | 1 | — |
| `domain/usecases/inventory/stock_transfer_usecase.dart` | core | 38 | 0 | — |
| `domain/usecases/loyalty/loyalty_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/loyalty/redeem_points_usecase.dart` | core | 39 | 2 | — |
| `domain/usecases/manufacturing/create_bom_usecase.dart` | core | 88 | 2 | `test/unit/manufacturing_usecase_test.dart` |
| `domain/usecases/manufacturing/execute_production_usecase.dart` | core | 84 | 2 | `test/unit/domain_entities_test.dart`، `test/unit/manufacturing_usecase_test.dart` |
| `domain/usecases/manufacturing/manufacturing_usecases.dart` | core | 8 | 1 | — |
| `domain/usecases/offers/apply_offers_usecase.dart` | core | 151 | 1 | `tool/synthetic_db/sd_sales.dart` |
| `domain/usecases/parties/manage_party_usecase.dart` | core | 45 | 2 | — |
| `domain/usecases/parties/parties_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/products/manage_product_usecase.dart` | core | 56 | 2 | — |
| `domain/usecases/products/products_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/purchase_orders/create_purchase_order_usecase.dart` | core | 67 | 2 | — |
| `domain/usecases/purchase_orders/purchase_orders_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/purchases/create_purchase_usecase.dart` | core | 189 | 0 | `test/unit/create_purchase_usecase_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/usecases/purchases/purchases_usecases.dart` | core | 3 | 1 | — |
| `domain/usecases/quotations/quotations_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/reporting/generate_report_usecase.dart` | core | 76 | 2 | — |
| `domain/usecases/reporting/reporting_usecases.dart` | core | 2 | 1 | — |
| `domain/usecases/treasury/close_safe_usecase.dart` | core | 56 | 2 | `test/domain/usecases/usecase_validation_test.dart`، `test/unit/domain_entities_test.dart` |
| `domain/usecases/treasury/create_voucher_usecase.dart` | core | 61 | 2 | `test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart`، `test/qa_e2e/qa_world.dart`، `test/scenarios/sc_b_credit_sale_receipts_test.dart` +4 |
| `domain/usecases/treasury/treasury_usecases.dart` | core | 3 | 1 | — |
| `domain/usecases/usecases.dart` | core | 29 | 0 | — |
| `domain/usecases/validate_financial_period_usecase.dart` | core | 28 | 1 | — |
| `services/anomaly_detection_service.dart` | core | 204 | 0 | — |
| `services/approval_engine_service.dart` | core | 281 | 0 | — |
| `services/audit_report_generator.dart` | core | 164 | 0 | — |
| `services/auth/supabase_auth_service.dart` | core | 134 | 1 | `test/services/supabase_auth_service_test.dart` |
| `services/auth/web_data_client.dart` | core | 150 | 0 | — |
| `services/auto_posting_service.dart` | core | 220 | 0 | — |
| `services/backup/remote_backup_config.dart` | core | 104 | 1 | `test/services/remote_backup_config_test.dart` |
| `services/backup/remote_backup_service.dart` | core | 145 | 0 | — |
| `services/bank_statement_import_service.dart` | core | 213 | 0 | — |
| `services/closing_entry_service.dart` | core | 188 | 0 | — |
| `services/delta_pull_failure_tracker.dart` | core | 39 | 0 | `test/unit/delta_pull_failure_tracker_test.dart` |
| `services/enterprise_services.dart` | core | 616 | 0 | — |
| `services/error_handler.dart` | core | 370 | 0 | — |
| `services/field_audit_service.dart` | core | 290 | 0 | — |
| `services/guided_tour_service.dart` | core | 362 | 0 | — |
| `services/hr_service.dart` | core | 413 | 0 | — |
| `services/log_writer.dart` | core | 4 | 1 | — |
| `services/log_writer_io.dart` | core | 41 | 2 | — |
| `services/log_writer_web.dart` | core | 15 | 2 | — |
| `services/negative_stock_prevention_service.dart` | core | 42 | 0 | — |
| `services/password_expiry_service.dart` | core | 119 | 0 | — |
| `services/printing/formula_evaluator.dart` | core | 154 | 0 | — |
| `services/printing/pdf_print_guard.dart` | core | 100 | 0 | — |
| `services/recurring_entry_service.dart` | core | 110 | 0 | — |
| `services/reorder_point_service.dart` | core | 134 | 0 | — |
| `services/scale_xls_writer.dart` | core | 554 | 0 | `test/unit/scale_xls_writer_test.dart`، `tool/gen_nvk_sample.dart` |
| `services/sync/mirror_parity_report.dart` | core | 53 | 0 | — |
| `services/touch_keyboard_service.dart` | core | 57 | 0 | — |
| `web/web_dashboard_preview.dart` | core | 22 | 0 | — |
| `presentation/dashboard_picpos/dashboard_profit_margin.dart` | picpos | 35 | 0 | `test/phase6/statements/fs15_dashboard_margin_test.dart` |
| `presentation/dashboard_picpos/widgets/picpos_gauge.dart` | picpos | 193 | 0 | `test/widget/picpos_dashboard_gauge_test.dart` |
| `presentation/picpos_shell/picpos_document_header.dart` | picpos | 196 | 0 | `test/widget/picpos_shell_composition_test.dart` |
| `presentation/quotations_picpos/quotation_form_cards.dart` | picpos | 312 | 1 | — |
| `presentation/quotations_picpos/quotation_form_picpos.dart` | picpos | 603 | 0 | `test/widget/quotation_form_b2_b4_test.dart`، `test/widget/quotation_form_picpos_test.dart`، `test/widget/sales_conversion_ui_test.dart` +1 |
| `presentation/quotations_picpos/quotation_form_repository.dart` | picpos | 36 | 1 | `test/helpers/sales_doc_fakes.dart` |
| `presentation/sales_orders_picpos/picpos_doc_bar.dart` | picpos | 283 | 1 | — |
| `presentation/sales_orders_picpos/picpos_doc_blockers.dart` | picpos | 94 | 2 | — |
| `presentation/sales_orders_picpos/picpos_doc_conversion.dart` | picpos | 228 | 1 | — |
| `presentation/sales_orders_picpos/picpos_doc_flow_strip.dart` | picpos | 156 | 1 | — |
| `presentation/sales_orders_picpos/picpos_doc_header.dart` | picpos | 87 | 1 | — |
| `presentation/sales_orders_picpos/picpos_doc_issue_text.dart` | picpos | 79 | 1 | — |
| `presentation/sales_orders_picpos/picpos_doc_lines_card.dart` | picpos | 426 | 1 | `test/widget/sales_order_form_b2_b4_test.dart` |
| `presentation/sales_orders_picpos/picpos_doc_lookups.dart` | picpos | 68 | 1 | `test/helpers/sales_doc_form_harness.dart` |
| `presentation/sales_orders_picpos/picpos_doc_num_field.dart` | picpos | 229 | 2 | — |
| `presentation/sales_orders_picpos/picpos_doc_widgets.dart` | picpos | 433 | 3 | `test/widget/sales_doc_b1_format_test.dart` |
| `presentation/sales_orders_picpos/sales_order_form_cards.dart` | picpos | 280 | 1 | — |
| `presentation/sales_orders_picpos/sales_order_form_picpos.dart` | picpos | 587 | 0 | `test/widget/sales_conversion_ui_test.dart`، `test/widget/sales_doc_b1_format_test.dart`، `test/widget/sales_order_display_status_widget_test.dart` +2 |
| `presentation/sales_orders_picpos/sales_order_form_repository.dart` | picpos | 28 | 1 | `test/helpers/sales_doc_fakes.dart` |
| `presentation/settings_picpos/screens/cheques_picpos_create_dialog.dart` | picpos | 372 | 0 | `test/widget/cheques_picpos_create_test.dart` |
