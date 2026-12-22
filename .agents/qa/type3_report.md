# TYPE-3 / الدفعة A2

الحالة: بدأ العمل؛ الفرع `lane/type3` وشجرة العمل كانت نظيفة عند الفحص الأول.

- أساس الحارس المتتبَّع قبل → بعد: `fontSize` = 1660 → 1135، و`Icon.size` = 776 → 552، و`iconSize` = 9 → 9؛ المجموع 2445 → 1696. قورنت جميع المفاتيح مع `HEAD`: صفر مفاتيح جديدة أو زيادات؛ الملف بنهايات الفهرس LF.
- يستثنى `first_run/**` وقائمة `FROZEN_KEEP.txt` وملفات PDF والمعاينات والقوالب والملفات المولدة.
- معاينة سقف الحجم: تُترك دون ترحيل ملفات `screens/` التالية: `delivery_management_screen.dart`, `e_invoice_dashboard_screen.dart`, `fixed_assets_dialogs.dart`, `invoice_designer/invoice_section_editor.dart`, `journal_entries_screen.dart`, `login_screen.dart`, `parties/party_dialogs.dart`, `products/widgets/product_edit_dialog.dart`, `purchase_invoices/widgets/purchase_invoice_form.dart`, `purchase_orders_screen.dart`, `purchase_returns/return_logic.dart`, `reports/expenses_report_screen.dart`, `reports/purchases_report_screen.dart`, `reports/sales_by_classification_report.dart`, `reports/treasury_report_screen.dart`, `tables/split_table_dialog.dart`. كذلك `e_invoice_widgets.dart`, `journal_entry_create_dialog.dart`, `journal_entry_widgets.dart` لأن جذورها لا تتسع للاستيراد.
- القيم دون ثابت مطابق والتعبيرات غير الحرفية تبقى كما هي.
- نُفذ الترحيل في 110 ملفات (منها جذرا `part` باستيراد فقط): 525 حرفية خط و323 حرفية أيقونة وفق عدّ الأداة.
- اختبار الأداة: 11 اختباراً، `All tests passed`. محاولة `dart run --no-pub` فشلت لأن Dart لا يدعم الخيار؛ استُخدم تشغيل ملف Dart مباشرة بلا pub.
- المطابقة: `checked=110 identical=110 different=0`. الجذران `invoice_designer_screen.dart` و`operational_expenses_screen.dart` استيراد فقط (سطر لكل منهما). فحص الاستثناءات: 0 ملفات مستثناة معدلة. نهايات 112 ملفاً معدلاً من الأداة والاختبار والشاشات تطابق الفهرس LF.
- فحص التسليم النهائي بلا `-Fix`: `FAIL=0 WARN=1`؛ التحذير وجود 8 عمليات Dart/Flutter نشطة، ولم يعترض على مسارات `screens/` المفوَّضة. فحص `git diff --check` نجح؛ جميع 113 ملفاً متتبعاً معدلاً تطابق نهاياتها الفهرس، ولم تظهر ملفات مستثناة معدلة.
- `dart analyze lib`: خروج 0، صفر أخطاء وصفر تحذيرات و10 ملاحظات `info` خارج الملفات المعدلة.
- توليد الأساس بـ`UPDATE_FONT_ICON_BASELINE=1`: `All tests passed`. اختبار `structural` كاملاً: 1238 ناجحاً و7 متجاوزة، `All tests passed`؛ لا حزمة Windows أو APK مبنية لبعض فحوص الأثر، وظهر في السجل تحذير تهيئة من اختبارات أخرى. اختبارات `widget` كاملة: 485 ملفاً في 8 أوامر، كل أمر أقل من 5000 حرف؛ النتائج 780 و625 و662 و689 و397 و518 و353 و312 ناجحاً (المجموع 4336)، والثانية فيها 67 متجاوزاً؛ كل دفعة انتهت بـ`All tests passed` وخروج 0. لم يُشغّل بقية `test/unit` أو اختبارات التكامل أو التطبيق.
