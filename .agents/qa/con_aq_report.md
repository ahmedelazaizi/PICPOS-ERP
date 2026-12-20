# CON-AQ — واجهة «عكس مرتجع مرحَّل» (الدفعة 5)

الشجرة: `D:\PICPOS-lanes\conAQ` (فرع `lane/conAQ`، الأساس `ef76a851`). لا commit ولا push.

## الحالة (محدَّثة)
- الكود والاختبارات كُتبت؛ اختباراتي الجديدة (`test/widget/sales_return_reversal_ui_test.dart`) 14/14 تمر.
- الطفرتان (SHA-256): (1) إعادة مسار الإلغاء القديم للزر في `sales_return_records_picpos_screen.dart`: الأصل `8424A7B8449B8169483BA08D87342EEDFC81255182FE7BDB045698CD39AD5827` ← الطفرة `4E228E190F1BD0D4F684EABBE8034BC9279287FBBB6FE671703F4D843CEA4C97`: قُتلت (12 فشلاً)؛ (2) إسقاط حارس الصلاحية في `sales_returns_picpos_record_actions.dart`: الأصل `3A67A8617E0FD18675EE5B9FA037E97222246F88915F103BCF996F70445F6313` ← الطفرة `766DBC272013047BC5B503BB886020FB3A2EE5C4A1EF226FF710003B05721AFC`: قُتلت (فشل اختبار «بلا sales_return_delete»). الأصلان استُعيدا بتطابق الهاش.
- قيد الإجراء: دفعة المرتجعات الواسعة، ثم `dart analyze lib`، `gen_assistant_kb --check`، `verify_delivery`، `test/security` و`test/structural`.

## ما لم يتحقق (حتى الآن)
- دفعة المرتجعات الواسعة، `dart analyze lib`، `gen_assistant_kb --check`، `verify_delivery`، `test/security` و`test/structural`.