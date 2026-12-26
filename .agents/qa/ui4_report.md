# UI-4: بقايا الواجهة

الشجرة `D:\PICPOS-lanes\ui4`، الفرع `lane/ui4`، الأساس `b0efbc2ab`. لم يُشغَّل التطبيق، ولا commit أو push أو تغيير مخطط أو `pubspec`.

## حادثة: كتابة خارج الشجرة (عولجت)

أول `apply_patch` استُخدمت فيه مسارات نسبية، فحُلَّت على `D:\PICPOS-ERP` (الساعة 15:23) وكتبت أسطر الاستيراد ومسار «المتبقي» في ستة ملفات:

- `lib/services/api/routes/api_routes_m1_pos.dart`
- `lib/presentation/pos_picpos/screens/picpos_pos_screen.dart`
- `lib/presentation/screens/budget_details_dialog.dart`
- `lib/presentation/distribution_picpos/screens/dm_reps_tab.dart`
- `lib/presentation/hr_picpos/screens/employee_file_form.dart`
- `lib/presentation/screens/widgets/dialogs/opex_category_edit_dialog.dart`

كانت فروقها هي أسطري وحدها، فعُكست هانكاً هانكاً (دون `checkout`/`reset`/`stash`). بعدها `git status` فارغ لـ`lib` و`test` و`assets` هناك، ومحتوى الستة يطابق `HEAD`. الباقي من أثرها: تغيّر وقت تعديل الملفات. إن كان أحد قد بنى أو شغّل من تلك الشجرة بين 15:23 و15:24 فليُعد البناء.

## البنود

1. نص تأكيد الفاتورة المدفوعة حُدّث، مع ترجمته في `en.json`. يطابق `updatePurchaseInvoice`: تعديل الملاحظات (ورقم فاتورة المورد) وحدها يرجع `textOnly` بلا عكس، وغير ذلك يعكس ويعيد الترحيل.
2. «المتبقي» في إيصال البيعة المحفوظة وفي البحث عن فاتورة صار من `getInvoiceOpenRemaining`. معاينة المسودة لم تُلمس.
3. البيع السريع: المبالغ والحدود بخانات العملة (منها حدود كانت بصفر خانة، وفرق التقريب كان بثلاث ثابتة). الكميات كما هي. أزيلت استثناءاتها واستثناء الموازنة من حارس UI-2.
4. التعبئة بخانات العملة (`moneyFieldText`): تسليم العهدة، المبلغ المخطط، الراتب والبدل الثابت.
   - وُجد حقل رابع بالعيب نفسه: معدّل فئة المصروف (`opex_category_edit_dialog.dart`). أُصلح. لم أجد في `lib` من ينشئ الشاشة التي تفتحه، فقد يكون غير مستعمل.
   - حوار الموازنة كان يتجاهل تعديلاً أقل من `0.01` مع أنه يدخله في المجموع السنوي؛ صارت العتبة نصف وحدة صغرى.

## لم يُغيَّر (قرار للقائد)

- `picpos_invoice_form.dart` (نحو 655): تحويل خصم الفاتورة من مبلغ إلى نسبة يقرّب النسبة إلى خانتين، فقد يتغيّر مبلغ الخصم (1.234 على 1000 يصير 1.200). حقل نسبة لا مبلغ.
- `voucher_allocation_section.dart`: زر «الباقي» بخانتين حين `showTotal: false`. المستدعي الوحيد يمرّر `true`.
- `hr_employee_file_dao.dart` (نحو 414): سجل تغيّر الراتب يُخزَّن بخانتين.
- الموازنة: السطور الموزّعة من السنوي قد تحمل أكثر من ثلاث خانات؛ بعد تعديل أي سطر يُجمع السنوي من القيم المعروضة المقرّبة.

## الملفات المجمّدة المعدّلة بالإذن

- `lib/presentation/screens/budget_details_dialog.dart` (وهو الإخفاق الوحيد في `verify_delivery.ps1`).

## الاختبارات

جديدة، وفشلت كلها قبل الإصلاح: `test/widget/ui4_money_prefill_test.dart`، `test/integration/ui4_pos_remaining_test.dart`، `test/structural/ui4_wording_and_quick_sale_test.dart`، وحارس UI-2 بعد إزالة الاستثناءات.

## الفحوص

- `test/structural` مع 67 ملف اختبار تمسّ الملفات المعدّلة: `+1846 ~6 -5`. اثنان من الخمسة من عملي (مبلغ بثلاث خانات ثابتة، وفيض خط الاختبار في حوار المصروف) وأُصلحا، ثم أعيدت ملفاتهما مع ملفات البيع السريع المتعلقة: `+17` نجح كله.
- `test/structural` كاملاً بعد آخر تعديل في `lib`: `+1249 ~6 -3`. الثلاثة في ملفات لم ألمسها:
  - `file_size_ratchet_test.dart`: `purchases_repository_impl.dart` و`sales_invoices_controller.dart` فوق السقف (الثاني عند العامل الآخر).
  - `import_purchase_keeps_its_rate_test.dart` (اختباران): علامة `final serverId = await db.createPurchaseInvoice(` غير موجودة في المصدر.
- بعد توحيد نهايات الأسطر إلى `LF`: الاختبارات الجديدة و`purchase_edit_posted_confirm_test.dart`: `+15` نجح كله.
- `dart analyze lib`: خرج 0، عشر ملاحظات `info`.
- `verify_delivery.ps1 -Base b0efbc2ab`: `FAIL=1` (الملف المجمّد أعلاه) و`WARN=1` (عمليات dart/flutter قيد التشغيل).
- لم يُشغَّل: مجموعة الاختبارات الكاملة، `test/integration_pg`، `test/http_e2e`، والتطبيق.
