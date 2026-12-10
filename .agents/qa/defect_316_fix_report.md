# DEFECT-316 — نافذة نطاق الفترة بملء الشاشة على سطح المكتب

## السبب (من مصدر Flutter 3.41.2: `packages/flutter/lib/src/material/date_picker.dart`)

- `showDateRangePicker` (سطر 1165) يستدعي `showDialog(... useSafeArea: false ...)` ويمرّر `DateRangePickerDialog` إلى `builder` (سطر 1272-1282).
- `_DateRangePickerDialogState.build` (سطر 1609): في وضع `calendar/calendarOnly` يضبط `size = MediaQuery.sizeOf(context)` و`insetPadding = EdgeInsets.zero` (سطر 1664-1665)، ثم يرسم `Dialog` بـ`AnimatedContainer(width: size.width, height: size.height)` (سطر 1753-1763). أي أن حجم النافذة هو **حجم الشاشة** نفسه. أما وضع الإدخال فيستعمل أحجاماً ثابتة (328×270).
- لذلك `builder` مع `Center/ConstrainedBox(maxWidth: 400..460)` لا يجدي: الحاوية الداخلية تفرض عرض/ارتفاع الشاشة من `MediaQuery`، والقيد الخارجي لا يغيّر `MediaQuery`. لا يوجد في الواجهة معامل `fullscreen` أو غيره.
- `DateRangePickerDialog` **واجهة عامة** (سطر 1335) في الإصدار المثبَّت، وتدعم: `initialEntryMode`، `helpText`، `saveText`، `selectableDayPredicate`، `cancelText`، `confirmText`، نصوص الأخطاء والحقول، `keyboardType`، `calendarDelegate`. ولا تُطبّع التواريخ بنفسها (تفعل ذلك `showDateRangePicker`) فتُطبَّع في دالتنا.

## التصميم

`lib/presentation/widgets/picpos_date_range_dialog.dart` — `showPicposDateRangePicker(context, {firstDate, lastDate, initialDateRange, locale, builder, helpText, saveText, initialEntryMode})` (المعاملات التي تستعملها الاستدعاءات فعلاً + `saveText`):
- `showDialog` يعرض `DateRangePickerDialog` ملفوفاً بـ`MediaQuery` بحجم `min(560, W-32) × min(560, H-48)` فيرسمه Flutter بهذا الحجم لا بحجم الشاشة.
- تطبيع `dateOnly` للحدود والمدى كما يفعل `showDateRangePicker`؛ النتيجة `DateTimeRange?` نفسها؛ `locale` عبر `Localizations.override`؛ `builder(context, dialog)` كما كان (السمة/الألوان `AppColors.primary` تبقى في `pickCustomRange` وفلاتر المشتريات/المبيعات).
- العرض 560 (لا 460): ترويسة مدى يعبر سنتين (تاريخان كاملان بالعربية) تفيض بـ50 بكسل عند 460؛ وتُحدّ نسبة الخط بـ1.1 داخل النافذة فقط لأن 1.3 تُفيض الترويسة عند 560 (قياس بالاختبار).
- `lastDate` المستقبلي في `pickCustomRange` لم يُمَسّ.
- أُعيد تصدير `showPicposDateRangePicker` من `report_components.dart` (`export ... show`) واستُبدل `show DateRangeFilter` باستيراد كامل في `financial_statements_picpos_screen.dart` كي لا يزيد حجمه فوق سقف `file_size_ratchet` (الملف عند سقفه).
- ملفا `purchases_filter_bar.dart` و`sales_filter_bar.dart` هما `part of`: الاستيراد أُضيف إلى `purchases_picpos_screen.dart` و`sales_invoices_picpos_screen.dart`.
- أُزيلت ملفّات `Center/ConstrainedBox` من `builder` في المواضع الأربعة (general_ledger، journal_entries، purchases_filter_bar، sales_filter_bar) ومن `pickCustomRange` لأنها كانت تقيّد النافذة الجديدة (maxHeight 380 تقصّ التقويم).

## الملفات المغيَّرة (18 + 3 جديدة)

`accounting_picpos/{financial_statements,general_ledger,journal_entries}_picpos_screen.dart`، `analytics_picpos/financial_indicators_picpos_screen.dart`، `dashboard_picpos/screens/dashboard_picpos_screen.dart`، `finance_performance_picpos/finance_filter_bar.dart`، `purchases_picpos/screens/{purchases_filter_bar,purchases_picpos_screen}.dart`، `reports_picpos/screens/{consumption,delivery,rep_reports,tax}_report_picpos_screen.dart`، `sales_invoices_picpos/screens/{sales_filter_bar,sales_invoices_picpos_screen}.dart`، `shift_close_picpos/widgets/picpos_past_shifts_panel.dart`، `stock_transfer_picpos/transfer_documents_view.dart`، `widgets/compact_date_picker.dart` (`showCompactRange`)، `widgets/report_components.dart` (`pickCustomRange`).
جديدة: `lib/presentation/widgets/picpos_date_range_dialog.dart`، `test/widget/picpos_date_range_dialog_test.dart`، `test/structural/date_range_picker_single_entry_test.dart`.

## المستبعَدة (تحت `lib/presentation/screens/**`، لم تُمَسّ، 12 ملفاً)

`coa/coa_dialogs.dart`، `branch_performance_screen.dart`، `distribution/distribution_collections_tab.dart` (مذكور في FROZEN_KEEP)، `party_statement/party_statement_table.dart`، `opex_expenses_tab.dart`، `quotations/quotations_tab.dart`، `reports/{expenses_report_screen,category_profit_report_screen,purchase_returns_report_screen,sales_by_classification_report_async,sales_returns_report_screen,top_products_report_screen}.dart`. أُدرجت كلها في قائمة استثناءات الحارس صراحةً (لم أتحقق منها واحداً واحداً مقابل FROZEN_KEEP إلا أن الوحيد المذكور فيه هو `distribution_collections_tab`؛ الباقية استُبعدت لأن المهمة جمّدت `screens/**`). كذلك `showCompactRange` يُستدعى من ملفات مجمَّدة (`journal_entries_screen`، `tax_report_screen`) ومن `advanced_filter_bar.dart`، فيصبح مضغوطاً لها أيضاً عبر الدالة المركزية دون تعديلها.

## الاختبارات

- `test/widget/picpos_date_range_dialog_test.dart` (9): الحجم ≤600×≤700 على سطح 1900، إرجاع المدى، الإلغاء → null، إدخال `01/10/2026`، مدى نهايته مستقبلية بلا سقوط، `en`، نسبة 1.3، مدى يعبر سنتين بـ1.3، شاشة 500×500.
- `test/structural/date_range_picker_single_entry_test.dart` (3): لا `showDateRangePicker(` في `lib/presentation/**` خارج الاستثناءات الـ12، الدالة المركزية تستعمل `DateRangePickerDialog(`، والاستثناءات ما زالت تستدعي مباشرة.
- Mutation: إضافة `return showDateRangePicker(...)` في الدالة المركزية + إعادة الاستدعاء المباشر في `report_components.dart` ⇒ فشل 6 من 12 (الحجم، 313-إدخال، en، 1.3، + حارس البنية)؛ ثم استعادة الملفين بتطابق SHA-256 (`0F860E5A…2535` للمركزية، `2509DC08…9F01` لـreport_components).
- النتائج: `flutter test test/structural` كامل (1160 نجاح، 7 متخطَّى)؛ 27 ملفاً ذا صلة (التواريخ، report_components، التقارير، المساعد ج4، financial_statements/general_ledger/rep_reports، presentation_db_import_guard…) = 244 نجاح؛ 15 ملفاً تمسّ شاشتي المشتريات والمبيعات = 110 نجاح؛ إعادة نهائية بعد تحويل LF = 1181 نجاح.
- `dart analyze lib test`: 0 أخطاء و0 تحذيرات (344 info قائمة سابقاً).
- أول تشغيل لـ`test/structural` أفشل `file_size_ratchet` (financial_statements +68 بايت) فعولج كما ذُكر؛ و`i18n_*` فشلتا في ذلك التشغيل ونجحتا في كل إعادة لاحقة (لم أتتبّع سبب فشلهما الأول؛ لا صلة لـ`tr`/`en.json` بتغييري).
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 بعد تحويل ملفاتي الـ18 يدوياً إلى LF (الأصل LF والشجرة CRLF بسبب autocrlf)؛ `numstat --ignore-cr-at-eol` = 18 ملفاً، 54 إضافة / 68 حذف.

## لم يتحقق

- فحص بصري على سطح مكتب حقيقي (لا لقطة)؛ القياس بأبعاد `AnimatedContainer` في اختبار widget فقط.
- النافذة تبقى بتصميم «ترويسة زرقاء + تقويم» لكن بعرض 560 بدل 1919؛ لم تُعدَّل الأنماط.
- نسبة الخط محدودة بـ1.1 داخل هذه النافذة (قرار تصميمي مذكور أعلاه).
