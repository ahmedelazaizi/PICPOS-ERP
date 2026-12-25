# FROZ-1

الشجرة `D:\PICPOS-lanes\froz1`، الفرع `lane/froz1`، الأساس `33ad17c12`. بلا commit، ولا تغيير مخطط ولا pubspec ولا `en.json` (لا نص `tr()` جديد). لم يُشغَّل التطبيق.

## النتيجة

البنود الثلاثة منفَّذة. **لكن إثبات الاختبار ناقص**: ثلاثة من اختباراتي لم تُشاهَد ناجحة بعد (انظر «غير متحقَّق»).

1. **المتبقي.** صفوف القائمتين وبطاقاتها وتقرير المبيعات (الجدول والتصدير) ونافذة تفاصيل فاتورة البيع تقرأ `openInvoicesSql`، مصدر `getInvoiceOpenRemaining`. أُضيف `getOpenRemainingForInvoices` و`sumOpenRemaining`. وحالة صف البيع المرتجَع تتبع الرقم نفسه. إذا تعذّرت قراءة المتبقي يعرض الصف «—».
2. **الوقت 12/24.** كل المواضع التي ذكرها `time1_report.md` في `screens/**` والنسخ الاحتياطي، ومعها وقت تفاصيل فاتورة البيع. السطران في `treasury_movements_list_picpos` و`picpos_invoice_header` كانا موجودين سلفاً. الحارس: `test/structural/time_display_guard_test.dart` باستثناءاته الموثّقة.
3. **خانات العملة.** شاشات الخزينة (`treasury_picpos/widgets` عدا ملفات السندات والحوارات، و`treasury/widgets`)، و`dashboard_kpi_widgets.dart`، وأداء الفروع.

## ملفات مجمّدة عُدّلت بالإذن

من `FROZEN_KEEP.txt` (وهي مخالفات `verify_delivery` الثلاث):

- `lib/presentation/screens/sales_invoices/widgets/sales_invoices_dashboard.dart`
- `lib/presentation/widgets/dashboard_kpi_widgets.dart`
- `lib/presentation/widgets/settings/backup_settings_widget.dart`

وعُدّلت كذلك ملفات من `lib/presentation/screens/**` (القائمة في `git status`).

## الفحوص

السجلات في `D:\qa\logs\froz1\`.

| الفحص | النتيجة |
|---|---|
| قبل الإصلاح (`before.log`، `guard_before.log`) | فشلت كلها: بطاقة الشراء 700 بدل 1600، البيع 1200 بدل 1600، الحارس يعدّد 20 ملفاً |
| 65 ملفاً ذا صلة + `test/structural` + اختباراتي (`after1.log`) | +1817، 6 متخطاة، 12 إخفاقاً (مفصّلة أدناه) |
| `after2.log`: اختبار المشتريات، الحارس، سقوف الأحجام، نسخة مؤقتة من `treasury_money_fully_drawn` بثلاث خانات | +13؛ الإخفاقات الثلاثة كلها في `froz1_list_remaining_test` |
| `froz1_money_decimals_test` | لم يظهر ضمن إخفاقات `after1.log` |
| `dart analyze lib` (`analyze.log`) | تحذيران (استيراد `intl` غير مستعمل) أزلتهما بعده، و10 ملاحظات info. **لم أعد تشغيله** |
| `verify_delivery.ps1` بعد `-Fix` | FAIL=3 (المجمّدة أعلاه)، ونهايات الأسطر أُصلحت |

## غير متحقَّق

في `test/integration/froz1_list_remaining_test.dart`:

- **شاشة قائمة البيع** لم تنجح بعد. آخر تشغيل: فيض 6.5 بكسل في حبّة الحالة بخط الاختبار (`sales_invoices_table.dart:662`). صغّرت مقياس الخط في الاختبار إلى 0.5.
- **اختبارا تقرير المبيعات (12 و24)** علقا في تجهيز القاعدة إذا جاءا بعد اختبار شاشة البيع. نقلت اختبار الشاشة إلى آخر الملف. السبب استنتاج لم أثبته.
- التشغيل الذي يحمل التعديلين بقي ينتظر القفل المشترك فأوقفته عند حد الوقت.

الأمر المتبقي:

`powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-lanes\froz1\tool\qa\with_sqlcipher.ps1 flutter test --no-pub --timeout=4x test/integration/froz1_list_remaining_test.dart test/structural/time_display_guard_test.dart`

## اختبارات قديمة تحتاج تحديثاً (لم ألمسها، لعامل الاختبارات)

- `test/integration/sales_summary_return_remaining_test.dart`، «آجل غير مسدد…»: يزرع مستند مرتجع `paid = total`، أي رداً نقدياً على فاتورة لم تُقبض. بالتعريف المعتمد المتبقي 10 لا 5. الإصلاح: `paid: 0` لمرتجع الآجل.
- `test/unit/purchase_summary_status_counts_test.dart`، «المتبقي = …»: يزرع حركة مخزون بلا صف `purchase_return_balance`، فالمتبقي 600 لا 500. الإصلاح: زرع صف التسوية.
- `test/widget/treasury_money_fully_drawn_test.dart` (6 حالات): يتوقع `#,##0.00`. باستبدالها بـ`#,##0.000` في نسخة مؤقتة (حُذفت) لم تفشل، فالمبالغ لا تُقص.

## لم يُصلح (خارج البنود)

1. شارة صف **الشراء** تقرأ الحالة المخزَّنة: مسدَّد رُدّ منه جزء يظهر متبقيه 0 مع «غير مدفوع». صف البيع لا يعاني هذا.
2. شرائح «مدفوع/جزئي/غير مدفوع» ترشّح بالحالة المخزَّنة، وبطاقات SQL (عند تحديد مدى تاريخ) لا تتبع الشرائح. سلوك سابق.
3. خانتان ثابتتان ما زالتا في: `voucher_form_picpos`، `voucher_allocation_guard`، حوارات السندات (لعامل آخر)، `picpos_cashier_closing_dialog`، `picpos_cash_not_delivered_notice`، `invoice_safety_guards` (مجمّد).
4. `salesInvoiceNetRemaining` و`refundedIn`/`SalesInvoiceSummary.refunded` لم تعد تغذّي أي رقم معروض (الأولى احتياط فقط). أبقيتها لأن اختبارات قديمة تقرؤها.
5. أماكن تحسب `total − paid` بلا مرتجع أصلاً لم تُمسّ: `purchases_report_screen`، `sales_by_classification_report`، `report_generator`، `api_routes_m1_pos`.
6. على فواتير مرتجعة قديمة بلا صفوف `*_return_balance` يبقى المتبقي كاملاً؛ هذا تعريف `getInvoiceOpenRemaining` نفسه (قراءة، لم أقسه على بيانات قديمة).
