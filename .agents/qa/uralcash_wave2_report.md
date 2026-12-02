# إزالة uralcash نهائياً: الموجة ع-2 (طيّ `Brand.isPicPos` وحذف `Brand.id/isUralCash/isPicPos/isKnown/assertKnownBrand`)

> المنفِّذ: Avalon. الأساس: commit `fb18e2c5` (ع-1). لا commit ولا push (يعمل المالك عليهما).

## 1. العدّ الفعلي (بحث حسّاس لحالة الأحرف: `Brand\.(isPicPos|isUralCash|isKnown|id)\b|assertKnownBrand`)

| المجال | قبل (عند HEAD) | بعد |
|---|---|---|
| `lib/` | 124 سطراً في 44 ملفاً (منها سطران في `brand.dart` نفسه، و31 سطر تعليق توثيقي، والباقي 91 سطر كود) | 0 |
| `test/` | 69 سطراً في 30 ملفاً | 0 |
| `tool/` | 1 سطر (تعليق في `run_full_gate.ps1`) | 0 |
| `mobile*/` `packages/` `server/` | 0 | 0 |

المتوقع في المهمة كان ~119 موضعاً/41 ملفاً في `lib/` و~72 سطراً/34 ملفاً في الاختبارات: المقيس أعلاه. تنبيه: بحث `Select-String` الافتراضي **لا يفرّق حالة الأحرف**، فيلتقط `brand.id` (متغيّر محلي) في `tool/gen_installer_art.dart:124,136,148` وهو ليس `Brand.id`: **لا يُمسّ** (مولّد فن المثبّت، ع-5).

لا حالة `skip:` تعتمد `isPicPos`/`isUralCash` بقيت عند HEAD (أزالها ع-1)؛ الوحيد الذي وُجد `isUralCash` هو تأكيد في `brand_picpos_test.dart`.

## 2. ما طُوي (ملفاً ملفاً، مجمَّعاً)

### `lib/`
- **`core/config/brand.dart`:** حُذف `id` (و`String.fromEnvironment('APP_BRAND')`) و`isUralCash` و`isPicPos` و`isKnown` و`_known` و`assertKnownBrand`. صارت كل ثوابت `Brand` حرفية PicPos (`name`، `nameAr`، `logoAsset`، `dbPrefix='picpos'`، `dataFolderName='PicPos'`، `backupFolderName='PicPos_Backups'`، `documentCompanyFallback='PicPos'`، `pgIdentifier='picpos'`، `vendor*=''`، `defaultProfileCode='lite'`). كلها `const` (عدا `nameAr` وكان getter أصلاً). حُذفت قيم UralCash وبيانات المورّد Ural Technology من الملف.
- **`main.dart`:** حُذف استدعاء `Brand.assertKnownBrand()`.
- **كتالوج الشاشات `app_main_screen_catalog.dart` (44 فرعاً):** 41 ثلاثيّة `Brand.isPicPos ? PicPosX : OldX` ⇒ `PicPosX`، وتسمية `hr` ⇒ `tr('الحضور والرواتب')`؛ مع حذف 5 بدائل احتياطية (`inventoryIssueBond`، `financialIndicators`، `financePerformance`، `itemCard`، `warehouses*`). ثم حُذف 41 `import` صار غير مستعمل من `app_main_screen.dart`.
- **الثيم:** `app_colors.dart` (7 ثوابت `const` ثلاثية ⇒ قيمة PicPos، تبقى `const`)؛ `app_theme.dart`: `designLanguage='picpos'`، `lightTheme/darkTheme` ⇒ `PicPosTheme`، وحُذفت الخاصيات الخاصة `_uralCashLightTheme` و`_uralCashDarkTheme` و`_buildTextTheme` (ميتة مباشرة وتُرى من المحلّل `unused_element`) مع الاستيرادات.
- **السياسات:** `feature_policy.dart` (`BusinessProfile.lite` ⇒ `litePicpos`)، `screen_registry.dart` (`forProfile` بلا شرط، `restaurant`/`lite` ⇒ نسختا PicPos)، `pos_layout_policy.dart` (`current` ⇒ `picpos`)، `business_profile_provider.dart` (`isPicPos: true`)، `picpos_bookings_retirement.dart` (`kBookingsRetired = true` const)، `support_env.dart` (`'PICPOS'`)، `log_writer_io.dart` (`Brand.dbPrefix`).
- **القائمة الجانبية `auth_providers.dart`:** `kNavGroupDefs = kNavGroupDefsPicPos`، `kAllNavItemDefs` بلا فرع، `navItemVisibleForBrand` بلا فرع UralCash، وحُذفت `_kNavGroupDefsUralCash` و`_kUralCashFinanceLayout` و`_uralCashFinanceNavLayout` (ميتة بالطيّ).
- **المكوّنات:** `report_scaffold.dart` (إطار PicPos وحده)، `report_filter_bar.dart` (`PicPosReportFilterBar` وحده، وحُذف `_topCtrl`)، `app_form_dialog.dart` (`PicPosDialog` وحده)، `searchable_dropdown.dart` (ألوان PicPos)، `pos_buttons_visibility_section.dart` (`PosLayout.picpos`)، `product_grid.dart` (`saleTypeDot/dimWhenOutOfStock: true` في 4 مواضع)، `add_user_dialog.dart` (فحص تأكيد كلمة المرور دائماً)، `app_shell.dart` (فئات التقارير وإدخالات البحث دائماً)، `reports_picpos_catalog_sales_inventory.dart` (`FinancialStatementsPicPosScreen`).
- **حوارات الفرعين الكبيرة:** `printers_screen.dart` و`work_holidays_screen.dart`: حُذف حوار `AlertDialog` القديم (≈230 سطراً + ≈115 سطراً) وبقي حوار PicPos. (احتُفظ بإزاحة الكود كما هي داخل كتلة `{ … }` صريحة لتقليل التغيير؛ لم يُعَد التنسيق.)
- **تعليقات:** ~25 تعليقاً توثيقياً ذكر `Brand.isPicPos` أُعيدت صياغته (ملفات `*_picpos` ونحوها).

### `tool/`
حُذف `--dart-define=APP_BRAND=picpos` من: `run_sqlcipher_tests.ps1` (رسالة)، `owner_db/run_upgrade_headless.ps1`، `perf/sale_latency_probe.ps1`، `synthetic_db/generate_synthetic_db.ps1`، وعُدّل `owner_db/run_upgrade_headless_test.dart` (تعليق + سبب)، `synthetic_db/sd_world.dart` (تعليق)؛ وحُذف المعامل `-Brand` ومتغيّره من `visual_e2e/run_visual_e2e.ps1` (لم يستدعه أحد). `qa/run_full_gate.ps1`: تعليق فقط. سلامة بناء الجملة لكل ملف `.ps1` معدَّل: فُحصت بالمحلّل (0 أخطاء).

### الاختبارات (راجع §4 للقرارات)
`brand_picpos_test` · `brand_artifact_guard_test` · `settings_panels_test` · `picpos_screen_fork_guard_test` · `screenconfig_builds_the_picpos_fork_test` · `picpos_permission_parity_test` · `journal_screen_is_reachable_and_named_test` · `journal_voucher_wiring_test` · `asset_screens_have_their_writers_test` · `dark_tokens_match_picpos_theme_test` · `hr_attendance/hr_payroll/hr_picpos/inventory/rep_distribution nav_wiring` · `quotations_screen_wiring_test` · `sidebar_owner_layout_test` · `picpos_bookings_retired_surfaces_test` · `picpos_fixed_assets_reps_groups_test` · `picpos_sales_purchases_menu_test` · `picpos_lite_kitchen_policy_test` · `picpos_scale_plu_test` · `pos_layout_policy_test` (تعليقات + سطر) · `purchase_return_records_screen_test` · `picpos_report_bar_test` · `picpos_invoice_bottom_bar_test` · `i18n_all_screens_english_sweep_test` · وتعليقات فقط في عدة ملفات.

## 3. ما صار يتيماً (لـع-3، بتحليل الوصول لا بقائمة)

لم يُحذف أي ملف شاشة/كود. رموز/ملفات صارت بلا مستهلك إنتاجي بعد الطيّ (مستهلكوها الوحيدون اختبارات أو بعضها بعضاً):
- **شاشات UralCash القديمة** كانت مستوردة من `app_main_screen.dart` وحُذف استيرادها: `PosScreenV2`, `DashboardScreen`, `OffersScreen`, `TablesScreen`, `ProductsScreen`, `CategoriesScreen`, `UnifiedPartiesScreen`, `InventoryScreen`, `PurchaseInvoicesScreen`, `TreasuryScreen`, `ReportsScreen`, `SettingsScreen`, `BranchManagementScreen`, `AnalyticsDashboardScreen`, `SalesInvoicesScreen`, `ActivityLogScreen`, `InventoryBondsScreen`, `StockTransferScreen`, `ScalePluExportScreen`, `EInvoiceDashboardScreen`, `DistributionScreen`, `ManufacturingScreen`, `OperationalExpensesScreen`, `ChartOfAccountsScreen`, `AccountMappingSettingsScreen`, `JournalEntriesScreen`, `CostCentersScreen`, `CommercialPapersScreen`, `FixedAssetsScreen`, `GeneralLedgerScreen`, `LandedCostScreen`, `CycleCountScreen`, `ReportBuilderScreen`, `SalesReturnsScreen`, `PurchaseReturnsScreen`, `ShiftCloseScreen`, `FinancialStatementsScreen`. (ملفاتها باقية؛ بعضها ما زال مستعملاً من أماكن أخرى — يحسم ع-3.)
- `FeaturePolicy.lite` و`ScreenRegistry.lite` و`ScreenRegistry.restaurant` (مستعملة من اختبارات ومن بناء `restaurantPicpos`)، `PosLayoutPolicy.stacked` و`forBrand` (اختبارات وأحد اختبارات الودجت)، `kPicPosOnlyNavIndexes`، `report_scaffold`: المعاملات `appBarLeading/appBarBottom/brandedAppBar` بلا أثر (موثّقة في الدالة)، `isPicPos` معامل `withIndustryTablesOverride` (يمرَّر `true`).
- `lib/presentation/widgets/report_components.dart` (`DateRangeFilter` ما زال مستعملاً من `picpos_report_bar`)؛ `legacy_identifiers.dart`: لم يُمسّ (ع-4).

## 4. اختبارات تغيّرت وقراراتها

| الملف | القرار |
|---|---|
| `brand_picpos_test` | حُذف تأكيد `Brand.id/isPicPos/isUralCash/isKnown/assertKnownBrand`؛ بدلُه تأكيد `Brand.name/dbPrefix/dataFolderName`. الباقي (الاسم، اللوجو، ملفات القواعد السبعة، النطاق) كما هو. |
| `brand_artifact_guard_test` | قائمة السماح `_libLiteralAllowList` تنكمش فقط: حُذفت أربعة مدخلات (`brand.dart`، `support_env.dart`، `app_theme.dart`، `log_writer_io.dart`) لأنها لم تعد تحوي حرفاً أجنبياً؛ وإلا فشل اختبار «المدخل ما زال لازماً». |
| `settings_panels_test` | انقلبت 3 اختبارات كانت تثبّت وجود الفرعين: صارت تثبّت أن `PicPosDialog` وحده يُبنى و`AlertDialog` غائب (أقوى لا أضعف)؛ وعدّادات «موضعَي النداء = 2» صارت `= 1`. |
| `picpos_screen_fork_guard_test` | صار يثبّت `const XPicposScreen()` موجود و`const XScreen()` القديم **غائب** من الكتالوج. |
| `screenconfig_builds_the_picpos_fork_test` | الحارس كان يشترط «كل شاشة مشتركة لها توأم يجب أن تحمل فرع علامة»؛ صار «لا يُبنى أي أصل قديم له توأم PicPos» (أقوى). |
| `picpos_permission_parity_test` | **أخطر تغيير هيكلي:** أزواج (فورك ↔ أصل قديم) كانت **مشتقّة** بـregex من تفريع `Brand.isPicPos ? … : …` في الموجّه (41 زوجاً)؛ لا مصدر للاشتقاق بعد الطيّ. تُثبَّت الآن 41 زوجاً بأسماء الأصناف (استُخرجت من HEAD بنفس regex) وتُحَلّ إلى ملفاتها وقت التشغيل، مع اختبار يفشل إن لم يُحَلّ زوج (لا انكماش صامت). **التغطية لم تنقص الآن؛ وعند حذف أصل (ع-3) يُحذف زوجه عن قصد.** |
| `journal_screen_is_reachable_and_named_test` | بدل «يحمل فرع علامة وكلا الشاشتين»: «يبني الشاشة المعاد تصميمها ولا يبني القديمة». |
| `hr_payroll_nav_wiring_test` | آخر اختبار («UralCash: الشاشة القديمة لم تُمسّ») كان يثبّت نص ثلاثية الكتالوج؛ صار يثبّت `label: tr('الحضور والرواتب'),` وغياب `tr('الموظفين')` وبقاء `HRScreen` (سلوك PicPos). |
| مجموعات `UralCash: بلا تغيير` في `picpos_fixed_assets_reps_groups_test` و`picpos_sales_purchases_menu_test` | **حُذفت** (تعمل فقط تحت فرع UralCash؛ كانت تخرج مبكراً `return` تحت PicPos). |
| `picpos_lite_kitchen_policy_test` | حُذف اختبار «UralCash-lite لم تتغيّر»؛ اختبار «الفرق ثلاثة أعلام» باقٍ (يحرس `litePicpos`). |
| `picpos_report_bar_test`، `purchase_return_records_screen_test` | عُدّلت التأكيدات النصية: غياب `AppBar`/`DateRangeFilter`/الأصل القديم بدل حضور الفرعين. |
| `distribution_signing_guard_test:105`، `brand_artifact_guard_test:252` | **تُركا عمداً**: يثبّتان أن `ci.yml` يحوي `APP_BRAND=picpos` (موجود في تعليق سطر 721 يصف `build_picpos.bat`)، وهو لا أثر له بعد حذف قراءته. تنظيف `build_picpos.bat` والتعليق والاختبارين معاً هو ع-5. |
| الباقي | طيّ مباشر لـ`if (Brand.isPicPos) … else …` على فرع PicPos، بلا إضعاف. |

لم أجد اختباراً **ينقلب فشلاً** لأنه كان يعمل تحت الفرع الآخر وحده: تحت بوابة ع-1 (الافتراضي picpos) كانت الاختبارات كلها تعمل على فرع PicPos أصلاً، فالطيّ لا يغيّر ما تقيسه البوابة إلا الحارسات النصية المذكورة أعلاه.

## 5. ما لم أفعله عمداً

- لا حذف أي ملف (شاشات/سمات/تخطيطات: ع-3).
- لا `legacy_identifiers.dart` ولا الملح ولا `ural_`/`URAL_` (ع-4).
- `build_picpos.bat` (تتبّعه git: ليس «غير متعقَّب» كما ذُكر في المهمة) و`build_release.bat` و`installer/*` و`assets/*` و`windows/*`: لم تُمسّ (ع-5). **ما زال `build_picpos.bat` يمرّر `--dart-define=APP_BRAND=picpos`**: لا أثر له (قيمة غير مقروءة) لكنه ذكر قائم ينتظر ع-5. `ci.yml` لم يتغيّر: لا يمرّر `APP_BRAND` (تعليق السطر 721 فقط).
- `test/audit_repro/rerun_matrix/README.md` يذكر `--dart-define=APP_BRAND=picpos` (وثيقة تاريخية): لم يُمسّ.
- لا Drift ولا `database.dart` ولا `*.g.dart` ولا ترحيل ولا build_runner.
- لا `dart format` على ملفات قديمة: كتلتا `printers_screen`/`work_holidays_screen` الباقيتان محفوظتان بإزاحتهما القديمة داخل `{ … }`.
- لم أُنهِ أي عملية dart.

## 6. التحقق (كل أمر نُفّذ فعلاً؛ لكل بوابة `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target <هدف>` بلا `-Brand`)

| الفحص | النتيجة |
|---|---|
| `dart analyze lib` | 0 أخطاء، 0 تحذيرات (3 `info` قائمة قبلي في ملفات لم أمسّها: `purchase_returns_picpos_logic.dart:48`، `sales_returns_picpos_logic.dart:84`، `cwi_sync_orders.dart:89`) |
| `dart analyze test` | 0 أخطاء؛ 336 مشكلة قائمة قبلاً في ملفات أخرى؛ **0 تحذير في أي ملف اختبار عدّلته** |
| `test/structural` كاملاً | **969 ناجحاً، 0 فاشل** (يشمل `file_size_ratchet`: لا سقف مرفوع) |
| `test/static` كاملاً | 128 ناجحاً (فشل واحد في أول تشغيل: توقّعي `AlertDialog` غائباً في `printers_screen.dart` وفيه تأكيد حذف قديم؛ صُحّح الاختبار ليعدّ 1 للطابعات و0 للعطلات، ثم أُعيد فنجح) |
| `test/unit/brand_picpos_test.dart` | 20 ناجحاً |
| ملفات الاختبار المعدَّلة (unit: accounting_groups_layout، first_run_profile_roundtrip، industry_mode_drives_tables، picpos_bookings_retired_surfaces، picpos_fixed_assets_reps_groups، picpos_lite_kitchen_policy، picpos_sales_purchases_menu، picpos_scale_screen_reachable، pos_layout_policy، quotations_screen_wiring، sidebar_owner_layout؛ widget: picpos_invoice_bottom_bar، picpos_pos_dark_mode، picpos_report_bar، picpos_scale_plu، purchase_return_records_screen، i18n_all_screens_english_sweep) | كلها ناجحة (كل ملف بتشغيل منفصل) |
| اختبارات تحرس ملفات عدّلتها (app_form_dialog، report_filter_bar، work_holidays_screen، pos_selection_panel_layout، pos_buttons_visibility_widget، picpos_ui_fix_dialogs_format، quick_sale_payment_path، task_7/task_10 permission gates، quick_sale_settings_chrome، picpos_settings، dark_mode_smoke، `test/widget/analytics`، core_widgets_dark_contrast، picpos_shell*، screens_theme_contrast_round7a/7b، sidebar_header_layout، report_category_nav، `test/unit/permissions` (233)، readable_colors، picpos_theme_bold_text، feature_validator، bookings_feature_flag، first_run_domain، picpos_restaurant_mode_screens، screen_registry_core_screens، web_screen_scope، finance_performance/financial_statements/template_resolution wiring، nav_search ×2، close_app_gate، db_connection_strategy، screen_permission_map، presentation_db_import_guard، party_statement_picpos_wiring، spec_097، developer_session_logout، permission_enforcement_coverage، industry_mode_preloaded، picpos_add_party_dialog_fork، switch_user_shift) | كلها ناجحة |
| `test/security/older_client_200_compat_test.dart` (11) و`test/unit/api_handler_perm_gate_grep_test.dart` (12) | ناجحان (لم أمسّ مساراً مضيفاً؛ شُغّلا احتياطاً) |
| بحث `Brand\.(isPicPos\|isUralCash\|isKnown\|id)\b\|assertKnownBrand` (حسّاس الحالة) في `lib/ test/ tool/ mobile*/ packages/ server/` | **0 في الكل** |
| نفس البحث بـ`Select-String` الافتراضي (غير حسّاس) | 3 أسطر: `tool/gen_installer_art.dart:124,136,148` (`brand.id` متغيّر محلي، ليس `Brand.id`)؛ مستثناة عمداً (ع-5) |
| `APP_BRAND` في `lib/ tool/ .github/` | `ci.yml:721` فقط (تعليق يصف `build_picpos.bat`)؛ لا قراءة `fromEnvironment('APP_BRAND')` في أي مكان |
| نهايات الأسطر | قيست كل ملف عدّلته مقابل خط الأساس المسجَّل قبل التعديل (LF/CRLF/مختلط): لا انقلاب. استثناء وحيد: `tool/visual_e2e/run_visual_e2e.ps1` كان فيه 5 `CR` شاردة (مختلط) فصار LF صرفاً بتعديل أسطره، وهو يطابق HEAD (LF). `docs/plans/scale_label_.../scale_label_preview.pdf` ملف المالك المعدَّل: لم أمسّه. |

لم أُشغّل `test/` كلها (يشغّلها المالك). لم أشغّل البوابة الكاملة ولا اختبارات PG/الأجهزة.

## 7. ما لم يتحقق / تحفّظات

- لم يُشغَّل كل اختبار `test/unit` و`test/widget`: شُغّلت الملفات المعدَّلة والحارسة لما عدّلته فقط؛ ما عداها (ومنه ما يستورد الملفات المعدَّلة بوجه غير مباشر) تغطيه الجولة الكاملة عند المالك.
- لم أبنِ التطبيق ولم أشغّله (لا `flutter build`): الطيّ مُتحقَّق منه بالمحلّل والاختبارات فقط.
- `test/audit_repro/**` (تعليقات تشغيل فقط عُدّلت): لم تُشغَّل (تُشغَّل بـ`--run-skipped`).
- لم أضف شيئاً إلى `defects_register.md`: لم أجد عيباً سلوكياً في المنتج خلال هذه الموجة.
- الكتلتان الباقيتان في `printers_screen.dart` و`work_holidays_screen.dart` تحملان إزاحتهما القديمة داخل `{ … }` (تنسيق فقط)؛ يعيد ع-3 تنسيقهما إن شاء.
- `ScreenRegistry.restaurant`/`lite` و`FeaturePolicy.lite` و`PosLayoutPolicy.stacked/forBrand`: باقية عن قصد (يستعملها `restaurantPicpos` أو اختبارات حارسة)؛ لا يعلنها المحلّل يتيمة لأنها `public`.
