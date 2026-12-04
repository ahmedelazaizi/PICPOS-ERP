# تقرير الدفعة B3 من الموجة ع-3 «حذف الكود الميت» (الإعدادات والتقارير ولوحات المراقبة والأدوار القديمة الميتة)

المنفِّذ: Avalon. الأساس: HEAD `7c6d2907`. لا commit ولا push. سكربتاتي ومخرجاتي خارج المستودع في `D:\qa\wave3_map\`: `b3_set.py` (المجموعة الأولية والنهائية)، `b3_names.py` (مراجع الأسماء)، `b3_codes.py` (الأكواد)، `b3_final_grep.py` (البحث النهائي)، والمخرجات `out\b3_final.json` و`out\b3_namehits.json` و`out\b3_gate_results.txt` و`out\b3_gate_final.txt`.

## 1. المجموعة

بعد إعادة تشغيل رسم الاستيراد على HEAD: `files 2613 reach 2315 strong 2307 legacy 575 dead 298 unresolved 0`.

- المجموعة الأولية: **36 ملفاً** (مفاتيح `settings` و`screens:settings-users` و`screens:reports` من `batches.json` + بنود التكليف الإضافية، الموجود منها فعلاً و`reachable=False`، ناقص `FROZEN_KEEP.txt`). لا ملف في المفاتيح الثلاثة خارج بنود التكليف.
- من بنود `screens/settings/*` أُبقي عشرة ملفات لأنها **حيّة** بالرسم الحديث (تستعملها `settings_picpos`): `screens/settings/widgets/{branch_access_dialog,security_alerts_panel,set_pin_dialog,add_user_dialog,edit_user_dialog,add_role_dialog,server_perms_toggle_dialog,warehouse_access_dialog,reset_password_dialog}.dart` (9) و`screens/settings/work_holidays_screen.dart`.
- نقطة ثابتة صارمة (أي ملف باقٍ، حيّ أو مجمَّد أو ميت خارج المجموعة، يستورد/يصدّر/يضمّ ملفاً منها يُخرجه): أُخرج **6 ملفات** ⇒ المجموعة النهائية **30 ملفاً (18,559 سطراً)**.

### 1-أ. ما أُخرج بحكم الإغلاق وسببه

| الملف المُخرَج | السبب |
|---|---|
| `screens/journal_templates_screen.dart` | يستورده `screens/journal_entries_screen.dart` (ميت لكنه من دفعة B4، باقٍ). يُحذف مع B4 |
| `screens/role_management/models/permission_category.dart` | يستورده `lib/core/permissions/permission_categories.dart` الحيّ؛ حُسم بنقله (§5) |
| `screens/role_management/widgets/permissions_panel.dart` | يستورده `enhanced_role_management_screen.dart` (مجمَّد) |
| `screens/role_management/widgets/permission_category_card.dart` | يستورده `permissions_panel.dart` (الباقي) |
| `settings/providers/settings_controller.dart` | يستورده `widgets/settings/backup_settings_widget.dart` و`receipt_settings_widget.dart` (مجمَّدان) |
| `widgets/settings/backup_status_strip.dart` | يستورده `backup_settings_widget.dart` (مجمَّد) |

لم يُخرَج شيء بسبب `export` أو `part`.

### 1-ب. المجموعة النهائية المحذوفة (30 ملفاً بالمسار تحت `lib/presentation/`، + النموذج المنقول = 31 `git rm`)

```
pos/dialogs/weight_input_dialog.dart
screens/account_mapping_settings_screen.dart
screens/activity_log/activity_log_filters.dart
screens/activity_log/activity_log_items.dart
screens/activity_log_screen.dart
screens/analytics_dashboard_screen.dart
screens/approval_dashboard_screen.dart
screens/branch_management_dialogs.dart
screens/branch_management_screen.dart
screens/compliance_dashboard_screen.dart
screens/dashboard_screen.dart
screens/deferred_schedule_screen.dart
screens/reports/ar_aging_report_screen.dart
screens/reports/consumption_report_screen.dart
screens/reports/delivery_report_screen.dart
screens/reports/financial_statements_screen.dart
screens/reports_screen.dart
screens/settings/admin_home_settings.dart
screens/settings/cfd_settings_card.dart
screens/settings/general_settings_widgets.dart
screens/settings/network_mode_settings.dart
screens/settings/scale_barcode_settings.dart
screens/settings/touch_input_settings.dart
screens/settings_screen.dart
screens/sod_matrix_screen.dart
screens/users_management_screen.dart
screens/widgets/dialogs/quick_cost_center_dialog.dart
settings/settings.dart
widgets/auth/session_timeout_wrapper.dart
widgets/period_close_checklist.dart
screens/role_management/models/permission_category.dart   (نُقل إلى lib/core/permissions/permission_category.dart)
```

لم يُحذف أي ملف من `FROZEN_KEEP.txt` (29) ولا أي ملف خارج هذه القائمة، ولا DAO ولا جدول ولا خدمة ولا `*.g.dart` ولا `database.dart` ولا الترحيل.

## 2. التحقق لكل ملف (reachable / grep / export)

- reachable: لا ملف خارج المجموعة يستورد أو يصدّر أو يضمّ أيّاً منها (الرسم كله بالاستيرادات الشرطية، والـ139 الميتة خارج المجموعة القديمة وبقية دفعات B4-B6 تُحتسب «باقية»).
- grep بالاسم المجرّد وأسماء الأصناف (من نسخة HEAD) في `lib/` و`test/` و`tool/` و`assets/` و`windows/` و`.github/` و`scripts/` و`integration_test/` و`packages/` و`server/` و`mobile/lib`: **لا استعمال حيّ** (لا `routeName` ولا خريطة ولا reflection ولا `ScreenId` ولا `export`/`part`). المتبقي بعد الحذف (`out\b3_final_grep.txt`):
  - تعليقات تاريخية («نسخة من …»/«أصل») في `lib/`: `app_main_screen.dart` و`core/constants/payment_methods.dart` و`permission_enforcement_registry.dart` و`daos/accounting_dao_writes.dart` و`domain/printing/scale_barcode_config.dart` و`accounting_picpos/account_mapping_purposes.dart` وملفات `activity_log_picpos/` و`dashboard_picpos/` و`reports_picpos/` و`settings_picpos/` و`users_picpos/`، و`screens/reports/tax_report_screen.dart:53` و`screens/settings/widgets/{edit_user,server_perms_toggle}_dialog.dart` و`widgets/settings/{cheque_receipt_drift_admin_dialog,settings_permission_tiles}.dart`. لم ألمسها (رؤوس «فورك من» تُعالَج في ع-3/B7).
  - أسماء أصناف نصوصاً (لا مسارات ولا استيراد) في اختبارات: `picpos_permission_baseline_test.dart` (خريطة وصفية، **لم يُعدَّل بقرارك**)، و`settings_unified_header_test.dart:72` وهو فحص سلبي («المركز لا يدفع الصنف المشترك»)، و`screenconfig_builds_the_picpos_fork_test.dart:125` (اختبار دالة نصية خالصة)، و`reports_hub_no_placeholder_test.dart:56-57` (فحص سلبي على مصدر المركز)، و`reports_picpos_forks_test.dart` (اسم صنف الأصل في الفحص السلبي «المركز لا يفتح الأصل»).
  - `integration_test/j09_settings_drawer_test.dart:18`: وسم لقطة `'settings_screen'` لا مرجع ملف.
  - `assets/i18n/catalog_ar.json`: خريطة تطوير غير مشحونة (`file:line` فقط)؛ لم تُحدَّث.

## 3. فحص التوائم والمحرّك (ملف:سطر)

| الملف المحذوف | التوأم الحيّ الذي فتحتُه | النتيجة |
|---|---|---|
| `dashboard_screen.dart` | `DashboardPicposScreen` (`app_main_screen_catalog.dart:8`، `dashboard_picpos_screen.dart:39`) | متاح. **خلاف:** الكود `dashboard_sales_today` (§6، DEFECT-202) |
| `reports_screen.dart` | `ReportsPicposScreen` (`app_main_screen_catalog.dart:118`) | متاح |
| `settings_screen.dart` وستة ملفات `screens/settings/*` | `SettingsPicposScreen` (`app_main_screen_catalog.dart:125`) وكل ملف له `*_picpos.dart` في `settings_picpos/screens/` (`admin_home_settings_picpos` و`cfd_settings_card_picpos` و`general_settings_widgets_picpos` و`network_mode_settings_picpos` و`scale_barcode_settings_picpos` و`touch_input_settings_picpos`) | متاح؛ ومصفوفة الصلاحيات الحيّة `permissions_matrix_picpos.dart` |
| `users_management_screen.dart` | `UsersManagementPicposScreen` (`settings_picpos_tiles.dart:44`، `web_screen_registry.dart:141`، `reports_picpos_catalog_sales_inventory.dart:420`) | متاح |
| `branch_management_screen.dart` وحواره | `BranchesPicposScreen` (`app_main_screen_catalog.dart:131`، `branches_picpos_screen.dart:362`) | متاح |
| `quick_cost_center_dialog.dart` | لا مستعمل حيّ: يستدعيه فقط `showQuickCreateCostCenterDialog` في `branch_management_dialogs.dart:466` ولا نداء لتلك الدالة في أي مكان | لا وظيفة تُفقد |
| `analytics_dashboard_screen.dart` | `AnalyticsPicposScreen` (`app_main_screen_catalog.dart:149`) | متاح |
| `activity_log_screen.dart` + `activity_log/*` | `ActivityLogPicposScreen` (`app_main_screen_catalog.dart:271`) | متاح |
| `account_mapping_settings_screen.dart` | `AccountMappingPicPosScreen` (`app_main_screen_catalog.dart:383`) | متاح |
| `financial_statements_screen.dart` | `FinancialStatementsPicPosScreen` (`:495`، `:519`) وأخواتها | متاح |
| `ar_aging` و`consumption` و`delivery` | `*ReportPicposScreen` (`reports_picpos_catalog_sales_inventory.dart:256` و`:87` و`:363`) | متاح؛ وصار `reports_screens_smoke_test` يبني الثلاثة (§4) |
| `weight_input_dialog.dart` | `_WeightInputDialog` (`pos_payment_dialogs.dart:617`، النداء `picpos_pos_product_entry.dart:59`) يقرأ الوزن الآن بـ`NumberUtils.tryParseLocale` (DEFECT-196/200 مُصلَحان) | الخلاف الذي أخّر حذفه في B2 زال ⇒ حُذف |
| `session_timeout_wrapper.dart` | `InactivityDetector` (`shell/app_shell.dart:1266`) يُخرج المستخدم بعد تعليق السلة ولا يقفل | **جزئي:** وضع القفل وفكّه بكلمة المرور/المدير/البطاقة لا نظير له ⇒ DEFECT-203 (بند لقائمة أعمال البيع السريع) |

**الخمسة الرقابية** (`approval_dashboard_screen` و`compliance_dashboard_screen` و`sod_matrix_screen` و`deferred_schedule_screen` و`period_close_checklist`): فُتحت الخمسة؛ الأربعة الأولى تنادي المخزن عبر `accountingRepositoryProvider` فقط: `getActiveWorkflows` و`runComplianceAudit` و`getActiveSodConflicts`/`getSodViolationReport`/`seedDefaultSodConflicts` و`getActiveSchedules`/`processDueRecognitions`، والخامسة ودجت عرض بردّات نداء بلا أي مخزن. المحرّك باقٍ بالكامل: الواجهات في `lib/domain/repositories/accounting_repository.dart:254-334` والتنفيذ `drift_accounting_repository.dart:655-864` والـDAO (`approval_workflow_dao` و`sod_matrix_dao` و`deferred_schedule_dao` و`compliance_dashboard_dao`)؛ و`approval_engine_service.dart:25,136,204` يستعمل `getActiveWorkflows` حيّاً. **لم يُحذف ولم يُمسّ DAO ولا جدول ولا خدمة**؛ لا مستورد لأي من الخمسة خارج المجموعة. لا خلاف ⇒ لم يُخرَج منها شيء. (لا نداء حيّ بعد الحذف لـ`processDueRecognitions` و`runComplianceAudit` و`seedDefaultSodConflicts`: كان نداؤهم الوحيد من واجهات ميتة قبل الحذف أيضاً، فلا تراجع سلوكي.)

## 4. جدول الاختبارات

| الاختبار | الإجراء | لماذا | النظير (ملف:سطر) |
|---|---|---|---|
| `widget/reports_screens_smoke_test.dart` | **أُعيد توجيهه** | استيراد ثلاثة تقارير محذوفة؛ بقيت حالة `TaxReportScreen` (مجمَّد) | الحالات الثلاث على `ArAgingReportPicposScreen` و`ConsumptionReportPicposScreen` و`DeliveryReportPicposScreen` (`:20-24`، `:44-50`)؛ تمرّ (+16) |
| `structural/report_screens_all_smoked_test.dart` | لم يُعدَّل | يمسح `screens/reports/` ويمرّ | — |
| `widget/dark_mode/dark_mode_smoke_test.dart` | **أُعيد توجيهه** | كان يبني `SettingsScreen` | يبني `SettingsPicposScreen` (`:12`، `:248`)؛ يمرّ |
| `widget/screens_contrast_audit_test.dart` | **عُدِّل** | حُذف سطح «قائمة تحقّق إقفال الفترة» (`PeriodCloseChecklist`، لا توأم ولا منطق) | بقية الأسطح (34 حالة) تمرّ |
| `widget/picpos_report_bar_test.dart` | **عُدِّل** | العدد الفعلي لشاشات `screens/reports/` التي تذكر `ReportFilterBar` صار 12 (حُذف `delivery`)، وشاشات `AppBar` اليدوية صارت 7 (حُذفت أربع) | الشرط `≥13` ← `≥12` (`:242`)، والسقف `≤11` ← `≤7` (`:229`) بتعليق؛ العددان فعليان لا إضعاف صامت |
| `structural/report_screens_seed_branch_scope_test.dart` | **عُدِّل** | عدّاد «فاحص لعشر شاشات على الأقل» صار 9 فعلاً (حُذف `delivery_report_screen` الذي كان يبذر فرعاً ويحمل حقل نطاق) | `≥10` ← `≥9` بتعليق (`:77`)؛ ظهر بالبوابة لا بالقراءة |
| `unit/report_filter_region_guard_test.dart` | **عُدِّل** | حُذفت مداخل `consumption` و`delivery` و`financial_statements` و`analytics` و`ar_aging` من قوائم المسح | بقية القائمة (13 شاشة) تمرّ (+38) |
| `unit/read_filter_gate_predicate_test.dart` | **عُدِّل** | حُذف `financial_statements_screen` من القائمة | الملفات الخمسة الباقية |
| `unit/presentation_db_import_guard_test.dart` | **عُدِّل** | حُذفت ثلاثة مداخل بائتة (`weight_input_dialog` و`ar_aging` و`financial_statements`) من الـallowlist | — |
| `unit/activity_log_presets_test.dart` | **عُدِّل** | خريطة التسميات لم تعد تحتاج استثناء `activity_log_screen.dart` | `activity_log_picpos_screen.dart` وحده |
| `unit/party_statement_picpos_wiring_test.dart` | **عُدِّل** | حُذف `reports_screen.dart` من «مواضع UralCash المرساة» | الأربعة الباقية (`unified_parties` وغيرها) |
| `unit/stock_shortage_picker_effective_default_test.dart` | **عُدِّل** | حُذف مسار `screens/settings/general_settings_widgets.dart` | `general_settings_widgets_picpos.dart:77` يمرّ |
| `static/activity_log_tables_category_parity_test.dart` | **عُدِّل** | بقيت شاشة واحدة، فسقط اختبار «الشاشتان لا تتباعدان» (يحتاج اثنتين) | حالة `table_reserve` + `add_reservation` على `activity_log_picpos_screen.dart` باقية |
| `static/reports_picpos_forks_test.dart` | **عُدِّل** | سقط شرطا «الأصل باقٍ» و«UralCash تفتحه» (الأصلان محذوفان) | باقٍ: النسخة موجودة، ومركز PicPos يفتحها ولا يفتح الأصل، وإطار PicPos، والشريط، ولا ألوان ثابتة |
| `static/settings_panels_test.dart` | **عُدِّل** | حُذف فرع قراءة `settings_screen.dart` | بقي فحص وجود `permissions_management_widget.dart` (مجمَّد) |
| `static/mode_change_single_entry_test.dart` | **عُدِّل** | حُذف مسار `network_mode_settings.dart` | نظيره `network_mode_settings_picpos.dart` في القائمة نفسها (`:74`) |
| `static/settings_unified_header_test.dart` | لم يُعدَّل | فحص سلبي بنصّ اسم الصنف | — |
| `structural/dark_mode_guard_test.dart` | **عُدِّل** | حُذفت 5 مداخل (`account_mapping_settings_screen` و`activity_log_filters` و`dashboard_screen` و`ar_aging_report_screen` و`settings_screen`) من `_allowlistedFiles`؛ الاختبار يشترط وجود الملف | — |
| `structural/dark_mode_surface_tokens_test.dart` | **عُدِّل** | حُذف مدخلان من `_scope` (`analytics_dashboard_screen` و`account_mapping_settings_screen`) | — |
| `structural/report_screens_resolve_branch_scope_test.dart` | **عُدِّل** | حُذف مدخل `ar_aging_report_screen` من `_scopedViaProvider` | نسخة PicPos في الخريطة نفسها (`:81`) |
| `structural/file_size_baseline.txt` | **عُدِّل** | 9 مداخل بائتة (ملفات محذوفة) | **لا سقف رُفع**؛ لم يُضَف مدخل |
| `structural/picpos_permission_parity_test.dart` | **عُدِّل** | §5 | — |
| `unit/permission_nontoggleable_registry_test.dart` | **عُدِّل** (لم يُذكر في التكليف) | يثبّت محتوى `knownUnenforced` حرفياً؛ أُضيف `dashboard_sales_today` | — |
| `widget/screens_picpos_theme_contrast_round3/4_test.dart` و`screens_theme_contrast_round5a/5b/5c/6a/6b/6c/7a/7b_test.dart` | **عُدِّلت** | حُذفت مداخل الملفات المحذوفة من قوائم المسح (قراءتها تفشل) | بقية القوائم كما هي |
| `structural/picpos_permission_baseline_test.dart` | **لم يُعدَّل** | خط الأساس الموجب | أخضر (+1017 في المجلد كله) |

اختبارات **حُذف** كاملةً: لا شيء (لا اختبار قديم صرف يستورد ملفاً من المجموعة؛ الثلاثة الذين يستوردون أُعيدوا أو عُدِّلوا).

## 5. الحراس البنيوية

**`picpos_permission_parity_test.dart`:**
- `_routerPairClasses`: حُذفت 9 أزواج أصولها في المجموعة (حُسبت بمطابقة القائمة بمجموعة الحذف): `ReportsScreen` و`SettingsScreen` و`BranchManagementScreen` و`AnalyticsDashboardScreen` و`ActivityLogScreen` و`AccountMappingSettingsScreen` و`FinancialStatementsScreen`×3 ⇒ **38 ← 29 زوجاً**.
- شرط الحجم `greaterThanOrEqualTo(38)` ⇒ **`29`** (العدد الفعلي) مع تعليق يشير إلى `picpos_permission_baseline_test.dart`. لم يُضعَّف.
- «الفوركات الخمس»: خرج `analytics_picpos` من القائمة (أصله حُذف) فبقيت الأربعة (`landed_cost` و`fixed_assets` و`e_invoicing` و`report_builder`)؛ ويحرس `AnalyticsPicposScreen` الشرطُ المضاف في B2 («التوائم الخمسة حيّة في كتالوج الشاشات») وخط الأساس الموجب.
- `_twins` (`settings`): **لم يُعدَّل**. بقي مجلد `lib/presentation/settings/` (فيه `widgets/settings_widgets.dart` المجمَّد و`providers/settings_controller.dart` الذي أُخرج بالإغلاق)، فالشرط «كلُّ توأمٍ في المجلدات موجودٌ فعلاً» صحيح ويمرّ. القرار: يبقى الشرط ما بقي ملفٌّ في المجلد؛ يسقط حين يُحذف ملف الإعدادات المجمَّد.
- `_absenceWitness`/`_witnessExempt`: لم تتغير؛ لم يتيتّم أي كود من `picposParityGaps` (قيس: كل كود منها مذكور في ملف باقٍ). والاختباران «لا شاهد بائت» و«السجل يتقلّص» يمرّان.
- `picpos_permission_baseline_test.dart`: **أخضر دون أي تعديل** (داخل `test/structural` كاملاً: +1017 ~6).

**قرار النموذج `PermissionCategory`:** يستورده ملف حيّ واحد فقط (`lib/core/permissions/permission_categories.dart:8`) ولا يستعمله ملف قديم آخر (حتى المجمَّدة)، وتعليق ذلك الملف نفسه ينصّ على نقله. فنُقل (15 سطراً حرفياً، بلا تغيير) إلى `lib/core/permissions/permission_category.dart` (جديد، LF)، وحُدِّث الاستيراد الوحيد، وحُذف الأصل بـ`git rm`. بذلك تُخرِج الإغلاقُ الأصلُ من القيد ويصير حذفه ممكناً؛ ولا أثر على رموز الصلاحيات ولا على `permission_categories.dart` غير سطر الاستيراد وتعليقه (تحقق بـ`dart analyze lib` و`sidebar_nav_permissions_grant_test` وأخواتها).

## 6. الأكواد التي تيتّمت ومعالجتها

قيس بـ`b3_codes.py` على الشجرة قبل الحذف (25 كوداً مذكوراً في المجموعة؛ 24 منها لها موضع إنفاذ في ملف باقٍ) وأكّدته البوابة:

- **`dashboard_sales_today`**: مذكور في `dashboard_screen.dart` وحده، ولا يذكره التوأم الحيّ. فشل بعد الحذف `permission_enforcement_coverage_test` و`permission_audit_invariants_test` كما هو مرجوّ. **المعالجة:** نُقل إلى `PermissionEnforcementRegistry.knownUnenforced` (سطران مع تعليق في `permission_enforcement_registry.dart`، الحجم 35,766 ← 35,902 بايت والسقف 37,455: **لم يُرفع**) وثُبِّت في `permission_nontoggleable_registry_test.dart`، وسُجّل **DEFECT-202**. لا تغيير في رموز الصلاحيات.
- الأكواد الأربعة والعشرون الأخرى (منها `reports_*` و`settings_*` و`users_manage` و`roles_manage` و`pos_*` المذكورة في سجل النشاط القديم و`warehouses_view` و`delivery_manage` و`kds_settings` و`modifiers_manage` و`dashboard_alerts` و`dashboard_profit` و`treasury_balance_view`): لكلٍّ موضع إنفاذ حيّ آخر في ملف باقٍ (مخرج السكربت على الطرفية، لم يُحفظ في ملف). لا كود يتيتّم بسبب ملف مجمَّد.
- بند «قفل وفكّ بالبطاقة/المدير» للبيع السريع: **DEFECT-203** (ليس كود صلاحية).

## 7. الأوامر ونتائجها

| الأمر | النتيجة |
|---|---|
| `python D:\qa\wave3_map\build_graph.py` (قبل الحذف) | `files 2613 reach 2315 strong 2307 legacy 575 dead 298 unresolved 0` |
| `dart analyze lib` (بعد الحذف وبعد نقل النموذج) | 0 أخطاء، 0 تحذيرات، 3 معلومات سابقة (`use_build_context_synchronously` ×2 و`use_null_aware_elements`) |
| `dart analyze test` | 0 أخطاء؛ 336 ملاحظة كلها سابقة (العدد نفسه قبل التعديل؛ تحذيرات `unused_import` في ملفات لم ألمسها) |
| `run_full_gate.ps1 -Target test/structural` (آخر تشغيل بعد كل التعديلات) | `+1017 ~6: All other tests passed` (الستة المتخطّاة بـ`skip` مسمّى من B2). التشغيل الأول أحمرّ بحالة واحدة (`report_screens_seed_branch_scope_test`، §4) فأُصلحت |
| `-Target test/static` | `+125 All tests passed` (كان 128 في B2: −3 اختبارات حُذفت عن قصد، §4) |
| `-Target test/unit/api_handler_perm_gate_grep_test.dart` | +12 أخضر |
| `-Target` لكل `test/unit/*permission*` | كلها خضراء بعد المعالجة؛ احمرّ `permission_audit_invariants_test` و`permission_enforcement_coverage_test` أولاً (`dashboard_sales_today`) ثم اخضرّا (+6 و+5)، وأعيد تشغيل الكل بعد التعديل الأخير |
| `-Target` لـ`test/unit/{activity_log_presets,party_statement_picpos_wiring,presentation_db_import_guard,read_filter_gate_predicate,report_filter_region_guard,report_filter_region_warning_guard,reports_hub_no_placeholder,stock_shortage_picker_effective_default}_test.dart` | كلها خضراء |
| `-Target` لـ`test/widget/` (`reports_*` و`picpos_report_*` و`settings_*` و`screens_*contrast*` و`dark_mode*` و`task_10/11/12_*`) | كلها خضراء (القائمة في `out\b3_gate_results.txt`؛ وأُعيد `reports_screens_smoke_test` و`picpos_report_bar_test` و`dark_mode` في الأخيرة) |
| `-Target test/unit/i18n_catalog_quality_test.dart` و`i18n_tr_test.dart` | أخضر (+1 و+8)؛ وفحوص الترجمة البنيوية داخل `test/structural` |

## 8. نهايات الأسطر (مقيسة)

القياس بعدّ البايت 13: نسخة HEAD عبر `cmd /c "git show HEAD:<path> > ملف"` (للملفات المعدَّلة كلها: **0 CR**، أي LF في المستودع)، ثم الملف في الشجرة الآن.
- 33 ملفاً معدَّلاً (ملفان من `lib` و31 من الاختبارات والـbaseline): لا ملف **مختلط** (كل ملف إما `CR=0` أو `CR=LF` تماماً). الملفات بـ`CR=0`: `permission_categories.dart` و`permission_enforcement_registry.dart` و`settings_panels_test` و`dark_mode_guard_test` و`file_size_baseline.txt` و`picpos_permission_parity_test` و`permission_nontoggleable_registry_test` و`presentation_db_import_guard_test` و`dark_mode_smoke_test` و`picpos_report_bar_test` و`screens_contrast_audit_test` و`screens_picpos_theme_contrast_round3_test` و`screens_theme_contrast_round5b/6a/7a_test`. والباقية (18 ملفاً) `CR=LF` (CRLF خالص في الشجرة).
- **لم أقِس حالة هذه الملفات قبل تعديلي بالبايت** (لم أحتفظ بلقطة)، فلا أدّعي أنها لم تنقلب؛ المقيس فقط ما فوق. أُجريت كل التعديلات بأداة التحرير وحدها.
- `lib/core/permissions/permission_category.dart` (جديد): `CR=0 LF=15`. هذا التقرير LF.
- `.agents/qa/defects_register.md`: قبل 1256 CR و1256 LF، بعد 1266 و1266 (CRLF خالص؛ أُضيف DEFECT-202 و203 فقط في آخره).

## 9. ما لم يتحقق

- **لم أشغّل الجولة الكاملة `test/`** (أشغّلها أنت). شغّلتُ ما في §7 فقط؛ اختبارات `unit/` و`widget/` و`integration/` غير المذكورة لم تُجرَّ، ومنها اختبارات تمسح `lib/` أو مجلداً فيه ملف محذوف بلا ذكر اسمه (ظهر واحد بهذا الشكل بالبوابة فقط: `report_screens_seed_branch_scope_test`).
- لم أقارن أيّاً من التوائم سطراً سطراً (اعتمدتُ على وجود التوأم ومداخله في الكتالوج وأسطر الاستدعاء)؛ فحصتُ بالتفصيل فقط: الوزن (الأرقام العربية) والمحرّك للخمسة الرقابية وحوار مركز التكلفة السريع.
- لم أتحقق من ظهور التوائم في الشريط الجانبي وقت التشغيل (يتوقف على الصلاحيات والتخطيط).
- لم أحسب مفاتيح الترجمة التي تيتّمت (ع-3/B7)، ولم أنظّف `catalog_ar.json`.
- لم أُحدّث رؤوس التعليقات التاريخية (§2).
- لم أفتح قاعدة المالك ولا PG ولا هاتفاً، ولم أنهِ أي عملية dart.

## الحالة

اكتملت: حذف 31 ملف `lib` (مجموعة مغلقة، 18,559 سطراً + نموذج 15 سطراً نُقل)، وتعديل 31 ملف اختبار/خط أساس وملفَّي `lib` (السجل والاستيراد)، وتعديل الحراس، وتسجيل DEFECT-202 و203. المتبقي للمالك: قرارا DEFECT-202 (`dashboard_sales_today`) وDEFECT-203 (القفل بالبطاقة/المدير)، إضافةً إلى قراري DEFECT-194 و197 من B2. لا commit ولا push.
