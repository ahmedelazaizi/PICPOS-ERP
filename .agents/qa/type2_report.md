# TYPE-2 / الدفعة A1 — ترحيل مطابِق للقيمة (lane/type2، الأساس 55a96e9a)

## الخماسي
1. **ماذا:** أداة AST آلية (`tool/codemod/font_icon_codemod.dart`) رحّلت `fontSize`/`iconSize`/`Icon(size:)` الرقمية الحرفية إلى `FontScale`/`IconScale` ذات القيمة المطابقة تماماً؛ شُغّلت على 13 مجموعة مجلدات تحت `lib/presentation/**` (عدا `screens/**`، PDF، preview، template، `*.g.dart`، وملفات `FROZEN_KEEP.txt` غير الشاشات).
2. **كم:** 426 ملفاً معدَّلاً (`git diff`: 2532 إضافة / 2166 حذفاً)، منها نحو 7 ملفات «استيراد فقط» (جذور `part`). 0 ملفات تحت `screens/`.
3. **كيف تحققت:** `dart analyze lib` = 10 معلومات (مطابقة تماماً لقبل التعديل: 0 أخطاء، 0 تحذيرات) بعد كل مجموعة؛ أداة التحقق `font_icon_verify.dart`: **426 مطابق / 0 مخالف**؛ `test/structural` كاملاً (177 ملفاً، 3 أوامر): All tests passed (502+725+11)، `[E]`=0، ويشمل `file_size_ratchet_test` والحارس الرقمي؛ `test/widget` كاملاً (482 ملفاً، 5 أوامر): All tests passed (1113+1090+692+720+701)، `[E]`=0؛ اختبار الأداة 11/11؛ `gen_assistant_kb.dart --check` خروج 0؛ `verify_delivery.ps1` ... **FAIL=0 WARN=1** (التحذير: عمليات dart/flutter تعمل من عامل آخر).
4. **ما تُرك:** انظر أدناه.
5. **ما لم يُشغَّل:** اختبارات `test/` خارج `structural` و`widget` (مثل `test/unit` عدا ملف الأداة، `test/integration`)، لا تشغيل للتطبيق ولا PostgreSQL ولا لقطات golden. المطابقة المرئية مبرهنة نصياً (القيمة العددية نفسها) لا بصرياً.

## الأرقام (عدّاد الحارس الرسمي، قبل → بعد)
| النوع | قبل | بعد |
|---|---:|---:|
| `fontSize` | 2960 | 1660 |
| `Icon.size` (الحارس يعدّ `const Icon`/`new` فقط) | 1315 | 776 |
| `iconSize` | 28 | 9 |
| المجموع | 4303 | 2445 |

- الأداة نفسها رحّلت 1763+ خطاً، 1113+ أيقونة بحسب الإحصاء المجمّع للدفعات (تشمل `Icon(...)` بلا `const` التي لا يعدّها الحارس لأن المحلّل غير المحلَّل يقرؤها استدعاء دالة).
- الفرق بين الأساس القديم والجديد: **انخفاض فقط (0 زيادة، 0 مفاتيح جديدة)، وبقيم مرحَّلة فقط** (تحققت برمجياً: كل مفتاح انخفض قيمته ضمن خريطة الثوابت). الأساس الجديد مطابق بايتاً لما يولّده السكربت المستقل.
- أكثر القيم بقاءً (حارس): fontSize 11 ×513، 12 ×496، 13 ×210، 14 ×93، 16 ×84، 18 ×72، 12.5 ×42، 11.5 ×25؛ Icon.size 18 ×208، 16 ×195، 20 ×100، 15 ×80، 14 ×80، 22 ×26. **أغلب الباقي له ثابت مطابق لكنه في ملفات لم تُرحَّل** (أدناه).
- القيم بلا ثابت مطابق (تبقى للدفعات اللاحقة): 15، 22، 17، 19، 23، 9، 10، 8، 26، 27، 34، 36، 40، 44، 56، 60، 80 للأيقونات؛ 9، 10، 17، 19، 22، 24، 26، 36، 48 للخط.

## ما تُرك بلا ترحيل ولماذا
- **حجم الملف (سقف `file_size_baseline.txt`، بلا تعديل للأساس):** 31 ملفاً كان الترحيل سيزيدها فوق سقفها، تُركت كما هي (والأداة تتحقق تلقائياً قبل الكتابة): accounting_picpos/{bank_reconciliation_picpos_screen, chart_of_accounts_picpos_screen, financial_statements_picpos_screen, journal_entries_picpos_create_dialog, journal_entries_picpos_screen}; analytics_picpos/screens/analytics_picpos_screen; categories_picpos/screens/categories_picpos_screen; e_invoicing_picpos/screens/e_invoicing_picpos_screen; fixed_assets_picpos/screens/{asset_card_picpos, fixed_assets_picpos_screen}; floor_plan_picpos/{screens/floor_plan_designer_picpos_screen, widgets/floor_plan_canvas_picpos}; landed_cost_picpos/screens/landed_cost_picpos_screen; opex_picpos/screens/opex_picpos_screen; picpos_shell/{picpos_dialog, picpos_return_form_kit}; purchases_picpos/screens/purchases_invoices_table; report_builder_picpos/screens/report_builder_picpos_screen; sales_invoices_picpos/screens/sales_invoice_save_edit; scale_plu_picpos/screens/{scale_logic_picpos, scale_panels_picpos}; settings_picpos/screens/{cfd_settings_card_picpos, cheques_picpos_screen, network_mode_settings_picpos}; shift_close_picpos/widgets/picpos_cashier_closing_dialog; treasury/widgets/{payment_voucher_dialog, receipt_voucher_dialog, safe_management_dialog}; treasury_picpos/widgets/receipt_voucher_dialog_picpos; widgets/dialogs/add_product_dialog; activity_log_picpos/screens/activity_log_picpos_screen. وملفات `part` التابعة لجذر لا يتسع للاستيراد تُركت معه (activity_log_filters/items/table_picpos).
- `pos/widgets/cart_auto_scroll.dart` و`cart_display_settings.dart` (جزءان من `cart_view.dart` المجمَّد).
- المجمَّد: `lib/presentation/screens/**` وملفات `FROZEN_KEEP.txt` الثمانية خارجها (لأن `verify_delivery` يفشل بتعديل أيّ منها).
- مستثنى: ملفات PDF/preview/template (قاعدة الحارس).
- التعبيرات المحسوبة والمتغيرات والقيم بلا ثابت مطابق: لم تُمسّ.

## ملاحظات للمنسّق
- **`test/structural/font_icon_baseline.txt` غير متتبَّع في git:** `.gitignore:226` (`font_*.txt`) يتجاهله، ولم يكن في فرع 55a96e9a (موجود فقط كملف غير متتبَّع في شجرة type1). ولّدتُ الأساس القديم من HEAD (مطابق لنسخة type1 بالتجزئة) ثم الجديد. لن يظهر في `git status`؛ يلزم `git add -f` أو استثناء في `.gitignore` (لم أعدّل `.gitignore`).
- أُضيفت جذور `part` استيراداً فقط (يخدم أجزاءها). نمط الاستيراد يتبع الغالب في كل ملف (نسبي أو `package:picpos_erp`)، وفي موضعه المرتّب.
- النهايات: الفهرس LF بالكامل؛ كُتبت الملفات المعدَّلة LF؛ فرق `git diff --shortstat` مع `autocrlf` تشغيلاً وإيقافاً متطابق (لا قلب نهايات).
- ملفات جديدة: `tool/codemod/font_icon_codemod.dart`، `tool/codemod/font_icon_verify.dart`، `test/unit/design_system/font_icon_codemod_test.dart` (+ هذا التقرير؛ `.agents/qa/refs/` كان غير متتبَّع قبلي).
- طفرة: جعل الأداة تعيد `12` الأيقونة إلى `FontScale.caption` أفشل اختبار الأداة (2 فاشلان)، واستُعيد الملف بتجزئة SHA-256 مطابقة (`491393C6…AA68`).
- حادثتان أصلحتهما أثناء العمل: (1) الدفعة 1 سبقت إضافة حارس الحجم فأُعيدت ملفاتها الثمانية الكبيرة وأجزاؤها إلى نص HEAD (كتابة `git show HEAD:path`)؛ (2) محقق التكافؤ عالج أولاً سطر فاصل المجموعة الجديدة للاستيراد.
