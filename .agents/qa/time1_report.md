# TIME-1 + UI-1

الفرع `lane/time1` من `01c9cbe57`. لا commit ولا push. لا تغيير في المخطط ولا `en.json` ولا ملفات `FROZEN_KEEP.txt`.

## (أ) وقت ويندوز 12/24

**المصدر الذي اعتُمد:** `sShortTime` عبر `GetLocaleInfoEx(LOCALE_SSHORTTIME = 0x79)`، لا `MediaQuery.alwaysUse24HourFormat`.

- محرّك ويندوز في Flutter 3.41.2 ([system_utils.cc](https://raw.githubusercontent.com/flutter/flutter/3.41.2/engine/src/flutter/shell/platform/windows/system_utils.cc)) يقرأ `LOCALE_STIMEFORMAT` (الوقت الطويل)، و`settings_plugin.cc` لا يراقب تغيّر الإعدادات الإقليمية.
- اختبار `time_display_test` يقارن القارئ الأصلي بقيمة `sShortTime` في السجل على هذا الجهاز (`h:mm tt`، بينما `sTimeFormat` = `h:mm:ss tt`).

**الدالة:** `formatClock` / `formatDateClock` في `lib/core/utils/time_display.dart`. «ص/م» أو `AM/PM` بحسب لغة الواجهة، أو لغة المستند في القوالب المطبوعة، وعربية في المستندات العربية الثابتة.

**طُبّقت على:** ساعة البيع السريع، الإيصالات الحرارية وسندات القبض/الصرف المطبوعة، قوالب PDF وتذييل التقارير، ترويسة تصدير Excel، آخر فاتورة والمعلّقات والفواتير السابقة، إغلاق الوردية والورديات السابقة، المطبخ وطلبات الضيوف، سجل العمليات والتدقيق، حركة المخزون والجرد، الحضور وجدول الورديات، الفوترة الإلكترونية (عرض فقط)، المزامنة والنسخ والأجهزة المربوطة، تقرير التوصيل.

**لم تتغيّر عمداً:** صيغ التخزين والمزامنة والفوترة وأسماء الملفات، حمولة QR (`receipt_qr_decision.dart`)، حقول الإدخال بصيغة `HH:mm` (الحضور والعروض)، نص تدقيق الحضور المخزَّن، السجلات التقنية. `audit_report_generator.dart` بلا مستدعٍ فتُرك.

### ما بقي (يرى العميل فيه النظام القديم)

`screens/**` المجمّدة، تحت `lib/presentation/`:

- `screens/reports/`: `sales_report_screen.dart:58`، `sales_returns_report_screen.dart:36`، `purchase_returns_report_screen.dart:36`، `shifts_report_screen.dart:57`، `treasury_report_screen.dart:53`، `sales_by_classification_report.dart:553`. **مركز تقارير PicPos يفتح شاشات من هذا المجلد.**
- `screens/stock_movements_screen.dart:35,332`، `screens/loyalty_transactions_tab.dart:22`، `screens/hr/widgets/attendance_tab.dart:89`، `screens/sales_invoices/widgets/sales_invoices_dashboard.dart:357`، `screens/quotations/quotations_tab.dart:505`، `screens/sync/sync_conflicts_screen.dart:381`، `screens/invoice_designer/invoice_preview_dialog.dart:523`، `screens/developer_tools_screen.dart:404`، `screens/e_invoice_widgets.dart:212`، `screens/tables/table_log_sheet.dart:159`.
- `widgets/settings/backup_settings_widget.dart:138,243` (في `FROZEN_KEEP`).

ملفات العاملين الآخرين (لم تُعدَّل):

- `treasury_picpos/widgets/treasury_movements_list_picpos.dart:64` ← `formatClock(at)`.
- `invoice_form_picpos/picpos_invoice_header.dart:24-26` ← `formatClock(state._date)`.

## (ب) الملاحظات الثلاث

1. قائمة البدء: `_hasAnyInvoice` كانت تعيد `true` دائماً؛ صارت `getInvoicesPaged(limit: 1)`.
2. خانات العملة: بطاقات الرئيسية (`home_kpi_strip.dart`) و«الأداء المالي» (`finance_format.dart`) تتبع `AppConstants.decimalPlaces`.
3. حساب الفرع: حُذف سطر رموز الصلاحيات وبقي العدد. جُدّدت `branch_5_account_1366/1920.png` ونُظرت لقطة 1366.

نمط الخانتين باقٍ خارج النطاق: شاشات الخزينة (`treasury_picpos/widgets/*`، لعامل آخر)، `dashboard_kpi_widgets.dart` (مجمّد)، `screens/branch_performance_screen.dart`.

## الاختبارات

- قبل الإصلاح: 7 إخفاقات متوقعة (وقت القالب `15:05`، قاعدة فارغة مكتملة، `0.00`، ساعة 24، `pos_access`)، واختبار `finance_format` منفصلاً.
- `test/structural` (مع `finance_performance_screen_test`): 1264 ناجحاً، 6 متخطّاة، وإخفاق واحد: `templated_invoice_service.dart` تجاوز سقف 30KB بسبب سطر الاستيراد. أُصلح بتصدير `formatClock` من `print_values.dart`. لم تُعَد المجموعة البنيوية كاملة بعده، بل `file_size_ratchet_test` فقط.
- الدفعة الأخيرة (سقف الحجم، الوقت، الطباعة، قائمة البدء، الأجهزة المربوطة): 74 ناجحاً، خروج 0.
- `finance_performance_screen_test`: حُدّثت توقعاته من خانتين إلى ثلاث للدينار.
- **إخفاق باقٍ: 5 حالات في `hr_attendance_screens_test`** (اللوحة بأربعة أوضاع، و«تحضير الكلّ»). الاختبار يزرع عطلة رسمية يوم 25-12 ويقيس على تاريخ اليوم، والتشغيل وقع يوم 25-12. السبب مستنتج من الكود ولم يُعَد التشغيل بتاريخ آخر.
- لقطات `branch_5_account` جُدّدت بـ`--update-goldens --plain-name branch_5_account`.
- `dart analyze lib`: خروج 0، عشر ملاحظات info، بلا أخطاء أو تحذيرات.
- `verify_delivery.ps1 -Base 01c9cbe57`: `FAIL=0 WARN=1` (عمليات dart/flutter لعاملين آخرين).

## لم يُتحقق منه

- تغيير إعداد الوقت في ويندوز أثناء تشغيل التطبيق (لم أغيّر إعدادات الجهاز). اختبار الساعة يحاكي التغيّر فقط.
- شكل «ص/م» على ورق طابعة حرارية فعلية أو في PDF مطبوع.
- الطباعة على جهاز مضيف تتبع إعداد ذلك الجهاز، لا إعداد الجهاز الطالب.
