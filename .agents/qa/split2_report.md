# SPLIT-2 (فرع `lane/split2`، الأساس `d9965eca0`)

الحالة: الترحيل مكتمل والفحوص المذكورة أدناه ناجحة. لا commit ولا push.

## النتيجة
- قُسّم 42 ملفاً إلى 42 ملف `part` جديداً ثم شُغّل `tool/codemod/font_icon_codemod.dart`. المعدَّل في `lib/`: 52 ملفاً (منها جذور مكتبات وأجزاء وسعها السقف).
- أساس الحارس: `fontSize` 1135 → 466، `Icon.size` 552 → 297، `iconSize` 9 → 8، المجموع 1696 → 771. لا مفاتيح جديدة ولا زيادات.
- لم يُرفع أي سقف في `file_size_baseline.txt`، ولا ملف جديد يتجاوز 30KB.
- لا لمس لمسارات العمال الآخرين ولا لملفات `FROZEN_KEEP.txt`.

## طريقة النقل
- `*_widgets.dart` (19 ملفاً): تصريحات علوية كاملة (صنف أو دالة أو enum أو ثابت) منقولة حرفياً.
- `*_sections.dart` (23 ملفاً): دوال نُقلت حرفياً داخل `extension` على الصنف أو الـmixin أو نوع الـextension نفسه. هذا ليس نقل صنف، فالإرسال فيه ساكن.
- لا دالة منقولة تستعمل `setState` أو `super.`.
- **خطر وُجد وأُصلح:** `_syncCourierHandle` كانت تُمرَّر إلى `addListener` و`removeListener`، وtear-off دوال الـextension غير متساوية، فلا يُزال المستمع. لم يكشفه `analyze` ولا الاختبارات ولا برهان النص. أُعيد تقسيم `delivery_management_screen` بنقل `_buildEmptyState` بدلاً منها.
- بعد الإصلاح: الدوال المنقولة الممرَّرة دون استدعاء هي `_handleExport` و`_bulkGenerateCodes` و`_printReport`، وكلها `onPressed:` فقط.

## برهان المطابقة
`dart .agents/qa/split2_verify.dart` ← `modified=52 identical=52 newParts=42 movedLines=1103 different=0`. يقارن `HEAD` ناقص الأسطر المنقولة بالملف الحالي سطراً بسطر بعد إعادة الثوابت لأرقامها، ويتجاهل استيراد `type_scale` و`part`/`part of` وغلاف `extension` والأسطر الفارغة.

## الملفات والكتل (تحت `lib/presentation/`)
- `accounting_picpos/`: `bank_reconciliation` (`_arabicDigits`)، `chart_of_accounts` (`_handleExport`)، `financial_statements` (`FinancialStatementsView`)، `journal_entries_picpos_create_dialog` (`showTemplateSelectionDialog`)، `journal_entries_picpos_screen` (`_NumCell`).
- `activity_log` (`ActivityLogPresets`)، `analytics` (`_kMetrics`)، `categories` (`_branchInvoicedBanner`)، `e_invoicing` (`_taxesOf`).
- `asset_card` (`_monthsAr`)، `fixed_assets_picpos_screen` (`_deprRatio`)، `floor_plan_designer_picpos` (`_divider`)، `floor_plan_canvas` (`floorPlanKindLabel`).
- `landed_cost` (`_Computed`)، `opex` (`_periodLabels`)، `report_builder` (`_kEntities`)، `scale_logic` (`_showExportErrorDialog`)، `scale_panels` (`_buildScaleTypeBadge`).
- `cfd_settings_card` (`_buildStatusBadge`)، `cheques` (`_isDeposited`)، `network_mode` (`_buildModeChip`)، `picpos_cashier_closing` (`_fmt`).
- `payment_voucher` (`_printA4Preview`)، `receipt_voucher` (`_buildCalcRow`)، `safe_management` (`_colorForType`)، `add_product_dialog` (`_BomComponentRow`).
- `screens/`: `delivery_management` (`_buildEmptyState`)، `e_invoice_dashboard` (`_bulkGenerateCodes`)، `fixed_assets_dialogs` (`_ImmutableFieldRow`)، `invoice_section_editor` (`FieldAlignment`)، `journal_entries` (`_buildHeader`)، `login` (`_socialDot`).
- `screens/`: `party_dialogs` (`showExcelOptionsDialog`)، `product_edit_dialog` (`_buildLockedBanner`)، `purchase_invoice_form` (`_buildSummaryRow`)، `purchase_orders` (`_buildEmptyState`)، `return_logic` (`_printReturnInvoice`).
- `screens/reports/` و`tables/`: `expenses` (`_buildContent`)، `purchases` (`_printReport`)، `sales_by_classification` (`_buildMiniStat`)، `treasury` (`_UserStatRow`)، `split_table_dialog` (`_DialogSplitPort`).

## تعديلات الحُرّاس (إشارة للموضع الجديد، دون حذف فحص)
- قوائم التباين: `screens_picpos_theme_contrast_round2/round4`، `screens_theme_contrast_round5a/5b/5c/6a/6b/6c/7a/7b`، `settings_picpos_theme_contrast_test`: أُضيفت الأجزاء الجديدة (وفي 5c أيضاً خريطة الأب).
- أُضيف الجزء إلى قائمة المسارات: `dark_mode_surface_tokens_test`، `settings_panels_test`، `mode_change_single_entry_test`.
- صارت تقرأ المكتبة كاملةً عبر `readLibrarySource`: `coa_panel_replaces_the_dialogs_test` (الشاشة)، `asset_card_keeps_its_facts_test` (البطاقة والشاشة)، `invoice_form_scope_parity_test`، `treasury_report_running_balance_test` (فحص `balanceAfter`)، `mirror_login_gates_test`، `server_verify_fallback_test`.
- `report_screens_resolve_branch_scope_test`: أُضيفت 4 أجزاء تقارير إلى `_notAScreen` (على سابقة موجودة في الملف). **هذا استثناء من الفحص**، لا إشارة لموضع؛ ملفات الشاشات نفسها ما زالت تُفحص.
- `font_icon_baseline.txt`: وُلّد بـ`UPDATE_FONT_ICON_BASELINE=1`.

## الفحوص
- `dart analyze lib`: خروج 0، صفر أخطاء وصفر تحذيرات، 10 ملاحظات `info` (العدد نفسه بعد كل دفعة).
- `test/structural` كاملاً بعد آخر تعديل: 1238 ناجحاً، 7 متجاوزة.
- اختبارات `test/static` و`unit` و`integration` و`phase0` التي تذكر الملفات المعدَّلة (30 ملفاً): 270 ناجحاً (قبل إعادة تقسيم شاشة التوصيل).
- `test/widget` بأسماء الملفات المعدَّلة (21 ملفاً): 181 ناجحاً.
- `test/widget` كاملاً (489 ملفاً، 6 دفعات): 4361 ناجحاً، 67 متجاوزاً، وفشل واحد في حارس 7a بسبب إضافتي جزأين إلى قائمة `_parents`. أُزيلا.
- إعادة التباين والتوصيل و`settings_unified_header` و`party_statement_picpos_wiring` و`activity_log_presets` بعد الإصلاحين: 301 ناجحاً.
- دفعات `widget` من 0 إلى 3 جرت قبل إعادة تقسيم شاشة التوصيل، ولم تُعَد كاملةً بعده.
- `gen_assistant_kb.dart --check`: خروج 0. `git diff --check`: خروج 0.
- `verify_delivery.ps1` دون `-Fix`: `FAIL=0 WARN=1` (عمليات Dart/Flutter لجلسات أخرى). نهايات ملفات الاختبار أُعيدت LF بعد أن أبلغ عن 21 قلباً.
- لم يُشغَّل: باقي `test/unit` و`test/integration`، تشغيل التطبيق، PostgreSQL، لقطات golden.

## ملاحظات للمنسّق
- **ضعف سابق في `picpos_permission_baseline_test` (لم أعدّله):** تغطية `products_expiry` و`products_image` لفورك `SalesInvoicesPicposScreen` تقوم على تطابق وهمي: regex يقرأ «class for» من تعليق `Helper class for product unit row data` في `product_edit_dialog.dart`. نقل ذلك التعليق يُفشل الحارس، ولهذا بقي `_EditProductUnitRow` مكانه.
- **`split1` لم يُنقل:** تقسيمه (`product_edit_rows.dart`) وتعديله للحارس لا حاجة إليهما هنا، ويتعارضان مع هذا الفرع.
- لم يُرحَّل (مسارات عمال آخرين): `picpos_dialog`، `picpos_return_form_kit`، `purchases_invoices_table`، `sales_invoice_save_edit`، `receipt_voucher_dialog_picpos`. وكذلك `cart_auto_scroll` و`cart_display_settings` (جذرهما `cart_view.dart` مجمَّد).
- المتبقي في الأساس (771) حرفيات بلا ثابت مطابق، أو في ملفات مستثناة.
- أدوات التقسيم المؤقتة وسجلات الاختبار في `.dart_tool/split2/` (خارج git).
